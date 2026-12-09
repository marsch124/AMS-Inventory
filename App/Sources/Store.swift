import Foundation
import CryptoKit
import SwiftUI
import InventoryCore

/// Where the shared file stands. Nothing is ever written to it before it has been read (or is known not to exist).
enum FileState: Equatable {
    /// Read, or known not to exist: the app works normally.
    case ready
    /// iCloud has not said yet whether a file exists.
    case looking
    /// The file exists but cannot be read right now (not downloaded, device offline, locked).
    case waiting
    /// The file was read but is damaged. Its bytes are parked under Safety copies; a person decides what happens.
    case damaged
}

/// Everything AMS Order Journey knows, and the only thing allowed to touch disk.
/// ONE file, `orders.json`, in the Documents folder of the app's iCloud container, merged record by record before
/// every write. This device keeps its own full copy outside iCloud (read first, always written), a safety copy is
/// written each day (60 kept, each read back before it counts), and nothing is ever written over a file that
/// could not be read. The six weaknesses this guards against, as proven in AMS Health Mgt:
///  1. a new device with nothing on it must not write an empty file over the real one (`sharedLoaded`, `holdsNothing`);
///  2. a file that exists but is not downloaded yet is waited for, never replaced (`.waiting`);
///  3. a damaged file is parked untouched and a person decides (`.damaged`, `park`);
///  4. a file from a newer version of the app is never written by this older one (`needsUpdate`);
///  5. two devices writing at the same moment: iCloud's conflict copies are merged in (`mergeConflictCopies`);
///  6. a change of Apple account never merges one account's data into another's iCloud (`accountMark`).
@MainActor
final class Store: ObservableObject {
    @Published private(set) var data = InventoryData()
    @Published private(set) var fileState: FileState = .ready
    @Published private(set) var safetyCopies: [URL] = []
    /// Copies iCloud had set aside (two devices wrote at the same moment) that this device merged in.
    @Published private(set) var conflictsMerged = 0
    @Published private(set) var lastSynced: Date?
    /// What iCloud says about the shared file right now.
    @Published private(set) var cloudState = ""
    @Published private(set) var syncing = false
    /// Why the last save did not go through; nil once a save works again.
    @Published private(set) var saveProblem: String?
    /// Changes that are on this device but not yet in the shared file.
    @Published private(set) var waitingToShare = false
    /// Why the shared things database (AMS Packing's) could not be opened or written; nil when all is well.
    @Published private(set) var packingProblem: String?

    /// 0.2 "one home": things and their photos live in AMS Packing's iCloud database. nil only when it cannot open.
    let packing: PackingStore?
    /// Each thing as last read from or written to the database, by id — what a change is compared with.
    private var known: [String: Thing] = [:]
    private var records: [String: PackingLink.ItemRecord] = [:]
    /// The things in the database's order (the file's own `things` are never used any more).
    private var liveThings: [Thing] = []
    /// Items removed in this run, so Undo puts a thing back onto its whole old item.
    private var removedRecords: [String: PackingLink.ItemRecord] = [:]

    /// Launch argument `-demo`: invented sample data in a fresh temporary folder, never iCloud.
    static var isDemo: Bool { ProcessInfo.processInfo.arguments.contains("-demo") }
    /// Launch argument `-uiTesting`: empty data in a fresh temporary folder, never iCloud.
    static var isUITesting: Bool { ProcessInfo.processInfo.arguments.contains("-uiTesting") }

    let isTestRun: Bool
    /// The folder of the shared file (in iCloud when iCloud Drive is on).
    let home: URL
    private let dataURL: URL
    /// This device's own full copy, outside iCloud. Read first at every start and written at every save, so the app
    /// works offline even when iCloud has moved the shared file off the device.
    private let localURL: URL
    let copiesURL: URL
    private let defaults: UserDefaults
    /// Made with the watcher as its presenter, so the app does not wake itself up with its own writes.
    private lazy var coordinator = NSFileCoordinator(filePresenter: watcher)
    private var saveWork: Task<Void, Never>?
    private var retryWork: Task<Void, Never>?
    private var watcher: FileWatcher?
    /// True once the shared file has been read or is known not to exist. Until then saves go to this device only.
    private var sharedLoaded = false
    private var startedLooking = Date()
    /// True when this device was last used with another Apple account: its old local copy was set aside.
    private(set) var accountChanged = false

    static let containerID = "iCloud.com.schabbauer.AMSInventory"
    static let fileName = "inventory.json"

    /// `root` and `local` are for tests: a "device" with its own local folder, working on an ordinary shared folder.
    init(root: URL? = nil, local: URL? = nil) {
        isTestRun = Store.isDemo || Store.isUITesting
        let d: UserDefaults = isTestRun ? (UserDefaults(suiteName: "AMSInventory-Test") ?? .standard) : .standard
        if isTestRun { d.removePersistentDomain(forName: "AMSInventory-Test") }
        defaults = d
        do { packing = try PackingStore(inMemory: isTestRun || root != nil) } catch { packing = nil; packingProblem = error.localizedDescription }
        home = root ?? Store.defaultRoot(freshForTests: isTestRun)
        let fm = FileManager.default
        try? fm.createDirectory(at: home, withIntermediateDirectories: true)
        dataURL = home.appendingPathComponent(Store.fileName)
        let localDir = local ?? ((isTestRun || root != nil) ? home : Store.localRoot())
        try? fm.createDirectory(at: localDir, withIntermediateDirectories: true)
        localURL = localDir.appendingPathComponent("inventory-local.json")
        copiesURL = home.appendingPathComponent("Safety copies")
        try? fm.createDirectory(at: copiesURL, withIntermediateDirectories: true)
        // Live updates: another device's save shows up here by itself. (Not for tests and not for a given root.)
        if !isTestRun && root == nil {
            watcher = FileWatcher(url: dataURL) { [weak self] in Task { @MainActor in self?.load() } }
        }
        // 1. What this device itself last knew, also everything typed while iCloud was off or out of reach.
        //    Only for the SAME Apple account: after a change of account the old copy is set aside, never merged.
        if !isTestRun {
            let account = Store.accountMark()
            let last = d.string(forKey: "accountMark")
            if let account, let last, account != last {
                for url in [localURL, localDir.appendingPathComponent(Store.fileName)] where fm.fileExists(atPath: url.path) && url != dataURL {
                    try? fm.moveItem(at: url, to: localDir.appendingPathComponent("From another iCloud account " + Store.stamp() + " " + url.lastPathComponent))
                }
                accountChanged = true
            } else {
                for url in [localURL, localDir.appendingPathComponent(Store.fileName)] where url != dataURL {
                    if let raw = try? Data(contentsOf: url), let own = try? JSONDecoder.app.decode(InventoryData.self, from: raw) { data = InventoryData.merged(data, own) }
                }
            }
            if let account { d.set(account, forKey: "accountMark") }
        }
        // 2. The shared file (rooms, To buy, kinds).
        load()
        // 3. The things, from AMS Packing's database.
        packing?.onRemoteChange = { [weak self] in self?.loadThings() }
        loadThings()
        moveFileThingsOnce()
        // No first-start seed: a real first start is EMPTY. Only `-demo` fills the (temporary) data with the sample.
        let args = ProcessInfo.processInfo.arguments
        // `-empty` shows the very first start.
        if Store.isDemo { replaceForDemo(args.contains("-empty") ? InventoryData() : Sample.data()); SampleFiles.write(into: self) }
        if isTestRun && args.contains("-needsUpdate") { data.format = InventoryData.currentFormat + 1 }
        if isTestRun && args.contains("-saveProblem") { saveProblem = "The file could not be written." }
        if isTestRun && args.contains("-waitingForCloud") { fileState = .waiting; sharedLoaded = false }
    }

    var needsUpdate: Bool { data.isFromNewerVersion }
    var iCloudOn: Bool { inCloud }
    var inCloud: Bool { dataURL.path.contains("Mobile Documents") }

    /// A short mark of the Apple account iCloud is signed in to (nil when signed out or iCloud Drive is off).
    private static func accountMark() -> String? {
        guard let token = FileManager.default.ubiquityIdentityToken,
              let bytes = try? NSKeyedArchiver.archivedData(withRootObject: token, requiringSecureCoding: false) else { return nil }
        return String(Store.sha256(bytes).prefix(16))
    }
    static func sha256(_ data: Data) -> String { SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }

    /// This device's own folder, outside iCloud.
    private static func localRoot() -> URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("AMSInventory")
    }

    private static func defaultRoot(freshForTests: Bool) -> URL {
        let fm = FileManager.default
        if freshForTests { return fm.temporaryDirectory.appendingPathComponent("AMSInventory-Test-\(UUID().uuidString)") }
        if let cloud = fm.url(forUbiquityContainerIdentifier: containerID) {
            let dir = cloud.appendingPathComponent("Documents")
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
            return dir
        }
        return localRoot()
    }

    // MARK: Load & save

    /// What a look at the shared file can find.
    private enum Found { case read(InventoryData), damaged(Data), unreadable, absent }

    /// True when the shared file is on this device in its newest version (or we are not in iCloud at all).
    private var sharedIsLocal: Bool {
        guard inCloud else { return true }
        guard let v = try? dataURL.resourceValues(forKeys: [.ubiquitousItemDownloadingStatusKey]), let status = v.ubiquitousItemDownloadingStatus else { return true }
        return status == .current
    }

    private func readShared() -> Found {
        let fm = FileManager.default
        if inCloud { try? fm.startDownloadingUbiquitousItem(at: dataURL) }
        let standIn = dataURL.deletingLastPathComponent().appendingPathComponent("." + dataURL.lastPathComponent + ".icloud")
        if !fm.fileExists(atPath: dataURL.path) {
            // Not on this device. In iCloud (a stand-in file, or iCloud's own list says so)? Then: wait.
            return (inCloud && (fm.fileExists(atPath: standIn.path) || watcher?.cloudHasFile == true)) ? .unreadable : .absent
        }
        // There, but iCloud still has to fetch the content: come back when it has (the watcher calls load again).
        guard sharedIsLocal else { return .unreadable }
        var found = Found.unreadable
        var err: NSError?
        coordinator.coordinate(readingItemAt: dataURL, options: [.withoutChanges], error: &err) { url in
            guard let raw = try? Data(contentsOf: url) else { return }
            if raw.isEmpty { found = .absent; return }
            if let d = try? JSONDecoder.app.decode(InventoryData.self, from: raw) { found = .read(d) } else { found = .damaged(raw) }
        }
        return err == nil ? found : .unreadable
    }

    func load() {
        switch readShared() {
        case .read(let shared):
            // Merge, never a blind replace: anything this device changed that is not saved yet stays.
                        if startedEmpty { startedEmpty = false }
            data = withThings(InventoryData.merged(data, shared))
            lastSynced = Date()
            let first = !sharedLoaded
            sharedLoaded = true
            fileState = .ready
            if first || waitingToShare { scheduleSave() }
        case .damaged(let raw):
            park(raw)
            if !sharedLoaded { fileState = .damaged }
        case .unreadable:
            if !sharedLoaded { fileState = .waiting }
        case .absent:
            if sharedLoaded { break }
            if !inCloud || isTestRun {
                sharedLoaded = true; fileState = .ready
            } else if data.holdsNothing {
                // A device with nothing on it. 0.1 stayed "looking" here until the person pressed "Start without waiting"
                // (seen on his iPhone and iPad, 8 Dec 2026). Going on is safe: a device holding nothing never writes
                // (`saveNow`), every later save merges with the shared file when it turns up, and the watcher keeps
                // looking. So: ready once iCloud has listed the folder, or after 10 seconds.
                if watcher?.cloudListIsKnown == true || Date().timeIntervalSince(startedLooking) > 10 {
                    sharedLoaded = true; fileState = .ready
                    // Ready for the screens, but nothing is written until iCloud has said what exists (see saveNow).
                    startedEmpty = true
                } else {
                    fileState = .looking
                    scheduleLookAgain()
                }
            } else if watcher?.cloudListIsKnown == true || Date().timeIntervalSince(startedLooking) > 45 {
                // This device HOLDS records and iCloud lists no file: writing them cannot destroy anything.
                sharedLoaded = true; fileState = .ready
                scheduleSave()
            } else {
                fileState = .looking
                scheduleLookAgain()
            }
        }
        mergeConflictCopies()
        refreshCopies()
        refreshCloudState()
    }

    private var lookAgain: Task<Void, Never>?
    /// This device went on without having read the shared file (it held nothing). Until iCloud has listed its folder,
    /// nothing is written: an order made here meanwhile is merged in, never written over the real file.
    private var startedEmpty = false
    /// While looking, looks once more after 11 seconds (no iCloud event may come when there is no file at all).
    private func scheduleLookAgain() {
        guard lookAgain == nil else { return }
        lookAgain = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 11_000_000_000)
            guard let self, !Task.isCancelled else { return }
            self.lookAgain = nil
            if self.fileState == .looking { self.load() }
        }
    }

    /// The person says there is nothing from before (only offered after iCloud has had its time to answer).
    /// A save still merges with the shared file if it turns up and never writes a file that holds nothing.
    func startWithoutWaiting() {
        guard fileState == .looking else { return }
        sharedLoaded = true
        fileState = .ready
    }

    /// The shared file is damaged and the person chose to go on with what this device holds.
    func keepThisDevice() {
        guard fileState == .damaged else { return }
        sharedLoaded = true
        fileState = .ready
        saveNow()
    }

    /// Parks bytes that could not be read, once per content (named by their fingerprint, so they never pile up).
    private func park(_ raw: Data) {
        let url = copiesURL.appendingPathComponent("Could not be read " + Store.sha256(raw).prefix(8) + ".json")
        if !FileManager.default.fileExists(atPath: url.path) { try? raw.write(to: url, options: .atomic) }
    }

    /// One plain line for the first screen when something about saving needs saying; nil when all is well.
    var storageNotice: String? {
        switch fileState {
        case .looking: return "Looking for your things in iCloud …"
        case .waiting: return "Waiting for iCloud: your data exists but has not been fetched to this device yet. What you change is saved here and sent on as soon as the file can be read."
        case .damaged: return "The shared file could not be read. It is kept untouched under Safety copies. What you change is saved on this device until you restore a copy."
        case .ready:
            if needsUpdate { return "A newer version of the app saved your data. Update this device first." }
            if !inCloud && !isTestRun { return "Saved on this device only: iCloud Drive is not on for the app." }
            if accountChanged { return "This device changed iCloud account. What it held for the previous account is set aside and was not moved over." }
            if data.counts.unreadable > 0 { return "\(data.counts.unreadable) entries in the file could not be read. They stay untouched in the file and are not shown." }
            if waitingToShare { return "Changes are waiting to be sent to iCloud." }
            return nil
        }
    }

    func refreshCloudState() {
        guard inCloud else { cloudState = "Not in iCloud: turn on iCloud Drive for the app on every device"; return }
        let keys: Set<URLResourceKey> = [.ubiquitousItemDownloadingStatusKey, .ubiquitousItemIsDownloadingKey, .ubiquitousItemIsUploadingKey,
                                         .ubiquitousItemIsUploadedKey, .ubiquitousItemDownloadingErrorKey, .ubiquitousItemUploadingErrorKey]
        guard let v = try? dataURL.resourceValues(forKeys: keys) else { cloudState = "No shared file yet"; return }
        if let e = v.ubiquitousItemUploadingError { cloudState = "Upload failed: \(e.localizedDescription)"; return }
        if let e = v.ubiquitousItemDownloadingError { cloudState = "Download failed: \(e.localizedDescription)"; return }
        if v.ubiquitousItemIsDownloading == true { cloudState = "Downloading…"; return }
        if v.ubiquitousItemIsUploading == true { cloudState = "Uploading…"; return }
        if let s = v.ubiquitousItemDownloadingStatus, s != .current { cloudState = "A newer version is waiting in iCloud"; return }
        if v.ubiquitousItemIsUploaded == false { cloudState = "Waiting to upload"; return }
        cloudState = "Up to date"
    }

    private var hasNewestVersion: Bool {
        guard inCloud, let v = try? dataURL.resourceValues(forKeys: [.ubiquitousItemDownloadingStatusKey, .ubiquitousItemIsDownloadingKey]) else { return true }
        return v.ubiquitousItemIsDownloading != true && (v.ubiquitousItemDownloadingStatus ?? .current) == .current
    }

    /// When two devices write at the same moment, iCloud keeps one write as the file and sets the other aside
    /// as a "conflict copy" nobody sees. Every copy set aside is merged in here, then cleared.
    private func mergeConflictCopies() {
        guard !isTestRun, inCloud else { return }
        let copies = NSFileVersion.unresolvedConflictVersionsOfItem(at: dataURL) ?? []
        guard !copies.isEmpty else { return }
        var merged = 0
        var proven: [NSFileVersion] = []
        for v in copies {
            // A copy that cannot be read NOW (not fetched yet) stays where it is: it is another device's save.
            guard let raw = try? Data(contentsOf: v.url) else { continue }
            if let other = try? JSONDecoder.app.decode(InventoryData.self, from: raw) {
                data = withThings(InventoryData.merged(data, other))
                merged += 1
            } else if !raw.isEmpty {
                park(raw)
            }
            proven.append(v)
        }
        // The merged result is on disk first; only then the other device's copies are cleared.
        if merged > 0 { conflictsMerged += merged; writeLocal() }
        for v in proven { v.isResolved = true; try? v.remove() }
        if merged > 0 { scheduleSave() }
    }

    /// Fetch the newest version, merge it in, write the result back.
    func syncNow() {
        guard !syncing else { return }
        syncing = true
        Task { [weak self] in
            guard let self else { return }
            if inCloud {
                try? FileManager.default.startDownloadingUbiquitousItem(at: dataURL)
                for _ in 0..<20 where !hasNewestVersion {
                    refreshCloudState()
                    try? await Task.sleep(nanoseconds: 500_000_000)
                }
            }
            saveWork?.cancel()
            load()
            saveNow()
            lastSynced = Date()
            refreshCloudState()
            syncing = false
        }
    }

    func scheduleSave() {
        saveWork?.cancel()
        saveWork = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 400_000_000)
            guard !Task.isCancelled else { return }
            self?.saveNow()
        }
    }

    /// Writes this device's own copy (always), then the shared file: merged with what is there, and never over a
    /// file that exists but could not be read.
    func saveNow() {
        writeLocal()
        guard sharedLoaded else { waitingToShare = true; refreshCloudState(); return }
        // A file that holds nothing is never written: it could only ever replace something.
        guard !data.holdsNothing else { refreshCloudState(); return }
        // Not on this device yet, but iCloud has it (or has not said yet, after an empty start): fetch first, write later.
        if inCloud, !FileManager.default.fileExists(atPath: dataURL.path) {
            let standIn = dataURL.deletingLastPathComponent().appendingPathComponent("." + dataURL.lastPathComponent + ".icloud")
            let cloudHas = FileManager.default.fileExists(atPath: standIn.path) || watcher?.cloudHasFile == true
            let unknown = startedEmpty && watcher?.cloudListIsKnown != true
            if cloudHas || unknown {
                try? FileManager.default.startDownloadingUbiquitousItem(at: dataURL)
                waitingToShare = true; retrySoon(); refreshCloudState(); return
            }
        }
        // iCloud has a newer version that is not on this device yet: fetch it first, write afterwards.
        guard sharedIsLocal else {
            try? FileManager.default.startDownloadingUbiquitousItem(at: dataURL)
            waitingToShare = true; retrySoon(); refreshCloudState(); return
        }
        var toWrite = data
        var err: NSError?
        var problem: String?
        var held = false
        var blocked = false
        let fm = FileManager.default
        coordinator.coordinate(writingItemAt: dataURL, options: .forMerging, error: &err) { url in
            if fm.fileExists(atPath: url.path) {
                guard let raw = try? Data(contentsOf: url) else { blocked = true; return }   // there, but not readable now
                if let onDisk = try? JSONDecoder.app.decode(InventoryData.self, from: raw) {
                    toWrite = InventoryData.merged(onDisk, toWrite)
                } else if !raw.isEmpty {
                    // Damaged since this device last read it. Its bytes are parked first; this device holds everything
                    // from its last good read, so writing is safe.
                    park(raw)
                }
            }
            // Things live in AMS Packing's database: the file holds rooms, To buy and kinds only (0.2).
            toWrite.things = []
            // A file a newer version saved is never written by this older one.
            guard toWrite.format <= InventoryData.currentFormat else { held = true; return }
            do {
                let bytes = try JSONEncoder.app.encode(toWrite)
                // Proved before it counts: the bytes decode again and hold what is in memory.
                guard DataGuard.bytesHold(bytes, toWrite) else { problem = "The file could not be checked after encoding."; return }
                try bytes.write(to: url, options: [.atomic, .completeFileProtectionUnlessOpen])
            } catch { problem = error.localizedDescription }
        }
        if let err { problem = err.localizedDescription }
        if blocked {
            // Not an alarm: the change IS stored on this device.
            waitingToShare = true
            retrySoon()
            refreshCloudState()
            return
        }
        if held { data = withThings(toWrite); refreshCloudState(); return }
        if problem == nil { data = withThings(toWrite); waitingToShare = false; writeLocal(); setAsideOfflineFile() } else { waitingToShare = true; retrySoon() }
        noteSave(problem)
        dailySafetyCopy()
        refreshCloudState()
    }

    private func writeLocal() {
        var own = data; own.things = []
        guard !isTestRun, !needsUpdate, localURL != dataURL, let bytes = try? JSONEncoder.app.encode(own) else { return }
        try? bytes.write(to: localURL, options: [.atomic, .completeFileProtectionUnlessOpen])
    }

    /// A file written while iCloud was off has now been merged into the shared file: it is kept as a named copy.
    private func setAsideOfflineFile() {
        let offline = localURL.deletingLastPathComponent().appendingPathComponent(Store.fileName)
        guard offline != dataURL, FileManager.default.fileExists(atPath: offline.path) else { return }
        try? FileManager.default.moveItem(at: offline, to: copiesURL.appendingPathComponent("Saved without iCloud " + Store.stamp() + ".json"))
    }

    private func retrySoon() {
        retryWork?.cancel()
        retryWork = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 20_000_000_000)
            guard !Task.isCancelled else { return }
            self?.load()
            if self?.waitingToShare == true { self?.saveNow() }
        }
    }

    private func noteSave(_ problem: String?) {
        if isTestRun && ProcessInfo.processInfo.arguments.contains("-saveProblem") { return }
        if saveProblem != problem { saveProblem = problem }
    }

    // MARK: Safety copies, each one read back before it counts

    private func dailySafetyCopy() {
        let url = copiesURL.appendingPathComponent("Daily " + Day.today + ".json")
        guard !FileManager.default.fileExists(atPath: url.path), !data.isEmpty else { return }
        writeCopy(to: url)
    }

    @discardableResult
    func writeCopy(named: String? = nil, to target: URL? = nil) -> Bool {
        let url = target ?? copiesURL.appendingPathComponent((named ?? "Copy") + " " + Store.stamp() + ".json")
        guard !needsUpdate, let payload = try? JSONEncoder.app.encode(data) else { return false }
        let existed = FileManager.default.fileExists(atPath: url.path)
        if existed && target == nil { return false }          // never overwrite a named copy
        try? payload.write(to: url, options: .atomic)
        // Proved: read back, decoded, and the same number of every kind of record.
        guard let back = try? Data(contentsOf: url), DataGuard.bytesHold(back, data) else {
            if !existed { try? FileManager.default.removeItem(at: url) }
            return false
        }
        pruneCopies()
        refreshCopies()
        return true
    }

    /// "2026-11-09T13.07.08": a moment that is safe in a file name.
    static func stamp() -> String {
        Date().formatted(.iso8601.year().month().day().time(includingFractionalSeconds: true)).replacingOccurrences(of: ":", with: ".")
    }

    /// Daily copies: keep 60. Named copies ("Before restore"): keep all.
    private func pruneCopies() {
        let all = (try? FileManager.default.contentsOfDirectory(at: copiesURL, includingPropertiesForKeys: nil)) ?? []
        let old = all.filter { $0.lastPathComponent.hasPrefix("Daily ") }.sorted { $0.lastPathComponent > $1.lastPathComponent }.dropFirst(60)
        for u in old { try? FileManager.default.removeItem(at: u) }
    }

    func refreshCopies() {
        safetyCopies = ((try? FileManager.default.contentsOfDirectory(at: copiesURL, includingPropertiesForKeys: [.contentModificationDateKey])) ?? [])
            .filter { $0.pathExtension == "json" }
            .sorted { (modified($0) ?? .distantPast) > (modified($1) ?? .distantPast) }
    }
    func modified(_ u: URL) -> Date? { (try? u.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate }

    /// What a copy holds, without restoring it (nil when it cannot be read).
    func peek(_ url: URL) -> InventoryData? {
        // A backup made with "Save a backup" is wrapped in an envelope: read it through DataGuard, never as an empty file.
        (try? Data(contentsOf: url)).flatMap { DataGuard.readBackup($0) ?? (try? JSONDecoder.app.decode(InventoryData.self, from: $0)) }
    }

    /// Puts everything back as it was in the copy, after keeping a copy of now. The restored records are stamped
    /// "now" so they hold on every device; what exists now but not in the copy is removed with a tombstone.
    @discardableResult
    func restore(from url: URL) -> Bool {
        guard !needsUpdate, let incoming = peek(url), !incoming.isFromNewerVersion else { return false }
        if incoming.isEmpty && !data.isEmpty { return false }      // an empty copy would remove everything: refused
        if !data.isEmpty, !writeCopy(named: "Before restore") { return false }
        // Things are not restored from a copy: they live in AMS Packing's database, which keeps its own backups.
        var copy = incoming; copy.things = []
        var now = data; now.things = []
        data = withThings(DataGuard.restored(copy: copy, current: now))
        if fileState == .damaged { sharedLoaded = true; fileState = .ready }     // the person chose what the file shall hold
        saveNow()
        return true
    }

    // MARK: Changes, the only way in

    /// Applies a change, saves (debounced) and merges with what is on disk.
    func update(_ change: (inout InventoryData) -> Void) {
        guard !needsUpdate else { return }
        change(&data)
        pushThings()
        scheduleSave()
    }

    /// Saves one thing (new or changed): stamped now, so it wins on every device.
    func save(_ thing: Thing) { var t = thing; t.meta.modifiedAt = .stamp; update { upsert(&$0.things, t) } }
    func save(_ room: Room) { var r = room; r.meta.modifiedAt = .stamp; update { upsert(&$0.rooms, r) } }
    func save(_ line: BuyLine) { var b = line; b.meta.modifiedAt = .stamp; update { upsert(&$0.buy, b) } }
    /// Changes one thing in place.
    func change(_ id: String, _ body: (inout Thing) -> Void) {
        update { d in
            guard let i = d.things.firstIndex(where: { $0.id == id }) else { return }
            body(&d.things[i]); d.things[i].meta.modifiedAt = .stamp
        }
    }
    func thing(_ id: String) -> Thing? { data.thing(id) }
    /// Only for `-demo` runs: the sample with its drawn pictures.
    func replaceForDemo(_ d: InventoryData) { guard isTestRun else { return }; data = d; pushThings() }
    /// The names of AMS Packing's lists and kits a saved thing is on; nil for a thing not in the database yet.
    func packingLists(_ thingID: String) -> [String]? {
        guard known[thingID] != nil else { return nil }
        return packing?.listsHolding(thingID)
    }
    /// Why a thing cannot be removed here (it is on a packing list or kit in AMS Packing), or nil.
    func cannotRemove(_ thingID: String) -> String? {
        let lists = packing?.listsHolding(thingID) ?? []
        guard !lists.isEmpty else { return nil }
        return "It is on \(lists.joined(separator: ", ")) in AMS Packing. Remove it there."
    }
    /// Removes a thing from the shared database (only when it is on no packing list).
    func remove(thingID: String) {
        guard cannotRemove(thingID) == nil else { return }
        update { d in
            guard let i = d.things.firstIndex(where: { $0.id == thingID }) else { return }
            let now = Date.stamp; d.things[i].meta.deletedAt = now; d.things[i].meta.modifiedAt = now
        }
    }
    func remove(roomID: String) {
        update { d in
            guard let i = d.rooms.firstIndex(where: { $0.id == roomID }) else { return }
            let now = Date.stamp; d.rooms[i].meta.deletedAt = now; d.rooms[i].meta.modifiedAt = now
            for k in d.things.indices where d.things[k].room == roomID { d.things[k].room = ""; d.things[k].meta.modifiedAt = now }
        }
    }
    func remove(buyID: String) {
        update { d in
            guard let i = d.buy.firstIndex(where: { $0.id == buyID }) else { return }
            let now = Date.stamp; d.buy[i].meta.deletedAt = now; d.buy[i].meta.modifiedAt = now
        }
    }

    // MARK: Files (photos and PDFs), one file each in the Files folder beside the data

    var filesURL: URL { home.appendingPathComponent("Files") }
    /// Stores bytes under their content name (never over another file) and returns the name.
    @discardableResult
    func storeFile(_ bytes: Data, ext: String) -> String {
        let name = Files.name(for: bytes, ext: ext)
        writeFile(NewFile(name: name, bytes: bytes))
        return name
    }
    func writeFile(_ f: NewFile) {
        let fm = FileManager.default
        try? fm.createDirectory(at: filesURL, withIntermediateDirectories: true)
        let url = filesURL.appendingPathComponent(f.name)
        guard !fm.fileExists(atPath: url.path) else { return }
        var err: NSError?
        NSFileCoordinator().coordinate(writingItemAt: url, options: [], error: &err) { u in try? f.bytes.write(to: u, options: .atomic) }
        FileCache.shared.forget(f.name)
    }
    /// The file's place on disk; asks iCloud to fetch it when it is not on this device yet.
    func fileURL(_ name: String) -> URL? {
        guard !name.isEmpty else { return nil }
        if !name.hasPrefix("f_") {
            // A photo record: written to a temporary file so it can be shown, shared or opened as a PDF.
            guard let bytes = photoData(name) else { return nil }
            let pdf = bytes.prefix(4) == Data("%PDF".utf8)
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("AMSInventory-\(abs(name.hashValue))." + (pdf ? "pdf" : "jpg"))
            if !FileManager.default.fileExists(atPath: url.path) { try? bytes.write(to: url) }
            return url
        }
        let url = filesURL.appendingPathComponent(name)
        if FileManager.default.fileExists(atPath: url.path) { return url }
        try? FileManager.default.startDownloadingUbiquitousItem(at: url)
        return nil
    }
    func fileData(_ name: String) -> Data? {
        if !name.hasPrefix("f_") { return name.isEmpty ? nil : photoData(name) }
        return fileURL(name).flatMap { try? Data(contentsOf: $0) }
    }
}

extension Store {
    /// The data with the things from the database in place of any the file held.
    func withThings(_ d: InventoryData) -> InventoryData { var x = d; x.things = liveThings; return x }

    /// Reads every thing from AMS Packing's database. Rooms a Packing place names that the list lacks are made
    /// (ids from their names, so every device makes the same room). Nothing is written to the database here.
    func loadThings() {
        guard let packing else { return }
        let items = packing.items().filter { PackingLink.isThing($0.json) }
        let rooms = PackingLink.missingRooms(for: items.map(\.json), in: data.rooms)
        if !rooms.isEmpty { data.rooms += rooms; scheduleSave() }
        records = Dictionary(items.map { ($0.key, $0) }, uniquingKeysWith: { a, _ in a })
        liveThings = items.map { PackingLink.thing($0, rooms: data.rooms) }
        known = Dictionary(liveThings.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        data.things = liveThings
    }

    /// Writes every thing that changed since it was read: only its changed fields go into its item (`PackingLink.apply`);
    /// a new thing becomes a new item; a removed one leaves the database. Photos and papers kept in the Files folder
    /// (a scan, a hand-over, a thing made in 0.1) move into the database's photos first.
    func pushThings() {
        guard let packing else { return }
        var out: [Thing] = []
        var removals: [Thing] = []
        for var t in data.things {
            if t.isRemoved { removals.append(t); continue }
            if known[t.id] == t { out.append(t); continue }
            adoptFiles(&t, packing)
            // A thing brought back (Undo after Remove) goes onto its old item, so nothing Packing kept is lost.
            let base = records[t.id] ?? removedRecords[t.id]
            let json = base.map { PackingLink.apply(t, onto: $0, rooms: data.rooms) } ?? PackingLink.newItem(t, rooms: data.rooms)
            if let r = records[t.id], r.json == json { known[t.id] = t; out.append(t); continue }
            do {
                let now = Date()
                try packing.put(key: t.id, json: json, now: now)
                records[t.id] = PackingLink.ItemRecord(key: t.id, json: json, updatedAt: now)
                removedRecords[t.id] = nil
                t.meta.modifiedAt = now
                known[t.id] = t
                packingProblem = nil
            } catch { packingProblem = error.localizedDescription }
            out.append(t)
        }
        // Removals last, after the things that took their photos (a merge) are written.
        for t in removals {
            guard let was = known[t.id] else { continue }
            if let why = cannotRemove(t.id) { packingProblem = "\(t.name) was kept: " + why; out.append(was); continue }
            do {
                try packing.remove(key: t.id)
                removedRecords[t.id] = records[t.id]
                known[t.id] = nil; records[t.id] = nil
            } catch { packingProblem = error.localizedDescription; out.append(was) }
        }
        liveThings = out
        data.things = out
    }

    /// Photos and papers still named as files ("f_…") become photo records in the database.
    private func adoptFiles(_ t: inout Thing, _ packing: PackingStore) {
        func adopt(_ name: String) -> String? {
            guard name.hasPrefix("f_"), let bytes = fileData(name) else { return nil }
            let mime = name.lowercased().hasSuffix(".pdf") ? "application/pdf" : name.lowercased().hasSuffix(".png") ? "image/png" : "image/jpeg"
            return try? packing.addPhoto(bytes, mime: mime)
        }
        for i in t.photos.indices { if let id = adopt(t.photos[i]) { t.photos[i] = id } }
        for i in t.papers.indices {
            let f = t.papers[i].file
            if let id = adopt(f) {
                if f.lowercased().hasSuffix(".pdf") && !t.papers[i].name.lowercased().hasSuffix(".pdf") { t.papers[i].name = t.papers[i].name.ifEmpty("Paper") + ".pdf" }
                t.papers[i].file = id; t.papers[i].id = id
            }
        }
    }

    /// Things AMS Inventory 0.1 kept in its own file move into the database once: a thing copied from AMS Packing
    /// ("packing:…") is already there and is left out; a thing made in Inventory itself is added (by its own id, so
    /// doing this again adds nothing twice).
    func moveFileThingsOnce() {
        guard packing != nil, !isTestRun, !defaults.bool(forKey: "movedFileThings") else { return }
        // Only once the file has really been read (it may still be on its way from iCloud): until then, next start.
        guard let raw = try? Data(contentsOf: dataURL), let file = try? JSONDecoder.app.decode(InventoryData.self, from: raw) else {
            if !inCloud || fileState == .ready && !FileManager.default.fileExists(atPath: dataURL.path) && sharedLoaded {
                defaults.set(true, forKey: "movedFileThings")        // there is no file: nothing to move
            }
            return
        }
        let own = file.things.filter { !$0.isRemoved && !$0.from.hasPrefix("packing:") && !$0.id.hasPrefix("pk_") && known[$0.id] == nil }
        if !own.isEmpty { data.things += own; pushThings() }
        if own.allSatisfy({ known[$0.id] != nil }) { defaults.set(true, forKey: "movedFileThings") }
    }

    /// A thing's photo or paper: a photo record in the database, or (room photos, cut-outs, 0.1 files) a file.
    func photoData(_ name: String) -> Data? {
        if name.hasPrefix("f_") { return fileData(name) }
        if name.hasPrefix("data:"), let f = Files.fromDataURL(name) { return f.bytes }
        return packing?.photo(name)
    }
}

/// Insert or replace by id.
private func upsert<T: InventoryCore.Record>(_ list: inout [T], _ record: T) {
    if let i = list.firstIndex(where: { $0.id == record.id }) { list[i] = record } else { list.append(record) }
}

/// Tells the store when the shared file changes: written by another device through iCloud.
final class FileWatcher: NSObject, NSFilePresenter {
    let presentedItemURL: URL?
    let presentedItemOperationQueue = OperationQueue()
    private let changed: () -> Void
    private let query = NSMetadataQuery()
    /// True once iCloud has answered what exists in the app's folder.
    private(set) var cloudListIsKnown = false
    /// True when iCloud's list holds the file (whether or not it is on this device).
    private(set) var cloudHasFile = false

    init(url: URL, changed: @escaping () -> Void) {
        presentedItemURL = url
        self.changed = changed
        super.init()
        presentedItemOperationQueue.maxConcurrentOperationCount = 1
        NSFileCoordinator.addFilePresenter(self)
        if url.path.contains("Mobile Documents") {
            query.searchScopes = [NSMetadataQueryUbiquitousDataScope, NSMetadataQueryUbiquitousDocumentsScope]
            query.predicate = NSPredicate(format: "%K == %@", NSMetadataItemFSNameKey, url.lastPathComponent)
            NotificationCenter.default.addObserver(self, selector: #selector(queryUpdated), name: .NSMetadataQueryDidUpdate, object: query)
            NotificationCenter.default.addObserver(self, selector: #selector(queryUpdated), name: .NSMetadataQueryDidFinishGathering, object: query)
            DispatchQueue.main.async { self.query.start() }
        }
    }
    deinit { NSFileCoordinator.removeFilePresenter(self); query.stop() }
    func presentedItemDidChange() { changed() }
    @objc private func queryUpdated() {
        cloudListIsKnown = true
        cloudHasFile = query.resultCount > 0
        if let url = presentedItemURL { try? FileManager.default.startDownloadingUbiquitousItem(at: url) }
        changed()
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in self?.changed() }
    }
}

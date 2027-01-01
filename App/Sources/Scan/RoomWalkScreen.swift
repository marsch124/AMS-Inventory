import SwiftUI
import PhotosUI
import AVFoundation
import UIKit
import UniformTypeIdentifiers
import InventoryCore

// Walk a room: film it once, the app picks out the things it can name, and he keeps or skips each one.

private let testing = ProcessInfo.processInfo.arguments.contains("-uiTesting")

/// A video picked from the library, copied where the app can read it.
private struct PickedMovie: Transferable {
    let url: URL
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { m in SentTransferredFile(m.url) } importing: { r in
            let copy = FileManager.default.temporaryDirectory.appendingPathComponent("walk-\(UUID().uuidString).mov")
            try? FileManager.default.copyItem(at: r.file, to: copy)
            return PickedMovie(url: copy)
        }
    }
}

struct RoomWalkScreen: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var ui: UIState
    @Environment(\.colorScheme) private var scheme

    struct Suggestion: Identifiable {
        let id = UUID()
        var name: String
        var kind: String
        var image: UIImage?
        var score: Float
    }

    private enum Step { case room, record, reading, review, summary }
    @State private var step: Step = .room
    @State private var roomID = ""
    @State private var suggestions: [Suggestion] = []
    @State private var index = 0
    @State private var added = 0
    @State private var showCamera = false
    @State private var pick: PhotosPickerItem?
    @State private var progress = ""
    @State private var drag: CGFloat = 0

    private var room: Room? { store.data.liveRooms.first { $0.id == roomID } }
    private var roomName: String { room?.name ?? "the room" }

    @State private var roomSearch = ""
    var body: some View {
        NavigationStack {
            VStack(spacing: Theme.edge) {
                switch step {
                case .room: roomStep
                case .record: recordStep
                case .reading: readingStep
                case .review: reviewStep
                case .summary: summaryStep
                }
            }
            .padding(Theme.edge)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(Theme.page(scheme))
            .navigationTitle("Walk a room")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(step == .summary ? "Close" : "Cancel") { ui.walking = false }.accessibilityIdentifier("walk-cancel")
                }
            }
        }
        .tint(Theme.tint(Theme.scan))
        .fullScreenCover(isPresented: $showCamera) {
            CameraPicker(movie: true, onMovie: { url in showCamera = false; analyse(url) }, onCancel: { showCamera = false }).ignoresSafeArea()
        }
        .onChange(of: pick) { _, item in
            guard let item else { return }
            Task {
                if let m = try? await item.loadTransferable(type: PickedMovie.self) { analyse(m.url) }
                pick = nil
            }
        }
    }

    // MARK: Step 1: the room

    private var roomStep: some View {
        VStack(alignment: .leading, spacing: Theme.edge) {
            HStack(spacing: 10) {
                IconBadge(symbol: "video.fill", colour: Theme.scan, size: 44)
                Text("Which room are you in?").font(.headline)
            }
            let rooms = store.data.liveRooms
            if rooms.count > Picks.shortest || !roomSearch.isEmpty {
                SearchField(text: $roomSearch, prompt: "Find a room", id: "walk-room-search")
            }
            if rooms.isEmpty {
                Text("Add a room first, in Rooms.").font(.subheadline).foregroundStyle(.secondary)
            }
            // Many rooms scroll; the search above finds one by name.
            ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 130), spacing: Theme.gap)], spacing: Theme.gap) {
                ForEach(Picks.matching(Array(rooms.enumerated()), roomSearch) { $0.element.name }, id: \.element.id) { n, r in
                    Button { roomID = r.id; step = .record } label: {
                        HStack(spacing: 8) {
                            Image(systemName: r.symbol).font(.body.weight(.semibold))
                            Text(r.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                            Spacer(minLength: 0)
                        }
                        .foregroundStyle(.white).padding(.horizontal, 10).padding(.vertical, 10)
                        .background(Color(hex: r.colour), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("walk-room-\(n)")
                }
            }
            }
            .scrollDismissesKeyboard(.interactively)
        }
    }

    // MARK: Step 2: the video

    private var recordStep: some View {
        VStack(spacing: Theme.edge) {
            HStack(spacing: 10) {
                IconBadge(symbol: room?.symbol ?? "house", colour: room.map { Color(hex: $0.colour) } ?? Theme.scan, size: 44)
                VStack(alignment: .leading, spacing: 0) {
                    Text(roomName).font(.headline)
                    Text("Film the room slowly, up to a minute. Keep each thing in view for a second.")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            if CameraPicker.available || testing {
                Button { if testing { fakeWalk() } else { showCamera = true } } label: { Label("Record a video", systemImage: "video.fill") }
                    .buttonStyle(MainButtonStyle(colour: Theme.scan)).accessibilityIdentifier("walk-record")
            }
            PhotosPicker(selection: $pick, matching: .videos) {
                Label("Pick a video", systemImage: "film")
                    .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 11)
                    .foregroundStyle(Theme.ink(Theme.scan, scheme))
                    .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).stroke(Theme.scan, lineWidth: 1.5))
            }
            .accessibilityIdentifier("walk-pick")
            Button { step = .room } label: {
                Label("Change room", systemImage: "chevron.left").font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.ink(Theme.scan, scheme)).padding(.vertical, 6)
            }
            .accessibilityIdentifier("walk-change-room")
            Spacer()
        }
    }

    private var readingStep: some View {
        VStack(spacing: Theme.edge) {
            Spacer()
            ProgressView().controlSize(.large)
            Text("Looking through the video…").font(.headline)
            if !progress.isEmpty { Text(progress).font(.subheadline).foregroundStyle(.secondary) }
            Spacer()
        }
        .accessibilityIdentifier("walk-reading")
    }

    // MARK: Step 3: keep or skip

    private var reviewStep: some View {
        let s = suggestions[index]
        return VStack(spacing: Theme.edge) {
            Text("\(index + 1) of \(suggestions.count)").font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.ink(Theme.scan, scheme)).accessibilityIdentifier("walk-count")
            VStack(spacing: Theme.gap) {
                Group {
                    if let img = s.image {
                        Image(uiImage: img).resizable().scaledToFit().frame(maxHeight: 300)
                            .clipShape(RoundedRectangle(cornerRadius: Theme.corner, style: .continuous))
                    } else {
                        RoundedRectangle(cornerRadius: Theme.corner, style: .continuous).fill(Theme.wash(Theme.scan, scheme))
                            .frame(height: 160)
                            .overlay(Image(systemName: Kinds.symbol(s.kind)).font(.system(size: 54)).foregroundStyle(Theme.ink(Theme.scan, scheme)))
                    }
                }
                HStack(spacing: 8) {
                    IconBadge(symbol: "tag", colour: Theme.scan, size: 30)
                    TextField("Name", text: Binding(get: { suggestions[safe: index]?.name ?? "" }, set: { if suggestions.indices.contains(index) { suggestions[index].name = $0 } }))
                        .font(.body.weight(.semibold)).textFieldStyle(.roundedBorder).accessibilityIdentifier("walk-name")
                }
                HStack(spacing: 8) {
                    IconBadge(symbol: Kinds.symbol(s.kind), colour: Theme.scan, size: 30)
                    SearchPickButton(items: Picks.kinds(store.data.kindList, chosen: s.kind), chosen: [s.kind], label: s.kind.isEmpty ? "No kind" : s.kind,
                                     tint: Theme.tint(Theme.scan), key: "walk-kind") { k in if suggestions.indices.contains(index) { suggestions[index].kind = k } }
                    Spacer(minLength: 0)
                }
            }
            .padding(Theme.edge)
            .background(Theme.card(scheme), in: RoundedRectangle(cornerRadius: Theme.corner, style: .continuous))
            .offset(x: drag).rotationEffect(.degrees(Double(drag) / 30))
            .gesture(
                DragGesture(minimumDistance: 20)
                    .onChanged { drag = $0.translation.width }
                    .onEnded { v in
                        if v.translation.width > 90 { withAnimation { drag = 0 }; keep() }
                        else if v.translation.width < -90 { withAnimation { drag = 0 }; skip() }
                        else { withAnimation { drag = 0 } }
                    }
            )
            Spacer(minLength: 0)
            HStack(spacing: Theme.gap) {
                Button { skip() } label: {
                    Label("Skip", systemImage: "xmark").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 11)
                        .foregroundStyle(Theme.ink(Theme.scan, scheme))
                        .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).stroke(Theme.scan, lineWidth: 1.5))
                }
                .buttonStyle(.plain).accessibilityIdentifier("walk-skip")
                Button { keep() } label: { Label("Keep", systemImage: "checkmark") }
                    .buttonStyle(MainButtonStyle(colour: Theme.scan)).accessibilityIdentifier("walk-keep")
            }
            Text("Swipe right to keep, left to skip.").font(.caption).foregroundStyle(.secondary)
        }
    }

    // MARK: Step 4: the summary

    private var summaryStep: some View {
        VStack(spacing: Theme.edge) {
            Spacer()
            IconBadge(symbol: added == 0 ? "tray" : "checkmark", colour: added == 0 ? Theme.settings : Theme.done, size: 56)
            Text(summaryText).font(.title3.weight(.semibold)).multilineTextAlignment(.center).accessibilityIdentifier("walk-summary")
            if suggestions.isEmpty {
                Text("Nothing in the video had a clear name. Try again with more light, moving more slowly.")
                    .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                Button { step = .record } label: { Label("Try again", systemImage: "arrow.counterclockwise") }
                    .buttonStyle(MainButtonStyle(colour: Theme.scan)).accessibilityIdentifier("walk-again")
            }
            Button { ui.walking = false } label: { Label("Done", systemImage: "checkmark") }
                .buttonStyle(MainButtonStyle(colour: suggestions.isEmpty ? Theme.settingsMain : Theme.scan)).accessibilityIdentifier("walk-done")
            Spacer()
        }
    }

    private var summaryText: String {
        if suggestions.isEmpty { return "No things found in \(roomName)" }
        return "\(added) \(added == 1 ? "thing" : "things") added to \(roomName)"
    }

    // MARK: Actions

    private func keep() {
        guard suggestions.indices.contains(index) else { return }
        let s = suggestions[index]
        var t = Thing(name: s.name.trimmingCharacters(in: .whitespaces).isEmpty ? "New thing" : s.name, room: roomID)
        t.kind = s.kind
        if let img = s.image { t.photos = [store.storeFile(See.jpeg(img), ext: "jpg")] }
        store.save(t)
        added += 1
        advance()
    }
    private func skip() { advance() }
    private func advance() {
        if index + 1 < suggestions.count { withAnimation { index += 1 } } else { step = .summary }
    }

    private func fakeWalk() {
        suggestions = [("Toaster", "Appliances"), ("Kettle", "Appliances"), ("Chair", "Furniture")].map { Suggestion(name: $0.0, kind: $0.1, image: nil, score: 0.9) }
        index = 0; added = 0; step = .review
    }

    /// One frame a second, named by the on-device classifier; one card per name, with its best frame.
    private func analyse(_ url: URL) {
        step = .reading; progress = ""
        Task {
            let found = await Self.frames(url) { n, total in progress = "Second \(n) of \(total)" }
            try? FileManager.default.removeItem(at: url)
            suggestions = found; index = 0; added = 0
            step = found.isEmpty ? .summary : .review
        }
    }

    private static func frames(_ url: URL, progress: @escaping (Int, Int) -> Void) async -> [Suggestion] {
        let asset = AVURLAsset(url: url)
        guard let duration = try? await asset.load(.duration) else { return [] }
        let seconds = max(1, min(60, Int(duration.seconds.rounded(.down))))
        let gen = AVAssetImageGenerator(asset: asset)
        gen.appliesPreferredTrackTransform = true
        gen.maximumSize = CGSize(width: 1280, height: 1280)
        var best: [String: Suggestion] = [:]
        var order: [String] = []
        for sec in 0..<seconds {
            await MainActor.run { progress(sec + 1, seconds) }
            guard let cg = try? await gen.image(at: CMTime(seconds: Double(sec) + 0.5, preferredTimescale: 600)).image else { continue }
            let img = UIImage(cgImage: cg)
            for (label, conf) in await See.labelsScored(img) {
                guard let kind = Kinds.guess([label]) else { continue }
                let name = Kinds.nameFrom(label: label)
                if let old = best[name] {
                    if conf > old.score { best[name] = Suggestion(name: name, kind: kind, image: img, score: conf) }
                } else {
                    best[name] = Suggestion(name: name, kind: kind, image: img, score: conf); order.append(name)
                }
            }
        }
        return order.compactMap { best[$0] }
    }
}

private extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}

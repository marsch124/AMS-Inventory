import SwiftUI
import PhotosUI
import UIKit
import VisionKit
import UniformTypeIdentifiers
import InventoryCore

// Scan: one photo of a thing (or a receipt) becomes a new thing, filled in as far as the camera could read it.
// The camera work is all on the device. Where there is no camera (the Mac runs the iPad edition) he picks a photo.

private let testing = ProcessInfo.processInfo.arguments.contains("-uiTesting")

/// The system camera (a photo or a video), or the photo library when this device has no camera.
struct CameraPicker: UIViewControllerRepresentable {
    var movie = false
    var onImage: (UIImage) -> Void = { _ in }
    var onMovie: (URL) -> Void = { _ in }
    var onCancel: () -> Void

    static var available: Bool { UIImagePickerController.isSourceTypeAvailable(.camera) }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let p = UIImagePickerController()
        p.sourceType = Self.available ? .camera : .photoLibrary
        p.mediaTypes = [movie ? UTType.movie.identifier : UTType.image.identifier]
        if movie { p.videoMaximumDuration = 60; p.videoQuality = .typeHigh }
        p.delegate = context.coordinator
        return p
    }
    func updateUIViewController(_ p: UIImagePickerController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: CameraPicker
        init(_ p: CameraPicker) { parent = p }
        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let url = info[.mediaURL] as? URL {
                let copy = FileManager.default.temporaryDirectory.appendingPathComponent("walk-\(UUID().uuidString).mov")
                try? FileManager.default.copyItem(at: url, to: copy)
                parent.onMovie(copy)
            } else if let img = info[.originalImage] as? UIImage {
                parent.onImage(img)
            } else { parent.onCancel() }
        }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { parent.onCancel() }
    }
}

struct ScanScreen: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var ui: UIState
    @Environment(\.colorScheme) private var scheme

    private enum Phase { case start, reading, result }
    @State private var phase: Phase = .start
    @State private var image: UIImage?
    @State private var found = See.Found()
    @State private var pick: PhotosPickerItem?
    @State private var showCamera = false
    @State private var saving = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: Theme.edge) {
                    switch phase {
                    case .start: startView
                    case .reading: readingView
                    case .result: resultView
                    }
                }
                .padding(Theme.edge)
            }
            .background(Theme.page(scheme))
            .navigationTitle("Scan")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { ui.scanning = false }.accessibilityIdentifier("scan-cancel")
                }
            }
        }
        .tint(Theme.tint(Theme.scan))
        .fullScreenCover(isPresented: $showCamera) {
            CameraPicker(onImage: { img in showCamera = false; take(img) }, onCancel: { showCamera = false }).ignoresSafeArea()
        }
        .onChange(of: pick) { _, item in
            guard let item else { return }
            Task {
                if let d = try? await item.loadTransferable(type: Data.self), let img = UIImage(data: d) { take(img) }
                pick = nil
            }
        }
    }

    // MARK: Steps

    private var startView: some View {
        VStack(spacing: Theme.edge) {
            HStack(spacing: 10) {
                IconBadge(symbol: "camera.viewfinder", colour: Theme.scan, size: 44)
                Text("Take one photo of a thing, or of its receipt. The \(Device.name) reads it and fills in what it can.")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if CameraPicker.available {
                Button { showCamera = true } label: { Label("Take a photo", systemImage: "camera.fill") }
                    .buttonStyle(MainButtonStyle(colour: Theme.scan)).accessibilityIdentifier("scan-camera")
            }
            PhotosPicker(selection: $pick, matching: .images) {
                Label("Pick a photo", systemImage: "photo.on.rectangle")
                    .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 11)
                    .foregroundStyle(Theme.ink(Theme.scan, scheme))
                    .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).stroke(Theme.scan, lineWidth: 1.5))
            }
            .accessibilityIdentifier("scan-pick")
            Button {
                ui.scanning = false; ui.walking = true
            } label: {
                Label("Walk a room on video", systemImage: "video.fill")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink(Theme.scan, scheme)).padding(.vertical, 8)
            }
            .accessibilityIdentifier("scan-walk-open")
        }
    }

    private var readingView: some View {
        VStack(spacing: Theme.edge) {
            photoView
            HStack(spacing: 8) { ProgressView(); Text("Reading…").font(.subheadline).foregroundStyle(.secondary) }
                .accessibilityIdentifier("scan-reading")
        }
    }

    private var resultView: some View {
        VStack(spacing: Theme.edge) {
            photoView
            VStack(alignment: .leading, spacing: Theme.gap) {
                PartHeading(text: found.isReceipt ? "Found on the receipt" : "Found", colour: Theme.scan)
                if found.isReceipt, let r = found.receipt {
                    row("storefront", "Shop", r.shop)
                    row("calendar", "Day", r.day)
                    row("banknote", "Total", r.total.map { Money.words($0, currency: r.currency.isEmpty ? "SEK" : r.currency) } ?? "")
                } else {
                    row("tag", "Name", found.name)
                    row(Kinds.symbol(found.kind), "Kind", found.kind)
                    row("number", "Serial number", found.serial)
                    row("textformat", "Model", found.model)
                    row("barcode", "Barcode", found.barcode)
                }
            }
            .padding(Theme.edge)
            .background(Theme.card(scheme), in: RoundedRectangle(cornerRadius: Theme.corner, style: .continuous))
            Button { use() } label: { Label(saving ? "Working…" : "Use this", systemImage: "checkmark") }
                .buttonStyle(MainButtonStyle(colour: Theme.scan)).disabled(saving).accessibilityIdentifier("scan-use")
            Button { reset() } label: {
                Label("Take another", systemImage: "arrow.counterclockwise")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink(Theme.scan, scheme)).padding(.vertical, 6)
            }
            .accessibilityIdentifier("scan-again")
        }
    }

    @ViewBuilder private var photoView: some View {
        if let image {
            Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 280)
                .clipShape(RoundedRectangle(cornerRadius: Theme.corner, style: .continuous))
        }
    }

    private func row(_ symbol: String, _ title: String, _ value: String) -> some View {
        HStack(spacing: 10) {
            IconBadge(symbol: symbol, colour: value.isEmpty ? Theme.settings : Theme.scan, size: 30)
            VStack(alignment: .leading, spacing: 0) {
                Text(title).font(.caption).foregroundStyle(.secondary)
                Text(value.isEmpty ? "Not found" : value).font(.body).foregroundStyle(value.isEmpty ? .secondary : .primary)
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: Actions

    private func take(_ img: UIImage) {
        image = img; phase = .reading
        Task {
            found = await See.read(img)
            phase = .result
        }
    }

    private func reset() { image = nil; found = See.Found(); phase = .start; saving = false }

    private func use() {
        guard let image, !saving else { return }
        saving = true
        Task {
            let bytes = See.jpeg(image)
            let name = Files.name(for: bytes, ext: "jpg")
            var files = [NewFile(name: name, bytes: bytes)]
            var t: Thing
            if found.isReceipt, let r = found.receipt {
                t = Thing(name: Self.itemName(r.lines.first) ?? "New thing")
                t.shop = r.shop; t.bought = r.day; t.price = r.total
                t.currency = r.currency.isEmpty ? "SEK" : r.currency
                t.papers = [Paper(kind: .receipt, file: name)]
            } else {
                t = Thing(name: found.name.isEmpty ? "New thing" : found.name)
                t.kind = found.kind; t.serial = found.serial; t.model = found.model; t.barcode = found.barcode
                t.photos = [name]
                if let cut = await See.cutout(image) {
                    let cn = Files.name(for: cut, ext: "jpg")
                    files.append(NewFile(name: cn, bytes: cut)); t.cutout = cn
                }
            }
            ui.scanning = false
            ui.startNew(t, files: files, store: store)
        }
    }

    /// "Toaster 399,00" → "Toaster".
    static func itemName(_ line: String?) -> String? {
        guard var s = line?.trimmingCharacters(in: .whitespaces) else { return nil }
        if let r = s.range(of: #"[\s\d.,:*x×-]*$"#, options: .regularExpression) { s.removeSubrange(r) }
        s = s.trimmingCharacters(in: .whitespaces)
        return s.isEmpty ? nil : s
    }
}

// MARK: - Reading a serial number or a barcode on a thing's page

private enum LiveKind { case text, barcode }

/// The live camera that reads text or barcodes (iPhone), with a photo path for everything else.
private struct LiveReadSheet: View {
    let kind: LiveKind
    var onLive: (String) -> Void
    var onPhoto: (UIImage) async -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    @State private var pick: PhotosPickerItem?
    @State private var showCamera = false
    @State private var busy = false

    private var liveOK: Bool { DataScannerViewController.isSupported && DataScannerViewController.isAvailable }

    var body: some View {
        NavigationStack {
            VStack(spacing: Theme.edge) {
                if liveOK {
                    DataScannerView(kind: kind) { text in onLive(text); dismiss() }
                        .clipShape(RoundedRectangle(cornerRadius: Theme.corner, style: .continuous))
                    Text(kind == .text ? "Tap the serial number on the screen." : "Point at the barcode.")
                        .font(.subheadline).foregroundStyle(.secondary)
                } else {
                    Spacer()
                    IconBadge(symbol: kind == .text ? "text.viewfinder" : "barcode.viewfinder", colour: Theme.scan, size: 56)
                    Text(kind == .text ? "Take or pick a photo of the label." : "Take or pick a photo of the barcode.")
                        .font(.subheadline).foregroundStyle(.secondary)
                    Spacer()
                }
                if busy { HStack { ProgressView(); Text("Reading…").font(.subheadline) } }
                HStack(spacing: Theme.gap) {
                    if CameraPicker.available {
                        Button { showCamera = true } label: { Label("Take photo", systemImage: "camera.fill") }
                            .buttonStyle(MainButtonStyle(colour: Theme.scan)).accessibilityIdentifier("scan-live-photo")
                    }
                    PhotosPicker(selection: $pick, matching: .images) {
                        Label("Pick photo", systemImage: "photo.on.rectangle")
                            .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 11)
                            .foregroundStyle(Theme.ink(Theme.scan, scheme))
                            .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).stroke(Theme.scan, lineWidth: 1.5))
                    }
                    .accessibilityIdentifier("scan-live-pick")
                }
            }
            .padding(Theme.edge)
            .background(Theme.page(scheme))
            .navigationTitle(kind == .text ? "Scan a label" : "Scan a barcode")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.accessibilityIdentifier("scan-live-cancel") }
            }
        }
        .tint(Theme.tint(Theme.scan))
        .fullScreenCover(isPresented: $showCamera) {
            CameraPicker(onImage: { img in showCamera = false; run(img) }, onCancel: { showCamera = false }).ignoresSafeArea()
        }
        .onChange(of: pick) { _, item in
            guard let item else { return }
            Task {
                if let d = try? await item.loadTransferable(type: Data.self), let img = UIImage(data: d) { run(img) }
                pick = nil
            }
        }
    }

    private func run(_ img: UIImage) {
        busy = true
        Task { await onPhoto(img); busy = false; dismiss() }
    }
}

private struct DataScannerView: UIViewControllerRepresentable {
    let kind: LiveKind
    var onPick: (String) -> Void

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let types: Set<DataScannerViewController.RecognizedDataType> = kind == .text ? [.text()] : [.barcode()]
        let v = DataScannerViewController(recognizedDataTypes: types, qualityLevel: .accurate,
                                          recognizesMultipleItems: kind == .text, isHighFrameRateTrackingEnabled: false,
                                          isPinchToZoomEnabled: true, isGuidanceEnabled: true, isHighlightingEnabled: true)
        v.delegate = context.coordinator
        DispatchQueue.main.async { try? v.startScanning() }
        return v
    }
    func updateUIViewController(_ v: DataScannerViewController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(onPick, kind) }
    static func dismantleUIViewController(_ v: DataScannerViewController, coordinator: Coordinator) { v.stopScanning() }

    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        let onPick: (String) -> Void
        let kind: LiveKind
        private var done = false
        init(_ p: @escaping (String) -> Void, _ k: LiveKind) { onPick = p; kind = k }
        func dataScanner(_ s: DataScannerViewController, didTapOn item: RecognizedItem) { take(item) }
        func dataScanner(_ s: DataScannerViewController, didAdd added: [RecognizedItem], allItems: [RecognizedItem]) {
            // A barcode needs no tap: the first good one is taken.
            if kind == .barcode { added.forEach(take) }
        }
        private func take(_ item: RecognizedItem) {
            guard !done else { return }
            switch item {
            case .text(let t): done = true; onPick(Reading.cleanSerial(t.transcript))
            case .barcode(let b):
                if let p = b.payloadStringValue, let code = Reading.barcode(p) { done = true; onPick(code) }
            @unknown default: break
            }
        }
    }
}

/// "Scan" next to the serial number: reads it live (iPhone) or from a photo, and fills the model when it is empty.
struct SerialScanButton: View {
    @Binding var serial: String
    @Binding var model: String
    @State private var open = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Button {
            if testing { serial = "TEST-4512 0877" } else { open = true }
        } label: {
            Label("Scan", systemImage: "viewfinder")
                .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink(Theme.scan, scheme))
                .padding(.horizontal, 10).padding(.vertical, 5)
                .overlay(Capsule().stroke(Theme.scan, lineWidth: 1.5))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("thing-serial-scan")
        .sheet(isPresented: $open) {
            LiveReadSheet(kind: .text, onLive: { text in if !text.isEmpty { serial = text } }, onPhoto: { img in
                let lines = await See.lines(img)
                if serial.isEmpty, let s = Reading.serial(lines) { serial = s }
                if model.isEmpty, let m = Reading.model(lines) { model = m }
            })
        }
    }
}

/// "Scan" next to the barcode.
struct BarcodeScanButton: View {
    @Binding var code: String
    @State private var open = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Button {
            if testing { code = "7310865004703" } else { open = true }
        } label: {
            Label("Scan", systemImage: "barcode.viewfinder")
                .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink(Theme.scan, scheme))
                .padding(.horizontal, 10).padding(.vertical, 5)
                .overlay(Capsule().stroke(Theme.scan, lineWidth: 1.5))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("thing-barcode-scan")
        .sheet(isPresented: $open) {
            LiveReadSheet(kind: .barcode, onLive: { c in code = c }, onPhoto: { img in
                if let c = await See.barcodes(img).compactMap({ Reading.barcode($0) }).first { code = c }
            })
        }
    }
}

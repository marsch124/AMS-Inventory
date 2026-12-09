import SwiftUI
import UIKit
import InventoryCore

/// Pictures from the Files folder, kept small in memory. A file iCloud has not fetched yet shows an empty frame
/// and appears by itself once it is here.
@MainActor
final class FileCache {
    static let shared = FileCache()
    private let cache = NSCache<NSString, UIImage>()
    func forget(_ name: String) { cache.removeObject(forKey: name as NSString) }
    func image(_ name: String, store: Store, side: CGFloat) -> UIImage? {
        let key = "\(name)@\(Int(side))" as NSString
        if let i = cache.object(forKey: key) { return i }
        guard let data = store.fileData(name), let full = UIImage(data: data) else { return nil }
        let i = side > 0 ? full.preparingThumbnail(of: CGSize(width: side * 3, height: side * 3)) ?? full : full
        cache.setObject(i, forKey: key)
        return i
    }
}

/// A thing's first photo (its cut-out when there is one), square, or an empty frame with its kind's symbol.
struct ThingImage: View {
    @EnvironmentObject var store: Store
    let thing: Thing
    var side: CGFloat = 40
    @State private var tick = 0

    var body: some View {
        let name = thing.cutout.isEmpty ? (thing.photos.first ?? "") : thing.cutout
        ZStack {
            // No photo yet: the kind's sign, white on the kind's own colour (0.3: friendly, large).
            RoundedRectangle(cornerRadius: side * 0.22, style: .continuous).fill(Theme.kind(thing.kind))
            if !name.isEmpty, let ui = FileCache.shared.image(name, store: store, side: side) {
                Image(uiImage: ui).resizable().scaledToFill().frame(width: side, height: side).clipped()
                    .clipShape(RoundedRectangle(cornerRadius: side * 0.22, style: .continuous))
            } else {
                Image(systemName: Kinds.symbol(thing.kind)).font(.system(size: side * 0.48, weight: .semibold)).foregroundStyle(.white)
            }
        }
        .frame(width: side, height: side)
        .id(tick)
        .task(id: name) {
            // Not here yet: look again a few times while iCloud fetches it.
            for _ in 0..<6 where !name.isEmpty && store.fileURL(name) == nil {
                try? await Task.sleep(nanoseconds: 2_000_000_000)
            }
            tick += 1
        }
        .accessibilityHidden(true)
    }
}

/// A file's picture at full width (a photo or the first page of a PDF).
struct FilePicture: View {
    @EnvironmentObject var store: Store
    let name: String
    var body: some View {
        if name.lowercased().hasSuffix(".pdf"), let url = store.fileURL(name) {
            PDFThumb(url: url)
        } else if let ui = FileCache.shared.image(name, store: store, side: 0) {
            Image(uiImage: ui).resizable().scaledToFit()
        } else {
            Label("Not on this device yet. It arrives through iCloud.", systemImage: "icloud.and.arrow.down")
                .font(.footnote).foregroundStyle(.secondary).padding()
        }
    }
}

import PDFKit
struct PDFThumb: View {
    let url: URL
    var body: some View {
        if let doc = PDFDocument(url: url), let page = doc.page(at: 0) {
            Image(uiImage: page.thumbnail(of: CGSize(width: 600, height: 800), for: .mediaBox)).resizable().scaledToFit()
        } else {
            Label("The PDF could not be opened.", systemImage: "doc").foregroundStyle(.secondary)
        }
    }
}

/// A PDF big, with Done.
struct PDFViewer: UIViewRepresentable {
    let url: URL
    func makeUIView(context: Context) -> PDFView { let v = PDFView(); v.autoScales = true; v.document = PDFDocument(url: url); return v }
    func updateUIView(_ v: PDFView, context: Context) {}
}

/// Pictures for `-demo` runs (invented): a coloured square with the kind's symbol for each sample thing and room.
enum SampleFiles {
    /// A symbol that reads as the demo thing itself (an espresso machine shows a cup, not a fridge).
    static func demoSymbol(_ t: Thing) -> String {
        let n = t.name.lowercased()
        let own: [(String, String)] = [("espresso", "cup.and.saucer"), ("sofa", "sofa"), ("tv", "tv"), ("laptop", "laptopcomputer"),
                                        ("drill", "hammer"), ("vacuum", "fan"), ("lamp", "lamp.desk"), ("knife", "fork.knife"), ("bike", "bicycle")]
        return own.first { n.contains($0.0) }?.1 ?? Kinds.symbol(t.kind)
    }

    @MainActor static func write(into store: Store) {
        var d = store.data
        let colours: [UIColor] = [.systemBlue, .systemOrange, .systemPurple, .systemGreen, .systemRed, .systemBrown, .systemIndigo, .systemPink]
        func draw(_ symbol: String, _ colour: UIColor) -> Data {
            let r = UIGraphicsImageRenderer(size: CGSize(width: 300, height: 300))
            return r.jpegData(withCompressionQuality: 0.8) { c in
                colour.withAlphaComponent(0.35).setFill(); c.fill(CGRect(x: 0, y: 0, width: 300, height: 300))
                if let img = UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 140, weight: .regular))?
                    .withTintColor(colour, renderingMode: .alwaysOriginal) {
                    img.draw(in: CGRect(x: 150 - img.size.width / 2, y: 150 - img.size.height / 2, width: img.size.width, height: img.size.height))
                }
            }
        }
        for i in d.things.indices where d.things[i].photos.isEmpty {
            d.things[i].photos = [store.storeFile(draw(Self.demoSymbol(d.things[i]), colours[i % colours.count]), ext: "jpg")]
        }
        for i in d.rooms.indices where d.rooms[i].photo.isEmpty {
            d.rooms[i].photo = store.storeFile(draw(d.rooms[i].symbol, UIColor(Color(hex: d.rooms[i].colour))), ext: "jpg")
        }
        // The sample receipts.
        let receipt = draw("receipt", .darkGray)
        for i in d.things.indices {
            for p in d.things[i].papers.indices where p >= 0 {
                let n = store.storeFile(receipt, ext: "jpg"); d.things[i].papers[p].file = n
            }
        }
        store.replaceForDemo(d)
    }
}

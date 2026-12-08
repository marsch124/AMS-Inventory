import UIKit
import Vision
import CoreImage
import InventoryCore

/// What the camera can read, all on the device and off the main thread.
enum See {
    struct Found {
        var name = ""
        var kind = ""
        var serial = ""
        var model = ""
        var barcode = ""
        var receipt: Reading.Receipt?
        var isReceipt = false
    }

    private static func cg(_ image: UIImage) -> CGImage? {
        if let c = image.cgImage, image.imageOrientation == .up { return c }
        let r = UIGraphicsImageRenderer(size: image.size)
        return r.image { _ in image.draw(at: .zero) }.cgImage
    }

    private static func run<T: Sendable>(_ image: UIImage, _ work: @escaping @Sendable (CGImage) -> T, empty: T) async -> T {
        guard let c = cg(image) else { return empty }
        return await Task.detached(priority: .userInitiated) { work(c) }.value
    }

    /// What is in the picture, best guess first.
    static func labelsScored(_ image: UIImage) async -> [(String, Float)] {
        await run(image, { c in
            let req = VNClassifyImageRequest()
            try? VNImageRequestHandler(cgImage: c).perform([req])
            let list = (req.results ?? []).filter { $0.confidence > 0.25 }.sorted { $0.confidence > $1.confidence }.prefix(8)
            return list.map { ($0.identifier, $0.confidence) }
        }, empty: [])
    }
    static func labels(_ image: UIImage) async -> [String] { await labelsScored(image).map(\.0) }

    /// Lines of text, top to bottom.
    static func lines(_ image: UIImage) async -> [String] {
        await run(image, { c in
            let req = VNRecognizeTextRequest()
            req.recognitionLevel = .accurate
            req.recognitionLanguages = ["sv-SE", "en-US", "de-DE"]
            req.usesLanguageCorrection = false
            try? VNImageRequestHandler(cgImage: c).perform([req])
            return (req.results ?? []).compactMap { $0.topCandidates(1).first?.string }
        }, empty: [])
    }

    static func barcodes(_ image: UIImage) async -> [String] {
        await run(image, { c in
            let req = VNDetectBarcodesRequest()
            try? VNImageRequestHandler(cgImage: c).perform([req])
            return (req.results ?? []).compactMap(\.payloadStringValue)
        }, empty: [])
    }

    /// The thing alone on a white background (JPEG), or nil when no subject was found.
    static func cutout(_ image: UIImage) async -> Data? {
        await run(image, { c in
            let req = VNGenerateForegroundInstanceMaskRequest()
            let handler = VNImageRequestHandler(cgImage: c)
            guard (try? handler.perform([req])) != nil, let obs = req.results?.first, !obs.allInstances.isEmpty,
                  let buffer = try? obs.generateMaskedImage(ofInstances: obs.allInstances, from: handler, croppedToInstancesExtent: false) else { return nil as Data? }
            let subject = CIImage(cvPixelBuffer: buffer)
            let white = CIImage(color: .white).cropped(to: subject.extent)
            let out = subject.composited(over: white)
            let ctx = CIContext()
            guard let rendered = ctx.createCGImage(out, from: subject.extent) else { return nil }
            return UIImage(cgImage: rendered).jpegData(compressionQuality: 0.8)
        }, empty: nil)
    }

    /// Everything worth keeping from one photo.
    static func read(_ image: UIImage) async -> Found {
        async let l = labels(image)
        async let t = lines(image)
        async let b = barcodes(image)
        let (labels, lines, codes) = await (l, t, b)
        var f = Found()
        let low = labels.map { $0.lowercased() }
        let rec = Reading.receipt(lines)
        let wordsHit = low.contains { $0.contains("document") || $0.contains("receipt") || $0.contains("paper") }
        f.isReceipt = wordsHit || (lines.count >= 6 && rec.total != nil)
        if f.isReceipt { f.receipt = rec }
        if !f.isReceipt, let first = labels.first { f.name = Kinds.nameFrom(label: first) }
        f.kind = Kinds.guess(labels) ?? ""
        f.serial = Reading.serial(lines) ?? ""
        f.model = Reading.model(lines) ?? ""
        f.barcode = codes.compactMap { Reading.barcode($0) }.first ?? ""
        return f
    }

    /// Longest side at most 1600 points, quality 0.75.
    static func jpeg(_ image: UIImage) -> Data {
        let longest = max(image.size.width, image.size.height)
        var img = image
        if longest > 1600 {
            let k = 1600 / longest
            let size = CGSize(width: (image.size.width * k).rounded(), height: (image.size.height * k).rounded())
            let f = UIGraphicsImageRendererFormat(); f.scale = 1
            img = UIGraphicsImageRenderer(size: size, format: f).image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
        }
        return img.jpegData(compressionQuality: 0.75) ?? Data()
    }
}

import SwiftUI
import InventoryCore
import UIKit

// The pictures of "How it works": one picture of the real screen per part, day and night as two files
// (`<picture>-day`, `<picture>-night`), numbered circles drawn over it, and a tap shows it bigger.
// A missing picture shows NO picture and no gap.

enum GuideAssets {
    /// The picture for a part in the current look, or nil when the file has not been added yet.
    static func image(_ part: Guide.Part, _ scheme: ColorScheme) -> UIImage? {
        guard let base = part.picture else { return nil }
        let name = base + (scheme == .dark ? "-night" : "-day")
        return UIImage(named: name) ?? UIImage(named: name + ".jpg")
    }
}

/// The numbered circle: white on dark, dark on white, with a thin ring so it shows on any picture.
struct GuideNumber: View {
    let n: Int
    var size: CGFloat = 20
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        let dark = scheme == .dark
        Text(verbatim: String(n))
            .font(.footnote.weight(.bold))
            .foregroundStyle(dark ? Color.black : Color.white)
            .frame(width: size, height: size)
            .background(Circle().fill(dark ? Color.white : Color(white: 0.12)))
            .overlay(Circle().stroke(dark ? Color.black.opacity(0.55) : Color.white, lineWidth: 1.5))
            .accessibilityHidden(true)
    }
}

/// The part's picture with its circles. Shows nothing at all when the file is missing.
struct GuidePicture: View {
    let part: Guide.Part
    var big = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        if let ui = GuideAssets.image(part, scheme) {
            let ratio = ui.size.height > 0 ? ui.size.width / ui.size.height : 1
            Image(uiImage: ui)
                .resizable().interpolation(.high)
                .aspectRatio(ratio, contentMode: .fit)
                .overlay {
                    GeometryReader { g in
                        ForEach(part.circles, id: \.number) { c in
                            GuideNumber(n: c.number, size: big ? 26 : 20)
                                .position(x: c.x * g.size.width, y: c.y * g.size.height)
                        }
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Color.secondary.opacity(0.25), lineWidth: 0.5))
        }
    }
}

/// The lines of a part: one short sentence each; a line with a number starts with the same numbered circle.
struct GuideLines: View {
    let part: Guide.Part
    var big = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(Array(part.lines.enumerated()), id: \.offset) { _, line in
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    if let n = line.number {
                        GuideNumber(n: n, size: 20)
                    } else {
                        Circle().fill(Theme.ink(Color(hex: part.hex), scheme)).frame(width: 5, height: 5).offset(y: -2)
                            .frame(width: 20).accessibilityHidden(true)
                    }
                    Text(line.text).font(big ? .body : .subheadline).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

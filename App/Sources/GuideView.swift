import SwiftUI
import InventoryCore

/// "How it works": one card per part — its picture (a tap shows it bigger) and a few one-sentence lines.
/// The words are in WalkCore's `Guide.parts`. Push it inside an existing NavigationStack.
struct GuideView: View {
    @State private var big: Guide.Part?
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: Theme.gap) {
                Text("The app in a minute. Each part has a picture of the real screen and a few short lines.")
                    .font(.subheadline).foregroundStyle(.secondary).padding(.horizontal, 4)
                    .accessibilityIdentifier("guide-screen")   // on a ScrollView the id is lost
                ForEach(Guide.parts) { part in
                    GuidePartCard(part: part) { big = $0 }
                }
            }
            .padding(Theme.edge)
        }
        .background(Theme.page(scheme))
        .navigationTitle("How it works")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $big) { GuideViewer(part: $0) }
    }
}

struct GuidePartCard: View {
    let part: Guide.Part
    var open: (Guide.Part) -> Void
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let colour = Color(hex: part.hex)
        VStack(alignment: .leading, spacing: Theme.gap) {
            HStack(spacing: 8) {
                IconBadge(symbol: part.symbol, colour: colour, size: 36)
                PartHeading(text: part.title, colour: colour)
            }
            if GuideAssets.image(part, scheme) != nil {
                VStack(alignment: .leading, spacing: 4) {
                    Button { open(part) } label: { GuidePicture(part: part) }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Picture of \(part.title)")
                        .accessibilityHint("Shows the picture bigger")
                        .accessibilityIdentifier("guide-picture-\(part.id)")
                    Text("Tap the picture to see it bigger.").font(.footnote.weight(.semibold))
                        .foregroundStyle(Theme.ink(colour, scheme))
                }
            }
            GuideLines(part: part)
            if !part.signs.isEmpty { GuideSignsList(signs: part.signs).padding(.top, 2) }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.wash(colour, scheme), in: RoundedRectangle(cornerRadius: Theme.corner, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("guide-part-\(part.id)")
    }
}

/// The part bigger: the picture as wide as the screen, its circles and its lines. "Done" closes it.
struct GuideViewer: View {
    let part: Guide.Part
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    GuidePicture(part: part, big: true)
                    GuideLines(part: part, big: true)
                }
                .padding(Theme.edge)
            }
            .navigationTitle(part.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }.accessibilityIdentifier("guide-viewer-done")
                }
            }
        }
        .accessibilityIdentifier("guide-viewer")
    }
}

/// "Signs in this app": every mark with its name and meaning, a large badge at the start of each row.
struct GuideSignsList: View {
    let signs: [Guide.Sign]

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(signs) { s in
                HStack(spacing: 8) {
                    IconBadge(symbol: s.symbol, colour: Color(hex: s.hex), size: 32)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(s.name).font(.subheadline.weight(.semibold))
                        Text(s.meaning).font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("sign-\(s.id)")
            }
        }
    }
}

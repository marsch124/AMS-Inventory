import SwiftUI
import UIKit
import CoreImage.CIFilterBuiltins
import InventoryCore

// The sheets behind a thing's "More" menu. Each is shown as a sheet and has its own navigation bar.
// Those that change the thing take a binding and write to it only on Save (or on their one clear button).

// MARK: - Gone

struct GoneSheet: View {
    @Binding var thing: Thing
    @Environment(\.dismiss) private var dismiss
    @State private var day = Date()
    @State private var how: GoneHow = .sold
    @State private var soldFor = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    DatePicker("Day", selection: $day, in: ...Date(), displayedComponents: .date).accessibilityIdentifier("gone-day")
                } header: { PartHeading(text: "When", colour: Theme.gone) }
                Section {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(GoneHow.allCases, id: \.self) { h in
                                Button(h.word) { how = h }
                                    .font(.subheadline.weight(.semibold))
                                    .padding(.horizontal, 12).padding(.vertical, 6)
                                    .background(how == h ? Theme.gone : Theme.gone.opacity(0.15), in: Capsule())
                                    .foregroundStyle(how == h ? Color.white : Theme.gone)
                                    .buttonStyle(.plain)
                                    .accessibilityIdentifier("gone-how-\(h.rawValue)")
                            }
                        }
                    }
                    if how == .sold {
                        HStack {
                            Text("Sold for")
                            TextField("0", text: $soldFor).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                                .accessibilityIdentifier("gone-sold-for")
                            Text("kr").foregroundStyle(.secondary)
                        }
                    }
                } header: { PartHeading(text: "How", colour: Theme.gone) }
                if thing.isGone {
                    Section {
                        Button { thing.gone = nil; dismiss() } label: { Label("Back in use", systemImage: "arrow.uturn.backward") }
                            .buttonStyle(MainButtonStyle(colour: Theme.gone))
                            .listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
                            .accessibilityIdentifier("gone-back-in-use")
                    }
                }
            }
            .navigationTitle("Gone")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.accessibilityIdentifier("gone-cancel") }
                ToolbarItem(placement: .confirmationAction) { Button("Save", action: save).fontWeight(.semibold)
                    .disabled(how == .sold && !soldFor.trimmingCharacters(in: .whitespaces).isEmpty && Money.parse(soldFor) == nil)
                    .accessibilityIdentifier("gone-save") }
            }
            .onAppear {
                if let g = thing.gone {
                    day = Day.date(g.on) ?? Date(); how = g.how
                    soldFor = g.soldFor.map { String(Int($0.rounded())) } ?? ""
                }
            }
        }
    }

    private func save() {
        thing.gone = GoneMark(on: Day.text(day), how: how, soldFor: how == .sold ? Money.parse(soldFor) : nil)
        dismiss()
    }
}

// MARK: - Lent

struct LentSheet: View {
    @Binding var thing: Thing
    @Environment(\.dismiss) private var dismiss
    @State private var to = ""
    @State private var day = Date()

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("To whom", text: $to).textInputAutocapitalization(.words).accessibilityIdentifier("lent-to")
                    DatePicker("Since", selection: $day, in: ...Date(), displayedComponents: .date).accessibilityIdentifier("lent-since")
                } header: { PartHeading(text: "Lent out", colour: Theme.lent) }
                if thing.lent != nil {
                    Section {
                        Button { thing.lent = nil; dismiss() } label: { Label("Back home", systemImage: "house") }
                            .buttonStyle(MainButtonStyle(colour: Theme.lent))
                            .listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
                            .accessibilityIdentifier("lent-back-home")
                    }
                }
            }
            .navigationTitle("Lent")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.accessibilityIdentifier("lent-cancel") }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        thing.lent = LentMark(to: to.trimmingCharacters(in: .whitespaces), on: Day.text(day)); dismiss()
                    }
                    .fontWeight(.semibold).disabled(to.trimmingCharacters(in: .whitespaces).isEmpty).accessibilityIdentifier("lent-save")
                }
            }
            .onAppear { if let l = thing.lent { to = l.to; day = Day.date(l.on) ?? Date() } }
        }
    }
}

// MARK: - Sell (Blocket)

struct SellAdPage: View {
    let thing: Thing
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var price = ""
    @State private var text = ""
    @State private var copied = false

    private var full: String { "\(title)\n\(price) kr\n\n\(text)" }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Title", text: $title).accessibilityIdentifier("sell-title")
                    HStack {
                        Text("Price")
                        TextField("0", text: $price).keyboardType(.numberPad).multilineTextAlignment(.trailing).accessibilityIdentifier("sell-price")
                        Text("kr").foregroundStyle(.secondary)
                    }
                } header: { PartHeading(text: "The ad", colour: Theme.money) }
                Section {
                    TextEditor(text: $text).frame(minHeight: 180).accessibilityIdentifier("sell-text")
                } header: { PartHeading(text: "Text (in Swedish)", colour: Theme.money) }
                Section {
                    HStack(spacing: 8) {
                        Button { UIPasteboard.general.string = full; copied = true } label: {
                            Label(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc")
                        }
                        .buttonStyle(MainButtonStyle(colour: Theme.money)).accessibilityIdentifier("sell-copy")
                        ShareLink(item: full) { Label("Share", systemImage: "square.and.arrow.up") }
                            .buttonStyle(MainButtonStyle(colour: Theme.money)).accessibilityIdentifier("sell-share")
                    }
                    .listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
                    if let url = URL(string: "https://www.blocket.se/annonser/ny") {
                        Link(destination: url) { Label("Open Blocket", systemImage: "safari") }.accessibilityIdentifier("sell-open-blocket")
                    }
                }
            }
            .navigationTitle("Sell")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() }.fontWeight(.semibold).accessibilityIdentifier("sell-done") }
            }
            .onAppear {
                guard title.isEmpty && text.isEmpty else { return }
                let ad = Letters.sellAd(thing, rates: RatesWatch.current)
                title = ad.title; price = String(ad.price); text = ad.text
            }
        }
    }
}

// MARK: - Claim letter

struct ClaimLetterPage: View {
    let thing: Thing
    @Environment(\.dismiss) private var dismiss
    @State private var problem = ""
    @State private var copied = false

    private var letter: String { Letters.claim(thing, problem: problem) }
    private var mailURL: URL? {
        var c = URLComponents(string: "mailto:")
        c?.queryItems = [URLQueryItem(name: "subject", value: "Reklamation: \(thing.brandModel.ifEmpty(thing.name))"),
                         URLQueryItem(name: "body", value: letter)]
        return c?.url
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    let until = Value.claimUntil(thing)
                    if !until.isEmpty, Day.today <= until {
                        Label("You can claim until \(Day.words(until))", systemImage: "checkmark.shield").foregroundStyle(Theme.done)
                            .accessibilityIdentifier("claim-until")
                    } else {
                        Label("The complaint time has ended", systemImage: "exclamationmark.triangle").foregroundStyle(Theme.late)
                            .accessibilityIdentifier("claim-ended")
                    }
                }
                Section {
                    TextField("What is wrong?", text: $problem, axis: .vertical).lineLimit(1...4).accessibilityIdentifier("claim-problem")
                } header: { PartHeading(text: "The problem (in Swedish if you can)", colour: Theme.lookAfter) }
                Section {
                    Text(letter).font(.footnote).textSelection(.enabled).accessibilityIdentifier("claim-letter")
                } header: { PartHeading(text: "The letter", colour: Theme.lookAfter) }
                Section {
                    HStack(spacing: 8) {
                        Button { UIPasteboard.general.string = letter; copied = true } label: {
                            Label(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc")
                        }
                        .buttonStyle(MainButtonStyle(colour: Theme.lookAfter)).accessibilityIdentifier("claim-copy")
                        ShareLink(item: letter) { Label("Share", systemImage: "square.and.arrow.up") }
                            .buttonStyle(MainButtonStyle(colour: Theme.lookAfter)).accessibilityIdentifier("claim-share")
                    }
                    .listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
                    if let url = mailURL {
                        Link(destination: url) { Label("Mail it", systemImage: "envelope") }.accessibilityIdentifier("claim-mail")
                    }
                }
            }
            .navigationTitle("Claim letter")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() }.fontWeight(.semibold).accessibilityIdentifier("claim-done") }
            }
        }
    }
}

// MARK: - Label with a QR code

private func qrImage(_ text: String) -> UIImage? {
    let f = CIFilter.qrCodeGenerator()
    f.message = Data(text.utf8); f.correctionLevel = "M"
    guard let out = f.outputImage?.transformed(by: CGAffineTransform(scaleX: 10, y: 10)),
          let cg = CIContext().createCGImage(out, from: out.extent) else { return nil }
    return UIImage(cgImage: cg)
}

private struct LabelCard: View {
    let name: String
    let code: String
    var body: some View {
        VStack(spacing: 6) {
            if let ui = qrImage(Labels.url(code)) {
                Image(uiImage: ui).interpolation(.none).resizable().scaledToFit().frame(width: 200, height: 200)
            }
            Text(name).font(.headline).foregroundStyle(.black).lineLimit(2).multilineTextAlignment(.center)
            Text(code).font(.system(.title3, design: .monospaced).bold()).foregroundStyle(.black)
        }
        .padding(16).frame(width: 260).background(Color.white)
    }
}

struct LabelPage: View {
    @Binding var thing: Thing
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss

    @MainActor private func rendered() -> UIImage? {
        let r = ImageRenderer(content: LabelCard(name: thing.name, code: thing.labelCode)); r.scale = 3
        return r.uiImage
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                if thing.labelCode.isEmpty {
                    ProgressView()
                } else {
                    LabelCard(name: thing.name, code: thing.labelCode)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.secondary.opacity(0.3)))
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("Label \(thing.labelCode) for \(thing.name)")
                        .accessibilityIdentifier("label-card")
                    Text("Stick it on the thing. Scanning it with the camera opens this page.")
                        .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center).padding(.horizontal)
                    HStack(spacing: 8) {
                        Button { printLabel() } label: { Label("Print", systemImage: "printer") }
                            .buttonStyle(MainButtonStyle(colour: Theme.rooms)).accessibilityIdentifier("label-print")
                        if let ui = rendered() {
                            ShareLink(item: Image(uiImage: ui), preview: SharePreview("Label \(thing.labelCode)", image: Image(uiImage: ui))) {
                                Label("Share", systemImage: "square.and.arrow.up")
                            }
                            .buttonStyle(MainButtonStyle(colour: Theme.rooms)).accessibilityIdentifier("label-share")
                        }
                    }
                    .padding(.horizontal)
                }
                Spacer(minLength: 0)
            }
            .padding(.top, 16)
            .frame(maxWidth: .infinity)
            .navigationTitle("Label")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() }.fontWeight(.semibold).accessibilityIdentifier("label-done") }
            }
            .onAppear { if thing.labelCode.isEmpty { thing.labelCode = Labels.newCode(store.data) } }
        }
    }

    @MainActor private func printLabel() {
        guard let img = rendered() else { return }
        let info = UIPrintInfo(dictionary: nil)
        info.outputType = .photo; info.jobName = "Label \(thing.labelCode)"
        let c = UIPrintInteractionController.shared
        c.printInfo = info; c.printingItem = img
        _ = c.present(animated: true)
    }
}

// MARK: - Look-alikes

struct LookAlikesPage: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        NavigationStack {
            let pairs = LookAlikes.pairs(store.data)
            ScrollView {
                VStack(spacing: Theme.gap) {
                    if pairs.isEmpty {
                        Text("No look-alikes.").font(.subheadline).foregroundStyle(.secondary).padding(.top, 20)
                            .accessibilityIdentifier("lookalikes-empty")
                    }
                    ForEach(Array(pairs.enumerated()), id: \.offset) { n, pair in
                        VStack(spacing: 8) {
                            HStack(alignment: .top, spacing: 10) {
                                column(pair.0); Divider(); column(pair.1)
                            }
                            HStack(spacing: 6) {
                                pill("Keep left", Theme.rooms, "lookalike-keep-left-\(n)") { merge(keep: pair.0, from: pair.1) }
                                pill("Keep right", Theme.rooms, "lookalike-keep-right-\(n)") { merge(keep: pair.1, from: pair.0) }
                                pill("Not the same", Theme.other, "lookalike-not-same-\(n)") { notSame(pair.0.id, pair.1.id) }
                            }
                        }
                        .padding(10)
                        .background(Theme.card(scheme), in: RoundedRectangle(cornerRadius: Theme.corner, style: .continuous))
                    }
                }
                .padding(Theme.edge)
            }
            .background(Theme.page(scheme))
            .navigationTitle("Look-alikes")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() }.fontWeight(.semibold).accessibilityIdentifier("lookalikes-done") }
            }
        }
    }

    private func column(_ t: Thing) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            ThingImage(thing: t, side: 56)
            Text(t.name).font(.subheadline.weight(.semibold)).lineLimit(2)
            if !t.brandModel.isEmpty { Text(t.brandModel).font(.caption).foregroundStyle(.secondary) }
            if !t.serial.isEmpty { Text("Serial \(t.serial)").font(.caption).foregroundStyle(.secondary) }
            Text(store.data.room(t.room)?.name ?? "No room yet").font(.caption).foregroundStyle(.secondary)
            if Day.date(t.bought) != nil { Text("Bought \(Day.words(t.bought))").font(.caption).foregroundStyle(.secondary) }
            Text("\(t.photos.count) photos · \(t.papers.count) papers").font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func pill(_ title: String, _ colour: Color, _ id: String, _ action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .font(.caption.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
            .frame(maxWidth: .infinity).padding(.vertical, 8)
            .background(colour, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .foregroundStyle(.white).buttonStyle(.plain).accessibilityIdentifier(id)
    }

    private func merge(keep: Thing, from: Thing) {
        store.update { LookAlikes.merge(keep: keep.id, from: from.id, in: &$0) }
    }

    private func notSame(_ a: String, _ b: String) {
        store.update { d in
            let now = Date.stamp
            for (x, y) in [(a, b), (b, a)] {
                guard let i = d.things.firstIndex(where: { $0.id == x }) else { continue }
                if !d.things[i].notSame.contains(y) { d.things[i].notSame.append(y) }
                d.things[i].meta.modifiedAt = now
            }
        }
    }
}

// MARK: - The price in kronor

struct KronorLine: View {
    let thing: Thing
    var body: some View {
        if Rates.code(thing.currency) != "SEK", let kr = Value.priceKr(thing, rates: RatesWatch.current) {
            Text("≈ \(Money.kr(kr)) today").font(.caption).foregroundStyle(.secondary).accessibilityIdentifier("kronor-line")
        }
    }
}

import SwiftUI
import UIKit
import PDFKit
import InventoryCore

// MARK: - Rates (kronor for foreign prices)

/// The day's rates: kept in UserDefaults, fetched once a day from frankfurter.app. Silent when it fails.
enum RatesWatch {
    private static let key = "ams.inventory.rates"
    private static let checkedKey = "ams.inventory.rates.checked"

    static var current: Rates {
        if let raw = UserDefaults.standard.data(forKey: key), let r = try? JSONDecoder().decode(Rates.self, from: raw) { return r }
        return .builtIn
    }

    static func sweep() async {
        let today = Day.today
        guard UserDefaults.standard.string(forKey: checkedKey) != today, let url = URL(string: "https://api.frankfurter.app/latest?from=SEK") else { return }
        do {
            let (data, response) = try await URLSession.shared.data(from: url)
            guard (response as? HTTPURLResponse)?.statusCode == 200, let rates = Rates.parse(data, day: today),
                  let raw = try? JSONEncoder().encode(rates) else { return }
            UserDefaults.standard.set(raw, forKey: key)
            UserDefaults.standard.set(today, forKey: checkedKey)
        } catch { return }
    }
}

// MARK: - Sharing

struct InvShareItem: Identifiable { let id = UUID(); let urls: [URL] }

struct InvShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController { UIActivityViewController(activityItems: items, applicationActivities: nil) }
    func updateUIViewController(_ c: UIActivityViewController, context: Context) {}
}

// MARK: - Yearly snapshots and the insurance PDF

enum Snapshots {
    /// Once a year the app keeps a copy of the whole list for the year that ended: a spreadsheet and the insurance PDF.
    /// Never over a file that is already there.
    @MainActor static func yearly(_ store: Store) {
        let today = Day.today
        guard let year = Int(today.prefix(4)), !store.data.owned.isEmpty else { return }
        let last = year - 1
        let dir = store.home.appendingPathComponent("Snapshots")
        let fm = FileManager.default
        let csvURL = dir.appendingPathComponent("Inventory \(last).csv")
        let pdfURL = dir.appendingPathComponent("Inventory \(last).pdf")
        let needCSV = !fm.fileExists(atPath: csvURL.path), needPDF = !fm.fileExists(atPath: pdfURL.path)
        guard needCSV || needPDF else { return }
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        if needCSV, let bytes = DataGuard.csv(store.data, today: today, rates: RatesWatch.current).data(using: .utf8) {
            try? bytes.write(to: csvURL, options: .withoutOverwriting)
        }
        if needPDF { try? pdf(store).write(to: pdfURL, options: .withoutOverwriting) }
    }

    /// The A4 insurance list: room by room with photos, then what went this year, then the receipts.
    @MainActor static func pdf(_ store: Store) -> Data {
        let today = Day.today
        let rates = RatesWatch.current
        let list = Insurance.list(store.data, today: today, rates: rates)
        let page = CGRect(x: 0, y: 0, width: 595, height: 842)
        let m: CGFloat = 40
        let width = page.width - 2 * m
        let renderer = UIGraphicsPDFRenderer(bounds: page)

        func load(_ name: String, side: CGFloat) -> UIImage? {
            guard let data = store.fileData(name) else { return nil }
            if name.lowercased().hasSuffix(".pdf") {
                return PDFDocument(data: data)?.page(at: 0)?.thumbnail(of: CGSize(width: 900, height: 1200), for: .mediaBox)
            }
            guard let full = UIImage(data: data) else { return nil }
            return full.preparingThumbnail(of: CGSize(width: side, height: side)) ?? full
        }

        var images: [String: UIImage] = [:]
        for t in list.groups.flatMap(\.things) + list.goneThisYear {
            if let f = t.photos.first, let i = load(f, side: 180) { images[f] = i }
            for p in t.papers where p.kind.isProof { if let i = load(p.file, side: 900) { images[p.file] = i } }
        }
        let cache = images
        nonisolated func image(_ name: String, side: CGFloat) -> UIImage? { cache[name] }
        return renderer.pdfData { ctx in 
            var y: CGFloat = 0
            func newPage() { ctx.beginPage(); y = m }
            func need(_ h: CGFloat) { if y + h > page.height - m { newPage() } }
            func line(_ s: String, size: CGFloat = 10, bold: Bool = false, colour: UIColor = .black, x: CGFloat = m, w: CGFloat = width, h: CGFloat? = nil) {
                let height = h ?? size + 4
                (s as NSString).draw(in: CGRect(x: x, y: y, width: w, height: height), withAttributes: pdfAttrs(size, bold: bold, colour))
            }
            func right(_ s: String, size: CGFloat = 10, bold: Bool = false) {
                let p = NSMutableParagraphStyle(); p.alignment = .right
                var a = pdfAttrs(size, bold: bold); a[.paragraphStyle] = p
                (s as NSString).draw(in: CGRect(x: m, y: y, width: width, height: size + 4), withAttributes: a)
            }
            func rule() {
                ctx.cgContext.setStrokeColor(UIColor.lightGray.cgColor); ctx.cgContext.setLineWidth(0.5)
                ctx.cgContext.move(to: CGPoint(x: m, y: y)); ctx.cgContext.addLine(to: CGPoint(x: m + width, y: y)); ctx.cgContext.strokePath()
            }
            func photo(_ name: String?, at rect: CGRect) {
                ctx.cgContext.saveGState()
                UIBezierPath(roundedRect: rect, cornerRadius: 6).addClip()
                UIColor(white: 0.93, alpha: 1).setFill(); UIRectFill(rect)
                if let name, let img = image(name, side: 180) {
                    let s = max(rect.width / img.size.width, rect.height / img.size.height)
                    let w = img.size.width * s, h = img.size.height * s
                    img.draw(in: CGRect(x: rect.midX - w / 2, y: rect.midY - h / 2, width: w, height: h))
                }
                ctx.cgContext.restoreGState()
            }
            func thingRow(_ t: Thing, gone: Bool) {
                need(68)
                photo(t.photos.first, at: CGRect(x: m, y: y, width: 60, height: 60))
                let x = m + 70, w = width - 70
                var ly = y
                func l(_ s: String, bold: Bool = false, size: CGFloat = 9.5) {
                    guard !s.isEmpty else { return }
                    (s as NSString).draw(in: CGRect(x: x, y: ly, width: w, height: size + 4), withAttributes: pdfAttrs(size, bold: bold))
                    ly += size + 4
                }
                l(t.name + (t.count > 1 ? "  ×\(t.count)" : ""), bold: true, size: 11)
                l([t.brandModel, t.serial.isEmpty ? "" : "Serial \(t.serial)"].filter { !$0.isEmpty }.joined(separator: "  ·  "))
                var buy: [String] = []
                if Day.date(t.bought) != nil { buy.append("Bought \(Day.words(t.bought))") }
                if !t.shop.isEmpty { buy.append(t.shop) }
                if let p = t.price, p > 0 { buy.append(Money.words(p, currency: t.currency)) }
                l(buy.joined(separator: "  ·  "))
                var val: [String] = []
                if gone, let g = t.gone {
                    val.append("\(g.how.word) \(Day.words(g.on))")
                    if let s = g.soldFor { val.append("for \(Money.kr(s))") }
                } else if let v = Value.today(t, today: today, rates: rates) { val.append("Value today \(Money.kr(v))") }
                if Day.date(t.warrantyUntil) != nil { val.append("Warranty until \(Day.words(t.warrantyUntil))") }
                l(val.joined(separator: "  ·  "))
                y += 68
            }

            newPage()
            line("Inventory for the insurance", size: 22, bold: true, h: 28); y += 30
            line(Day.words(today), size: 11, colour: .darkGray); y += 16
            line("\(list.count) things  ·  total value today \(Money.kr(list.total))", size: 12, bold: true); y += 26

            for g in list.groups {
                need(24 + 68)
                line(g.room, size: 14, bold: true, colour: UIColor(red: 0.09, green: 0.37, blue: 0.65, alpha: 1)); y += 20
                rule(); y += 6
                for t in g.things { thingRow(t, gone: false) }
                need(18); right("\(g.room) total: \(Money.kr(g.value))", bold: true); y += 24
            }

            if !list.goneThisYear.isEmpty {
                need(24 + 68)
                line("Gone this year", size: 14, bold: true, colour: UIColor(red: 0.44, green: 0.39, blue: 0.5, alpha: 1)); y += 20
                rule(); y += 6
                for t in list.goneThisYear { thingRow(t, gone: true) }
                y += 6
            }

            // The receipts, two to a page.
            var receipts: [(String, Paper)] = []
            for t in store.data.owned { for p in t.papers where p.kind.isProof { receipts.append((t.name, p)) } }
            let slot = (page.height - 2 * m) / 2
            for (i, r) in receipts.enumerated() {
                if i % 2 == 0 { newPage() }
                let top = m + CGFloat(i % 2) * slot
                (r.0 + "  ·  " + r.1.kind.word + "  ·  " + Day.words(r.1.at) as NSString)
                    .draw(in: CGRect(x: m, y: top, width: width, height: 16), withAttributes: pdfAttrs(10, bold: true))
                let box = CGRect(x: m, y: top + 20, width: width, height: slot - 34)
                if let img = image(r.1.file, side: 1400) {
                    let s = min(box.width / img.size.width, box.height / img.size.height, 1.5)
                    let w = img.size.width * s, h = img.size.height * s
                    img.draw(in: CGRect(x: box.midX - w / 2, y: box.minY, width: w, height: h))
                } else {
                    ("Not on this device yet." as NSString).draw(in: box, withAttributes: pdfAttrs(10, .gray))
                }
            }
        }
    }
}

// MARK: - The Papers tab

struct PapersScreen: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var ui: UIState
    @Environment(\.colorScheme) private var scheme
    @State private var share: InvShareItem?
    @State private var newBuy = ""
    @State private var viewing: Paper?
    @FocusState private var addFocus: Bool

    private var openBuy: [BuyLine] { store.data.liveBuy.filter { $0.done.isEmpty } }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button { makePDF() } label: { Label("Insurance PDF", systemImage: "doc.richtext") }
                        .buttonStyle(MainButtonStyle(colour: Theme.papers))
                        .listRowInsets(EdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12))
                        .listRowBackground(Color.clear)
                        .accessibilityIdentifier("papers-insurance-pdf")
                    Button { makeCSV() } label: { rowLabel("Spreadsheet (CSV)", "tablecells") }
                        .buttonStyle(.plain).listRowBackground(Theme.card(scheme)).accessibilityIdentifier("papers-csv")
                    NavigationLink { SnapshotsPage() } label: { rowLabel("Yearly snapshots", "calendar") }
                        .listRowBackground(Theme.card(scheme)).accessibilityIdentifier("papers-snapshots")
                } header: { PartHeading(text: "For the insurance", colour: Theme.papers) }

                Section {
                    ForEach(openBuy) { line in
                        HStack(spacing: 10) {
                            Button { tick(line) } label: {
                                Label("Bought", systemImage: "circle").font(.caption.weight(.semibold)).foregroundStyle(Theme.ink(Theme.papers, scheme))
                            }
                                .buttonStyle(.plain).accessibilityLabel("Bought: \(line.text)")
                                .accessibilityIdentifier("buy-tick-\(line.id)")
                            Text(line.text).font(.subheadline)
                            Spacer(minLength: 0)
                        }
                        .listRowBackground(Theme.card(scheme))
                        .swipeActions {
                            Button("Remove", role: .destructive) { store.remove(buyID: line.id) }.accessibilityIdentifier("buy-remove-\(line.id)")
                        }
                    }
                    HStack(spacing: 8) {
                        IconBadge(symbol: "cart", colour: Theme.papers, size: 30)
                        TextField("Add to To buy", text: $newBuy).font(.subheadline).focused($addFocus)
                            .submitLabel(.done).onSubmit(addBuy).accessibilityIdentifier("buy-field")
                        Button("Add", action: addBuy)
                            .font(.caption.weight(.semibold)).buttonStyle(.borderedProminent).buttonBorderShape(.capsule).controlSize(.small)
                            .tint(Theme.papers).disabled(newBuy.trimmingCharacters(in: .whitespaces).isEmpty)
                            .accessibilityIdentifier("buy-add")
                    }
                    .listRowBackground(Theme.card(scheme))
                } header: { PartHeading(text: "To buy", colour: Theme.papers) }

                allPapers
            }
            .environment(\.defaultMinListRowHeight, 10)
            .scrollContentBackground(.hidden)
            .background(Theme.page(scheme))
            .navigationTitle("Papers")
            .sheet(item: $share) { InvShareSheet(items: $0.urls) }
            .sheet(item: $viewing) { PaperSheet(paper: $0) }
        }
    }

    private func rowLabel(_ text: String, _ symbol: String) -> some View {
        HStack(spacing: 10) {
            IconBadge(symbol: symbol, colour: Theme.papers, size: 30)
            Text(text).font(.subheadline)
            Spacer(minLength: 0)
        }.contentShape(Rectangle())
    }

    // MARK: All papers

    @ViewBuilder private var allPapers: some View {
        let things = store.data.owned
        let all: [(Thing, Paper)] = things.flatMap { t in t.papers.map { (t, $0) } }
        ForEach(PaperKind.allCases, id: \.self) { kind in
            let rows = all.filter { $0.1.kind == kind }.sorted { $0.1.at > $1.1.at }
            if !rows.isEmpty {
                Section {
                    ForEach(rows, id: \.1.id) { t, p in
                        Button { viewing = p } label: {
                            HStack(spacing: 10) {
                                IconBadge(symbol: kind.symbol, colour: Theme.papers, size: 30)
                                Text(t.name).font(.subheadline)
                                Spacer(minLength: 0)
                                Text(Day.words(p.at)).font(.caption).foregroundStyle(.secondary)
                            }.contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).listRowBackground(Theme.card(scheme))
                        .accessibilityIdentifier("paper-row-\(p.id)")
                    }
                } header: { PartHeading(text: kind.word + (kind == .other ? "" : "s"), colour: Theme.papers) }
            }
        }
        if all.isEmpty {
            Section {
                Text("No papers yet. Add a receipt or a manual on a thing's page.").font(.footnote).foregroundStyle(.secondary)
                    .listRowBackground(Color.clear)
            } header: { PartHeading(text: "All papers", colour: Theme.papers) }
        }
    }

    // MARK: Actions

    private func makePDF() {
        let data = Snapshots.pdf(store)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Inventory \(Day.today).pdf")
        do { try data.write(to: url, options: .atomic); share = InvShareItem(urls: [url]) }
        catch { ui.say("The PDF could not be made.", colour: Theme.warn) }
    }

    private func makeCSV() {
        let text = DataGuard.csv(store.data, today: Day.today, rates: RatesWatch.current)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Inventory \(Day.today).csv")
        do { try Data(text.utf8).write(to: url, options: .atomic); share = InvShareItem(urls: [url]) }
        catch { ui.say("The spreadsheet could not be made.", colour: Theme.warn) }
    }

    private func addBuy() {
        let t = newBuy.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { return }
        store.save(BuyLine(text: t))
        newBuy = ""
    }

    private func tick(_ line: BuyLine) {
        let today = Day.today
        store.update { d in
            guard let i = d.buy.firstIndex(where: { $0.id == line.id }) else { return }
            d.buy[i].done = today; d.buy[i].meta.modifiedAt = .stamp
        }
        var oldLast: String?
        if !line.thing.isEmpty, !line.part.isEmpty {
            oldLast = store.thing(line.thing)?.parts.first(where: { $0.id == line.part })?.last
            store.change(line.thing) { t in if let i = t.parts.firstIndex(where: { $0.id == line.part }) { t.parts[i].last = today } }
        }
        ui.say("Bought: \(line.text)", colour: Theme.papers) {
            store.update { d in
                guard let i = d.buy.firstIndex(where: { $0.id == line.id }) else { return }
                d.buy[i].done = ""; d.buy[i].meta.modifiedAt = .stamp
            }
            if let old = oldLast {
                store.change(line.thing) { t in if let i = t.parts.firstIndex(where: { $0.id == line.part }) { t.parts[i].last = old } }
            }
        }
    }
}

/// A paper, big: a photo or a PDF.
private struct PaperSheet: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    let paper: Paper
    var body: some View {
        NavigationStack {
            Group {
                if paper.isPDF, let url = store.fileURL(paper.file) { PDFViewer(url: url) }
                else { ScrollView { FilePicture(name: paper.file).padding() } }
            }
            .navigationTitle(paper.kind.word)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() }.fontWeight(.semibold).accessibilityIdentifier("paper-done") }
            }
        }
    }
}


/// The yearly copies kept in the Snapshots folder; a tap shares one.
struct SnapshotsPage: View {
    @EnvironmentObject var store: Store
    @Environment(\.colorScheme) private var scheme
    @State private var files: [URL] = []

    var body: some View {
        List {
            if files.isEmpty {
                Text("No snapshots yet. The first one is made on 1 January for the year that ended.")
                    .font(.footnote).foregroundStyle(.secondary).listRowBackground(Color.clear)
            }
            ForEach(files, id: \.self) { url in
                ShareLink(item: url) {
                    HStack(spacing: 10) {
                        IconBadge(symbol: url.pathExtension.lowercased() == "pdf" ? "doc.richtext" : "tablecells", colour: Theme.papers, size: 30)
                        Text(url.lastPathComponent).font(.subheadline).foregroundStyle(.primary)
                        Spacer(minLength: 0)
                        if let d = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate {
                            Text(Day.words(Day.text(d))).font(.caption).foregroundStyle(.secondary)
                        }
                        Image(systemName: "square.and.arrow.up").font(.footnote).foregroundStyle(Theme.papers)
                    }
                }
                .listRowBackground(Theme.card(scheme))
                .accessibilityIdentifier("snapshot-\(url.lastPathComponent)")
            }
        }
        .environment(\.defaultMinListRowHeight, 10)
        .scrollContentBackground(.hidden)
        .background(Theme.page(scheme))
        .navigationTitle("Yearly snapshots")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            let dir = store.home.appendingPathComponent("Snapshots")
            files = ((try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.contentModificationDateKey])) ?? [])
                .filter { !$0.lastPathComponent.hasPrefix(".") }
                .sorted { $0.lastPathComponent > $1.lastPathComponent }
        }
    }
}

private func pdfAttrs(_ size: CGFloat, bold: Bool = false, _ colour: UIColor = .black) -> [NSAttributedString.Key: Any] {
    let p = NSMutableParagraphStyle(); p.lineBreakMode = .byTruncatingTail
    return [.font: UIFont.systemFont(ofSize: size, weight: bold ? .bold : .regular), .foregroundColor: colour, .paragraphStyle: p]
}

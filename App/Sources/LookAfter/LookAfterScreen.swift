import SwiftUI
import InventoryCore

private struct PickID: Identifiable { let id: String }

/// Look after: claim-ready, then everything due in the next 30 days.
struct LookAfterScreen: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var ui: UIState
    @ObservedObject private var reminderState = ReminderState.shared
    @Environment(\.colorScheme) private var scheme
    @State private var showClaim = false
    @State private var showCheck = false

    private struct Bucket { var title: String; var colour: Color; var rows: [(n: Int, item: LookAfterItem)] }

    var body: some View {
        let today = Day.today
        let items = LookAfter.items(store.data)
        let weekEnd = Day.adding(today, days: 7) ?? today
        let numbered = items.enumerated().map { (n: $0.offset, item: $0.element) }
        let groups = [
            Bucket(title: "Overdue", colour: Theme.late, rows: numbered.filter { $0.item.day < today }),
            Bucket(title: "This week", colour: Theme.lookAfter, rows: numbered.filter { $0.item.day >= today && $0.item.day <= weekEnd }),
            Bucket(title: "Later", colour: Theme.lookAfter, rows: numbered.filter { $0.item.day > weekEnd }),
        ].filter { !$0.rows.isEmpty }
        NavigationStack {
            List {
                claimCard.listRowBackground(Color.clear)
                NavigationLink { PapersScreen() } label: {
                    HStack(spacing: 10) {
                        IconBadge(symbol: "doc.text.fill", colour: Theme.papers, size: 44)
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Papers and insurance").font(.headline)
                            Text("Receipts, manuals, the insurance PDF, To buy").font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                }
                .listRowBackground(Color.clear).accessibilityIdentifier("lookafter-papers")
                if let problem = reminderState.problem {
                    Text(problem).font(.footnote.weight(.semibold)).foregroundStyle(Theme.warn)
                        .listRowBackground(Color.clear).accessibilityIdentifier("lookafter-reminders-problem")
                }
                if groups.isEmpty {
                    Text("Nothing needs you in the next 30 days.")
                        .font(.subheadline).foregroundStyle(.secondary)
                        .listRowBackground(Color.clear).accessibilityIdentifier("lookafter-empty")
                }
                ForEach(groups, id: \.title) { g in
                    Section {
                        ForEach(g.rows, id: \.item.id) { row in
                            itemRow(row.item, n: row.n, today: today).listRowBackground(Color.clear)
                        }
                    } header: {
                        PartHeading(text: g.title, colour: g.colour)
                    }
                }
            }
            .listStyle(.plain)
            .environment(\.defaultMinListRowHeight, 10)
            .scrollContentBackground(.hidden)
            .background(Theme.page(scheme))
            .navigationTitle("Look after")
            .navigationDestination(isPresented: $showClaim) { ClaimReadyPage() }
            .navigationDestination(isPresented: $showCheck) { QuarterlyCheckPage() }
        }
    }

    // MARK: Claim-ready card

    private var claimCard: some View {
        let own = store.data.owned
        let percent = ClaimReady.percent(own)
        let missing = own.filter { !ClaimReady.missing($0).isEmpty }.count
        return Button { showClaim = true } label: {
            HStack(spacing: 12) {
                ZStack {
                    Circle().stroke(Theme.done.opacity(0.2), lineWidth: 6)
                    Circle().trim(from: 0, to: CGFloat(percent) / 100).stroke(Theme.done, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    Text("\(percent)%").font(.subheadline.bold())
                }
                .frame(width: 52, height: 52)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Claim-ready").font(.headline)
                    Text(missing == 0 ? "Every thing has a photo, a receipt and a serial number."
                         : "\(missing) \(missing == 1 ? "thing misses" : "things miss") a photo, receipt or serial number")
                        .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("lookafter-claimready")
    }

    // MARK: Rows

    private func dayWords(_ day: String, today: String) -> String {
        guard let n = Day.between(today, day) else { return Day.words(day) }
        if n < 0 { return n == -1 ? "1 day late" : "\(-n) days late" }
        if n == 0 { return "Today" }
        if n == 1 { return "Tomorrow" }
        if n < 7 { return "In \(n) days" }
        return Day.words(day)
    }

    private func itemRow(_ item: LookAfterItem, n: Int, today: String) -> some View {
        HStack(spacing: 8) {
            Button { rowTapped(item) } label: {
                HStack(spacing: 10) {
                    IconBadge(symbol: item.kind.symbol, colour: Theme.lookAfter, size: 44)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(item.text).font(.subheadline).multilineTextAlignment(.leading)
                        Text(dayWords(item.day, today: today)).font(.caption)
                            .foregroundStyle(item.day < today ? Theme.late : .secondary)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("lookafter-row-\(n)")
            actionButton(item).accessibilityIdentifier("lookafter-done-\(n)")
        }
    }

    private func rowTapped(_ item: LookAfterItem) {
        if item.kind == .check { showCheck = true } else if !item.thing.isEmpty { ui.open(item.thing, store: store) }
    }

    private func tail(_ item: LookAfterItem, prefix: String) -> String { String(item.id.dropFirst(prefix.count)) }

    @ViewBuilder private func actionButton(_ item: LookAfterItem) -> some View {
        switch item.kind {
        case .care:
            small("Done today") {
                let cid = tail(item, prefix: "care-\(item.thing)-")
                store.change(item.thing) { t in if let i = t.care.firstIndex(where: { $0.id == cid }) { t.care[i].last = Day.today } }
            }
        case .part:
            let pid = tail(item, prefix: "part-\(item.thing)-")
            if store.data.liveBuy.contains(where: { $0.thing == item.thing && $0.part == pid && $0.done.isEmpty }) {
                Label("On To buy", systemImage: "checkmark").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            } else {
                small("On To buy") {
                    store.save(BuyLine(text: item.text, thing: item.thing, part: pid))
                    ui.say("Added to To buy.", colour: Theme.lookAfter)
                }
            }
        case .lent:
            small("Back home") { store.change(item.thing) { $0.lent = nil } }
        case .warranty, .complaint:
            small("Open") { ui.open(item.thing, store: store) }
        case .check:
            small("Check") { showCheck = true }
        }
    }

    private func small(_ title: String, _ action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .font(.caption.weight(.semibold))
            .buttonStyle(.borderedProminent).buttonBorderShape(.capsule).controlSize(.small)
            .tint(Theme.tint(Theme.lookAfter))
    }
}

// MARK: - Things that miss something for a claim

struct ClaimReadyPage: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var ui: UIState
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let list = store.data.owned.filter { !ClaimReady.missing($0).isEmpty }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        List {
            if list.isEmpty {
                Text("Every thing is claim-ready.").font(.subheadline).foregroundStyle(.secondary).listRowBackground(Color.clear)
            }
            ForEach(Array(list.enumerated()), id: \.element.id) { n, t in
                Button { ui.open(t.id, store: store) } label: {
                    HStack(spacing: 10) {
                        ThingImage(thing: t, side: 40)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(t.name).font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                            HStack(spacing: 4) {
                                ForEach(ClaimReady.missing(t), id: \.self) { m in
                                    Text("No \(m.word)").font(.caption2.weight(.semibold))
                                        .padding(.horizontal, 6).padding(.vertical, 2)
                                        .background(Theme.wash(Theme.lookAfter, scheme), in: Capsule())
                                        .foregroundStyle(Theme.ink(Theme.lookAfter, scheme))
                                }
                            }
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .listRowBackground(Color.clear)
                .accessibilityIdentifier("claimready-row-\(n)")
            }
        }
        .environment(\.defaultMinListRowHeight, 10)
        .scrollContentBackground(.hidden)
        .background(Theme.page(scheme))
        .navigationTitle("Claim-ready")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - The quarterly check

struct QuarterlyCheckPage: View {
    @EnvironmentObject var store: Store
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dismiss) private var dismiss
    @State private var gone: PickID?

    var body: some View {
        let list = Quarter.notLookedAt(store.data, today: Day.today)
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        List {
            if list.isEmpty {
                Text("Everything was looked at this quarter.").font(.subheadline).foregroundStyle(.secondary).listRowBackground(Color.clear)
            }
            ForEach(Array(list.enumerated()), id: \.element.id) { n, t in
                HStack(spacing: 10) {
                    ThingImage(thing: t, side: 40)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(t.name).font(.subheadline.weight(.semibold))
                        Text(store.data.room(t.room)?.name ?? "No room yet").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    Button("Gone…") { gone = PickID(id: t.id) }
                        .font(.caption.weight(.semibold)).buttonStyle(.bordered).buttonBorderShape(.capsule).controlSize(.small)
                        .tint(Theme.tint(Theme.lookAfter)).accessibilityIdentifier("check-gone-\(n)")
                    Button("Still here") { store.change(t.id) { $0.lookedAt = Day.today } }
                        .font(.caption.weight(.semibold)).buttonStyle(.borderedProminent).buttonBorderShape(.capsule).controlSize(.small)
                        .tint(Theme.lookAfter).accessibilityIdentifier("check-still-\(n)")
                }
                .listRowBackground(Color.clear)
            }
        }
        .environment(\.defaultMinListRowHeight, 10)
        .scrollContentBackground(.hidden)
        .background(Theme.page(scheme))
        .navigationTitle("Quarterly check")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Done") { dismiss() }.fontWeight(.semibold).accessibilityIdentifier("check-done")
            }
        }
        .sheet(item: $gone) { p in
            GoneSheet(thing: Binding(
                get: { store.thing(p.id) ?? Thing(name: "") },
                set: { t in if store.thing(t.id) != nil { store.save(t) } }))   // never saves a blank thing
        }
    }
}

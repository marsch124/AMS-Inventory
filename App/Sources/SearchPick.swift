import SwiftUI

// SearchPick 1.1.1 (1 Jan 2027) — the one list every app picks from when there can be many names: search on top, ready to
// type in, never a menu longer than the screen. Master copy: AMS-Claude-Rules/SearchPick. Copied whole into each app; needs
// nothing else. iOS 17 / macOS 14 and later.

/// One thing to pick. `id` must be unique in the list.
struct PickItem<ID: Hashable>: Identifiable, Equatable {
    let id: ID
    var name: String
    /// A quiet second line (a category, a date); searched too, after the name.
    var detail = ""
    /// Heading it stands under while nothing is typed. Items of one section must follow each other.
    var section = ""
    /// SF Symbol in front of the name.
    var symbol: String? = nil
    /// "None", "Ask me each time", "Inbox": always on top, and gone while something is typed unless it matches.
    var pinned = false
}

/// The words on the list. English unless the app says otherwise.
struct PickWords {
    var search = "Search by name", cancel = "Cancel", done = "Done", choose = "Choose\u{2026}", clear = "Clear"
    var empty = "Nothing here yet."
    var nothing: (String) -> String = { "Nothing has \u{201C}\($0)\u{201D} in it." }
    var add: (String) -> String = { "Add \u{201C}\($0)\u{201D}" }
    static let english = PickWords()
    static let swedish = PickWords(search: "S\u{F6}k p\u{E5} namn", cancel: "Avbryt", done: "Klar", choose: "V\u{E4}lj\u{2026}", clear: "Rensa",
                                   empty: "Inget h\u{E4}r \u{E4}nnu.", nothing: { "Inget med \u{201D}\($0)\u{201D}." }, add: { "L\u{E4}gg till \u{201D}\($0)\u{201D}" })
}

/// The names made ready for searching once, so a key press only compares.
struct PickIndex<ID: Hashable> {
    private let rows: [(item: PickItem<ID>, name: String, rest: String)]
    private let resting: [PickItem<ID>]
    init(_ all: [PickItem<ID>]) {
        rows = all.map { item in
            let name = PickSearch.fold(item.name)
            return (item, name, item.detail.isEmpty && item.section.isEmpty ? name : name + " " + PickSearch.fold(item.detail) + " " + PickSearch.fold(item.section))
        }
        resting = all.filter(\.pinned) + all.filter { !$0.pinned }
    }
    /// Every typed word must be in the name, the detail or the section. The very name typed comes first, then names that
    /// begin with it, then names with a word that begins with it, then other names, then the ones found by detail or section only.
    /// Within each group the given order stays. Capitals, accents and the kind of apostrophe do not matter.
    func hits(_ typed: String) -> [PickItem<ID>] {
        let q = PickSearch.fold(typed)
        guard !q.isEmpty else { return resting }
        let words = q.split(whereSeparator: \.isWhitespace).map(String.init)
        var groups: [[PickItem<ID>]] = [[], [], [], [], []]
        for (item, name, rest) in rows {
            if words.allSatisfy(name.contains) {
                if name == q { groups[0].append(item) }
                else if name.hasPrefix(q) { groups[1].append(item) }
                else if name.split(whereSeparator: { !($0.isLetter || $0.isNumber) }).contains(where: { $0.hasPrefix(words[0]) }) { groups[2].append(item) }
                else { groups[3].append(item) }
            } else if words.allSatisfy(rest.contains) { groups[4].append(item) }
        }
        return groups.flatMap { $0 }
    }
}

enum PickSearch {
    static func hits<ID>(_ typed: String, in all: [PickItem<ID>]) -> [PickItem<ID>] { PickIndex(all).hits(typed) }
    /// The item whose name IS what was typed; only capitals do not matter ("M\u{E5}l" is not "Mal").
    static func exact<ID>(_ typed: String, in all: [PickItem<ID>]) -> PickItem<ID>? {
        let t = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? nil : all.first { $0.name.trimmingCharacters(in: .whitespacesAndNewlines).caseInsensitiveCompare(t) == .orderedSame }
    }
    /// The name a new entry would get, or nil when nothing is typed or that name is there already.
    static func newName<ID>(_ typed: String, in all: [PickItem<ID>]) -> String? {
        let t = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty || exact(t, in: all) != nil ? nil : t
    }
    static func fold(_ s: String) -> String {
        s.precomposedStringWithCompatibilityMapping.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .replacingOccurrences(of: "\u{2019}", with: "'").replacingOccurrences(of: "\u{2018}", with: "'")
            .replacingOccurrences(of: "\u{F8}", with: "o").replacingOccurrences(of: "\u{E6}", with: "ae")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// The button that shows what is chosen and opens the list. Takes the place of a `Picker` or `Menu`.
struct SearchPickButton<ID: Hashable>: View {
    /// The name of the row in a form; nil where the page writes the name itself.
    var title: String? = nil
    let items: [PickItem<ID>]
    let chosen: Set<ID>
    /// Tick several: the list stays open, `pick` is called for each tap (the caller adds or removes).
    var several = false
    /// Shown instead of the chosen names ("3 tags"), or when nothing is chosen.
    var label: String? = nil
    var tint: Color = .accentColor
    var words = PickWords.english
    /// Identifier of the button; the list uses `<key>-search`, `<key>-none`, `<key>-cancel`, `<key>-add`, `<key>-row-<name>`.
    let key: String
    /// Tells the page around it that the list is open, so Escape and Enter there wait for the list.
    var isOpen: Binding<Bool>? = nil
    /// Takes a name that is not in the list yet; nil = no new names here.
    var add: ((String) -> Void)? = nil
    /// True when the pick opens something of its own (an alert, another page): it then runs once the list is gone.
    var afterClose = false
    let pick: (ID) -> Void
    @State private var open = false
    /// The page has been told "open". Kept apart from `open`: a pick can take this button away in the same moment it closes the list.
    @State private var told = false
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        opener
            .accessibilityIdentifier(key)
            .searchPick(isPresented: $open, items: items, chosen: chosen, several: several, tint: tint, words: words, key: key, afterClose: afterClose, add: add, pick: pick)
            .onChange(of: open) { _, o in told = o; if let isOpen, isOpen.wrappedValue != o { isOpen.wrappedValue = o } }
            .onChange(of: isOpen?.wrappedValue ?? open) { was, now in if was, !now { open = false } }
            .onDisappear { if open || told { told = false; isOpen?.wrappedValue = false } }
    }

    @ViewBuilder private var opener: some View {
        #if os(macOS)
        if let title { LabeledContent(title) { bare } } else { bare }
        #else
        Button { open = true } label: {
            let side = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(spacing: 8))
            side {
                if let title { Text(title).foregroundStyle(Color.primary); Spacer(minLength: 8) }
                value.foregroundStyle(tint)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .accessibilityLabel([title, shown].compactMap { $0 }.joined(separator: ", "))
        #endif
    }

    #if os(macOS)
    private var bare: some View {
        Button { open = true } label: { value }.buttonStyle(.bordered).accessibilityLabel([title, shown].compactMap { $0 }.joined(separator: ", "))
    }
    #endif

    private var shown: String {
        if let label { return label }
        let names = items.filter { chosen.contains($0.id) }.map(\.name)
        return names.isEmpty ? words.choose : names.count > 3 ? names.prefix(2).joined(separator: ", ") + " +\(names.count - 2)" : names.joined(separator: ", ")
    }

    private var value: some View {
        HStack(spacing: 5) {
            Text(shown).lineLimit(title == nil ? 1 : 2).multilineTextAlignment(.trailing).truncationMode(.tail)
            Image(systemName: "chevron.up.chevron.down").imageScale(.small).opacity(0.6)
        }
    }
}

extension View {
    /// Opens the list from anywhere: a line "Move to\u{2026}" in a menu sets `isPresented`. Popover on Mac and iPad, sheet on iPhone.
    /// Picking what is chosen already changes nothing (as in Apple's Picker).
    func searchPick<ID: Hashable>(isPresented: Binding<Bool>, items: @autoclosure @escaping () -> [PickItem<ID>], chosen: Set<ID> = [], several: Bool = false,
                                  tint: Color = .accentColor, words: PickWords = .english, key: String, afterClose: Bool = false,
                                  add: ((String) -> Void)? = nil, pick: @escaping (ID) -> Void) -> some View {
        modifier(SearchPickPresenter(open: isPresented, items: items, chosen: chosen, several: several, tint: tint, words: words, key: key,
                                     afterClose: afterClose, add: add, pick: pick))
    }
}

private struct SearchPickPresenter<ID: Hashable>: ViewModifier {
    @Binding var open: Bool
    let items: () -> [PickItem<ID>]
    let chosen: Set<ID>, several: Bool, tint: Color, words: PickWords, key: String, afterClose: Bool
    let add: ((String) -> Void)?
    let pick: (ID) -> Void
    @State private var waiting: (() -> Void)?

    func body(content: Content) -> some View {
        content.popover(isPresented: $open) {
            SearchPickList(items: items(), chosen: chosen, several: several, tint: tint, words: words, key: key,
                           add: add.map { add in { name in run { add(name) } } }, pick: { id in run { pick(id) } }, close: { open = false })
                .presentationCompactAdaptation(.sheet)
                .onDisappear { if let w = waiting { waiting = nil; DispatchQueue.main.async(execute: w) } }
        }
    }
    /// A second Enter or tap while the list closes does nothing.
    private func run(_ act: @escaping () -> Void) {
        guard open else { return }
        if several { act() } else if afterClose { waiting = act; open = false } else { act(); open = false }
    }
}

/// Search on top, ready to type in. With keys: arrows and Enter; Escape closes.
struct SearchPickList<ID: Hashable>: View {
    let items: [PickItem<ID>]
    let chosen: Set<ID>
    var several = false
    var tint: Color = .accentColor
    var words = PickWords.english
    let key: String
    var add: ((String) -> Void)? = nil
    let pick: (ID) -> Void
    let close: () -> Void
    @Environment(\.colorScheme) private var scheme
    @State private var typed = ""
    /// The row Enter takes. None until something is typed or an arrow is pressed, so a stray Enter picks nothing.
    @State private var marked: ID?
    @State private var byArrow = false
    @State private var addMarked = false
    @State private var index: PickIndex<ID>?
    @State private var hits: [PickItem<ID>] = []
    @State private var fresh: String?
    @FocusState private var focused: Bool

    private var searching: Bool { !PickSearch.fold(typed).isEmpty }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                field
                #if os(iOS)
                Button(several ? words.done : words.cancel) { close() }.tint(tint).keyboardShortcut(.cancelAction).accessibilityIdentifier(key + "-cancel")
                #else
                if several { Button(words.done) { close() }.accessibilityIdentifier(key + "-cancel") }
                #endif
            }
            .padding(10)
            Divider()
            if let fresh, let add {
                Button { take(fresh, add) } label: {
                    Label(words.add(fresh), systemImage: "plus.circle").foregroundStyle(tint)
                        .frame(maxWidth: .infinity, minHeight: rowHeight, alignment: .leading).padding(.horizontal, 14)
                        .background(addMarked ? tint.opacity(0.18) : .clear).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityIdentifier(key + "-add")
                Divider()
            }
            if index == nil {
                Spacer(minLength: 0)
            } else if hits.isEmpty {
                Text(items.isEmpty && !searching ? words.empty : words.nothing(typed.trimmingCharacters(in: .whitespaces)))
                    .foregroundStyle(.secondary).padding(16).accessibilityIdentifier(key + "-none")
                Spacer(minLength: 0)
            } else {
                ScrollViewReader { reader in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            ForEach(Array(hits.enumerated()), id: \.element.id) { i, item in
                                VStack(alignment: .leading, spacing: 0) {
                                    if !searching, !item.section.isEmpty, i == 0 || hits[i - 1].section != item.section {
                                        Text(item.section).font(.subheadline.weight(.semibold)).foregroundStyle(tint)
                                            .padding(.horizontal, 14).padding(.top, 8).padding(.bottom, 2).accessibilityAddTraits(.isHeader)
                                    }
                                    row(item)
                                }
                                .id(item.id)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                    .onChange(of: marked) { _, m in if let m { reader.scrollTo(m) } }
                    .onAppear { if !searching, let c = hits.first(where: { chosen.contains($0.id) }) { reader.scrollTo(c.id, anchor: .center) } }
                    .id(typed)   // every new search starts at the top
                }
            }
        }
        #if os(macOS)
        .frame(width: 340, height: 400)
        .onExitCommand { close() }
        #else
        .frame(minWidth: 320, idealWidth: 360, idealHeight: 480)
        #endif
        .onAppear { focused = true; if index == nil { index = PickIndex(items); find() } }
        .onChange(of: items) { _, now in index = PickIndex(now); find(keep: true) }
        .onChange(of: typed) { _, _ in find() }
    }

    private func find(keep: Bool = false) {
        hits = index?.hits(typed) ?? []
        fresh = add == nil ? nil : PickSearch.newName(typed, in: items)
        if keep, !addMarked, let m = marked, hits.contains(where: { $0.id == m }) { return }
        byArrow = false
        // Ticking several with new names allowed (tags): Enter on "Boat" adds Boat, it never takes "Boat trip"; the Add line is marked.
        addMarked = several && fresh != nil
        marked = !searching || addMarked ? nil : several && add != nil ? PickSearch.exact(typed, in: hits)?.id : hits.first?.id
    }

    private func enter() {
        if addMarked, let fresh, let add { take(fresh, add); return }
        if let m = marked, hits.contains(where: { $0.id == m }) {
            // Enter on a name that is ticked already keeps it; only an arrow onto the row, or a tap, unticks.
            if several, !byArrow, chosen.contains(m) { typed = ""; return }
            choose(m); if several, !byArrow { typed = "" }
        } else if let fresh, let add { take(fresh, add) }
    }

    private func choose(_ id: ID) { if !several, chosen.contains(id) { close() } else { pick(id) } }

    /// While a word is being put together (Chinese, Japanese) the arrows belong to that.
    private var composing: Bool {
        #if os(macOS)
        (NSApp.keyWindow?.firstResponder as? NSTextView)?.hasMarkedText() == true
        #else
        false
        #endif
    }

    private var field: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
            TextField(words.search, text: $typed, prompt: Text(words.search))
                .textFieldStyle(.plain).autocorrectionDisabled().focused($focused)
                .onSubmit { enter(); if several { focused = true } }
                .submitScope()   // the page's own "Enter = save" never hears this one
                .onKeyPress(.downArrow) { composing ? .ignored : move(1) }
                .onKeyPress(.upArrow) { composing ? .ignored : move(-1) }
                .accessibilityIdentifier(key + "-search")
            if !typed.isEmpty {
                Button { typed = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary).contentShape(Rectangle()) }
                    .buttonStyle(.plain).accessibilityLabel(words.clear)
            }
        }
        .padding(.horizontal, 8).padding(.vertical, 5)
        .background {
            RoundedRectangle(cornerRadius: 7).fill(scheme == .dark ? Color.white.opacity(0.10) : Color.white)
                .contentShape(Rectangle()).onTapGesture { focused = true }.accessibilityHidden(true)
        }
        .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Color.primary.opacity(scheme == .dark ? 0.38 : 0.28)).allowsHitTesting(false))
    }

    private var rowHeight: CGFloat {
        #if os(macOS)
        26
        #else
        44
        #endif
    }

    private func row(_ item: PickItem<ID>) -> some View {
        let on = chosen.contains(item.id)
        // While searching the headings are gone, so the row says where it belongs.
        let second = [item.detail, searching ? item.section : ""].filter { !$0.isEmpty }.joined(separator: " \u{00B7} ")
        return Button { choose(item.id) } label: {
            HStack(spacing: 8) {
                if several { Image(systemName: on ? "checkmark.square.fill" : "square").foregroundStyle(on ? tint : Color.secondary).accessibilityHidden(true) }
                if let s = item.symbol { Image(systemName: s).foregroundStyle(tint).frame(minWidth: 20).accessibilityHidden(true) }
                VStack(alignment: .leading, spacing: 0) {
                    Text(item.name).lineLimit(2).multilineTextAlignment(.leading)
                    if !second.isEmpty { Text(second).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                }
                Spacer(minLength: 8)
                if on, !several { Image(systemName: "checkmark").foregroundStyle(tint).accessibilityHidden(true) }
            }
            .padding(.horizontal, 10).padding(.vertical, 3)
            .frame(minHeight: rowHeight)
            .background(marked == item.id && !addMarked ? tint.opacity(0.18) : .clear, in: RoundedRectangle(cornerRadius: 6))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 4)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier(key + "-row-" + item.name)
    }

    private func take(_ name: String, _ add: (String) -> Void) {
        add(name)
        if several { typed = "" } else { close() }
    }

    private func move(_ step: Int) -> KeyPress.Result {
        let now = addMarked ? -1 : hits.firstIndex { $0.id == marked }
        let top = fresh == nil ? 0 : -1   // the "Add" line stands above the first row
        let next = now.map { min(max($0 + step, top), hits.count - 1) } ?? (step > 0 ? 0 : hits.count - 1)
        byArrow = true
        if next < 0 { addMarked = fresh != nil; if let fresh, addMarked { say(words.add(fresh)) } }
        else if next < hits.count { addMarked = false; marked = hits[next].id; say(hits[next].name) }
        return .handled
    }
    /// The cursor stays in the search box, so VoiceOver is told which row the arrows are on.
    private func say(_ s: String) { AccessibilityNotification.Announcement(s).post() }
}

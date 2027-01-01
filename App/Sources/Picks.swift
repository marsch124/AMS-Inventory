import Foundation
import InventoryCore

// 0.6.2: what the app hands to SearchPick (search on top) for rooms and kinds, and the search over rows of tiles.

enum Picks {
    /// Tiles of rooms or kinds get a search box above them when there are more than this.
    static let shortest = 11

    /// "No room yet" on top, then the rooms in their order.
    static func rooms(_ live: [Room]) -> [PickItem<String>] {
        [PickItem(id: "", name: "No room yet", pinned: true)] + live.map { PickItem(id: $0.id, name: $0.name, symbol: $0.symbol) }
    }

    /// "No kind" on top, then his kinds in their order. A thing's kind that is no longer in the list stays in it.
    static func kinds(_ list: [String], chosen: String) -> [PickItem<String>] {
        var all = list
        if !chosen.isEmpty, !all.contains(chosen) { all.append(chosen) }
        return [PickItem(id: "", name: "No kind", pinned: true)] + all.map { PickItem(id: $0, name: $0, symbol: Kinds.symbol($0)) }
    }

    /// The tiles that stay while something is typed, in their order.
    static func matching<T>(_ list: [T], _ typed: String, name: (T) -> String) -> [T] {
        let words = PickSearch.fold(typed).split(whereSeparator: \.isWhitespace).map(String.init)
        guard !words.isEmpty else { return list }
        return list.filter { x in let n = PickSearch.fold(name(x)); return words.allSatisfy(n.contains) }
    }
}

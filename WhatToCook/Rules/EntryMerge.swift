import Foundation

/// An entry that can be merged by id: it has a change time and may be a tombstone.
nonisolated protocol MergeableEntry {
    var changed: Date { get }
    var isTombstone: Bool { get }
}

extension Ingredient: MergeableEntry {
    nonisolated var isTombstone: Bool { deleted }
}

extension ShoppingItem: MergeableEntry {
    nonisolated var isTombstone: Bool { removed }
}

extension PantryEntry: MergeableEntry {
    nonisolated var isTombstone: Bool { false }
}

/// Entry-by-entry merge of two versions of a file, so offline changes on two devices are kept.
nonisolated enum EntryMerge {
    /// Union by id. For an id in both, the later `changed` wins; on equal `changed`
    /// the tombstone wins, otherwise `a`.
    static func merge<E: MergeableEntry>(_ a: [String: E], _ b: [String: E]) -> [String: E] {
        var result = a
        for (id, other) in b {
            guard let mine = a[id] else { result[id] = other; continue }
            result[id] = winner(mine, other)
        }
        return result
    }

    /// Drops tombstones whose `changed` is older than `maxAge`. Live entries are always kept.
    static func pruneTombstones<E: MergeableEntry>(
        _ entries: [String: E], now: Date, maxAge: TimeInterval = 90 * 86_400
    ) -> [String: E] {
        entries.filter { !($0.value.isTombstone && now.timeIntervalSince($0.value.changed) > maxAge) }
    }

    /// Order: `a`'s ingredients, then ids only `b` has, in `b`'s order. Keeps `a.version`.
    static func merge(_ a: IngredientsFile, _ b: IngredientsFile) -> IngredientsFile {
        IngredientsFile(
            version: a.version,
            ingredients: mergeOrdered(a.ingredients, b.ingredients, id: \.id),
            extra: mergeExtra(a.extra, b.extra))
    }

    /// Same order rule as the ingredients merge. No pruning.
    static func merge(_ a: ShoppingFile, _ b: ShoppingFile) -> ShoppingFile {
        ShoppingFile(
            version: a.version,
            items: mergeOrdered(a.items, b.items, id: \.id),
            extra: mergeExtra(a.extra, b.extra))
    }

    /// Union by id keeping `a`'s order, then ids only `b` has in `b`'s order; `winner` decides shared ids.
    private static func mergeOrdered<E: MergeableEntry>(
        _ a: [E], _ b: [E], id: (E) -> String
    ) -> [E] {
        var byID: [String: E] = [:]
        var order: [String] = []
        for item in a + b {
            let key = id(item)
            if let existing = byID[key] {
                byID[key] = winner(existing, item)
            } else {
                byID[key] = item
                order.append(key)
            }
        }
        return order.compactMap { byID[$0] }
    }

    static func merge(_ a: PantryFile, _ b: PantryFile) -> PantryFile {
        PantryFile(version: a.version, items: merge(a.items, b.items), extra: mergeExtra(a.extra, b.extra))
    }

    private static func winner<E: MergeableEntry>(_ a: E, _ b: E) -> E {
        if b.changed > a.changed { return b }
        if b.changed == a.changed, b.isTombstone, !a.isTombstone { return b }
        return a
    }

    private static func mergeExtra(_ a: JSONObject, _ b: JSONObject) -> JSONObject {
        a.merging(b) { mine, _ in mine }
    }
}

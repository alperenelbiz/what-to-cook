import Foundation

/// Numbers from the data files as text. A file may hold any size (a hand-written 1e300), so no conversion may trap.
nonisolated enum NumberText {
    /// `value` rounded to a whole number, as an `Int` clamped to its range; nil for NaN and infinity.
    static func rounded(_ value: Double) -> Int? {
        guard value.isFinite else { return nil }
        let whole = value.rounded()
        return Int(exactly: whole) ?? (whole > 0 ? Int.max : Int.min)
    }

    /// The text of a nutrition value in the list: whole numbers, nothing for a value that is not finite.
    static func whole(_ value: Double) -> String? {
        rounded(value).map(String.init)
    }

    /// The text in an edit field: a whole value without decimals, otherwise with a decimal comma; empty for none.
    static func field(_ value: Double?) -> String {
        guard let value, value.isFinite else { return "" }
        if value == value.rounded(), let whole = Int(exactly: value) { return String(whole) }
        return String(value).replacingOccurrences(of: ".", with: ",")
    }
}

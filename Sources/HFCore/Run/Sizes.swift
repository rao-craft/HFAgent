import Foundation

/// A size as a person reads it: `412 B`, `3.4 MB`, `12.6 GB`. Decimal units, as the hub's own pages count.
public enum Sizes {
    public static func said(_ bytes: Int64) -> String {
        let units = ["B", "kB", "MB", "GB", "TB"]
        var value = Double(bytes)
        var unit = 0
        while value >= 1000, unit < units.count - 1 { value /= 1000; unit += 1 }
        return unit == 0 ? "\(bytes) B" : String(format: value >= 100 ? "%.0f %@" : "%.1f %@", value, units[unit])
    }

    /// The first few of a list of names, and how many more.
    public static func named(_ names: [String], first: Int = 8) -> String {
        names.count <= first ? names.joined(separator: ", ") : names.prefix(first).joined(separator: ", ") + " and \(names.count - first) more"
    }
}

import Foundation

/// The name a new repository takes beside the ones its owner already has: their case, and what they put between
/// words. Two siblings that agree make a convention; fewer, and the name stays as it came.
public enum SiblingNames {
    public static func name(for base: String, among siblings: [String]) -> HFNaming {
        let cleaned = clean(base)
        guard siblings.count >= 2 else {
            return HFNaming(name: cleaned, why: siblings.isEmpty ? "the owner has no repository yet to take a convention from" : "one sibling is no convention: the name stays as it came")
        }
        var name = cleaned
        var why: [String] = []
        if siblings.allSatisfy({ $0 == $0.lowercased() }), name != name.lowercased() {
            name = name.lowercased()
            why.append("lowercase")
        }
        let dashed = siblings.filter { $0.contains("-") && !$0.contains("_") }.count
        let scored = siblings.filter { $0.contains("_") && !$0.contains("-") }.count
        let mixed = siblings.filter { $0.contains("_") && $0.contains("-") }.count
        if mixed == 0, dashed >= 2, scored == 0, name.contains("_") {
            name = name.replacingOccurrences(of: "_", with: "-")
            why.append("`-` between words")
        } else if mixed == 0, scored >= 2, dashed == 0, name.contains("-") {
            name = name.replacingOccurrences(of: "-", with: "_")
            why.append("`_` between words")
        }
        if why.isEmpty { return HFNaming(name: name, why: "it already reads as the owner's \(siblings.count) other repositories do") }
        return HFNaming(name: name, why: "the owner's \(siblings.count) other repositories are written " + why.joined(separator: ", with "))
    }

    /// A mirror's name beside its owner's other repositories: as `name(for:among:)` writes it, then with the word its
    /// owner's mirrors end in (`gull-small-mirror`, `tern_base_mirror`) when one of them does. A person's mirrors are
    /// the owner's own convention for a copy, so the copy takes it even where the plain name is free.
    public static func mirrorName(for base: String, among siblings: [String]) -> HFNaming {
        let naming = name(for: base, among: siblings)
        let endings = siblings.compactMap { sibling -> String? in
            let lower = sibling.lowercased()
            for ending in ["-mirror", "_mirror", ".mirror"] where lower.hasSuffix(ending) && lower.count > ending.count {
                return String(sibling.suffix(ending.count))
            }
            return nil
        }
        guard let ending = Dictionary(grouping: endings, by: { $0 }).max(by: { $0.value.count < $1.value.count })?.key,
              !naming.name.lowercased().hasSuffix(ending.lowercased()) else { return naming }
        let mirrors = siblings.filter { $0.lowercased().hasSuffix(ending.lowercased()) }
        let shown = mirrors.prefix(3).joined(separator: ", ")
        return HFNaming(name: naming.name + ending,
                        why: "the owner's mirrors end in `\(ending)` (\(shown))" + (naming.why.hasPrefix("the owner's") ? "; " + naming.why : ""))
    }

    /// A name beside `name` that none of the owner's repositories has: `name-2`, then `name-3`, written with `_` when
    /// the name is.
    public static func free(_ name: String, among siblings: [String]) -> String {
        let taken = Set(siblings.map { $0.lowercased() })
        let between = name.contains("_") && !name.contains("-") ? "_" : "-"
        var number = 2
        while taken.contains("\(name)\(between)\(number)".lowercased()) { number += 1 }
        return "\(name)\(between)\(number)"
    }

    /// A name the hub takes: spaces become `-`, anything else it refuses is dropped.
    static func clean(_ base: String) -> String {
        var name = base.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: " ", with: "-")
        name = String(name.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) && $0.isASCII || "-_.".unicodeScalars.contains($0) }.map(Character.init))
        while let first = name.first, "-_.".contains(first) { name.removeFirst() }
        while let last = name.last, "-_.".contains(last) { name.removeLast() }
        return String(name.prefix(96))
    }
}

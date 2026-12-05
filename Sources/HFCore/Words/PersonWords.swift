import Foundation

/// Whether the person's own message asks for an action that cannot be taken back or that shows their work to
/// everyone: a visibility change, a rename, a delete. The message is the host's (`ask`), never a field a model filled,
/// so a model that decides to tidy up on its own is refused.
public enum PersonWords {
    /// The message's words, lowercased.
    static func words(_ ask: String) -> [String] {
        ask.lowercased().split { !($0.isLetter || $0.isNumber) }.map(String.init)
    }

    /// The parts of a repository's name: split where a name is, lowercased.
    static func tokens(_ name: String) -> [String] {
        name.lowercased().split { !($0.isLetter || $0.isNumber) }.map(String.init)
    }

    /// Nil when the person's words ask for it; otherwise the refusal.
    public static func refusal(for action: HFAction, repo: RepoID, visibility: HFVisibility? = nil, ask: String?, siblings: [String] = []) -> HFError? {
        guard let ask, !ask.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return .call("`\(action.rawValue)` runs only when the person's own message asks for it, and the host passed no message with this call. Ask the person to say it in their own words (\(wanted(action, repo, visibility))), then call again.")
        }
        let said = words(ask)
        func says(_ stems: String...) -> Bool { said.indices.contains { index in stems.contains { said[index].hasPrefix($0) } && !negated(said, before: index) } }
        switch action {
        case .visibility:
            let word = (visibility ?? .private).rawValue
            if said.indices.contains(where: { said[$0] == word && !negated(said, before: $0) }) { return nil }
            return .call("Making \(repo.id) \(word) runs only on the person's own word, and their message does not say \"\(word)\". Ask the person; when their message says it, call again.")
        case .rename:
            if says("renam", "mov", "transfer") { return nil }
            return .call("Renaming \(repo.id) runs only on the person's own word, and their message does not say rename or move. Ask the person; when their message says it, call again.")
        case .delete:
            guard says("delet", "remov") else {
                return .call("Deleting \(repo.id) runs only on the person's own word, and their message does not say delete or remove. Ask the person; when their message says it and names the repository, call again.")
            }
            if named(repo, in: ask, said: said, siblings: siblings) { return nil }
            return .call("The person's message says delete, and does not name \(repo.id): not its full name, nor a part of its name that no other repository of \(repo.owner) shares. Ask the person which repository; when their message names it, call again.")
        default:
            return nil
        }
    }

    /// Whether the word at `index` is told not to be done: "not", "never" or "without" right before it, "not to"
    /// before it, or a shortened "n't" ("don't", "won't", "shouldn't"). "Delete it" asks; "do not delete it" does not.
    static func negated(_ said: [String], before index: Int) -> Bool {
        guard index >= 1 else { return false }
        let one = said[index - 1]
        let two = index >= 2 ? said[index - 2] : ""
        if ["not", "never", "without", "dont", "wont", "cannot"].contains(one) { return true }
        if one == "t", ["don", "won", "shouldn", "mustn", "can", "didn", "doesn", "wouldn"].contains(two) { return true }
        if ["to", "ever", "yet"].contains(one), ["not", "never"].contains(two) { return true }
        return false
    }

    /// Whether a message names a repository: its whole name, or a part of the name (three letters or more) that no
    /// sibling's name has. A part with a number in it (`8bit`, `q4`, `v2`) is also heard when the person wrote it
    /// apart ("the 8-bit one"), since that is how such a part is said.
    static func named(_ repo: RepoID, in ask: String, said: [String], siblings: [String]) -> Bool {
        let lower = ask.lowercased()
        if lower.contains(repo.id.lowercased()) { return true }
        let name = repo.name.lowercased()
        if lower.range(of: "(?<![a-z0-9._-])\(NSRegularExpression.escapedPattern(for: name))(?![a-z0-9_-])", options: .regularExpression) != nil { return true }
        let others = Set(siblings.filter { $0.lowercased() != name }.flatMap(parts))
        return parts(repo.name).contains { part in
            guard !others.contains(part) else { return false }
            if part.count >= 3, said.contains(part) { return true }
            guard part.count >= 2, part.contains(where: \.isNumber), part.contains(where: \.isLetter) else { return false }
            // `8bit` said as "8-bit" or "8 bit": its number and its letters, as two words in a row.
            let pieces = split(part)
            return pieces.count == 2 && zip(said, said.dropFirst()).contains { $0 == pieces[0] && $1 == pieces[1] }
        }
    }

    /// A name's parts as a person would say them: `sandpiper-8-bit` and `sandpiper-8bit` both have the part `8bit`.
    static func parts(_ name: String) -> [String] {
        var out: [String] = []
        for token in tokens(name) {
            if let last = out.last, last.allSatisfy(\.isNumber), token.allSatisfy(\.isLetter), token.count <= 4 {
                out[out.count - 1] = last + token
            } else {
                out.append(token)
            }
        }
        return out
    }

    /// A part with a number and letters, taken apart where one becomes the other: `8bit` is `8`, `bit`.
    static func split(_ part: String) -> [String] {
        var pieces: [String] = []
        for character in part {
            if let last = pieces.last, let end = last.last, end.isNumber == character.isNumber {
                pieces[pieces.count - 1].append(character)
            } else {
                pieces.append(String(character))
            }
        }
        return pieces
    }

    static func wanted(_ action: HFAction, _ repo: RepoID, _ visibility: HFVisibility?) -> String {
        switch action {
        case .visibility: return "\"make \(repo.id) \((visibility ?? .private).rawValue)\""
        case .rename: return "\"rename \(repo.id)\""
        default: return "\"delete \(repo.id)\""
        }
    }
}

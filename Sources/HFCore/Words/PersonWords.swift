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

    /// Nil when the person's words ask for it; otherwise the refusal. A delete's words must single the repository out
    /// among `siblings`: the owner's repositories, or, with `folder`, the ones the host's folder names.
    public static func refusal(for action: HFAction, repo: RepoID, visibility: HFVisibility? = nil, ask: String?, siblings: [String] = [],
                               folder: Bool = false) -> HFError? {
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
            let others = siblings.filter { $0.lowercased() != repo.name.lowercased() }
            let among = folder ? "no other repository of \(repo.owner) that this folder names shares" + (others.isEmpty ? "" : " (" + others.joined(separator: ", ") + ")")
                : "no other repository of \(repo.owner) shares"
            return .call("The person's message says delete, and does not name \(repo.id): not its full name, nor a part of its name that \(among). Ask the person which repository; when their message names it, call again.")
        default:
            return nil
        }
    }

    /// Nil when an upload may write over files of a repository that was on the hub before the call: the person's
    /// message names that repository, and does not say not to overwrite or replace. A name heard only inside another
    /// owner's link or `owner/name` (the source of a copy, say) does not name it. Otherwise the refusal: the files it
    /// would write over, and a name no repository of the owner has.
    public static func overwrite(_ repo: RepoID, replacing files: [String], ask: String?, siblings: [String], instead: String) -> HFError? {
        let way = "Nothing was sent. Call again with `name` \"\(instead)\" (no repository of \(repo.owner) has it) to put these files in a repository of their own"
        let over = "\(repo.id) was on the hub before this call, and this upload would write over \(files.count) of its files with other bytes (\(Sizes.named(files)))"
        guard let ask, !ask.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return .call("\(over). A repository that was there is written over only when it is the folder's own (its git remote, its card, where the folder went before) or on the person's own word, and the host passed no message with this call. \(way), or ask the person to name \(repo.id) in their own words.")
        }
        let said = words(ask)
        let forbidden = said.indices.contains { index in ["overwrit", "replac"].contains { said[index].hasPrefix($0) } && negated(said, before: index) }
        let apart = others(removedFrom: ask, owner: repo.owner)
        if !forbidden, named(repo, in: apart, said: words(apart), siblings: siblings) { return nil }
        let why = forbidden ? "the person's message says not to overwrite or replace" : "it is not the folder's own (its git remote, its card, where the folder went before), and the person's message does not name it"
        return .call("\(over): \(why). \(way), or ask the person; when their message names \(repo.id) as the place for these files, call again.")
    }

    /// The message with every mention of another owner's repository taken out: a hub link, or `owner/name`, whose
    /// owner is not `owner`. "Mirror openshore/gull-small into tidewater" does not name tidewater/gull-small.
    static func others(removedFrom ask: String, owner: String) -> String {
        let pattern = #"(?:https?://)?(?:(?:www\.)?(?:huggingface\.co|hf\.co)/(?:datasets/|spaces/|models/)?)?([A-Za-z0-9][A-Za-z0-9._-]*)/([A-Za-z0-9][A-Za-z0-9._-]*)"#
        guard let expression = try? NSRegularExpression(pattern: pattern) else { return ask }
        let text = ask as NSString
        let kept = NSMutableString(string: ask)
        for match in expression.matches(in: ask, range: NSRange(location: 0, length: text.length)).reversed()
        where text.substring(with: match.range(at: 1)).lowercased() != owner.lowercased() {
            kept.replaceCharacters(in: match.range, with: " ")
        }
        return kept as String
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

import Foundation

/// What a folder itself says about where it lives on the hub: its git remote, or its card.
public struct FolderLink: Sendable, Equatable {
    public var repo: RepoID
    /// How the folder says it, for the route's `why`.
    public var why: String

    public init(repo: RepoID, why: String) { self.repo = repo; self.why = why }

    /// The folder's links, the git remote before the card. A card links to many repositories (a base model, a
    /// dataset); it names its own only where the link carries the folder's name, or its first heading is `owner/name`.
    public static func read(_ folder: URL) -> [FolderLink] {
        var found: [FolderLink] = []
        func add(_ repo: RepoID, _ why: String) { if !found.contains(where: { $0.repo == repo }) { found.append(FolderLink(repo: repo, why: why)) } }
        if let config = try? String(contentsOf: folder.appendingPathComponent(".git/config"), encoding: .utf8) {
            for line in config.split(separator: "\n") {
                let words = line.trimmingCharacters(in: .whitespaces)
                guard words.hasPrefix("url") else { continue }
                for repo in RepoID.links(in: words) { add(repo, "the folder's git remote is \(repo.url)") }
            }
        }
        if let card = try? String(contentsOf: folder.appendingPathComponent("README.md"), encoding: .utf8) {
            let own = folder.lastPathComponent.lowercased()
            if let heading = card.split(separator: "\n").first(where: { $0.hasPrefix("# ") }),
               let parsed = RepoID.parse(String(heading.dropFirst(2)).trimmingCharacters(in: CharacterSet(charactersIn: " `"))), let owner = parsed.owner {
                add(RepoID(owner: owner, name: parsed.name, type: parsed.type ?? .model), "the folder's card is headed \(owner)/\(parsed.name)")
            }
            for repo in RepoID.links(in: card) where repo.name.lowercased() == own { add(repo, "the folder's card links to \(repo.url)") }
        }
        return found
    }

    /// Which of `owner`'s repositories, out of `names`, the folder names: its own link (`read`), or its card writing
    /// `owner/name`, bare or in a hub link. A card names its base model and its siblings too, so this is what the
    /// folder is about, not where it goes: it narrows what a person's loose words can mean ("the 8-bit one"), and
    /// never chooses a repository by itself.
    public static func names(_ folder: URL, owner: String, among names: [String]) -> [String] {
        func lower(_ text: String) -> String { text.lowercased() }
        var found: [String] = []
        func add(_ name: String) { if !found.contains(where: { lower($0) == lower(name) }) { found.append(name) } }
        for link in read(folder) where lower(link.repo.owner) == lower(owner) {
            if let name = names.first(where: { lower($0) == lower(link.repo.name) }) { add(name) }
        }
        guard let card = try? String(contentsOf: folder.appendingPathComponent("README.md"), encoding: .utf8) else { return found }
        for name in names {
            let written = NSRegularExpression.escapedPattern(for: "\(owner)/\(name)")
            if card.range(of: "(?<![A-Za-z0-9._-])\(written)(?![A-Za-z0-9_-]|\\.[A-Za-z0-9])", options: [.regularExpression, .caseInsensitive]) != nil { add(name) }
        }
        return found
    }
}

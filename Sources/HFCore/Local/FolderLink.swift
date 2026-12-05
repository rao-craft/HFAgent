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
}

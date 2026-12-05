import Foundation

/// A repository's name on the hub: its owner, its name, its type. Read from `owner/name`, from a link, or from a
/// folder's own files.
public struct RepoID: Sendable, Equatable, Hashable, Codable, CustomStringConvertible {
    public var owner: String
    public var name: String
    public var type: HFRepoType

    public init(owner: String, name: String, type: HFRepoType = .model) { self.owner = owner; self.name = name; self.type = type }

    /// `owner/name`, as every `hf` command takes it.
    public var id: String { "\(owner)/\(name)" }
    public var description: String { id }
    /// The repository's page.
    public var url: String { "https://huggingface.co/\(type.prefix)\(id)" }

    /// First words of a huggingface.co address that are the site's own pages, never an owner.
    static let sitePages: Set<String> = ["docs", "blog", "api", "models", "datasets", "spaces", "settings", "join", "login", "pricing", "organizations",
                                         "new", "tasks", "papers", "collections", "posts", "learn", "chat", "enterprise", "front", "static"]

    /// What a call's `repo` names: a link, `owner/name` (with `datasets/` or `spaces/` before it), or a bare name.
    /// A bare name has no owner yet: the routing finds one.
    public struct Parsed: Sendable, Equatable {
        public var owner: String?
        public var name: String
        public var type: HFRepoType?
    }

    public static func parse(_ text: String) -> Parsed? {
        var words = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if words.isEmpty { return nil }
        if let linked = links(in: words).first, words.contains("huggingface.co") || words.contains("hf.co") {
            return Parsed(owner: linked.owner, name: linked.name, type: linked.type)
        }
        if words.hasSuffix(".git") { words.removeLast(4) }
        var parts = words.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
        var type: HFRepoType?
        if parts.count == 3, let kind = ["models": HFRepoType.model, "datasets": .dataset, "spaces": .space][parts[0]] {
            type = kind
            parts.removeFirst()
        }
        guard parts.count == 1 || parts.count == 2, parts.allSatisfy(isName) else { return nil }
        return Parsed(owner: parts.count == 2 ? parts[0] : nil, name: parts[parts.count - 1], type: type)
    }

    /// A word the hub takes as an owner or a repository's name.
    public static func isName(_ word: String) -> Bool {
        word.range(of: #"^[A-Za-z0-9][A-Za-z0-9._-]{0,95}$"#, options: .regularExpression) != nil && !word.hasSuffix(".") && !word.contains("..")
    }

    /// Every repository a text links to on huggingface.co, in the order written, each once.
    public static func links(in text: String) -> [RepoID] {
        guard let pattern = try? NSRegularExpression(pattern: #"(?:huggingface\.co|hf\.co)[/:](datasets/|spaces/|models/)?([A-Za-z0-9][A-Za-z0-9._-]*)/([A-Za-z0-9][A-Za-z0-9._-]*)"#) else { return [] }
        var found: [RepoID] = []
        let whole = NSRange(text.startIndex..., in: text)
        for match in pattern.matches(in: text, range: whole) {
            func part(_ index: Int) -> String? { Range(match.range(at: index), in: text).map { String(text[$0]) } }
            guard let owner = part(2), var name = part(3) else { continue }
            let kind = part(1)
            if kind == nil, sitePages.contains(owner.lowercased()) { continue }
            if name.hasSuffix(".git") { name.removeLast(4) }
            while let last = name.last, ".,;:)".contains(last) { name.removeLast() }
            guard isName(owner), isName(name) else { continue }
            let type: HFRepoType = kind == "datasets/" ? .dataset : kind == "spaces/" ? .space : .model
            let id = RepoID(owner: owner, name: name, type: type)
            if !found.contains(id) { found.append(id) }
        }
        return found
    }
}

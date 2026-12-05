import Foundation

/// One route the agent keeps: a folder of this Mac, and the repository it was published to or downloaded from.
public struct Route: Codable, Sendable, Equatable {
    public var folder: String?
    public var owner: String
    /// `owner/name`.
    public var repo: String
    public var type: HFRepoType
    public var commit: String?
    /// When, ISO 8601.
    public var at: String

    public init(folder: String?, owner: String, repo: String, type: HFRepoType, commit: String?, at: String) {
        self.folder = folder; self.owner = owner; self.repo = repo; self.type = type; self.commit = commit; self.at = at
    }

    public var id: RepoID { RepoID(owner: owner, name: repo.split(separator: "/").last.map(String.init) ?? repo, type: type) }
}

/// The routes file: `routes.json` in the folder the host offers the agent, on this Mac only. It is how the second
/// publish from a folder goes where the first went without asking, and how a person with one organization is never
/// asked which. It holds names and commits: nothing of a login.
public struct Routes: Sendable {
    /// The file; nil when the host offers no folder, and then nothing is kept.
    public let file: URL?

    public static let format = "hf-routes/1"

    public init(support: URL?) { file = support?.appendingPathComponent("routes.json") }

    struct Kept: Codable {
        var format: String
        var routes: [Route]
    }

    public func read() -> [Route] {
        guard let file, let data = try? Data(contentsOf: file), let kept = try? JSONDecoder().decode(Kept.self, from: data) else { return [] }
        return kept.routes
    }

    /// Keeps a route, in place of the one the same folder had to the same repository. Answers the file it wrote.
    @discardableResult
    public func keep(_ route: Route) throws -> String? {
        guard file != nil else { return nil }
        var routes = read().filter { !($0.folder == route.folder && $0.repo == route.repo && $0.type == route.type) }
        routes.append(route)
        return try write(routes)
    }

    /// Forgets every route to a repository that is gone. Answers the file when it changed.
    @discardableResult
    public func forget(_ repo: RepoID) throws -> String? {
        let routes = read()
        let left = routes.filter { !($0.repo == repo.id && $0.type == repo.type) }
        return left.count == routes.count ? nil : try write(left)
    }

    /// Follows a repository to its new name.
    @discardableResult
    public func rename(_ repo: RepoID, to: RepoID, at: String) throws -> String? {
        var routes = read()
        var changed = false
        for index in routes.indices where routes[index].repo == repo.id && routes[index].type == repo.type {
            routes[index].owner = to.owner; routes[index].repo = to.id; routes[index].at = at
            changed = true
        }
        return changed ? try write(routes) : nil
    }

    private func write(_ routes: [Route]) throws -> String? {
        guard let file else { return nil }
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
            try encoder.encode(Kept(format: Self.format, routes: routes)).write(to: file, options: .atomic)
        } catch {
            throw HFError.device("The routes file \(file.path) could not be written (\(error.localizedDescription)). Check that the folder may be written, then call again.")
        }
        return file.path
    }
}

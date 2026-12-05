import Foundation

/// A file as the hub holds it. The hub gives a SHA-256 only for a file it keeps in LFS (weights, archives, anything
/// binary or large); for a small text file it gives the git blob hash, which is as much a hash of the bytes.
public struct HubFile: Codable, Sendable, Equatable, Hashable {
    public var path: String
    public var size: Int64
    /// The file's SHA-256, when the hub keeps it in LFS.
    public var sha256: String?
    /// The git blob id: of the file itself, or of its LFS pointer when `sha256` is there.
    public var blob: String?

    public init(path: String, size: Int64, sha256: String? = nil, blob: String? = nil) {
        self.path = path; self.size = size; self.sha256 = sha256; self.blob = blob
    }
}

/// The hub's record of a repository, as a plan needs it before it downloads, mirrors or publishes.
public struct RepoRecord: Codable, Sendable, Equatable {
    public var id: String
    public var type: HFRepoType
    public var visibility: HFVisibility
    /// `no`, or how the hub gates it: `auto`, `manual`.
    public var gated: String
    /// The license the card or the tags state; nil when the record states none.
    public var license: String?
    /// The head commit, or the commit the call pinned.
    public var commit: String
    public var lastModified: String?
    public var library: String?
    public var task: String?
    public var tags: [String]
    /// Whether loading the repository would run code it ships (`auto_map` in its config, the hub's `custom_code` tag).
    public var remoteCode: Bool
    /// The Python files it ships.
    public var codeFiles: [String]
    /// Weights a loader unpickles: code, in effect.
    public var pickles: [String]
    public var files: [HubFile]
    /// What its files at this commit weigh.
    public var bytes: Int64
    /// What the repository holds on the hub in all, every commit counted, when the hub says.
    public var usedStorage: Int64?

    /// File extensions a loader unpickles.
    public static let pickled: Set<String> = ["bin", "pt", "pth", "pkl", "pickle", "ckpt", "joblib"]

    public init(id: String, type: HFRepoType, visibility: HFVisibility, gated: String = "no", license: String? = nil, commit: String,
                lastModified: String? = nil, library: String? = nil, task: String? = nil, tags: [String] = [], autoMap: Bool = false,
                files: [HubFile], usedStorage: Int64? = nil) {
        self.id = id; self.type = type; self.visibility = visibility; self.gated = gated; self.license = license; self.commit = commit
        self.lastModified = lastModified; self.library = library; self.task = task; self.tags = tags
        self.files = files.sorted { $0.path < $1.path }
        self.bytes = files.reduce(0) { $0 + $1.size }
        self.usedStorage = usedStorage
        codeFiles = self.files.map(\.path).filter { $0.lowercased().hasSuffix(".py") }
        pickles = self.files.map(\.path).filter { Self.pickled.contains(($0.split(separator: ".").last.map(String.init) ?? "").lowercased()) }
        remoteCode = autoMap || tags.contains("custom_code")
    }

    public func file(_ path: String) -> HubFile? { files.first { $0.path == path } }
}

/// One repository in an owner's list or a search.
public struct RepoLine: Codable, Sendable, Equatable {
    public var id: String
    public var type: HFRepoType
    public var visibility: HFVisibility?
    public var gated: String?
    public var bytes: Int64?
    public var lastModified: String?
    public var downloads: Int?
    public var likes: Int?

    public init(id: String, type: HFRepoType, visibility: HFVisibility? = nil, gated: String? = nil, bytes: Int64? = nil,
                lastModified: String? = nil, downloads: Int? = nil, likes: Int? = nil) {
        self.id = id; self.type = type; self.visibility = visibility; self.gated = gated; self.bytes = bytes
        self.lastModified = lastModified; self.downloads = downloads; self.likes = likes
    }

    public var owner: String { id.split(separator: "/").first.map(String.init) ?? id }
    public var name: String { id.split(separator: "/").last.map(String.init) ?? id }
}

/// Who is signed in, as `hf auth whoami` says: a name and the organizations. Nothing of the token is read or kept.
public struct HFAccount: Codable, Sendable, Equatable {
    public var user: String
    public var orgs: [String]

    public init(user: String, orgs: [String]) { self.user = user; self.orgs = orgs }

    /// Every namespace the person may publish to: their own first.
    public var namespaces: [String] { [user] + orgs }
}

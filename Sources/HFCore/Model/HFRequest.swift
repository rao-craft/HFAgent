import Foundation

/// One call as the core reads it: the model's fields, and beside them what only the host knows (the folder it works
/// in, the person's own words, the phase of its work, the token it holds for the agent).
public struct HFRequest: Sendable, Equatable {
    public var action: HFAction?
    /// `owner/name`, a huggingface.co link, or a bare name.
    public var repo: String?
    public var owner: String?
    public var name: String?
    public var type: HFRepoType?
    public var visibility: HFVisibility?
    /// A local file or folder, absolute or relative to `directory`.
    public var path: String?
    /// Where a download lands, absolute or relative to `directory`.
    public var into: String?
    /// A full commit id: the pin of a download and a mirror.
    public var revision: String?
    public var message: String?
    /// Which files, by name or pattern; none means all.
    public var files: [String]
    /// The repository a mirror copies.
    public var source: String?
    public var query: String?
    /// A rename's new name.
    public var to: String?
    /// The folder the host works in.
    public var directory: String?
    /// What the person asked, in their words: the only place a destructive action may come from.
    public var ask: String?
    public var moment: HFMoment?
    /// The access token the host holds for the agent (`HF_TOKEN`): read by `login` alone, never said.
    public var token: HFToken?

    public init(action: HFAction? = nil, repo: String? = nil, owner: String? = nil, name: String? = nil, type: HFRepoType? = nil,
                visibility: HFVisibility? = nil, path: String? = nil, into: String? = nil, revision: String? = nil, message: String? = nil,
                files: [String] = [], source: String? = nil, query: String? = nil, to: String? = nil, directory: String? = nil,
                ask: String? = nil, moment: HFMoment? = nil, token: HFToken? = nil) {
        self.action = action; self.repo = repo; self.owner = owner; self.name = name; self.type = type; self.visibility = visibility
        self.path = path; self.into = into; self.revision = revision; self.message = message; self.files = files; self.source = source
        self.query = query; self.to = to; self.directory = directory; self.ask = ask; self.moment = moment; self.token = token
    }

    /// A path of the call as a file: absolute as written, otherwise under the host's folder.
    public func resolved(_ path: String) -> URL {
        let expanded = (path as NSString).expandingTildeInPath
        if expanded.hasPrefix("/") { return URL(fileURLWithPath: expanded).standardizedFileURL }
        let base = directory ?? FileManager.default.currentDirectoryPath
        return URL(fileURLWithPath: base, isDirectory: true).appendingPathComponent(expanded).standardizedFileURL
    }

    /// The folder a call is about: its `path` when that is a folder (a file's own folder otherwise), else the host's.
    public var folder: URL? {
        if let path, !path.isEmpty {
            let url = resolved(path)
            var isFolder: ObjCBool = false
            if FileManager.default.fileExists(atPath: url.path, isDirectory: &isFolder) { return isFolder.boolValue ? url : url.deletingLastPathComponent() }
            return nil
        }
        return directory.map { URL(fileURLWithPath: $0, isDirectory: true).standardizedFileURL }
    }
}

import Foundation

/// A file of a call, local against the hub: what `verify` found, what `upload` and `mirror` read back.
public struct HFFile: Codable, Sendable, Equatable {
    public enum State: String, Codable, Sendable, CaseIterable {
        /// On the hub with this size and hash, and it was not there before the call.
        case uploaded
        /// On the hub with this size and hash, in place of other bytes.
        case replaced
        /// Already on the hub with this size and hash: nothing was sent.
        case same
        /// On disk and on the hub with one size and hash (`verify`, `download`).
        case matched
        /// On both, and the bytes are not the same.
        case differs
        /// On disk, not on the hub.
        case missing
    }

    public var path: String
    public var size: Int64
    /// The local file's SHA-256.
    public var sha256: String
    public var state: State

    public init(path: String, size: Int64, sha256: String, state: State) { self.path = path; self.size = size; self.sha256 = sha256; self.state = state }
}

/// Which owner a call publishes to, and how that was decided.
public struct HFRoute: Codable, Sendable, Equatable {
    public struct Candidate: Codable, Sendable, Equatable {
        public var owner: String
        public var why: String
        public init(owner: String, why: String) { self.owner = owner; self.why = why }
    }

    /// The owner; nil when more than one candidate is left.
    public var owner: String?
    public var why: String
    /// The owners left when the routing could not decide.
    public var candidates: [Candidate]

    public init(owner: String?, why: String, candidates: [Candidate] = []) { self.owner = owner; self.why = why; self.candidates = candidates }
}

/// The name a new repository would take, and why.
public struct HFNaming: Codable, Sendable, Equatable {
    public var name: String
    public var why: String
    public init(name: String, why: String) { self.name = name; self.why = why }
}

/// What an owner's private repositories hold. The hub says no limit until it refuses a write.
public struct HFStorage: Codable, Sendable, Equatable {
    public var owner: String
    public var privateRepos: Int
    public var privateBytes: Int64
    public init(owner: String, privateRepos: Int, privateBytes: Int64) { self.owner = owner; self.privateRepos = privateRepos; self.privateBytes = privateBytes }
}

/// A mirror's source, and whether it may be mirrored.
public struct HFSource: Codable, Sendable, Equatable {
    public var repo: String
    /// The commit the mirror is pinned to: the one the call gave, or the head the plan should pin.
    public var commit: String
    public var license: String?
    public var gated: String
    public var files: Int
    public var bytes: Int64
    public var mayMirror: Bool
    /// Why not, one sentence each.
    public var why: [String]

    public init(repo: String, commit: String, license: String?, gated: String, files: Int, bytes: Int64, mayMirror: Bool, why: [String]) {
        self.repo = repo; self.commit = commit; self.license = license; self.gated = gated; self.files = files; self.bytes = bytes
        self.mayMirror = mayMirror; self.why = why
    }
}

/// One thing a call made, as the answer standard counts it: a kind, a name, what happened, and the file it is in.
public struct HFMade: Codable, Sendable, Equatable {
    public enum Kind: String, Codable, Sendable, CaseIterable { case repo, file, download, cli }
    public enum State: String, Codable, Sendable { case written, rewritten, unchanged, removed }

    public var kind: Kind
    public var name: String
    public var state: State
    public var path: String?

    public init(kind: Kind, name: String, state: State, path: String? = nil) { self.kind = kind; self.name = name; self.state = state; self.path = path }
}

/// One thing a call was asked for, by the kind and name a made thing would carry.
public struct HFExpected: Codable, Sendable, Equatable {
    public var kind: HFMade.Kind
    public var name: String
    public init(kind: HFMade.Kind, name: String) { self.kind = kind; self.name = name }
}

/// What a call could only do in part.
public struct HFProblem: Codable, Sendable, Equatable {
    public var kind: String
    public var text: String
    public init(kind: String, text: String) { self.kind = kind; self.text = text }
}

/// What a call answers. A look fills what it found; an act fills what it made, read back from the hub.
public struct HFOutcome: Sendable, Equatable {
    /// What was done: the action the call named, or the one its phase chose.
    public var action: HFAction
    public var moment: HFMoment?
    public var user: String?
    public var orgs: [String]?
    public var owner: String?
    /// `owner/name`.
    public var repo: String?
    public var type: HFRepoType?
    public var visibility: HFVisibility?
    public var commit: String?
    public var url: String?
    public var exists: Bool?
    public var route: HFRoute?
    public var naming: HFNaming?
    public var record: RepoRecord?
    public var files: [HFFile]?
    /// Local files that were never sent: `._*` and `.DS_Store`.
    public var leftOut: [String]?
    /// Files the hub holds that the folder does not.
    public var onlyOnHub: [String]?
    /// Whether the hub holds every file on disk, byte for byte.
    public var whole: Bool?
    public var repos: [RepoLine]?
    public var storage: HFStorage?
    public var source: HFSource?
    /// Where a download landed.
    public var into: String?
    /// The CLI's version, as `setup` read it back.
    public var version: String?
    /// What the token `login` signed in with may do, as the hub says: `read`, `write` or `fineGrained`.
    public var access: String?
    /// The secret the answer asks the person to enter into the host, by name; never its value.
    public var asked: HFSecret?
    public var notes: [String] = []
    public var made: [HFMade] = []
    public var expected: [HFExpected] = []
    public var problems: [HFProblem] = []
    /// Every file the call wrote on this Mac.
    public var paths: [String] = []

    public init(action: HFAction, moment: HFMoment? = nil) { self.action = action; self.moment = moment }
}

import Foundation
import GraniteAgents
import HFCore

/// What a call answers: by the answer standard what it wrote on this Mac (`paths`), what it made, what it was asked
/// for, what it could only do in part and what it asks the person to do; and in keys of its own (`HFAnswerKey`, each
/// action declaring which it gives) what it found or did on the hub. A key is there only when the call filled it.
public struct HFResult: AgentAnswer, Equatable {
    /// Every file the call wrote on this Mac: a download's files, the routes file an acting call keeps, the CLI `setup`
    /// installed.
    public var paths: [String]
    public var notes: [String]
    public var made: [AgentMade]
    public var expected: [AgentExpected]
    public var problems: [AgentProblem]
    /// What the answer asks the person to do: enter `HF_TOKEN` into the host (`secret`), by name, never its value.
    public var interactions: [AgentInteraction]
    /// What was done: the action the call named, or the one its phase chose.
    public var action: HFAction
    /// The phase the call was made in, when the host said.
    public var phase: String?
    public var user: String?
    public var orgs: [String]?
    public var owner: String?
    /// `owner/name`.
    public var repo: String?
    public var type: HFRepoType?
    public var visibility: HFVisibility?
    /// The repository's head after the call, or the commit the call pinned.
    public var commit: String?
    public var url: String?
    public var exists: Bool?
    /// Which owner, and how it was decided; the candidates when it was not.
    public var route: HFRoute?
    /// The name a new repository takes beside its owner's others.
    public var naming: HFNaming?
    /// The hub's record: license, gating, remote code, pickle files, every file with its size and hash.
    public var record: RepoRecord?
    /// The call's files, local against the hub: size, SHA-256, and what happened to each.
    public var files: [HFFile]?
    /// Local files that are never sent: `._*` and `.DS_Store`.
    public var leftOut: [String]?
    public var onlyOnHub: [String]?
    /// Whether the hub holds every file of the call byte for byte.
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

    public init(_ outcome: HFOutcome) {
        paths = outcome.paths
        notes = outcome.notes
        made = outcome.made.map { AgentMade(kind: $0.kind.rawValue, name: $0.name, path: $0.path, state: AgentMade.State(rawValue: $0.state.rawValue) ?? .written) }
        expected = outcome.expected.map { AgentExpected(kind: $0.kind.rawValue, name: $0.name) }
        problems = outcome.problems.map { AgentProblem(kind: $0.kind, text: $0.text) }
        interactions = outcome.asked.map { [.secret(AgentSecret(name: $0.name, why: $0.why, url: $0.url), title: "Sign in to Hugging Face")] } ?? []
        action = outcome.action
        phase = outcome.moment?.rawValue
        user = outcome.user; orgs = outcome.orgs; owner = outcome.owner; repo = outcome.repo; type = outcome.type
        visibility = outcome.visibility; commit = outcome.commit; url = outcome.url; exists = outcome.exists
        route = outcome.route; naming = outcome.naming; record = outcome.record; files = outcome.files
        leftOut = outcome.leftOut; onlyOnHub = outcome.onlyOnHub; whole = outcome.whole; repos = outcome.repos
        storage = outcome.storage; source = outcome.source; into = outcome.into
        version = outcome.version; access = outcome.access
    }

    /// Craft passes a tool's answer on up to 30,000 characters; the answer keeps well under it, so nothing is cut
    /// mid-word. The lists a large repository makes long are halved, longest first, until it fits: the files that
    /// differ or are missing are first in `files`, so they are the last to go. What was cut is said in `problems`.
    public static let limit = 20_000

    var size: Int { (try? JSONEncoder().encode(self).count) ?? 0 }

    public func fitted(to limit: Int = HFResult.limit) -> HFResult {
        var result = self
        guard result.size > limit else { return result }
        var cut: [String: Int] = [:]
        while result.size > limit {
            let lengths: [(String, Int)] = [("record.files", result.record?.files.count ?? 0), ("files", result.files?.count ?? 0), ("repos", result.repos?.count ?? 0),
                                            ("made", result.made.count), ("leftOut", result.leftOut?.count ?? 0), ("onlyOnHub", result.onlyOnHub?.count ?? 0)]
            guard let (longest, count) = lengths.max(by: { $0.1 < $1.1 }), count > 4 else { break }
            let keep = count / 2
            cut[longest] = (cut[longest] ?? count)
            switch longest {
            case "record.files":
                let kept = Array((result.record?.files ?? []).prefix(keep))
                result.record?.files = kept
            case "files": result.files = Array((result.files ?? []).prefix(keep))
            case "repos": result.repos = Array((result.repos ?? []).prefix(keep))
            case "made":
                result.made = Array(result.made.prefix(keep))
                // A written thing is listed by its file, so `paths` keeps every file `made` still names.
                let named = Set(result.made.compactMap(\.path))
                result.paths = result.paths.filter { named.contains($0) || $0.hasSuffix("/routes.json") }
            case "leftOut": result.leftOut = Array((result.leftOut ?? []).prefix(keep))
            default: result.onlyOnHub = Array((result.onlyOnHub ?? []).prefix(keep))
            }
        }
        let said = cut.sorted { $0.key < $1.key }.map { name, before -> String in
            let now: Int
            switch name {
            case "record.files": now = result.record?.files.count ?? 0
            case "files": now = result.files?.count ?? 0
            case "repos": now = result.repos?.count ?? 0
            case "made": now = result.made.count
            case "leftOut": now = result.leftOut?.count ?? 0
            default: now = result.onlyOnHub?.count ?? 0
            }
            return "`\(name)` lists \(now) of \(before)"
        }
        result.problems.append(AgentProblem(kind: "trim", text: "To fit the answer, " + said.joined(separator: ", ") + ". Call `verify` or `show` with `files` set to a pattern to read the others."))
        return result
    }
}

import Foundation

extension HFRun {
    /// What a call is about, once the call, the folder and the kept routes have each been asked.
    struct Resolved {
        var owner: String?
        var name: String?
        /// Where the name came from, when not from the call.
        var nameWhy: String?
        var type: HFRepoType
        var route: HFRoute?
        /// The local folder the call is about.
        var folder: URL?
        /// Whether the call itself gave the name.
        var named: Bool

        var repo: RepoID? {
            guard let owner, let name else { return nil }
            return RepoID(owner: owner, name: name, type: type)
        }
    }

    /// Reads the repository a call is about. The call's own fields come first; what they leave open the folder
    /// answers (its git remote, its card, where it went before); an owner still open goes to the routing.
    ///
    /// - `account`: who is signed in, when the caller has asked; a look that needs no routing never asks.
    /// - `strict`: an owner the routing cannot decide is refused, with the candidates.
    /// - `linked`: whether the folder has a say (a mirror's target is no folder's).
    func resolve(_ request: HFRequest, account: HFAccount?, strict: Bool, linked: Bool = true) async throws -> Resolved {
        var parsed: RepoID.Parsed?
        if let said = request.repo?.trimmingCharacters(in: .whitespacesAndNewlines), !said.isEmpty {
            guard let read = RepoID.parse(said) else {
                throw HFError.call("`repo` reads as neither `owner/name`, a huggingface.co link, nor a name: \"\(HubParse.clipped(said, to: 80))\". Give it as `owner/name`.")
            }
            parsed = read
        }
        for (field, value) in [("owner", request.owner), ("name", request.name)] {
            if let value, !RepoID.isName(value) {
                throw HFError.call("`\(field)` is not a name the hub takes: \"\(HubParse.clipped(value, to: 80))\". Letters, digits, `-`, `_` and `.` only, no `/`.")
            }
        }
        let folder = linked ? request.folder : nil
        let links = folder.map(FolderLink.read) ?? []
        let kept = routes.read()

        var owner = request.owner ?? parsed?.owner
        var name = request.name ?? parsed?.name
        var type = request.type ?? parsed?.type
        let named = name != nil
        var nameWhy: String?
        var route = owner.map { HFRoute(owner: $0, why: "the call names it") }

        // The folder's own repository: what it links to, then where it went before, the latest first.
        var candidates = links
        if let folder {
            candidates += kept.filter { $0.folder == folder.path }.reversed().map { FolderLink(repo: $0.id, why: "this folder went to \($0.repo) before (a kept route)") }
        }
        let fits = candidates.first { candidate in
            (owner == nil || candidate.repo.owner == owner) && (name == nil || candidate.repo.name.lowercased() == name?.lowercased())
                && (type == nil || candidate.repo.type == type)
        }
        if let fits {
            if name == nil { name = fits.repo.name; nameWhy = fits.why }
            if type == nil { type = fits.repo.type }
            // A look reads the folder's repository wherever it is; a publish goes only where this login may write,
            // which the routing decides below.
            if owner == nil, account == nil { owner = fits.repo.owner; route = HFRoute(owner: fits.repo.owner, why: fits.why) }
        }
        if owner == nil, account != nil || name != nil {
            let who: HFAccount
            if let account { who = account } else { who = try await hub.whoami() }
            let found = try await OwnerRouting.route(called: nil, links: links, routes: kept, folder: folder?.path, account: who) {
                try await hub.published(by: who.namespaces)
            }
            route = found
            owner = found.owner
            if owner == nil, strict { throw OwnerRouting.refusal(found) }
        }
        return Resolved(owner: owner, name: name, nameWhy: nameWhy, type: type ?? .model, route: route, folder: folder, named: named)
    }

    /// The repository an act writes to: an owner this login publishes to, and a name the call or the folder gave.
    /// A name is never made up at the moment of a write: the refusal says what the owner's siblings would call it.
    func writable(_ resolved: Resolved, _ request: HFRequest, _ account: HFAccount, for action: HFAction) async throws -> RepoID {
        guard let owner = resolved.owner else {
            throw OwnerRouting.refusal(resolved.route ?? HFRoute(owner: nil, why: "nothing names an owner", candidates: account.namespaces.map { .init(owner: $0, why: "a namespace of this login") }))
        }
        guard account.namespaces.contains(owner) else {
            throw HFError.call("\(owner) is not a namespace this login publishes to (\(account.namespaces.joined(separator: ", "))). Call again with `owner` as one of them.")
        }
        guard let name = resolved.name else {
            let base = resolved.folder?.lastPathComponent ?? ""
            var hint = ""
            if !SiblingNames.clean(base).isEmpty, let siblings = try? await hub.list(type: resolved.type, author: owner, limit: 100, sizes: false) {
                let naming = SiblingNames.name(for: base, among: siblings.map(\.name))
                hint = " Beside \(owner)'s others the folder would be `\(naming.name)` (\(naming.why))."
            }
            throw HFError.call("Which repository: `\(action.rawValue)` has no `repo` or `name`, and the folder links to none.\(hint) Call again with `name`.")
        }
        return RepoID(owner: owner, name: name, type: resolved.type)
    }

    /// The record of a repository at a full commit id. A branch, a short id or nothing is refused with the commit it
    /// is at now: a branch moves, and what was checked is then not what is fetched.
    func pinned(_ repo: RepoID, _ revision: String?, for action: HFAction) async throws -> RepoRecord {
        let asked = revision?.trimmingCharacters(in: .whitespaces) ?? ""
        if HubParse.isCommit(asked) {
            guard let record = try await hub.info(repo, revision: asked) else { throw notThere(repo) }
            return record
        }
        guard let record = try await hub.info(repo, revision: asked.isEmpty ? nil : asked) else { throw notThere(repo) }
        let why = asked.isEmpty ? "the call gives no `revision`, and the head moves" : "`\(asked)` is a branch or a short id, and a branch moves"
        throw HFError.call("`\(action.rawValue)` is pinned to a full commit id: \(why). \(repo.id) is at \(record.commit) now: call again with `revision` \"\(record.commit)\".")
    }
}

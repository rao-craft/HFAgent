import Foundation

extension HFRun {
    /// Who is signed in.
    func whoami() async throws -> HFOutcome {
        let account = try await hub.whoami()
        var outcome = HFOutcome(action: .whoami)
        outcome.user = account.user
        outcome.orgs = account.orgs
        outcome.notes = [account.orgs.isEmpty ? "\(account.user) is signed in, and publishes under that one name."
                                              : "\(account.user) is signed in, and may also publish to \(account.orgs.joined(separator: ", "))."]
        return outcome
    }

    /// A repository's record. With `published` (the phase chose the look) the answer also lists what its owner has
    /// published, and a call that names no repository answers what the person's own namespaces hold.
    func show(_ request: HFRequest, published: Bool) async throws -> HFOutcome {
        let resolved = try await resolve(request, account: nil, strict: true)
        guard let repo = resolved.repo else {
            guard published else {
                throw HFError.call("`show` needs `repo`: `owner/name` or a huggingface.co link. The folder links to none.")
            }
            return try await holdings(request)
        }
        let record = try await hub.info(repo, revision: request.revision)
        var outcome = HFOutcome(action: .show)
        fill(&outcome, repo, record)
        outcome.route = resolved.route
        if let record {
            outcome.record = record
            outcome.notes = Self.reading(record)
        } else {
            outcome.exists = false
            outcome.notes = ["\(repo.id) is not on the hub as a \(repo.type.rawValue), or this login may not read it."]
        }
        if let why = resolved.nameWhy { outcome.notes.append("The call names no repository: \(why).") }
        if published {
            outcome.repos = try await hub.list(type: repo.type, author: repo.owner, limit: 50, sizes: false)
        }
        return outcome
    }

    /// What the person's namespaces have published, when nothing names a repository.
    func holdings(_ request: HFRequest) async throws -> HFOutcome {
        let account = try await hub.whoami()
        var outcome = HFOutcome(action: Self.shownUnnamed)
        outcome.user = account.user
        outcome.orgs = account.orgs
        let type = request.type ?? .model
        var repos: [RepoLine] = []
        for namespace in account.namespaces { repos += try await hub.list(type: type, author: namespace, limit: 50, sizes: false) }
        outcome.type = type
        outcome.repos = repos
        outcome.notes = ["Nothing names a repository (no `repo`, no link in the folder, no kept route), so this is what \(account.namespaces.joined(separator: ", ")) have published as \(type.rawValue)s. Call with `repo` for one record."]
        return outcome
    }

    /// What a plan should know of a record before it leans on it.
    static func reading(_ record: RepoRecord) -> [String] {
        var notes = ["\(record.id) is \(record.visibility.rawValue), at commit \(record.commit): \(record.files.count) files, \(Sizes.said(record.bytes))."]
        if record.remoteCode || !record.codeFiles.isEmpty {
            let files = record.codeFiles.isEmpty ? "" : " (\(Sizes.named(record.codeFiles)))"
            notes.append(record.remoteCode ? "Loading it runs code it ships\(files): it asks for `trust_remote_code`." : "It ships Python files\(files).")
        }
        if !record.pickles.isEmpty { notes.append("It ships pickle weights (\(Sizes.named(record.pickles))): unpickling runs code. Prefer its safetensors files.") }
        notes.append(record.license.map { "Its license is \($0)." } ?? "It states no license.")
        if record.gated != "no" { notes.append("It is gated (\(record.gated)): the person accepts its terms on its page before a download.") }
        return notes
    }

    /// Whether a repository is there, with the route around it: the owner the routing picks and the name the owner's
    /// siblings would give. With `planning` (strategizing chose the look) also what the owner's private repositories
    /// hold and, for a `source`, whether it may be mirrored.
    func exists(_ request: HFRequest, planning: Bool) async throws -> HFOutcome {
        let mirroring = !(request.source ?? "").isEmpty
        let parsedOwner = request.repo.flatMap(RepoID.parse)?.owner
        var account: HFAccount?
        if planning || (request.owner ?? parsedOwner) == nil { account = try await hub.whoami() }
        let resolved = try await resolve(request, account: account, strict: false, linked: !mirroring)
        var outcome = HFOutcome(action: .exists)
        outcome.user = account?.user
        outcome.orgs = account?.orgs
        outcome.route = resolved.route
        outcome.type = resolved.type

        var source: RepoRecord?
        if mirroring {
            guard let parsed = RepoID.parse(request.source ?? ""), let owner = parsed.owner else {
                throw HFError.call("`source` reads as neither `owner/name` nor a huggingface.co link. Give the repository a mirror would copy as `owner/name`.")
            }
            let from = RepoID(owner: owner, name: parsed.name, type: request.type ?? parsed.type ?? .model)
            guard let record = try await hub.info(from, revision: request.revision) else { throw notThere(from) }
            source = record
            outcome.source = Self.mirrorable(record)
            if !(outcome.source?.mayMirror ?? true) { outcome.notes += outcome.source?.why ?? [] }
        }
        guard let owner = resolved.owner else {
            let listed = (resolved.route?.candidates ?? []).map { "\($0.owner) (\($0.why))" }.joined(separator: ", ")
            outcome.notes.append("The owner is not decided: \(resolved.route?.why ?? "nothing names one"). The candidates are \(listed). The plan names one, or asks the person.")
            return outcome
        }
        outcome.owner = owner

        let mine = account?.namespaces.contains(owner) ?? false
        if let account, !mine {
            outcome.notes.append("\(owner) is not a namespace this login publishes to (\(account.namespaces.joined(separator: ", "))): a plan can read there, not write.")
        }
        var siblings: [RepoLine] = []
        let naming: HFNaming
        if resolved.named, let name = resolved.name {
            naming = HFNaming(name: name, why: "the call names it")
        } else if let name = resolved.name {
            naming = HFNaming(name: name, why: resolved.nameWhy ?? "the folder names it")
        } else {
            let base = source.map { $0.id.split(separator: "/").last.map(String.init) ?? $0.id } ?? resolved.folder?.lastPathComponent ?? ""
            guard !SiblingNames.clean(base).isEmpty else {
                outcome.notes.append("Nothing names the repository: give `repo` or `name`.")
                return outcome
            }
            siblings = try await hub.list(type: resolved.type, author: owner, limit: 100, sizes: false)
            naming = SiblingNames.name(for: base, among: siblings.map(\.name))
        }
        outcome.naming = naming
        let repo = RepoID(owner: owner, name: naming.name, type: resolved.type)
        let record = try await hub.info(repo)
        fill(&outcome, repo, record)
        outcome.exists = record != nil
        outcome.notes.append(record.map { "\(repo.id) is there: \($0.visibility.rawValue), at commit \($0.commit), \($0.files.count) files." }
                             ?? "\(repo.id) is not there: the name is free.")
        if planning, mine {
            var held: [RepoLine] = []
            for type in HFRepoType.allCases { held += try await hub.list(type: type, author: owner, limit: 100, sizes: true).filter { $0.visibility == .private } }
            let storage = HFStorage(owner: owner, privateRepos: held.count, privateBytes: held.reduce(0) { $0 + ($1.bytes ?? 0) })
            outcome.storage = storage
            outcome.notes.append("\(owner) holds \(Sizes.said(storage.privateBytes)) in \(storage.privateRepos) private repositories. The hub states no limit until it refuses a write: a refusal then lists them by size.")
        }
        return outcome
    }

    /// An owner's repositories, each with its visibility and what it holds.
    func list(_ request: HFRequest) async throws -> HFOutcome {
        let type = request.type ?? .model
        var owners: [String] = []
        var outcome = HFOutcome(action: .list)
        if let owner = request.owner ?? request.repo.flatMap(RepoID.parse).map({ $0.owner ?? $0.name }) {
            owners = [owner]
        } else {
            let account = try await hub.whoami()
            outcome.user = account.user
            outcome.orgs = account.orgs
            let resolved = try await resolve(request, account: account, strict: false)
            outcome.route = resolved.route
            owners = resolved.owner.map { [$0] } ?? account.namespaces
        }
        var repos: [RepoLine] = []
        for owner in owners { repos += try await hub.list(type: type, author: owner, limit: 100, sizes: true) }
        outcome.type = type
        outcome.repos = repos
        if owners.count == 1 {
            outcome.owner = owners[0]
            let held = repos.filter { $0.visibility == .private }
            if !held.isEmpty { outcome.storage = HFStorage(owner: owners[0], privateRepos: held.count, privateBytes: held.reduce(0) { $0 + ($1.bytes ?? 0) }) }
        }
        outcome.notes = ["\(owners.joined(separator: ", ")): \(repos.count) \(type.rawValue) repositories\(repos.count >= 100 ? " (the first 100 of each owner)" : "")."]
        return outcome
    }

    /// Repositories that match words, the most downloaded first.
    func search(_ request: HFRequest) async throws -> HFOutcome {
        guard let query = request.query?.trimmingCharacters(in: .whitespacesAndNewlines), !query.isEmpty else {
            throw HFError.call("`search` needs `query`: the words to look for.")
        }
        let type = request.type ?? .model
        var outcome = HFOutcome(action: .search)
        outcome.type = type
        outcome.repos = try await hub.list(type: type, author: request.owner, search: query, limit: 20, sizes: false)
        outcome.notes = ["\(outcome.repos?.count ?? 0) \(type.rawValue) repositories match \"\(query)\", the most downloaded first. `show` reads one's record before anything is downloaded."]
        return outcome
    }

    /// A local folder against a repository: every file's size and hash.
    func verify(_ request: HFRequest, progress: @Sendable (String) -> Void) async throws -> HFOutcome {
        let local: URL
        if let path = request.path, !path.isEmpty { local = request.resolved(path) } else if let directory = request.directory {
            local = URL(fileURLWithPath: directory, isDirectory: true).standardizedFileURL
        } else {
            throw HFError.call("`verify` needs `path`: the local file or folder to check against the hub.")
        }
        let walk = try LocalFiles.walk(local, only: request.files)
        let resolved = try await resolve(request, account: nil, strict: true)
        guard let repo = resolved.repo else {
            throw HFError.call("Which repository: `verify` has no `repo`, and \(local.path) links to none (no git remote on huggingface.co, no kept route). Call again with `repo` as `owner/name`.")
        }
        var outcome = HFOutcome(action: .verify)
        outcome.route = resolved.route
        outcome.leftOut = walk.leftOut
        guard let record = try await hub.info(repo, revision: request.revision) else {
            fill(&outcome, repo, nil)
            outcome.exists = false
            outcome.whole = false
            outcome.notes = ["\(repo.id) is not on the hub as a \(repo.type.rawValue), or this login may not read it: nothing of \(local.path) is there."]
            return outcome
        }
        fill(&outcome, repo, record)
        progress("Hashing \(walk.files.count) files (\(Sizes.said(walk.bytes)))")
        var files: [HFFile] = []
        for file in walk.files {
            try Task.checkCancellation()
            let hash = try Hashes.of(file.url)
            let there = record.file(file.path)
            files.append(HFFile(path: file.path, size: hash.size, sha256: hash.sha256, state: there == nil ? .missing : hash.matches(there!) ? .matched : .differs))
        }
        let onDisk = Set(walk.files.map(\.path))
        // Every repository has the hub's own `.gitattributes`; a folder that never had one is not short of it.
        outcome.onlyOnHub = record.files.map(\.path).filter { !onDisk.contains($0) && $0 != ".gitattributes" && LocalFiles.wanted($0, only: request.files) }
        outcome.files = files
        let wrong = files.filter { $0.state != .matched }
        outcome.whole = wrong.isEmpty && !files.isEmpty
        if files.isEmpty {
            outcome.notes = ["\(local.path) holds no file to check\(request.files.isEmpty ? "" : " that matches `files`")."]
        } else if wrong.isEmpty {
            outcome.notes = ["The hub holds all \(files.count) files of \(local.path) byte for byte, at commit \(record.commit) of \(repo.id) (\(record.visibility.rawValue))."]
        } else {
            let missing = wrong.filter { $0.state == .missing }.map(\.path), differs = wrong.filter { $0.state == .differs }.map(\.path)
            var said = "The hub does not hold \(local.path) whole at commit \(record.commit) of \(repo.id):"
            if !missing.isEmpty { said += " \(missing.count) missing (\(Sizes.named(missing)))" }
            if !differs.isEmpty { said += "\(missing.isEmpty ? "" : ",") \(differs.count) with other bytes (\(Sizes.named(differs)))" }
            outcome.notes = [said + ". `upload` sends what is missing or different."]
        }
        if !walk.leftOut.isEmpty { outcome.notes.append("Left out of the check, as of every upload: \(Sizes.named(walk.leftOut)).") }
        if !(outcome.onlyOnHub ?? []).isEmpty { outcome.notes.append("On the hub and not in the folder: \(Sizes.named(outcome.onlyOnHub ?? [])).") }
        return outcome
    }

    /// Whether a record may be copied into another namespace, and each reason it may not.
    static func mirrorable(_ record: RepoRecord) -> HFSource {
        var why: [String] = []
        let short = String(record.commit.prefix(7))
        if record.remoteCode || !record.codeFiles.isEmpty {
            let files = record.codeFiles.isEmpty ? "its config names an `auto_map`" : Sizes.named(record.codeFiles)
            why.append("\(record.id) at \(short) ships code that runs when it is loaded (\(files)): a mirror would publish that code under another name. It is not mirrored; use the source where it is, pinned to its commit.")
        }
        if !record.pickles.isEmpty {
            why.append("\(record.id) at \(short) ships pickle weights (\(Sizes.named(record.pickles))), and unpickling runs code. It is not mirrored; pick a revision or a source that ships safetensors only.")
        }
        if record.license == nil {
            why.append("\(record.id) states no license, so nothing says it may be copied. It is not mirrored; ask its owner, or pick a source that states one.")
        }
        return HFSource(repo: record.id, commit: record.commit, license: record.license, gated: record.gated, files: record.files.count, bytes: record.bytes,
                        mayMirror: why.isEmpty, why: why)
    }
}

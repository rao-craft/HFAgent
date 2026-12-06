import Foundation

extension HFRun {
    /// A pinned source copied into the owner's namespace: fetched at its commit, checked, sent, and read back file by
    /// file. Refused before anything is fetched when the source runs code, ships pickle weights or states no license,
    /// and when the target's name is taken.
    func mirror(_ request: HFRequest, progress: @Sendable (String) -> Void) async throws -> HFOutcome {
        let account = try await hub.whoami()
        guard let said = request.source, let parsed = RepoID.parse(said), let sourceOwner = parsed.owner else {
            throw HFError.call("`mirror` needs `source`: the repository to copy, as `owner/name` or a huggingface.co link.")
        }
        let type = request.type ?? parsed.type ?? .model
        let source = RepoID(owner: sourceOwner, name: parsed.name, type: type)
        let record = try await pinned(source, request.revision, for: .mirror)
        let check = Self.mirrorable(record)
        guard check.mayMirror else { throw HFError(.call, check.why) }

        var asked = request
        asked.type = type
        let resolved = try await resolve(asked, account: account, strict: true, linked: false)
        guard let owner = resolved.owner else { throw OwnerRouting.refusal(resolved.route ?? HFRoute(owner: nil, why: "nothing names an owner")) }
        guard account.namespaces.contains(owner) else {
            throw HFError.call("\(owner) is not a namespace this login publishes to (\(account.namespaces.joined(separator: ", "))). Call again with `owner` as one of them.")
        }
        let siblings = try await hub.list(type: type, author: owner, limit: 100, sizes: false).map(\.name)
        let naming: HFNaming
        if let name = resolved.name {
            naming = HFNaming(name: name, why: "the call names it")
        } else {
            naming = SiblingNames.mirrorName(for: source.name, among: siblings)
        }
        let target = RepoID(owner: owner, name: naming.name, type: type)
        guard target != source else {
            throw HFError.call("\(source.id) cannot be mirrored onto itself. Call again with another `owner` or `name`.")
        }
        if let there = try await hub.info(target) {
            // The name to call again with: the one the owner's mirrors would give it, else the first free one beside it.
            let conventional = SiblingNames.mirrorName(for: source.name, among: siblings)
            let taken = Set(siblings.map { $0.lowercased() } + [target.name.lowercased()])
            let instead = taken.contains(conventional.name.lowercased())
                ? HFNaming(name: SiblingNames.free(conventional.name, among: siblings + [target.name]), why: "the first name beside it that no repository of \(owner)'s has")
                : conventional
            throw HFError.call("\(target.id) already exists (\(there.visibility.rawValue), at commit \(there.commit.prefix(7))): a mirror never writes over a repository. Call again with `name` \"\(instead.name)\" (\(instead.why)), or `show` \(target.id) to see whether it is the mirror already.")
        }
        let large = hub.limits.isLarge(bytes: record.bytes, files: record.files.count)
        if large {
            let version = try await hub.version()
            guard version >= HFVersion.largeUpload else {
                throw HFError.device("This Mac's `hf` is \(version), and \(source.id) is large (\(Sizes.said(record.bytes)) in \(record.files.count) files): its upload needs `hf` \(HFVersion.largeUpload) or newer. Call `setup` to update it (`pip install -U huggingface_hub`, or the person runs that in a terminal), then call again.")
            }
        }

        // The copy passes through a folder of its own, removed when the call ends either way.
        let work = temporary.appendingPathComponent("hf-mirror-\(UUID().uuidString)", isDirectory: true)
        do { try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true) } catch {
            throw HFError.device("\(work.path) could not be made for the mirror's copy (\(error.localizedDescription)). Free room on this Mac's disk, then call again.")
        }
        defer { try? FileManager.default.removeItem(at: work) }

        progress("Fetching \(record.files.count) files (\(Sizes.said(record.bytes))) of \(source.id) at \(record.commit.prefix(7))")
        try await hub.download(source, revision: record.commit, into: work, only: [], bytes: record.bytes)
        var hashed: [(path: String, hash: Hashes)] = []
        var short: [String] = []
        for file in record.files {
            try Task.checkCancellation()
            let url = work.appendingPathComponent(file.path)
            guard FileManager.default.fileExists(atPath: url.path) else { short.append(file.path); continue }
            let hash = try Hashes.of(url)
            if hash.matches(file) { hashed.append((file.path, hash)) } else { short.append(file.path) }
        }
        guard short.isEmpty else {
            throw HFError.reach("\(source.id) did not arrive whole: \(short.count) of \(record.files.count) files are missing or hold other bytes (\(Sizes.named(short))). Nothing was created. Call `mirror` again.")
        }

        let visibility = request.visibility ?? .private
        try await writing(to: owner) { try await hub.create(target, visibility: visibility) }
        progress("Sending \(hashed.count) files to \(target.id)")
        try await writing(to: owner) {
            if large {
                try await hub.uploadLarge(target, folder: work, only: [], bytes: record.bytes)
            } else {
                try await hub.upload(target, folder: work, only: [], message: request.message ?? "Mirror \(source.id) at \(record.commit)", bytes: record.bytes)
            }
        }
        guard let after = try await hub.info(target) else {
            throw HFError.reach("\(target.id) could not be read back after the copy. Call `show` on it in a minute; it is \(visibility.rawValue), and nothing should lean on it until its files are checked.")
        }
        let wrong = hashed.filter { item in !(after.file(item.path).map(item.hash.matches) ?? false) }.map(\.path)
        guard wrong.isEmpty else {
            throw HFError.reach("The copy in \(target.id) is not the source: \(wrong.count) of \(hashed.count) files are missing or hold other bytes after the copy (\(Sizes.named(wrong))). \(target.id) is left as it is, \(visibility.rawValue): it is no mirror. The person deletes it, then call `mirror` again.")
        }

        var outcome = HFOutcome(action: .mirror)
        outcome.user = account.user
        outcome.route = resolved.route
        outcome.naming = naming
        outcome.source = check
        fill(&outcome, target, after)
        outcome.files = hashed.map { HFFile(path: $0.path, size: $0.hash.size, sha256: $0.hash.sha256, state: .uploaded) }
        outcome.whole = true
        outcome.notes = ["\(target.id) (\(visibility.rawValue)) holds all \(hashed.count) files of \(source.id) at commit \(record.commit) byte for byte, read back from the hub (\(Sizes.said(record.bytes))). Its own head is \(after.commit).",
                         "Its name: \(naming.why). The source's license is \(record.license ?? "unstated"), and its card went with it."]
        if record.gated != "no" { outcome.notes.append("The source is gated (\(record.gated)): its terms go with the copy. Keep the mirror private unless the person says otherwise.") }
        outcome.made = [HFMade(kind: .repo, name: target.id, state: .written)]
        outcome.expected = [HFExpected(kind: .repo, name: target.id)]
        try finish(&outcome, keep: route(target, folder: nil, commit: after.commit))
        return outcome
    }
}

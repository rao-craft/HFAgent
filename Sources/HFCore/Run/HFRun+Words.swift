import Foundation

extension HFRun {
    /// The repository one of the three worded actions is about. The call names it itself: a folder's link is not
    /// enough for something that cannot be taken back.
    private func worded(_ request: HFRequest, _ account: HFAccount, for action: HFAction) async throws -> RepoID {
        guard !(request.repo ?? "").isEmpty || !(request.name ?? "").isEmpty else {
            throw HFError.call("`\(action.rawValue)` needs `repo`: the repository's `owner/name`, as the person named it.")
        }
        let resolved = try await resolve(request, account: account, strict: true, linked: false)
        return try await writable(resolved, request, account, for: action)
    }

    /// Public or private, on the person's own word, read back from inside and from outside.
    func visibility(_ request: HFRequest) async throws -> HFOutcome {
        let account = try await hub.whoami()
        guard let wanted = request.visibility else {
            throw HFError.call("`visibility` needs the `visibility` field: `private` or `public`.")
        }
        let repo = try await worded(request, account, for: .visibility)
        if let refusal = PersonWords.refusal(for: .visibility, repo: repo, visibility: wanted, ask: request.ask) { throw refusal }
        guard let before = try await hub.info(repo) else { throw notThere(repo) }
        var outcome = HFOutcome(action: .visibility)
        outcome.user = account.user
        outcome.expected = [HFExpected(kind: .repo, name: repo.id)]
        if before.visibility == wanted {
            fill(&outcome, repo, before)
            outcome.notes = ["\(repo.id) is already \(wanted.rawValue): nothing was changed."]
            outcome.made = [HFMade(kind: .repo, name: repo.id, state: .unchanged)]
            return outcome
        }
        try await writing(to: repo.owner) { try await hub.setVisibility(repo, wanted) }
        guard let after = try await hub.info(repo), after.visibility == wanted else {
            throw HFError.reach("The hub took the change, and still shows \(repo.id) as \(before.visibility.rawValue). Call `show` in a minute; if it has not changed, the person sets it on \(repo.url)/settings.")
        }
        let outside = try await hub.readableOutside(repo)
        guard outside == (wanted == .public) else {
            throw HFError.reach("The hub shows \(repo.id) as \(wanted.rawValue) to this login, and from outside (signed in as nobody) it \(outside ? "can still be read" : "cannot be read yet"). Call `show` in a minute; if it stays so, the person checks \(repo.url)/settings.")
        }
        fill(&outcome, repo, after)
        outcome.notes = ["\(repo.id) is \(wanted.rawValue) now, read back two ways: the hub says so to this login, and signed in as nobody it \(outside ? "can" : "cannot") be read."]
        outcome.made = [HFMade(kind: .repo, name: repo.id, state: .rewritten)]
        try finish(&outcome, keep: route(repo, folder: nil, commit: after.commit))
        return outcome
    }

    /// A new name, on the person's own word.
    func rename(_ request: HFRequest) async throws -> HFOutcome {
        let account = try await hub.whoami()
        guard let said = request.to, let parsed = RepoID.parse(said) else {
            throw HFError.call("`rename` needs `to`: the new name, or `owner/name` to move it to another namespace of this login.")
        }
        let repo = try await worded(request, account, for: .rename)
        let destination = RepoID(owner: parsed.owner ?? repo.owner, name: parsed.name, type: repo.type)
        guard account.namespaces.contains(destination.owner) else {
            throw HFError.call("\(destination.owner) is not a namespace this login publishes to (\(account.namespaces.joined(separator: ", "))). Give `to` under one of them.")
        }
        guard destination != repo else { throw HFError.call("\(repo.id) already has that name. Give `to` as the new one.") }
        if let refusal = PersonWords.refusal(for: .rename, repo: repo, ask: request.ask) { throw refusal }
        guard try await hub.info(repo) != nil else { throw notThere(repo) }
        if try await hub.info(destination) != nil {
            throw HFError.call("\(destination.id) already exists: a rename never takes a name that is taken. Call again with another `to`.")
        }
        try await writing(to: destination.owner) { try await hub.move(repo, to: destination) }
        guard let after = try await hub.info(destination) else {
            throw HFError.reach("The hub took the move, and does not show \(destination.id) yet. Call `show` on it in a minute.")
        }
        var outcome = HFOutcome(action: .rename)
        outcome.user = account.user
        fill(&outcome, destination, after)
        outcome.notes = ["\(repo.id) is \(destination.id) now, read back from the hub: \(after.visibility.rawValue), at commit \(after.commit), \(after.files.count) files. The hub sends the old address on to the new one."]
        outcome.made = [HFMade(kind: .repo, name: destination.id, state: .rewritten)]
        outcome.expected = [HFExpected(kind: .repo, name: destination.id)]
        let followed = try routes.rename(repo, to: destination, at: stamp())
        try finish(&outcome, keep: route(destination, folder: nil, commit: after.commit), also: followed)
        return outcome
    }

    /// The repository removed, on the person's own words: the word for it, and the repository named. When the folder
    /// names the repository, the words single it out among the owner's repositories the folder names; otherwise among
    /// all of the owner's.
    func delete(_ request: HFRequest) async throws -> HFOutcome {
        let account = try await hub.whoami()
        let repo = try await worded(request, account, for: .delete)
        let siblings = try await hub.list(type: repo.type, author: repo.owner, limit: 200, sizes: false).map(\.name)
        let named = folderNames(request.folder, owner: repo.owner, among: siblings)
        let narrowed = named.contains { $0.lowercased() == repo.name.lowercased() }
        if let refusal = PersonWords.refusal(for: .delete, repo: repo, ask: request.ask, siblings: narrowed ? named : siblings, folder: narrowed) { throw refusal }
        let wide = narrowed ? PersonWords.refusal(for: .delete, repo: repo, ask: request.ask, siblings: siblings) : nil
        guard let before = try await hub.info(repo) else {
            throw HFError.call("\(repo.id) is not on the hub as a \(repo.type.rawValue): there is nothing to delete. `list` shows what \(repo.owner) holds.")
        }
        try await hub.delete(repo)
        guard try await hub.exists(repo) == false else {
            throw HFError.reach("`hf repos delete` answered, and the hub still shows \(repo.id). Call `exists` in a minute; if it is still there, the person deletes it on \(repo.url)/settings.")
        }
        var outcome = HFOutcome(action: .delete)
        outcome.user = account.user
        outcome.owner = repo.owner
        outcome.repo = repo.id
        outcome.type = repo.type
        outcome.exists = false
        outcome.notes = ["\(repo.id) is deleted, and the hub no longer shows it: it held \(before.files.count) files (\(Sizes.said(before.bytes))), \(before.visibility.rawValue), at commit \(before.commit). It cannot be brought back."]
        if wide != nil {
            let others = named.filter { $0.lowercased() != repo.name.lowercased() }
            outcome.notes.append("The person's words single \(repo.id) out among the repositories of \(repo.owner) this folder names"
                                 + (others.isEmpty ? " (only it)" : " (it, " + others.joined(separator: ", ") + ")")
                                 + ", though not among all of \(repo.owner)'s: what this folder is about decided which one they meant.")
        }
        outcome.made = [HFMade(kind: .repo, name: repo.id, state: .removed)]
        outcome.expected = [HFExpected(kind: .repo, name: repo.id)]
        try finish(&outcome, keep: nil, also: try routes.forget(repo))
        return outcome
    }

    /// The owner's repositories, out of `names`, that the folder names: its link or its card (`FolderLink.names`), and
    /// where it was published before (a kept route of this folder).
    func folderNames(_ folder: URL?, owner: String, among names: [String]) -> [String] {
        guard let folder else { return [] }
        var found = FolderLink.names(folder, owner: owner, among: names)
        for route in routes.read() where route.folder == folder.path && route.owner.lowercased() == owner.lowercased() {
            guard let name = names.first(where: { $0.lowercased() == route.id.name.lowercased() }),
                  !found.contains(where: { $0.lowercased() == name.lowercased() }) else { continue }
            found.append(name)
        }
        return found
    }
}

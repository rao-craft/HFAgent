import Foundation

extension HFRun {
    /// A new repository: private unless the call says public, refused when the name is taken.
    func create(_ request: HFRequest) async throws -> HFOutcome {
        let account = try await hub.whoami()
        let resolved = try await resolve(request, account: account, strict: true)
        let repo = try await writable(resolved, request, account, for: .create)
        let visibility = request.visibility ?? .private
        if let there = try await hub.info(repo) {
            throw HFError.call("\(repo.id) already exists (\(there.visibility.rawValue), at commit \(there.commit.prefix(7)), \(there.files.count) files). `create` never touches a repository that is there: `upload` into it, or call again with another `name`.")
        }
        try await writing(to: repo.owner) { try await hub.create(repo, visibility: visibility) }
        guard let made = try await hub.info(repo) else {
            throw HFError.reach("`hf repos create` said it created \(repo.id), and the hub does not show it yet. Call `exists` in a minute before anything is uploaded.")
        }
        guard made.visibility == visibility else {
            throw HFError.reach("\(repo.id) was created, and the hub shows it \(made.visibility.rawValue) where the call said \(visibility.rawValue). Nothing more was done: the person sets it on \(repo.url)/settings, or asks for the `visibility` action in their own words.")
        }
        var outcome = HFOutcome(action: .create)
        outcome.user = account.user
        outcome.route = resolved.route
        fill(&outcome, repo, made)
        outcome.made = [HFMade(kind: .repo, name: repo.id, state: .written)]
        outcome.expected = [HFExpected(kind: .repo, name: repo.id)]
        outcome.notes = ["\(repo.id) is created, \(visibility.rawValue), read back from the hub at commit \(made.commit): empty but for the hub's own `.gitattributes`."]
        try finish(&outcome, keep: route(repo, folder: nil, commit: made.commit))
        return outcome
    }

    /// Files or a folder into a repository, answered only once every file's hash on the hub is the local one.
    func upload(_ request: HFRequest, progress: @Sendable (String) -> Void) async throws -> HFOutcome {
        let account = try await hub.whoami()
        guard let path = request.path, !path.isEmpty else {
            throw HFError.call("`upload` needs `path`: the file or folder to send.")
        }
        let local = request.resolved(path)
        let walk = try LocalFiles.walk(local, only: request.files)
        guard !walk.files.isEmpty else {
            let left = walk.leftOut.isEmpty ? "" : " (\(Sizes.named(walk.leftOut)) are never sent)"
            throw HFError.call("\(local.path) holds no file to send\(request.files.isEmpty ? "" : " that matches `files`")\(left). Give `path` as the file or folder that holds them.")
        }
        var isFolder: ObjCBool = false
        _ = FileManager.default.fileExists(atPath: local.path, isDirectory: &isFolder)
        let resolved = try await resolve(request, account: account, strict: true)
        let repo = try await writable(resolved, request, account, for: .upload)

        // A large folder goes by the resumable path, which an old client does not have: known before anything is made.
        let large = isFolder.boolValue && hub.limits.isLarge(bytes: walk.bytes, files: walk.files.count)
        if large {
            let version = try await hub.version()
            guard version >= HFVersion.largeUpload else {
                throw HFError.device("This Mac's `hf` is \(version), and \(local.path) is a large folder (\(Sizes.said(walk.bytes)) in \(walk.files.count) files): its upload needs `hf` \(HFVersion.largeUpload) or newer, which resumes where an older one hangs. Call `setup` to update it (`pip install -U huggingface_hub`, or the person runs that in a terminal), then call again.")
            }
        }

        progress("Hashing \(walk.files.count) files (\(Sizes.said(walk.bytes)))")
        var hashed: [(file: LocalFile, hash: Hashes)] = []
        for file in walk.files {
            try Task.checkCancellation()
            hashed.append((file, try Hashes.of(file.url)))
        }

        var outcome = HFOutcome(action: .upload)
        outcome.user = account.user
        outcome.route = resolved.route
        var created = false
        var before: RepoRecord
        if let there = try await hub.info(repo) {
            before = there
            if let asked = request.visibility, asked != there.visibility {
                outcome.problems.append(HFProblem(kind: "visibility", text: "\(repo.id) is \(there.visibility.rawValue) and the call says \(asked.rawValue): an upload changes no visibility. That is the `visibility` action, on the person's own word."))
            }
        } else {
            // The CLI would create a missing repository public. The agent creates it first, private unless told.
            let visibility = request.visibility ?? .private
            try await writing(to: repo.owner) { try await hub.create(repo, visibility: visibility) }
            guard let made = try await hub.info(repo) else {
                throw HFError.reach("`hf repos create` said it created \(repo.id), and the hub does not show it yet. Call `upload` again in a minute.")
            }
            before = made
            created = true
            outcome.notes.append("\(repo.id) was not there: it was created \(visibility.rawValue) first.")
        }

        var files = hashed.map { item -> HFFile in
            let there = before.file(item.file.path)
            return HFFile(path: item.file.path, size: item.hash.size, sha256: item.hash.sha256,
                          state: there == nil ? .uploaded : item.hash.matches(there!) ? .same : .replaced)
        }
        // A repository that was there before the call is written over only where it is the folder's own, or on the
        // person's word: a name found taken is not taken by an upload, as a mirror would not take it. The hub's own
        // `.gitattributes` is no one's work.
        let over = files.filter { $0.state == .replaced && $0.path != ".gitattributes" }.map(\.path)
        if !created, !over.isEmpty, !owns(repo, folder: request.folder) {
            let siblings = try await hub.list(type: repo.type, author: repo.owner, limit: 200, sizes: false).map(\.name)
            if let refusal = PersonWords.overwrite(repo, replacing: over, ask: request.ask, siblings: siblings,
                                                   instead: SiblingNames.free(repo.name, among: siblings)) { throw refusal }
        }
        let sending = files.filter { $0.state != .same }
        let bytes = sending.reduce(Int64(0)) { $0 + $1.size }
        if sending.isEmpty {
            outcome.notes.append("Every file is already on the hub with the same bytes: nothing was sent.")
        } else {
            progress("Uploading \(sending.count) files (\(Sizes.said(bytes))) to \(repo.id)")
            try await writing(to: repo.owner) {
                if large {
                    try await hub.uploadLarge(repo, folder: local, only: request.files, bytes: bytes)
                } else if isFolder.boolValue {
                    try await hub.upload(repo, folder: local, only: request.files, message: request.message, bytes: bytes)
                } else {
                    try await hub.upload(repo, file: local, as: local.lastPathComponent, message: request.message, bytes: bytes)
                }
            }
            if large {
                outcome.notes.append("A large folder: sent by `hf upload-large-folder`, in commits of its own. It keeps what it needs to resume in \(local.path)/.cache/huggingface, which is never sent.")
                if request.message != nil {
                    outcome.problems.append(HFProblem(kind: "message", text: "`hf upload-large-folder` takes no commit message: its commits carry the tool's own."))
                }
            }
        }

        guard let after = try await hub.info(repo) else {
            throw HFError.reach("\(repo.id) could not be read back after the upload. Call `verify` with the same `path` and `repo` before anything leans on it.")
        }
        let wrong = hashed.filter { item in !(after.file(item.file.path).map(item.hash.matches) ?? false) }.map(\.file.path)
        guard wrong.isEmpty else {
            throw HFError.reach("The upload to \(repo.id) did not land whole: \(wrong.count) of \(hashed.count) files are missing on the hub or hold other bytes (\(Sizes.named(wrong))). Call `upload` again: what is already there is not sent twice.")
        }
        if sending.isEmpty { files = files.map { var file = $0; file.state = .same; return file } }
        fill(&outcome, repo, after)
        outcome.files = files
        outcome.leftOut = walk.leftOut
        outcome.whole = true
        outcome.notes.insert("The hub holds all \(files.count) files of \(local.path) byte for byte, at commit \(after.commit) of \(repo.id) (\(after.visibility.rawValue)): \(sending.count) sent, \(files.count - sending.count) already there.", at: 0)
        if !walk.leftOut.isEmpty { outcome.notes.append("Left out, never sent: \(Sizes.named(walk.leftOut)).") }
        outcome.made = [HFMade(kind: .repo, name: repo.id, state: created ? .written : sending.isEmpty ? .unchanged : .rewritten)]
        outcome.expected = [HFExpected(kind: .repo, name: repo.id)]
        try finish(&outcome, keep: route(repo, folder: isFolder.boolValue ? local : nil, commit: after.commit))
        return outcome
    }

    /// Whether a repository is the folder's own: the folder links to it (its git remote, its card), or the folder went
    /// to it before (a kept route). Its files come from there, so an upload from it may write over them.
    func owns(_ repo: RepoID, folder: URL?) -> Bool {
        guard let folder else { return false }
        func same(_ other: RepoID) -> Bool { other.id.lowercased() == repo.id.lowercased() && other.type == repo.type }
        if FolderLink.read(folder).contains(where: { same($0.repo) }) { return true }
        return routes.read().contains { $0.folder == folder.path && same($0.id) }
    }

    /// The card alone: README.md committed on the commit that was just read, so the hub refuses it if anything landed
    /// in between, and no other file is written over.
    func card(_ request: HFRequest) async throws -> HFOutcome {
        let account = try await hub.whoami()
        var file: URL
        if let path = request.path, !path.isEmpty { file = request.resolved(path) } else if let directory = request.directory {
            file = URL(fileURLWithPath: directory, isDirectory: true).standardizedFileURL
        } else {
            throw HFError.call("`card` needs `path`: the card's file (a README.md), or the folder that holds it.")
        }
        var isFolder: ObjCBool = false
        if FileManager.default.fileExists(atPath: file.path, isDirectory: &isFolder), isFolder.boolValue { file = file.appendingPathComponent("README.md") }
        guard FileManager.default.fileExists(atPath: file.path) else {
            throw HFError.call("\(file.path) is not on this Mac. Write the card there (the agent does not write one), or give `path` as the file that holds it.")
        }
        let resolved = try await resolve(request, account: account, strict: true)
        let repo = try await writable(resolved, request, account, for: .card)
        guard let before = try await hub.info(repo) else {
            throw HFError.call("\(repo.id) is not on the hub, so it has no card to write. `create` it or `upload` into it first.")
        }
        let hash = try Hashes.of(file)
        let there = before.file("README.md")
        let state: HFFile.State = there == nil ? .uploaded : hash.matches(there!) ? .same : .replaced
        var outcome = HFOutcome(action: .card)
        outcome.user = account.user
        outcome.route = resolved.route
        var after = before
        if state == .same {
            outcome.notes = ["The card of \(repo.id) is already these bytes, at commit \(before.commit): nothing was committed."]
        } else {
            _ = try await hub.card(repo, file: file, message: request.message ?? "Update the card", parent: before.commit)
            guard let read = try await hub.info(repo) else {
                throw HFError.reach("\(repo.id) could not be read back after its card was committed. Call `verify` with the card's `path` before anything leans on it.")
            }
            guard read.file("README.md").map(hash.matches) ?? false else {
                throw HFError.reach("The card of \(repo.id) was committed, and the hub's README.md is not the bytes of \(file.path). Call `card` again.")
            }
            after = read
            let others = before.files.filter { $0.path != "README.md" && read.file($0.path) != $0 }.map(\.path)
                + read.files.filter { $0.path != "README.md" && before.file($0.path) == nil }.map(\.path)
            if others.isEmpty {
                outcome.notes = ["The card of \(repo.id) is committed at \(read.commit), on \(before.commit.prefix(7)): README.md alone, the other \(read.files.count - 1) files as they were."]
            } else {
                outcome.problems.append(HFProblem(kind: "others", text: "Besides the card, these files of \(repo.id) are not as they were just before: \(Sizes.named(others)). The card's commit wrote README.md alone: another writer committed too."))
                outcome.notes = ["The card of \(repo.id) is committed; the head is \(read.commit)."]
            }
        }
        fill(&outcome, repo, after)
        outcome.files = [HFFile(path: "README.md", size: hash.size, sha256: hash.sha256, state: state)]
        outcome.whole = true
        outcome.made = [HFMade(kind: .file, name: "README.md", state: state == .uploaded ? .written : state == .replaced ? .rewritten : .unchanged)]
        outcome.expected = [HFExpected(kind: .file, name: "README.md")]
        try finish(&outcome, keep: route(repo, folder: nil, commit: after.commit))
        return outcome
    }
}

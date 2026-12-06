import Foundation

/// The hub, as the core asks it things: each call one command through the runner, its answer read into a value or
/// thrown as the refusal it is.
///
/// The `hf` CLI does what it has a command for (who is signed in, its version, create, download, upload, the
/// large-folder upload, delete). The hub library the CLI ships with does the rest through one fixed snippet
/// (`HubScript`): a repository's record with every file's hash, whether a name is taken, lists with sizes, a card
/// committed on its parent, a move, a visibility change, the read from outside.
public struct Hub: Sendable {
    public let runner: any HFRunning
    public var limits: HFLimits

    public init(runner: any HFRunning, limits: HFLimits = .standard) { self.runner = runner; self.limits = limits }

    /// Local names the CLI must never send: Finder's doubles of a file, and its folder notes.
    public static let excludes = ["._*", "*/._*", ".DS_Store", "*/.DS_Store"]

    // MARK: The CLI

    public func version() async throws -> HFVersion {
        let output = try await runner.run(HFCommand(.hf, ["version"], seconds: limits.look))
        guard output.status == 0, let version = HFVersion(HubParse.plain(output.out)) else { throw HubParse.refusal(output, doing: "hf version") }
        return version
    }

    /// Who is signed in. Not signed in is a `reach` refusal that names `hf auth login`.
    public func whoami() async throws -> HFAccount {
        try HubParse.account(try await runner.run(HFCommand(.hf, ["auth", "whoami"], seconds: limits.look)))
    }

    public func create(_ repo: RepoID, visibility: HFVisibility) async throws {
        let arguments = ["repos", "create", repo.id, "--repo-type", repo.type.rawValue, visibility.isPrivate ? "--private" : "--no-private"]
        try await succeed(HFCommand(.hf, arguments, seconds: limits.act), doing: "hf repos create")
    }

    public func delete(_ repo: RepoID) async throws {
        try await succeed(HFCommand(.hf, ["repos", "delete", repo.id, "--repo-type", repo.type.rawValue], seconds: limits.act), doing: "hf repos delete")
    }

    /// One file, or a folder with what Finder leaves in it left out, in one commit. Answers the commit.
    @discardableResult
    public func upload(_ repo: RepoID, file: URL, as name: String, message: String?, bytes: Int64) async throws -> String? {
        var arguments = ["upload", repo.id, file.path, name, "--repo-type", repo.type.rawValue, "--quiet"]
        if let message { arguments += ["--commit-message", message] }
        let output = try await succeed(HFCommand(.hf, arguments, seconds: limits.transferSeconds(bytes: bytes)), doing: "hf upload")
        return HubParse.commit(in: output.out)
    }

    @discardableResult
    public func upload(_ repo: RepoID, folder: URL, only: [String], message: String?, bytes: Int64) async throws -> String? {
        var arguments = ["upload", repo.id, folder.path, ".", "--repo-type", repo.type.rawValue, "--quiet"]
        for pattern in only { arguments += ["--include", pattern] }
        for pattern in Self.excludes { arguments += ["--exclude", pattern] }
        if let message { arguments += ["--commit-message", message] }
        let output = try await succeed(HFCommand(.hf, arguments, seconds: limits.transferSeconds(bytes: bytes)), doing: "hf upload")
        return HubParse.commit(in: output.out)
    }

    /// A large folder: resumable, in several commits of the tool's own. It takes no commit message.
    public func uploadLarge(_ repo: RepoID, folder: URL, only: [String], bytes: Int64) async throws {
        var arguments = ["upload-large-folder", repo.id, folder.path, "--repo-type", repo.type.rawValue, "--no-bars"]
        for pattern in only { arguments += ["--include", pattern] }
        for pattern in Self.excludes { arguments += ["--exclude", pattern] }
        try await succeed(HFCommand(.hf, arguments, seconds: limits.transferSeconds(bytes: bytes)), doing: "hf upload-large-folder")
    }

    /// A commit's files into a folder. `revision` is a full commit id: the caller has checked.
    public func download(_ repo: RepoID, revision: String, into folder: URL, only: [String], bytes: Int64) async throws {
        var arguments = ["download", repo.id, "--repo-type", repo.type.rawValue, "--revision", revision, "--local-dir", folder.path, "--quiet"]
        for pattern in only { arguments += ["--include", pattern] }
        try await succeed(HFCommand(.hf, arguments, seconds: limits.transferSeconds(bytes: bytes)), doing: "hf download")
    }

    /// The CLI installed or updated with the line a `device` refusal names, `pip install -U huggingface_hub`, by the
    /// Python the `hf` on the PATH runs under (else the `python3` on the PATH). Answers what pip said.
    @discardableResult
    public func install() async throws -> HFOutput {
        // From `/`, as the snippet: with `-m`, Python looks for modules in the folder it is run in, and a project's
        // own `pip` folder must not stand in for pip.
        let output = try await runner.run(HFCommand(.installer, ["-m", "pip", "install", "-U", "huggingface_hub"], directory: "/", seconds: limits.transfer))
        guard output.status == 0 else { throw HubParse.installRefusal(output) }
        return output
    }

    /// The packages installed in the Python `setup` installs with whose own requirement on huggingface_hub takes the
    /// version there now and not `least`: what an update in place to `least` or newer would leave without the version
    /// they require. Read from each package's metadata by the snippet, run by that Python; none when no
    /// huggingface_hub is installed there.
    public func pinned(least: HFVersion) async throws -> [HFPin] {
        let value = try await ask(["op": "pins", "least": least.description], doing: "reading what needs huggingface_hub", tool: .installer)
        return (value as? [[String: Any]] ?? []).compactMap { line in
            guard let name = line["name"] as? String, let version = line["version"] as? String, let wants = line["wants"] as? String else { return nil }
            return HFPin(name: name, version: version, wants: wants)
        }
    }

    /// Where the `hf` a call would run is; nil when there is none on the PATH.
    public var cli: String? { runner.locate(.hf) }

    /// Where the Python `setup` installs with is; nil when there is none.
    public var installer: String? { runner.locate(.installer) }

    @discardableResult
    private func succeed(_ command: HFCommand, doing: String) async throws -> HFOutput {
        let output = try await runner.run(command)
        guard output.status == 0 else { throw HubParse.refusal(output, doing: doing) }
        return output
    }

    // MARK: The library

    /// A repository's record at a revision (the head when none), every file with its size and hash.
    /// Nil when the hub has no such repository, or this login may not read it.
    public func info(_ repo: RepoID, revision: String? = nil) async throws -> RepoRecord? {
        var request: [String: Any] = ["op": "info", "repo": repo.id, "type": repo.type.rawValue]
        if let revision { request["revision"] = revision }
        let value: Any
        do {
            value = try await ask(request, doing: "reading \(repo.id)")
        } catch let failure as Failure {
            if failure.type == "RepositoryNotFoundError" || (failure.status == 404 && failure.type != "RevisionNotFoundError" && failure.type != "GatedRepoError") { return nil }
            if failure.type == "RevisionNotFoundError" {
                throw HFError.call("`\(revision ?? "")` is no revision of \(repo.id). Give `revision` as a full commit id: `show` answers the head commit.")
            }
            if failure.type == "GatedRepoError" {
                throw HFError.call("\(repo.id) is gated and this login has not been let in. The person accepts its terms at \(repo.url), then call again.")
            }
            throw failure.refusal(doing: "reading \(repo.id)")
        }
        guard let object = value as? [String: Any], let id = object["id"] as? String, let commit = object["sha"] as? String else {
            throw HFError.reach("The hub's record of \(repo.id) could not be read. Call again in a minute.")
        }
        let files = (object["files"] as? [[String: Any]] ?? []).compactMap { file -> HubFile? in
            guard let path = file["path"] as? String else { return nil }
            return HubFile(path: path, size: (file["size"] as? NSNumber)?.int64Value ?? 0, sha256: file["sha256"] as? String, blob: file["blob"] as? String)
        }
        let tags = object["tags"] as? [String] ?? []
        let gated = (object["gated"] as? String) ?? ((object["gated"] as? Bool) == true ? "yes" : "no")
        return RepoRecord(id: id, type: repo.type, visibility: HFVisibility(private: object["private"] as? Bool ?? false), gated: gated,
                          license: (object["license"] as? String) ?? tags.first { $0.hasPrefix("license:") }.map { String($0.dropFirst(8)) },
                          commit: commit, lastModified: object["lastModified"] as? String, library: object["library"] as? String,
                          task: object["task"] as? String, tags: tags, autoMap: object["autoMap"] as? Bool ?? false, files: files,
                          usedStorage: (object["usedStorage"] as? NSNumber)?.int64Value)
    }

    public func exists(_ repo: RepoID) async throws -> Bool {
        (try await ask(["op": "exists", "repo": repo.id, "type": repo.type.rawValue], doing: "looking for \(repo.id)") as? Bool) ?? false
    }

    /// Whether someone signed in as nobody can read the repository: a visibility change, checked from outside.
    public func readableOutside(_ repo: RepoID) async throws -> Bool {
        (try await ask(["op": "outside", "repo": repo.id, "type": repo.type.rawValue], doing: "reading \(repo.id) from outside") as? Bool) ?? false
    }

    /// An owner's repositories, or a search's. `sizes` asks each for what it holds, one more read apiece.
    public func list(type: HFRepoType, author: String? = nil, search: String? = nil, limit: Int, sizes: Bool) async throws -> [RepoLine] {
        var request: [String: Any] = ["op": "list", "type": type.rawValue, "limit": limit, "sizes": sizes]
        if let author { request["author"] = author }
        if let search { request["search"] = search; request["sort"] = "downloads" }
        let seconds = limits.look + (sizes ? Double(limit) * 2 : 0)
        let value = try await ask(request, doing: "listing \(author ?? search ?? "the hub")", seconds: seconds)
        return (value as? [[String: Any]] ?? []).compactMap { line in
            guard let id = line["id"] as? String else { return nil }
            return RepoLine(id: id, type: type, visibility: (line["private"] as? Bool).map(HFVisibility.init(private:)), gated: line["gated"] as? String,
                            bytes: (line["bytes"] as? NSNumber)?.int64Value, lastModified: line["lastModified"] as? String,
                            downloads: (line["downloads"] as? NSNumber)?.intValue, likes: (line["likes"] as? NSNumber)?.intValue)
        }
    }

    /// How many repositories each namespace has published, of every type.
    public func published(by namespaces: [String]) async throws -> [String: Int] {
        let value = try await ask(["op": "published", "authors": namespaces], doing: "counting what \(namespaces.joined(separator: ", ")) published",
                                  seconds: limits.look * Double(max(1, namespaces.count)))
        var counts: [String: Int] = [:]
        for (name, count) in value as? [String: Any] ?? [:] { counts[name] = (count as? NSNumber)?.intValue ?? 0 }
        return counts
    }

    /// The card alone: README.md committed on `parent`, so the commit is refused if the repository has moved, and no
    /// other file is touched. Answers the new commit.
    public func card(_ repo: RepoID, file: URL, message: String, parent: String) async throws -> String {
        let request: [String: Any] = ["op": "card", "repo": repo.id, "type": repo.type.rawValue, "file": file.path, "message": message, "parent": parent]
        do {
            let value = try await ask(request, doing: "committing the card of \(repo.id)", seconds: limits.act)
            guard let commit = (value as? [String: Any])?["commit"] as? String else { throw HFError.reach("The hub did not say which commit the card of \(repo.id) became. Call `show` to see its head.") }
            return commit
        } catch let failure as Failure {
            if failure.status == 412 || failure.status == 409 {
                throw HFError.reach("\(repo.id) took another commit while its card was being written, so the card was not committed on top of it. Call again: the card is committed on the new head.")
            }
            throw failure.refusal(doing: "committing the card of \(repo.id)")
        }
    }

    /// The version of the hub library the snippet's Python imports: the library every look and act reads through.
    public func library() async throws -> String {
        let value = try await ask(["op": "library"], doing: "importing huggingface_hub")
        return (value as? String) ?? "unknown"
    }

    /// The CLI signed in with `token`, through the library's own `login` with the token on standard input: never an
    /// argument, never the environment. A token the hub will not take is `.refused`, not thrown.
    public func login(_ token: HFToken) async throws -> HFSignIn {
        let value: Any
        do {
            value = try await ask(["op": "login", "token": token.value], doing: "signing in to Hugging Face")
        } catch let failure as Failure {
            if failure.status == 401 || failure.status == 403 { return .refused(token.withheld(HubParse.clipped(failure.message, to: 300))) }
            throw HubParse.refusal(said: token.withheld(failure.message), status: failure.status, type: failure.type, doing: "signing in to Hugging Face")
        } catch let error as HFError {
            throw HFError(error.kind, error.reasons.map(token.withheld))
        }
        let object = value as? [String: Any] ?? [:]
        if let refused = object["refused"] as? String { return .refused(token.withheld(HubParse.clipped(refused, to: 300))) }
        guard let user = object["user"] as? String, RepoID.isName(user) else {
            throw HFError.reach("The hub took the token and did not say whom it signs in. Call `whoami` to see who is signed in now.")
        }
        return .signedIn(user: user, access: object["access"] as? String)
    }

    public func move(_ repo: RepoID, to: RepoID) async throws {
        try await write(["op": "move", "from": repo.id, "to": to.id, "type": repo.type.rawValue], doing: "moving \(repo.id) to \(to.id)")
    }

    public func setVisibility(_ repo: RepoID, _ visibility: HFVisibility) async throws {
        try await write(["op": "visibility", "repo": repo.id, "type": repo.type.rawValue, "private": visibility.isPrivate], doing: "making \(repo.id) \(visibility.rawValue)")
    }

    private func write(_ request: [String: Any], doing: String) async throws {
        do { _ = try await ask(request, doing: doing, seconds: limits.act) } catch let failure as Failure { throw failure.refusal(doing: doing) }
    }

    /// What the library refused, before it is known what the caller makes of it.
    struct Failure: Error {
        var type: String
        var status: Int?
        var message: String

        func refusal(doing: String) -> HFError { HubParse.refusal(said: message, status: status, type: type, doing: doing) }
    }

    /// One run of the snippet: the request on its standard input, its one line of JSON read. Throws `Failure` for what
    /// the library refused, and an `HFError` when the snippet itself could not run.
    private func ask(_ request: [String: Any], doing: String, seconds: Double? = nil, tool: HFCommand.Tool = .python) async throws -> Any {
        let input = try JSONSerialization.data(withJSONObject: request, options: [.sortedKeys])
        // Run from `/`: with `-c`, Python looks for modules in the folder it is run in, and a project is not that.
        let output = try await runner.run(HFCommand(tool, ["-c", HubScript.text], input: input, directory: "/", seconds: seconds ?? limits.look))
        let line = output.out.split(separator: "\n").last { $0.hasPrefix("{") }.map(String.init) ?? ""
        guard let object = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any], let ok = object["ok"] as? Bool else {
            let said = HubParse.plain(output.err + "\n" + output.out)
            if said.contains("No module named") || said.contains("ModuleNotFoundError") { throw HFError.noLibrary("python3", said: HubParse.clipped(said, to: 160)) }
            throw HubParse.refusal(said: said.isEmpty ? "the snippet printed nothing (exit \(output.status))" : said, doing: doing)
        }
        if ok { return object["value"] ?? NSNull() }
        let error = object["error"] as? [String: Any] ?? [:]
        let failure = Failure(type: error["type"] as? String ?? "Error", status: (error["status"] as? NSNumber)?.intValue, message: error["message"] as? String ?? "")
        if failure.type == "ModuleNotFoundError" || failure.type == "ImportError" { throw HFError.noLibrary("python3", said: HubParse.clipped(failure.message, to: 160)) }
        throw failure
    }
}

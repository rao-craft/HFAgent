import CryptoKit
import Foundation
@testable import HFCore

/// A hub in memory that answers the core's commands as the real tools do: the `hf` CLI's own lines (colours, the
/// traceback hint, the commit's address), the snippet's one line of JSON, and pip's words when it installs the CLI.
/// Every name and token in it is made up. It keeps the commands it was given, so a test can say what ran and what
/// never did, and it takes planted faults: nobody signed in, a command that never answers, an owner whose storage is
/// full, a file that lands with other bytes, a pip that will not install, a token the hub refuses.
final class FakeHub: HFRunning, @unchecked Sendable {
    struct Commit {
        var sha: String
        var message: String
        var files: [String: Data]
    }

    struct Repo {
        var id: String
        var type: HFRepoType
        var isPrivate: Bool
        var gated: String?
        var license: String?
        var tags: [String]
        var autoMap: Bool
        var downloads: Int
        var commits: [Commit]

        var head: Commit { commits[commits.count - 1] }
    }

    enum WhoamiShape { case agent, json, human, old }

    /// What `pip install -U huggingface_hub` does.
    enum Pip: Equatable {
        /// Installs `hf` 1.9.0 on the PATH, its library whole.
        case installs
        /// Installs it into a folder the PATH does not name, and warns so.
        case offPath(String)
        /// Updates a copy the `hf` on the PATH does not run: that one stays as it was.
        case elsewhere
        /// Refuses a Python a package manager owns.
        case externallyManaged
        /// Cannot reach the package index.
        case offline
        /// Installs `hf` 1.9.0 as `installs` does, then says a package beside it requires an older one, and still
        /// ends with status 0, as pip does.
        case conflicting
    }

    private let lock = NSLock()
    private var repos: [String: Repo] = [:]
    private var ran: [HFCommand] = []
    private var counter = 0

    // Planted.
    var user: String? = "mara"
    var orgs = ["tidewater", "quill-press"]
    var version = "1.9.0"
    var whoamiShape = WhoamiShape.agent
    /// Commands (by their first words) that never answer.
    var hangs: Set<String> = []
    var noCLI = false
    /// Owners whose private storage is full.
    var full: Set<String> = []
    /// Files that land on the hub with other bytes than were sent.
    var corruptOnUpload: Set<String> = []
    /// Files a download leaves out, or writes with other bytes.
    var dropOnDownload: Set<String> = []
    var corruptOnDownload: Set<String> = []
    /// Another writer commits just before the card does.
    var raceOnCard = false
    /// A visibility change the hub takes and does not apply.
    var ignoresVisibility = false
    /// A delete the hub takes and does not apply.
    var ignoresDelete = false
    var pip = Pip.installs
    /// The snippet's Python cannot import the library.
    var noLibrary = false
    /// Tokens the hub takes, each with whom it signs in and the scope it has.
    var tokens: [String: (user: String, access: String)] = [:]
    /// A login the library takes and the CLI does not keep.
    var loginDoesNotTake = false
    /// Who an `HF_TOKEN` in the agent's environment signs the CLI in as, ahead of any kept login.
    var environmentUser: String?
    /// A sign-in that fails with words that say the token, as a careless library might.
    var loginEchoes = false
    /// What the snippet's `pins` answers, run by the installer's Python: the packages beside the library that require
    /// an older one.
    var pinned: [[String: String]] = []

    static let lfs: Set<String> = ["safetensors", "bin", "gguf", "parquet", "pt", "pkl", "npz", "onnx"]
    static let attributes = Data("*.safetensors filter=lfs diff=lfs merge=lfs -text\n".utf8)

    // MARK: Seeding and reading, for a test

    func key(_ id: String, _ type: HFRepoType) -> String { "\(type.rawValue)/\(id)" }

    @discardableResult
    func seed(_ id: String, type: HFRepoType = .model, private isPrivate: Bool = false, license: String? = "apache-2.0", gated: String? = nil,
              tags: [String] = [], autoMap: Bool = false, downloads: Int = 0, files: [String: Data]) -> String {
        lock.withLock {
            let sha = nextSha()
            repos[key(id, type)] = Repo(id: id, type: type, isPrivate: isPrivate, gated: gated, license: license, tags: tags, autoMap: autoMap,
                                        downloads: downloads, commits: [Commit(sha: sha, message: "initial commit", files: files)])
            return sha
        }
    }

    func repo(_ id: String, _ type: HFRepoType = .model) -> Repo? { lock.withLock { repos[key(id, type)] } }
    var commands: [HFCommand] { lock.withLock { ran } }
    /// The `hf` commands run, as their first two words: `repos create`, `upload`.
    var typed: [String] { commands.filter { $0.tool == .hf }.map { $0.arguments.prefix(2).filter { !$0.hasPrefix("-") && !$0.contains("/") }.joined(separator: " ") } }
    /// The snippet's operations, in order.
    var asked: [String] {
        commands.filter { $0.tool == .python }.compactMap { command in
            (command.input.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any])?["op"] as? String
        }
    }

    func commit(_ id: String, type: HFRepoType = .model, files: [String: Data], message: String = "another writer") {
        lock.withLock {
            guard var repo = repos[key(id, type)] else { return }
            var tree = repo.head.files
            for (path, data) in files { tree[path] = data }
            repo.commits.append(Commit(sha: nextSha(), message: message, files: tree))
            repos[key(id, type)] = repo
        }
    }

    private func nextSha() -> String {
        counter += 1
        return Insecure.SHA1.hash(data: Data("commit \(counter)".utf8)).map { String(format: "%02x", $0) }.joined()
    }

    static func bytes(_ count: Int, fill: UInt8) -> Data { Data((0..<count).map { UInt8(truncatingIfNeeded: $0 &* 31 &+ Int(fill)) }) }

    // MARK: The door

    func locate(_ tool: HFCommand.Tool) -> String? {
        lock.withLock {
            switch tool {
            case .hf: return noCLI ? nil : "/made/up/bin/hf"
            case .python, .installer: return "/made/up/bin/python3"
            }
        }
    }

    func run(_ command: HFCommand) async throws -> HFOutput {
        if command.tool == .installer {
            lock.withLock { ran.append(command) }
            return lock.withLock { command.arguments.first == "-c" ? pins(command) : installer(command.arguments) }
        }
        if noCLI { throw HFError.noCLI }
        let said = command.tool == .hf ? command.arguments.prefix(2).filter { !$0.hasPrefix("-") && !$0.contains("/") }.joined(separator: " ")
                                       : "python " + ((command.input.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any])?["op"] as? String ?? "")
        lock.withLock { ran.append(command) }
        if hangs.contains(said) { throw HFError.noAnswer(command.said, seconds: command.seconds) }
        return lock.withLock { command.tool == .hf ? cli(command.arguments) : python(command) }
    }

    // MARK: The CLI

    private func failure(_ text: String, status: Int32 = 1) -> HFOutput {
        HFOutput(status: status, out: "\u{1B}[90mSet HF_DEBUG=1 as environment variable for full traceback.\u{1B}[0m\n", err: "Error: \(text)\n")
    }

    private func option(_ name: String, in arguments: [String]) -> String? {
        guard let index = arguments.firstIndex(of: name), index + 1 < arguments.count else { return nil }
        return arguments[index + 1]
    }

    private func options(_ name: String, in arguments: [String]) -> [String] {
        arguments.indices.filter { arguments[$0] == name && $0 + 1 < arguments.count }.map { arguments[$0 + 1] }
    }

    private func cli(_ arguments: [String]) -> HFOutput {
        switch arguments.first {
        case "version":
            return HFOutput(out: "\(version)\n")
        case "auth" where arguments.dropFirst().first == "whoami":
            guard let user = environmentUser ?? user else { return HFOutput(status: 1, out: "\u{1B}[90mSet HF_DEBUG=1 as environment variable for full traceback.\u{1B}[0m\n", err: "Error: Not logged in\n") }
            let joined = orgs.joined(separator: ",")
            switch whoamiShape {
            case .agent: return HFOutput(out: "user=\(user) orgs=\(joined)\n")
            case .json: return HFOutput(out: "{\"user\": \"\(user)\", \"orgs\": \"\(joined)\", \"endpoint\": null}\n")
            case .human: return HFOutput(out: "\u{1B}[32m✓ Logged in\u{1B}[0m\n  user: \(user)\n  orgs: \(joined)\n")
            case .old: return HFOutput(out: "\(user)\n\u{1B}[1morgs: \u{1B}[0m \(joined)\n")
            }
        case "repos" where arguments.dropFirst().first == "create":
            let id = arguments[2]
            let type = HFRepoType(rawValue: option("--repo-type", in: arguments) ?? "model") ?? .model
            guard user != nil else { return failure("Not logged in") }
            if repos[key(id, type)] != nil {
                return failure("409 Client Error. (Request ID: Root=1-made-up)\n\nConflict for url: https://huggingface.co/api/repos/create.\nYou already created this \(type.rawValue) repo: \(id)")
            }
            let isPrivate = arguments.contains("--private")
            let owner = String(id.split(separator: "/")[0])
            if isPrivate, full.contains(owner) { return failure("403 Forbidden: Private repository storage limit reached, please upgrade your plan to increase your private storage limit.") }
            repos[key(id, type)] = Repo(id: id, type: type, isPrivate: isPrivate, gated: nil, license: nil, tags: [], autoMap: false, downloads: 0,
                                        commits: [Commit(sha: nextSha(), message: "initial commit", files: [".gitattributes": Self.attributes])])
            return HFOutput(out: "Successfully created \u{1B}[1m\(id)\u{1B}[0m on the Hub.\nYour repo is now available at \u{1B}[1mhttps://huggingface.co/\(type.prefix)\(id)\u{1B}[0m\n")
        case "repos" where arguments.dropFirst().first == "delete":
            let id = arguments[2]
            let type = HFRepoType(rawValue: option("--repo-type", in: arguments) ?? "model") ?? .model
            guard repos[key(id, type)] != nil else { return failure("Repository Not Found for url: https://huggingface.co/api/repos/delete.") }
            if !ignoresDelete { repos[key(id, type)] = nil }
            return HFOutput(out: "Successfully deleted \u{1B}[1m\(id)\u{1B}[0m on the Hub.\n")
        case "upload", "upload-large-folder":
            return upload(arguments)
        case "download":
            return download(arguments)
        default:
            return HFOutput(status: 2, err: "Usage: hf [OPTIONS] COMMAND [ARGS]...\nTry 'hf -h' for help.\n\nError: No such command '\(arguments.first ?? "")'.\n")
        }
    }

    private func upload(_ arguments: [String]) -> HFOutput {
        let large = arguments[0] == "upload-large-folder"
        let id = arguments[1]
        let local = URL(fileURLWithPath: arguments[2])
        let type = HFRepoType(rawValue: option("--repo-type", in: arguments) ?? "model") ?? .model
        guard var repo = repos[key(id, type)] else { return failure("Repository Not Found for url: https://huggingface.co/api/\(type.rawValue)s/\(id)/preupload/main.") }
        let owner = String(id.split(separator: "/")[0])
        if repo.isPrivate, full.contains(owner) { return failure("403 Forbidden: Private repository storage limit reached, please upgrade your plan to increase your private storage limit.") }
        let includes = options("--include", in: arguments), excludes = options("--exclude", in: arguments)
        var sent: [String: Data] = [:]
        var isFolder: ObjCBool = false
        FileManager.default.fileExists(atPath: local.path, isDirectory: &isFolder)
        if isFolder.boolValue {
            // Read as the real CLI reads a folder: every file, the `._*` doubles too, less what its own patterns drop.
            for path in (try? LocalFiles.list(local)) ?? [] {
                if path.hasPrefix(".cache/huggingface/") || path.split(separator: "/").contains(".git") { continue }
                if !includes.isEmpty, !includes.contains(where: { fnmatch($0, path, 0) == 0 }) { continue }
                if excludes.contains(where: { fnmatch($0, path, 0) == 0 }) { continue }
                sent[path] = (try? Data(contentsOf: local.appendingPathComponent(path))) ?? Data()
            }
        } else {
            sent[large ? local.lastPathComponent : arguments[3]] = (try? Data(contentsOf: local)) ?? Data()
        }
        var tree = repo.head.files
        for (path, data) in sent { tree[path] = corruptOnUpload.contains(path) ? data + Data([0]) : data }
        let sha = nextSha()
        repo.commits.append(Commit(sha: sha, message: option("--commit-message", in: arguments) ?? "Upload folder using huggingface_hub", files: tree))
        repos[key(id, type)] = repo
        return HFOutput(out: large ? "" : "https://huggingface.co/\(type.prefix)\(id)/commit/\(sha)\n")
    }

    private func download(_ arguments: [String]) -> HFOutput {
        let id = arguments[1]
        let type = HFRepoType(rawValue: option("--repo-type", in: arguments) ?? "model") ?? .model
        guard let repo = repos[key(id, type)] else { return failure("Model '\(id)' not found. If the repo is private, make sure you are authenticated.") }
        let revision = option("--revision", in: arguments) ?? "main"
        guard let commit = revision == "main" ? repo.head : repo.commits.first(where: { $0.sha == revision }) else {
            return failure("Revision not found in repository. Check the revision parameter.")
        }
        guard let into = option("--local-dir", in: arguments) else { return failure("the fake hub downloads into --local-dir only") }
        let includes = options("--include", in: arguments)
        let folder = URL(fileURLWithPath: into)
        for (path, data) in commit.files {
            if !includes.isEmpty, !includes.contains(where: { fnmatch($0, path, 0) == 0 }) { continue }
            if dropOnDownload.contains(path) { continue }
            let url = folder.appendingPathComponent(path)
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? (corruptOnDownload.contains(path) ? data + Data([0]) : data).write(to: url)
        }
        // The real CLI leaves its notes in the folder it fills.
        let notes = folder.appendingPathComponent(".cache/huggingface")
        try? FileManager.default.createDirectory(at: notes, withIntermediateDirectories: true)
        try? Data("*\n".utf8).write(to: notes.appendingPathComponent(".gitignore"))
        return HFOutput(out: "\(folder.path)\n")
    }

    // MARK: pip

    private func installer(_ arguments: [String]) -> HFOutput {
        guard arguments == ["-m", "pip", "install", "-U", "huggingface_hub"] else {
            return HFOutput(status: 2, err: "the fake hub's pip installs huggingface_hub alone, as `-m pip install -U huggingface_hub`\n")
        }
        let collected = "Collecting huggingface_hub\n  Downloading huggingface_hub-1.9.0-py3-none-any.whl.metadata (13 kB)\n"
        switch pip {
        case .installs:
            noCLI = false
            noLibrary = false
            version = "1.9.0"
            return HFOutput(out: collected + "Installing collected packages: huggingface_hub\nSuccessfully installed huggingface_hub-1.9.0\n")
        case .offPath(let folder):
            noLibrary = false
            return HFOutput(out: collected + "Installing collected packages: huggingface_hub\nSuccessfully installed huggingface_hub-1.9.0\n",
                            err: "  WARNING: The scripts hf, huggingface-cli and tiny-agents are installed in '\(folder)' which is not on PATH.\n  Consider adding this directory to PATH or, if you prefer to suppress this warning, use --no-warn-script-location.\n")
        case .elsewhere:
            return HFOutput(out: collected + "Successfully installed huggingface_hub-1.9.0\n")
        case .conflicting:
            noCLI = false
            noLibrary = false
            version = "1.9.0"
            return HFOutput(out: collected + "Installing collected packages: huggingface_hub\n  Attempting uninstall: huggingface_hub\n    Found existing installation: huggingface_hub 0.36.0\n    Uninstalling huggingface_hub-0.36.0:\n      Successfully uninstalled huggingface_hub-0.36.0\nSuccessfully installed huggingface_hub-1.9.0\n",
                            err: "ERROR: pip's dependency resolver does not currently take into account all the packages that are installed. This behaviour is the source of the following dependency conflicts.\nkelp-tools 4.57.1 requires huggingface-hub<1.0,>=0.34.0, but you have huggingface-hub 1.9.0 which is incompatible.\ntide-kit 0.2.0 requires hf-xet; platform_machine == \"arm64\", which is not installed.\n")
        case .externallyManaged:
            return HFOutput(status: 1, err: """
                error: externally-managed-environment

                × This environment is externally managed
                ╰─> To install Python packages system-wide, try brew install
                    xyz, where xyz is the package you are trying to
                    install.

                note: If you believe this is a mistake, please contact your Python installation or OS distribution provider. You can override this, at the risk of breaking your Python installation or OS, by passing --break-system-packages.
                hint: See PEP 668 for the detailed specification.

                """)
        case .offline:
            return HFOutput(status: 1, err: """
                WARNING: Retrying (Retry(total=4, connect=None, read=None, redirect=None, status=None)) after connection broken by 'NewConnectionError('<pip._vendor.urllib3.connection.HTTPSConnection object at 0x10>: Failed to establish a new connection: [Errno 8] nodename nor servname provided, or not known')': /simple/huggingface-hub/
                ERROR: Could not find a version that satisfies the requirement huggingface_hub (from versions: none)
                ERROR: No matching distribution found for huggingface_hub

                """)
        }
    }

    /// The snippet run by the installer's Python: only `pins`, which it answers before it imports the library.
    private func pins(_ command: HFCommand) -> HFOutput {
        guard command.arguments == ["-c", HubScript.text], command.directory == "/",
              let request = command.input.flatMap({ try? JSONSerialization.jsonObject(with: $0) }) as? [String: Any], request["op"] as? String == "pins",
              request["least"] as? String == HFVersion.largeUpload.description else {
            return HFOutput(status: 1, err: "the fake hub's installer runs only the snippet's `pins`, from /, with the least version on standard input\n")
        }
        return answered(pinned)
    }

    // MARK: The snippet

    static func hex<D: Sequence>(_ digest: D) -> String where D.Element == UInt8 { digest.map { String(format: "%02x", $0) }.joined() }

    static func blob(_ data: Data) -> String {
        var hash = Insecure.SHA1()
        hash.update(data: Data("blob \(data.count)\u{0}".utf8))
        hash.update(data: data)
        return hex(hash.finalize())
    }

    /// A file as the hub states it: a SHA-256 only when it is kept in LFS, and then `blob` is its pointer's id.
    static func stated(_ path: String, _ data: Data) -> [String: Any] {
        if lfs.contains((path.split(separator: ".").last.map(String.init) ?? "").lowercased()) {
            let sha = hex(SHA256.hash(data: data))
            let pointer = Data("version https://git-lfs.github.com/spec/v1\noid sha256:\(sha)\nsize \(data.count)\n".utf8)
            return ["path": path, "size": data.count, "blob": blob(pointer), "sha256": sha]
        }
        return ["path": path, "size": data.count, "blob": blob(data), "sha256": NSNull()]
    }

    private func refused(_ type: String, _ status: Int?, _ message: String) -> HFOutput {
        let error: [String: Any] = ["type": type, "status": status.map { $0 as Any } ?? NSNull(), "message": message]
        return line(["ok": false, "error": error])
    }

    private func line(_ object: [String: Any]) -> HFOutput {
        HFOutput(out: String(decoding: (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])) ?? Data(), as: UTF8.self) + "\n")
    }

    private func answered(_ value: Any) -> HFOutput { line(["ok": true, "value": value]) }

    private func readable(_ repo: Repo, anonymous: Bool = false) -> Bool {
        if !repo.isPrivate { return true }
        if anonymous || user == nil { return false }
        return ([user ?? ""] + orgs).contains(String(repo.id.split(separator: "/")[0]))
    }

    private func used(_ repo: Repo) -> Int {
        var seen: [String: Int] = [:]
        for commit in repo.commits { for (_, data) in commit.files { seen[Self.hex(SHA256.hash(data: data))] = data.count } }
        return seen.values.reduce(0, +)
    }

    private func python(_ command: HFCommand) -> HFOutput {
        guard command.arguments.first == "-c", command.arguments.count == 2, command.arguments[1] == HubScript.text, command.directory == "/",
              let request = command.input.flatMap({ try? JSONSerialization.jsonObject(with: $0) }) as? [String: Any], let op = request["op"] as? String else {
            return HFOutput(status: 1, err: "the fake hub runs only the core's own snippet, from /, with its request on standard input\n")
        }
        if noLibrary { return refused("ModuleNotFoundError", nil, "No module named 'huggingface_hub'") }
        let type = HFRepoType(rawValue: request["type"] as? String ?? "model") ?? .model
        func notFound(_ id: String) -> HFOutput {
            refused("RepositoryNotFoundError", user == nil ? 401 : 404, "404 Client Error. (Request ID: Root=1-made-up)\n\nRepository Not Found for url: https://huggingface.co/api/\(type.rawValue)s/\(id).")
        }
        switch op {
        case "info":
            let id = request["repo"] as? String ?? ""
            guard let repo = repos[key(id, type)], readable(repo) else { return notFound(id) }
            let revision = request["revision"] as? String
            guard let commit = revision == nil || revision == "main" ? repo.head : repo.commits.first(where: { $0.sha == revision }) else {
                return refused("RevisionNotFoundError", 404, "404 Client Error.\n\nRevision Not Found for url: https://huggingface.co/api/\(type.rawValue)s/\(id)/revision/\(revision ?? "").\nInvalid rev id: \(revision ?? "")")
            }
            var tags = repo.tags
            if let license = repo.license { tags.append("license:\(license)") }
            if repo.autoMap { tags.append("custom_code") }
            return answered(["id": repo.id, "private": repo.isPrivate, "gated": repo.gated.map { $0 as Any } ?? false, "sha": commit.sha,
                             "lastModified": "2026-11-03T09:00:00+00:00", "tags": tags, "license": repo.license.map { $0 as Any } ?? NSNull(),
                             "library": NSNull(), "task": NSNull(), "autoMap": repo.autoMap, "usedStorage": used(repo),
                             "files": commit.files.keys.sorted().map { Self.stated($0, commit.files[$0] ?? Data()) }])
        case "exists":
            let id = request["repo"] as? String ?? ""
            return answered(repos[key(id, type)].map { readable($0) } ?? false)
        case "outside":
            let id = request["repo"] as? String ?? ""
            return answered(repos[key(id, type)].map { readable($0, anonymous: true) } ?? false)
        case "list":
            let author = request["author"] as? String, search = (request["search"] as? String)?.lowercased()
            var found = repos.values.filter { $0.type == type && readable($0) }
            if let author { found = found.filter { $0.id.hasPrefix(author + "/") } }
            if let search { found = found.filter { $0.id.lowercased().contains(search) } }
            found.sort { search == nil ? $0.id < $1.id : $0.downloads > $1.downloads }
            let sized = request["sizes"] as? Bool ?? false
            return answered(found.prefix(request["limit"] as? Int ?? 100).map { repo -> [String: Any] in
                ["id": repo.id, "private": repo.isPrivate, "gated": repo.gated.map { $0 as Any } ?? NSNull(), "bytes": sized ? used(repo) as Any : NSNull(),
                 "lastModified": "2026-11-03T09:00:00+00:00", "downloads": repo.downloads, "likes": 0]
            })
        case "published":
            var counts: [String: Int] = [:]
            for author in request["authors"] as? [String] ?? [] { counts[author] = repos.values.filter { $0.id.hasPrefix(author + "/") && readable($0) }.count }
            return answered(counts)
        case "card":
            let id = request["repo"] as? String ?? ""
            guard var repo = repos[key(id, type)], readable(repo) else { return notFound(id) }
            if raceOnCard {
                var tree = repo.head.files
                tree["notes.txt"] = Data("someone else\n".utf8)
                repo.commits.append(Commit(sha: nextSha(), message: "another writer", files: tree))
                repos[key(id, type)] = repo
            }
            guard repo.head.sha == request["parent"] as? String else {
                return refused("HfHubHTTPError", 412, "412 Client Error.\n\nPrecondition Failed for url: https://huggingface.co/api/\(type.rawValue)s/\(id)/commit/main.\nA commit has happened since. Please refresh and try again.")
            }
            var tree = repo.head.files
            tree["README.md"] = (try? Data(contentsOf: URL(fileURLWithPath: request["file"] as? String ?? ""))) ?? Data()
            let sha = nextSha()
            repo.commits.append(Commit(sha: sha, message: request["message"] as? String ?? "", files: tree))
            repos[key(id, type)] = repo
            return answered(["commit": sha])
        case "move":
            let from = request["from"] as? String ?? "", to = request["to"] as? String ?? ""
            guard var repo = repos[key(from, type)] else { return notFound(from) }
            if repos[key(to, type)] != nil { return refused("HfHubHTTPError", 409, "409 Client Error.\n\nConflict for url: https://huggingface.co/api/repos/move.") }
            repo.id = to
            repos[key(from, type)] = nil
            repos[key(to, type)] = repo
            return answered(true)
        case "visibility":
            let id = request["repo"] as? String ?? ""
            guard var repo = repos[key(id, type)] else { return notFound(id) }
            if !ignoresVisibility { repo.isPrivate = request["private"] as? Bool ?? true }
            repos[key(id, type)] = repo
            return answered(true)
        case "library":
            return answered(version)
        case "login":
            let token = request["token"] as? String ?? ""
            if loginEchoes { return refused("ConnectionError", nil, "Max retries exceeded with url: /api/whoami-v2 (Caused by token \(token))") }
            guard let taken = tokens[token] else {
                return answered(["refused": "401 Client Error: Unauthorized for url: https://huggingface.co/api/whoami-v2 (Request ID: Root=1-made-up)\n\nInvalid user token."])
            }
            if !loginDoesNotTake { user = taken.user }
            return answered(["user": taken.user, "access": taken.access])
        default:
            return refused("ValueError", nil, "unknown op \(op)")
        }
    }
}

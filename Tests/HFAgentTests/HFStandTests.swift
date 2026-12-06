import Foundation
import GraniteAgents
import HFCore
import XCTest
@testable import HFAgent

/// The agent against the stand-in `hf` and the stand-in hub library: real processes, a hub that is a folder of this
/// Mac, no network. Gated: `HF_STAND=<the stand folder, absolute>`. The test makes a state folder of its own, takes
/// the run's environment from the stand's `standenv.py shell` (PATH and PYTHONPATH with the stand-ins first, a made-up
/// login), seeds a made-up studio into it, and reads the stand-in's own state and log to see what really happened.
final class HFStandTests: XCTestCase {
    struct Stand {
        let folder: URL
        let root: URL
        let state: URL
        let work: URL
        var environment: [String: String]

        init() throws {
            folder = URL(fileURLWithPath: ProcessInfo.processInfo.environment["HF_STAND"] ?? "", isDirectory: true)
            root = FileManager.default.temporaryDirectory.appendingPathComponent("hf-stand-\(UUID().uuidString.prefix(8))", isDirectory: true).standardizedFileURL
            state = root.appendingPathComponent("state", isDirectory: true)
            work = root.appendingPathComponent("work", isDirectory: true)
            try FileManager.default.createDirectory(at: state, withIntermediateDirectories: true)
            try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
            // The run's environment, as the stand prints it: `export K='V'` lines and one `unset` line.
            environment = ProcessInfo.processInfo.environment
            let shell = try Self.python([folder.appendingPathComponent("standenv.py").path, "shell", state.path], environment: environment)
            for line in shell.split(separator: "\n") {
                if line.hasPrefix("export "), let equals = line.firstIndex(of: "=") {
                    let name = String(line[line.index(line.startIndex, offsetBy: 7)..<equals])
                    var value = String(line[line.index(after: equals)...])
                    if value.hasPrefix("'"), value.hasSuffix("'"), value.count >= 2 { value = String(value.dropFirst().dropLast()) }
                    environment[name] = value.replacingOccurrences(of: "'\\''", with: "'")
                } else if line.hasPrefix("unset ") {
                    for name in line.split(separator: " ").dropFirst() { environment[String(name)] = nil }
                }
            }
        }

        static func python(_ arguments: [String], environment: [String: String]) throws -> String {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
            process.arguments = ["-I"] + arguments
            process.environment = environment
            let out = Pipe()
            process.standardOutput = out
            process.standardError = Pipe()
            try process.run()
            let data = out.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            guard process.terminationStatus == 0 else { throw HFError.device("`python3 \(arguments.first ?? "")` exited \(process.terminationStatus)") }
            return String(decoding: data, as: UTF8.self)
        }

        func seed(_ scenario: [String: Any]) throws {
            let file = root.appendingPathComponent("scenario-\(UUID().uuidString.prefix(6)).json")
            try JSONSerialization.data(withJSONObject: ["hf": scenario]).write(to: file)
            _ = try Self.python([folder.appendingPathComponent("lib/stand_hf.py").path, "seed", file.path], environment: environment)
        }

        func run(limits: HFLimits = .standard) -> HFRun {
            HFRun(runner: ProcessRunner(environment: environment), support: root.appendingPathComponent("support"), limits: limits)
        }

        /// The call, its answer held to the action it says it did, as Granite's door holds every answer.
        func call(_ input: HFAgent.Input, ask: String? = nil, phase: AgentPhase? = .craft, limits: HFLimits = .standard,
                  file: StaticString = #filePath, line: UInt = #line) async throws -> HFResult {
            let result = try await HFAgent.perform(input, directory: work.path, ask: ask, phase: phase, run: run(limits: limits))
            let package = AnyAgentPackage(HFAgent.self)
            guard case .object(let answer)? = AgentJSON(data: try JSONEncoder().encode(result)) else { throw HFError.call("an answer is an object") }
            XCTAssertEqual(AgentAnswerCheck.actionProblems(in: answer, word: package.word, actions: package.actions, output: package.output,
                                                           named: input.action?.rawValue, phase: phase, phases: package.phases, directory: work.path),
                           [], file: file, line: line)
            return result
        }

        /// The hub as the stand-in holds it: `hf.json`.
        func hub() throws -> [String: Any] {
            try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: state.appendingPathComponent("hf.json"))) as? [String: Any])
        }

        func repo(_ key: String) throws -> [String: Any]? { (try hub()["repos"] as? [String: Any])?[key] as? [String: Any] }

        /// The files at a repository's head, each with the size and SHA-256 the stand-in computed from the bytes.
        func head(_ key: String) throws -> [String: [String: Any]] {
            let commits = try XCTUnwrap(try repo(key)?["commits"] as? [[String: Any]])
            return commits.last?["files"] as? [String: [String: Any]] ?? [:]
        }

        /// Every call the stand-ins logged.
        func log() throws -> [[String: Any]] {
            let text = (try? String(contentsOf: state.appendingPathComponent("calls.ndjson"), encoding: .utf8)) ?? ""
            return try text.split(separator: "\n").map { try XCTUnwrap(JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any]) }
        }

        func write(_ path: String, _ data: Data) throws {
            let file = work.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: file)
        }
    }

    static var studio: [String: Any] { [
        "account": ["user": "mara", "orgs": ["tidewater", "quill-press"], "signedIn": true],
        "owners": ["quill-press": ["privateLimit": 4096]],
        "repos": [
            ["id": "tidewater/sandpiper-mini", "type": "model", "private": false, "license": "apache-2.0", "tags": ["mlx"],
             "files": ["README.md": "# sandpiper-mini\n", "config.json": "{\"model_type\": \"sandpiper\"}\n", "model.safetensors": ["bytes": 4096, "fill": 3]]],
            ["id": "tidewater/harbor-lights", "type": "model", "private": true, "license": "mit",
             "files": ["README.md": "# harbor-lights\n", "model.safetensors": ["bytes": 8192, "fill": 5]]],
            ["id": "quill-press/galley-proofs", "type": "dataset", "private": true, "license": "mit",
             "files": ["README.md": "# galley-proofs\n", "pages.parquet": ["bytes": 3072, "fill": 9]]],
            ["id": "openshore/Gull_Small", "type": "model", "private": false, "license": "apache-2.0", "downloads": 90210,
             "commits": [["message": "First", "files": ["README.md": "---\nlicense: apache-2.0\n---\n\n# Gull_Small\n", "config.json": "{\"model_type\": \"gull\"}\n",
                                                        "tokenizer/tokenizer.json": "{\"version\": \"1.0\"}\n", "model.safetensors": ["bytes": 6144, "fill": 11]]],
                         ["message": "A later word", "files": ["README.md": "---\nlicense: apache-2.0\n---\n\n# Gull_Small\n\nSmall, and a gull.\n"]]]],
            ["id": "openshore/gull-custom", "type": "model", "private": false, "license": "apache-2.0",
             "config": ["model_type": "gull", "auto_map": ["AutoModel": "modeling_gull.GullModel"]],
             "files": ["config.json": "{\"model_type\": \"gull\"}\n", "modeling_gull.py": "class GullModel:\n    pass\n", "model.safetensors": ["bytes": 1024, "fill": 13]]],
            ["id": "openshore/gull-pickle", "type": "model", "private": false, "license": "mit",
             "files": ["config.json": "{\"model_type\": \"gull\"}\n", "pytorch_model.bin": ["bytes": 2048, "fill": 17]]],
        ],
    ] }

    func stand() throws -> Stand {
        let folder = ProcessInfo.processInfo.environment["HF_STAND"] ?? ""
        try XCTSkipUnless(folder.hasPrefix("/") && FileManager.default.fileExists(atPath: folder + "/bin/hf"), "set HF_STAND to the stand folder (absolute) to run the agent against the stand-ins")
        let stand = try Stand()
        addTeardownBlock { try? FileManager.default.removeItem(at: stand.root) }
        try stand.seed(Self.studio)
        return stand
    }

    func testTheToolsFoundAreTheStandIns() throws {
        let stand = try stand()
        let tools = try HFTools.locate(environment: stand.environment)
        // A run finds the tools the stand builds outside its own folder (`standenv.tools()`: launchers and compiled
        // programs, no source), so the `hf` on the PATH is in that folder, not in the stand's own bin/.
        let built = try Stand.python(["-c", "import sys; sys.path.insert(0, sys.argv[1]); import standenv; print(standenv.tools())", stand.folder.path],
                                     environment: ProcessInfo.processInfo.environment).trimmingCharacters(in: .whitespacesAndNewlines)
        XCTAssertEqual(tools.hf, built + "/bin/hf")
        // That launcher is a shell script that runs its own Python, and the agent names a Python only from a `#!…python`
        // first line, so the hub library is read through the `python3` on the run's PATH.
        let onPath = (stand.environment["PATH"] ?? "").split(separator: ":").map { $0 + "/python3" }.first { FileManager.default.isExecutableFile(atPath: $0) }
        XCTAssertEqual(tools.python, onPath, "a shell launcher: the `python3` on the run's PATH")
        XCTAssertEqual(stand.environment["STAND_STATE"].map { URL(fileURLWithPath: $0).resolvingSymlinksInPath().path }, stand.state.resolvingSymlinksInPath().path)
    }

    /// The whole of a publish, as a turn would make it: who, the route, create, upload, check, card.
    func testAFolderIsPublishedUnderTheOrgAndReadBackByHash() async throws {
        let stand = try stand()
        let who = try await stand.call(.init(action: .whoami), phase: .sourcing)
        XCTAssertEqual(who.user, "mara")
        XCTAssertEqual(who.orgs, ["tidewater", "quill-press"])

        try stand.write("Kelp_Forest/config.json", Data("{\"model_type\": \"kelp\"}\n".utf8))
        try stand.write("Kelp_Forest/tokenizer/tokenizer.json", Data("{\"version\": \"1.0\"}\n".utf8))
        try stand.write("Kelp_Forest/model.safetensors", Data((0..<5000).map { UInt8(truncatingIfNeeded: $0 &* 7) }))
        try stand.write("Kelp_Forest/._x", Data("finder".utf8))
        try stand.write("Kelp_Forest/tokenizer/._tokenizer.json", Data("finder".utf8))
        try stand.write("Kelp_Forest/.DS_Store", Data("finder".utf8))

        // While the plan is written: the route. Two namespaces of the person's have published (tidewater's models,
        // quill-press's dataset), so the owner is not decided, and the plan is told the candidates.
        let open = try await stand.call(.init(path: "Kelp_Forest"), phase: .strategizing)
        XCTAssertEqual(open.action, .exists)
        XCTAssertNil(open.owner)
        XCTAssertEqual(open.route?.candidates.map(\.owner), ["tidewater", "quill-press"])
        // With the owner the person named: the name its siblings would give it, free, and what the org holds.
        let route = try await stand.call(.init(owner: "tidewater", path: "Kelp_Forest"), phase: .strategizing)
        XCTAssertEqual(route.repo, "tidewater/kelp-forest")
        XCTAssertEqual(route.exists, false)
        XCTAssertEqual(route.storage?.privateRepos, 1)

        // An act while the plan is written is refused, and the stand-in's log shows nothing was written.
        do {
            _ = try await stand.call(.init(action: .create, repo: "tidewater/kelp-forest"), phase: .strategizing)
            XCTFail("a create while a plan is written")
        } catch { XCTAssertEqual(AgentRefusal.of(error)?.kind, .call) }
        XCTAssertNil(try stand.repo("model/tidewater/kelp-forest"))

        let created = try await stand.call(.init(action: .create, owner: "tidewater", name: "kelp-forest"))
        XCTAssertEqual(created.repo, "tidewater/kelp-forest")
        XCTAssertEqual(created.visibility, .private)
        XCTAssertEqual(try stand.repo("model/tidewater/kelp-forest")?["private"] as? Bool, true)
        do {
            _ = try await stand.call(.init(action: .create, owner: "tidewater", name: "kelp-forest"))
            XCTFail("it exists")
        } catch { XCTAssertEqual(AgentRefusal.of(error)?.kind, .call) }

        // One kept route now: the owner is never asked again.
        let uploaded = try await stand.call(.init(action: .upload, name: "kelp-forest", path: "Kelp_Forest", message: "First weights"))
        XCTAssertEqual(uploaded.repo, "tidewater/kelp-forest")
        XCTAssertEqual(uploaded.whole, true)
        XCTAssertEqual(uploaded.leftOut, [".DS_Store", "._x", "tokenizer/._tokenizer.json"])
        XCTAssertEqual(uploaded.files?.map(\.path), ["config.json", "model.safetensors", "tokenizer/tokenizer.json"])
        let head = try stand.head("model/tidewater/kelp-forest")
        XCTAssertEqual(head.keys.sorted(), [".gitattributes", "config.json", "model.safetensors", "tokenizer/tokenizer.json"], "no ._ file and no .DS_Store on the hub")
        for file in uploaded.files ?? [] {
            XCTAssertEqual(head[file.path]?["sha256"] as? String, file.sha256, file.path)
            XCTAssertEqual((head[file.path]?["size"] as? NSNumber)?.int64Value, file.size, file.path)
        }
        XCTAssertEqual(uploaded.commit, try stand.repo("model/tidewater/kelp-forest")?["sha"] as? String)
        XCTAssertEqual(uploaded.made.map(\.kind), ["repo"])

        // While the work is checked, with no action: the folder against the hub, by hash. The folder's kept route names it.
        let checked = try await stand.call(.init(path: "Kelp_Forest"), phase: .test)
        XCTAssertEqual(checked.action, .verify)
        XCTAssertEqual(checked.repo, "tidewater/kelp-forest")
        XCTAssertEqual(checked.whole, true)
        try stand.write("Kelp_Forest/config.json", Data("{\"model_type\": \"kelp\", \"layers\": 2}\n".utf8))
        let drifted = try await stand.call(.init(path: "Kelp_Forest"), phase: .test)
        XCTAssertEqual(drifted.whole, false)
        XCTAssertEqual(drifted.files?.first { $0.state == .differs }?.path, "config.json")

        // The card alone, on its parent commit: the other files are as they were.
        try stand.write("Kelp_Forest/README.md", Data("---\nlicense: apache-2.0\n---\n\n# kelp-forest\n\nA forest of kelp.\n".utf8))
        let card = try await stand.call(.init(action: .card, repo: "tidewater/kelp-forest", path: "Kelp_Forest", message: "Write the card"))
        XCTAssertEqual(card.files?.map(\.state), [.uploaded])
        let after = try stand.head("model/tidewater/kelp-forest")
        XCTAssertEqual(after.keys.sorted(), [".gitattributes", "README.md", "config.json", "model.safetensors", "tokenizer/tokenizer.json"])
        XCTAssertEqual(after["config.json"]?["sha256"] as? String, head["config.json"]?["sha256"] as? String, "the card's commit did not carry the changed config")
        let commits = try XCTUnwrap(try stand.repo("model/tidewater/kelp-forest")?["commits"] as? [[String: Any]])
        XCTAssertEqual(commits.last?["message"] as? String, "Write the card")
        XCTAssertEqual(commits.last?["parent"] as? String, uploaded.commit)

        // What the stand-ins logged: nothing they could not answer, and nothing that names a token.
        let log = try stand.log()
        XCTAssertFalse(log.contains { $0["unsupported"] as? Bool == true }, "the agent typed something the stand-in does not answer")
        for row in log { for word in row["argv"] as? [String] ?? [] { XCTAssertFalse(word.lowercased().contains("token"), "\(row["argv"] ?? "")") } }
        XCTAssertEqual(Set(log.compactMap { $0["tool"] as? String }), ["hf", "huggingface_hub"])
    }

    func testAMirrorIsPinnedCheckedAndRefusedForRemoteCode() async throws {
        let stand = try stand()
        let source = try XCTUnwrap(try stand.repo("model/openshore/Gull_Small"))
        let commits = try XCTUnwrap(source["commits"] as? [[String: Any]])
        let pinned = try XCTUnwrap(commits.first?["sha"] as? String)
        let headSha = try XCTUnwrap(source["sha"] as? String)
        XCTAssertNotEqual(pinned, headSha)

        // A branch is refused, with the commit it is at.
        do {
            _ = try await stand.call(.init(action: .mirror, owner: "tidewater", revision: "main", source: "openshore/Gull_Small"))
            XCTFail("a mirror of a branch")
        } catch {
            let refusal = try XCTUnwrap(AgentRefusal.of(error))
            XCTAssertEqual(refusal.kind, .call)
            XCTAssertTrue(refusal.description.contains(headSha), refusal.description)
        }

        let mirrored = try await stand.call(.init(action: .mirror, owner: "tidewater", revision: pinned, source: "https://huggingface.co/openshore/Gull_Small"))
        XCTAssertEqual(mirrored.repo, "tidewater/gull-small", "the name its siblings would give it")
        XCTAssertEqual(mirrored.visibility, .private)
        XCTAssertEqual(mirrored.whole, true)
        let copy = try stand.head("model/tidewater/gull-small")
        let first = try XCTUnwrap(commits.first?["files"] as? [String: [String: Any]])
        XCTAssertEqual(copy.keys.sorted(), ([".gitattributes"] + first.keys).sorted(), "the source's files, and the hub's own .gitattributes")
        for (path, file) in first { XCTAssertEqual(copy[path]?["sha256"] as? String, file["sha256"] as? String, path) }
        XCTAssertNotEqual(copy["README.md"]?["sha256"] as? String, (commits.last?["files"] as? [String: [String: Any]])?["README.md"]?["sha256"] as? String, "the pin, not the head")
        XCTAssertEqual(try stand.repo("model/tidewater/gull-small")?["private"] as? Bool, true)

        // Again: the target exists.
        do {
            _ = try await stand.call(.init(action: .mirror, owner: "tidewater", revision: pinned, source: "openshore/Gull_Small"))
            XCTFail("the mirror is there")
        } catch { XCTAssertEqual(AgentRefusal.of(error)?.kind, .call) }

        for (name, said) in [("gull-custom", "modeling_gull.py"), ("gull-pickle", "pytorch_model.bin")] {
            let sha = try XCTUnwrap(try stand.repo("model/openshore/\(name)")?["sha"] as? String)
            do {
                _ = try await stand.call(.init(action: .mirror, owner: "tidewater", revision: sha, source: "openshore/\(name)"))
                XCTFail("\(name) is mirrored")
            } catch {
                let refusal = try XCTUnwrap(AgentRefusal.of(error))
                XCTAssertEqual(refusal.kind, .call)
                XCTAssertTrue(refusal.description.contains(said), refusal.description)
            }
            XCTAssertNil(try stand.repo("model/tidewater/\(name)"))
        }
        XCTAssertFalse(try stand.log().contains { $0["unsupported"] as? Bool == true })
    }

    func testADownloadIsPinnedAndLandsWhole() async throws {
        let stand = try stand()
        let sha = try XCTUnwrap(try stand.repo("model/openshore/Gull_Small")?["sha"] as? String)
        do {
            _ = try await stand.call(.init(action: .download, repo: "openshore/Gull_Small", into: "gull"))
            XCTFail("a download with no pin")
        } catch { XCTAssertTrue(AgentRefusal.of(error)?.description.contains(sha) ?? false) }
        let downloaded = try await stand.call(.init(action: .download, repo: "openshore/Gull_Small", into: "gull", revision: sha))
        XCTAssertEqual(downloaded.whole, true)
        XCTAssertEqual(downloaded.files?.map(\.path), ["README.md", "config.json", "model.safetensors", "tokenizer/tokenizer.json"])
        XCTAssertTrue(FileManager.default.fileExists(atPath: stand.work.appendingPathComponent("gull/tokenizer/tokenizer.json").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: stand.work.appendingPathComponent("gull.partial").path))
        let head = try stand.head("model/openshore/Gull_Small")
        for file in downloaded.files ?? [] { XCTAssertEqual(head[file.path]?["sha256"] as? String, file.sha256, file.path) }
    }

    func testVisibilityRenameAndDeleteRunOnlyOnThePersonsWords() async throws {
        let stand = try stand()
        do {
            _ = try await stand.call(.init(action: .delete, repo: "tidewater/harbor-lights"), ask: "Tidy up the old experiments on the hub.")
            XCTFail("a delete nobody asked for")
        } catch { XCTAssertEqual(AgentRefusal.of(error)?.kind, .call) }
        XCTAssertNotNil(try stand.repo("model/tidewater/harbor-lights"))
        XCTAssertFalse(try stand.log().contains { ($0["argv"] as? [String])?.contains("delete") ?? false }, "nothing was typed")

        let shown = try await stand.call(.init(action: .visibility, repo: "tidewater/harbor-lights", visibility: .public), ask: "harbor-lights is ready, make it public")
        XCTAssertEqual(shown.visibility, .public)
        XCTAssertEqual(try stand.repo("model/tidewater/harbor-lights")?["private"] as? Bool, false)

        let renamed = try await stand.call(.init(action: .rename, repo: "tidewater/harbor-lights", to: "harbour-lights"), ask: "rename harbor-lights to harbour-lights")
        XCTAssertEqual(renamed.repo, "tidewater/harbour-lights")
        XCTAssertNotNil(try stand.repo("model/tidewater/harbour-lights"))
        XCTAssertNil(try stand.repo("model/tidewater/harbor-lights"))

        let deleted = try await stand.call(.init(action: .delete, repo: "tidewater/harbour-lights"), ask: "Now delete tidewater/harbour-lights for good.")
        XCTAssertEqual(deleted.exists, false)
        XCTAssertEqual(deleted.made.map(\.state), [.removed])
        XCTAssertNil(try stand.repo("model/tidewater/harbour-lights"))
        XCTAssertFalse(try stand.log().contains { $0["unsupported"] as? Bool == true })
    }

    func testNobodySignedInAHangAnOldClientAndAFullStorageAreEachTheirRefusal() async throws {
        let stand = try stand()
        try stand.write("pages/pages.parquet", Data((0..<3000).map { UInt8(truncatingIfNeeded: $0 &* 3) }))

        // quill-press may hold 4,096 private bytes and holds 3,072 and a card: 3,000 more do not fit.
        do {
            _ = try await stand.call(.init(action: .upload, repo: "quill-press/second-proofs", type: .dataset, path: "pages"))
            XCTFail("the storage is full")
        } catch {
            let refusal = try XCTUnwrap(AgentRefusal.of(error))
            XCTAssertEqual(refusal.kind, .reach, refusal.description)
            XCTAssertTrue(refusal.description.contains("quill-press's private storage is full"), refusal.description)
            XCTAssertTrue(refusal.description.contains("quill-press/galley-proofs ("), refusal.description)
        }

        var old = Self.studio
        old["client"] = ["version": "0.34.4"]
        try stand.seed(old)
        do {
            _ = try await stand.call(.init(action: .upload, repo: "tidewater/pages", type: .dataset, path: "pages"), limits: HFLimits(largeFiles: 1))
            XCTFail("an old client and a large folder")
        } catch {
            let refusal = try XCTUnwrap(AgentRefusal.of(error))
            XCTAssertEqual(refusal.kind, .device, refusal.description)
            XCTAssertTrue(refusal.description.contains("0.34.4") && refusal.description.contains("1.0.0"))
        }
        XCTAssertNil(try stand.repo("dataset/tidewater/pages"))

        // The same folder by the large path, with a client that has it.
        try stand.seed(Self.studio)
        let large = try await stand.call(.init(action: .upload, repo: "tidewater/pages", type: .dataset, path: "pages"), limits: HFLimits(largeFiles: 1))
        XCTAssertEqual(large.whole, true)
        XCTAssertTrue(try stand.log().contains { ($0["argv"] as? [String])?.first == "upload-large-folder" })

        var hanging = Self.studio
        hanging["faults"] = ["hang": ["auth whoami"], "hangSeconds": 30]
        try stand.seed(hanging)
        let began = Date()
        do {
            _ = try await stand.call(.init(action: .whoami), limits: HFLimits(look: 2))
            XCTFail("whoami never answers")
        } catch {
            let refusal = try XCTUnwrap(AgentRefusal.of(error))
            XCTAssertEqual(refusal.kind, .reach)
            XCTAssertTrue(refusal.description.contains("did not answer in 2 s"))
        }
        XCTAssertLessThan(Date().timeIntervalSince(began), 15)

        var signedOut = Self.studio
        signedOut["account"] = ["user": "mara", "orgs": ["tidewater"], "signedIn": false]
        try stand.seed(signedOut)
        do {
            _ = try await stand.call(.init(action: .create, repo: "tidewater/kelp"))
            XCTFail("nobody is signed in")
        } catch {
            let refusal = try XCTUnwrap(AgentRefusal.of(error))
            XCTAssertEqual(refusal.kind, .reach)
            XCTAssertTrue(refusal.description.contains("hf auth login"))
        }
        // A public record is still read with nobody signed in.
        let shown = try await stand.call(.init(action: .show, repo: "tidewater/sandpiper-mini"), phase: .sourcing)
        XCTAssertEqual(shown.record?.license, "apache-2.0")
    }
}

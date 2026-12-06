import Foundation
import GraniteAgents
import HFCore
import XCTest
@testable import HFAgent

/// The package as an app finds it: by its record, with the schema a model is shown and the guide a host prompts with.
final class HFAgentTests: XCTestCase {
    nonisolated(unsafe) static var tools: URL?
    nonisolated(unsafe) static var path: String?

    override class func setUp() {
        super.setUp()
        // A call through the roster runs the `hf` on the PATH: here, one written for the test, never the person's.
        tools = try? FakeTools.folder()
        path = ProcessInfo.processInfo.environment["PATH"]
        if let tools { setenv("PATH", tools.path + ":" + (path ?? "/usr/bin:/bin"), 1) }
    }

    override func tearDown() {
        // A login a test made is forgotten, so each test starts as the tools were written.
        if let tools = Self.tools { FakeTools.signOut(tools) }
        unsetenv("FAKE_HF_SIGNED_OUT")
        super.tearDown()
    }

    override class func tearDown() {
        if let path { setenv("PATH", path, 1) }
        if let tools { try? FileManager.default.removeItem(at: tools) }
        unsetenv("FAKE_HF_SIGNED_OUT")
        super.tearDown()
    }

    func testTheRecordIsFoundWithNothingListed() throws {
        let hf = try XCTUnwrap(GraniteRoster.discovered().package("hf"), "the record is in this test binary")
        XCTAssertEqual(hf.module, "HFAgent")
        XCTAssertEqual(hf.summary, HFAgent.summary)
        XCTAssertEqual(hf.lanes, 2)
        XCTAssertEqual(hf.makes.map(\.kind), ["repo", "file", "download", "cli"])
        XCTAssertEqual(hf.secrets, [AgentSecret(name: "HF_TOKEN", why: HFSecret.token.why, url: "https://huggingface.co/settings/tokens")])
    }

    func testTheSchemaIsWhatAModelIsShown() {
        let hf = AnyAgentPackage(HFAgent.self)
        XCTAssertEqual(hf.schema, .object([
            .init(name: "action", schema: .choice(["whoami", "show", "exists", "list", "search", "verify", "setup", "login", "create", "download", "upload", "card",
                                                    "mirror", "visibility", "rename", "delete"]), required: false),
            .init(name: "repo", schema: .string, required: false),
            .init(name: "owner", schema: .string, required: false),
            .init(name: "name", schema: .string, required: false),
            .init(name: "type", schema: .choice(["model", "dataset", "space"]), required: false),
            .init(name: "visibility", schema: .choice(["private", "public"]), required: false),
            .init(name: "path", schema: .string, required: false),
            .init(name: "into", schema: .string, required: false),
            .init(name: "revision", schema: .string, required: false),
            .init(name: "message", schema: .string, required: false),
            .init(name: "files", schema: .array(.string), required: false),
            .init(name: "source", schema: .string, required: false),
            .init(name: "query", schema: .string, required: false),
            .init(name: "to", schema: .string, required: false),
        ]))
        XCTAssertEqual(Set(hf.fields.keys), ["action", "repo", "owner", "name", "type", "visibility", "path", "into", "revision", "message", "files", "source", "query", "to"],
                       "a note beside every field the model sees")
        XCTAssertEqual(HFAction.allCases.map(\.rawValue), ["whoami", "show", "exists", "list", "search", "verify", "setup", "login", "create", "download", "upload",
                                                           "card", "mirror", "visibility", "rename", "delete"])
        // No field takes a token, and none names where the CLI keeps its login.
        for name in hf.fields.keys { XCTAssertFalse(name.lowercased().contains("token")) }
    }

    /// `Schema/` is what `craft agents schema hf` writes from the record: the fields, the actions and the kinds there are
    /// the record's own.
    func testTheSchemaFilesSayWhatTheRecordSays() throws {
        let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Schema")
        let hf = AnyAgentPackage(HFAgent.self)
        let input = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(contentsOf: folder.appendingPathComponent("hf.input.schema.json"))) as? [String: Any])
        let properties = try XCTUnwrap(input["properties"] as? [String: [String: Any]])
        XCTAssertEqual(Set(properties.keys), Set(hf.fields.keys))
        for (name, note) in hf.fields { XCTAssertEqual(properties[name]?["description"] as? String, note, name) }
        XCTAssertEqual(properties["action"]?["enum"] as? [String], HFAction.allCases.map(\.rawValue))
        let answer = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(contentsOf: folder.appendingPathComponent("hf.answer.schema.json"))) as? [String: Any])
        let made = (((answer["properties"] as? [String: Any])?["made"] as? [String: Any])?["items"] as? [String: Any])?["properties"] as? [String: Any]
        XCTAssertEqual((made?["kind"] as? [String: Any])?["enum"] as? [String], hf.makes.map(\.kind))
        let page = try String(contentsOf: folder.appendingPathComponent("HF.md"), encoding: .utf8)
        XCTAssertTrue(page.contains(hf.summary.prefix(1).uppercased() + hf.summary.dropFirst()))
        for make in hf.makes { XCTAssertTrue(page.contains("| `\(make.kind)` | \(make.what) |"), make.kind) }
    }

    func testItSaysWhereItIsAvailableWhatItNeedsAndWhatItKeeps() {
        let hf = AnyAgentPackage(HFAgent.self)
        XCTAssertEqual(hf.phases, [.sourcing, .strategizing, .craft, .test])
        XCTAssertEqual(hf.requires, [.internet])
        XCTAssertTrue(hf.keeps?.hasPrefix("its routes") ?? false)
        XCTAssertTrue(hf.keeps?.contains("nothing of your login") ?? false)
        XCTAssertEqual(Set(HFMoment.allCases.map(\.rawValue)), Set(AgentPhase.allCases.map(\.rawValue)), "the core's moments are Granite's phases, by name")
        for moment in HFMoment.allCases { XCTAssertEqual(moment.changes, AgentPhase(rawValue: moment.rawValue)?.changes, "\(moment)") }
        XCTAssertTrue(hf.makes.allSatisfy { $0.into.isEmpty }, "it writes nothing of its own accord in the host's folder: a download lands where the call says")
        XCTAssertEqual(Set(hf.makes.map(\.kind)), Set(HFMade.Kind.allCases.map(\.rawValue)))
    }

    func testTheGuideSaysWhatAModelMustKnow() {
        let guide = AnyAgentPackage(HFAgent.self).guide
        for words in ["Tag hf for Hugging Face", "under the person's own login", "Never pass a token", "never ask the person to paste one into the conversation",
                      "`hf auth login`", "call `setup`", "installs or updates it with pip and reads back its version", "call `login`",
                      "asking the person to enter `HF_TOKEN` into the host, by name", "https://huggingface.co/settings/tokens", "the write scope",
                      "call `login` again", "`setup` and `login` change this Mac, so they wait for the work too", "is fixed by `setup`",
                      "available in every phase", "A call with no `action` does that phase's work", "every file with its size and hash",
                      "the route (the owner, the name the owner's other repositories would give it", "every file's size and SHA-256",
                      "While a turn gathers and plans, every call only looks", "the refusal gives the plan step to write",
                      "`whoami`", "`show`", "`exists`", "`list`", "`search`", "`verify`",
                      "`create` makes a repository private unless `visibility` says `public`", "refused when the name is taken",
                      "leaves `._*` and `.DS_Store` out", "answers only after every file's hash on the hub matches the local file",
                      "`card` commits README.md alone, on the commit it just read", "a repository's model card is the README the hub holds", "`download` is pinned to a full commit id",
                      "a branch is refused with the commit it is at", "only when every file is whole",
                      "`mirror` copies `source` at a pinned `revision`", "runs its own code, ships pickle weights or states no license",
                      "when a hash differs after the copy", "run only when the person's own message asks for them", "Never call them to tidy up",
                      "Leave `owner` out unless the person named one", "refused with both listed", "never guess",
                      "`made`", "`leftOut`", "`reach`", "`device`", "`call` is yours to correct",
                      "Conversion is not this agent's", "never converts, quantizes or edits weights"] {
            XCTAssertTrue(guide.contains(words), "the guide says \(words)")
        }
        XCTAssertFalse(guide.contains("\n"), "one paragraph, as a host's prompt carries it")
    }

    /// The call as a host makes it: JSON in, JSON out by the answer standard. The `hf` it runs is the test's own.
    func testACallThroughTheRosterAnswersByTheStandard() async throws {
        let answer = try await AnyAgentPackage(HFAgent.self).perform(Data(#"{"action": "whoami"}"#.utf8), host: AgentHost(phase: .sourcing))
        let result = try JSONDecoder().decode(HFResult.self, from: answer)
        XCTAssertEqual(result.action, .whoami)
        XCTAssertEqual(result.user, "mara")
        XCTAssertEqual(result.orgs, ["tidewater", "quill-press"])
        XCTAssertEqual(result.phase, "sourcing")
        XCTAssertEqual(result.paths, [])
        let object = try XCTUnwrap(try JSONSerialization.jsonObject(with: answer) as? [String: Any])
        XCTAssertEqual(object["format"] as? String, AgentAnswerStandard.format, "granite-answer/1, stamped by the runner")
        XCTAssertEqual((object["agent"] as? [String: Any])?["word"] as? String, "hf")
        for key in ["paths", "notes", "made", "expected", "problems", "action", "user", "orgs"] { XCTAssertNotNil(object[key], key) }
        for key in ["record", "files", "repo", "route"] { XCTAssertNil(object[key], "\(key) is there only when the call filled it") }
    }

    func testACallWithNoActionDoesItsPhasesWorkThroughTheSnippet() async throws {
        let answer = try await AnyAgentPackage(HFAgent.self).perform(Data(#"{"repo": "tidewater/sandpiper-mini"}"#.utf8), host: AgentHost(phase: .craft))
        let result = try JSONDecoder().decode(HFResult.self, from: answer)
        XCTAssertEqual(result.action, .show)
        XCTAssertEqual(result.commit, "97f5bcd4bc4dee732fd03cacf4508dd78af309c5")
        XCTAssertEqual(result.record?.license, "apache-2.0")
        XCTAssertEqual(result.record?.files.map(\.path), ["config.json", "model.safetensors"])
        XCTAssertEqual(result.record?.file("model.safetensors")?.sha256, "828b2ae8cb2b4782b31e9713bc08d6e940c4f86705a13ae696622b24cd4179b1")
        XCTAssertEqual(result.record?.usedStorage, 4321)
    }

    func testAnActMadeWhereNothingMayChangeIsRefusedAsACallToFix() async throws {
        for phase in [AgentPhase.sourcing, .strategizing] {
            do {
                _ = try await AnyAgentPackage(HFAgent.self).perform(Data(#"{"action": "upload", "repo": "tidewater/kelp", "path": "out"}"#.utf8), host: AgentHost(phase: phase))
                XCTFail("an upload while nothing may change")
            } catch {
                let refusal = try XCTUnwrap(AgentRefusal.of(error), "\(error)")
                XCTAssertEqual(refusal.kind, .call)
                XCTAssertTrue(refusal.description.contains("Upload out to tidewater/kelp on Hugging Face"), "it names the plan step: \(refusal.description)")
            }
        }
    }

    func testRefusalsCarryTheirKind() async throws {
        setenv("FAKE_HF_SIGNED_OUT", "1", 1)
        defer { unsetenv("FAKE_HF_SIGNED_OUT") }
        do {
            _ = try await AnyAgentPackage(HFAgent.self).perform(Data(#"{"action": "create", "repo": "tidewater/kelp"}"#.utf8), host: AgentHost(phase: .craft))
            XCTFail("nobody is signed in")
        } catch {
            let refusal = try XCTUnwrap(AgentRefusal.of(error), "\(error)")
            XCTAssertEqual(refusal.kind, .reach)
            XCTAssertTrue(refusal.description.contains("hf auth login"))
            XCTAssertTrue(refusal.description.contains("Call `login`"))
        }
        XCTAssertTrue(HFError.noCLI.description.contains("Call `setup`"))
        XCTAssertEqual(HFError.noCLI.refusal.kind, .device)
        XCTAssertEqual(HFError.notSignedIn.refusal.kind, .reach)
        XCTAssertEqual(HFError.call("which owner").refusal, AgentRefusal(.call, "which owner"))
        XCTAssertEqual(HFError(.call, ["one", "two"]).refusal.reasons, ["one", "two"])
    }

    func testAnActionThatIsNoneIsRefusedAsInput() async throws {
        do {
            _ = try await AnyAgentPackage(HFAgent.self).perform(Data(#"{"action": "convert"}"#.utf8), host: AgentHost())
            XCTFail("conversion is not its work")
        } catch {
            XCTAssertEqual(AgentRefusal.of(error)?.kind, .input, "\(error)")
        }
    }

    // MARK: setup and login

    /// A login as a host makes it: the token rides the host's secrets, never the input; the answer never holds it.
    func testALoginSignsInWithTheTokenTheHostHoldsAndNeverSaysIt() async throws {
        setenv("FAKE_HF_SIGNED_OUT", "1", 1)
        let host = AgentHost(phase: .craft, secrets: ["HF_TOKEN": FakeTools.token, "ANOTHER_TOKEN": "made-up-other"])
        let answer = try await AnyAgentPackage(HFAgent.self).perform(Data(#"{"action": "login"}"#.utf8), host: host)
        let result = try JSONDecoder().decode(HFResult.self, from: answer)
        XCTAssertEqual(result.action, .login)
        XCTAssertEqual(result.user, "mara", "read back by `hf auth whoami`")
        XCTAssertEqual(result.access, "write")
        XCTAssertEqual(result.interactions, [])
        XCTAssertFalse(String(decoding: answer, as: UTF8.self).contains(FakeTools.token))
        XCTAssertFalse(String(decoding: answer, as: UTF8.self).contains("made-up-other"))
        // The CLI keeps the login: the next call, with no token held, finds someone signed in.
        let next = try await AnyAgentPackage(HFAgent.self).perform(Data(#"{"action": "whoami"}"#.utf8), host: AgentHost(phase: .sourcing))
        XCTAssertEqual(try JSONDecoder().decode(HFResult.self, from: next).user, "mara")
    }

    /// With no token held and nobody signed in, the answer asks the person for one, by name, and the runner's check
    /// takes it: a declared secret, no value beside it.
    func testALoginWithNothingHeldAsksForTheTokenByName() async throws {
        setenv("FAKE_HF_SIGNED_OUT", "1", 1)
        let answer = try await AnyAgentPackage(HFAgent.self).perform(Data(#"{"action": "login"}"#.utf8), host: AgentHost(phase: .craft))
        let object = try XCTUnwrap(try JSONSerialization.jsonObject(with: answer) as? [String: Any])
        let asked = try XCTUnwrap(object["interactions"] as? [[String: Any]])
        XCTAssertEqual(asked.count, 1)
        XCTAssertEqual(asked[0]["kind"] as? String, "secret")
        XCTAssertEqual(asked[0]["name"] as? String, "HF_TOKEN")
        XCTAssertEqual(asked[0]["url"] as? String, "https://huggingface.co/settings/tokens")
        XCTAssertTrue((asked[0]["why"] as? String)?.contains("write scope") ?? false)
        XCTAssertEqual(Set(asked[0].keys), ["kind", "name", "why", "url", "title"], "nothing that could hold a value")
        XCTAssertNil(object["user"])
    }

    func testARefusedTokenIsAskedForAgain() async throws {
        setenv("FAKE_HF_SIGNED_OUT", "1", 1)
        let answer = try await AnyAgentPackage(HFAgent.self).perform(Data(#"{"action": "login"}"#.utf8),
                                                                    host: AgentHost(phase: .craft, secrets: ["HF_TOKEN": "not-a-real-token-1234"]))
        let result = try JSONDecoder().decode(HFResult.self, from: answer)
        XCTAssertEqual(result.interactions.map(\.kind), ["secret"])
        XCTAssertEqual(result.problems.map(\.kind), ["token"])
        XCTAssertFalse(String(decoding: answer, as: UTF8.self).contains("not-a-real-token-1234"))
    }

    func testSetupInstallsTheCLIWherePipPutsItAndReadsItBack() async throws {
        let bare = try FakeTools.folder(cli: false)
        defer { try? FileManager.default.removeItem(at: bare) }
        var environment = FakeTools.environment(bare)
        environment["PATH"] = bare.path + ":/usr/bin:/bin"
        let run = HFRun(runner: ProcessRunner(environment: environment), support: nil)
        let result = try await HFAgent.perform(.init(action: .setup), directory: nil, ask: nil, phase: .craft, run: run)
        XCTAssertEqual(result.version, "1.9.0")
        XCTAssertEqual(result.made.map(\.kind), ["cli"])
        XCTAssertEqual(result.made.first?.state, .written)
        XCTAssertEqual(result.paths, [bare.appendingPathComponent("hf").path])
        XCTAssertTrue(FileManager.default.isExecutableFile(atPath: bare.appendingPathComponent("hf").path))
        do {
            _ = try await HFAgent.perform(.init(action: .setup), directory: nil, ask: nil, phase: .sourcing, run: run)
            XCTFail("an install while the turn gathers")
        } catch {
            XCTAssertEqual(AgentRefusal.of(error)?.kind, .call)
            XCTAssertTrue("\(error)".contains("Install the Hugging Face CLI"), "\(error)")
        }
    }

    func testABigAnswerIsFittedNotCut() throws {
        var outcome = HFOutcome(action: .verify)
        outcome.files = (0..<400).map { HFFile(path: "shards/part-\($0).safetensors", size: 1_000_000, sha256: String(repeating: "ab", count: 32), state: $0 < 3 ? .differs : .matched) }
        outcome.leftOut = (0..<50).map { "shards/._part-\($0).safetensors" }
        outcome.made = [HFMade(kind: .repo, name: "tidewater/kelp", state: .written, path: "/support/routes.json")]
        outcome.paths = ["/support/routes.json"]
        let whole = HFResult(outcome)
        XCTAssertGreaterThan(whole.size, HFResult.limit)
        let result = whole.fitted()
        XCTAssertLessThanOrEqual(result.size, HFResult.limit + 400)
        XCTAssertEqual(result.files?.prefix(3).map(\.state), [.differs, .differs, .differs], "what needs attention is kept")
        XCTAssertEqual(result.problems.last?.kind, "trim")
        XCTAssertTrue(result.problems.last?.text.contains("of 400") ?? false)
        XCTAssertEqual(result.made.count, 1)
        XCTAssertEqual(result.paths, ["/support/routes.json"])
        XCTAssertEqual(HFResult(HFOutcome(action: .whoami)).fitted().problems, [], "a short answer is as it was")
    }
}

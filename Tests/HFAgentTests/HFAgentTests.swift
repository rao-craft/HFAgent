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
        XCTAssertEqual(hf.makes.map(\.kind), ["repo", "file", "download"])
    }

    func testTheSchemaIsWhatAModelIsShown() {
        let hf = AnyAgentPackage(HFAgent.self)
        XCTAssertEqual(hf.schema, .object([
            .init(name: "action", schema: .choice(["whoami", "show", "exists", "list", "search", "verify", "create", "download", "upload", "card", "mirror",
                                                    "visibility", "rename", "delete"]), required: false),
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
        XCTAssertEqual(HFAction.allCases.map(\.rawValue), ["whoami", "show", "exists", "list", "search", "verify", "create", "download", "upload", "card", "mirror",
                                                           "visibility", "rename", "delete"])
        // No field takes a token, and none names where the CLI keeps its login.
        for name in hf.fields.keys { XCTAssertFalse(name.lowercased().contains("token")) }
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
        for words in ["Tag hf for Hugging Face", "under the person's own login", "never takes, reads or prints a token, so never pass one", "`hf auth login`",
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
        }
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

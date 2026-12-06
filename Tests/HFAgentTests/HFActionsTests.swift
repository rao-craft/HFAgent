import Foundation
import GraniteAgents
import HFCore
import XCTest
@testable import HFAgent

/// hf's declaration against its own run: each action as the run's tables say it (`HFAction+Declared`, held to every
/// core test's outcome by `HeldRun`), the fields as the input takes them, the keys as the answer encodes them, and
/// answers through Granite's door, where every one is held to the action it says it did.
final class HFActionsTests: XCTestCase {
    nonisolated(unsafe) static var tools: URL?
    nonisolated(unsafe) static var path: String?

    let package = AnyAgentPackage(HFAgent.self)

    override class func setUp() {
        super.setUp()
        // A call through the door runs the `hf` on the PATH: here, one written for the test, never the person's.
        tools = try? FakeTools.folder()
        path = ProcessInfo.processInfo.environment["PATH"]
        if let tools { setenv("PATH", tools.path + ":" + (path ?? "/usr/bin:/bin"), 1) }
    }

    override func tearDown() {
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

    func testEachActionIsDeclaredAsItsRunDoesIt() throws {
        XCTAssertEqual(AgentActionCheck.problems(of: HFAgent.self), [])
        XCTAssertEqual(HFAgent.actions.map(\.name), HFAction.allCases.map(\.rawValue))
        for (action, hf) in zip(HFAgent.actions, HFAction.allCases) {
            XCTAssertEqual(action.effect.changes, hf.acts, hf.rawValue)
            XCTAssertEqual(action.reads, hf.reads.map(\.rawValue), hf.rawValue)
            XCTAssertEqual(action.required, hf.required.map(\.rawValue), hf.rawValue)
            XCTAssertEqual(action.gives, hf.gives.map(\.rawValue), hf.rawValue)
            XCTAssertEqual(action.mayGive, hf.mayGive.map(\.rawValue), hf.rawValue)
            XCTAssertEqual(action.makes, hf.makes.map(\.rawValue), hf.rawValue)
            XCTAssertEqual(action.knows, [], "\(hf.rawValue): it routes by what each call finds, not by a table")
        }
        let defaults = Dictionary(uniqueKeysWithValues: HFAgent.actions.map { ($0.name, $0.defaultIn) }.filter { !$0.1.isEmpty })
        XCTAssertEqual(defaults, ["show": [.sourcing, .craft], "list": [.sourcing, .craft], "exists": [.strategizing], "search": AgentPhase.allCases,
                                  "verify": [.test]])
        XCTAssertEqual(HFAgent.references, [])
        let entry = AgentWire.Entry(.package(package))
        XCTAssertEqual(entry.actions, HFAgent.actions, "the actions ride the entry")
        XCTAssertNil(entry.references)
        XCTAssertEqual(AgentActionCheck.problems(entry), [], "a host that cannot link it finds no problem either")
        XCTAssertEqual(entry.secrets?.map(\.name), ["HF_TOKEN"], "the conventional name a host withholds a pasted token by")
    }

    func testTheFieldsAreTheInputsAndTheKeysAreTheAnswers() throws {
        // What an action reads is the input's own fields, and what it gives is the answer's own keys, in their order.
        XCTAssertEqual(package.schema.fields.map(\.name), [AnyAgentPackage.actionField] + HFField.allCases.map(\.rawValue))
        XCTAssertEqual(package.output.fields.map(\.name), HFAnswerKey.allCases.map(\.rawValue))
        XCTAssertEqual(GraniteSchema.stops(of: HFResult.self), [], "every key is typed to its end")

        // An answer writes a key exactly when its outcome fills it.
        var full = HFOutcome(action: .verify, moment: .test)
        full.user = "mara"; full.orgs = []; full.owner = "tidewater"; full.repo = "tidewater/kelp"; full.type = .model; full.visibility = .private
        full.commit = String(repeating: "a", count: 40); full.url = "https://huggingface.co/tidewater/kelp"; full.exists = true
        full.route = HFRoute(owner: "tidewater", why: "the call names it"); full.naming = HFNaming(name: "kelp", why: "the call names it")
        full.record = RepoRecord(id: "tidewater/kelp", type: .model, visibility: .private, commit: String(repeating: "a", count: 40), files: [])
        full.files = []; full.leftOut = []; full.onlyOnHub = []; full.whole = true; full.repos = []
        full.storage = HFStorage(owner: "tidewater", privateRepos: 1, privateBytes: 1)
        full.source = HFSource(repo: "openshore/gull-small", commit: String(repeating: "b", count: 40), license: "mit", gated: "no", files: 1, bytes: 1, mayMirror: true, why: [])
        full.into = "/tmp/kelp"; full.version = "1.9.0"; full.access = "write"
        XCTAssertEqual(HFAnswerKey.filled(in: full), HFAnswerKey.allCases)
        for (outcome, keys) in [(full, HFAnswerKey.allCases), (HFOutcome(action: .whoami), []), (HFOutcome(action: .whoami, moment: .craft), [HFAnswerKey.phase])] {
            let own = try Self.object(JSONEncoder().encode(HFResult(outcome))).keys.filter { !AgentAnswerStandard.reserved.contains($0) }
            XCTAssertEqual(Set(own), Set(keys.map(\.rawValue)))
            XCTAssertEqual(Set(own), Set(HFAnswerKey.filled(in: outcome).map(\.rawValue)))
        }
    }

    /// The line a host's specs carry for it, in Granite's words, and the whole declaration it says where hf is used.
    func testTheLineIsTheDeclarations() {
        XCTAssertEqual(AgentActionStatement.line(package), "Actions, by `action` (left out, the phase's default): whoami (looks; gives user, orgs, phase?); show (looks; default in sourcing, craft; gives owner, repo, type, url, exists, visibility?, commit?, route?, record?, repos?, phase?); exists (looks; default in strategizing; gives type, user?, orgs?, owner?, repo?, visibility?, commit?, url?, exists?, route?, naming?, storage?, source?, phase?); list (looks; default in sourcing, craft; gives type, repos, user?, orgs?, owner?, route?, storage?, phase?); search(query) (looks; default in sourcing, strategizing, craft, test; gives type, repos, phase?); verify (looks; default in test; gives owner, repo, type, url, exists, leftOut, whole, visibility?, commit?, route?, files?, onlyOnHub?, phase?); setup (acts; gives version, phase?); login (acts; gives user?, orgs?, access?, phase?); create (acts; gives user, owner, repo, type, visibility, commit, url, exists, route?, phase?); download(repo) (acts; gives user, owner, repo, type, visibility, commit, url, exists, files, whole, into, phase?); upload(path) (acts; gives user, owner, repo, type, visibility, commit, url, exists, files, leftOut, whole, route?, phase?); card (acts; gives user, owner, repo, type, visibility, commit, url, exists, files, whole, route?, phase?); mirror(source) (acts; gives user, owner, repo, type, visibility, commit, url, exists, naming, files, whole, source, route?, phase?); visibility(visibility) (acts; gives user, owner, repo, type, visibility, commit, url, exists, phase?); rename(to) (acts; gives user, owner, repo, type, visibility, commit, url, exists, phase?); delete (acts; gives user, owner, repo, type, exists, phase?).")
        let said = AgentActionStatement.said(package, named: "hf").split(separator: "\n").map(String.init)
        XCTAssertEqual(said.first, "What each `action` does, as hf declares it:")
        XCTAssertEqual(said.count, 1 + HFAction.allCases.count, "a line for each action, and no table")
        XCTAssertTrue(said.contains("- whoami: looks; reads no field; gives user, orgs, phase?"), said.joined(separator: "\n"))
        XCTAssertTrue(said.contains("- download: acts; reads repo, owner, name, type, into, revision, files; requires repo; makes download, file; gives user, owner, repo, type, visibility, commit, url, exists, files, whole, into, phase?"), said.joined(separator: "\n"))
    }

    /// A look and an act through the door every call passes, where Granite holds each answer to its action; and the
    /// same answers held by hand to the answer standard and the declaration.
    func testALookAndAnActAnswerThroughTheDoorKeepTheirDeclaration() async throws {
        let looked = try await package.perform(Data(#"{"action": "whoami"}"#.utf8), host: AgentHost(phase: .sourcing))
        XCTAssertEqual(try breaks(looked, named: "whoami", phase: .sourcing), [])
        let shown = try await package.perform(Data(#"{"repo": "tidewater/sandpiper-mini"}"#.utf8), host: AgentHost(phase: .craft))
        XCTAssertEqual(try Self.object(shown)["action"], .string("show"), "a call that names none does its phase's look")
        XCTAssertEqual(try breaks(shown, named: nil, phase: .craft), [])

        let setup = try await package.perform(Data(#"{"action": "setup"}"#.utf8), host: AgentHost(phase: .craft))
        XCTAssertEqual(try Self.object(setup)["version"], .string("1.9.0"))
        XCTAssertEqual(try breaks(setup, named: "setup", phase: .craft), [])
        setenv("FAKE_HF_SIGNED_OUT", "1", 1)
        let login = try await package.perform(Data(#"{"action": "login"}"#.utf8), host: AgentHost(phase: .craft, secrets: ["HF_TOKEN": FakeTools.token]))
        XCTAssertEqual(try Self.object(login)["access"], .string("write"))
        XCTAssertEqual(try breaks(login, named: "login", phase: .craft), [])

        // An act answer with a key its action does not give is the package's own bug, refused as `answer`.
        var broken = try Self.object(setup)
        broken["record"] = .object([:])
        XCTAssertEqual(try breaks(AgentJSON.object(broken).data(), named: "setup", phase: .craft),
                       ["`record` is not a key `setup` gives: it gives `version`, `phase`"])
    }

    /// A call that names an action and leaves out a field it requires is refused as `input` before anything runs.
    func testACallThatLeavesOutARequiredFieldIsRefusedBeforeItRuns() async throws {
        for action in HFAction.allCases where !action.required.isEmpty {
            do {
                _ = try await package.perform(Data(#"{"action": "\#(action.rawValue)"}"#.utf8), host: AgentHost(phase: .craft))
                XCTFail("\(action) with none of what it requires")
            } catch {
                let refusal = try XCTUnwrap(AgentRefusal.of(error), "\(error)")
                XCTAssertEqual(refusal.kind, .input, action.rawValue)
                XCTAssertEqual(refusal.reasons, action.required.map { "`\(action.rawValue)` requires `\($0.rawValue)`: the call left it out" })
            }
        }
    }

    /// Every way `answer`, given to a call that named `named` in `phase`, breaks the answer standard or the action it
    /// says it did; empty when it keeps both. What the runner stamps on it (`format`, `agent`) is taken off first: the
    /// standard reads an answer as the package encodes it.
    func breaks(_ answer: Data, named: String?, phase: AgentPhase) throws -> [String] {
        let object = try Self.object(answer).filter { !AgentAnswerStandard.stamped.contains($0.key) }
        return AgentAnswerCheck.problems(in: object, word: package.word, makes: package.makes, directory: nil, quiet: phase.changes ? nil : phase)
            + AgentAnswerCheck.actionProblems(in: object, word: package.word, actions: package.actions, output: package.output,
                                              named: named, phase: phase, phases: package.phases, directory: nil)
    }

    static func object(_ data: Data) throws -> [String: AgentJSON] {
        guard case .object(let object)? = AgentJSON(data: data) else { throw HFError.call("not an object") }
        return object
    }
}

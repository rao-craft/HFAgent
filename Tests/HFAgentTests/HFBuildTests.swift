import Foundation
import GraniteAgents
import HFCore
import XCTest
@testable import HFAgent

/// The package installed as Craft installs it (Granite's `AgentInstaller`: a runner of one executable, built in
/// release, into a folder of the test's own) and called over the wire in a process of its own. Gated (`HF_BUILD=1`): a
/// build takes a minute. The `hf` and `python3` the runner finds are the test's own (`FakeTools`), first on the PATH it
/// is given: no real CLI, pip or login is reached.
final class HFBuildTests: XCTestCase {
    func testTheInstalledRunnerAnswersOverTheWire() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["HF_BUILD"] == "1", "set HF_BUILD=1 to install and run the agent")
        let package = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let shelf = try Self.folder()
        // A copy, as Craft installs from a clone: `swift test` holds this package's own folder, and the installer's
        // `swift package dump-package` there would wait on it for good.
        let source = try Self.folder().appendingPathComponent("HFAgent")
        try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
        for item in ["Package.swift", "Package.resolved", "Sources", "Tests"] {
            try FileManager.default.copyItem(at: package.appendingPathComponent(item), to: source.appendingPathComponent(item))
        }
        let installation = try await AgentInstaller(folder: shelf).install(.path(source.path))
        XCTAssertEqual(installation.name, "HFAgent")
        let executable = AgentShelf(folder: shelf).executable(of: installation)

        let entries = try await AgentProcess(executable: executable).describe()
        XCTAssertEqual(entries.map(\.word), ["hf"])
        XCTAssertEqual(entries[0].phases, [.sourcing, .strategizing, .craft, .test], "where it is available rides its entry")
        XCTAssertEqual(entries[0].requires, [.internet])
        XCTAssertEqual((entries[0].makes ?? []).map(\.kind), ["repo", "file", "download", "cli"])
        XCTAssertTrue(entries[0].keeps?.hasPrefix("its routes") ?? false)
        XCTAssertEqual(entries[0].secrets?.map(\.name), ["HF_TOKEN"], "the secret it may ask for rides its entry, by name")
        XCTAssertEqual(entries[0].actions, HFAgent.actions, "its declared actions ride its entry")
        XCTAssertEqual(AgentActionCheck.problems(entries[0]), [], "a host that cannot link it finds no problem in them")

        let tools = try FakeTools.folder()
        let environment = FakeTools.environment(tools)
        let support = shelf.appendingPathComponent("support").path
        let answer = try await AgentProcess(executable: executable, environment: environment)
            .perform(word: "hf", input: Data(#"{"action": "whoami"}"#.utf8), host: AgentHost(ask: "who am I on Hugging Face?", phase: .sourcing, support: support))
        let result = try JSONDecoder().decode(HFResult.self, from: answer)
        XCTAssertEqual(result.user, "mara")
        XCTAssertEqual(result.orgs, ["tidewater", "quill-press"])
        XCTAssertEqual(result.phase, "sourcing", "the phase a call was made in crosses the wire on the host's offer")

        // With no action, the phase's work: while the work is done, the record, read through the library's snippet.
        let shown = try await AgentProcess(executable: executable, environment: environment)
            .perform(word: "hf", input: Data(#"{"repo": "tidewater/sandpiper-mini"}"#.utf8), host: AgentHost(phase: .craft, support: support))
        let record = try JSONDecoder().decode(HFResult.self, from: shown)
        XCTAssertEqual(record.action, .show)
        XCTAssertEqual(record.record?.files.map(\.path), ["config.json", "model.safetensors"])

        // Through a package described from the entry, as a host that cannot link the runner holds it: the host's own
        // door holds each answer to its action, a look and an act alike, and a call missing a field its action requires
        // is refused there as `input`, with no process started.
        guard case .package(let described) = entries[0].rosterEntry(perform: { input, host in
            try await AgentProcess(executable: executable, environment: environment).perform(word: "hf", input: input, host: host)
        }) else { return XCTFail("hf is a package") }
        let looked = try await described.perform(Data(#"{"action": "whoami"}"#.utf8), host: AgentHost(phase: .sourcing, support: support))
        XCTAssertEqual(try JSONDecoder().decode(HFResult.self, from: looked).action, .whoami)
        let ready = try await described.perform(Data(#"{"action": "setup"}"#.utf8), host: AgentHost(phase: .craft, support: support))
        XCTAssertEqual(try JSONDecoder().decode(HFResult.self, from: ready).version, "1.9.0")
        do {
            _ = try await described.perform(Data(#"{"action": "upload", "repo": "tidewater/kelp"}"#.utf8), host: AgentHost(phase: .craft, support: support))
            XCTFail("an upload of nothing")
        } catch {
            XCTAssertEqual(AgentRefusal.of(error)?.reasons, ["`upload` requires `path`: the call left it out"], "\(error)")
        }

        // A refusal crosses the wire with its kind (as Granite's `AgentRemoteError.refused`): an act where nothing may
        // change, and nobody signed in.
        do {
            _ = try await AgentProcess(executable: executable, environment: environment)
                .perform(word: "hf", input: Data(#"{"action": "delete", "repo": "tidewater/sandpiper-mini"}"#.utf8),
                         host: AgentHost(ask: "delete tidewater/sandpiper-mini", phase: .strategizing, support: support))
            XCTFail("a delete while a plan is written")
        } catch AgentRemoteError.refused(_, let refusal, let message) {
            XCTAssertEqual(refusal.kind, .call, message)
            XCTAssertTrue(message.contains("Delete tidewater/sandpiper-mini on Hugging Face"), "the plan step to write crosses with it: \(message)")
        }
        let signedOut = FakeTools.environment(tools, more: ["FAKE_HF_SIGNED_OUT": "1"])
        do {
            _ = try await AgentProcess(executable: executable, environment: signedOut)
                .perform(word: "hf", input: Data(#"{"action": "create", "repo": "tidewater/kelp"}"#.utf8), host: AgentHost(phase: .craft, support: support))
            XCTFail("nobody is signed in")
        } catch AgentRemoteError.refused(_, let refusal, let message) {
            XCTAssertEqual(refusal.kind, .reach, message)
            XCTAssertTrue(message.contains("hf auth login"), message)
            XCTAssertTrue(message.contains("Call `login`"), message)
        }

        // A login with nothing held asks for the token by name; with the token in the host's secrets (on the runner's
        // stdin, in `perform`), it signs in and never says it back.
        let asked = try await AgentProcess(executable: executable, environment: signedOut)
            .perform(word: "hf", input: Data(#"{"action": "login"}"#.utf8), host: AgentHost(phase: .craft, support: support))
        let asking = try JSONDecoder().decode(HFResult.self, from: asked)
        XCTAssertEqual(asking.interactions.map(\.kind), ["secret"])
        XCTAssertEqual(asking.interactions.first?.name, "HF_TOKEN")
        let signed = try await AgentProcess(executable: executable, environment: signedOut)
            .perform(word: "hf", input: Data(#"{"action": "login"}"#.utf8),
                     host: AgentHost(phase: .craft, support: support, secrets: ["HF_TOKEN": FakeTools.token]))
        XCTAssertEqual(try JSONDecoder().decode(HFResult.self, from: signed).user, "mara")
        XCTAssertFalse(String(decoding: signed, as: UTF8.self).contains(FakeTools.token))

        // `setup` where there is no `hf`: pip writes one, and it is read back by its version.
        let bare = try FakeTools.folder(cli: false)
        var none = FakeTools.environment(bare)
        none["PATH"] = bare.path + ":/usr/bin:/bin"
        let installed = try await AgentProcess(executable: executable, environment: none)
            .perform(word: "hf", input: Data(#"{"action": "setup"}"#.utf8), host: AgentHost(phase: .craft, support: support))
        let setup = try JSONDecoder().decode(HFResult.self, from: installed)
        XCTAssertEqual(setup.version, "1.9.0")
        XCTAssertEqual(setup.made.map(\.kind), ["cli"])
        XCTAssertEqual(setup.paths, [bare.appendingPathComponent("hf").path])
    }

    static func folder() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("hf-\(UUID().uuidString.prefix(8))", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
}

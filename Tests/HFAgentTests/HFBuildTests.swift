import Foundation
import GraniteAgents
import HFCore
import XCTest
@testable import HFAgent

/// The package installed as Craft installs it (Granite's `AgentInstaller`: a runner of one executable, built in
/// release) and called over the wire in a process of its own. Gated (`HF_BUILD=1`): a build takes a minute. The `hf`
/// the runner finds is the test's own (`FakeTools`), first on the PATH it is given.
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
        XCTAssertEqual((entries[0].makes ?? []).map(\.kind), ["repo", "file", "download"])
        XCTAssertTrue(entries[0].keeps?.hasPrefix("its routes") ?? false)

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
        do {
            _ = try await AgentProcess(executable: executable, environment: FakeTools.environment(tools, more: ["FAKE_HF_SIGNED_OUT": "1"]))
                .perform(word: "hf", input: Data(#"{"action": "create", "repo": "tidewater/kelp"}"#.utf8), host: AgentHost(phase: .craft, support: support))
            XCTFail("nobody is signed in")
        } catch AgentRemoteError.refused(_, let refusal, let message) {
            XCTAssertEqual(refusal.kind, .reach, message)
            XCTAssertTrue(message.contains("hf auth login"), message)
        }
    }

    static func folder() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("hf-\(UUID().uuidString.prefix(8))", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
}

import Foundation
import GraniteAgents
import HFCore
import XCTest
@testable import HFAgent

/// The agent against the real hub, under the login of whoever runs it. Gated (`HF_LIVE=1`), and never run by the
/// suite: it writes. It creates one PRIVATE model repository `craft-parity-<stamp>` under the signed-in user, uploads
/// one small file, reads it back by hash, and prints the repository's name and the command that deletes it. It
/// deletes nothing itself: a delete runs on the person's own words.
final class HFLiveTests: XCTestCase {
    func testAPrivateRepositoryIsCreatedUploadedIntoAndReadBack() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["HF_LIVE"] == "1", "set HF_LIVE=1 to write to the real hub under your own login")
        let work = FileManager.default.temporaryDirectory.appendingPathComponent("hf-live-\(UUID().uuidString.prefix(8))", isDirectory: true)
        try FileManager.default.createDirectory(at: work.appendingPathComponent("out"), withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: work) }
        let run = HFRun(runner: ProcessRunner(), support: work.appendingPathComponent("support"))

        let who = try await HFAgent.perform(.init(action: .whoami), directory: work.path, ask: nil, phase: .craft, run: run)
        let user = try XCTUnwrap(who.user)

        let stamp = Int(Date().timeIntervalSince1970)
        let name = "craft-parity-\(stamp)"
        let created = try await HFAgent.perform(.init(action: .create, owner: user, name: name, type: .model), directory: work.path, ask: nil, phase: .craft, run: run)
        XCTAssertEqual(created.repo, "\(user)/\(name)")
        XCTAssertEqual(created.visibility, .private)
        print("HF_LIVE created \(user)/\(name) (private). Delete it with: hf repos delete \(user)/\(name)")

        let text = "craft parity \(stamp)\n"
        try Data(text.utf8).write(to: work.appendingPathComponent("out/note.txt"))
        try Data("finder".utf8).write(to: work.appendingPathComponent("out/._note.txt"))
        let uploaded = try await HFAgent.perform(.init(action: .upload, repo: "\(user)/\(name)", path: "out", message: "A parity note"),
                                                 directory: work.path, ask: nil, phase: .craft, run: run)
        XCTAssertEqual(uploaded.whole, true)
        XCTAssertEqual(uploaded.files?.map(\.path), ["note.txt"])
        XCTAssertEqual(uploaded.files?.first?.sha256, Hashes.of(Data(text.utf8)).sha256)
        XCTAssertEqual(uploaded.leftOut, ["._note.txt"])
        XCTAssertEqual(uploaded.visibility, .private)

        let checked = try await HFAgent.perform(.init(repo: "\(user)/\(name)", path: "out"), directory: work.path, ask: nil, phase: .test, run: run)
        XCTAssertEqual(checked.action, .verify)
        XCTAssertEqual(checked.whole, true)
        XCTAssertEqual(checked.commit, uploaded.commit)

        // A delete with no words of the person's is refused: the repository stays for the person to remove.
        do {
            _ = try await HFAgent.perform(.init(action: .delete, repo: "\(user)/\(name)"), directory: work.path, ask: nil, phase: .craft, run: run)
            XCTFail("a delete with nobody asking")
        } catch {
            XCTAssertEqual(AgentRefusal.of(error)?.kind, .call)
        }
        print("HF_LIVE done. \(user)/\(name) is still there, private. Delete it with: hf repos delete \(user)/\(name)")
    }
}

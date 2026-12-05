import XCTest
@testable import HFCore

/// What the tools print, read. Each output is as the real `hf` 1.9.0 prints it, with made-up names.
final class ParseTests: XCTestCase {
    func testWhoamiIsReadInEveryShapeTheCLIAnswersIn() throws {
        let agent = try HubParse.account(HFOutput(out: "user=mara orgs=tidewater,quill-press\n"))
        XCTAssertEqual(agent, HFAccount(user: "mara", orgs: ["tidewater", "quill-press"]))
        let json = try HubParse.account(HFOutput(out: "{\"user\": \"mara\", \"orgs\": \"tidewater,quill-press\", \"endpoint\": null}\n"))
        XCTAssertEqual(json, agent)
        let human = try HubParse.account(HFOutput(out: "\u{1B}[32m✓ Logged in\u{1B}[0m\n  user: mara\n  orgs: tidewater,quill-press\n"))
        XCTAssertEqual(human, agent)
        let old = try HubParse.account(HFOutput(out: "mara\n\u{1B}[1morgs: \u{1B}[0m tidewater,quill-press\n"))
        XCTAssertEqual(old, agent)
        XCTAssertEqual(try HubParse.account(HFOutput(out: "user=mara orgs=\n")), HFAccount(user: "mara", orgs: []))
        XCTAssertEqual(agent.namespaces, ["mara", "tidewater", "quill-press"])
    }

    func testNobodySignedInIsAReachRefusalThatNamesTheLogin() {
        let output = HFOutput(status: 1, out: "\u{1B}[90mSet HF_DEBUG=1 as environment variable for full traceback.\u{1B}[0m\n", err: "Error: Not logged in\n")
        XCTAssertThrowsError(try HubParse.account(output)) { error in
            let refusal = error as? HFError
            XCTAssertEqual(refusal?.kind, .reach)
            XCTAssertTrue(refusal?.description.contains("hf auth login") ?? false)
            XCTAssertTrue(refusal?.description.contains("Never pass a token") ?? false)
        }
        // The old command said it on standard output and exited 0.
        XCTAssertThrowsError(try HubParse.account(HFOutput(out: "Not logged in\n"))) { XCTAssertEqual(($0 as? HFError)?.kind, .reach) }
    }

    func testAnAnswerThatNamesNobodyIsRefusedNotGuessed() {
        XCTAssertThrowsError(try HubParse.account(HFOutput(out: "Something went sideways today\n"))) { XCTAssertEqual(($0 as? HFError)?.kind, .reach) }
    }

    func testTheCommitIsReadFromAnUploadsAddress() {
        let sha = String(repeating: "ab12", count: 10)
        XCTAssertEqual(HubParse.commit(in: "https://huggingface.co/tidewater/sandpiper-mini/commit/\(sha)\n"), sha)
        XCTAssertEqual(HubParse.commit(in: "https://huggingface.co/datasets/tidewater/tide-tables/commit/\(sha)"), sha)
        XCTAssertNil(HubParse.commit(in: "https://huggingface.co/tidewater/sandpiper-mini/tree/main/"))
        XCTAssertTrue(HubParse.isCommit(sha))
        XCTAssertFalse(HubParse.isCommit("main"))
        XCTAssertFalse(HubParse.isCommit(String(sha.prefix(7))))
        XCTAssertFalse(HubParse.isCommit(sha.uppercased()))
    }

    func testColoursAndTheTracebackHintAreNoPartOfWhatWasSaid() {
        let said = HubParse.plain("Successfully created \u{1B}[1mtidewater/kelp\u{1B}[0m on the Hub.\n\u{1B}[90mSet HF_DEBUG=1 as environment variable for full traceback.\u{1B}[0m\n")
        XCTAssertEqual(said, "Successfully created tidewater/kelp on the Hub.")
    }

    func testAVersionIsTheFirstNumberedOneAndTheyCompare() {
        XCTAssertEqual(HFVersion("1.9.0")?.parts, [1, 9, 0])
        XCTAssertEqual(HFVersion("huggingface_hub version: 0.34.4\n")?.description, "0.34.4")
        XCTAssertNil(HFVersion("no number here"))
        XCTAssertTrue(HFVersion("0.34.4")! < HFVersion.largeUpload)
        XCTAssertFalse(HFVersion("1.0")! < HFVersion.largeUpload)
        XCTAssertTrue(HFVersion("1.9.0")! >= HFVersion.largeUpload)
    }

    func testAFailureIsTheKindOfRefusalItIs() {
        func kind(_ text: String, status: Int? = nil, type: String? = nil) -> HFError.Kind { HubParse.refusal(said: text, status: status, type: type, doing: "hf upload").kind }
        XCTAssertEqual(kind("Error: Not logged in"), .reach)
        XCTAssertEqual(kind("401 Client Error. Invalid username or password."), .reach)
        XCTAssertEqual(kind("anything", status: 401), .reach)
        XCTAssertEqual(kind("Internal Server Error", status: 503), .reach)
        XCTAssertEqual(kind("Too many requests", status: 429), .reach)
        XCTAssertEqual(kind("httpx.ConnectError: [Errno 8] nodename nor servname provided, or not known"), .reach)
        XCTAssertEqual(kind("The read operation timed out"), .reach)
        XCTAssertEqual(kind("Usage: hf [OPTIONS] COMMAND [ARGS]...\nTry 'hf -h' for help.\n\nError: No such command 'upload-large-folder'."), .device)
        XCTAssertEqual(kind("No module named 'huggingface_hub'", type: "ModuleNotFoundError"), .device)
        XCTAssertEqual(kind("409 Client Error.\n\nConflict for url: https://huggingface.co/api/repos/create.\nYou already created this model repo: tidewater/kelp"), .call)
        XCTAssertEqual(kind("Revision not found in repository. Check the revision parameter."), .call)
        // The tool's own words reach the caller, without its usage lines.
        let said = HubParse.refusal(said: "Usage: hf upload [OPTIONS]\nTry 'hf upload -h' for help.\n\nError: Missing argument 'REPO_ID'.", doing: "hf upload").description
        XCTAssertTrue(said.contains("Missing argument 'REPO_ID'"))
        XCTAssertFalse(said.contains("Usage:"))
    }

    func testAFullPrivateStorageIsKnownByItsSentence() {
        XCTAssertTrue(HubParse.isStorageLimit("403 Forbidden: Private repository storage limit reached, please upgrade your plan to increase your private storage limit."))
        XCTAssertFalse(HubParse.isStorageLimit("403 Forbidden: you may not write here"))
    }

    func testARepositoryIsReadFromANameALinkOrAGitAddress() {
        XCTAssertEqual(RepoID.parse("tidewater/sandpiper-mini"), RepoID.Parsed(owner: "tidewater", name: "sandpiper-mini", type: nil))
        XCTAssertEqual(RepoID.parse("sandpiper-mini"), RepoID.Parsed(owner: nil, name: "sandpiper-mini", type: nil))
        XCTAssertEqual(RepoID.parse("datasets/tidewater/tide-tables"), RepoID.Parsed(owner: "tidewater", name: "tide-tables", type: .dataset))
        XCTAssertEqual(RepoID.parse("https://huggingface.co/tidewater/sandpiper-mini/tree/main"), RepoID.Parsed(owner: "tidewater", name: "sandpiper-mini", type: .model))
        XCTAssertEqual(RepoID.parse("https://huggingface.co/spaces/quill-press/press-kit"), RepoID.Parsed(owner: "quill-press", name: "press-kit", type: .space))
        XCTAssertEqual(RepoID.parse("git@hf.co:tidewater/sandpiper-mini.git"), RepoID.Parsed(owner: "tidewater", name: "sandpiper-mini", type: .model))
        XCTAssertNil(RepoID.parse("a/b/c/d"))
        XCTAssertNil(RepoID.parse("tidewater/has space"))
        XCTAssertNil(RepoID.parse("  "))
        XCTAssertEqual(RepoID.links(in: "See https://huggingface.co/docs/hub and https://huggingface.co/openshore/gull-small, twice: https://huggingface.co/openshore/gull-small.").map(\.id), ["openshore/gull-small"])
        XCTAssertEqual(RepoID(owner: "tidewater", name: "tide-tables", type: .dataset).url, "https://huggingface.co/datasets/tidewater/tide-tables")
    }

    func testTheSnippetIsFixedTextThatReadsItsRequestFromStandardInput() throws {
        XCTAssertTrue(HubScript.text.contains("json.load(sys.stdin)"))
        XCTAssertFalse(HubScript.text.contains("\\("), "nothing is interpolated into the snippet")
        for word in ["HF_TOKEN", "HF_HOME", "HF_ENDPOINT", "get_token", "os.environ", "login("] {
            XCTAssertFalse(HubScript.text.contains(word), "the snippet names \(word)")
        }
        // The one call that names a token says `False`: the read from outside, signed in as nobody.
        XCTAssertEqual(HubScript.text.components(separatedBy: "token=").count - 1, 1)
        XCTAssertTrue(HubScript.text.contains("token=False"))
        // It is Python a 3.9 compiles, when this Mac has one where macOS puts it.
        let python = "/usr/bin/python3"
        try XCTSkipUnless(FileManager.default.isExecutableFile(atPath: python), "no /usr/bin/python3")
        let process = Process()
        process.executableURL = URL(fileURLWithPath: python)
        process.arguments = ["-I", "-c", "import sys; compile(sys.stdin.read(), 'snippet', 'exec')"]
        let input = Pipe()
        process.standardInput = input
        process.standardError = Pipe()
        try process.run()
        input.fileHandleForWriting.write(Data(HubScript.text.utf8))
        try input.fileHandleForWriting.close()
        process.waitUntilExit()
        XCTAssertEqual(process.terminationStatus, 0)
    }
}

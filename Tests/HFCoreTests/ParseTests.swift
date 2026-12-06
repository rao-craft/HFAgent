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

    func testPipsWordsAreReadAsTheRefusalTheyAre() {
        let managed = HubParse.installRefusal(HFOutput(status: 1, err: "error: externally-managed-environment\n\n× This environment is externally managed\n╰─> To install Python packages system-wide, try brew install\n    xyz, where xyz is the package you are trying to\n    install.\n"))
        XCTAssertEqual(managed.kind, .device)
        XCTAssertTrue(managed.description.contains("pipx install huggingface_hub"))
        let offline = HubParse.installRefusal(HFOutput(status: 1, err: "WARNING: Retrying (Retry(total=4)) after connection broken by 'NewConnectionError(': Failed to establish a new connection: [Errno 8] nodename nor servname provided, or not known')': /simple/huggingface-hub/\nERROR: No matching distribution found for huggingface_hub\n"))
        XCTAssertEqual(offline.kind, .reach)
        let noPip = HubParse.installRefusal(HFOutput(status: 1, err: "/usr/local/bin/python3: No module named pip\n"))
        XCTAssertEqual(noPip.kind, .device)
        XCTAssertTrue(noPip.description.contains("no pip"))
        let other = HubParse.installRefusal(HFOutput(status: 1, err: "ERROR: Could not install packages due to an OSError: [Errno 13] Permission denied: '/opt/site-packages/huggingface_hub'\n"))
        XCTAssertEqual(other.kind, .device)
        XCTAssertTrue(other.description.contains("Permission denied"))

        // pip's block after an install it still ends with status 0, as pip 25 prints it.
        let conflicted = HFOutput(out: "Successfully installed huggingface_hub-1.9.0\n", err: """
            ERROR: pip's dependency resolver does not currently take into account all the packages that are installed. This behaviour is the source of the following dependency conflicts.
            kelp-tools 4.57.1 requires huggingface-hub<1.0,>=0.34.0, but you have huggingface-hub 1.9.0 which is incompatible.
            gull-kit 0.9.0 requires fsspec<=2025.3.0, but you'll have fsspec 2025.9.0 which is incompatible.
            tide-kit 0.2.0 requires hf-xet; platform_machine == "arm64", which is not installed.

            """)
        XCTAssertEqual(HubParse.conflicts(conflicted), [HFPin(name: "kelp-tools", version: "4.57.1", wants: "huggingface-hub<1.0,>=0.34.0"),
                                                       HFPin(name: "gull-kit", version: "0.9.0", wants: "fsspec<=2025.3.0"),
                                                       HFPin(name: "tide-kit", version: "0.2.0", wants: "hf-xet")])
        XCTAssertEqual(HubParse.conflicts(conflicted).first?.putBack(python: "/made/up/bin/python3"), "/made/up/bin/python3 -m pip install 'huggingface-hub<1.0,>=0.34.0'")
        XCTAssertEqual(HubParse.conflicts(HFOutput(out: "Successfully installed huggingface_hub-1.9.0\n")), [])

        let warned = HFOutput(out: "Successfully installed huggingface_hub-1.9.0\n", err: "  WARNING: The script hf is installed in '/Users/mara/Library/Python/3.9/bin' which is not on PATH.\n  Consider adding this directory to PATH or, if you prefer to suppress this warning, use --no-warn-script-location.\n")
        XCTAssertEqual(HubParse.offPath(warned), "/Users/mara/Library/Python/3.9/bin")
        XCTAssertNil(HubParse.offPath(HFOutput(out: "Successfully installed huggingface_hub-1.9.0\n")))
    }

    func testTheSnippetIsFixedTextThatReadsItsRequestFromStandardInput() throws {
        XCTAssertTrue(HubScript.text.contains("json.load(sys.stdin)"))
        XCTAssertFalse(HubScript.text.contains("\\("), "nothing is interpolated into the snippet")
        for word in ["HF_HOME", "HF_ENDPOINT", "get_token", "os.environ", "getpass", "print(request"] {
            XCTAssertFalse(HubScript.text.contains(word), "the snippet names \(word)")
        }
        // A token is read from the request alone (the sign-in), or is `False` (the read from outside, signed in as
        // nobody); `HF_TOKEN` is only the name it is withheld as.
        let given = HubScript.text.components(separatedBy: "token=").dropFirst().map { $0.hasPrefix(#"request["token"]"#) ? "the request" : String($0.prefix(5)) }
        XCTAssertEqual(given, ["False", "the request", "the request"])
        XCTAssertEqual(HubScript.text.components(separatedBy: "HF_TOKEN").count - 1, 1)
        XCTAssertTrue(HubScript.text.contains(#"words.replace(request["token"], "[secret HF_TOKEN]")"#))
        XCTAssertTrue(HubScript.text.contains("huggingface_hub.login(token=request[\"token\"], add_to_git_credential=False)"),
                      "the function `hf auth login --token` calls, never a git credential")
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

    /// The snippet's `pins`, run by a real Python 3.9 over packages a test wrote: a package whose requirement on the
    /// library takes the version installed and not 1.0.0 is named, one that takes both is not, and an extra's is not.
    func testThePinsAreReadFromEachInstalledPackagesOwnRequirement() throws {
        let python = "/usr/bin/python3"
        try XCTSkipUnless(FileManager.default.isExecutableFile(atPath: python), "no /usr/bin/python3")
        let scratch = Scratch()
        scratch.write("site/huggingface_hub-0.36.0.dist-info/METADATA", "Metadata-Version: 2.1\nName: huggingface_hub\nVersion: 0.36.0\n")
        scratch.write("site/kelp_tools-4.57.1.dist-info/METADATA",
                      "Metadata-Version: 2.1\nName: kelp-tools\nVersion: 4.57.1\nRequires-Dist: huggingface-hub<1.0,>=0.34.0\nRequires-Dist: huggingface-hub<0.5; extra == \"old\"\n")
        scratch.write("site/tide_kit-2.0.0.dist-info/METADATA", "Metadata-Version: 2.1\nName: tide-kit\nVersion: 2.0.0\nRequires-Dist: huggingface_hub<2.0,>=0.30\n")
        let process = Process()
        process.executableURL = URL(fileURLWithPath: python)
        // `-s`: no folder of the person's own packages; the test's folder comes first on the path.
        process.arguments = ["-s", "-c", HubScript.text]
        process.environment = ["PATH": "/usr/bin:/bin", "PYTHONPATH": scratch.url("site").path]
        process.currentDirectoryURL = URL(fileURLWithPath: "/")
        let input = Pipe(), output = Pipe()
        process.standardInput = input
        process.standardOutput = output
        process.standardError = Pipe()
        try process.run()
        input.fileHandleForWriting.write(Data(#"{"op": "pins", "least": "1.0.0"}"#.utf8))
        try input.fileHandleForWriting.close()
        let printed = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        let answer = try XCTUnwrap(JSONSerialization.jsonObject(with: printed) as? [String: Any], String(decoding: printed, as: UTF8.self))
        XCTAssertEqual(answer["ok"] as? Bool, true, "\(answer)")
        let pins = try XCTUnwrap(answer["value"] as? [[String: String]])
        XCTAssertTrue(pins.contains(["name": "kelp-tools", "version": "4.57.1", "wants": "huggingface-hub<1.0,>=0.34.0"]), "\(pins)")
        XCTAssertFalse(pins.contains { $0["name"] == "tide-kit" }, "it takes 1.0.0")
        XCTAssertEqual(pins.filter { $0["name"] == "kelp-tools" }.count, 1, "an extra's requirement is not the package's")
    }
}

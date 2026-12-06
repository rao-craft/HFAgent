import XCTest
@testable import HFCore

/// The one door to a process, run for real against tools written for the test: a few lines of shell named `hf` and
/// `python3`, first on a PATH of the test's own. No real CLI is run, and no real login is read.
final class ProcessTests: XCTestCase {
    /// A folder with executable scripts in it, and an environment whose PATH finds them first.
    func tools(_ scripts: [String: String], in scratch: Scratch, more: [String: String] = [:]) -> [String: String] {
        for (name, text) in scripts {
            let file = scratch.write("bin/\(name)", text)
            chmod(file.path, 0o755)
        }
        var environment = ["PATH": scratch.url("bin").path + ":/usr/bin:/bin", "HOME": scratch.root.path]
        for (name, value) in more { environment[name] = value }
        return environment
    }

    func testTheToolsAreFoundOnThePathNeverAtAWrittenPlace() throws {
        let scratch = Scratch()
        let environment = tools(["hf": "#!/bin/sh\necho hi\n", "python3": "#!/bin/sh\ncat\n"], in: scratch)
        let found = try HFTools.locate(environment: environment)
        XCTAssertEqual(found.hf, scratch.url("bin/hf").path)
        XCTAssertEqual(found.python, scratch.url("bin/python3").path, "a CLI that is no Python script: the python3 on the PATH")
        XCTAssertThrowsError(try HFTools.locate(environment: ["PATH": scratch.folder("empty").path])) { error in
            XCTAssertEqual((error as? HFError)?.kind, .device)
            XCTAssertEqual(error as? HFError, HFError.noCLI)
        }
    }

    func testThePythonIsTheOneTheCLIItselfRunsUnder() throws {
        let scratch = Scratch()
        let own = scratch.write("venv/bin/python3.12", "#!/bin/sh\ncat\n")
        chmod(own.path, 0o755)
        let environment = tools(["hf": "#!\(own.path)\nimport sys\n", "python3": "#!/bin/sh\ncat\n"], in: scratch)
        XCTAssertEqual(try HFTools.locate(environment: environment).python, own.path, "so it has the library the CLI ships with")
        let viaEnv = tools(["hf": "#!/usr/bin/env python3\nimport sys\n"], in: scratch)
        XCTAssertEqual(try HFTools.locate(environment: viaEnv).python, scratch.url("bin/python3").path)
        let flagged = tools(["hf": "#!\(own.path) -I\nimport sys\n"], in: scratch)
        XCTAssertEqual(try HFTools.locate(environment: flagged).python, own.path)
    }

    func testTheInstallerIsFoundWithNoCLIAndIsTheCLIsOwnPythonWhenThereIsOne() throws {
        let scratch = Scratch()
        let bare = tools(["python3": "#!/bin/sh\necho python3 \"$@\"\n"], in: scratch)
        XCTAssertEqual(try HFTools.installer(environment: bare), scratch.url("bin/python3").path, "no `hf` is needed to install one")
        let runner = ProcessRunner(environment: bare)
        XCTAssertNil(runner.locate(.hf))
        XCTAssertEqual(runner.locate(.installer), scratch.url("bin/python3").path)
        let own = scratch.write("venv/bin/python3.12", "#!/bin/sh\ncat\n")
        chmod(own.path, 0o755)
        let withCLI = tools(["hf": "#!\(own.path)\nimport sys\n"], in: scratch)
        XCTAssertEqual(try HFTools.installer(environment: withCLI), own.path, "an update lands where the CLI reads its library")
        XCTAssertEqual(ProcessRunner(environment: withCLI).locate(.hf), scratch.url("bin/hf").path)
        XCTAssertThrowsError(try HFTools.installer(environment: ["PATH": scratch.folder("empty").path])) { error in
            XCTAssertEqual((error as? HFError)?.kind, .device)
            XCTAssertTrue((error as? HFError)?.description.contains("No `python3`") ?? false)
        }
    }

    func testPipRunsAsTheInstallerWithItsLineAsArguments() async throws {
        let scratch = Scratch()
        let environment = tools(["python3": "#!/bin/sh\necho \"args=$*\"\n"], in: scratch)
        let output = try await Hub(runner: ProcessRunner(environment: environment)).install()
        XCTAssertEqual(output.out, "args=-m pip install -U huggingface_hub\n")
    }

    /// The sign-in, run for real: the token reaches the snippet's Python on its standard input, and nowhere else.
    func testATokenRidesStandardInputNeverAnArgumentOrTheEnvironment() async throws {
        let scratch = Scratch()
        let token = "hf_MadeUpTokenForTheTestsOnly0123456789"
        let seen = scratch.url("seen").path
        let python = """
            #!/bin/sh
            printf '%s\n' "$@" > "\(seen).args"
            echo "token=${HF_TOKEN+set}" > "\(seen).env"
            cat > "\(seen).in"
            echo '{"ok": true, "value": {"user": "mara", "access": "write"}}'

            """
        let environment = tools(["hf": "#!/bin/sh\necho hf\n", "python3": python], in: scratch)
        let signed = try await Hub(runner: ProcessRunner(environment: environment)).login(try XCTUnwrap(HFToken(token)))
        XCTAssertEqual(signed, .signedIn(user: "mara", access: "write"))
        XCTAssertFalse(try String(contentsOfFile: seen + ".args", encoding: .utf8).contains(token), "never an argument")
        XCTAssertEqual(try String(contentsOfFile: seen + ".env", encoding: .utf8), "token=\n", "never the environment")
        let fed = try String(contentsOfFile: seen + ".in", encoding: .utf8)
        XCTAssertTrue(fed.contains(token), "the request on standard input holds it")
        XCTAssertTrue(fed.contains("\"op\":\"login\""))
    }

    func testTheEnvironmentReachesTheToolAsItIsAndTheLoginIsNeverTouched() async throws {
        let scratch = Scratch()
        let script = "#!/bin/sh\necho \"home=${HF_HOME-unset} endpoint=${HF_ENDPOINT-unset} token=${HF_TOKEN+set} bars=${HF_HUB_DISABLE_PROGRESS_BARS-unset} args=$*\"\n"
        let bare = tools(["hf": script], in: scratch)
        let none = try await ProcessRunner(environment: bare).run(HFCommand(.hf, ["auth", "whoami"], seconds: 10))
        XCTAssertEqual(none.out, "home=unset endpoint=unset token= bars=1 args=auth whoami\n", "nothing of the login is set for the tool; only the bars are turned off")
        let given = tools(["hf": script], in: scratch, more: ["HF_HOME": "/made/up/home", "HF_ENDPOINT": "http://127.0.0.1:9", "HF_TOKEN": "made-up", "HF_HUB_DISABLE_PROGRESS_BARS": "0"])
        let kept = try await ProcessRunner(environment: given).run(HFCommand(.hf, ["version"], seconds: 10))
        XCTAssertEqual(kept.out, "home=/made/up/home endpoint=http://127.0.0.1:9 token=set bars=0 args=version\n", "what the person's shell set stays as it was")
    }

    func testTheExitStatusAndBothStreamsComeBack() async throws {
        let scratch = Scratch()
        let environment = tools(["hf": "#!/bin/sh\necho out\necho err >&2\nexit 3\n"], in: scratch)
        let output = try await ProcessRunner(environment: environment).run(HFCommand(.hf, ["x"], seconds: 10))
        XCTAssertEqual(output, HFOutput(status: 3, out: "out\n", err: "err\n"))
    }

    func testASnippetsRequestRidesStandardInputAndNothingWaitsForAPerson() async throws {
        let scratch = Scratch()
        let environment = tools(["hf": "#!/bin/sh\nread line\necho \"read:[$line]\"\n", "python3": "#!/bin/sh\necho \"in $(pwd): $(cat)\"\n"], in: scratch)
        let runner = ProcessRunner(environment: environment)
        let fed = try await runner.run(HFCommand(.python, ["-c", "ignored"], input: Data("{\"op\": \"info\"}".utf8), directory: "/", seconds: 10))
        XCTAssertEqual(fed.out, "in /: {\"op\": \"info\"}\n")
        // A CLI that asks a question reads the end of its input at once: it cannot wait.
        let asked = try await runner.run(HFCommand(.hf, ["auth", "login"], seconds: 10))
        XCTAssertEqual(asked.out, "read:[]\n")
    }

    func testACommandThatDoesNotAnswerIsEndedAtItsTimeLimit() async throws {
        let scratch = Scratch()
        let environment = tools(["hf": "#!/bin/sh\necho started\nexec sleep 60\n"], in: scratch)
        let began = Date()
        do {
            _ = try await ProcessRunner(environment: environment).run(HFCommand(.hf, ["auth", "whoami"], seconds: 0.5))
            XCTFail("it never answers")
        } catch let error as HFError {
            XCTAssertEqual(error.kind, .reach)
            XCTAssertTrue(error.description.contains("`hf auth whoami` did not answer"))
        }
        XCTAssertLessThan(Date().timeIntervalSince(began), 10, "ended at its limit, not at the command's own end")
    }

    func testAToolThatCannotBeStartedIsADeviceRefusal() async throws {
        let scratch = Scratch()
        var environment = tools(["hf": "#!/no/such/interpreter\n"], in: scratch)
        environment["PATH"] = scratch.url("bin").path
        do {
            _ = try await ProcessRunner(environment: environment).run(HFCommand(.hf, ["version"], seconds: 5))
            XCTFail("nothing to run it")
        } catch let error as HFError {
            XCTAssertEqual(error.kind, .device)
        }
    }
}

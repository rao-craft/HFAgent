import XCTest
@testable import HFCore

/// setup and login: the CLI installed with pip and read back by its version, and signed in with the token the host
/// holds, read back by `hf auth whoami`. pip's words are as pip prints them; every token is made up.
final class SetupTests: XCTestCase {
    static let token = "hf_MadeUpTokenForTheTestsOnly0123456789"

    func request(_ action: HFAction, token: String? = nil, moment: HFMoment? = .craft) -> HFRequest {
        HFRequest(action: action, moment: moment, token: HFToken(token))
    }

    // MARK: setup

    func testSetupInstallsAMissingCLIWithPipAndReadsItBackByItsVersion() async throws {
        let world = World()
        world.hub.noCLI = true
        let outcome = try await world.run.perform(request(.setup))
        XCTAssertEqual(outcome.version, "1.9.0")
        XCTAssertEqual(outcome.made, [HFMade(kind: .cli, name: "hf", state: .written, path: "/made/up/bin/hf")])
        XCTAssertEqual(outcome.expected, [HFExpected(kind: .cli, name: "hf")])
        XCTAssertEqual(outcome.paths, ["/made/up/bin/hf"])
        let installer = world.hub.commands.filter { $0.tool == .installer }
        XCTAssertEqual(installer.map(\.arguments), [["-m", "pip", "install", "-U", "huggingface_hub"]], "the line the device refusal names, by the Python that has the CLI")
        XCTAssertEqual(installer.first?.seconds, HFLimits.standard.transfer)
        XCTAssertEqual(installer.first?.directory, "/", "no project folder can stand in for pip")
        XCTAssertEqual(world.hub.typed, ["version"], "read back by its version")
        XCTAssertEqual(world.hub.asked, ["library"], "and its library imports")
        XCTAssertTrue(outcome.notes.joined().contains("Call `login` if nobody is signed in"))
    }

    func testSetupLeavesACurrentWholeCLIAsItIs() async throws {
        let world = World()
        let outcome = try await world.run.perform(request(.setup))
        XCTAssertEqual(outcome.made, [HFMade(kind: .cli, name: "hf", state: .unchanged, path: "/made/up/bin/hf")])
        XCTAssertEqual(outcome.paths, [], "nothing written")
        XCTAssertFalse(world.hub.commands.contains { $0.tool == .installer }, "nothing installed")
        XCTAssertFalse(world.hub.typed.contains("auth whoami"), "setup asks no one who is signed in")
    }

    func testSetupUpdatesAnOldClientAndABrokenLibrary() async throws {
        let old = World()
        old.hub.version = "0.30.2"
        let updated = try await old.run.perform(request(.setup))
        XCTAssertEqual(updated.made.first?.state, .rewritten)
        XCTAssertEqual(updated.version, "1.9.0")
        XCTAssertTrue(updated.notes.joined().contains("(it was 0.30.2)"))

        let broken = World()
        broken.hub.noLibrary = true
        let mended = try await broken.run.perform(request(.setup))
        XCTAssertEqual(mended.made.first?.state, .rewritten)
        XCTAssertEqual(broken.hub.commands.filter { $0.tool == .installer }.count, 1)
    }

    func testSetupRefusalsSayWhatThePersonDoes() async throws {
        let managed = World()
        managed.hub.noCLI = true
        managed.hub.pip = .externallyManaged
        let owned = await refusal(try await managed.run.perform(request(.setup)))
        XCTAssertEqual(owned.kind, .device)
        XCTAssertTrue(owned.description.contains("externally-managed-environment"))
        XCTAssertTrue(owned.description.contains("brew install huggingface-cli"))
        XCTAssertFalse(owned.description.contains("--break-system-packages"), "never the way around it")

        let offline = World()
        offline.hub.noCLI = true
        offline.hub.pip = .offline
        let unreached = await refusal(try await offline.run.perform(request(.setup)))
        XCTAssertEqual(unreached.kind, .reach)
        XCTAssertTrue(unreached.description.contains("Call `setup` again when this Mac is online"))

        let away = World()
        away.hub.noCLI = true
        away.hub.pip = .offPath("/Users/mara/Library/Python/3.9/bin")
        let lost = await refusal(try await away.run.perform(request(.setup)))
        XCTAssertEqual(lost.kind, .device)
        XCTAssertTrue(lost.description.contains("installed the `hf` CLI into /Users/mara/Library/Python/3.9/bin, which is not on this Mac's PATH"))
        XCTAssertTrue(lost.description.contains("export PATH=\"/Users/mara/Library/Python/3.9/bin:$PATH\""))

        let elsewhere = World()
        elsewhere.hub.version = "0.30.2"
        elsewhere.hub.pip = .elsewhere
        let stale = await refusal(try await elsewhere.run.perform(request(.setup)))
        XCTAssertEqual(stale.kind, .device)
        XCTAssertTrue(stale.description.contains("is still 0.30.2"))
    }

    // MARK: login

    func testALoginWithAHeldTokenSignsInByStandardInputAloneAndReadsItBack() async throws {
        let world = World()
        world.hub.user = nil
        world.hub.tokens[Self.token] = ("mara", "write")
        let outcome = try await world.run.perform(request(.login, token: Self.token))
        XCTAssertEqual(outcome.user, "mara")
        XCTAssertEqual(outcome.orgs, ["tidewater", "quill-press"])
        XCTAssertEqual(outcome.access, "write")
        XCTAssertNil(outcome.asked)
        XCTAssertEqual(world.hub.asked, ["login"])
        XCTAssertEqual(world.hub.typed, ["auth whoami", "auth whoami"], "who was there before, then the read back")
        let fed = world.hub.commands.filter { $0.input.map { String(decoding: $0, as: UTF8.self).contains(Self.token) } ?? false }
        XCTAssertEqual(fed.count, 1, "the token rides one standard input")
        XCTAssertEqual(fed.first?.tool, .python)
        XCTAssertEqual(fed.first?.arguments, ["-c", HubScript.text])
        for command in world.hub.commands { XCTAssertFalse(command.arguments.joined(separator: " ").contains(Self.token), "never an argument") }
        XCTAssertFalse(said(outcome).contains(Self.token))
        XCTAssertTrue(outcome.notes.first?.contains("Signed in to Hugging Face as mara") ?? false)
        XCTAssertEqual(outcome.made, [], "the CLI keeps the login: nothing of it is a file of the agent's")
    }

    func testALoginWithNoTokenAsksThePersonForOneWhenNobodyIsSignedIn() async throws {
        let world = World()
        world.hub.user = nil
        let outcome = try await world.run.perform(request(.login))
        XCTAssertEqual(outcome.asked, HFSecret.token)
        XCTAssertEqual(outcome.asked?.name, "HF_TOKEN")
        XCTAssertEqual(outcome.asked?.url, "https://huggingface.co/settings/tokens")
        XCTAssertTrue(outcome.asked?.why.contains("write scope") ?? false)
        XCTAssertTrue(world.hub.asked.isEmpty, "nothing signed in")
        XCTAssertTrue(outcome.notes.joined().contains("Never ask for the token in the conversation"))
    }

    func testALoginWithNoTokenWhenSomeoneIsSignedInReadsThemBack() async throws {
        let world = World()
        let outcome = try await world.run.perform(request(.login))
        XCTAssertEqual(outcome.user, "mara")
        XCTAssertNil(outcome.asked)
        XCTAssertTrue(outcome.notes.joined().contains("mara is signed in already"))
        XCTAssertTrue(world.hub.asked.isEmpty)
    }

    func testARefusedTokenIsAskedForAgainAndNeverSaid() async throws {
        let world = World()
        world.hub.user = nil
        let outcome = try await world.run.perform(request(.login, token: Self.token))
        XCTAssertEqual(outcome.asked, HFSecret.token)
        XCTAssertEqual(outcome.problems.map(\.kind), ["token"])
        XCTAssertTrue(outcome.notes.joined().contains("Invalid user token"))
        XCTAssertFalse(said(outcome).contains(Self.token))
    }

    func testAReadTokenAndATokenInTheEnvironmentAreSaid() async throws {
        let reader = World()
        reader.hub.user = nil
        reader.hub.tokens[Self.token] = ("mara", "read")
        let read = try await reader.run.perform(request(.login, token: Self.token))
        XCTAssertEqual(read.problems.map(\.kind), ["access"])
        XCTAssertTrue(read.problems.first?.text.contains("write scope") ?? false)

        let shadowed = World()
        shadowed.hub.tokens[Self.token] = ("mara", "write")
        shadowed.hub.environmentUser = "pelican"
        let ahead = try await shadowed.run.perform(request(.login, token: Self.token))
        XCTAssertEqual(ahead.user, "pelican", "the read back is what every call will run as")
        XCTAssertEqual(ahead.problems.map(\.kind), ["environment"])

        let fine = World()
        fine.hub.tokens[Self.token] = ("pelican", "fineGrained")
        let grained = try await fine.run.perform(request(.login, token: Self.token))
        XCTAssertTrue(grained.notes.first?.contains("(mara was signed in before)") ?? false)
        XCTAssertTrue(grained.notes.last?.contains("fine-grained") ?? false)
    }

    func testALoginTheCLIDoesNotKeepIsRefused() async throws {
        let world = World()
        world.hub.user = nil
        world.hub.tokens[Self.token] = ("mara", "write")
        world.hub.loginDoesNotTake = true
        let error = await refusal(try await world.run.perform(request(.login, token: Self.token)))
        XCTAssertEqual(error.kind, .reach)
        XCTAssertTrue(error.description.contains("the CLI did not keep the login"))
    }

    func testWordsThatSayTheTokenAreWithheld() async throws {
        let world = World()
        world.hub.loginEchoes = true
        let error = await refusal(try await world.run.perform(request(.login, token: Self.token)))
        XCTAssertEqual(error.kind, .reach)
        XCTAssertFalse(error.description.contains(Self.token))
        XCTAssertTrue(error.description.contains("[secret HF_TOKEN]"), error.description)
    }

    func testNobodySignedInWithATokenHeldSaysToCallLogin() async throws {
        let world = World()
        world.hub.user = nil
        let error = await refusal(try await world.run.perform(HFRequest(action: .create, repo: "tidewater/kelp", moment: .craft, token: HFToken(Self.token))))
        XCTAssertEqual(error, HFError.notSignedInHeld)
        XCTAssertTrue(error.description.contains("holds `HF_TOKEN`"))
        XCTAssertTrue(world.hub.asked.isEmpty, "no other action signs in on its own")
    }

    func testATokenIsNeverSaidByItsValue() {
        let token = HFToken(Self.token)
        XCTAssertNil(HFToken("  \n"), "an empty value is no token")
        XCTAssertEqual(HFToken(" \(Self.token)\n")?.value, Self.token, "a pasted line's spaces are not part of it")
        var dumped = ""
        dump(token, to: &dumped)
        for text in ["\(String(describing: token))", String(reflecting: token), dumped, "\(HFRequest(token: token))"] {
            XCTAssertFalse(text.contains(Self.token), text)
        }
        XCTAssertEqual(token?.withheld("it said \(Self.token)."), "it said [secret HF_TOKEN].")
    }

    /// Everything an outcome says in words.
    func said(_ outcome: HFOutcome) -> String {
        (outcome.notes + outcome.problems.map(\.text) + [outcome.user, outcome.access, outcome.asked?.why].compactMap { $0 }).joined(separator: "\n")
    }
}

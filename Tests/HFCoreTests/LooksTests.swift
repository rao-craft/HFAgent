import XCTest
@testable import HFCore

/// The actions that only look, and what a call with no action does in each phase.
final class LooksTests: XCTestCase {
    func testWhoamiSaysWhoIsSignedInAndRunsNothingElse() async throws {
        let world = World()
        let outcome = try await world.run.perform(HFRequest(action: .whoami))
        XCTAssertEqual(outcome.user, "mara")
        XCTAssertEqual(outcome.orgs, ["tidewater", "quill-press"])
        XCTAssertEqual(world.hub.typed, ["auth whoami"])
        XCTAssertEqual(world.hub.commands[0].arguments, ["auth", "whoami"], "no token, no flag")
        XCTAssertTrue(outcome.made.isEmpty && outcome.paths.isEmpty)
    }

    func testShowAnswersTheRecordWithEveryFilesSizeAndHash() async throws {
        let world = World()
        let outcome = try await world.run.perform(HFRequest(action: .show, repo: "tidewater/sandpiper-mini"))
        XCTAssertEqual(outcome.action, .show)
        XCTAssertEqual(outcome.exists, true)
        XCTAssertEqual(outcome.visibility, .public)
        XCTAssertEqual(outcome.commit, world.hub.repo("tidewater/sandpiper-mini")?.head.sha)
        XCTAssertEqual(outcome.url, "https://huggingface.co/tidewater/sandpiper-mini")
        let record = try XCTUnwrap(outcome.record)
        XCTAssertEqual(record.license, "apache-2.0")
        XCTAssertEqual(record.files.map(\.path), [".gitattributes", "README.md", "config.json", "model.safetensors"])
        let weights = try XCTUnwrap(record.file("model.safetensors"))
        XCTAssertEqual(weights.size, 4096)
        XCTAssertEqual(weights.sha256, Hashes.of(FakeHub.bytes(4096, fill: 3)).sha256, "the hub states a SHA-256 for a file it keeps in LFS")
        let config = try XCTUnwrap(record.file("config.json"))
        XCTAssertNil(config.sha256)
        XCTAssertEqual(config.blob, Hashes.of(Data("{\"model_type\": \"sandpiper\"}\n".utf8)).blob, "and the git blob id for a small text file")
        XCTAssertEqual(record.bytes, record.files.reduce(0) { $0 + $1.size })
        XCTAssertFalse(world.hub.typed.contains("auth whoami"), "a look that names its owner asks nobody who is signed in")
        XCTAssertEqual(world.hub.asked, ["info"])
        XCTAssertNil(outcome.repos, "asked for by name, `show` is the record alone")
    }

    func testShowSaysWhatAPlanShouldKnowBeforeItLeansOnARecord() async throws {
        let world = World()
        let custom = try await world.run.perform(HFRequest(action: .show, repo: "https://huggingface.co/openshore/gull-custom"))
        XCTAssertEqual(custom.record?.remoteCode, true)
        XCTAssertEqual(custom.record?.codeFiles, ["modeling_gull.py"])
        XCTAssertTrue(custom.notes.contains { $0.contains("trust_remote_code") })
        let pickle = try await world.run.perform(HFRequest(action: .show, repo: "openshore/gull-pickle"))
        XCTAssertEqual(pickle.record?.pickles, ["pytorch_model.bin"])
        XCTAssertTrue(pickle.notes.contains { $0.contains("unpickling runs code") })
        let bare = try await world.run.perform(HFRequest(action: .show, repo: "openshore/gull-unlicensed"))
        XCTAssertNil(bare.record?.license)
        XCTAssertTrue(bare.notes.contains("It states no license."))
        let gone = try await world.run.perform(HFRequest(action: .show, repo: "openshore/no-such-gull"))
        XCTAssertEqual(gone.exists, false)
        XCTAssertNil(gone.record)
    }

    func testShowReadsACommitAndRefusesARevisionThatIsNone() async throws {
        let world = World()
        let first = try XCTUnwrap(world.hub.repo("tidewater/sandpiper-mini")?.head.sha)
        world.hub.commit("tidewater/sandpiper-mini", files: ["notes.txt": Data("later\n".utf8)])
        let then = try await world.run.perform(HFRequest(action: .show, repo: "tidewater/sandpiper-mini", revision: first))
        XCTAssertEqual(then.commit, first)
        XCTAssertNil(then.record?.file("notes.txt"))
        let error = await refusal(try await world.run.perform(HFRequest(action: .show, repo: "tidewater/sandpiper-mini", revision: "no-such-branch")))
        XCTAssertEqual(error.kind, .call)
        XCTAssertTrue(error.description.contains("full commit id"))
        let nothing = await refusal(try await world.run.perform(HFRequest(action: .show)))
        XCTAssertEqual(nothing.kind, .call)
    }

    func testAPrivateRepositoryOfSomeoneElseReadsAsNotThere() async throws {
        let world = World()
        world.hub.seed("openshore/sealed", private: true, files: ["config.json": World.config])
        let outcome = try await world.run.perform(HFRequest(action: .show, repo: "openshore/sealed"))
        XCTAssertEqual(outcome.exists, false)
        XCTAssertTrue(outcome.notes[0].contains("may not read it"))
    }

    // MARK: A call with no action

    func testWhileATurnGathersACallWithNoActionAnswersWhatTheHubHolds() async throws {
        let world = World()
        let outcome = try await world.run.perform(HFRequest(repo: "tidewater/sandpiper-mini", moment: .sourcing))
        XCTAssertEqual(outcome.action, .show)
        XCTAssertEqual(outcome.moment, .sourcing)
        XCTAssertEqual(outcome.record?.files.count, 4)
        XCTAssertEqual(outcome.repos?.map(\.id), ["tidewater/harbor-lights", "tidewater/sandpiper-mini"], "and what its owner has published")
        XCTAssertTrue(outcome.paths.isEmpty && outcome.made.isEmpty)
    }

    func testWithNoRepositoryNamedTheFoldersOwnLinkIsRead() async throws {
        let world = World()
        world.scratch.write("work/.git/config", "[remote \"origin\"]\n\turl = https://huggingface.co/tidewater/harbor-lights\n")
        let outcome = try await world.run.perform(HFRequest(directory: world.scratch.url("work").path, moment: .sourcing))
        XCTAssertEqual(outcome.repo, "tidewater/harbor-lights")
        XCTAssertEqual(outcome.visibility, .private)
        XCTAssertTrue(outcome.notes.contains { $0.contains("git remote") })
        XCTAssertFalse(world.hub.typed.contains("auth whoami"))
    }

    func testWithNothingNamedItAnswersWhatThePersonsNamespacesPublished() async throws {
        let world = World()
        let outcome = try await world.run.perform(HFRequest(directory: world.scratch.folder("empty").path, moment: .sourcing))
        XCTAssertEqual(outcome.action, .list)
        XCTAssertEqual(outcome.user, "mara")
        XCTAssertEqual(outcome.repos?.map(\.id), ["tidewater/harbor-lights", "tidewater/sandpiper-mini"])
        // Called with no phase at all, the same look.
        let bare = try await world.run.perform(HFRequest(directory: world.scratch.folder("empty").path))
        XCTAssertEqual(bare.action, .list)
        XCTAssertNil(bare.moment)
    }

    func testWhileAPlanIsWrittenACallWithNoActionAnswersTheRoute() async throws {
        let world = World()
        let folder = world.scratch.folder("Kelp_Forest")
        let outcome = try await world.run.perform(HFRequest(directory: folder.path, moment: .strategizing))
        XCTAssertEqual(outcome.action, .exists)
        XCTAssertEqual(outcome.owner, "tidewater", "the one namespace of the person's that has published")
        XCTAssertTrue(outcome.route?.why.contains("other repositories") ?? false)
        XCTAssertEqual(outcome.naming?.name, "kelp-forest", "the name its siblings would give it")
        XCTAssertEqual(outcome.repo, "tidewater/kelp-forest")
        XCTAssertEqual(outcome.exists, false)
        XCTAssertEqual(outcome.storage, HFStorage(owner: "tidewater", privateRepos: 2, privateBytes: Int64(FakeHub.attributes.count + 16 + 8192 + 1024)))
        XCTAssertTrue(outcome.notes.contains { $0.contains("states no limit") })
        XCTAssertTrue(world.hub.typed == ["auth whoami"], "a plan's look types nothing that changes the hub")
        XCTAssertTrue(outcome.paths.isEmpty)
    }

    func testThePlanIsToldWhenTheNameIsTaken() async throws {
        let world = World()
        let outcome = try await world.run.perform(HFRequest(repo: "tidewater/sandpiper-mini", moment: .strategizing))
        XCTAssertEqual(outcome.exists, true)
        XCTAssertEqual(outcome.visibility, .public)
        XCTAssertEqual(outcome.naming, HFNaming(name: "sandpiper-mini", why: "the call names it"))
        XCTAssertNil(outcome.record, "the route says whether it is there, not every file")
    }

    func testThePlanIsGivenTheCandidatesWhenTheOwnerIsNotDecided() async throws {
        let world = World()
        world.hub.seed("mara/scratch-notes", private: true, files: ["notes.txt": Data("x".utf8)])
        let outcome = try await world.run.perform(HFRequest(name: "kelp", moment: .strategizing))
        XCTAssertNil(outcome.owner)
        XCTAssertEqual(outcome.route?.candidates.map(\.owner), ["mara", "tidewater"])
        XCTAssertTrue(outcome.notes.contains { $0.contains("asks the person") })
    }

    func testAKeptRouteDecidesTheOwnerWithoutAskingTheHub() async throws {
        let world = World()
        world.hub.seed("mara/scratch-notes", private: true, files: ["notes.txt": Data("x".utf8)])
        try world.run.routes.keep(Route(folder: "/elsewhere", owner: "quill-press", repo: "quill-press/galley", type: .model, commit: nil, at: "2026-11-03T09:00:00Z"))
        let outcome = try await world.run.perform(HFRequest(name: "kelp", moment: .strategizing))
        XCTAssertEqual(outcome.owner, "quill-press")
        XCTAssertFalse(world.hub.asked.contains("published"))
    }

    func testThePlanIsToldWhetherASourceMayBeMirrored() async throws {
        let world = World()
        let may = try await world.run.perform(HFRequest(source: "openshore/Gull_Small", moment: .strategizing))
        XCTAssertEqual(may.source?.mayMirror, true)
        XCTAssertEqual(may.source?.commit, world.hub.repo("openshore/Gull_Small")?.head.sha, "the commit to pin")
        XCTAssertEqual(may.source?.license, "apache-2.0")
        XCTAssertEqual(may.repo, "tidewater/gull-small", "the mirror's name follows the owner's siblings")
        XCTAssertEqual(may.exists, false)
        let mayNot = try await world.run.perform(HFRequest(source: "openshore/gull-custom", moment: .strategizing))
        XCTAssertEqual(mayNot.source?.mayMirror, false)
        XCTAssertTrue(mayNot.source?.why.first?.contains("modeling_gull.py") ?? false)
    }

    func testWhileTheWorkIsDoneACallWithNoActionReadsTheRecord() async throws {
        let world = World()
        let outcome = try await world.run.perform(HFRequest(repo: "tidewater/sandpiper-mini", moment: .craft))
        XCTAssertEqual(outcome.action, .show)
        XCTAssertNotNil(outcome.record)
    }

    func testWhileTheWorkIsCheckedACallWithNoActionChecksTheFolderAgainstTheHub() async throws {
        let world = World()
        let folder = world.scratch.folder("sandpiper-mini")
        for (path, data) in world.held("tidewater/sandpiper-mini") where path != ".gitattributes" { world.scratch.write("sandpiper-mini/\(path)", data) }
        let outcome = try await world.run.perform(HFRequest(repo: "tidewater/sandpiper-mini", directory: folder.path, moment: .test))
        XCTAssertEqual(outcome.action, .verify)
        XCTAssertEqual(outcome.whole, true)
        XCTAssertEqual(outcome.files?.map(\.state), [.matched, .matched, .matched])
        XCTAssertEqual(outcome.files?.first { $0.path == "model.safetensors" }?.sha256, Hashes.of(FakeHub.bytes(4096, fill: 3)).sha256)
        XCTAssertEqual(outcome.onlyOnHub, [], "the hub's own .gitattributes is not counted against the folder")
    }

    func testACallWithWordsToSearchForSearches() async throws {
        let world = World()
        let outcome = try await world.run.perform(HFRequest(query: "gull", moment: .sourcing))
        XCTAssertEqual(outcome.action, .search)
        XCTAssertEqual(outcome.repos?.map(\.id), ["openshore/Gull_Small", "openshore/gull-custom", "openshore/gull-pickle", "openshore/gull-unlicensed"], "the most downloaded first")
        let none = await refusal(try await world.run.perform(HFRequest(action: .search)))
        XCTAssertEqual(none.kind, .call)
    }

    // MARK: exists, list, verify

    func testExistsAnswersWithoutAskingWhoIsSignedInWhenTheOwnerIsNamed() async throws {
        let world = World()
        let there = try await world.run.perform(HFRequest(action: .exists, repo: "openshore/Gull_Small"))
        XCTAssertEqual(there.exists, true)
        let free = try await world.run.perform(HFRequest(action: .exists, owner: "tidewater", name: "kelp"))
        XCTAssertEqual(free.exists, false)
        XCTAssertNil(free.storage, "asked for by name, `exists` does not weigh the owner's storage")
        XCTAssertFalse(world.hub.typed.contains("auth whoami"))
    }

    func testListAnswersAnOwnersRepositoriesWithVisibilityAndSize() async throws {
        let world = World()
        let outcome = try await world.run.perform(HFRequest(action: .list, owner: "tidewater"))
        XCTAssertEqual(outcome.repos?.map(\.id), ["tidewater/harbor-lights", "tidewater/sandpiper-mini"])
        XCTAssertEqual(outcome.repos?.map(\.visibility), [.private, .public])
        XCTAssertEqual(outcome.repos?.first?.bytes, Int64(FakeHub.attributes.count + 16 + 8192))
        XCTAssertEqual(outcome.storage?.privateRepos, 1)
        let datasets = try await world.run.perform(HFRequest(action: .list, owner: "tidewater", type: .dataset))
        XCTAssertEqual(datasets.repos?.map(\.id), ["tidewater/tide-tables"])
        // With no owner, the routing's: here the one namespace that has published.
        let routed = try await world.run.perform(HFRequest(action: .list))
        XCTAssertEqual(routed.owner, "tidewater")
    }

    func testVerifySaysWhichFilesDifferAreMissingOrAreOnlyOnTheHub() async throws {
        let world = World()
        let folder = modelFolder(world.scratch, "local", weights: 9)
        world.hub.seed("tidewater/kelp", private: true, files: [
            "config.json": Data("{\"model_type\": \"sandpiper\"}\n".utf8), "model.safetensors": FakeHub.bytes(2048, fill: 3), "extra.txt": Data("x".utf8)])
        let outcome = try await world.run.perform(HFRequest(action: .verify, repo: "tidewater/kelp", path: folder.path))
        XCTAssertEqual(outcome.whole, false)
        XCTAssertEqual(outcome.files?.map(\.path), ["config.json", "model.safetensors", "tokenizer/tokenizer.json"])
        XCTAssertEqual(outcome.files?.map(\.state), [.matched, .differs, .missing])
        XCTAssertEqual(outcome.onlyOnHub, ["extra.txt"])
        XCTAssertEqual(outcome.leftOut, [".DS_Store", "._config.json", "tokenizer/._tokenizer.json"])
        XCTAssertTrue(outcome.notes[0].contains("1 missing") && outcome.notes[0].contains("1 with other bytes"))
        XCTAssertEqual(world.hub.asked, ["info"], "a check reads the record once and changes nothing")
        XCTAssertTrue(world.hub.typed.isEmpty)
    }

    func testVerifyOfARepositoryThatIsNotThereSaysNothingIsHeld() async throws {
        let world = World()
        let folder = modelFolder(world.scratch, "local")
        let outcome = try await world.run.perform(HFRequest(action: .verify, repo: "tidewater/not-there", path: folder.path))
        XCTAssertEqual(outcome.exists, false)
        XCTAssertEqual(outcome.whole, false)
        let unnamed = await refusal(try await world.run.perform(HFRequest(action: .verify, path: folder.path)))
        XCTAssertEqual(unnamed.kind, .call)
        XCTAssertTrue(unnamed.description.contains("`repo`"))
    }

    func testVerifyNarrowsToTheFilesAsked() async throws {
        let world = World()
        let folder = modelFolder(world.scratch, "local")
        world.hub.seed("tidewater/kelp", files: ["model.safetensors": FakeHub.bytes(2048, fill: 3)])
        let outcome = try await world.run.perform(HFRequest(action: .verify, repo: "tidewater/kelp", path: folder.path, files: ["*.safetensors"]))
        XCTAssertEqual(outcome.files?.map(\.path), ["model.safetensors"])
        XCTAssertEqual(outcome.whole, true)
    }

    // MARK: The phases

    func testWhereNothingMayChangeEveryActingActionIsRefusedWithThePlanStep() async throws {
        for moment in [HFMoment.sourcing, .strategizing] {
            for action in HFAction.allCases where action.acts {
                let world = World()
                let request = HFRequest(action: action, repo: "tidewater/kelp", visibility: .public, path: "out", source: "openshore/Gull_Small", to: "kelp-2",
                                        directory: world.scratch.root.path, ask: "delete tidewater/kelp, make it public, rename it", moment: moment)
                let error = await refusal(try await world.run.perform(request))
                XCTAssertEqual(error.kind, .call, "\(action) \(moment)")
                XCTAssertTrue(error.description.contains("Write it as a step of the plan"), error.description)
                XCTAssertTrue(error.description.contains("`\(action.rawValue)`"))
                XCTAssertTrue(error.description.contains(moment.rawValue))
                XCTAssertTrue(world.hub.commands.isEmpty, "\(action) ran \(world.hub.typed) while \(moment)")
            }
        }
    }

    func testEveryLookRunsWhereNothingMayChange() async throws {
        let world = World()
        let folder = modelFolder(world.scratch, "local")
        for moment in HFMoment.allCases {
            for action in HFAction.looks {
                let outcome = try await world.run.perform(HFRequest(action: action, repo: "tidewater/sandpiper-mini", path: folder.path, query: "gull", moment: moment))
                XCTAssertEqual(outcome.action, action)
                XCTAssertTrue(outcome.paths.isEmpty && outcome.made.isEmpty)
            }
        }
        XCTAssertTrue(world.hub.typed.allSatisfy { $0 == "auth whoami" })
        XCTAssertFalse(world.scratch.exists("support/routes.json"), "a look keeps no route")
    }

    func testThePhasesWorkIsChosenOnlyWhenTheCallNamesNoAction() {
        XCTAssertEqual(HFRun.chosen(for: HFRequest(moment: .sourcing)), .show)
        XCTAssertEqual(HFRun.chosen(for: HFRequest(moment: .strategizing)), .exists)
        XCTAssertEqual(HFRun.chosen(for: HFRequest(moment: .craft)), .show)
        XCTAssertEqual(HFRun.chosen(for: HFRequest(moment: .test)), .verify)
        XCTAssertEqual(HFRun.chosen(for: HFRequest()), .show)
        XCTAssertEqual(HFRun.chosen(for: HFRequest(query: "gull", moment: .test)), .search)
        XCTAssertEqual(HFAction.allCases.filter(\.acts).map(\.rawValue), ["setup", "login", "create", "download", "upload", "card", "mirror", "visibility", "rename", "delete"])
        XCTAssertEqual(HFAction.allCases.filter(\.readies).map(\.rawValue), ["setup", "login"])
        XCTAssertEqual(HFAction.allCases.filter(\.needsWord).map(\.rawValue), ["visibility", "rename", "delete"])
    }
}

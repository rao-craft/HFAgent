import XCTest
@testable import HFCore

/// create, upload and card: what they type, what they refuse, and that each is answered from the hub.
final class PublishTests: XCTestCase {
    // MARK: Before any act

    func testEveryActAsksWhoIsSignedInFirstAndIsRefusedWhenNobodyIs() async throws {
        // `setup` and `login` make the CLI ready, so they ask no one first (SetupTests).
        for action in HFAction.allCases where action.acts && !action.readies {
            let world = World()
            world.hub.user = nil
            let error = await refusal(try await world.run.perform(HFRequest(action: action, repo: "tidewater/kelp", path: "out", directory: world.scratch.root.path, moment: .craft)))
            XCTAssertEqual(error.kind, .reach, "\(action)")
            XCTAssertTrue(error.description.contains("hf auth login"))
            XCTAssertTrue(error.description.contains("Call `login`"), "the agent can sign in itself: \(error.description)")
            XCTAssertEqual(world.hub.typed, ["auth whoami"], "\(action) went on after nobody was signed in")
            XCTAssertTrue(world.hub.asked.isEmpty)
        }
    }

    func testACommandThatDoesNotAnswerIsEndedAndRefusedAsReach() async throws {
        let world = World()
        world.hub.hangs = ["auth whoami"]
        let error = await refusal(try await world.run.perform(HFRequest(action: .create, repo: "tidewater/kelp")))
        XCTAssertEqual(error.kind, .reach)
        XCTAssertTrue(error.description.contains("did not answer in 45 s and was ended"))
        XCTAssertTrue(error.description.contains("`hf auth whoami`"))
    }

    func testNoCLIOnThePathIsADeviceRefusalThatSaysHowToInstallIt() async throws {
        let world = World()
        world.hub.noCLI = true
        let error = await refusal(try await world.run.perform(HFRequest(action: .whoami)))
        XCTAssertEqual(error.kind, .device)
        XCTAssertTrue(error.description.contains("pip install -U huggingface_hub"))
        XCTAssertTrue(error.description.contains("Call `setup`"), "the agent can install it itself: \(error.description)")
    }

    func testEveryCommandHasATimeLimitAndNoneCarriesAToken() async throws {
        let world = World()
        let folder = modelFolder(world.scratch)
        _ = try await world.run.perform(HFRequest(action: .upload, repo: "tidewater/kelp", path: folder.path, message: "First"))
        XCTAssertFalse(world.hub.commands.isEmpty)
        for command in world.hub.commands {
            XCTAssertGreaterThan(command.seconds, 0)
            XCTAssertFalse(command.arguments.contains { $0.lowercased().contains("token") && $0 != HubScript.text }, "\(command.arguments.prefix(3))")
            if command.tool == .python {
                XCTAssertEqual(command.arguments, ["-c", HubScript.text], "the snippet is fixed: what a call says rides its standard input")
                XCTAssertEqual(command.directory, "/")
                XCTAssertNotNil(command.input)
            }
        }
        let limits = HFLimits.standard
        XCTAssertEqual(world.hub.commands.first { $0.arguments.first == "auth" }?.seconds, limits.look)
        XCTAssertEqual(world.hub.commands.first { $0.arguments.prefix(2) == ["repos", "create"] }?.seconds, limits.act)
        XCTAssertGreaterThanOrEqual(world.hub.commands.first { $0.arguments.first == "upload" }?.seconds ?? 0, limits.transfer)
    }

    // MARK: create

    func testCreateMakesARepositoryPrivateUnlessTheCallSaysPublic() async throws {
        let world = World()
        let outcome = try await world.run.perform(HFRequest(action: .create, repo: "tidewater/kelp", moment: .craft))
        XCTAssertEqual(world.hub.repo("tidewater/kelp")?.isPrivate, true)
        XCTAssertEqual(world.hub.commands.first { $0.arguments.first == "repos" }?.arguments, ["repos", "create", "tidewater/kelp", "--repo-type", "model", "--private"])
        XCTAssertEqual(outcome.visibility, .private)
        XCTAssertEqual(outcome.owner, "tidewater")
        XCTAssertEqual(outcome.repo, "tidewater/kelp")
        XCTAssertEqual(outcome.commit, world.hub.repo("tidewater/kelp")?.head.sha, "read back from the hub")
        XCTAssertEqual(outcome.made, [HFMade(kind: .repo, name: "tidewater/kelp", state: .written, path: world.routesFile)])
        XCTAssertEqual(outcome.expected, [HFExpected(kind: .repo, name: "tidewater/kelp")])
        XCTAssertEqual(outcome.paths, [world.routesFile])
        XCTAssertEqual(world.run.routes.read().map(\.repo), ["tidewater/kelp"])

        let open = try await world.run.perform(HFRequest(action: .create, owner: "quill-press", name: "press-kit", type: .space, visibility: .public))
        XCTAssertEqual(world.hub.repo("quill-press/press-kit", .space)?.isPrivate, false)
        XCTAssertEqual(open.url, "https://huggingface.co/spaces/quill-press/press-kit")
        XCTAssertTrue(world.hub.commands.contains { $0.arguments == ["repos", "create", "quill-press/press-kit", "--repo-type", "space", "--no-private"] })
    }

    func testCreateIsRefusedWhenTheRepositoryExistsAndTypesNothing() async throws {
        let world = World()
        let before = world.hub.repo("tidewater/sandpiper-mini")?.head.sha
        let error = await refusal(try await world.run.perform(HFRequest(action: .create, repo: "tidewater/sandpiper-mini")))
        XCTAssertEqual(error.kind, .call)
        XCTAssertTrue(error.description.contains("already exists") && error.description.contains("`upload`"))
        XCTAssertFalse(world.hub.typed.contains("repos create"))
        XCTAssertEqual(world.hub.repo("tidewater/sandpiper-mini")?.head.sha, before)
        XCTAssertFalse(world.scratch.exists("support/routes.json"))
    }

    func testCreateIsRefusedUnderANamespaceThePersonCannotPublishTo() async throws {
        let world = World()
        let error = await refusal(try await world.run.perform(HFRequest(action: .create, repo: "openshore/kelp")))
        XCTAssertEqual(error.kind, .call)
        XCTAssertTrue(error.description.contains("mara, tidewater, quill-press"))
        XCTAssertFalse(world.hub.typed.contains("repos create"))
    }

    func testTwoOwnersLeftIsARefusalThatListsThem() async throws {
        let world = World()
        world.hub.seed("mara/scratch-notes", private: true, files: ["notes.txt": Data("x".utf8)])
        let error = await refusal(try await world.run.perform(HFRequest(action: .create, name: "kelp")))
        XCTAssertEqual(error.kind, .call)
        XCTAssertTrue(error.description.contains("mara (1 published)") && error.description.contains("tidewater (3 published)"), error.description)
        XCTAssertTrue(error.description.contains("ask the person"))
        XCTAssertFalse(world.hub.typed.contains("repos create"))
    }

    func testWithOneKeptRouteTheOwnerIsNeverAsked() async throws {
        let world = World()
        world.hub.seed("mara/scratch-notes", private: true, files: ["notes.txt": Data("x".utf8)])
        _ = try await world.run.perform(HFRequest(action: .create, repo: "quill-press/galley"))
        let outcome = try await world.run.perform(HFRequest(action: .create, name: "second-galley"))
        XCTAssertEqual(outcome.repo, "quill-press/second-galley")
        XCTAssertTrue(outcome.route?.why.contains("kept route") ?? false)
        XCTAssertFalse(world.hub.asked.contains("published"))
    }

    func testAWriteNeverMakesUpAName() async throws {
        let world = World()
        let folder = world.scratch.folder("Kelp_Forest")
        let error = await refusal(try await world.run.perform(HFRequest(action: .create, directory: folder.path)))
        XCTAssertEqual(error.kind, .call)
        XCTAssertTrue(error.description.contains("`kelp-forest`"), "it says what the siblings would call it: \(error.description)")
        XCTAssertFalse(world.hub.typed.contains("repos create"))
    }

    // MARK: upload

    func testUploadSendsAFolderLeavesOutWhatMacOSLeftAndReadsEveryHashBack() async throws {
        let world = World()
        let folder = modelFolder(world.scratch)
        let outcome = try await world.run.perform(HFRequest(action: .upload, repo: "tidewater/kelp", path: folder.path, message: "First weights", moment: .craft))

        let held = world.held("tidewater/kelp")
        XCTAssertEqual(held.keys.sorted(), [".gitattributes", "config.json", "model.safetensors", "tokenizer/tokenizer.json"], "no ._ file and no .DS_Store reached the hub")
        XCTAssertEqual(world.hub.repo("tidewater/kelp")?.isPrivate, true, "a missing repository is created private first")
        XCTAssertEqual(world.hub.typed, ["auth whoami", "repos create", "upload"])
        let typed = try XCTUnwrap(world.hub.commands.first { $0.arguments.first == "upload" }?.arguments)
        XCTAssertEqual(Array(typed.prefix(7)), ["upload", "tidewater/kelp", folder.path, ".", "--repo-type", "model", "--quiet"])
        for pattern in ["._*", "*/._*", ".DS_Store", "*/.DS_Store"] {
            XCTAssertTrue(zip(typed, typed.dropFirst()).contains { $0 == "--exclude" && $1 == pattern }, pattern)
        }
        XCTAssertTrue(zip(typed, typed.dropFirst()).contains { $0 == "--commit-message" && $1 == "First weights" })

        XCTAssertEqual(outcome.owner, "tidewater")
        XCTAssertEqual(outcome.visibility, .private)
        XCTAssertEqual(outcome.commit, world.hub.repo("tidewater/kelp")?.head.sha)
        XCTAssertEqual(outcome.whole, true)
        XCTAssertEqual(outcome.leftOut, [".DS_Store", "._config.json", "tokenizer/._tokenizer.json"])
        let files = try XCTUnwrap(outcome.files)
        XCTAssertEqual(files.map(\.path), ["config.json", "model.safetensors", "tokenizer/tokenizer.json"])
        XCTAssertEqual(files.map(\.state), [.uploaded, .uploaded, .uploaded])
        for file in files {
            let onHub = try XCTUnwrap(held[file.path])
            XCTAssertEqual(file.sha256, Hashes.of(onHub).sha256, file.path)
            XCTAssertEqual(file.size, Int64(onHub.count))
        }
        XCTAssertEqual(outcome.made, [HFMade(kind: .repo, name: "tidewater/kelp", state: .written, path: world.routesFile)])
        XCTAssertEqual(outcome.expected, [HFExpected(kind: .repo, name: "tidewater/kelp")])
        XCTAssertTrue(outcome.problems.isEmpty)
        XCTAssertEqual(world.run.routes.read().first?.folder, folder.path)
        XCTAssertEqual(world.hub.asked.last, "info", "the last thing an upload does is read the hub")
    }

    func testASecondUploadGoesWhereTheFirstWentAndSendsOnlyWhatChanged() async throws {
        let world = World()
        let folder = modelFolder(world.scratch)
        _ = try await world.run.perform(HFRequest(action: .upload, repo: "tidewater/kelp", path: folder.path))
        let first = world.hub.repo("tidewater/kelp")?.head.sha

        // The same bytes: nothing is sent, and the folder's kept route names the repository.
        let same = try await world.run.perform(HFRequest(action: .upload, path: folder.path))
        XCTAssertEqual(same.repo, "tidewater/kelp")
        XCTAssertEqual(same.files?.map(\.state), [.same, .same, .same])
        XCTAssertEqual(same.made.map(\.state), [.unchanged])
        XCTAssertEqual(world.hub.typed.filter { $0 == "upload" }.count, 1)
        XCTAssertEqual(world.hub.repo("tidewater/kelp")?.head.sha, first)

        world.scratch.write("sandpiper-mini/config.json", "{\"model_type\": \"sandpiper\", \"layers\": 2}\n")
        world.scratch.write("sandpiper-mini/notes.txt", "new\n")
        let changed = try await world.run.perform(HFRequest(action: .upload, path: folder.path))
        XCTAssertEqual(changed.files?.map(\.state), [.replaced, .same, .uploaded, .same])
        XCTAssertEqual(changed.made.map(\.state), [.rewritten])
        XCTAssertNotEqual(changed.commit, first)
        XCTAssertEqual(world.run.routes.read().count, 1)
    }

    func testAnUploadThatDidNotLandWholeIsARefusalNotAnAnswer() async throws {
        let world = World()
        world.hub.corruptOnUpload = ["model.safetensors"]
        let folder = modelFolder(world.scratch)
        let error = await refusal(try await world.run.perform(HFRequest(action: .upload, repo: "tidewater/kelp", path: folder.path)))
        XCTAssertEqual(error.kind, .reach)
        XCTAssertTrue(error.description.contains("did not land whole: 1 of 3 files") && error.description.contains("model.safetensors"), error.description)
        XCTAssertFalse(world.scratch.exists("support/routes.json"), "a write that did not read back keeps no route")
    }

    func testAnUploadDoesNotWriteOverARepositoryThatWasThereWithoutThePersonsWord() async throws {
        let world = World()
        let folder = modelFolder(world.scratch, "harbor-lights")
        let weights = world.held("tidewater/harbor-lights")["model.safetensors"]
        // The person named another owner's repository of the same name, the source of a copy: that is not this one.
        for ask in [nil, "Mirror https://huggingface.co/openshore/harbor-lights into tidewater and link it on the site",
                    "Copy openshore/harbor-lights over to tidewater", "Do not overwrite tidewater/harbor-lights, put the new build beside it"] {
            let error = await refusal(try await world.run.perform(HFRequest(action: .upload, repo: "tidewater/harbor-lights", path: folder.path, ask: ask)))
            XCTAssertEqual(error.kind, .call, ask ?? "no message")
            let said = error.description
            XCTAssertTrue(said.contains("tidewater/harbor-lights was on the hub before this call"), said)
            XCTAssertTrue(said.contains("model.safetensors"), "it names the file it would write over: \(said)")
            XCTAssertFalse(said.contains("config.json"), "a file not there yet is not written over: \(said)")
            XCTAssertTrue(said.contains("`name` \"harbor-lights-2\""), "it offers a name no repository of tidewater has: \(said)")
            if ask == nil { XCTAssertTrue(said.contains("the host passed no message"), said) }
        }
        XCTAssertFalse(world.hub.typed.contains("upload"), "nothing was sent")
        XCTAssertEqual(world.held("tidewater/harbor-lights")["model.safetensors"], weights)
        XCTAssertFalse(world.scratch.exists("support/routes.json"), "a refused upload keeps no route")
    }

    func testThePersonNamingTheRepositoryLetsAnUploadWriteOverIt() async throws {
        for ask in ["Upload the new weights into tidewater/harbor-lights.", "The new build replaces what is in harbor-lights."] {
            let world = World()
            let folder = modelFolder(world.scratch, "harbor-lights")
            let outcome = try await world.run.perform(HFRequest(action: .upload, repo: "tidewater/harbor-lights", path: folder.path, ask: ask))
            XCTAssertEqual(outcome.files?.map(\.state), [.uploaded, .replaced, .uploaded], ask)
            XCTAssertEqual(outcome.made.map(\.state), [.rewritten])
            XCTAssertEqual(world.held("tidewater/harbor-lights")["model.safetensors"], FakeHub.bytes(2048, fill: 3))
        }
    }

    func testAnUploadThatOnlyAddsFilesToARepositoryThatWasThereNeedsNoWord() async throws {
        let world = World()
        // The card as the hub holds it, the hub's own `.gitattributes` in another form, and a file not there yet.
        world.scratch.write("lights/README.md", "# harbor-lights\n")
        world.scratch.write("lights/.gitattributes", "*.safetensors filter=lfs diff=lfs merge=lfs -text\n*.bin filter=lfs diff=lfs merge=lfs -text\n")
        world.scratch.write("lights/notes/eval.txt", "scores\n")
        let outcome = try await world.run.perform(HFRequest(action: .upload, repo: "tidewater/harbor-lights", path: world.scratch.url("lights").path))
        XCTAssertEqual(outcome.files?.map(\.path), [".gitattributes", "README.md", "notes/eval.txt"])
        XCTAssertEqual(outcome.files?.map(\.state), [.replaced, .same, .uploaded])
        XCTAssertEqual(world.held("tidewater/harbor-lights")["notes/eval.txt"], Data("scores\n".utf8))
        XCTAssertEqual(world.held("tidewater/harbor-lights")["model.safetensors"], FakeHub.bytes(8192, fill: 5))
    }

    func testTheFoldersOwnRepositoryIsWrittenOverWithNoWord() async throws {
        let world = World()
        // A folder whose git remote is the repository: it is where the repository's files come from.
        let folder = modelFolder(world.scratch, "lights")
        world.scratch.write("lights/.git/config", "[remote \"origin\"]\n\turl = https://huggingface.co/tidewater/harbor-lights\n")
        let outcome = try await world.run.perform(HFRequest(action: .upload, repo: "tidewater/harbor-lights", path: folder.path))
        XCTAssertEqual(outcome.files?.first { $0.path == "model.safetensors" }?.state, .replaced)
        XCTAssertEqual(world.held("tidewater/harbor-lights")["model.safetensors"], FakeHub.bytes(2048, fill: 3))
        // And where a folder went before (a kept route): its second upload is in testASecondUploadGoesWhereTheFirstWent….
    }

    func testAnUploadChangesNoVisibilityAndSaysSo() async throws {
        let world = World()
        let folder = modelFolder(world.scratch)
        let outcome = try await world.run.perform(HFRequest(action: .upload, repo: "tidewater/harbor-lights", visibility: .public, path: folder.path,
                                                            ask: "Upload the new weights to tidewater/harbor-lights and make it public"))
        XCTAssertEqual(world.hub.repo("tidewater/harbor-lights")?.isPrivate, true)
        XCTAssertEqual(outcome.problems.map(\.kind), ["visibility"])
        XCTAssertFalse(world.hub.asked.contains("visibility"))
        XCTAssertFalse(world.hub.typed.contains("repos create"))
        XCTAssertEqual(outcome.made.map(\.state), [.rewritten])
    }

    func testAFullPrivateStorageIsAReachRefusalThatListsThePrivateRepositoriesBySize() async throws {
        let world = World()
        world.hub.full = ["tidewater"]
        let folder = modelFolder(world.scratch)
        let error = await refusal(try await world.run.perform(HFRequest(action: .upload, repo: "tidewater/harbor-lights", path: folder.path,
                                                                        ask: "Upload the new weights to harbor-lights")))
        XCTAssertEqual(error.kind, .reach)
        let said = error.description
        XCTAssertTrue(said.contains("tidewater's private storage is full"))
        let lights = try XCTUnwrap(said.range(of: "tidewater/harbor-lights (8.3 kB)")), tables = try XCTUnwrap(said.range(of: "tidewater/tide-tables (1.0 kB)"))
        XCTAssertTrue(lights.lowerBound < tables.lowerBound, "largest first: \(said)")
        XCTAssertFalse(said.contains("sandpiper-mini"), "a public repository holds none of the private storage")
        XCTAssertTrue(said.contains("nothing here deletes to make room"))
        XCTAssertFalse(world.hub.typed.contains("repos delete"))
        // And at the create an upload begins with.
        let create = await refusal(try await world.run.perform(HFRequest(action: .create, repo: "tidewater/kelp")))
        XCTAssertEqual(create.kind, .reach)
        XCTAssertTrue(create.description.contains("private storage is full"))
    }

    func testALargeFolderGoesByTheResumableUpload() async throws {
        let world = World(limits: HFLimits(largeFiles: 3))
        let folder = modelFolder(world.scratch)
        let outcome = try await world.run.perform(HFRequest(action: .upload, repo: "tidewater/kelp", path: folder.path, message: "First"))
        XCTAssertEqual(world.hub.typed, ["auth whoami", "version", "repos create", "upload-large-folder"])
        let typed = try XCTUnwrap(world.hub.commands.first { $0.arguments.first == "upload-large-folder" }?.arguments)
        XCTAssertEqual(Array(typed.prefix(6)), ["upload-large-folder", "tidewater/kelp", folder.path, "--repo-type", "model", "--no-bars"])
        XCTAssertTrue(typed.contains("._*") && typed.contains(".DS_Store"))
        XCTAssertFalse(typed.contains("--commit-message"))
        XCTAssertEqual(outcome.problems.map(\.kind), ["message"])
        XCTAssertEqual(outcome.whole, true)
        XCTAssertEqual(world.held("tidewater/kelp").keys.sorted(), [".gitattributes", "config.json", "model.safetensors", "tokenizer/tokenizer.json"])
    }

    func testAnOldClientCannotDoALargeUploadAndNothingIsMade() async throws {
        let world = World(limits: HFLimits(largeFiles: 3))
        world.hub.version = "0.34.4"
        let folder = modelFolder(world.scratch)
        let error = await refusal(try await world.run.perform(HFRequest(action: .upload, repo: "tidewater/kelp", path: folder.path)))
        XCTAssertEqual(error.kind, .device)
        XCTAssertTrue(error.description.contains("`hf` is 0.34.4") && error.description.contains("needs `hf` 1.0.0 or newer"), error.description)
        XCTAssertNil(world.hub.repo("tidewater/kelp"))
        XCTAssertEqual(world.hub.typed, ["auth whoami", "version"])
    }

    func testUploadSendsOneFileOrOnlyTheFilesAsked() async throws {
        let world = World()
        let folder = modelFolder(world.scratch)
        let one = try await world.run.perform(HFRequest(action: .upload, repo: "tidewater/kelp", path: folder.appendingPathComponent("config.json").path))
        XCTAssertEqual(one.files?.map(\.path), ["config.json"])
        XCTAssertEqual(world.held("tidewater/kelp").keys.sorted(), [".gitattributes", "config.json"])
        XCTAssertNil(world.run.routes.read().first?.folder, "one file is no folder's route")

        let some = try await world.run.perform(HFRequest(action: .upload, repo: "tidewater/kelp", path: folder.path, files: ["*.safetensors"]))
        XCTAssertEqual(some.files?.map(\.path), ["model.safetensors"])
        let typed = try XCTUnwrap(world.hub.commands.last { $0.arguments.first == "upload" }?.arguments)
        XCTAssertTrue(zip(typed, typed.dropFirst()).contains { $0 == "--include" && $1 == "*.safetensors" })
        XCTAssertEqual(world.held("tidewater/kelp").keys.sorted(), [".gitattributes", "config.json", "model.safetensors"])
    }

    func testUploadRefusesACallItCannotHonour() async throws {
        let world = World()
        let noPath = await refusal(try await world.run.perform(HFRequest(action: .upload, repo: "tidewater/kelp")))
        XCTAssertEqual(noPath.kind, .call)
        let missing = await refusal(try await world.run.perform(HFRequest(action: .upload, repo: "tidewater/kelp", path: world.scratch.url("nowhere").path)))
        XCTAssertEqual(missing.kind, .call)
        world.scratch.write("only-finder/.DS_Store", "x")
        let empty = await refusal(try await world.run.perform(HFRequest(action: .upload, repo: "tidewater/kelp", path: world.scratch.url("only-finder").path)))
        XCTAssertEqual(empty.kind, .call)
        XCTAssertTrue(empty.description.contains(".DS_Store"))
        XCTAssertFalse(world.hub.typed.contains("upload") || world.hub.typed.contains("repos create"))
    }

    func testWithNoSupportFolderNothingIsKeptAndTheAnswerSaysSo() async throws {
        let world = World()
        let run = HFRun(runner: world.hub, support: nil)
        let outcome = try await run.perform(HFRequest(action: .create, repo: "tidewater/kelp"))
        XCTAssertNotNil(world.hub.repo("tidewater/kelp"))
        XCTAssertTrue(outcome.made.isEmpty && outcome.paths.isEmpty)
        XCTAssertEqual(outcome.problems.map(\.kind), ["unlisted"])
        XCTAssertEqual(outcome.repo, "tidewater/kelp")
    }

    func testALongAnswerListsTheFilesThatNeedAttentionFirst() async throws {
        var world = World()
        world.run.listed = 5
        for index in 0..<12 { world.scratch.write("many/part-\(String(format: "%02d", index)).txt", "part \(index)\n") }
        world.hub.seed("tidewater/many", files: ["part-11.txt": Data("other bytes\n".utf8)])
        let outcome = try await world.run.perform(HFRequest(action: .verify, repo: "tidewater/many", path: world.scratch.url("many").path))
        XCTAssertEqual(outcome.files?.count, 5)
        XCTAssertEqual(outcome.files?.first, HFFile(path: "part-11.txt", size: 8, sha256: Hashes.of(Data("part 11\n".utf8)).sha256, state: .differs), "what differs, then what is missing")
        XCTAssertEqual(outcome.files?.dropFirst().map(\.state), [.missing, .missing, .missing, .missing])
        XCTAssertEqual(outcome.problems.map(\.kind), ["trim"])
        XCTAssertTrue(outcome.problems[0].text.contains("5 of 12"))
    }

    // MARK: card

    func testCardCommitsTheReadmeAloneOnTheCommitItJustRead() async throws {
        let world = World()
        let before = try XCTUnwrap(world.hub.repo("tidewater/sandpiper-mini")?.head)
        let card = world.scratch.write("sandpiper-mini/README.md", "---\nlicense: apache-2.0\n---\n\n# sandpiper-mini\n\nFor short answers.\n")
        let outcome = try await world.run.perform(HFRequest(action: .card, repo: "tidewater/sandpiper-mini", path: card.path, message: "Say what it is for", moment: .craft))
        let after = try XCTUnwrap(world.hub.repo("tidewater/sandpiper-mini")?.head)
        XCTAssertEqual(after.message, "Say what it is for")
        XCTAssertEqual(after.files["README.md"], try Data(contentsOf: card))
        for (path, data) in before.files where path != "README.md" { XCTAssertEqual(after.files[path], data, path) }
        let sent = try XCTUnwrap(world.hub.commands.last { $0.tool == .python && String(decoding: $0.input ?? Data(), as: UTF8.self).contains("\"card\"") })
        let request = try XCTUnwrap(JSONSerialization.jsonObject(with: sent.input ?? Data()) as? [String: Any])
        XCTAssertEqual(request["parent"] as? String, before.sha, "committed on the commit that was read")
        XCTAssertEqual(request["file"] as? String, card.path)
        XCTAssertFalse(world.hub.typed.contains("upload"), "a card is never sent as a folder upload")
        XCTAssertEqual(outcome.commit, after.sha)
        XCTAssertEqual(outcome.files, [HFFile(path: "README.md", size: Int64(after.files["README.md"]?.count ?? 0), sha256: Hashes.of(after.files["README.md"] ?? Data()).sha256, state: .replaced)])
        XCTAssertEqual(outcome.made, [HFMade(kind: .file, name: "README.md", state: .rewritten, path: world.routesFile)])
        XCTAssertEqual(outcome.expected, [HFExpected(kind: .file, name: "README.md")])
        XCTAssertTrue(outcome.problems.isEmpty)

        // The same card again: nothing is committed.
        let again = try await world.run.perform(HFRequest(action: .card, repo: "tidewater/sandpiper-mini", path: world.scratch.url("sandpiper-mini").path))
        XCTAssertEqual(again.made.map(\.state), [.unchanged])
        XCTAssertEqual(world.hub.repo("tidewater/sandpiper-mini")?.head.sha, after.sha)
        XCTAssertEqual(world.hub.asked.filter { $0 == "card" }.count, 1)
    }

    func testACardIsRefusedWhenAnotherCommitLandedFirst() async throws {
        let world = World()
        world.hub.raceOnCard = true
        let card = world.scratch.write("README.md", "# sandpiper-mini\n\nNew.\n")
        let error = await refusal(try await world.run.perform(HFRequest(action: .card, repo: "tidewater/sandpiper-mini", path: card.path)))
        XCTAssertEqual(error.kind, .reach)
        XCTAssertTrue(error.description.contains("took another commit"))
        XCTAssertEqual(world.held("tidewater/sandpiper-mini")["README.md"], Data("# sandpiper-mini\n".utf8), "the other writer's commit was not written over")
    }

    func testACardNeedsItsFileAndItsRepository() async throws {
        let world = World()
        let noFile = await refusal(try await world.run.perform(HFRequest(action: .card, repo: "tidewater/sandpiper-mini", directory: world.scratch.folder("empty").path)))
        XCTAssertEqual(noFile.kind, .call)
        XCTAssertTrue(noFile.description.contains("the agent does not write one"))
        let card = world.scratch.write("README.md", "# kelp\n")
        let noRepo = await refusal(try await world.run.perform(HFRequest(action: .card, repo: "tidewater/kelp", path: card.path)))
        XCTAssertEqual(noRepo.kind, .call)
        XCTAssertFalse(world.hub.asked.contains("card"))
    }
}

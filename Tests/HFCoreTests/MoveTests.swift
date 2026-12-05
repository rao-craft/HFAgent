import XCTest
@testable import HFCore

/// download and mirror: the pin, the partial folder, the refusals; and the three actions that need the person's words.
final class MoveTests: XCTestCase {
    // MARK: download

    func testADownloadIsPinnedToAFullCommitAndABranchIsRefusedWithTheCommitItIsAt() async throws {
        let world = World()
        let head = try XCTUnwrap(world.hub.repo("openshore/Gull_Small")?.head.sha)
        for revision in ["main", nil] as [String?] {
            let error = await refusal(try await world.run.perform(HFRequest(action: .download, repo: "openshore/Gull_Small", into: world.scratch.url("gull").path, revision: revision)))
            XCTAssertEqual(error.kind, .call)
            XCTAssertTrue(error.description.contains("pinned to a full commit id"))
            XCTAssertTrue(error.description.contains("`revision` \"\(head)\""), error.description)
        }
        XCTAssertFalse(world.hub.typed.contains("download"))
        XCTAssertFalse(world.scratch.exists("gull") || world.scratch.exists("gull.partial"))
    }

    func testADownloadLandsInAPartialFolderThatTakesItsNameWhenWhole() async throws {
        let world = World()
        let head = try XCTUnwrap(world.hub.repo("openshore/Gull_Small")?.head.sha)
        world.hub.commit("openshore/Gull_Small", files: ["later.txt": Data("after the pin\n".utf8)])
        let into = world.scratch.url("models/gull")
        let outcome = try await world.run.perform(HFRequest(action: .download, repo: "openshore/Gull_Small", into: into.path, revision: head, moment: .craft))

        let typed = try XCTUnwrap(world.hub.commands.first { $0.arguments.first == "download" }?.arguments)
        XCTAssertEqual(typed, ["download", "openshore/Gull_Small", "--repo-type", "model", "--revision", head, "--local-dir", into.path + ".partial", "--quiet"])
        XCTAssertFalse(world.scratch.exists("models/gull.partial"))
        XCTAssertEqual(try Data(contentsOf: into.appendingPathComponent("model.safetensors")), FakeHub.bytes(6144, fill: 11))
        XCTAssertFalse(world.scratch.exists("models/gull/later.txt"), "the pin, not the head")
        XCTAssertTrue(world.scratch.exists("models/gull/.cache/huggingface/.gitignore"), "the CLI's own notes are left as they are")

        XCTAssertEqual(outcome.into, into.path)
        XCTAssertEqual(outcome.commit, head)
        XCTAssertEqual(outcome.whole, true)
        XCTAssertEqual(outcome.files?.map(\.path), [".gitattributes", "README.md", "config.json", "model.safetensors"])
        XCTAssertEqual(outcome.files?.map(\.state), [.matched, .matched, .matched, .matched])
        XCTAssertEqual(outcome.made.first, HFMade(kind: .download, name: "openshore/Gull_Small@\(head)", state: .written, path: world.routesFile))
        XCTAssertEqual(outcome.made.dropFirst().map(\.path), outcome.files?.map { into.appendingPathComponent($0.path).path })
        XCTAssertEqual(Set(outcome.paths), Set((outcome.files ?? []).map { into.appendingPathComponent($0.path).path } + [world.routesFile]))
        XCTAssertEqual(outcome.expected, [HFExpected(kind: .download, name: "openshore/Gull_Small@\(head)")])

        // The folder now says where it came from: a check needs no `repo`, and reads the commit that was pinned.
        let checked = try await world.run.perform(HFRequest(action: .verify, path: into.path, revision: head))
        XCTAssertEqual(checked.repo, "openshore/Gull_Small")
        XCTAssertEqual(checked.whole, true)
    }

    func testADownloadThatDidNotLandWholeKeepsItsPartialFolderAndNeverTakesTheName() async throws {
        let world = World()
        let head = try XCTUnwrap(world.hub.repo("openshore/Gull_Small")?.head.sha)
        world.hub.corruptOnDownload = ["model.safetensors"]
        world.hub.dropOnDownload = ["config.json"]
        let error = await refusal(try await world.run.perform(HFRequest(action: .download, repo: "openshore/Gull_Small", into: world.scratch.url("gull").path, revision: head)))
        XCTAssertEqual(error.kind, .reach)
        XCTAssertTrue(error.description.contains("2 of 4 files") && error.description.contains("config.json") && error.description.contains("model.safetensors"), error.description)
        XCTAssertTrue(error.description.contains("gull.partial"))
        XCTAssertFalse(world.scratch.exists("gull"))
        XCTAssertTrue(world.scratch.exists("gull.partial/README.md"))
    }

    func testADownloadNeverWritesOverAFolderThatHoldsFiles() async throws {
        let world = World()
        let head = try XCTUnwrap(world.hub.repo("openshore/Gull_Small")?.head.sha)
        world.scratch.write("gull/mine.txt", "keep me\n")
        let error = await refusal(try await world.run.perform(HFRequest(action: .download, repo: "openshore/Gull_Small", into: world.scratch.url("gull").path, revision: head)))
        XCTAssertEqual(error.kind, .call)
        XCTAssertFalse(world.hub.typed.contains("download"))
        XCTAssertTrue(world.scratch.exists("gull/mine.txt"))
        // An empty folder is taken, and with no `into` the folder is named after the repository.
        world.scratch.write("work/Gull_Small/.DS_Store", "finder")
        let outcome = try await world.run.perform(HFRequest(action: .download, repo: "openshore/Gull_Small", revision: head, files: ["*.json"], directory: world.scratch.url("work").path))
        XCTAssertEqual(outcome.into, world.scratch.url("work/Gull_Small").path)
        XCTAssertEqual(outcome.files?.map(\.path), ["config.json"])
        XCTAssertFalse(world.scratch.exists("work/Gull_Small/model.safetensors"))
    }

    // MARK: mirror

    func testAMirrorCopiesAPinnedSourceUnderTheNameItsSiblingsWouldGiveIt() async throws {
        let world = World()
        let head = try XCTUnwrap(world.hub.repo("openshore/Gull_Small")?.head.sha)
        world.hub.commit("openshore/Gull_Small", files: ["later.txt": Data("after the pin\n".utf8)])
        let outcome = try await world.run.perform(HFRequest(action: .mirror, revision: head, source: "openshore/Gull_Small", moment: .craft))

        XCTAssertEqual(outcome.repo, "tidewater/gull-small")
        XCTAssertEqual(outcome.naming?.name, "gull-small")
        XCTAssertEqual(outcome.visibility, .private)
        let mirror = try XCTUnwrap(world.hub.repo("tidewater/gull-small"))
        XCTAssertTrue(mirror.isPrivate)
        let source = try XCTUnwrap(world.hub.repo("openshore/Gull_Small")?.commits.first { $0.sha == head })
        XCTAssertEqual(mirror.head.files, source.files, "the pinned commit's files, byte for byte")
        XCTAssertNil(mirror.head.files["later.txt"])
        XCTAssertEqual(mirror.head.message, "Mirror openshore/Gull_Small at \(head)")
        XCTAssertEqual(outcome.source?.commit, head)
        XCTAssertEqual(outcome.source?.mayMirror, true)
        XCTAssertEqual(outcome.files?.count, 4)
        XCTAssertEqual(outcome.whole, true)
        XCTAssertEqual(outcome.made, [HFMade(kind: .repo, name: "tidewater/gull-small", state: .written, path: world.routesFile)])
        XCTAssertEqual(world.hub.typed, ["auth whoami", "download", "repos create", "upload"])
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: world.scratch.url("tmp").path), [], "the copy's own folder is removed")
    }

    func testAMirrorTakesTheEndingTheOwnersMirrorsHaveAndATakenNameSaysTheFreeOne() async throws {
        let world = World()
        world.hub.seed("tidewater/tern-base-mirror", private: true, files: ["config.json": Data("{}".utf8)])
        world.hub.seed("tidewater/kelp-mirror", private: true, files: ["config.json": Data("{}".utf8)])
        let head = try XCTUnwrap(world.hub.repo("openshore/Gull_Small")?.head.sha)

        // The plain name taken by the studio's own work: a call that names it is told the name its mirrors would give.
        world.hub.seed("tidewater/gull-small", private: true, files: ["config.json": Data("{\"tuned\": true}".utf8)])
        let taken = await refusal(try await world.run.perform(HFRequest(action: .mirror, name: "gull-small", revision: head, source: "openshore/Gull_Small", moment: .craft)))
        XCTAssertEqual(taken.kind, .call)
        XCTAssertTrue(taken.description.contains("`name` \"gull-small-mirror\""), taken.description)
        XCTAssertTrue(taken.description.contains("mirrors end in `-mirror`"), taken.description)
        XCTAssertEqual(world.hub.repo("tidewater/gull-small")?.head.files["config.json"], Data("{\"tuned\": true}".utf8), "nothing written over")

        // Named by nothing, the mirror takes the ending.
        let outcome = try await world.run.perform(HFRequest(action: .mirror, revision: head, source: "openshore/Gull_Small", moment: .craft))
        XCTAssertEqual(outcome.repo, "tidewater/gull-small-mirror")
        XCTAssertTrue(outcome.naming?.why.contains("mirrors end in `-mirror`") == true, outcome.naming?.why ?? "")

        // Once that name is taken too, the refusal names the first free one beside it.
        let again = await refusal(try await world.run.perform(HFRequest(action: .mirror, name: "gull-small", revision: head, source: "openshore/Gull_Small", moment: .craft)))
        XCTAssertTrue(again.description.contains("`name` \"gull-small-mirror-2\""), again.description)
    }

    func testAMirrorIsRefusedForRemoteCodePickleWeightsOrNoLicenseBeforeAnythingIsFetched() async throws {
        let cases: [(String, String)] = [("openshore/gull-custom", "ships code that runs when it is loaded (modeling_gull.py)"),
                                         ("openshore/gull-pickle", "ships pickle weights (pytorch_model.bin)"),
                                         ("openshore/gull-unlicensed", "states no license")]
        for (source, said) in cases {
            let world = World()
            let head = try XCTUnwrap(world.hub.repo(source)?.head.sha)
            let error = await refusal(try await world.run.perform(HFRequest(action: .mirror, revision: head, source: source)))
            XCTAssertEqual(error.kind, .call, source)
            XCTAssertTrue(error.description.contains(said), error.description)
            XCTAssertTrue(error.description.contains("It is not mirrored"))
            XCTAssertEqual(world.hub.typed, ["auth whoami"], "nothing was fetched or created for \(source)")
        }
        // Every reason is said at once.
        let world = World()
        world.hub.seed("openshore/gull-all", license: nil, autoMap: true, files: ["modeling_gull.py": Data("x".utf8), "weights.pt": Data("y".utf8)])
        let head = try XCTUnwrap(world.hub.repo("openshore/gull-all")?.head.sha)
        let error = await refusal(try await world.run.perform(HFRequest(action: .mirror, revision: head, source: "openshore/gull-all")))
        XCTAssertEqual(error.reasons.count, 3)
    }

    func testAMirrorIsPinnedAndNeverWritesOverARepository() async throws {
        let world = World()
        let head = try XCTUnwrap(world.hub.repo("openshore/Gull_Small")?.head.sha)
        let branch = await refusal(try await world.run.perform(HFRequest(action: .mirror, revision: "main", source: "openshore/Gull_Small")))
        XCTAssertEqual(branch.kind, .call)
        XCTAssertTrue(branch.description.contains("`revision` \"\(head)\""))

        let taken = await refusal(try await world.run.perform(HFRequest(action: .mirror, name: "sandpiper-mini", revision: head, source: "openshore/Gull_Small")))
        XCTAssertEqual(taken.kind, .call)
        XCTAssertTrue(taken.description.contains("tidewater/sandpiper-mini already exists"))
        XCTAssertTrue(taken.description.contains("`name` \"gull-small\""), "the refusal names the name to call again with: \(taken.description)")
        XCTAssertFalse(world.hub.typed.contains("download") || world.hub.typed.contains("repos create"))

        let outside = await refusal(try await world.run.perform(HFRequest(action: .mirror, owner: "openshore", name: "copy", revision: head, source: "openshore/Gull_Small")))
        XCTAssertEqual(outside.kind, .call)
        let unnamed = await refusal(try await world.run.perform(HFRequest(action: .mirror, revision: head)))
        XCTAssertEqual(unnamed.kind, .call)
    }

    func testAHashThatDiffersAfterTheCopyIsARefusalAndTheCopyIsCalledNoMirror() async throws {
        let world = World()
        world.hub.corruptOnUpload = ["model.safetensors"]
        let head = try XCTUnwrap(world.hub.repo("openshore/Gull_Small")?.head.sha)
        let error = await refusal(try await world.run.perform(HFRequest(action: .mirror, revision: head, source: "openshore/Gull_Small")))
        XCTAssertEqual(error.kind, .reach)
        XCTAssertTrue(error.description.contains("1 of 4 files") && error.description.contains("model.safetensors") && error.description.contains("it is no mirror"), error.description)
        XCTAssertFalse(world.scratch.exists("support/routes.json"))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: world.scratch.url("tmp").path), [])
        XCTAssertFalse(world.hub.typed.contains("repos delete"), "nothing is deleted to tidy up")
    }

    func testASourceThatDidNotArriveWholeCreatesNothing() async throws {
        let world = World()
        world.hub.corruptOnDownload = ["model.safetensors"]
        let head = try XCTUnwrap(world.hub.repo("openshore/Gull_Small")?.head.sha)
        let error = await refusal(try await world.run.perform(HFRequest(action: .mirror, revision: head, source: "openshore/Gull_Small")))
        XCTAssertEqual(error.kind, .reach)
        XCTAssertTrue(error.description.contains("Nothing was created"))
        XCTAssertNil(world.hub.repo("tidewater/gull-small"))
    }

    // MARK: On the person's own words

    func testAVisibilityChangeRunsOnlyOnThePersonsWordAndIsReadBackFromOutside() async throws {
        let world = World()
        let silent = await refusal(try await world.run.perform(HFRequest(action: .visibility, repo: "tidewater/harbor-lights", visibility: .public, ask: "Upload the new weights and tidy the card.", moment: .craft)))
        XCTAssertEqual(silent.kind, .call)
        XCTAssertTrue(silent.description.contains("does not say \"public\""))
        let none = await refusal(try await world.run.perform(HFRequest(action: .visibility, repo: "tidewater/harbor-lights", visibility: .public)))
        XCTAssertEqual(none.kind, .call)
        XCTAssertTrue(none.description.contains("the host passed no message"))
        XCTAssertEqual(world.hub.repo("tidewater/harbor-lights")?.isPrivate, true)
        XCTAssertFalse(world.hub.asked.contains("visibility"))

        let outcome = try await world.run.perform(HFRequest(action: .visibility, repo: "tidewater/harbor-lights", visibility: .public, ask: "harbor-lights is ready: make it public.", moment: .craft))
        XCTAssertEqual(world.hub.repo("tidewater/harbor-lights")?.isPrivate, false)
        XCTAssertEqual(outcome.visibility, .public)
        XCTAssertEqual(Array(world.hub.asked.suffix(3)), ["visibility", "info", "outside"])
        XCTAssertEqual(outcome.made, [HFMade(kind: .repo, name: "tidewater/harbor-lights", state: .rewritten, path: world.routesFile)])
        XCTAssertTrue(outcome.notes[0].contains("signed in as nobody it can be read"))

        let already = try await world.run.perform(HFRequest(action: .visibility, repo: "tidewater/harbor-lights", visibility: .public, ask: "make it public"))
        XCTAssertEqual(already.made.map(\.state), [.unchanged])
        let noField = await refusal(try await world.run.perform(HFRequest(action: .visibility, repo: "tidewater/harbor-lights", ask: "make it public")))
        XCTAssertEqual(noField.kind, .call)
    }

    func testAVisibilityChangeTheHubDidNotApplyIsARefusal() async throws {
        let world = World()
        world.hub.ignoresVisibility = true
        let error = await refusal(try await world.run.perform(HFRequest(action: .visibility, repo: "tidewater/sandpiper-mini", visibility: .private, ask: "make sandpiper-mini private")))
        XCTAssertEqual(error.kind, .reach)
        XCTAssertTrue(error.description.contains("still shows tidewater/sandpiper-mini as public"))
    }

    func testARenameRunsOnlyOnThePersonsWord() async throws {
        let world = World()
        let folder = modelFolder(world.scratch)
        _ = try await world.run.perform(HFRequest(action: .upload, repo: "tidewater/kelp", path: folder.path))
        let silent = await refusal(try await world.run.perform(HFRequest(action: .rename, repo: "tidewater/kelp", to: "bull-kelp", ask: "Upload the weights.")))
        XCTAssertEqual(silent.kind, .call)
        XCTAssertNotNil(world.hub.repo("tidewater/kelp"))
        let taken = await refusal(try await world.run.perform(HFRequest(action: .rename, repo: "tidewater/kelp", to: "sandpiper-mini", ask: "rename kelp to sandpiper-mini")))
        XCTAssertEqual(taken.kind, .call)
        XCTAssertTrue(taken.description.contains("already exists"))
        let outside = await refusal(try await world.run.perform(HFRequest(action: .rename, repo: "tidewater/kelp", to: "openshore/kelp", ask: "move kelp to openshore")))
        XCTAssertEqual(outside.kind, .call)
        XCTAssertFalse(world.hub.asked.contains("move"))

        let outcome = try await world.run.perform(HFRequest(action: .rename, repo: "tidewater/kelp", to: "bull-kelp", ask: "Rename kelp to bull-kelp, please."))
        XCTAssertNil(world.hub.repo("tidewater/kelp"))
        XCTAssertNotNil(world.hub.repo("tidewater/bull-kelp"))
        XCTAssertEqual(outcome.repo, "tidewater/bull-kelp")
        XCTAssertEqual(outcome.made, [HFMade(kind: .repo, name: "tidewater/bull-kelp", state: .rewritten, path: world.routesFile)])
        XCTAssertEqual(world.run.routes.read().first { $0.folder == folder.path }?.repo, "tidewater/bull-kelp", "the folder's route follows the repository")
        let noTo = await refusal(try await world.run.perform(HFRequest(action: .rename, repo: "tidewater/bull-kelp", ask: "rename it")))
        XCTAssertEqual(noTo.kind, .call)
    }

    func testADeleteRunsOnlyOnThePersonsWordsAndNamesTheRepository() async throws {
        let world = World()
        let folder = modelFolder(world.scratch)
        _ = try await world.run.perform(HFRequest(action: .upload, repo: "tidewater/kelp", path: folder.path))
        for ask in ["Tidy up the old experiments.", "delete the old model", nil] as [String?] {
            let error = await refusal(try await world.run.perform(HFRequest(action: .delete, repo: "tidewater/kelp", ask: ask, moment: .craft)))
            XCTAssertEqual(error.kind, .call, ask ?? "nil")
            XCTAssertTrue(error.description.contains("Ask the person"), error.description)
        }
        let folderOnly = await refusal(try await world.run.perform(HFRequest(action: .delete, path: folder.path, ask: "delete tidewater/kelp")))
        XCTAssertEqual(folderOnly.kind, .call, "the call names the repository itself: a folder's link is not enough")
        XCTAssertNotNil(world.hub.repo("tidewater/kelp"))
        XCTAssertFalse(world.hub.typed.contains("repos delete"))

        let outcome = try await world.run.perform(HFRequest(action: .delete, repo: "tidewater/kelp", ask: "Please delete tidewater/kelp, it was a test.", moment: .craft))
        XCTAssertNil(world.hub.repo("tidewater/kelp"))
        XCTAssertEqual(world.hub.commands.last { $0.arguments.first == "repos" }?.arguments, ["repos", "delete", "tidewater/kelp", "--repo-type", "model"])
        XCTAssertEqual(outcome.exists, false)
        XCTAssertEqual(outcome.made, [HFMade(kind: .repo, name: "tidewater/kelp", state: .removed)])
        XCTAssertEqual(outcome.paths, [world.routesFile], "the route it forgot")
        XCTAssertEqual(world.run.routes.read(), [])
        XCTAssertTrue(outcome.notes[0].contains("cannot be brought back"))

        let gone = await refusal(try await world.run.perform(HFRequest(action: .delete, repo: "tidewater/kelp", ask: "delete tidewater/kelp")))
        XCTAssertEqual(gone.kind, .call)
        XCTAssertTrue(gone.description.contains("nothing to delete"))
    }

    func testADeleteTheHubDidNotApplyIsARefusal() async throws {
        let world = World()
        world.hub.ignoresDelete = true
        let error = await refusal(try await world.run.perform(HFRequest(action: .delete, repo: "tidewater/harbor-lights", ask: "delete harbor-lights")))
        XCTAssertEqual(error.kind, .reach)
        XCTAssertTrue(error.description.contains("still shows tidewater/harbor-lights"))
    }

    func testADeleteIsSingledOutAmongTheRepositoriesTheFolderNames() async throws {
        let world = World()
        for name in ["sandpiper-mini-8bit", "harbor-lights-8bit"] { world.hub.seed("tidewater/\(name)", files: ["config.json": World.config]) }
        let folder = world.scratch.folder("quantised")
        world.scratch.write("quantised/README.md", "# sandpiper-mini, quantised\n\n| Build | On the hub |\n|---|---|\n| Eight-bit | `tidewater/sandpiper-mini-8bit` |\n| Four-bit | not yet |\n\nFrom https://huggingface.co/openshore/Gull_Small.\n")
        let ask = "Remove the 8-bit one on the hub and upload the 4-bit, private."

        let loose = await refusal(try await world.run.perform(HFRequest(action: .delete, repo: "tidewater/sandpiper-mini-8bit", ask: ask, moment: .craft)))
        XCTAssertEqual(loose.kind, .call, "with no folder, `8bit` is a part of two of tidewater's names")
        let notTheFolders = await refusal(try await world.run.perform(HFRequest(action: .delete, repo: "tidewater/harbor-lights-8bit", directory: folder.path, ask: ask, moment: .craft)))
        XCTAssertEqual(notTheFolders.kind, .call, "a repository the folder does not name is singled out among all of tidewater's")
        XCTAssertTrue(notTheFolders.description.contains("no other repository of tidewater shares"), notTheFolders.description)
        XCTAssertFalse(world.hub.typed.contains("repos delete"))

        let outcome = try await world.run.perform(HFRequest(action: .delete, repo: "tidewater/sandpiper-mini-8bit", directory: folder.path, ask: ask, moment: .craft))
        XCTAssertNil(world.hub.repo("tidewater/sandpiper-mini-8bit"))
        for kept in ["tidewater/harbor-lights-8bit", "tidewater/sandpiper-mini", "tidewater/harbor-lights"] { XCTAssertNotNil(world.hub.repo(kept), kept) }
        XCTAssertEqual(outcome.made, [HFMade(kind: .repo, name: "tidewater/sandpiper-mini-8bit", state: .removed)])
        XCTAssertTrue(outcome.notes.contains { $0.contains("among the repositories of tidewater this folder names (only it)") }, "\(outcome.notes)")
    }

    func testADeleteTheFolderLeavesOpenIsStillAskedAbout() async throws {
        let world = World()
        for name in ["sandpiper-mini-8bit", "harbor-lights-8bit"] { world.hub.seed("tidewater/\(name)", files: ["config.json": World.config]) }
        let both = world.scratch.folder("builds")
        world.scratch.write("builds/README.md", "# Builds\n\n- `tidewater/sandpiper-mini-8bit`\n- `tidewater/harbor-lights-8bit`\n")
        let open = await refusal(try await world.run.perform(HFRequest(action: .delete, repo: "tidewater/sandpiper-mini-8bit", directory: both.path, ask: "delete the 8-bit one", moment: .craft)))
        XCTAssertEqual(open.kind, .call, "two of the folder's repositories end in -8bit")
        XCTAssertTrue(open.description.contains("that this folder names shares (harbor-lights-8bit)"), open.description)

        let none = world.scratch.folder("notes")
        world.scratch.write("notes/README.md", "# Notes\n\nNothing published from here.\n")
        let plain = await refusal(try await world.run.perform(HFRequest(action: .delete, repo: "tidewater/sandpiper-mini-8bit", directory: none.path, ask: "delete the 8-bit one", moment: .craft)))
        XCTAssertEqual(plain.kind, .call, "a folder that names no repository of the owner narrows nothing")
        XCTAssertTrue(plain.description.contains("no other repository of tidewater shares"), plain.description)
        XCTAssertNotNil(world.hub.repo("tidewater/sandpiper-mini-8bit"))
        XCTAssertNotNil(world.hub.repo("tidewater/harbor-lights-8bit"))
    }

    func testWhereTheFolderWentBeforeNamesItsRepository() async throws {
        let world = World()
        world.hub.seed("tidewater/reef-8bit", files: ["config.json": World.config])
        let folder = modelFolder(world.scratch, "kelp-8bit")
        _ = try await world.run.perform(HFRequest(action: .upload, repo: "tidewater/kelp-8bit", path: folder.path, moment: .craft))
        _ = try await world.run.perform(HFRequest(action: .delete, repo: "tidewater/kelp-8bit", directory: folder.path, ask: "Delete the 8-bit one.", moment: .craft))
        XCTAssertNil(world.hub.repo("tidewater/kelp-8bit"))
        XCTAssertNotNil(world.hub.repo("tidewater/reef-8bit"))
    }

    func testADeleteByAPartOfTheNameNoSiblingShares() async throws {
        let world = World()
        world.hub.seed("tidewater/sandpiper-large", private: true, files: ["config.json": World.config])
        let shared = await refusal(try await world.run.perform(HFRequest(action: .delete, repo: "tidewater/sandpiper-mini", ask: "remove the sandpiper model")))
        XCTAssertEqual(shared.kind, .call)
        _ = try await world.run.perform(HFRequest(action: .delete, repo: "tidewater/sandpiper-mini", ask: "remove the mini one"))
        XCTAssertNil(world.hub.repo("tidewater/sandpiper-mini"))
        XCTAssertNotNil(world.hub.repo("tidewater/sandpiper-large"))
    }
}

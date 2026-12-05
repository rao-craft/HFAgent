import XCTest
@testable import HFCore

/// Which owner a call publishes to, the routes kept, the name beside its siblings, and the person's words.
final class RoutingTests: XCTestCase {
    let account = HFAccount(user: "mara", orgs: ["tidewater", "quill-press"])

    func route(called: String? = nil, links: [FolderLink] = [], routes: [Route] = [], folder: String? = nil, account: HFAccount? = nil,
               published: [String: Int] = [:]) async throws -> HFRoute {
        try await OwnerRouting.route(called: called, links: links, routes: routes, folder: folder, account: account ?? self.account) { published }
    }

    func kept(_ repo: String, folder: String? = nil) -> Route {
        Route(folder: folder, owner: String(repo.split(separator: "/")[0]), repo: repo, type: .model, commit: nil, at: "2026-11-03T09:00:00Z")
    }

    func testTheCallsOwnerComesFirst() async throws {
        let link = FolderLink(repo: RepoID(owner: "tidewater", name: "kelp"), why: "the folder's git remote")
        let found = try await route(called: "quill-press", links: [link], routes: [kept("tidewater/kelp", folder: "/w/kelp")], folder: "/w/kelp", published: ["mara": 9])
        XCTAssertEqual(found.owner, "quill-press")
        XCTAssertEqual(found.why, "the call names it")
    }

    func testTheFoldersOwnLinkComesBeforeKeptRoutes() async throws {
        let link = FolderLink(repo: RepoID(owner: "tidewater", name: "kelp"), why: "the folder's git remote is https://huggingface.co/tidewater/kelp")
        let found = try await route(links: [link], routes: [kept("quill-press/kelp", folder: "/w/kelp")], folder: "/w/kelp")
        XCTAssertEqual(found.owner, "tidewater")
        XCTAssertTrue(found.why.contains("git remote"))
    }

    func testALinkToSomeoneElsesRepositoryIsNoRoute() async throws {
        let link = FolderLink(repo: RepoID(owner: "openshore", name: "gull-small"), why: "the folder's git remote")
        let found = try await route(links: [link], routes: [kept("tidewater/kelp")])
        XCTAssertEqual(found.owner, "tidewater")
    }

    func testOneKeptRouteNeverAsksWhichOrganization() async throws {
        var asked = false
        let found = try await OwnerRouting.route(called: nil, links: [], routes: [kept("tidewater/kelp", folder: "/elsewhere")], folder: "/w/new", account: account) {
            asked = true
            return [:]
        }
        XCTAssertEqual(found.owner, "tidewater")
        XCTAssertFalse(asked, "the hub is not asked what was published when a kept route decides")
        XCTAssertTrue(found.candidates.isEmpty)
    }

    func testThisFoldersRouteWinsOverTheOthers() async throws {
        let found = try await route(routes: [kept("tidewater/kelp", folder: "/w/kelp"), kept("quill-press/galley", folder: "/w/galley")], folder: "/w/galley")
        XCTAssertEqual(found.owner, "quill-press")
    }

    func testTwoOwnersAmongKeptRoutesAreListedNotChosen() async throws {
        let found = try await route(routes: [kept("tidewater/kelp", folder: "/w/kelp"), kept("quill-press/galley", folder: "/w/galley")], folder: "/w/new")
        XCTAssertNil(found.owner)
        XCTAssertEqual(found.candidates.map(\.owner), ["tidewater", "quill-press"])
        let refusal = OwnerRouting.refusal(found)
        XCTAssertEqual(refusal.kind, .call)
        XCTAssertTrue(refusal.description.contains("tidewater") && refusal.description.contains("quill-press") && refusal.description.contains("`owner`"))
    }

    func testTheNamespaceThePersonsOtherRepositoriesUseDecidesLast() async throws {
        let one = try await route(published: ["mara": 0, "tidewater": 7, "quill-press": 0])
        XCTAssertEqual(one.owner, "tidewater")
        let two = try await route(published: ["mara": 2, "tidewater": 7, "quill-press": 0])
        XCTAssertNil(two.owner)
        XCTAssertEqual(two.candidates.map(\.owner), ["mara", "tidewater"])
        let none = try await route(published: [:])
        XCTAssertNil(none.owner)
        XCTAssertEqual(none.candidates.map(\.owner), ["mara", "tidewater", "quill-press"])
        let alone = try await route(account: HFAccount(user: "mara", orgs: []))
        XCTAssertEqual(alone.owner, "mara")
    }

    func testRoutesAreKeptInOneFileAndFollowARepository() throws {
        let scratch = Scratch()
        let routes = Routes(support: scratch.url("support"))
        XCTAssertEqual(routes.read(), [])
        let file = try routes.keep(kept("tidewater/kelp", folder: "/w/kelp"))
        XCTAssertEqual(file, scratch.url("support/routes.json").path)
        try routes.keep(kept("tidewater/kelp", folder: "/w/kelp"))
        try routes.keep(kept("quill-press/galley", folder: nil))
        XCTAssertEqual(routes.read().map(\.repo), ["tidewater/kelp", "quill-press/galley"], "the same folder to the same repository is one route")
        let written = try String(contentsOf: scratch.url("support/routes.json"), encoding: .utf8)
        XCTAssertTrue(written.contains("\"format\" : \"hf-routes/1\""))
        XCTAssertNotNil(try routes.rename(RepoID(owner: "tidewater", name: "kelp"), to: RepoID(owner: "tidewater", name: "bull-kelp"), at: "2026-11-04T09:00:00Z"))
        XCTAssertEqual(routes.read().first?.repo, "tidewater/bull-kelp")
        XCTAssertNil(try routes.forget(RepoID(owner: "tidewater", name: "kelp")), "nothing to forget changes nothing")
        XCTAssertNotNil(try routes.forget(RepoID(owner: "tidewater", name: "bull-kelp")))
        XCTAssertEqual(routes.read().map(\.repo), ["quill-press/galley"])
        // No folder from the host: nothing is kept, and nothing fails.
        let none = Routes(support: nil)
        XCTAssertNil(try none.keep(kept("tidewater/kelp")))
        XCTAssertEqual(none.read(), [])
    }

    func testANewNameFollowsTheOwnersSiblings() {
        XCTAssertEqual(SiblingNames.name(for: "Gull_Small", among: ["harbor-lights", "sandpiper-mini", "tide"]).name, "gull-small")
        XCTAssertEqual(SiblingNames.name(for: "Gull-Small", among: ["Harbor_Lights", "Sandpiper_Mini"]).name, "Gull_Small")
        XCTAssertEqual(SiblingNames.name(for: "Gull_Small", among: ["harbor-lights"]).name, "Gull_Small", "one sibling is no convention")
        XCTAssertEqual(SiblingNames.name(for: "Gull_Small", among: []).name, "Gull_Small")
        XCTAssertEqual(SiblingNames.name(for: "Gull_Small", among: ["harbor-lights", "tide_tables", "kelp"]).name, "gull_small", "siblings that disagree on what goes between words change only the case")
        XCTAssertEqual(SiblingNames.name(for: "my model v2", among: []).name, "my-model-v2")
        XCTAssertTrue(SiblingNames.name(for: "Gull_Small", among: ["harbor-lights", "sandpiper-mini"]).why.contains("lowercase"))

        // A mirror takes the ending its owner's mirrors have, in their own spelling; with none, it is named as above.
        XCTAssertEqual(SiblingNames.mirrorName(for: "SmolLM2-135M", among: ["gull-small-mirror", "tern-base-mirror", "harbor-lights", "SmolLM2-135M"]).name, "SmolLM2-135M-mirror")
        XCTAssertEqual(SiblingNames.mirrorName(for: "Gull_Small", among: ["kelp_mirror", "tide_tables", "tern_mirror"]).name, "gull_small_mirror")
        XCTAssertEqual(SiblingNames.mirrorName(for: "Gull_Small", among: ["harbor-lights", "sandpiper-mini"]).name, "gull-small")
        XCTAssertEqual(SiblingNames.mirrorName(for: "gull-small-mirror", among: ["kelp-mirror", "tern-mirror"]).name, "gull-small-mirror", "an ending is never doubled")
        XCTAssertEqual(SiblingNames.mirrorName(for: "gull", among: ["mirror"]).name, "gull", "a name that is only the word is no ending")
    }

    func testAVisibilityChangeNeedsThePersonsWord() {
        let repo = RepoID(owner: "tidewater", name: "sandpiper-mini")
        XCTAssertNil(PersonWords.refusal(for: .visibility, repo: repo, visibility: .public, ask: "Make sandpiper-mini public, it is ready."))
        XCTAssertEqual(PersonWords.refusal(for: .visibility, repo: repo, visibility: .public, ask: "Upload the new weights.")?.kind, .call)
        XCTAssertNotNil(PersonWords.refusal(for: .visibility, repo: repo, visibility: .public, ask: "Make it private again."), "the word is the one asked for")
        XCTAssertNil(PersonWords.refusal(for: .visibility, repo: repo, visibility: .private, ask: "Make it private again."))
        XCTAssertNotNil(PersonWords.refusal(for: .visibility, repo: repo, visibility: .public, ask: "publicly thank the team"), "a word, not a part of one")
        XCTAssertNotNil(PersonWords.refusal(for: .visibility, repo: repo, visibility: .public, ask: nil))
        XCTAssertNotNil(PersonWords.refusal(for: .visibility, repo: repo, visibility: .public, ask: "  "))
    }

    func testARenameNeedsThePersonsWord() {
        let repo = RepoID(owner: "tidewater", name: "sandpiper-mini")
        XCTAssertNil(PersonWords.refusal(for: .rename, repo: repo, ask: "Rename it to sandpiper-small."))
        XCTAssertNil(PersonWords.refusal(for: .rename, repo: repo, ask: "Please move the model under quill-press."))
        XCTAssertNotNil(PersonWords.refusal(for: .rename, repo: repo, ask: "Tidy the repository up."))
    }

    func testADeleteNeedsTheWordAndTheRepositorysName() {
        let repo = RepoID(owner: "tidewater", name: "sandpiper-mini")
        let siblings = ["sandpiper-mini", "sandpiper-large", "harbor-lights"]
        XCTAssertNil(PersonWords.refusal(for: .delete, repo: repo, ask: "Delete tidewater/sandpiper-mini.", siblings: siblings))
        XCTAssertNil(PersonWords.refusal(for: .delete, repo: repo, ask: "please remove Sandpiper-Mini from the hub", siblings: siblings))
        XCTAssertNil(PersonWords.refusal(for: .delete, repo: repo, ask: "delete the mini one", siblings: siblings), "`mini` is a part of its name no sibling has")
        let shared = PersonWords.refusal(for: .delete, repo: repo, ask: "delete the sandpiper model", siblings: siblings)
        XCTAssertEqual(shared?.kind, .call, "`sandpiper` is a part of two names")
        XCTAssertNotNil(PersonWords.refusal(for: .delete, repo: repo, ask: "delete the old model", siblings: siblings))
        XCTAssertNotNil(PersonWords.refusal(for: .delete, repo: repo, ask: "clean up sandpiper-mini", siblings: siblings), "no word for it")
        XCTAssertNotNil(PersonWords.refusal(for: .delete, repo: repo, ask: "delete sandpiper-mini-v2", siblings: siblings + ["sandpiper-mini-v2"]), "another repository's name")
        XCTAssertNotNil(PersonWords.refusal(for: .delete, repo: repo, ask: nil, siblings: siblings))
        XCTAssertTrue(shared?.description.contains("Ask the person") ?? false)
    }

    func testADeleteHearsANumberedPartSaidApart() {
        for (name, other) in [("sandpiper-8bit", "sandpiper-4bit"), ("sandpiper-8-bit", "sandpiper-4-bit")] {
            let repo = RepoID(owner: "tidewater", name: name)
            let siblings = [name, other, "harbor-lights"]
            XCTAssertNil(PersonWords.refusal(for: .delete, repo: repo, ask: "Remove the 8-bit one on the hub and upload the 4-bit, private.", siblings: siblings), name)
            XCTAssertNil(PersonWords.refusal(for: .delete, repo: repo, ask: "delete the 8 bit model", siblings: siblings), name)
            XCTAssertNil(PersonWords.refusal(for: .delete, repo: repo, ask: "delete the 8bit model", siblings: siblings), name)
            XCTAssertNotNil(PersonWords.refusal(for: .delete, repo: repo, ask: "Remove the 4-bit one.", siblings: siblings), "the sibling's part, not its own")
            XCTAssertNotNil(PersonWords.refusal(for: .delete, repo: repo, ask: "delete the bit one", siblings: siblings), "half of the part")
            XCTAssertNotNil(PersonWords.refusal(for: .delete, repo: repo, ask: "delete 8 of the old bit files", siblings: siblings), "the two halves, not in a row")
        }
    }

    func testAWordSaidAsAThingNotToDoDoesNotAsk() {
        let repo = RepoID(owner: "tidewater", name: "sandpiper-mini")
        XCTAssertNotNil(PersonWords.refusal(for: .delete, repo: repo, ask: "Do not delete sandpiper-mini, just update its card."))
        XCTAssertNotNil(PersonWords.refusal(for: .delete, repo: repo, ask: "upload the new one, don't remove sandpiper-mini"))
        XCTAssertNotNil(PersonWords.refusal(for: .rename, repo: repo, ask: "fix the card without renaming sandpiper-mini"))
        XCTAssertNotNil(PersonWords.refusal(for: .visibility, repo: repo, visibility: .public, ask: "sandpiper-mini is not public yet, keep it that way"))
        XCTAssertNil(PersonWords.refusal(for: .delete, repo: repo, ask: "It is not needed any more: delete sandpiper-mini."), "a `not` about something else")
        XCTAssertNil(PersonWords.refusal(for: .visibility, repo: repo, visibility: .public, ask: "make sandpiper-mini public"))
    }
}

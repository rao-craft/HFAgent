import Foundation
import XCTest
@testable import HFCore

/// The tables the agent declares its actions from (`HFAction+Declared`), held to the run: what a call that names no
/// action does in each phase, the fields an action's own refusal names, and the fields it never reads. What each
/// outcome fills, makes and expects is held in every core test, by `HeldRun`.
final class DeclaredTests: XCTestCase {
    func testACallThatNamesNoActionDoesItsPhasesLook() {
        XCTAssertEqual(Dictionary(uniqueKeysWithValues: HFMoment.allCases.map { ($0, HFRun.unnamed(in: $0)) }), [
            .sourcing: [.show, .list, .search], .strategizing: [.exists, .search], .craft: [.show, .list, .search], .test: [.search, .verify],
        ])
        for moment in HFMoment.allCases {
            XCTAssertEqual(HFRun.chosen(for: HFRequest(moment: moment)), HFRun.unnamed(in: moment).first { $0 != .search && $0 != HFRun.shownUnnamed })
            XCTAssertEqual(HFRun.chosen(for: HFRequest(query: "gull", moment: moment)), .search)
            XCTAssertEqual(HFRun.chosen(for: HFRequest(query: "  ", moment: moment)), HFRun.chosen(searching: false, in: moment), "blank words search nothing")
            XCTAssertTrue(HFRun.unnamed(in: moment).allSatisfy { !$0.acts }, "a call that names nothing only looks")
        }
    }

    func testEachTableAgreesWithItself() {
        for action in HFAction.allCases {
            XCTAssertTrue(Set(action.required).isSubset(of: action.reads), "\(action): a field it cannot do without is one it reads")
            XCTAssertTrue(Set(action.gives).isDisjoint(with: action.mayGive), "\(action): a key is given always or sometimes, once")
            XCTAssertEqual(action.mayGive.last, .phase, "\(action): the phase whenever the host says it")
            if !action.acts { XCTAssertEqual(action.makes, [], "\(action) only looks, and makes nothing") }
        }
        XCTAssertEqual(Set(HFAction.allCases.flatMap { $0.gives + $0.mayGive }), Set(HFAnswerKey.allCases), "every key is some action's")
        XCTAssertEqual(Set(HFAction.allCases.flatMap(\.makes)), Set(HFMade.Kind.allCases), "every kind is some action's")
    }

    /// A field an action requires is one whose absence its own refusal names, before it asks the hub for anything.
    func testARequiredFieldIsOneItsRefusalNames() async throws {
        let requests: [HFAction: HFRequest] = [
            .search: HFRequest(action: .search, moment: .craft),
            .upload: HFRequest(action: .upload, repo: "tidewater/kelp", moment: .craft),
            .download: HFRequest(action: .download, into: "gull", revision: String(repeating: "a", count: 40), moment: .craft),
            .mirror: HFRequest(action: .mirror, revision: String(repeating: "a", count: 40), moment: .craft),
            .visibility: HFRequest(action: .visibility, repo: "tidewater/harbor-lights", ask: "make it public", moment: .craft),
            .rename: HFRequest(action: .rename, repo: "tidewater/harbor-lights", ask: "rename it", moment: .craft),
        ]
        XCTAssertEqual(Set(requests.keys), Set(HFAction.allCases.filter { !$0.required.isEmpty }))
        for (action, request) in requests {
            let world = World()
            let error = await refusal(try await world.run.perform(request))
            XCTAssertEqual(error.kind, .call, action.rawValue)
            for field in action.required {
                XCTAssertTrue(error.description.hasPrefix("`\(action.rawValue)` needs") && error.description.contains("`\(field.rawValue)`"), "\(action): \(error.description)")
            }
            XCTAssertFalse(world.hub.commands.contains { $0.tool == .python }, "\(action): refused before the hub is read")
        }
    }

    /// A field an action does not read changes nothing it does: given every one of them, made up, a call types the same
    /// commands and answers the same outcome as without them.
    func testAFieldAnActionDoesNotReadChangesNothing() async throws {
        let scenarios: [(HFAction, (World) throws -> HFRequest)] = [
            (.whoami, { _ in HFRequest(action: .whoami) }),
            (.show, { _ in HFRequest(action: .show, repo: "tidewater/sandpiper-mini") }),
            (.exists, { _ in HFRequest(action: .exists, repo: "tidewater/kelp") }),
            (.list, { _ in HFRequest(action: .list, owner: "tidewater") }),
            (.search, { _ in HFRequest(action: .search, query: "gull") }),
            (.verify, { world in HFRequest(action: .verify, repo: "tidewater/sandpiper-mini", path: modelFolder(world.scratch).path) }),
            (.setup, { _ in HFRequest(action: .setup) }),
            (.login, { _ in HFRequest(action: .login) }),
            (.create, { _ in HFRequest(action: .create, repo: "tidewater/kelp") }),
            (.download, { world in HFRequest(action: .download, repo: "openshore/Gull_Small", into: world.scratch.url("gull").path,
                                             revision: try XCTUnwrap(world.hub.repo("openshore/Gull_Small")?.head.sha)) }),
            (.upload, { world in HFRequest(action: .upload, repo: "tidewater/kelp", path: modelFolder(world.scratch, "kelp").path, message: "First weights") }),
            (.card, { world in HFRequest(action: .card, repo: "tidewater/sandpiper-mini",
                                         path: world.scratch.write("sandpiper-mini/README.md", "# sandpiper-mini\n\nFor short answers.\n").path, message: "Say what it is for") }),
            (.mirror, { world in HFRequest(action: .mirror, revision: try XCTUnwrap(world.hub.repo("openshore/Gull_Small")?.head.sha), source: "openshore/Gull_Small") }),
            (.visibility, { _ in HFRequest(action: .visibility, repo: "tidewater/harbor-lights", visibility: .public, ask: "harbor-lights is ready: make it public.") }),
            (.rename, { _ in HFRequest(action: .rename, repo: "tidewater/sandpiper-mini", to: "sandpiper-small", ask: "rename tidewater/sandpiper-mini to sandpiper-small") }),
            (.delete, { _ in HFRequest(action: .delete, repo: "tidewater/harbor-lights", ask: "delete tidewater/harbor-lights") }),
        ]
        XCTAssertEqual(scenarios.map(\.0), HFAction.allCases)
        for (action, made) in scenarios {
            let plain = World(), junked = World()
            var request = try made(plain)
            request.moment = .craft
            var junk = try made(junked)
            junk.moment = .craft
            for field in HFField.allCases where !action.reads.contains(field) { Self.junk(field, in: &junk) }
            let one = Self.said(try await plain.run.perform(request), plain)
            let other = Self.said(try await junked.run.perform(junk), junked)
            let differs = zip(one, other).first { $0 != $1 } ?? (one.count == other.count ? nil : ("\(one.count) lines", "\(other.count) lines"))
            XCTAssertNil(differs.map { "\($0)\n  became\n\($1)" }, "\(action) answers or types something else when given fields it does not read")
        }
    }

    func testWhatAnOutcomeBreaksIsSaid() {
        var outcome = HFOutcome(action: .whoami, moment: .sourcing)
        outcome.user = "mara"
        outcome.repo = "tidewater/kelp"
        outcome.paths = ["/support/routes.json"]
        outcome.made = [HFMade(kind: .repo, name: "tidewater/kelp", state: .written)]
        XCTAssertEqual(HeldRun.unkept(outcome, asked: HFRequest(action: .show, moment: .sourcing)), [
            "`whoami` gives `orgs`, and the outcome fills none", "`repo` is not a key `whoami` gives",
            "`whoami` made or expected a `repo`, which it does not make", "`whoami` only looks, and wrote /support/routes.json",
            "`whoami` only looks, and written tidewater/kelp", "the call asked for `show`, and the outcome is `whoami`",
        ])
        XCTAssertEqual(HeldRun.unkept(HFOutcome(action: .setup, moment: .test), asked: HFRequest(moment: .test)), [
            "`setup` gives `version`, and the outcome fills none", "a call that names no action, made in test, answered `setup`",
        ])
    }

    /// Sets `field` to a value no scenario reads: another owner's repository, a type and a visibility no call asks
    /// for, a place that is not there.
    static func junk(_ field: HFField, in request: inout HFRequest) {
        switch field {
        case .repo: request.repo = "openshore/no-such-gull"
        case .owner: request.owner = "quill-press"
        case .name: request.name = "no-such-gull"
        case .type: request.type = .space
        case .visibility: request.visibility = .public
        case .path: request.path = "/nowhere/at/all"
        case .into: request.into = "/nowhere/else"
        case .revision: request.revision = String(repeating: "0", count: 40)
        case .message: request.message = "A message nothing reads"
        case .files: request.files = ["*.nothing"]
        case .source: request.source = "openshore/gull-pickle"
        case .query: request.query = "nothing"
        case .to: request.to = "nothing-else"
        }
    }

    /// The outcome and every command the hub was given, a line for each part, with the world's own folder (as it is
    /// and as JSON escapes it) and a mirror's passing folder written the same in every world.
    static func said(_ outcome: HFOutcome, _ world: World) -> [String] {
        let commands = world.hub.commands.map { command in
            "\(command.tool) \(command.arguments) \(command.input.map { String(decoding: $0, as: UTF8.self) } ?? "") \(command.directory ?? "") \(command.seconds)"
        }
        let root = world.scratch.root.path
        let text = ([String(describing: outcome)] + commands).joined(separator: "\n").replacingOccurrences(of: root, with: "<scratch>")
            .replacingOccurrences(of: root.replacingOccurrences(of: "/", with: "\\/"), with: "<scratch>")
        return text.replacingOccurrences(of: #"hf-mirror-[0-9A-F-]{36}"#, with: "hf-mirror-<copy>", options: .regularExpression)
            .replacingOccurrences(of: ", ", with: ",\n").split(separator: "\n").map(String.init)
    }
}

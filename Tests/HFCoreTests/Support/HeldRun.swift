import Foundation
import XCTest
@testable import HFCore

/// The run a test calls, with every outcome held to what its action declares (`HFAction+Declared`): the keys it fills
/// against those it gives and may give, the kinds it made and expected against those it makes, a look writing nothing,
/// and the action against the one the call named or, for a call that named none, its phase's (`HFRun.unnamed(in:)`).
/// So every call of every core test is also a test of the declaration the agent makes from those tables.
struct HeldRun {
    var run: HFRun

    var routes: Routes { run.routes }
    var listed: Int {
        get { run.listed }
        set { run.listed = newValue }
    }

    func perform(_ request: HFRequest, progress: @Sendable (String) -> Void = { _ in }, file: StaticString = #filePath,
                 line: UInt = #line) async throws -> HFOutcome {
        let outcome = try await run.perform(request, progress: progress)
        XCTAssertEqual(Self.unkept(outcome, asked: request), [], "\(outcome.action.rawValue) breaks what it declares", file: file, line: line)
        return outcome
    }

    /// Every way `outcome`, answered to `request`, breaks what its action declares, one sentence each.
    static func unkept(_ outcome: HFOutcome, asked request: HFRequest) -> [String] {
        let action = outcome.action
        let filled = HFAnswerKey.filled(in: outcome)
        var unkept = action.gives.filter { !filled.contains($0) }.map { "`\(action.rawValue)` gives `\($0.rawValue)`, and the outcome fills none" }
        unkept += filled.filter { !(action.gives + action.mayGive).contains($0) }.map { "`\($0.rawValue)` is not a key `\(action.rawValue)` gives" }
        let kinds = outcome.made.map(\.kind) + outcome.expected.map(\.kind)
        unkept += kinds.filter { !action.makes.contains($0) }.map { "`\(action.rawValue)` made or expected a `\($0.rawValue)`, which it does not make" }
        if !action.acts {
            unkept += outcome.paths.map { "`\(action.rawValue)` only looks, and wrote \($0)" }
            unkept += outcome.made.filter { $0.state != .unchanged }.map { "`\(action.rawValue)` only looks, and \($0.state.rawValue) \($0.name)" }
        }
        if let named = request.action, named != action {
            unkept.append("the call asked for `\(named.rawValue)`, and the outcome is `\(action.rawValue)`")
        }
        if request.action == nil, let moment = request.moment, !HFRun.unnamed(in: moment).contains(action) {
            unkept.append("a call that names no action, made in \(moment.rawValue), answered `\(action.rawValue)`")
        }
        return unkept
    }
}

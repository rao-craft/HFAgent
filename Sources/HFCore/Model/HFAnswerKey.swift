import Foundation

/// One key an answer carries of its own, beside the answer standard's: what a call found or did, by the name the answer
/// writes it under.
///
/// PIN: AN OUTCOME FILLS ITS ACTION'S KEYS (2026-12-06). Each action says which of these every outcome of it fills and
/// which only some do (`HFAction.gives`, `mayGive`); the agent declares that, and a host holds every answer to it.
/// `isFilled(in:)` is how an outcome is read against it.
public enum HFAnswerKey: String, CaseIterable, Sendable, Hashable {
    case phase, user, orgs, owner, repo, type, visibility, commit, url, exists, route, naming, record, files, leftOut, onlyOnHub, whole,
         repos, storage, source, into, version, access

    /// Whether `outcome` fills this key: an answer writes a key only when its value is there.
    public func isFilled(in outcome: HFOutcome) -> Bool {
        switch self {
        case .phase: return outcome.moment != nil
        case .user: return outcome.user != nil
        case .orgs: return outcome.orgs != nil
        case .owner: return outcome.owner != nil
        case .repo: return outcome.repo != nil
        case .type: return outcome.type != nil
        case .visibility: return outcome.visibility != nil
        case .commit: return outcome.commit != nil
        case .url: return outcome.url != nil
        case .exists: return outcome.exists != nil
        case .route: return outcome.route != nil
        case .naming: return outcome.naming != nil
        case .record: return outcome.record != nil
        case .files: return outcome.files != nil
        case .leftOut: return outcome.leftOut != nil
        case .onlyOnHub: return outcome.onlyOnHub != nil
        case .whole: return outcome.whole != nil
        case .repos: return outcome.repos != nil
        case .storage: return outcome.storage != nil
        case .source: return outcome.source != nil
        case .into: return outcome.into != nil
        case .version: return outcome.version != nil
        case .access: return outcome.access != nil
        }
    }

    /// The keys `outcome` fills, in their order.
    public static func filled(in outcome: HFOutcome) -> [HFAnswerKey] { allCases.filter { $0.isFilled(in: outcome) } }
}

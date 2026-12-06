import Foundation

/// What each action reads, cannot do without, makes and answers, as its run does it: the tables the agent declares its
/// actions from.
///
/// PIN: READ OFF THE RUN, HELD BY ITS TESTS (2026-12-06). `reads` is the fields the action's function and `resolve` read;
/// `required` the fields whose absence its own refusal names whatever the folder holds; `gives` the keys it fills on every
/// path that answers, `mayGive` those it fills on some (from an optional, as a route is, or on one branch); `makes` the
/// kinds of its `made` and `expected`. The core's tests run every call through `HeldRun`, which holds each outcome to
/// these, and `DeclaredTests` holds `reads` and `required` to the run.
/// PIN: A FIELD ONE CALL NEEDS IS NOT REQUIRED (2026-12-06). `revision` is not required by `download` or `mirror`: the run
/// refuses a call without it with the commit to pin, which a refusal of the field alone would not say. `path` is not
/// required by `verify` or `card` (the host's folder stands in), nor `repo` by the three worded actions (`owner` and
/// `name` stand in).
extension HFAction {
    /// The fields a call for it reads.
    public var reads: [HFField] {
        switch self {
        case .whoami, .setup, .login: return []
        case .show: return [.repo, .owner, .name, .type, .path, .revision]
        case .exists: return [.repo, .owner, .name, .type, .path, .revision, .source]
        case .list: return [.repo, .owner, .name, .type, .path]
        case .search: return [.owner, .type, .query]
        case .verify: return [.repo, .owner, .name, .type, .path, .revision, .files]
        case .create: return [.repo, .owner, .name, .type, .visibility, .path]
        case .download: return [.repo, .owner, .name, .type, .into, .revision, .files]
        case .upload: return [.repo, .owner, .name, .type, .visibility, .path, .message, .files]
        case .card: return [.repo, .owner, .name, .type, .path, .message]
        case .mirror: return [.repo, .owner, .name, .type, .visibility, .revision, .message, .source]
        case .visibility: return [.repo, .owner, .name, .type, .visibility]
        case .rename: return [.repo, .owner, .name, .type, .to]
        case .delete: return [.repo, .owner, .name, .type, .path]
        }
    }

    /// The fields a call for it cannot do without, wherever it is made.
    public var required: [HFField] {
        switch self {
        case .search: return [.query]
        case .upload: return [.path]
        case .download: return [.repo]
        case .mirror: return [.source]
        case .visibility: return [.visibility]
        case .rename: return [.to]
        case .whoami, .show, .exists, .list, .verify, .setup, .login, .create, .card, .delete: return []
        }
    }

    /// The keys of its own every answer of it fills.
    public var gives: [HFAnswerKey] {
        switch self {
        case .whoami: return [.user, .orgs]
        case .show: return [.owner, .repo, .type, .url, .exists]
        case .exists: return [.type]
        case .list, .search: return [.type, .repos]
        case .verify: return [.owner, .repo, .type, .url, .exists, .leftOut, .whole]
        case .setup: return [.version]
        case .login: return []
        case .create, .visibility, .rename: return [.user, .owner, .repo, .type, .visibility, .commit, .url, .exists]
        case .download: return [.user, .owner, .repo, .type, .visibility, .commit, .url, .exists, .files, .whole, .into]
        case .upload: return [.user, .owner, .repo, .type, .visibility, .commit, .url, .exists, .files, .leftOut, .whole]
        case .card: return [.user, .owner, .repo, .type, .visibility, .commit, .url, .exists, .files, .whole]
        case .mirror: return [.user, .owner, .repo, .type, .visibility, .commit, .url, .exists, .naming, .files, .whole, .source]
        case .delete: return [.user, .owner, .repo, .type, .exists]
        }
    }

    /// The keys of its own an answer of it fills only for some calls; the phase whenever the host says it.
    public var mayGive: [HFAnswerKey] {
        let more: [HFAnswerKey]
        switch self {
        case .show: more = [.visibility, .commit, .route, .record, .repos]
        case .exists: more = [.user, .orgs, .owner, .repo, .visibility, .commit, .url, .exists, .route, .naming, .storage, .source]
        case .list: more = [.user, .orgs, .owner, .route, .storage]
        case .verify: more = [.visibility, .commit, .route, .files, .onlyOnHub]
        case .login: more = [.user, .orgs, .access]
        case .create, .upload, .card, .mirror: more = [.route]
        case .whoami, .search, .setup, .download, .visibility, .rename, .delete: more = []
        }
        return more + [.phase]
    }

    /// The kinds a call for it makes, and so the kinds its `made` and `expected` name; none for one that only looks.
    public var makes: [HFMade.Kind] {
        switch self {
        case .whoami, .show, .exists, .list, .search, .verify, .login: return []
        case .setup: return [.cli]
        case .create, .upload, .mirror, .visibility, .rename, .delete: return [.repo]
        case .download: return [.download, .file]
        case .card: return [.file]
        }
    }
}

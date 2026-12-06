import Foundation

/// One call, done: the action it names, or the one its phase chooses, against the hub through `Hub`.
///
/// PIN: A CALL MADE WHERE NOTHING MAY CHANGE ONLY LOOKS. In sourcing and strategizing an action that changes the hub
/// or this Mac is refused before any command runs, and the refusal names the plan step that would do it.
/// PIN: AN ACT IS ANSWERED FROM THE HUB, NOT FROM THE COMMAND. Every write is read back (the record, each file's size
/// and hash, the visibility from outside) before the answer says it was made; a write that does not read back is a
/// refusal, never an answer with a caveat.
public struct HFRun: Sendable {
    public let hub: Hub
    public let routes: Routes
    /// The clock, for a kept route's date.
    public var now: @Sendable () -> Date = { Date() }
    /// Where a mirror's copy passes through.
    public var temporary: URL = FileManager.default.temporaryDirectory
    /// How many files an answer lists before it says how many more there are.
    public var listed = 100

    public init(runner: any HFRunning, support: URL?, limits: HFLimits = .standard) {
        hub = Hub(runner: runner, limits: limits)
        routes = Routes(support: support)
    }

    /// The action a call with none does: a search when it gives words to search for, otherwise its phase's work.
    public static func chosen(for request: HFRequest) -> HFAction {
        chosen(searching: !(request.query ?? "").trimmingCharacters(in: .whitespaces).isEmpty, in: request.moment)
    }

    /// The action a call with none does in `moment`: a search when it gives words, otherwise the phase's look.
    public static func chosen(searching: Bool, in moment: HFMoment?) -> HFAction {
        if searching { return .search }
        switch moment {
        case .strategizing: return .exists
        case .test: return .verify
        case .sourcing, .craft, nil: return .show
        }
    }

    /// What a `show` the phase chose answers as when nothing names a repository: a list of what the person's
    /// namespaces hold.
    public static let shownUnnamed = HFAction.list

    /// Every action a call that names none may answer in `moment`, in their order: the phase's look, a search for a call
    /// with words, and the list a `show` answers when nothing names a repository. The phases the agent declares each
    /// action the default in.
    public static func unnamed(in moment: HFMoment) -> [HFAction] {
        let looks = [false, true].map { Self.chosen(searching: $0, in: moment) }
        return HFAction.allCases.filter { looks.contains($0) || ($0 == shownUnnamed && looks.contains(.show)) }
    }

    public func perform(_ request: HFRequest, progress: @Sendable (String) -> Void = { _ in }) async throws -> HFOutcome {
        let action = request.action ?? Self.chosen(for: request)
        if action.acts, let moment = request.moment, !moment.changes { throw Self.quiet(action, request, moment) }
        // Whether the phase chose: its look says more than the same action asked for by name.
        let chose = request.action == nil
        var outcome: HFOutcome
        do {
            outcome = try await perform(action, request, chose: chose, progress: progress)
        } catch let error as HFError where error == .notSignedIn && request.token != nil {
            throw HFError.notSignedInHeld
        }
        outcome.moment = request.moment
        return trimmed(outcome)
    }

    private func perform(_ action: HFAction, _ request: HFRequest, chose: Bool, progress: @Sendable (String) -> Void) async throws -> HFOutcome {
        let outcome: HFOutcome
        switch action {
        case .whoami: outcome = try await whoami()
        case .show: outcome = try await show(request, published: chose)
        case .exists: outcome = try await exists(request, planning: chose && request.moment == .strategizing)
        case .list: outcome = try await list(request)
        case .search: outcome = try await search(request)
        case .verify: outcome = try await verify(request, progress: progress)
        case .setup: outcome = try await setup(progress: progress)
        case .login: outcome = try await login(request, progress: progress)
        case .create: outcome = try await create(request)
        case .download: outcome = try await download(request, progress: progress)
        case .upload: outcome = try await upload(request, progress: progress)
        case .card: outcome = try await card(request)
        case .mirror: outcome = try await mirror(request, progress: progress)
        case .visibility: outcome = try await visibility(request)
        case .rename: outcome = try await rename(request)
        case .delete: outcome = try await delete(request)
        }
        return outcome
    }

    /// The refusal of an acting call made where nothing may change: what it would change, and the plan step to write.
    static func quiet(_ action: HFAction, _ request: HFRequest, _ moment: HFMoment) -> HFError {
        let repo = request.repo ?? [request.owner, request.name].compactMap { $0 }.joined(separator: "/")
        let named = repo.isEmpty ? "the repository the route names" : repo
        let step: String
        switch action {
        case .setup: step = "Install the Hugging Face CLI (`hf`) on this Mac and read back its version"
        case .login: step = "Sign the Hugging Face CLI in on this Mac with the token the person enters as HF_TOKEN"
        case .create: step = "Create the \((request.visibility ?? .private).rawValue) \((request.type ?? .model).rawValue) repository \(named) on Hugging Face"
        case .upload: step = "Upload \(request.path ?? "the folder") to \(named) on Hugging Face and read it back by hash"
        case .download: step = "Download \(named) at its pinned commit into \(request.into ?? "a folder of the project")"
        case .card: step = "Commit the card (README.md) of \(named) on Hugging Face"
        case .mirror: step = "Mirror \(request.source ?? "the source") at its pinned commit into \(request.owner ?? "the owner's namespace") on Hugging Face"
        case .visibility: step = "Make \(named) \((request.visibility ?? .private).rawValue) on Hugging Face, as the person asked"
        case .rename: step = "Rename \(named) to \(request.to ?? "its new name") on Hugging Face, as the person asked"
        default: step = "Delete \(named) on Hugging Face, as the person asked"
        }
        let looks = moment == .strategizing ? "the route (the owner, the name, whether it is taken, what the owner's private repositories hold)" : "what the hub holds for this folder or `repo`"
        let place = action == .download || action.readies ? "this Mac" : "the hub"
        return .call("`\(action.rawValue)` changes \(place), and \(moment.said) a call only looks. Write it as a step of the plan (\"\(step)\") and call `\(action.rawValue)` when that step is worked. A call with no `action` looks now: \(looks).")
    }

    // MARK: What an answer carries

    func stamp() -> String { ISO8601DateFormatter().string(from: now()) }

    /// Fills what every answer about one repository says.
    func fill(_ outcome: inout HFOutcome, _ repo: RepoID, _ record: RepoRecord?) {
        outcome.owner = repo.owner
        outcome.repo = repo.id
        outcome.type = repo.type
        outcome.url = repo.url
        if let record {
            outcome.exists = true
            outcome.visibility = record.visibility
            outcome.commit = record.commit
        }
    }

    /// Keeps the route and closes the answer's `made` over it.
    ///
    /// The answer standard lists a written thing by a file on this Mac, and a repository on the hub is none. What an
    /// acting call does write here is its route, so a thing made on the hub is listed by the routes file: the one
    /// local file that says the call happened.
    func finish(_ outcome: inout HFOutcome, keep route: Route?, also kept: String? = nil) throws {
        var file = kept
        if let route, let written = try routes.keep(route) { file = written }
        if let file, !outcome.paths.contains(file) { outcome.paths.append(file) }
        var unlisted = 0
        outcome.made = outcome.made.compactMap { made in
            guard made.path == nil, made.state == .written || made.state == .rewritten else { return made }
            guard let file else { unlisted += 1; return nil }
            var made = made
            made.path = file
            return made
        }
        if unlisted > 0 {
            outcome.problems.append(HFProblem(kind: "unlisted", text: "The host offered no support folder, so no route was kept and \(unlisted) thing(s) this call made on the hub are not in `made`, which lists a written thing by a file on this Mac. They are in `repo`, `commit` and `files`."))
        }
    }

    func route(_ repo: RepoID, folder: URL?, commit: String?) -> Route {
        Route(folder: folder?.path, owner: repo.owner, repo: repo.id, type: repo.type, commit: commit, at: stamp())
    }

    /// An answer short enough to read: the files that need attention first, then the rest up to the limit.
    func trimmed(_ outcome: HFOutcome) -> HFOutcome {
        var outcome = outcome
        var said: [String] = []
        if let files = outcome.files, files.count > listed {
            let wrong = files.filter { $0.state == .differs } + files.filter { $0.state == .missing }
            let right = files.filter { $0.state != .differs && $0.state != .missing }
            outcome.files = Array((wrong + right).prefix(listed))
            said.append("`files` lists \(listed) of \(files.count), the ones that differ or are missing first")
        }
        if var record = outcome.record, record.files.count > listed {
            let all = record.files.count
            record.files = Array(record.files.prefix(listed))
            outcome.record = record
            said.append("`record.files` lists \(listed) of \(all)")
        }
        let files = outcome.made.filter { $0.kind == .file }
        if files.count > listed {
            let kept = Set(files.prefix(listed).map(\.name))
            outcome.made = outcome.made.filter { $0.kind != .file || kept.contains($0.name) }
            let local = Set(outcome.made.compactMap(\.path))
            outcome.paths = outcome.paths.filter { local.contains($0) }
            said.append("`made` lists \(listed) of \(files.count) files")
        }
        if !said.isEmpty {
            outcome.problems.append(HFProblem(kind: "trim", text: said.joined(separator: "; ") + ". Call `verify` with `files` to see the others."))
        }
        return outcome
    }

    // MARK: Refusals several actions share

    func notThere(_ repo: RepoID) -> HFError {
        .call("\(repo.id) is not on the hub as a \(repo.type.rawValue), or this login may not read it. Check the name (`list` shows an owner's repositories) and the `type`, then call again.")
    }

    /// Runs a write, and reads the hub's refusal of it for a full private storage: then the answer is what holds the room.
    func writing(to owner: String, _ work: () async throws -> Void) async throws {
        do { try await work() } catch let error as HFError where HubParse.isStorageLimit(error.description) {
            throw await storageFull(owner)
        }
    }

    /// `reach`: the owner's private storage is full. Lists what is in it, largest first, so the person can make room.
    func storageFull(_ owner: String) async -> HFError {
        var lines: [RepoLine] = []
        for type in HFRepoType.allCases {
            lines += ((try? await hub.list(type: type, author: owner, limit: 100, sizes: true)) ?? []).filter { $0.visibility == .private }
        }
        let largest = lines.sorted { ($0.bytes ?? 0) > ($1.bytes ?? 0) }
        let listed = largest.prefix(12).map { "\($0.id) (\(Sizes.said($0.bytes ?? 0)))" }.joined(separator: ", ")
        let total = Sizes.said(largest.reduce(0) { $0 + ($1.bytes ?? 0) })
        let held = largest.isEmpty ? "Its private repositories could not be listed just now" : "It holds \(total) in \(largest.count) private repositories, largest first: \(listed)"
        return .reach("The hub refused the write: \(owner)'s private storage is full. \(held). The person makes room (deletes one, makes one public, or raises the plan at https://huggingface.co/settings/billing), then call again: nothing here deletes to make room.")
    }
}

//  WHAT: Hugging Face for a request, as a Granite agent package. A call names an action and its fields, or names none
//        and gets what the phase it is made in needs. It looks (who is signed in, a repository's record with every
//        file's size and hash, an owner's repositories, a search, a folder checked against the hub) and acts (create,
//        download, upload, a card, a mirror; a visibility change, a rename and a delete only on the person's own
//        words), and every act is answered from the hub, read back, never from the command's own word.
//  IN:   Input: the action, the repository (or an owner and a name), its type and visibility, the local path, where a
//        download lands, the pinned commit, a commit message, which files, a mirror's source, a search's words, a
//        rename's new name. Beside it, from the host: its folder, the person's ask, the phase, the agent's own folder,
//        and the `HF_TOKEN` it holds for the agent.
//  OUT:  HFResult: `made`, `expected`, `problems` and `interactions` by the answer standard, `action` (the one it did),
//        and the owner, repository, visibility, commit, files with sizes and hashes, what was left out, the route, the
//        record, the CLI's version: of those, the keys its action declares it gives (`actions`).
//  PIN:  THE LOGIN IS THE CLI'S, AND A TOKEN IS THE HOST'S. The agent runs the `hf` found on the PATH with the
//        environment it was started in, and never sets `HF_HOME`, `HF_TOKEN` or `HF_ENDPOINT`. No field takes a token:
//        the person enters one into the host as `HF_TOKEN` (`secrets`), the host hands it to a call
//        (`context.host.secret`), and `login` alone passes it on, inside the snippet's standard input, to the library's
//        own login; no argument, answer, note or refusal holds it. Nobody signed in is a refusal that says to call
//        `login`; with no token held, `login` answers a `secret` interaction that asks the person for one.
//  PIN:  IT SETS UP ITS OWN CLI. `setup` runs `pip install -U huggingface_hub` by the Python the CLI runs under (else
//        the `python3` on the PATH) and reads back the `hf` on the PATH, its version and its library; the `device`
//        refusals say to call it. Both `setup` and `login` change this Mac, so they wait for the work as every act does.
//  PIN:  AVAILABLE IN EVERY PHASE, AND IT READS WHICH. In sourcing and strategizing every call only looks: an acting
//        action is refused there, and the refusal names the plan step that would do it. Called with no phase, it does
//        as asked.
//  PIN:  THREE ACTIONS NEED THE PERSON'S OWN WORDS. `visibility`, `rename` and `delete` read the host's `ask`, the
//        person's message as they wrote it: a model cannot fill it, so it cannot decide them on its own. A delete's
//        words single the repository out among the owner's repositories the folder names (its link, its card, where
//        it went before) when it names the one called, else among all of the owner's: the folder narrows what loose
//        words mean ("the 8-bit one") and never chooses. So does an
//        upload that would write over files of a repository that was there before the call, unless the repository is
//        the folder's own (its git remote, its card, where the folder went before): a name found taken is not taken
//        by an upload, as `create` and `mirror` would not take it.
//  PIN:  CONVERSION IS NOT ITS WORK. It moves files and checks them, byte for byte. It never converts, quantizes or
//        edits what it moves.

import Foundation
import GraniteAgents
import HFCore

public struct HFAgent: GraniteAgentPackage {
    public struct Input: Codable, Sendable {
        /// What to do; left out, the phase of the turn chooses.
        public var action: HFAction?
        /// The repository: `owner/name`, a huggingface.co link, or a bare name the routing finds an owner for.
        public var repo: String?
        /// The user or organization to publish under, when the person named one.
        public var owner: String?
        /// A repository's name without its owner.
        public var name: String?
        /// model, dataset or space: model when left out.
        public var type: HFRepoType?
        /// private or public: private when left out.
        public var visibility: HFVisibility?
        /// The local file or folder an upload sends, a card is read from, a check reads.
        public var path: String?
        /// The folder a download lands in.
        public var into: String?
        /// A full commit id: the pin of a download and a mirror.
        public var revision: String?
        /// The commit message of an upload or a card.
        public var message: String?
        /// Which files, by name or pattern.
        public var files: [String]?
        /// The repository a mirror copies.
        public var source: String?
        /// What a search looks for.
        public var query: String?
        /// A rename's new name.
        public var to: String?

        public init(action: HFAction? = nil, repo: String? = nil, owner: String? = nil, name: String? = nil, type: HFRepoType? = nil,
                    visibility: HFVisibility? = nil, path: String? = nil, into: String? = nil, revision: String? = nil, message: String? = nil,
                    files: [String]? = nil, source: String? = nil, query: String? = nil, to: String? = nil) {
            self.action = action; self.repo = repo; self.owner = owner; self.name = name; self.type = type; self.visibility = visibility
            self.path = path; self.into = into; self.revision = revision; self.message = message; self.files = files; self.source = source
            self.query = query; self.to = to
        }
    }

    public typealias Event = HFFrame
    public typealias Output = HFResult
    public typealias Compute = Void

    public static let word = "hf"
    public static let summary = "works with Hugging Face through the `hf` CLI under the person's own login, in any phase: it reads a repository's record with every file's size and hash, finds which owner a publish goes to, and creates, downloads, uploads, writes a model card (the README the hub holds) or mirrors, each read back from the hub by hash; it changes visibility, renames or deletes only on the person's own words; it installs the CLI and signs it in with a token the person enters into the host, never into the conversation."
    public static let fields = [
        "action": "what to do: `whoami`, `show`, `exists`, `list`, `search`, `verify` only look; `setup` installs or updates the `hf` CLI and `login` signs it in, on this Mac; `create`, `download`, `upload`, `card`, `mirror` change the hub or this Mac; `visibility`, `rename`, `delete` run only when the person's own message asks; left out, the phase of the turn chooses (the record, the route, or the check of what is on disk)",
        "repo": "the repository, as `owner/name` or a huggingface.co link; a bare name gets its owner from the routing; left out, the folder's own link or kept route is used",
        "owner": "the user or organization to publish under, only when the person named one; left out, the routing decides and a refusal lists the candidates when it cannot",
        "name": "a repository's name without its owner, for `create`, `upload` and `mirror` when `repo` is not given",
        "type": "`model`, `dataset` or `space`; `model` when left out",
        "visibility": "`private` or `public`: a new repository is private when this is left out; for the `visibility` action, what the person asked for",
        "path": "the local file or folder: what `upload` sends, where `card` finds README.md, what `verify` checks; relative to the project folder or absolute",
        "into": "the folder a `download` lands in; left out, a folder named after the repository in the project folder",
        "revision": "a full 40-character commit id: the pin `download` and `mirror` need (`show` answers the head commit to pin); for `show` and `verify`, the commit to read",
        "message": "the commit message of an `upload` or a `card`, one line saying what changed",
        "files": "which files, by name or shell pattern (`*.safetensors`, `tokenizer*`); left out, all of them",
        "source": "the repository a `mirror` copies, as `owner/name` or a link; with no `action` while a plan is written, the answer says whether it may be mirrored",
        "query": "the words a `search` looks for; a call with `query` and no `action` searches",
        "to": "a `rename`'s new name, or `owner/name` to move it to another namespace of the person's",
    ]
    public static let guide = """
        Tag hf for Hugging Face: to see who is signed in, read a repository's record, check a folder against the \
        hub, and create, download, upload, write a card or mirror. It runs the `hf` command on this Mac's PATH under \
        the person's own login. Never pass a token, and never ask the person to paste one into the conversation. \
        When `hf` is missing or too old (a `device` refusal), call `setup`: it installs or updates it with pip and \
        reads back its version. When nobody is signed in (a `reach` refusal), call `login`: with no token held it \
        answers by asking the person to enter `HF_TOKEN` into the host, by name (made at \
        https://huggingface.co/settings/tokens, with the write scope); once they have, call `login` again and it \
        signs the CLI in with it and reads back who is signed in. The person may also run `hf auth login` in a \
        terminal. \
        It is available in every phase, and a call is answered for the phase it is made in. A call with no `action` \
        does that phase's work: while the turn gathers what it stands on, what the hub holds for this folder or \
        `repo` (the record, its license and gating, every file with its size and hash, what the owner has \
        published); while a plan is written, the route (the owner, the name the owner's other repositories would \
        give it, whether that name is taken, what the owner's private repositories hold, and with `source` whether it \
        may be mirrored); while the work is done, the record again; while it is checked, whether the hub holds what \
        is on disk, every file's size and SHA-256. \
        While a turn gathers and plans, every call only looks: an acting action is refused there, and the refusal \
        gives the plan step to write; `setup` and `login` change this Mac, so they wait for the work too. \
        Looks, in any phase: `whoami`, `show` (`{"action": "show", "repo": "tidewater/sandpiper-mini"}`), `exists`, \
        `list` (an owner's repositories with visibility and size), `search` (`query`), `verify` (`path` against \
        `repo`). \
        Acts: `create` makes a repository private unless `visibility` says `public`, and is refused when the name is \
        taken; \
        `upload` sends `path` (a file or a folder; `files` narrows it) into `repo`, creates a missing repository \
        private first, leaves `._*` and `.DS_Store` out, and answers only after every file's hash on the hub matches \
        the local file; into a repository that was there before the call it writes over a file with other bytes \
        only when the repository is the folder's own (its git remote, its card, where the folder went before) or \
        the person's own message names it, and otherwise is refused with the files it would write over and a free \
        name; \
        `card` commits README.md alone, on the commit it just read, so no other file is written over: a \
        repository's model card is the README the hub holds, so an edit to the folder's copy changes nothing there \
        until `card` sends it; \
        `download` is pinned to a full commit id in `revision` (a branch is refused with the commit it is at: call \
        again with that), and its folder takes the name in `into` only when every file is whole; \
        `mirror` copies `source` at a pinned `revision` into the owner's namespace under the name its siblings would \
        give it, and is refused when the source runs its own code, ships pickle weights or states no license, when \
        the name is taken, or when a hash differs after the copy. \
        `visibility`, `rename` (`to`) and `delete` run only when the person's own message asks for them: the word for \
        it, and for a delete the repository's name, which a loose name ("the 8-bit one") gives when it is a part of \
        no other repository this folder names. Never call them to tidy up. \
        Leave `owner` out unless the person named one: the call's owner, the folder's own link, the routes it keeps \
        and the namespace the person's other repositories use are asked in that order, and when two owners are left \
        the call is refused with both listed. Ask the person then; never guess. \
        Every acting answer says what it `made`, read back from the hub: `owner`, `repo`, `visibility`, `commit`, \
        `files` with sizes and hashes, `leftOut`. \
        A refusal names its fix: `reach` (nobody signed in, the hub did not answer in its time, the owner's private \
        storage is full, with its private repositories by size) is tried again once the reason is gone; `device` (no \
        `hf`, or one too old for a large upload) is fixed by `setup`, else the person's to install; `call` is yours \
        to correct. \
        Conversion is not this agent's: it moves and checks files as they are, and never converts, quantizes or \
        edits weights. Convert first with the tool for that, then upload the result.
        """
    /// Every phase of a host's work. Where nothing may change it only looks: `HFRun` refuses an acting action there.
    public static let phases: [AgentPhase] = [.sourcing, .strategizing, .craft, .test]
    public static let requires: [AgentRequirement] = [.internet]
    /// The one secret it asks for: the token `login` signs the CLI in with.
    public static let secrets = [AgentSecret(name: HFSecret.token.name, why: HFSecret.token.why, url: HFSecret.token.url)]
    /// What a call may ask it to do, each declared from the run's own tables (`HFActions`): a host shows them to its
    /// model, and the runner and the host hold every answer to the action it says it did.
    public static let actions = HFActions.all
    public static let keeps: String? = "its routes: which owner and repository each folder went to, so the next publish goes to the same place without asking; names and commits only, nothing of your login, on this Mac only"
    public static let makes = [
        AgentMake(kind: "repo", what: "a repository on Hugging Face: created, uploaded into, mirrored, made public or private, renamed or deleted",
                  into: [], never: "writes over a repository with `create` or `mirror`; writes over files of a repository that is not the folder's own with `upload`, or changes visibility, renames or deletes, without the person's own words"),
        AgentMake(kind: "file", what: "a file put where the call asked: a card (README.md) committed to a repository, or a file a download wrote on this Mac",
                  into: [], never: "sends `._*` or `.DS_Store`, or converts what it moves"),
        AgentMake(kind: "download", what: "a repository's files at one commit, whole, in a folder of this Mac",
                  into: [], never: "downloads a branch: a download is pinned to a full commit id"),
        AgentMake(kind: "cli", what: "the `hf` command on this Mac, installed or updated by `setup` with pip and read back by its version",
                  into: [], never: "installs anything but huggingface_hub, or runs as another user"),
    ]
    /// A call is the network's time, not the cores': two at once.
    public static let lanes: Int? = 2

    public static func output(from events: [HFFrame]) -> HFResult? { events.compactMap(\.result).last }

    public init() {}

    public func run(_ input: Input, context: Context) -> AsyncThrowingStream<HFFrame, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let host = context.host
                    let run = HFRun(runner: ProcessRunner(), support: host.support.map { URL(fileURLWithPath: $0, isDirectory: true) })
                    let result = try await Self.perform(input, directory: host.directory, ask: host.ask, phase: host.phase,
                                                        token: HFToken(host.secret(HFSecret.token.name)), run: run, note: host.note)
                    continuation.yield(.answered(result))
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// The whole call: the model's fields and what the host knows, read as one request, run, and fitted to what a
    /// host passes on. `token` is the `HF_TOKEN` the host holds, which only `login` reads.
    public static func perform(_ input: Input, directory: String?, ask: String?, phase: AgentPhase? = nil, token: HFToken? = nil, run: HFRun,
                               note: @Sendable (String) -> Void = { _ in }) async throws -> HFResult {
        func said(_ text: String?) -> String? {
            guard let text = text?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
            return text
        }
        let request = HFRequest(action: input.action, repo: said(input.repo), owner: said(input.owner), name: said(input.name), type: input.type,
                                visibility: input.visibility, path: said(input.path), into: said(input.into), revision: said(input.revision),
                                message: said(input.message), files: (input.files ?? []).compactMap(said), source: said(input.source),
                                query: said(input.query), to: said(input.to), directory: directory, ask: ask,
                                moment: phase.flatMap { HFMoment(rawValue: $0.rawValue) }, token: token)
        return HFResult(try await run.perform(request, progress: note)).fitted()
    }
}

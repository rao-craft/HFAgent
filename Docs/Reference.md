# HFAgent reference

How the `hf` agent is found, what a call takes and answers, each action step by step, how an owner is chosen, how
the hub is read back, and how the `hf` command is run. What it is for is in the [README](../README.md); the agent
standard it follows is in [Schema/HF.md](../Schema/HF.md); how it is tested is in [TESTING.md](../TESTING.md). The
machinery is a library of its own, `HFCore` (no Granite), with every process behind one small protocol
(`HFRunning`), so it can be lifted into anything else and tested without a hub.

## How an app finds it

HFAgent is a `GraniteAgentPackage`, and it carries a record in its binary:

```swift
@used @section("__DATA_CONST,__granite")
let hfRecord: GraniteRoster.Record = { GraniteRoster.record(HFAgent.self) }
```

In [Craft](https://github.com/riteshpakala/Craft), add it with `craft agents add <this folder or its address>`,
then say `$hf` in a request, or let the model call it:

```
$hf who am I signed in as?
$hf set up the Hugging Face CLI and sign me in
Upload ./sandpiper-mini to Hugging Face
Mirror openshore/gull-small into tidewater
```

The model writes `{"action": "upload", "path": "sandpiper-mini"}`; the person's own message rides the host's ask.
The call shows on Craft's agent map as `hf-1`, its steps as notes under it (*Hashing 6 files (1.2 GB)*,
*Uploading 2 files (1.1 GB) to tidewater/sandpiper-mini*).

## Where it is available, and what it needs

```swift
public static let phases: [AgentPhase] = [.sourcing, .strategizing, .craft, .test]
public static let requires: [AgentRequirement] = [.internet]
public static let secrets = [AgentSecret(name: "HF_TOKEN", why: "a Hugging Face access token that signs the `hf` CLI in …",
                                         url: "https://huggingface.co/settings/tokens")]
public static let keeps: String? = "its routes: which owner and repository each folder went to, …"
```

- **Every phase.** A host that reads `phases` offers it to its model in all four; one that does not runs it where it
  runs every agent.
- **The internet.** A host that reads `requires` leaves it out of a turn while the machine is offline.
- **One secret, by name.** A host that reads `secrets` shows `HF_TOKEN`, keeps the value the person enters and hands
  it to a call beside its input (`context.host.secret("HF_TOKEN")`), never in it. Only `login` reads it.
- **It reads the moment.** The host says which phase the call was made in (`context.host.phase`, never a field of the
  call). A call with no `action` does that phase's work:

| Called in | What matters then | The answer |
|---|---|---|
| sourcing | What the turn stands on | `show`: the record of `repo`, or of the repository the folder links to or was routed to before: license, gating, remote code, pickle files, every file with its size and hash, and `repos`, what its owner has published. With nothing naming a repository, what the person's own namespaces hold, answered as `list` |
| strategizing | What the plan's steps must say | `exists`: the `route` (the owner and why, or the candidates), `naming` (the name the owner's other repositories would give it), whether that name is taken, `storage` (what the owner's private repositories hold), and with `source` whether it may be mirrored and the commit to pin |
| craft | The step at hand | `show`, as in sourcing |
| test | Whether the hub holds what was made | `verify`: every file of the folder against the hub, by size and hash; `whole` says whether all of them match |
| none (a script, a test) | | `show` |

A call with `query` and no `action` searches, in any phase.

- **Where nothing may change, it only looks.** In sourcing and strategizing an acting action is refused as `call`,
  and the refusal gives the plan step to write (*Upload sandpiper-mini to tidewater/sandpiper-mini on Hugging Face
  and read it back by hash*) and the look that phase can have instead. A look writes nothing, in any phase: no file
  in the host's folder, no route.

## What a call takes

| Field | | |
|---|---|---|
| `action` | optional | one of sixteen (below); left out, the phase chooses |
| `repo` | optional | `owner/name`, a huggingface.co link (`/datasets/…` and `/spaces/…` say the type), or a bare name |
| `owner` | optional | the user or organization, only when the person named one |
| `name` | optional | a repository's name without its owner |
| `type` | optional | `model`, `dataset` or `space`; `model` when left out |
| `visibility` | optional | `private` or `public`; a new repository is private when left out |
| `path` | optional | the local file or folder; relative to the host's folder, or absolute |
| `into` | optional | where a download lands; left out, `<host folder>/<repository name>` |
| `revision` | optional | a full 40-character commit id |
| `message` | optional | the commit message of an upload or a card |
| `files` | optional | names or shell patterns; left out, every file |
| `source` | optional | the repository a mirror copies |
| `query` | optional | a search's words |
| `to` | optional | a rename's new name, or `owner/name` |

A call that names an action and leaves out a field the action cannot do without is refused as `input` by Granite
before the agent runs (*`upload` requires `path`: the call left it out*): `query` for `search`, `path` for `upload`,
`repo` for `download`, `source` for `mirror`, `visibility` for `visibility`, `to` for `rename`. A field one call needs
and another does not is the agent's to refuse, with what to give: `revision` for a download or a mirror (with the
commit to pin), `path` for `verify` and `card` with no host folder.

## The actions

Looks, in any phase. None writes anything or keeps a route.

| Action | What it does |
|---|---|
| `whoami` | `hf auth whoami`: the user and the organizations the login may publish to |
| `show` | a repository's record at its head or at `revision`: visibility, commit, license, gating, whether loading it runs its own code, pickle files, every file with size and hash. A repository that is not there answers `exists: false`, never a refusal |
| `exists` | whether a name is taken, with the route around it: the owner the routing picks, the name the owner's siblings would give |
| `list` | an owner's repositories of one `type`, with visibility and size; with no owner, the person's own namespaces |
| `search` | the hub's search for `query`, by downloads, twenty at most |
| `verify` | `path` against `repo`: each local file `matched`, `differs` or `missing`, the files only the hub holds in `onlyOnHub`, and `whole` |

The CLI made ready on this Mac. Neither asks who is signed in first; both change this Mac, so in sourcing and
strategizing each is refused as `call` with the plan step, as every act is.

| Action | What it does | Refused when |
|---|---|---|
| `setup` | reads what this Mac has: the `hf` on the PATH, the version it answers, whether its Python imports the hub library. When all three hold and the version is 1.0.0 or newer, it installs nothing (`made`: a `cli` item, `unchanged`). Otherwise it runs `pip install -U huggingface_hub` by the Python the `hf` on the PATH runs under, else the `python3` on the PATH, and reads all three back: a `cli` item `written` (there was none) or `rewritten`, with the `hf` it found as its `path`, and `version`. Each package pip says the install left without what it requires is a problem of kind `conflict`, with the line that puts it back and `pipx install huggingface_hub` | packages installed in that Python take the huggingface_hub there now and not 1.0.0 (transformers 4.x requires `huggingface-hub<1.0`): nothing is installed (`device`, naming each, with `pipx install huggingface_hub` and `brew install huggingface-cli`); pip refuses a Python a package manager owns (`device`, with `brew install huggingface-cli` and `pipx install huggingface_hub`); pip cannot reach the package index (`reach`); pip put `hf` in a folder that is not on the PATH (`device`, with the folder and the line that adds it); the `hf` on the PATH is still too old, or its library still does not import (`device`) |
| `login` | with `HF_TOKEN` held: asks the hub whom the token signs in and what it may do, signs the CLI in with the library's own login (the function `hf auth login --token` calls), the token on the snippet's standard input, then reads back `hf auth whoami`: `user`, `orgs` and `access` (`read`, `write` or `fineGrained`). With none held: who is signed in, with `interactions` that offer a field for `HF_TOKEN` to sign in as someone else, or, when nobody is, an answer whose `interactions` ask the person to enter it | the CLI does not keep the login (`reach`) |

A token the hub will not take (invalid, revoked, an organization's) is no refusal: the answer asks for a new one, and a
problem of kind `token` says the one held was refused. A token with the read scope signs in, a problem of kind
`access` says the acts will be refused, and the answer asks for one with the write scope. Every answer that wants a
token asks for it, so a host shows the field even when it holds one: it is asked for again only when it failed.
When `hf auth whoami` answers someone else than the token signed in (an `HF_TOKEN` in the environment the agent was
started in comes first), a problem of kind `environment` says so.

Acts on the hub. Each runs `hf auth whoami` first, and answers `made`, `expected` and `problems`.

| Action | What it does | Refused when |
|---|---|---|
| `create` | makes the repository private unless `visibility` says `public`, then reads it back | the name is taken (`call`); the owner is not the login's to publish to (`call`) |
| `upload` | hashes `path` (a file or a folder, narrowed by `files`), creates a missing repository private first, sends only the files whose bytes the hub does not hold, then reads the record back | no file to send (`call`); files with other bytes in a repository that was there before the call, when it is not the folder's own and the person's message does not name it (`call`, with the files and a name no repository of the owner has); a file missing or different on the hub afterwards (`reach`); a large folder and an `hf` older than 1.0.0 (`device`) |
| `card` | commits README.md alone, with the commit it just read as its parent, so the hub refuses it if anything landed in between; reads back that README.md is these bytes and that no other file changed | the repository is not there (`call`); no card on disk (`call`: the agent writes none) |
| `download` | fetches `repo` at `revision` into `<into>.partial`, checks each file against the record, then gives the folder its name | `revision` is not a full commit id (`call`, with the commit the branch is at); `into` already holds files (`call`); a file missing or different afterwards (`reach`; what arrived is kept, and the next call goes on from it) |
| `mirror` | reads `source` at `revision`, fetches it into a temporary folder, checks every file, creates the target private in the owner's namespace under the sibling name, sends it, and reads every file back | no pinned commit (`call`); the source runs its own code (`auto_map`, or `.py` files), ships pickle files (`.bin`, `.pt`, `.pth`, `.pkl`, `.pickle`, `.ckpt`, `.joblib`) or states no license (`call`); the target exists (`call`); a hash differs (`reach`) |

On the person's own words. Each reads `context.host.ask`, the message as the person wrote it; a call from a script
with no ask is refused.

| Action | The words it needs | What it does |
|---|---|---|
| `visibility` | `public` or `private`, the one the call asks for | changes it, then reads it back, and asks the hub without a login whether the repository can be read |
| `rename` | renaming, moving or transferring | moves the repository to `to`, reads the new name back, and follows it in the kept routes |
| `delete` | deleting or removing, and the repository: `owner/name`, its name, or a part of its name no sibling shares. When the host's folder names the repository (its link, its card writing `owner/name`, a kept route of the folder), the siblings are the owner's repositories the folder names | deletes it, reads back that it is gone, and forgets its routes; when the folder's repositories decided it, the answer says so |

All three need the call to name the repository itself (`repo`, or `owner` and `name`): the folder's link and the
kept routes never choose what is deleted. They narrow what the person's words can mean: "the 8-bit one", said in a
folder whose card names `tidewater/kelp-8bit`, names it even when another of the owner's repositories ends in
`-8bit`, and never names a repository the folder does not.

An upload asks the same of a repository that was on the hub before the call, when it would write over files there
with other bytes. It goes on when the repository is the folder's own (its git remote, its card, where the folder went
before), or when the person's message names it: `owner/name`, its name, or a part of its name no sibling shares. A
name heard only inside another owner's link or `owner/name`, the source of a copy, names the source, and a message
that says not to overwrite or replace is no word for it. Otherwise it is refused before anything is sent, with the
files it would write over and a name no repository of the owner has. A new repository, files not there yet and the
hub's own `.gitattributes` need no word.

## What each action declares

The package declares its sixteen actions to Granite (`actions`), built from the action enum the run switches on and
the tables its core keeps beside the run (`HFAction+Declared`), never a list written beside them:

```swift
public static let actions = HFActions.all   // one AgentAction per HFAction, in its order
```

| Part | Read from |
|---|---|
| `effect` | `HFAction.acts`: `looks` for the six looks, `acts` for the other ten |
| `reads`, `required` | the fields the action's function and the owner routing read (`whoami`, `setup` and `login` read none), and the fields whose absence its own refusal names wherever the call is made |
| `gives`, `mayGive` | the answer's own keys (`HFAnswerKey`, the names `HFResult` writes them under): those the action fills on every path that answers, and those it fills on some, such as `route`, which a resolve fills from what it found, and `phase`, there when the host says it |
| `makes` | the kinds its `made` and `expected` name: `repo` for the acts on the hub, `download` and `file` for a download, `file` for a card, `cli` for setup |
| `defaultIn` | the run's own choice for a call that names none (`HFRun.unnamed(in:)`): `show` and `list` in sourcing and craft, `exists` in strategizing, `verify` in test, `search` (a call with `query`) in all four |

It declares no `references`: it routes by the call, the folder's own link, the routes it keeps and the login's
namespaces, each read when the call is made, and no table in its code is keyed by what a call says.

A host shows the declaration in Granite's words (`AgentActionStatement.line`):

```
Actions, by `action` (left out, the phase's default): whoami (looks; gives user, orgs, phase?); show (looks; default in sourcing, craft; gives owner, repo, type, url, exists, visibility?, commit?, route?, record?, repos?, phase?); … upload(path) (acts; gives user, owner, repo, type, visibility, commit, url, exists, files, leftOut, whole, route?, phase?); … delete (acts; gives user, owner, repo, type, exists, phase?).
```

Every answer is held to it at the door every call passes (`AnyAgentPackage.perform`), in the runner's process and
again in a host that describes the runner from its entry: `action` names one of the sixteen, the one the call named
or, named none, one of its phase's; every key the action gives is there; no key of its own is one the action does not
give; each value is typed as `HFResult` decodes it; a look writes nothing and makes nothing; and `made` and `expected`
name only the kinds the action makes. An answer that breaks it is refused as `answer`, the package's own bug.

## What a call answers

An `HFResult` in `granite-answer/1`. An upload, answered:

```json
{
  "action": "upload",
  "phase": "craft",
  "user": "mara",
  "owner": "tidewater",
  "repo": "tidewater/sandpiper-mini",
  "type": "model",
  "visibility": "private",
  "exists": true,
  "commit": "3f9c2a71d04b8e65a1c7f2093bd45e6708a9c1d2",
  "url": "https://huggingface.co/tidewater/sandpiper-mini",
  "route": {"owner": "tidewater", "why": "this folder was published to tidewater before (a kept route)", "candidates": []},
  "files": [
    {"path": "model.safetensors", "size": 1181116006, "sha256": "9b1f…", "state": "replaced"},
    {"path": "config.json", "size": 642, "sha256": "41c0…", "state": "same"}
  ],
  "leftOut": ["._model.safetensors", ".DS_Store"],
  "whole": true,
  "made": [{"kind": "repo", "name": "tidewater/sandpiper-mini", "state": "rewritten", "path": "/…/agent-support/HFAgent/routes.json"}],
  "expected": [{"kind": "repo", "name": "tidewater/sandpiper-mini"}],
  "problems": [],
  "paths": ["/…/agent-support/HFAgent/routes.json"],
  "notes": ["The hub holds all 2 files of /…/sandpiper-mini byte for byte, at commit 3f9c… of tidewater/sandpiper-mini (private): 1 sent, 1 already there.", "Left out, never sent: ._model.safetensors, .DS_Store."]
}
```

- **`action` and its keys.** `action` is the action the call did: the one it named, or the one its phase chose. The
  keys of its own are those the action declares it gives, always or sometimes; a key is there only when the call
  filled it.
- **`made` and `paths`.** The answer standard lists a written thing by a file on this Mac. A repository is on the
  hub, so a hub-side `made` item carries the routes file the call wrote as its `path`. A download lists a `download`
  item for the folder and a `file` item for each file it wrote. A delete is `removed`. With no support folder from
  the host there is no routes file: the item is left out of `made` and said in a problem of kind `unlisted`.
- **`interactions`.** An answer that needs the person asks in `interactions`: a `secret` item names `HF_TOKEN`, what
  it is for and where it is made, and holds no value.

  ```json
  {"kind": "secret", "name": "HF_TOKEN", "url": "https://huggingface.co/settings/tokens", "title": "Sign in to Hugging Face",
   "why": "a Hugging Face access token that signs the `hf` CLI in on this Mac; it needs the write scope to create, upload, mirror and change repositories (a read token only looks)"}
  ```
- **Lists are capped.** A list answers 100 repositories at most, a search 20, an owner's published repositories 50,
  and an answer's `files` and a record's files 100 each, the ones that differ first, then the missing. An answer over 20,000 characters has its
  longest lists halved until it fits, and a problem of kind `trim` says which and by how much.

## Which owner

Four places are asked in order, and the first that names one owner decides (`OwnerRouting`):

1. the call: `owner`, or the owner in `repo`;
2. the folder's own link: a git remote on huggingface.co in `.git/config`, or its card (a `# owner/name` heading, or
   a hub link whose name is the folder's name);
3. the routes the agent keeps: where this folder went before, else the one owner every kept route goes to;
4. the namespace the person's other repositories are published under.

A link or route to a namespace the login cannot publish to is not a route. When a place names two owners the search
ends: a look answers `route.candidates`, and an act is refused as `call` with both listed. Nothing guesses between
an organization and the person's own name, and one kept route means the person is never asked again.

A name is never made up at write time. In strategizing, `naming` answers the name the owner's other repositories
would give it (`SiblingNames`: their case, and `-` or `_` when two or more agree); an act with no name is refused
with that name suggested.

## Read back by hash

No act is answered from the command's own word. After the command returns, the repository's record is read again
and each file compared with the local one (`Hashes`): by SHA-256 where the hub states one (files kept in its large
file storage), by git blob id for the small files it keeps in git, and by size for both. The local file's SHA-256 is
in the answer either way. A file that changes size while it is hashed is refused as `call`.

## What is never sent

`._*` (the copies macOS writes beside a file on a foreign disk) and `.DS_Store`, at any depth, and anything under
`.git` or `.cache/huggingface`. The upload commands are given the same patterns as `--exclude`, and the answer lists
what was left out in `leftOut`. The local walk reads the folder with the system's own directory calls, because
Foundation's listing hides `._*` files and they would never be reported.

## How `hf` is run

- **Found on the PATH** (`HFTools.locate`): the first `hf` there. With none, the call is refused as `device` with
  the install line.
- **Under the CLI's own login.** The process is started with the environment the agent was started in, and the agent
  never sets `HF_HOME`, `HF_TOKEN` or `HF_ENDPOINT`. It adds only `HF_HUB_DISABLE_PROGRESS_BARS=1`, when that is not
  set.
- **A token from the host, on standard input alone.** No field takes a token. The `HF_TOKEN` a host holds reaches
  `login` beside the call, and `login` puts it in the snippet's request, which rides standard input: never an
  argument (which every process of the person's can read) and never the environment. `hf auth login` takes a token
  only as `--token TEXT` or at a prompt that reads the terminal, so the agent calls the library's
  `huggingface_hub.login(token=…, add_to_git_credential=False)`, the function `hf auth login --token` calls, from the
  Python the CLI runs under. Any words a failure says have the value replaced by `[secret HF_TOKEN]`, in the snippet,
  in the core and again in Granite's runner.
- **A time limit per call** (`HFLimits`): 45 s for a read, 120 s for a small write, and 300 s plus a second for
  every half megabyte for a transfer. A command that does not answer is ended and the call refused as `reach`.
  Nothing is tried twice.
- **Commands.** `hf auth whoami`, `hf version`, `hf repos create`, `hf repos delete`, `hf upload`,
  `hf upload-large-folder` (a folder of 5 GB or 1,000 files and more) and `hf download`, each with `--repo-type`; and
  for `setup`, `<python> -m pip install -U huggingface_hub`, given 300 s, after the snippet's `pins` run by that same
  Python: each installed package's own requirement on `huggingface-hub`, read from its metadata before the library is
  imported, since there may be none.
- **Python for what `hf` has no stable command for.** A repository's record with every file's size and hash,
  whether a name is there, the lists with sizes, a card on a parent commit, a move, a visibility change, the library's
  version and the sign-in go through one fixed snippet (`HubScript`) and the `huggingface_hub` library the CLI ships with, run by the Python `hf` itself
  runs under (its first line), else `python3` on the PATH. The request is handed over on standard input as JSON, never
  in the program's text, and the answer is one JSON line. A Python that cannot import the library is refused as
  `device`.

## The routes it keeps

`routes.json` in the folder the host offers (`context.host.support`), format `hf-routes/1`:

```json
{"format": "hf-routes/1", "routes": [
  {"folder": "/Users/mara/models/sandpiper-mini", "owner": "tidewater", "repo": "tidewater/sandpiper-mini",
   "type": "model", "commit": "3f9c2a71d04b8e65a1c7f2093bd45e6708a9c1d2", "at": "2026-12-05T10:14:00Z"}
]}
```

One route per folder and repository, written by an act that landed; a rename follows it and a delete forgets it.
Names and commits only. With no folder from the host, nothing is kept.

## How it refuses

Three kinds, each reason a sentence with its fix in it (`HFError`, an `AgentRefusing`):

| Kind | When | Whose fix |
|---|---|---|
| `call` | which owner; a branch where a commit is needed (with the commit); a name that is taken; an acting action while the turn gathers or plans; a worded action the person did not ask for; a source that may not be mirrored | the caller corrects the call |
| `device` | no `hf` on the PATH; no Python that imports the hub library; a large upload on a client older than 1.0.0; a `setup` pip could not finish | `setup`, else the person installs or updates |
| `reach` | nobody signed in (`login`, or the person's `hf auth login`); a command that did not answer in its time; the owner's private storage full, with its private repositories largest first; an upload, download or mirror that did not land whole | tried again once the reason is gone |

Nothing deletes to make room, nothing falls back to another owner, and no failure is retried out of sight.

## What it does not do

It does not convert, quantize or edit what it moves; it writes no card; it deletes no single file from a repository;
it does not upload a single file under another path than its own name; it takes no token in a call, never prints
one, and never clears the hub cache on this Mac. A download leaves the CLI's own `.cache/huggingface` notes in the folder.

## Testing

`swift test` runs the suite against recorded outputs; three more suites are gated. See [TESTING.md](../TESTING.md).

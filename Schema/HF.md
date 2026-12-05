# craft-agent/1 · hf

Works with Hugging Face through the `hf` CLI under the person's own login, in any phase: it reads a repository's record with every file's size and hash, finds which owner a publish goes to, and creates, downloads, uploads, writes a card or mirrors, each read back from the hub by hash; it changes visibility, renames or deletes only on the person's own words.

hf's copy of Craft's agent standard (`craft-agent/1`, Craft's `Schema/Agent.md`), written by hand from its record
until `craft agents schema hf` writes it. Everything above **Changes** is written again each time; Changes is hf's
own log.

| File | What it holds |
| --- | --- |
| `hf.input.schema.json` | What it takes, as JSON Schema: written by `craft agents schema hf`, not here yet |
| `hf.answer.schema.json` | What it answers: `granite-answer/1` with its own kinds: written by `craft agents schema hf`, not here yet |

## What it takes

| Field | Required | What it is |
| --- | --- | --- |
| `action` | no | what to do: `whoami`, `show`, `exists`, `list`, `search`, `verify` only look; `create`, `download`, `upload`, `card`, `mirror` change the hub or this Mac; `visibility`, `rename`, `delete` run only when the person's own message asks; left out, the phase of the turn chooses (the record, the route, or the check of what is on disk) |
| `repo` | no | the repository, as `owner/name` or a huggingface.co link; a bare name gets its owner from the routing; left out, the folder's own link or kept route is used |
| `owner` | no | the user or organization to publish under, only when the person named one; left out, the routing decides and a refusal lists the candidates when it cannot |
| `name` | no | a repository's name without its owner, for `create`, `upload` and `mirror` when `repo` is not given |
| `type` | no | `model`, `dataset` or `space`; `model` when left out |
| `visibility` | no | `private` or `public`: a new repository is private when this is left out; for the `visibility` action, what the person asked for |
| `path` | no | the local file or folder: what `upload` sends, where `card` finds README.md, what `verify` checks; relative to the project folder or absolute |
| `into` | no | the folder a `download` lands in; left out, a folder named after the repository in the project folder |
| `revision` | no | a full 40-character commit id: the pin `download` and `mirror` need (`show` answers the head commit to pin); for `show` and `verify`, the commit to read |
| `message` | no | the commit message of an `upload` or a `card`, one line saying what changed |
| `files` | no | which files, by name or shell pattern (`*.safetensors`, `tokenizer*`); left out, all of them |
| `source` | no | the repository a `mirror` copies, as `owner/name` or a link; with no `action` while a plan is written, the answer says whether it may be mirrored |
| `query` | no | the words a `search` looks for; a call with `query` and no `action` searches |
| `to` | no | a `rename`'s new name, or `owner/name` to move it to another namespace of the person's |

`action` is a choice of fourteen, `type` of three, `visibility` of two; `files` is a list of strings; every other
field is a string. `directory` is filled by Craft with the project folder. The person's request is offered beside the
call, never in it: `visibility`, `rename` and `delete` read it there, so a model cannot write the words that allow
them.

## What it keeps

Its routes: which owner and repository each folder went to, so the next publish goes to the same place without asking; names and commits only, nothing of your login, on this Mac only (`keeps`): `routes.json` (`hf-routes/1`) in the folder
Craft keeps for it, `~/.rao/apps/craft/agent-support/HFAgent/`, handed over as `host.support` and kept across calls,
updates, rebuilds and removal.

## Where it is available

Craft's model may call it on its own choice in: `sourcing`, `strategizing`, `craft`, `test` (`phases`). The person's
`$hf` runs it in a question whatever it lists. Each call is handed the phase it was made in (`host.phase`), and does
what matters there.
A call made in `sourcing` or `strategizing` changes nothing: no file in the project's folder, nothing outside this
Mac. An acting action called there is refused as `call`, and the refusal gives the plan step to write.

It requires the internet (`internet`) (`requires`): while that does not hold, Craft leaves it out of the turn
and tells a call to it why.

## What it makes

| Kind | What | Into | Never |
| --- | --- | --- | --- |
| `repo` | a repository on Hugging Face: created, uploaded into, mirrored, made public or private, renamed or deleted | | writes over a repository with `create` or `mirror`, or changes visibility, renames or deletes without the person's own words |
| `file` | a file put where the call asked: a card (README.md) committed to a repository, or a file a download wrote on this Mac | | sends `._*` or `.DS_Store`, or converts what it moves |
| `download` | a repository's files at one commit, whole, in a folder of this Mac | | downloads a branch: a download is pinned to a full commit id |

No folder is declared (`into`): a download lands where the call says, and a repository is on the hub, not in the
project. A made thing that is on the hub is listed in `paths` by the routes file the call wrote.

## What it answers

A `granite-answer/1` answer (Granite's `Schema/GraniteAgent.md` §4.2): `paths`, `made` against `expected` by kind and
name, `problems` for what it could only do in part, and its own keys beside them, each there only when the call
filled it: `action` (what was done), `phase`, `user`, `orgs`, `owner`, `repo`, `type`, `visibility`, `commit`, `url`,
`exists`, `route` (the owner and how it was decided, or the candidates), `naming` (the name a new repository takes
beside its owner's others), `record` (license, gating, remote code, pickle files, every file with its size and hash),
`files` (the call's files, local against the hub: `uploaded`, `replaced`, `same`, `matched`, `differs`, `missing`),
`leftOut`, `onlyOnHub`, `whole`, `repos`, `storage`, `source` (a mirror's source and whether it may be mirrored) and
`into`. Craft measures each acting call by what it made of what it expected.

Problem kinds: `visibility` (an upload changes none), `message` (a large-folder upload takes none), `others` (another
writer committed beside a card), `unlisted` (the host offered no folder, so a made thing on the hub has no file to
be listed by) and `trim` (a long list cut to fit the answer).

## How it refuses

With an `AgentRefusal`: a kind and reasons, each with its fix. `call` is the call's to correct (which owner, a branch
where a commit is needed, a name that is taken, an acting action while a plan is written, an action that needs the
person's words); `device` is the person's to install (no `hf` on the PATH, no hub library, a client too old for a
large upload); `reach` is tried again once the reason is gone (nobody signed in: `hf auth login`; a command that did
not answer in its time and was ended; the owner's private storage full, with its private repositories by size; an
upload that did not land whole).

## Changes

Each change made to make this agent more precise, dated, with the regime run that measured it and what it
made of what it was asked before and after (`TESTING.md`). Newest first.

### 2026-12-05 · the first version: the hub read back, never the command's word

hf answers `granite-answer/1` from the hub itself. An acting call runs `hf auth whoami` first, does its work with the `hf` on the PATH, then reads the repository's record again and answers only when every file's size and hash there is the local file's: SHA-256 where the hub states one, the git blob id for the small files it keeps in git. Fourteen actions behind one tool, and a call with no `action` does the work of the phase it was made in: the record in `sourcing`, the route in `strategizing`, the record again in `craft`, the check of what is on disk in `test`. A new repository is private unless the call says public; a download and a mirror are pinned to a full commit id; `._*` and `.DS_Store` are never sent; `visibility`, `rename` and `delete` read the person's own message. It keeps its routes, so the second publish from a folder goes where the first went.

Measured: not yet in a regime chain; the first chain on the second set of goldens is the first measure. Its own suite runs every action against recorded outputs of `hf` 1.9.0, and six calls against the stand-in hub (`TESTING.md`).

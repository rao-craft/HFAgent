# craft-agent/1 · hf

Works with Hugging Face through the `hf` CLI under the person's own login, in any phase: it reads a repository's record with every file's size and hash, finds which owner a publish goes to, and creates, downloads, uploads, writes a model card (the README the hub holds) or mirrors, each read back from the hub by hash; it changes visibility, renames or deletes only on the person's own words; it installs the CLI and signs it in with a token the person enters into the host, never into the conversation.

hf's copy of Craft's agent standard (`craft-agent/1`, Craft's `Schema/Agent.md`), written by
`craft agents schema hf` from its record. Everything above **Changes** is written again each time; Changes is
hf's own log.

| File | What it holds |
| --- | --- |
| [`hf.input.schema.json`](hf.input.schema.json) | What it takes, as JSON Schema |
| [`hf.answer.schema.json`](hf.answer.schema.json) | What it answers: `granite-answer/1` with its own kinds |

## What it takes

| Field | Required | What it is |
| --- | --- | --- |
| `action` | no | what to do: `whoami`, `show`, `exists`, `list`, `search`, `verify` only look; `setup` installs or updates the `hf` CLI and `login` signs it in, on this Mac; `create`, `download`, `upload`, `card`, `mirror` change the hub or this Mac; `visibility`, `rename`, `delete` run only when the person's own message asks; left out, the phase of the turn chooses (the record, the route, or the check of what is on disk) |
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

`directory` is filled by Craft with the project folder. The person's request and the host's model are offered
beside the call, never in it.

## What it keeps

Its routes: which owner and repository each folder went to, so the next publish goes to the same place without asking; names and commits only, nothing of your login, on this Mac only (`keeps`): in the folder Craft keeps for it,
`~/.rao/apps/craft/agent-support/HFAgent/`, handed over as `host.support` and kept across calls, updates, rebuilds
and removal.

## Where it is available

Craft's model may call it on its own choice in: `sourcing`, `strategizing`, `craft`, `test` (`phases`). The person's `$hf`
runs it in a question whatever it lists. Each call is handed the phase it was made in (`host.phase`), and does
what matters there.
A call made in `sourcing` or `strategizing` changes nothing: no file in the project's folder, nothing outside this Mac.

It requires the internet (`internet`) (`requires`): while that does not hold, Craft leaves it out of the turn
and tells a call to it why.

## What it makes

| Kind | What | Into | Never |
| --- | --- | --- | --- |
| `repo` | a repository on Hugging Face: created, uploaded into, mirrored, made public or private, renamed or deleted |  | writes over a repository with `create` or `mirror`; writes over files of a repository that is not the folder's own with `upload`, or changes visibility, renames or deletes, without the person's own words |
| `file` | a file put where the call asked: a card (README.md) committed to a repository, or a file a download wrote on this Mac |  | sends `._*` or `.DS_Store`, or converts what it moves |
| `download` | a repository's files at one commit, whole, in a folder of this Mac |  | downloads a branch: a download is pinned to a full commit id |
| `cli` | the `hf` command on this Mac, installed or updated by `setup` with pip and read back by its version |  | installs anything but huggingface_hub, or runs as another user |

## What it answers

A `granite-answer/1` answer (Granite's `Schema/GraniteAgent.md` §4.2): `paths`, `made` against `expected` by kind and
name, `problems` for what it could only do in part, `payloads` for files that keep a standard of their own,
`interactions` for what it asks a client to do with its files (`preview`: Canvas, in Craft), and its own keys beside
them. Craft measures each call by what it made of what it expected.

## How it refuses

With an `AgentRefusal`: a kind and reasons, each with its fix. `input` and `call` are the call's to correct; `build`,
`device`, `reach`, `model` and `host` what stood in the way; `answer` and `parse` its own bug.

## Changes

Each change made to make this agent more precise, dated, with the regime run that measured it and what it
made of what it was asked before and after (`TESTING.md`). Newest first.

### 2026-12-06 · it sets up its CLI and signs it in, and a token never enters the conversation

Two actions make the CLI ready, so a `device` or `reach` refusal now says what the agent can do itself. `setup` installs or updates `hf` with `pip install -U huggingface_hub` (by the Python the CLI runs under, else the `python3` on the PATH) and reads back the `hf` on the PATH, its version and its library; a CLI that is there, 1.0.0 or newer and whole is left as it is. `login` signs the CLI in with the `HF_TOKEN` the host holds, a secret the agent declares (`secrets`) and reads through `host.secret`, never a field of the call: the token rides the snippet's standard input to `huggingface_hub.login`, the function `hf auth login --token` calls, and the login is read back by `hf auth whoami`. With no token held and nobody signed in, the answer asks the person for one with a `secret` interaction (the name, what it is for, https://huggingface.co/settings/tokens and the write scope; never a value). A refused token and a read-only one are asked for again, and someone signed in already is offered the field to sign in as someone else; a read-only token and an `HF_TOKEN` in the environment are each a problem of their own. `setup` reads first which packages in that Python require a huggingface_hub older than 1.0.0 and leaves it as it is when any do, with the line that installs the CLI apart; whatever pip says an install broke is a `conflict` problem with the line that puts it back. Both actions change this Mac, so they wait for the work as every act does. What it makes gains `cli`.

Measured: not yet in a regime chain. Its own suite runs both actions against recorded pip outputs and stand-in tools, and the installed runner signs in and installs over the wire (`TESTING.md`).

### 2026-12-05 · the first version: the hub read back, never the command's word

hf answers `granite-answer/1` from the hub itself. An acting call runs `hf auth whoami` first, does its work with the `hf` on the PATH, then reads the repository's record again and answers only when every file's size and hash there is the local file's: SHA-256 where the hub states one, the git blob id for the small files it keeps in git. Fourteen actions behind one tool, and a call with no `action` does the work of the phase it was made in: the record in `sourcing`, the route in `strategizing`, the record again in `craft`, the check of what is on disk in `test`. A new repository is private unless the call says public; a download and a mirror are pinned to a full commit id; `._*` and `.DS_Store` are never sent; `visibility`, `rename` and `delete` read the person's own message. It keeps its routes, so the second publish from a folder goes where the first went.

Measured: not yet in a regime chain; the first chain on the second set of goldens is the first measure. Its own suite runs every action against recorded outputs of `hf` 1.9.0, and six calls against the stand-in hub (`TESTING.md`).

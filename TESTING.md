# Testing HFAgent

How `hf` is tested: its own suite on recorded outputs, a gated run against a stand-in hub, a gated install of a real
runner, and a gated live run that has not been made. The suite never reaches Hugging Face and never reads a login:
`HFCore` runs every process behind one protocol (`HFRunning`), and the tests answer it from memory, in the formats
`hf` 1.9.0 and its library printed when they were recorded on 2026-12-05 against public repositories of others.
Every owner, repository and file in the tests is made up (`mara`, `tidewater`, `quill-press`, `sandpiper-mini`,
`openshore/gull-small`).

## The suite

```
swift test                                              # parsing, local files, routing, looks, publishing, moving, the process, the agent
HF_STAND=<stand folder> swift test --filter HFStandTests   # real processes against the stand-in `hf` and library (gated)
HF_BUILD=1 swift test --filter HFBuildTests             # installed with Granite's AgentInstaller, called over the wire (gated, minutes)
HF_LIVE=1 swift test --filter HFLiveTests               # the real hub under your login: it writes (gated, never run by the suite)
```

128 tests: 110 in `HFCoreTests`, 18 in `HFAgentTests`, of which 8 are gated and skipped by a plain `swift test`.

What it pins:

- **Parsing** (10): `hf auth whoami` in every shape the CLI answers in, colour codes and the traceback hint no part
  of it; nobody signed in as a `reach` refusal that names the login; an answer that names nobody refused, never
  guessed; the commit read from an upload's address; versions compared; a failure read as the kind of refusal it is;
  a full private storage known by its sentence; a repository from a name, a link or a git address; the snippet as
  fixed text that reads its request from standard input.
- **Local files** (8): `._*` and `.DS_Store` left out at any depth and reported, though Foundation's own listing
  hides them; `.git` and the CLI's `.cache/huggingface` never part of a folder; patterns as the CLI's `--include`
  reads them; a single file as a walk of one; SHA-256 and the git blob id as git and `shasum` give them; a hub file
  matched by the hash the hub states; a folder's own link from its git remote, then its card; the repositories a
  folder names, by its link or by its card writing `owner/name`, never inside a longer name.
- **Routing** (14): the four places in order (the call, the folder's link, the kept routes, where the other
  repositories are); a link to someone else's repository never a route; this folder's route before the others; two
  owners listed, never chosen; one kept route and nothing asked; the routes kept in one file and following a
  repository; a new name in its siblings' case and separator; the person's words for a visibility change, a rename
  and a delete, and a delete that needs the repository's name.
- **Looks** (24): `whoami` running nothing else; the record with every file's size and hash, and what a plan should
  know before it leans on it; a commit read, and a revision that is none refused; someone else's private repository
  reading as not there; the phase choosing the look only when the call names no action (what the hub holds, the
  folder's own link, the person's namespaces, the route with its name and whether it is taken, the candidates when
  the owner is not decided, whether a source may be mirrored, the folder checked against the hub), and `query`
  searching; a list with visibility and size; `verify` saying which files differ, are missing or are only on the
  hub; every acting action refused where nothing may change, with the plan step, and every look running there.
- **Publishing** (28): who is signed in asked first by every act; a command that does not answer ended and refused
  as `reach`; no CLI as `device` with the install line; every command with a time limit and none with a token;
  private unless told; `create` refused when the name is taken and under a namespace that is not the person's; two
  owners refused with both listed, one kept route never asked, a name never made up; an upload leaving out what
  macOS left, reading every hash back, going where the first went and sending only what changed; one that would
  write over another repository's files refused without the person's word for it, a name heard only in another
  owner's link no word, and the folder's own repository and new files going as before; one that did not
  land whole a refusal; no visibility changed by an upload; a full storage refused with the private repositories by
  size; a large folder by the resumable upload, and an old client refused before anything is made; one file, or only
  the files asked; nothing kept without a support folder, and the answer saying so; a long answer with the files
  that need attention first; a card alone on the commit just read, and refused when another commit landed first.
- **Moving** (19): a download refused for a branch with the commit it is at, landing in `.partial` and renamed when
  whole, kept when not, never writing over a folder; a mirror under the name its siblings would give it, with the
  ending its owner's mirrors have, a taken name's refusal naming the free one to call again with, refused for
  remote code, pickle weights or no license before anything is fetched, never writing over a repository, a hash that
  differs after the copy a refusal, a source that did not arrive whole creating nothing; a visibility change read
  back from outside, and one the hub did not apply refused; a rename and a delete only on the person's words, a
  delete the hub did not apply refused, and a delete by a part of the name no sibling shares; a delete singled out
  among the repositories the folder names (its card, where it went before), never one it does not name, and asked
  about when two of those share the part.
- **The process** (7): the tools found on the PATH, never at a written place; the Python the CLI itself runs under;
  the environment reaching the tool as it is, the login untouched; the exit status and both streams; a snippet's
  request on standard input, nothing waiting for a person; a command ended at its time limit; a tool that cannot be
  started as `device`.
- **The agent** (10): its record, the schema a model is shown, where it is available, what it needs and keeps, what
  the guide must say, a call through the roster answered by the standard, a call with no action doing its phase's
  work through the snippet, an act where nothing may change refused as `call`, refusals carrying their kind, an
  action that is none refused as `input`, a big answer fitted, not cut.

## The stand-in run

`HF_STAND` names the stand folder of Craft's parity regime: a stand-in `hf` and a stand-in `huggingface_hub` whose
hub is a folder on this Mac, with a made-up login. The six tests take their environment from the stand's own
`standenv.py shell`, hand it to the process runner (the test process's own environment is not changed), seed a
made-up studio, call `HFAgent.perform`, and then read the stand-in's state and log to see what really happened:

- the tools found are the stand-ins;
- a folder published under the organization: who, the route, create, upload, verify, card, each read back by hash,
  the repository private, `._*` never sent, the second publish asking nothing;
- a mirror pinned and checked, and refused for a source that runs its own code;
- a download pinned and landing whole;
- visibility, rename and delete only on the person's words;
- nobody signed in, a command that hangs, an old client and a full storage, each its own refusal.

## What the stand-in was built from

Craft's parity regime mined the person's past sessions for how `hf` was really used: 292 commands in 25 sessions, in
78 shapes. Counts only are kept here; no name, file or sentence from them is in this repository or in the stand-in's
fixtures. Mapped onto the agent's actions, 230 of those commands are ones the agent has an action for (in all 78
shapes), and 62 are not the agent's: text a search caught, help and version lines, and words that are not commands.
"Has an action for" is the intent, not flag for flag: a download with no pinned commit is refused until it is pinned,
and a single file cannot be uploaded under another path.

## Log

Setup: MacBook Pro M4 Max, macOS 27, Swift 6.4.2, `hf` 1.9.0 for the recorded formats.

### Gated suites

*2026-12-05*: `HF_STAND` passed (6 tests). `HF_BUILD=1` passed (21 s with the build cached: a release
build of the runner, `--describe` answering `hf` with its phases, what it requires, makes and keeps, a `whoami` and a
record over the wire, and two refusals crossing with their kinds). `HF_LIVE=1` passed once (8 s): it created a
private repository under the login of whoever ran it, uploaded one small file with a `._` file left out, read it
back by SHA-256, verified the folder whole at the same commit, was refused a delete nobody asked for, and printed
the line that deletes it. Every other act is proven against the recorded formats and the stand-in only.

### Read-only checks against the real hub

*2026-12-05*: the library snippet (`HubScript`) was run by hand against public repositories of others for its
reading operations (a record with file sizes and hashes, whether a name is there, a read without a login, a list
with sizes, an owner's published count), and the flags of every `hf` command the agent runs were checked against the
1.9.0 help. The writing operations (create, upload, large upload, a card on a parent commit, move, visibility,
delete) were not run against the real hub.

# HFAgent

Hugging Face from Craft, under your own login. Say `$hf`, or ask for a model to be uploaded, downloaded or mirrored,
and `hf` does it with the `hf` command already on your Mac, then reads the hub back and answers only what it finds
there: the repository, whether it is private, its commit, and every file with its size and hash. The model can call
it on its own in any phase of a turn, so the route is known while the plan is written and the upload is checked when
the work is.

## What you can ask

```
$hf who am I signed in as?
What does tidewater/sandpiper-mini hold, and what is its license?
Upload ./sandpiper-mini to Hugging Face
Download openshore/gull-small into models/
Can we mirror https://huggingface.co/openshore/gull-small into tidewater?
Is everything in ./sandpiper-mini on the hub?
Make tidewater/sandpiper-mini public
```

You do not have to name it: `hf` lists all four phases of a turn (sourcing, strategizing, craft, test), so Craft's
model may call it when a request is about the hub.

## What you get

- **The hub's word, never the command's.** After every create, upload, card, download and mirror, the repository's
  record is read again, and the answer is given only when each file there has the size and hash of the file on your
  Mac. An upload that did not land whole is a refusal that says which files, never a success.
- **Private unless you say public.** A new repository is private. `hf upload` on its own would create a missing
  repository public; this agent creates it private first.
- **The right owner without asking twice.** With an organization and a name of your own, which one a publish goes to
  is decided in order by what you said, the folder's own link to the hub, where this folder went before, and where
  your other repositories are published. When two owners are left you are asked once; after the first publish the
  route is kept, and you are not asked again.
- **Names that match their siblings.** A new repository is offered the name your owner's other repositories would
  give it: their case and their `-` or `_`.
- **Downloads pinned to a commit.** A download names a full commit id, so the same bytes come down next time. A
  branch is refused with the commit it is at. The files land in a folder beside the one you asked for and take its
  name only when every one is whole.
- **Mirrors checked before and after.** A mirror is pinned to a commit, refused when the source runs its own code,
  ships pickle weights or states no license, never writes over a repository that is there, and is read back file by
  file.
- **A card on its own.** A README.md is committed alone, on the commit that was just read: if anything else landed
  in between, the hub refuses the commit and no other file is written over.
- **No Finder litter.** `._*` and `.DS_Store` are never sent, and the answer lists what was left out.
- **The right reading for the moment.** With nothing asked, the phase of the turn chooses: the repository's record
  while the turn gathers, the route while a plan is written, and while the work is checked, whether the hub holds
  what is on disk.
- **Three things only on your word.** Changing visibility, renaming and deleting run only when your own message asks
  for them: the word for it, and for a delete the repository's name. The model cannot decide them to tidy up.
- **Nothing in your project.** A look writes nothing. An act keeps one small file of routes (which folder went to
  which repository) in the agent's own folder, outside your project.

## How it works

- **Your login, never a token.** The agent runs the `hf` found on your PATH with the login `hf auth login` made. It
  takes no token, reads none, prints none and passes none. With nobody signed in the call is refused, and the fix is
  you running `hf auth login`.
- **While a plan is written, it only looks.** In sourcing and strategizing an acting call is refused, and the refusal
  gives the plan step to write instead.
- **A time limit on every command.** A read gets 45 seconds, a small write two minutes, a transfer five minutes and a
  second more for every half megabyte. A command that does not answer is ended and the call refused. Nothing is
  retried out of sight.
- **Large folders by the resumable path.** A folder of 5 GB or 1,000 files and more goes up with
  `hf upload-large-folder`. A client too old for that is refused before anything is created, with the update line.
- **Full private storage, said plainly.** When the hub refuses a write because the owner's private storage is full,
  the refusal lists that owner's private repositories, largest first. Nothing is deleted to make room.
- **Hashes two ways.** The hub states a SHA-256 for the files in its large file storage and a git blob id for the
  small ones. Each file is compared by the one the hub states, and the answer carries your file's SHA-256 either way.
- **Online only.** `hf` says it needs the internet. While your Mac is offline Craft leaves it out of the turn, and a
  call to it is told why.

## What it does not do

- **Conversion.** It moves files and checks them, byte for byte. It never converts, quantizes or edits weights:
  convert first with the tool for that, then upload the result.
- **Writing a card.** It commits the README.md you or the model wrote; it writes none.
- **Signing in.** `hf auth login` is yours to run, once.

## Get it

In Craft, run `craft agents add` with this repository's folder or address, then say `$hf` in a request. It's free.

## Requirements

- A Mac on macOS 26 or later.
- The `hf` command on your PATH (`pip install -U huggingface_hub`), version 1.0 or newer for a large folder, and a
  login made with `hf auth login`.
- A network connection.
- Calling it without `$hf` in a question or while a plan is written needs a Craft whose engine reads an agent's
  phases. An older Craft runs it once a build is at work, or when you name it.
- MIT licensed.

## For developers

What a call takes and answers, each action step by step, the owner routing and how `hf` is run are in the
[reference](Docs/Reference.md). The machinery is a library of its own, `HFCore` (no Granite), with every process
behind one protocol, so it can be lifted into anything else. The agent standard it follows is
[Schema/HF.md](Schema/HF.md), and how it is tested is [TESTING.md](TESTING.md).

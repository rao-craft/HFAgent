# HFAgent

Hugging Face from Craft, under your own login. Say `$hf`, or ask for a model to be uploaded, downloaded or mirrored,
and `hf` does it with the `hf` command already on your Mac, then reads the hub back and answers only what it finds
there: the repository, whether it is private, its commit, and every file with its size and hash. The model can call
it on its own in any phase of a turn, so the route is known while the plan is written and the upload is checked when
the work is.

## What you can ask

```
$hf who am I signed in as?
$hf set up the Hugging Face CLI and sign me in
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
- **Each action declared.** Whether it only looks or changes something, the fields it reads and needs, the phases
  it is the default in and the keys its answer gives are declared to the host, read off the run's own tables; the host
  shows them to its model and holds every answer to them.
- **Three things only on your word.** Changing visibility, renaming and deleting run only when your own message asks
  for them: the word for it, and for a delete the repository's name. The model cannot decide them to tidy up.
- **Nothing in your project.** A look writes nothing. An act keeps one small file of routes (which folder went to
  which repository) in the agent's own folder, outside your project.

## How it works

- **Your login, never a token in the conversation.** The agent runs the `hf` found on your PATH under the CLI's own
  login. No field of a call takes a token. With nobody signed in, `login` asks you to enter `HF_TOKEN` into the host
  (made at https://huggingface.co/settings/tokens, with the write scope), by name, in a field of its own, never the
  conversation; the host keeps it and hands it to the agent's calls, and `login` signs the CLI in with it on a
  process's standard input, never on a command line, then reads back who is signed in. A refused or read-only token
  is asked for again the same way. No answer, note or refusal says it back. `hf auth login` in a
  terminal works as well.
- **It sets up its own CLI.** With no `hf` on your PATH, or one too old, `setup` installs or updates it with
  `pip install -U huggingface_hub` and reads back its version. A Python a package manager owns, or one whose packages
  need an older huggingface_hub (transformers 4.x), is left as it is, with the line for you to run instead; anything
  pip says the install broke comes back with the line that puts it back.
- **While a plan is written, it only looks.** In sourcing and strategizing an acting call is refused, and the refusal
  gives the plan step to write instead. `setup` and `login` change your Mac, so they wait for the work too.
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
- **Taking a token in a call.** A token reaches it only from the host's keeping, by name; one pasted into a request
  is never used as one.

## Get it

In Craft, run `craft agents add` with this repository's folder or address, then say `$hf` in a request. It's free.

## Requirements

- A Mac on macOS 26 or later.
- The `hf` command on your PATH, version 1.0 or newer for a large folder (`setup` installs it), and a login (`login`
  makes it, or `hf auth login`).
- A network connection.
- Calling it without `$hf` in a question or while a plan is written needs a Craft whose engine reads an agent's
  phases. An older Craft runs it once a build is at work, or when you name it.
- MIT licensed.

## For developers

What a call takes and answers, each action step by step and what it declares, the owner routing and how `hf` is run
are in the [reference](Docs/Reference.md). The machinery is a library of its own, `HFCore` (no Granite), with every process
behind one protocol, so it can be lifted into anything else. The agent standard it follows is
[Schema/HF.md](Schema/HF.md), and how it is tested is [TESTING.md](TESTING.md).

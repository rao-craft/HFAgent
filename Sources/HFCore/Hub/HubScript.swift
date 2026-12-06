import Foundation

/// The one Python snippet the core runs, for what the `hf` CLI has no command for: a repository's record with every
/// file's size and hash, whether a name is taken, an owner's repositories with their sizes, a card committed on its
/// parent, a move, a visibility change, a read from outside (no login), the library's version, a sign-in with a
/// token that rides standard input, and the packages installed beside the library that an update would leave without
/// the version they require (`pins`, answered before the library is imported, since `setup` asks it where none may be).
///
/// PIN: THE TEXT IS FIXED. What a call needs to say (a repository, a file, a message) is a JSON object on the
/// snippet's standard input, read with `json.load`: no word a person or a model wrote is ever part of the code.
/// PIN: THE LOGIN IS THE LIBRARY'S OWN. `HfApi()` finds the CLI's login as the CLI does; the one call made with
/// `token=False` is the read from outside, signed in as nobody. Only `login` reads a token, from the request on
/// standard input, and hands it to `huggingface_hub.login`, the function `hf auth login --token` calls (checked in
/// huggingface_hub 1.9.0's `cli/auth.py`, 2026-12-06): `hf auth login` itself takes a token only as an argument or at a
/// prompt that reads the terminal, and an argument is visible to every process of the person's. Nothing it prints
/// says the token: every error's words have it replaced before they are printed.
public enum HubScript {
    public static let text = #"""
import json, re, sys

request = json.load(sys.stdin)


def answer(value):
    print(json.dumps({"ok": True, "value": value}))
    sys.exit(0)


def said(error):
    words = str(error)
    if request.get("token"):
        words = words.replace(request["token"], "[secret HF_TOKEN]")
    return words[:1500]


def status(error):
    return getattr(getattr(error, "response", None), "status_code", None)


def refuse(error):
    print(json.dumps({"ok": False, "error": {"type": type(error).__name__, "status": status(error), "message": said(error)}}))
    sys.exit(0)


def normal(name):
    return re.sub(r"[-_.]+", "-", name or "").lower()


def pins(least):
    from importlib import metadata
    try:
        from packaging.requirements import Requirement
        from packaging.version import Version
    except ImportError:
        from pip._vendor.packaging.requirements import Requirement
        from pip._vendor.packaging.version import Version
    seen, wants, now = set(), [], None
    for dist in metadata.distributions():
        name = dist.metadata["Name"]
        if not name or normal(name) in seen:
            continue
        seen.add(normal(name))
        if normal(name) == "huggingface-hub":
            now = dist.version
            continue
        for text in dist.requires or []:
            try:
                wanted = Requirement(text)
            except Exception:
                continue
            if normal(wanted.name) == "huggingface-hub" and (wanted.marker is None or wanted.marker.evaluate({"extra": ""})):
                wants.append((name, dist.version, wanted))
    if now is None:
        return []
    return [{"name": name, "version": version, "wants": wanted.name + str(wanted.specifier)} for name, version, wanted in wants
            if wanted.specifier.contains(Version(now), prereleases=True) and not wanted.specifier.contains(Version(least), prereleases=True)]


if request["op"] == "pins":
    try:
        answer(pins(request["least"]))
    except SystemExit:
        raise
    except Exception as error:
        refuse(error)

try:
    import huggingface_hub
    from huggingface_hub import CommitOperationAdd, HfApi
except Exception as error:
    refuse(error)

api = HfApi()
op, kind = request["op"], request.get("type", "model")


def when(value):
    return value.isoformat() if hasattr(value, "isoformat") else value


def record(info):
    card = getattr(info, "card_data", None)
    card = card.to_dict() if hasattr(card, "to_dict") else (card or {})
    files = []
    for sibling in getattr(info, "siblings", None) or []:
        lfs = getattr(sibling, "lfs", None)
        sha256 = (lfs.get("sha256") if hasattr(lfs, "get") else getattr(lfs, "sha256", None)) if lfs else None
        files.append({"path": sibling.rfilename, "size": getattr(sibling, "size", None), "blob": getattr(sibling, "blob_id", None), "sha256": sha256})
    gated = getattr(info, "gated", False)
    return {"id": info.id, "private": bool(getattr(info, "private", False)), "gated": gated if gated else False, "sha": getattr(info, "sha", None),
            "lastModified": when(getattr(info, "last_modified", None)), "tags": list(getattr(info, "tags", None) or []),
            "license": card.get("license") if isinstance(card.get("license"), str) else None,
            "library": getattr(info, "library_name", None), "task": getattr(info, "pipeline_tag", None),
            "autoMap": bool((getattr(info, "config", None) or {}).get("auto_map")), "usedStorage": getattr(info, "used_storage", None), "files": files}


def line(info, sized):
    size = None
    if sized:
        try:
            size = getattr(api.repo_info(info.id, repo_type=kind, expand=["usedStorage"]), "used_storage", None)
        except Exception:
            size = None
    gated = getattr(info, "gated", None)
    return {"id": info.id, "private": getattr(info, "private", None), "gated": gated if gated else None, "bytes": size,
            "lastModified": when(getattr(info, "last_modified", None)), "downloads": getattr(info, "downloads", None), "likes": getattr(info, "likes", None)}


def listed(of, **asked):
    lister = {"model": api.list_models, "dataset": api.list_datasets, "space": api.list_spaces}[of]
    return list(lister(**{name: value for name, value in asked.items() if value is not None}))


try:
    if op == "info":
        answer(record(api.repo_info(request["repo"], repo_type=kind, revision=request.get("revision"), files_metadata=True)))
    elif op == "exists":
        answer(bool(api.repo_exists(request["repo"], repo_type=kind)))
    elif op == "outside":
        try:
            api.repo_info(request["repo"], repo_type=kind, token=False)
            answer(True)
        except Exception as error:
            if getattr(getattr(error, "response", None), "status_code", None) in (401, 403, 404):
                answer(False)
            raise
    elif op == "list":
        found = listed(kind, author=request.get("author"), search=request.get("search"), sort=request.get("sort"), limit=request.get("limit"))
        answer([line(info, bool(request.get("sizes"))) for info in found])
    elif op == "published":
        counts = {}
        for author in request["authors"]:
            counts[author] = sum(len(listed(of, author=author, limit=100)) for of in ("model", "dataset", "space"))
        answer(counts)
    elif op == "card":
        made = api.create_commit(request["repo"], [CommitOperationAdd("README.md", request["file"])], commit_message=request["message"],
                                 repo_type=kind, parent_commit=request["parent"])
        answer({"commit": made.oid})
    elif op == "move":
        api.move_repo(from_id=request["from"], to_id=request["to"], repo_type=kind)
        answer(True)
    elif op == "visibility":
        api.update_repo_settings(request["repo"], private=bool(request["private"]), repo_type=kind)
        answer(True)
    elif op == "library":
        answer(getattr(huggingface_hub, "__version__", None))
    elif op == "login":
        try:
            who = api.whoami(token=request["token"])
        except Exception as error:
            if status(error) in (401, 403):
                answer({"refused": said(error)})
            raise
        try:
            huggingface_hub.login(token=request["token"], add_to_git_credential=False)
        except ValueError as error:
            answer({"refused": said(error)})
        access = ((who.get("auth") or {}).get("accessToken") or {}).get("role")
        answer({"user": who.get("name"), "access": access})
    else:
        refuse(ValueError("unknown op " + str(op)))
except SystemExit:
    raise
except Exception as error:
    refuse(error)
"""#
}

import Foundation

/// The one Python snippet the core runs, for what the `hf` CLI has no command for: a repository's record with every
/// file's size and hash, whether a name is taken, an owner's repositories with their sizes, a card committed on its
/// parent, a move, a visibility change, and a read from outside (no login).
///
/// PIN: THE TEXT IS FIXED. What a call needs to say (a repository, a file, a message) is a JSON object on the
/// snippet's standard input, read with `json.load`: no word a person or a model wrote is ever part of the code.
/// PIN: THE LOGIN IS THE LIBRARY'S OWN. `HfApi()` finds the CLI's login as the CLI does. The snippet names no token,
/// reads none and prints none; the one call made with `token=False` is the read from outside, signed in as nobody.
public enum HubScript {
    public static let text = #"""
import json, sys

request = json.load(sys.stdin)


def answer(value):
    print(json.dumps({"ok": True, "value": value}))
    sys.exit(0)


def refuse(error):
    response = getattr(error, "response", None)
    print(json.dumps({"ok": False, "error": {"type": type(error).__name__, "status": getattr(response, "status_code", None),
                                             "message": str(error)[:1500]}}))
    sys.exit(0)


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
    else:
        refuse(ValueError("unknown op " + str(op)))
except SystemExit:
    raise
except Exception as error:
    refuse(error)
"""#
}

"""Updates: what moved without you — recently changed files and new commits from others."""
import datetime as dt
import os
import pathlib

from . import util

SKIP = {".git", "node_modules", "Library", ".Trash", "__pycache__", ".venv", "venv", "Applications"}
JUNK = (".DS_Store", ".localized", ".crdownload", ".part", ".tmp", "~")


def recent_files(folders, since, limit):
    hits = []
    for raw in folders:
        root = pathlib.Path(raw).expanduser()
        if not root.is_dir():
            continue
        base_depth = len(root.parts)
        for dirpath, dirs, files in os.walk(root):
            dirs[:] = [d for d in dirs if d not in SKIP and not d.startswith(".")]
            if len(pathlib.Path(dirpath).parts) - base_depth >= 3:
                dirs[:] = []
            for f in files:
                if f.startswith(".") or f.endswith(JUNK):
                    continue
                p = pathlib.Path(dirpath, f)
                try:
                    st = p.stat()
                except OSError:
                    continue
                when = dt.datetime.fromtimestamp(st.st_mtime).astimezone()
                if when >= since:
                    hits.append({"path": p, "when": when, "folder": root.name})
    hits.sort(key=lambda h: h["when"], reverse=True)
    return [{
        "id": "file:%s" % h["path"],
        "kind": "file",
        "title": h["path"].name,
        "when": h["when"],
        "detail": "in %s" % h["path"].parent.name,
        "folder": h["folder"],
        "href": h["path"].as_uri(),
        "path": str(h["path"]),
    } for h in hits[:limit]]


def _repos(paths):
    for raw in paths:
        p = pathlib.Path(raw).expanduser()
        if (p / ".git").exists():
            yield p
        elif p.is_dir():
            for child in sorted(p.iterdir()):
                if (child / ".git").exists():
                    yield child


def git_activity(paths, since):
    out = []
    for repo in _repos(paths):
        me = (util.run(["git", "-C", str(repo), "config", "user.email"]) or "").strip().lower()
        log = util.run(["git", "-C", str(repo), "log", "--all", "--no-merges",
                        "--since=%s" % since.isoformat(), "--pretty=%h\x1f%an\x1f%ae\x1f%s\x1f%cI"])
        if not log:
            continue
        commits = []
        for line in log.splitlines():
            parts = line.split("\x1f")
            if len(parts) == 5 and parts[2].lower() != me:
                commits.append(parts)
        if not commits:
            continue
        authors = sorted({c[1].split()[0] for c in commits})
        out.append({
            "id": "git:%s" % repo,
            "kind": "git",
            "title": "%d new commit%s in %s" % (len(commits), "s" * (len(commits) != 1), repo.name),
            "when": dt.datetime.fromisoformat(commits[0][4]).astimezone(),
            "detail": "from %s — latest: %s" % (", ".join(authors[:3]), commits[0][3][:90]),
            "href": repo.as_uri(),
            "path": str(repo),
            "subjects": [c[3] for c in commits[:8]],
        })
    return out


def gather(cfg, since):
    ucfg = cfg["updates"]
    items = git_activity(ucfg.get("git_repos", []), since)
    items += recent_files(ucfg.get("folders", []), since, int(ucfg.get("max_files", 6)))
    return items

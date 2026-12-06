"""To-dos: Markdown checkboxes (Obsidian Tasks / Todo.txt-ish markers) and macOS Reminders."""
import datetime as dt
import os
import pathlib
import re

from . import util

BOX = re.compile(r"^\s*[-*+]\s+\[ \]\s+(.+)$")
DATE = r"(\d{4}-\d{2}-\d{2})"
DUE = [re.compile(p) for p in (r"📅\s*" + DATE, r"\bdue::?\s*" + DATE, r"@due\(" + DATE + r"\)")]
CREATED = [re.compile(p) for p in (r"➕\s*" + DATE, r"\bcreated::?\s*" + DATE, r"\(added " + DATE + r"\)")]
HIGH = re.compile(r"⏫|🔺|!!|#urgent\b|#important\b|\(A\)")
STRIP = re.compile(r"(📅|➕|⏳|🛫|✅|🔁)\s*\S+|\b(due|created)::?\s*\S+|@due\(\S+\)|\(added \S+\)|⏫|🔺|🔼|🔽|!!")
SKIP_DIRS = {".git", ".obsidian", ".trash", "node_modules", "Library", ".Trash"}


def _first(patterns, text):
    for p in patterns:
        m = p.search(text)
        if m:
            try:
                return dt.date.fromisoformat(m.group(1))
            except ValueError:
                pass
    return None


def _md_files(paths, limit=800):
    for raw in paths:
        p = util_expand(raw)
        if p.is_file():
            yield p
        elif p.is_dir():
            n = 0
            for root, dirs, files in os.walk(p):
                dirs[:] = [d for d in dirs if d not in SKIP_DIRS and not d.startswith(".")]
                for f in files:
                    if f.endswith(".md"):
                        yield util_expand(os.path.join(root, f))
                        n += 1
                        if n >= limit:
                            return


def util_expand(p):
    return pathlib.Path(p).expanduser()


def markdown_tasks(paths, today):
    out = []
    for f in _md_files(paths):
        try:
            lines = f.read_text(errors="replace").splitlines()
        except OSError:
            continue
        mtime = dt.date.fromtimestamp(f.stat().st_mtime)
        for n, line in enumerate(lines, 1):
            m = BOX.match(line)
            if not m:
                continue
            raw = m.group(1)
            title = re.sub(r"\s{2,}", " ", STRIP.sub("", raw)).strip()
            if not title:
                continue
            created = _first(CREATED, raw)
            out.append({
                "id": "md:%s:%d" % (f.name, n),
                "source": "tasks",
                "title": title,
                "due": _first(DUE, raw),
                "high": bool(HIGH.search(raw)),
                "created": created,
                "age_days": (today - (created or mtime)).days,
                "file": str(f),
                "line": n,
                "list": f.stem,
                "notes": "",
                "href": "file://" + str(f),
            })
    return out


REMINDERS_JXA = r"""
const app = Application('Reminders');
const out = [];
app.lists().forEach(l => {
  const rs = l.reminders.whose({completed: false});
  const name = rs.name(), due = rs.dueDate(), body = rs.body(), id = rs.id(),
        made = rs.creationDate(), prio = rs.priority();
  for (let i = 0; i < name.length; i++) out.push({
    list: l.name(), name: name[i], body: body[i] || "", id: id[i], priority: prio[i],
    due: due[i] ? due[i].toISOString() : null,
    created: made[i] ? made[i].toISOString() : null});
});
JSON.stringify(out);
"""


def reminders(today):
    rows = util.jxa(REMINDERS_JXA) or []
    out = []
    for r in rows:
        due = dt.datetime.fromisoformat(r["due"].replace("Z", "+00:00")).astimezone().date() if r.get("due") else None
        made = dt.datetime.fromisoformat(r["created"].replace("Z", "+00:00")).astimezone().date() if r.get("created") else None
        out.append({
            "id": "rem:%s" % r.get("id", r["name"]),
            "source": "reminders",
            "title": r["name"],
            "due": due,
            # Reminders priority: 1 = high, 5 = medium, 9 = low, 0 = none
            "high": r.get("priority") in (1, 2, 3, 4),
            "created": made,
            "age_days": (today - made).days if made else 0,
            "list": r.get("list", ""),
            "notes": (r.get("body") or "")[:400],
            "href": None,
        })
    return out


def gather(cfg, today):
    tcfg = cfg["tasks"]
    items = markdown_tasks(tcfg.get("markdown", []), today)
    if tcfg.get("reminders"):
        items += reminders(today)
    return items

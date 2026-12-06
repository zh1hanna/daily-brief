"""Turn gathered items (+ prep) into a content.json the renderer understands."""
import datetime as dt
import json
import pathlib

from .prep import first_name, _names

ROOT = pathlib.Path(__file__).resolve().parents[1]


def _short(s, n):
    s = " ".join((s or "").split())
    return s if len(s) <= n else s[: n - 1].rstrip() + "…"


def _ago(when, now):
    h = (now - when).total_seconds() / 3600
    if h < 1:
        return "just now"
    if h < 24:
        return "%dh ago" % h
    return "%dd ago" % (h // 24)


# ------------------------------------------------------------------ selection
def rank_todos(tasks, today, stale_days):
    def score(t):
        s = 0
        if t.get("due"):
            d = (t["due"] - today).days
            s += 6 + min(-d, 3) if d < 0 else 5 if d == 0 else 2 if d == 1 else 0
        if t.get("high"):
            s += 3
        return s
    scored = [(score(t), i, t) for i, t in enumerate(tasks)]
    hot = [t for s, i, t in sorted(scored, key=lambda x: (-x[0], x[1])) if s > 0]
    # then whatever sits at the top of your list, as long as it isn't stale
    rest = [t for s, i, t in scored if s == 0 and t.get("age_days", 0) < stale_days]
    return hot + rest


def todo_tag(t, today):
    if t.get("due"):
        d = (t["due"] - today).days
        if d < 0:
            return "%dd late" % -d
        if d == 0:
            return "Today"
        if d == 1:
            return "Tomorrow"
    return "High" if t.get("high") else ""


def todo_body(t, today):
    bits = []
    if t.get("due"):
        d = (t["due"] - today).days
        bits.append("Overdue by %d day%s." % (-d, "s" * (d != -1)) if d < 0 else
                    "Due today." if d == 0 else "Due %s." % t["due"].strftime("%a %b %-d"))
    where = "Reminders · %s" % t["list"] if t["source"] == "reminders" else "%s, line %s" % (pathlib.Path(t.get("file", "")).name, t.get("line"))
    bits.append("From " + where + ".")
    if t.get("notes"):
        bits.append(_short(t["notes"], 120))
    return " ".join(bits)


def pick_push(todos, events, emails, today):
    for t in todos:
        if t.get("due") and t["due"] <= today and t.get("high"):
            return ("todo", t)
    for e in events:
        if e["day"] == "today" and e.get("kind") in ("presentation", "interview", "review", "exam"):
            return ("event", e)
    if emails and emails[0]["score"] >= 6:
        return ("email", emails[0])
    if todos:
        return ("todo", todos[0])
    if emails:
        return ("email", emails[0])
    for e in events:
        if e["day"] == "today" and e.get("kind") not in ("personal",):
            return ("event", e)
    return (None, None)


def push_block(kind, it, today, preps):
    if kind == "todo":
        return {
            "title": _short(it["title"], 70),
            "body": todo_body(it, today) + " Clearing this first frees the rest of the day.",
            "seed": f"I need to get this done today: \"{it['title']}\".\n\nWhere to look: "
                    + (f"my Reminders list \"{it['list']}\"" if it["source"] == "reminders" else f"the to-do on line {it.get('line')} of {it.get('file')}")
                    + ".\n\nDone looks like: the task finished, or a short plan with the first concrete step "
                      "I can do in the next 25 minutes. Use whatever tools are connected here, and the web.",
            "srcs": [it["source"] if it["source"] == "reminders" else "notes"],
            "id": it["id"],
        }
    if kind == "event":
        t = it["start"].strftime("%H:%M")
        p = preps.get(it["id"], {})
        return {
            "title": _short("Get ready for " + it["title"], 70),
            "body": f"At {t}" + (f" with {_names(it.get('attendees', []))}" if it.get("attendees") else "")
                    + f". This one rewards preparation — about {p.get('minutes', 15)} minutes now saves you from improvising. "
                      "The steps are below.",
            "seed": p.get("seed") or f"Help me prepare for \"{it['title']}\" at {t}.",
            "srcs": ["cal"],
            "id": it["id"],
        }
    if kind == "email":
        return {
            "title": _short(f"Answer {it['from_name']}", 70),
            "body": f"“{_short(it['subject'], 70)}” has been waiting {_ago(it['date'], dt.datetime.now().astimezone())}. "
                    "A short reply now unblocks them and gets it off your mind.",
            "seed": f"Help me draft a reply to the email from {it['from_name']} ({it['from_email']}) "
                    f"received {it['date'].strftime('%a %b %-d')}.\n\nWhere to look: my inbox, that sender.\n\n"
                    "Done looks like: a ready-to-send draft reply, under 120 words. Use whatever tools are connected here.",
            "srcs": ["mail"],
            "id": it["id"],
        }
    return {"title": "A clear runway today", "body": "Nothing urgent surfaced. Pick the one thing you'd most like finished by tonight and protect a block for it.",
            "seed": "Help me pick the most valuable thing to work on today and plan a 90-minute block for it.", "srcs": []}


# ------------------------------------------------------------------ hero
def hero_for(today):
    try:
        paintings = json.loads((ROOT / "brief" / "paintings.json").read_text())
    except (OSError, ValueError):
        return None, []
    p = paintings[today.timetuple().tm_yday % len(paintings)]
    artist = p["artist"]
    if "," in artist:
        last, first = [x.strip() for x in artist.split(",", 1)]
        artist = f"{first} {last}"
    small = p["src"].replace("!1600,1600", "!800,800")
    return ({"src": p["src"], "fallback_src": small, "bg_tint": "#2E3B36"},
            [p["title"], f"{artist}, {p['year']}", "National Gallery of Art, Washington"])


# ------------------------------------------------------------------ main
def compose(cfg, now, events, tasks, emails, updates, preps, ai=None, missing=()):
    today = now.date()
    ai = ai or {}
    ai_items = {i["id"]: i for i in ai.get("items", [])}
    ai_prep = {p["id"]: p for p in ai.get("prep", [])}

    def prep_for(item_id):
        base = dict(preps.get(item_id) or {})
        if item_id in ai_prep:
            a = ai_prep[item_id]
            base.update(summary=a["summary"], minutes=a["minutes"], steps=a["steps"])
        return base or None

    maxn = int(cfg.get("max_per_section", 4))
    stale_days = int(cfg["tasks"].get("stale_days", 14))
    todos = rank_todos(tasks, today, stale_days)[: int(cfg.get("max_todos", 3))]
    todo_ids = {t["id"] for t in todos}
    quiet = sorted((t for t in tasks if t["id"] not in todo_ids and not t.get("due")
                    and t.get("age_days", 0) >= stale_days), key=lambda t: -t["age_days"])[:maxn]
    follow = emails[:maxn]

    # push: Claude's pick if we have one, else the heuristic
    if ai.get("push"):
        target = next((x for x in events + tasks + emails if x["id"] == ai["push"]["id"]), None)
        kind = (None if target is None else "event" if any(x is target for x in events)
                else "email" if any(x is target for x in emails) else "todo")
    else:
        kind, target = pick_push(todos, events, emails, today)
    push = push_block(kind, target, today, preps)
    if ai.get("push"):
        push.update(title=ai["push"]["title"], body=ai["push"]["body"])
    push.pop("id", None)
    pr = prep_for(target["id"]) if target else None
    if pr and pr.get("steps"):
        push["prep"] = pr

    def row(it, **kw):
        a = ai_items.get(it["id"], {})
        d = dict(kw)
        if a.get("title"):
            d["title"] = a["title"]
        if a.get("body"):
            d["body"] = a["body"]
        pr = prep_for(it["id"])
        if pr and pr.get("steps"):
            d["prep"] = pr
        return {k: v for k, v in d.items() if v not in (None, "", [])}

    sections = [
        {
            "label": "Top to-dos", "sub": "Due, overdue, or top of your list",
            "srcs": sorted({"reminders" if t["source"] == "reminders" else "notes" for t in todos}),
            "items": [row(t, id="t%d" % i, act="done", src="reminders" if t["source"] == "reminders" else "notes",
                          ref=t.get("list"), title=_short(t["title"], 80), tag=todo_tag(t, today),
                          href=t.get("href"), glyphs=["reminders" if t["source"] == "reminders" else "notes"],
                          body=todo_body(t, today))
                      for i, t in enumerate(todos, 1)],
        },
        {
            "label": "Emails to follow up", "sub": "People waiting on a reply from you", "srcs": ["mail"],
            "feedback_hint": "Already handled one? Wrong person? Say so.",
            "items": [row(m, id="e%d" % i, act="done", src="mail", ref=m["from_email"],
                          title=_short(f"Reply to {m['from_name']} — {m['subject']}", 80),
                          href=m.get("href"), tag="Flagged" if m.get("flagged") else _ago(m["date"], now),
                          glyphs=["mail"], body=_short(m["snippet"], 170) or "No preview text.")
                      for i, m in enumerate(follow, 1)],
        },
        {
            "label": "New updates", "sub": "Moved since your last brief", "srcs": sorted({u["kind"] if u["kind"] == "git" else "files" for u in updates[:maxn]}) or ["files"],
            "items": [row(u, id="u%d" % i, act="seen", src="git" if u["kind"] == "git" else "files",
                          title=_short(u["title"], 80), href=u.get("href"), tag=_ago(u["when"], now),
                          glyphs=["git" if u["kind"] == "git" else "files"], body=_short(u["detail"], 170))
                      for i, u in enumerate(updates[:maxn], 1)],
        },
        {
            "label": "Gone quiet", "sub": "Open for weeks, nobody chasing", "srcs": ["notes", "reminders"],
            "items": [row(t, id="g%d" % i, act="stale", src="reminders" if t["source"] == "reminders" else "notes",
                          ref=t.get("list"), title=_short(t["title"], 80), tag="%dd" % t["age_days"],
                          href=t.get("href"), body=todo_body(t, today) + " Still worth doing, or let it go?")
                      for i, t in enumerate(quiet, 1)],
        },
    ]

    day = []
    tomorrow_shown = 0
    for e in events:
        if e["day"] == "tomorrow":
            if tomorrow_shown >= 3:
                continue
            tomorrow_shown += 1
        bits = []
        if e.get("attendees"):
            bits.append("With " + _names(e["attendees"]))
        if e.get("join"):
            bits.append("video call")
        elif e.get("location"):
            bits.append(_short(e["location"], 40))
        if e.get("soft"):
            bits.append("you haven't responded")
        hover = " · ".join(bits)
        if e.get("notes"):
            hover += (". " if hover else "") + _short(e["notes"], 110)
        ai_p = ai_prep.get(e["id"])
        if ai_p and ai_p.get("summary"):
            hover = ai_p["summary"]
        entry = {
            "t": "All day" if e["all_day"] else e["start"].strftime("%H:%M"),
            "n": e["title"],
            "soft": e.get("soft", False),
            "tomorrow": e["day"] == "tomorrow",
            "who": [{"i": first_name(a)[:1].upper() or "?"} for a in e.get("attendees", [])[:4]],
            "h": hover or ("All day" if e["all_day"] else "%s–%s" % (e["start"].strftime("%H:%M"), e["end"].strftime("%H:%M"))),
        }
        pr = prep_for(e["id"])
        if pr and pr.get("steps"):
            entry["prep"] = pr
        day.append(entry)

    today_events = [e for e in events if e["day"] == "today" and not e["all_day"]]
    if ai.get("standfirst"):
        standfirst = ai["standfirst"]
    else:
        parts = []
        if today_events:
            parts.append("%d meeting%s today, first at %s" % (len(today_events), "s" * (len(today_events) != 1),
                                                              today_events[0]["start"].strftime("%H:%M")))
        else:
            parts.append("No meetings today — a day to make things")
        due = sum(1 for t in tasks if t.get("due") and t["due"] <= today)
        if due:
            parts.append("%d to-do%s due or overdue" % (due, "s" * (due != 1)))
        if emails:
            parts.append("%d email%s waiting on you" % (len(emails), "s" * (len(emails) != 1)))
        standfirst = "; ".join(parts) + "."
    if missing:
        standfirst += " (Not reachable this morning: %s.)" % ", ".join(missing)

    hero, credit = hero_for(today)
    weekday = today.strftime("%A")
    name = cfg.get("name", "")
    content = {
        "date": today.isoformat(),
        "title": f"The {weekday} Brief · {today.strftime('%-d %b %Y')}",
        "masthead": f"The {weekday} Brief",
        "marg_left": today.strftime("%b %-d %Y") + (f" · {name}" if name else ""),
        "marg_right": "Gathered at " + now.strftime("%H:%M"),
        "standfirst": standfirst,
        "push": push,
        "sections": sections,
        "day_srcs": ["cal"],
        "day": day,
    }
    if hero:
        content["hero"], content["credit"] = hero, credit
    return content

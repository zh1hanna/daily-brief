"""Today's (and tomorrow's) schedule from .ics files/feeds and macOS Calendar (icalBuddy)."""
import datetime as dt
import pathlib
import re
import urllib.request
import zoneinfo

from . import util

LINK = re.compile(r"https://[^\s<>\"']*(?:zoom\.us/j|meet\.google\.com|teams\.microsoft\.com/l/meetup-join|webex\.com|whereby\.com|around\.co)[^\s<>\"']*")
WINDOWS_TZ = {
    "Pacific Standard Time": "America/Los_Angeles", "Mountain Standard Time": "America/Denver",
    "Central Standard Time": "America/Chicago", "Eastern Standard Time": "America/New_York",
    "GMT Standard Time": "Europe/London", "W. Europe Standard Time": "Europe/Berlin",
    "Romance Standard Time": "Europe/Paris", "Central European Standard Time": "Europe/Warsaw",
    "India Standard Time": "Asia/Kolkata", "Tokyo Standard Time": "Asia/Tokyo",
    "AUS Eastern Standard Time": "Australia/Sydney", "UTC": "UTC",
}
WEEKDAYS = ["MO", "TU", "WE", "TH", "FR", "SA", "SU"]
LOCAL = dt.datetime.now().astimezone().tzinfo


# ------------------------------------------------------------------ ICS parsing
def _unfold(text):
    return re.sub(r"\r?\n[ \t]", "", text).splitlines()


def _prop(line):
    """'NAME;A=1;B="x:y":value' -> ('NAME', {'A': '1', 'B': 'x:y'}, 'value')."""
    in_q, cut = False, None
    for i, ch in enumerate(line):
        if ch == '"':
            in_q = not in_q
        elif ch == ":" and not in_q:
            cut = i
            break
    if cut is None:
        return None
    head, value = line[:cut], line[cut + 1:]
    parts = head.split(";")
    params = {}
    for p in parts[1:]:
        if "=" in p:
            k, v = p.split("=", 1)
            params[k.upper()] = v.strip('"')
    return parts[0].upper(), params, value


def _text(v):
    return (v.replace("\\n", "\n").replace("\\N", "\n").replace("\\,", ",")
             .replace("\\;", ";").replace("\\\\", "\\"))


def _tz(name):
    if not name:
        return LOCAL
    name = WINDOWS_TZ.get(name, name)
    try:
        return zoneinfo.ZoneInfo(name)
    except (zoneinfo.ZoneInfoNotFoundError, ValueError):
        return LOCAL


def _when(value, params):
    """Return (aware datetime in local tz, all_day)."""
    v = value.strip()
    if params.get("VALUE") == "DATE" or re.fullmatch(r"\d{8}", v):
        d = dt.datetime.strptime(v[:8], "%Y%m%d")
        return d.replace(tzinfo=LOCAL), True
    if v.endswith("Z"):
        d = dt.datetime.strptime(v[:15], "%Y%m%dT%H%M%S").replace(tzinfo=dt.timezone.utc)
    else:
        d = dt.datetime.strptime(v[:15], "%Y%m%dT%H%M%S").replace(tzinfo=_tz(params.get("TZID")))
    return d.astimezone(LOCAL), False


def _duration(v):
    m = re.fullmatch(r"([+-])?P(?:(\d+)W)?(?:(\d+)D)?(?:T(?:(\d+)H)?(?:(\d+)M)?(?:(\d+)S)?)?", v.strip())
    if not m:
        return dt.timedelta(hours=1)
    sign = -1 if m.group(1) == "-" else 1
    w, d, h, mi, s = (int(x or 0) for x in m.groups()[1:])
    return sign * dt.timedelta(weeks=w, days=d, hours=h, minutes=mi, seconds=s)


def parse_ics(text):
    events, cur = [], None
    for line in _unfold(text):
        if line == "BEGIN:VEVENT":
            cur = {"attendees": [], "exdates": set()}
            continue
        if line == "END:VEVENT":
            if cur and "start" in cur:
                events.append(cur)
            cur = None
            continue
        if cur is None:
            continue
        p = _prop(line)
        if not p:
            continue
        name, params, value = p
        if name == "DTSTART":
            cur["start"], cur["all_day"] = _when(value, params)
            cur["start_params"] = params
        elif name == "DTEND":
            cur["end"], _ = _when(value, params)
        elif name == "DURATION":
            cur["duration"] = _duration(value)
        elif name in ("SUMMARY", "LOCATION", "DESCRIPTION", "UID", "STATUS", "URL", "RRULE"):
            cur[name.lower()] = _text(value) if name not in ("RRULE",) else value
        elif name == "RECURRENCE-ID":
            cur["recurrence_id"], _ = _when(value, params)
        elif name == "EXDATE":
            for v in value.split(","):
                cur["exdates"].add(_when(v, params)[0])
        elif name in ("ATTENDEE", "ORGANIZER"):
            person = {"name": params.get("CN", ""), "email": re.sub(r"(?i)^mailto:", "", value),
                      "status": params.get("PARTSTAT", "")}
            if name == "ATTENDEE":
                cur["attendees"].append(person)
            else:
                cur["organizer"] = person
    return events


def _occurrences(ev, win_start, win_end):
    """Start datetimes of ev that fall inside [win_start, win_end).

    Recurrence is stepped in the event's own wall-clock time zone, so a 09:00
    weekly meeting stays at 09:00 across DST changes.
    """
    start = ev["start"]
    rule = ev.get("rrule")
    if not rule:
        return [start] if win_start <= start < win_end else []
    tz = LOCAL if ev.get("all_day") else _tz(ev.get("start_params", {}).get("TZID"))
    base = start.astimezone(tz).replace(tzinfo=None)
    r = dict(kv.split("=", 1) for kv in rule.split(";") if "=" in kv)
    freq = r.get("FREQ", "DAILY")
    interval = max(1, int(r.get("INTERVAL", 1)))
    count = int(r["COUNT"]) if "COUNT" in r else None
    until = _when(r["UNTIL"], {})[0] if "UNTIL" in r else None
    byday = [d[-2:] for d in r.get("BYDAY", "").split(",") if d] if freq == "WEEKLY" else []
    out, n = [], 0
    for i in range(20000):
        if freq == "DAILY":
            cands = [base + dt.timedelta(days=i * interval)]
        elif freq == "WEEKLY":
            wk = base - dt.timedelta(days=base.weekday()) + dt.timedelta(weeks=i * interval)
            days = byday or [WEEKDAYS[base.weekday()]]
            cands = sorted(wk + dt.timedelta(days=WEEKDAYS.index(d)) for d in days if d in WEEKDAYS)
            cands = [c for c in cands if c >= base]
        elif freq in ("MONTHLY", "YEARLY"):
            m = base.month - 1 + (i * interval if freq == "MONTHLY" else 0)
            y = base.year + m // 12 + (i * interval if freq == "YEARLY" else 0)
            try:
                cands = [base.replace(year=y, month=m % 12 + 1)]
            except ValueError:  # 31st of a short month, 29 Feb
                cands = []
        else:
            return out
        for c in cands:
            c = c.replace(tzinfo=tz).astimezone(LOCAL)
            if (until and c > until) or (count is not None and n >= count) or c >= win_end:
                return out
            n += 1
            if c >= win_start and c not in ev["exdates"]:
                out.append(c)
    return out


def _normalize(ev, start, label, my_addresses):
    length = (ev["end"] - ev["start"]) if "end" in ev else ev.get("duration", dt.timedelta(hours=0 if ev.get("all_day") else 1))
    me = [a for a in ev["attendees"] if a["email"].lower() in my_addresses]
    my_status = me[0]["status"] if me else ""
    text = " ".join([ev.get("location", ""), ev.get("description", ""), ev.get("url", "")])
    link = LINK.search(text)
    others = [a for a in ev["attendees"] if a["email"].lower() not in my_addresses]
    return {
        "id": "ev:%s:%s" % (ev.get("uid", ev.get("summary", "")), start.isoformat()),
        "title": ev.get("summary", "(no title)").strip(),
        "start": start,
        "end": start + length,
        "all_day": bool(ev.get("all_day")),
        "location": ev.get("location", "").strip(),
        "notes": (ev.get("description", "") or "").strip()[:1500],
        "attendees": others,
        "organizer": ev.get("organizer", {}),
        "my_status": my_status,
        "soft": my_status in ("NEEDS-ACTION", "TENTATIVE") or ev.get("status") == "TENTATIVE",
        "join": link.group(0) if link else "",
        "day": label,
    }


def from_ics(text, today, my_addresses, include_tomorrow=True):
    events = parse_ics(text)
    overrides = {(e.get("uid"), e["recurrence_id"]): e for e in events if "recurrence_id" in e}
    out = []
    days = [(today, "today")] + ([(today + dt.timedelta(days=1), "tomorrow")] if include_tomorrow else [])
    for day, label in days:
        ws = dt.datetime.combine(day, dt.time(), LOCAL)
        we = ws + dt.timedelta(days=1)
        for ev in events:
            if "recurrence_id" in ev:
                if ws <= ev["start"] < we:
                    out.append(_normalize(ev, ev["start"], label, my_addresses))
                continue
            for s in _occurrences(ev, ws, we):
                if (ev.get("uid"), s) in overrides:
                    continue
                out.append(_normalize(ev, s, label, my_addresses))
    return [e for e in out if e["my_status"] != "DECLINED"]


def _read(src):
    if src.startswith(("http://", "https://", "webcal://")):
        url = "https://" + src.split("://", 1)[1] if src.startswith("webcal://") else src
        req = urllib.request.Request(url, headers={"User-Agent": "daily-brief"})
        with urllib.request.urlopen(req, timeout=20) as r:
            return r.read().decode("utf-8", "replace")
    return pathlib.Path(src).expanduser().read_text(errors="replace")


# ------------------------------------------------------------------ icalBuddy (macOS)
def from_icalbuddy(today, include_tomorrow=True):
    """Best-effort read of Calendar.app through icalBuddy (brew install ical-buddy)."""
    span = "eventsToday+1" if include_tomorrow else "eventsToday"
    out = util.run(["icalBuddy", "-nc", "-nrd", "-ea", "-b", "§§", "-ps", "|¶|",
                    "-iep", "title,datetime,location,attendees,notes",
                    "-po", "title,datetime,location,attendees,notes",
                    "-df", "%Y-%m-%d", "-tf", "%H:%M", span], timeout=30)
    if not out:
        return []
    events = []
    for chunk in out.split("§§")[1:]:
        props = [p.strip() for p in chunk.split("¶") if p.strip()]
        if not props:
            continue
        ev = {"title": props[0], "location": "", "notes": "", "attendees": []}
        for p in props[1:]:
            m = re.match(r"(location|attendees|notes):\s*(.*)", p, re.S)
            if m:
                k, v = m.groups()
                if k == "attendees":
                    ev["attendees"] = [{"name": n.strip(), "email": "", "status": ""} for n in v.split(",") if n.strip()]
                else:
                    ev[k] = v.strip()
                continue
            t = re.search(r"(\d{4}-\d{2}-\d{2})?.*?(\d{2}:\d{2})\s*-\s*(?:\d{4}-\d{2}-\d{2} at )?(\d{2}:\d{2})", p)
            if t:
                d = dt.date.fromisoformat(t.group(1)) if t.group(1) else today
                ev["start"] = dt.datetime.combine(d, dt.time.fromisoformat(t.group(2)), LOCAL)
                ev["end"] = dt.datetime.combine(d, dt.time.fromisoformat(t.group(3)), LOCAL)
        if "start" not in ev:
            continue
        label = "today" if ev["start"].date() == today else "tomorrow"
        link = LINK.search(ev["location"] + " " + ev["notes"])
        events.append({
            "id": "ev:ib:%s:%s" % (ev["title"], ev["start"].isoformat()), "title": ev["title"],
            "start": ev["start"], "end": ev["end"], "all_day": False, "location": ev["location"],
            "notes": ev["notes"][:1500], "attendees": ev["attendees"], "organizer": {},
            "my_status": "", "soft": False, "join": link.group(0) if link else "", "day": label,
        })
    return events


def gather(cfg, today):
    ccfg = cfg["calendar"]
    mine = {a.lower() for a in cfg["mail"].get("my_addresses", [])}
    if cfg["mail"].get("user"):
        mine.add(cfg["mail"]["user"].lower())
    events, errors = [], []
    for src in ccfg.get("ics", []):
        try:
            events += from_ics(_read(src), today, mine, ccfg.get("include_tomorrow", True))
        except Exception as exc:  # one bad feed must not sink the brief
            errors.append("calendar %s: %s" % (src.split("?")[0][:60], exc))
    if ccfg.get("icalbuddy") and util.IS_MAC:
        events += from_icalbuddy(today, ccfg.get("include_tomorrow", True))
    # de-duplicate the same meeting arriving from two calendars
    seen, uniq = set(), []
    for e in sorted(events, key=lambda e: (e["start"], e["title"])):
        k = (e["title"].lower(), e["start"])
        if k not in seen:
            seen.add(k)
            uniq.append(e)
    return uniq, errors

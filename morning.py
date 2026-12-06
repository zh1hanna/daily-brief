#!/usr/bin/env python3
"""Build today's morning brief from your own computer.

  python3 morning.py --demo                 # see it working, no setup
  python3 morning.py                        # gather with ~/.config/daily-brief/config.toml
  python3 morning.py --config my.toml --ai  # and let Claude write the prep steps

Gathers to-dos (Markdown checkboxes, Reminders), today's schedule (.ics feeds, Calendar),
emails you haven't answered (IMAP or Mail.app) and recent updates (files, git), writes
content-YYYY-MM-DD.json and renders brief-YYYY-MM-DD.html next to it.
"""
import argparse
import datetime as dt
import importlib.util
import json
import pathlib
import platform
import subprocess
import sys
import webbrowser

ROOT = pathlib.Path(__file__).resolve().parent
sys.path.insert(0, str(ROOT))

from gather import compose, config, demo, prep  # noqa: E402
from gather.sources import calendar, mail, tasks, updates  # noqa: E402

DEFAULT_CONFIG = pathlib.Path("~/.config/daily-brief/config.toml").expanduser()


def load_build():
    spec = importlib.util.spec_from_file_location("brief_build", ROOT / "brief" / "build.py")
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def _jsonable(o):
    if isinstance(o, (dt.date, dt.datetime)):
        return o.isoformat()
    if isinstance(o, pathlib.Path):
        return str(o)
    if isinstance(o, set):
        return sorted(o)
    raise TypeError(type(o))


def gather_all(cfg, now, log):
    since = now - dt.timedelta(hours=int(cfg.get("lookback_hours", 72)))
    missing = []
    try:
        t = tasks.gather(cfg, now.date())
    except Exception as exc:
        t, _ = [], missing.append("to-dos")
        log("to-dos: %s" % exc)
    ev, errs = calendar.gather(cfg, now.date())
    if errs:
        missing.append("calendar")
        [log(e) for e in errs]
    em, errs = mail.gather(cfg, now)
    if errs:
        missing.append("mail")
        [log(e) for e in errs]
    try:
        up = updates.gather(cfg, since)
    except Exception as exc:
        up = []
        log("updates: %s" % exc)
    up.sort(key=lambda u: u["when"], reverse=True)
    return ev, t, em, up, missing


def main(argv=None):
    ap = argparse.ArgumentParser(prog="morning.py", description=__doc__.split("\n\n")[0])
    ap.add_argument("--config", type=pathlib.Path, help="config.toml (default: %s if it exists)" % DEFAULT_CONFIG)
    ap.add_argument("--demo", action="store_true", help="use made-up data instead of gathering")
    ai = ap.add_mutually_exclusive_group()
    ai.add_argument("--ai", dest="ai", action="store_true", default=None, help="use Claude for prep steps")
    ai.add_argument("--no-ai", dest="ai", action="store_false", help="offline heuristics only")
    ap.add_argument("--out", type=pathlib.Path, help="output folder (default: output.dir in config)")
    ap.add_argument("--no-open", action="store_true", help="don't open the brief when done")
    args = ap.parse_args(argv)

    cfg_path = args.config or (DEFAULT_CONFIG if DEFAULT_CONFIG.exists() else None)
    cfg = config.load(cfg_path)
    if args.ai is not None:
        cfg["ai"]["enabled"] = args.ai
    now = dt.datetime.now().astimezone()
    log = lambda m: print("  ! " + m, file=sys.stderr)  # noqa: E731

    if args.demo:
        events, todo, emails, ups, missing = *demo.data(now), []
        my_domains = {"yourco.com"}
    else:
        print("Gathering from %s…" % (cfg_path or "defaults (no config file)"))
        events, todo, emails, ups, missing = gather_all(cfg, now, log)
        my_domains = {a.split("@")[-1].lower() for a in cfg["mail"].get("my_addresses", []) + [cfg["mail"].get("user", "")] if "@" in a}
    print("  %d events · %d to-dos · %d emails to follow up · %d updates" % (len(events), len(todo), len(emails), len(ups)))

    preps = prep.heuristic_prep(events, todo, emails, ups, my_domains)
    enrichment = None
    if cfg["ai"].get("enabled"):
        print("Asking Claude for prep instructions…")
        enrichment, why = prep.ai_enrich(cfg, now, events, todo[:12], emails[:8], ups[:8], preps)
        if why:
            log("Claude skipped: %s — using built-in prep steps" % why)

    content = compose.compose(cfg, now, events, todo, emails, ups, preps, enrichment, missing)

    out_dir = (args.out or config.expand(cfg["output"]["dir"])).expanduser()
    out_dir.mkdir(parents=True, exist_ok=True)
    day = now.date().isoformat()
    (out_dir / f"content-{day}.json").write_text(json.dumps(content, indent=1, ensure_ascii=False, default=_jsonable))
    html = load_build().build(json.loads(json.dumps(content, default=_jsonable)))
    out = out_dir / f"brief-{day}.html"
    out.write_text(html)
    print("Wrote %s" % out)

    if cfg["output"].get("open", True) and not args.no_open:
        if platform.system() == "Darwin":
            subprocess.run(["open", str(out)])
        else:
            webbrowser.open(out.as_uri())
    return 0


if __name__ == "__main__":
    sys.exit(main())

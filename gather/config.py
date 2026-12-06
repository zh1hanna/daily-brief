"""Load config.toml and merge it over sensible defaults."""
import copy
import pathlib
import tomllib

DEFAULTS = {
    "name": "",
    "lookback_hours": 72,
    "max_todos": 3,
    "max_per_section": 4,
    "tasks": {
        "markdown": ["~/TASKS.md"],   # files or folders with "- [ ] ..." checkboxes
        "reminders": True,            # macOS Reminders.app
        "stale_days": 14,
    },
    "calendar": {
        "ics": [],                    # .ics files or https:// feeds (e.g. Google "secret address")
        "icalbuddy": True,            # macOS Calendar.app via icalBuddy, if installed
        "include_tomorrow": True,
    },
    "mail": {
        "macos_mail": False,          # macOS Mail.app via JXA
        "imap": False,
        "host": "imap.gmail.com",
        "port": 993,
        "user": "",
        "password_env": "DAILY_BRIEF_IMAP_PASSWORD",
        "keychain_service": "daily-brief-imap",
        "mailbox": "INBOX",
        "sent_mailbox": "",           # auto-detected via the \\Sent flag when empty
        "days": 5,
        "max_messages": 60,
        "my_addresses": [],
        "ignore": ["noreply", "no-reply", "donotreply", "notifications@", "mailer-daemon",
                   "newsletter", "updates@", "news@", "marketing", "digest"],
    },
    "updates": {
        "folders": ["~/Downloads", "~/Desktop", "~/Documents"],
        "git_repos": [],              # repo paths, or folders whose direct children are repos
        "max_files": 6,
    },
    "ai": {
        "enabled": False,             # send gathered items to the Claude API for prep steps
        "model": "claude-opus-5-5",
        "effort": "low",
    },
    "output": {
        "dir": "~/Briefs",
        "open": True,
    },
}


def _merge(base, over):
    for k, v in over.items():
        if isinstance(v, dict) and isinstance(base.get(k), dict):
            _merge(base[k], v)
        else:
            base[k] = v
    return base


def load(path=None):
    cfg = copy.deepcopy(DEFAULTS)
    if path:
        p = pathlib.Path(path).expanduser()
        if not p.exists():
            raise SystemExit("no config at %s — copy gather/config.example.toml there first" % p)
        with p.open("rb") as fh:
            _merge(cfg, tomllib.load(fh))
    return cfg


def expand(p):
    return pathlib.Path(p).expanduser()

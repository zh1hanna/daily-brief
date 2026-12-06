"""Tests for the local gatherer: sources, prep instructions, compose, and the CLI.

Offline and deterministic: real files in a temp dir (Markdown to-dos, an .ics
calendar, a git repo, a watched folder) go through the real code paths.
"""
import datetime as dt
import json
import pathlib
import subprocess
import sys
import tempfile
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))

from gather import compose, config, demo, prep  # noqa: E402
from gather.sources import calendar, tasks, updates  # noqa: E402

TODAY = dt.date(2026, 12, 7)  # a Monday
NOW = dt.datetime.combine(TODAY, dt.time(7, 0)).astimezone()

ICS = """BEGIN:VCALENDAR
BEGIN:VEVENT
UID:standup
DTSTART;TZID=America/New_York:20261005T090000
DTEND;TZID=America/New_York:20261005T091500
RRULE:FREQ=WEEKLY;BYDAY=MO,WE,FR
EXDATE;TZID=America/New_York:20261009T090000
SUMMARY:Team standup
END:VEVENT
BEGIN:VEVENT
UID:review
DTSTART:{d}T190000Z
DTEND:{d}T200000Z
SUMMARY:Design review\\, onboarding
DESCRIPTION:Bring the mocks. Join: https://zoom.us/j/123456
ATTENDEE;CN=Priya Lee;PARTSTAT=ACCEPTED:mailto:priya@northwind.io
ATTENDEE;CN=Me;PARTSTAT=NEEDS-ACTION:mailto:me@yourco.com
END:VEVENT
BEGIN:VEVENT
UID:declined
DTSTART:{d}T170000Z
DURATION:PT30M
SUMMARY:Skip me
ATTENDEE;CN=Me;PARTSTAT=DECLINED:mailto:me@yourco.com
END:VEVENT
BEGIN:VEVENT
UID:old-weekly
DTSTART:20250101T150000Z
RRULE:FREQ=WEEKLY;UNTIL=20250301T000000Z
SUMMARY:Ended long ago
END:VEVENT
END:VCALENDAR
""".replace("{d}", TODAY.strftime("%Y%m%d"))


class SourcesTest(unittest.TestCase):
    def test_ics_expands_recurrence_and_reads_invites(self):
        evs = calendar.from_ics(ICS, TODAY, {"me@yourco.com"})
        titles = [e["title"] for e in evs if e["day"] == "today"]
        self.assertIn("Team standup", titles)               # weekly BYDAY recurrence
        self.assertIn("Design review, onboarding", titles)  # escaped comma unescaped
        self.assertNotIn("Skip me", titles)                 # declined invites are dropped
        self.assertNotIn("Ended long ago", [e["title"] for e in evs])
        review = next(e for e in evs if e["title"].startswith("Design"))
        self.assertTrue(review["soft"])                     # you haven't responded
        self.assertEqual(review["join"], "https://zoom.us/j/123456")
        self.assertEqual([a["name"] for a in review["attendees"]], ["Priya Lee"])
        self.assertEqual(review["end"] - review["start"], dt.timedelta(hours=1))
        # Tuesday has no standup
        self.assertNotIn("Team standup", [e["title"] for e in evs if e["day"] == "tomorrow"])

    def test_markdown_tasks_parse_dates_priority_and_skip_done(self):
        with tempfile.TemporaryDirectory() as d:
            f = pathlib.Path(d, "TASKS.md")
            f.write_text("# Tasks\n- [ ] Send pricing ⏫ 📅 2026-12-07\n- [x] Done thing\n"
                         "* [ ] Old idea ➕ 2026-10-01\n- [ ] Review PR due:2026-12-05\n")
            got = tasks.markdown_tasks([d], TODAY)
        self.assertEqual([t["title"] for t in got], ["Send pricing", "Old idea", "Review PR"])
        self.assertEqual(got[0]["due"], TODAY)
        self.assertTrue(got[0]["high"])
        self.assertEqual(got[1]["age_days"], 67)
        self.assertEqual(got[2]["due"], dt.date(2026, 12, 5))

    def test_git_activity_counts_commits_from_other_people_only(self):
        with tempfile.TemporaryDirectory() as d:
            def git(*a, **env):
                subprocess.run(["git", "-C", d, *a], check=True, capture_output=True,
                               env={"PATH": "/usr/bin:/bin", "HOME": d, **env})
            git("init", "-q")
            git("config", "user.email", "me@yourco.com")
            git("config", "user.name", "Me")
            git("commit", "-q", "--allow-empty", "-m", "mine")
            git("-c", "user.email=ben@yourco.com", "-c", "user.name=Ben Okafor",
                "commit", "-q", "--allow-empty", "-m", "Add funnel events")
            got = updates.git_activity([d], dt.datetime.now().astimezone() - dt.timedelta(hours=1))
        self.assertEqual(len(got), 1)
        self.assertTrue(got[0]["title"].startswith("1 new commit in"))
        self.assertIn("Ben", got[0]["detail"])
        self.assertIn("Add funnel events", got[0]["detail"])


class PrepTest(unittest.TestCase):
    def test_meetings_get_specific_steps_related_items_and_logistics(self):
        events, todo, emails, ups = demo.data(NOW)
        preps = prep.heuristic_prep(events, todo, emails, ups, {"yourco.com"})
        review = preps["ev:demo3"]
        steps = " ".join(review["steps"])
        self.assertIn("Read the invite description", steps)
        self.assertIn("Look up Priya", steps)               # external attendee research
        self.assertIn("zoom.us", steps)                     # join link
        self.assertTrue(any("Priya Lee" in r for r in review["related"]))      # her email
        self.assertTrue(any("mocks.pdf" in r for r in review["related"]))      # matching file
        self.assertIn("Where to look:", review["seed"])
        self.assertIn("leave by", " ".join(preps["ev:demo2"]["steps"]))        # in-person 1:1
        self.assertIsNone(preps["ev:demo5"]["seed"])        # personal: no Claude hand-off

    def test_classify(self):
        for title, kind in [("CS 229 lecture", "class"), ("1:1 with Ana", "one_on_one"),
                            ("Midterm", "exam"), ("Q3 roadmap planning", "planning"),
                            ("Candidate interview — PM", "interview"), ("Dentist", "personal")]:
            self.assertEqual(prep.classify({"title": title, "attendees": []}), kind, title)


class ComposeTest(unittest.TestCase):
    def build(self, content):
        import importlib.util
        spec = importlib.util.spec_from_file_location("b", ROOT / "brief" / "build.py")
        mod = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(mod)
        return mod.build(json.loads(json.dumps(content, default=str)))

    def test_demo_composes_into_a_valid_brief_with_prep_buttons(self):
        cfg = config.load()
        events, todo, emails, ups = demo.data(NOW)
        preps = prep.heuristic_prep(events, todo, emails, ups, {"yourco.com"})
        content = compose.compose(cfg, NOW, events, todo, emails, ups, preps)
        labels = [s["label"] for s in content["sections"]]
        self.assertEqual(labels, ["Top to-dos", "Emails to follow up", "New updates", "Gone quiet"])
        self.assertEqual(content["sections"][0]["items"][0]["title"], "Send Northwind the pilot pricing one-pager")
        self.assertTrue(all("prep" in d for d in content["day"]))
        html = self.build(content)
        self.assertIn("Help me prepare", html)
        self.assertIn('class="preppanel" hidden', html.replace("\\u003c", "<").replace("\\u003e", ">")
                      .replace('\\"', '"'))

    def test_claude_enrichment_overrides_text_and_steps(self):
        cfg = config.load()
        events, todo, emails, ups = demo.data(NOW)
        preps = prep.heuristic_prep(events, todo, emails, ups, {"yourco.com"})
        ai = {"standfirst": "Busy Monday.",
              "push": {"id": "mail:1", "title": "Get Priya the pilot pricing", "body": "Her CFO needs it."},
              "items": [{"id": "mail:1", "title": "Send Priya pilot pricing", "body": "Flagged, two days old."}],
              "prep": [{"id": "ev:demo3", "summary": "Agree the pilot scope.", "minutes": 25,
                        "steps": ["Re-read Priya's email", "Open the v3 mocks"]},
                       {"id": "mail:1", "summary": "Reply with numbers.", "minutes": 10,
                        "steps": ["Pull the pilot price from the one-pager"]}]}
        content = compose.compose(cfg, NOW, events, todo, emails, ups, preps, ai)
        self.assertEqual(content["standfirst"], "Busy Monday.")
        self.assertEqual(content["push"]["title"], "Get Priya the pilot pricing")
        self.assertEqual(content["push"]["prep"]["steps"], ["Pull the pilot price from the one-pager"])
        mail_row = content["sections"][1]["items"][0]
        self.assertEqual(mail_row["title"], "Send Priya pilot pricing")
        review = next(d for d in content["day"] if d["n"].startswith("Onboarding"))
        self.assertEqual(review["prep"]["minutes"], 25)
        self.assertIn("related", review["prep"])            # heuristic related list kept
        self.build(content)

    def test_hostile_prep_text_is_escaped(self):
        cfg = config.load()
        events, todo, emails, ups = demo.data(NOW)
        events[0]["title"] = '<img src=x onerror=alert(1)>'
        preps = prep.heuristic_prep(events, todo, emails, ups, set())
        html = self.build(compose.compose(cfg, NOW, events, todo, emails, ups, preps))
        self.assertNotIn("<img src=x", html)


class CliTest(unittest.TestCase):
    def test_gathers_real_files_end_to_end(self):
        with tempfile.TemporaryDirectory() as d:
            d = pathlib.Path(d)
            (d / "TASKS.md").write_text("- [ ] Ship it 📅 %s\n" % dt.date.today().isoformat())
            ics = ICS.replace(TODAY.strftime("%Y%m%d"), dt.date.today().strftime("%Y%m%d"))
            (d / "cal.ics").write_text(ics)
            (d / "watched").mkdir()
            (d / "watched" / "notes.txt").write_text("hi")
            (d / "config.toml").write_text(
                f'[tasks]\nmarkdown = ["{d}/TASKS.md"]\nreminders = false\n'
                f'[calendar]\nics = ["{d}/cal.ics"]\nicalbuddy = false\n'
                f'[mail]\nmy_addresses = ["me@yourco.com"]\n'
                f'[updates]\nfolders = ["{d}/watched"]\n'
                f'[output]\ndir = "{d}/out"\nopen = false\n')
            p = subprocess.run([sys.executable, str(ROOT / "morning.py"), "--config", str(d / "config.toml"), "--no-ai"],
                               capture_output=True, text=True)
            self.assertEqual(p.returncode, 0, p.stderr)
            out = d / "out" / ("brief-%s.html" % dt.date.today().isoformat())
            self.assertTrue(out.exists())
            content = json.loads((d / "out" / ("content-%s.json" % dt.date.today().isoformat())).read_text())
        self.assertEqual(content["sections"][0]["items"][0]["title"], "Ship it")
        self.assertIn("notes.txt", [i["title"] for i in content["sections"][2]["items"]])
        self.assertTrue(any(x["n"] == "Design review, onboarding" for x in content["day"]))


if __name__ == "__main__":
    unittest.main()

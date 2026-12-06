"""Made-up data relative to today, so `morning.py --demo` shows a full brief with no setup."""
import datetime as dt


def data(now):
    today = now.date()
    tz = now.tzinfo

    def at(h, m=0, day=0):
        return dt.datetime.combine(today + dt.timedelta(days=day), dt.time(h, m), tz)

    ana = {"name": "Ana Ruiz", "email": "ana@yourco.com", "status": "ACCEPTED"}
    ben = {"name": "Ben Okafor", "email": "ben@yourco.com", "status": "ACCEPTED"}
    lee = {"name": "Priya Lee", "email": "priya@northwind.io", "status": "ACCEPTED"}

    def ev(i, title, start, end, **kw):
        base = {"id": "ev:demo%d" % i, "title": title, "start": start, "end": end, "all_day": False,
                "location": "", "notes": "", "attendees": [], "organizer": {}, "my_status": "",
                "soft": False, "join": "", "day": "today"}
        base.update(kw)
        return base

    events = [
        ev(1, "Team standup", at(9, 30), at(9, 45), attendees=[ana, ben], join="https://meet.google.com/abc-defg-hij"),
        ev(2, "1:1 with Ana", at(11), at(11, 30), attendees=[ana], location="Gates 104"),
        ev(3, "Onboarding flow review — Northwind", at(14), at(15), attendees=[lee, ben],
           notes="Walk Northwind through the new onboarding flow and agree on the pilot scope. Bring the v3 mocks.",
           join="https://zoom.us/j/5551234567"),
        ev(4, "CS 229 lecture", at(16, 30), at(17, 50), location="NVIDIA Auditorium"),
        ev(5, "Dinner with Sam", at(19, 30), at(21), location="Tamarine, Palo Alto", soft=True),
        ev(6, "Board deck readout", at(10, day=1), at(11, day=1), attendees=[ana, ben], day="tomorrow"),
    ]
    tasks = [
        {"id": "md:TASKS.md:3", "source": "tasks", "title": "Send Northwind the pilot pricing one-pager",
         "due": today, "high": True, "created": today - dt.timedelta(days=4), "age_days": 4,
         "file": "~/TASKS.md", "line": 3, "list": "TASKS", "notes": "", "href": None},
        {"id": "rem:1", "source": "reminders", "title": "Submit CS 229 problem set 4", "due": today + dt.timedelta(days=1),
         "high": False, "created": today - dt.timedelta(days=6), "age_days": 6, "list": "School", "notes": "Gradescope, 11:59pm", "href": None},
        {"id": "md:TASKS.md:5", "source": "tasks", "title": "Review Ben's analytics PR", "due": today - dt.timedelta(days=1),
         "high": False, "created": today - dt.timedelta(days=3), "age_days": 3, "file": "~/TASKS.md", "line": 5,
         "list": "TASKS", "notes": "", "href": None},
        {"id": "md:TASKS.md:9", "source": "tasks", "title": "Write up the Q4 hiring plan for Ana", "due": None,
         "high": False, "created": today - dt.timedelta(days=21), "age_days": 21, "file": "~/TASKS.md", "line": 9,
         "list": "TASKS", "notes": "", "href": None},
        {"id": "rem:2", "source": "reminders", "title": "Renew passport", "due": None, "high": False,
         "created": today - dt.timedelta(days=30), "age_days": 30, "list": "Personal", "notes": "", "href": None},
    ]
    emails = [
        {"id": "mail:1", "subject": "Pilot scope + pricing?", "from_name": "Priya Lee", "from_email": "priya@northwind.io",
         "date": now - dt.timedelta(hours=40), "to_me": True, "flagged": True, "score": 10,
         "snippet": "Could you send over the pricing for the 3-month pilot before Monday's review? Our CFO wants to see it.",
         "href": "message://%3Cdemo1@northwind.io%3E"},
        {"id": "mail:2", "subject": "Hiring plan draft", "from_name": "Ana Ruiz", "from_email": "ana@yourco.com",
         "date": now - dt.timedelta(hours=20), "to_me": True, "flagged": False, "score": 8,
         "snippet": "Any update on the hiring plan? I'd like to discuss it in our 1:1 if you have a draft.",
         "href": None},
        {"id": "mail:3", "subject": "Problem set 4 office hours moved", "from_name": "CS 229 Staff", "from_email": "cs229-staff@stanford.edu",
         "date": now - dt.timedelta(hours=6), "to_me": False, "flagged": False, "score": 4,
         "snippet": "Office hours for PS4 are moved to Thursday 3pm in Huang basement. Let us know if that conflicts.",
         "href": None},
    ]
    updates = [
        {"id": "git:1", "kind": "git", "title": "4 new commits in onboarding-app", "when": now - dt.timedelta(hours=9),
         "detail": "from Ben — latest: Add funnel events to the signup step", "href": None},
        {"id": "file:1", "kind": "file", "title": "Northwind onboarding v3 mocks.pdf", "when": now - dt.timedelta(hours=15),
         "detail": "in Downloads", "href": "file:///Users/you/Downloads/Northwind%20onboarding%20v3%20mocks.pdf"},
        {"id": "file:2", "kind": "file", "title": "ps4_solutions_draft.ipynb", "when": now - dt.timedelta(hours=26),
         "detail": "in CS229", "href": None},
    ]
    return events, tasks, emails, updates

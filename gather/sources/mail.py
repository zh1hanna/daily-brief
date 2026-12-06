"""Emails to follow up on: IMAP (Gmail, Fastmail, iCloud, Outlook...) or macOS Mail.app.

"Needs a follow-up" means: in your inbox inside the lookback, from a person (not a
newsletter or robot), and you have not replied. Scored so direct questions, flagged
mail and things addressed to you (not cc'd) float up.
"""
import datetime as dt
import email
import email.header
import email.utils
import imaplib
import os
import re

from . import util

ASK = re.compile(r"\?|\b(can you|could you|would you|please|let me know|thoughts|any update|"
                 r"follow(ing)? up|by (eod|end of day|tomorrow|monday|tuesday|wednesday|thursday|friday)|"
                 r"deadline|asap|urgent|confirm|sign|approve|review)\b", re.I)


def _dec(v):
    if not v:
        return ""
    return str(email.header.make_header(email.header.decode_header(v)))


def _snippet(msg, limit=600):
    body = ""
    for part in msg.walk() if msg.is_multipart() else [msg]:
        if part.get_content_type() == "text/plain" and not part.get_filename():
            try:
                body = part.get_payload(decode=True).decode(part.get_content_charset() or "utf-8", "replace")
            except Exception:
                continue
            break
    if not body:
        for part in msg.walk() if msg.is_multipart() else [msg]:
            if part.get_content_type() == "text/html":
                try:
                    raw = part.get_payload(decode=True).decode(part.get_content_charset() or "utf-8", "replace")
                except Exception:
                    continue
                body = re.sub(r"<(style|script)[^>]*>.*?</\1>|<[^>]+>", " ", raw, flags=re.S | re.I)
                break
    # drop quoted history and signatures so the snippet is the new text only
    lines = []
    for line in body.splitlines():
        if line.startswith(">") or re.match(r"^On .+wrote:$", line.strip()) or line.strip() in ("--", "-- "):
            break
        lines.append(line)
    return re.sub(r"\s+", " ", " ".join(lines)).strip()[:limit]


def _robot(from_addr, headers, ignore):
    a = from_addr.lower()
    if any(x in a for x in ignore):
        return True
    return bool(headers.get("List-Unsubscribe") or headers.get("List-Id")
                or (headers.get("Precedence", "").lower() in ("bulk", "list", "junk"))
                or (headers.get("Auto-Submitted", "no").lower() != "no"))


def score(m, now):
    s = 0
    if m["to_me"]:
        s += 3
    if m.get("flagged"):
        s += 4
    if ASK.search(m["subject"] + " " + m["snippet"]):
        s += 3
    age_h = (now - m["date"]).total_seconds() / 3600
    s += 2 if 12 <= age_h <= 96 else (1 if age_h < 12 else 0)   # waiting a while, not ancient
    return s


# ------------------------------------------------------------------ IMAP
def _password(mcfg):
    pw = os.environ.get(mcfg.get("password_env") or "")
    if pw:
        return pw
    if util.IS_MAC:
        out = util.run(["security", "find-generic-password", "-s", mcfg["keychain_service"],
                        "-a", mcfg["user"], "-w"], timeout=10)
        if out:
            return out.strip()
    return None


def _sent_box(conn, configured):
    if configured:
        return configured
    typ, data = conn.list()
    for row in data or []:
        line = row.decode(errors="replace")
        if "\\Sent" in line:
            m = re.search(r'"([^"]+)"\s*$|(\S+)\s*$', line)
            return m.group(1) or m.group(2)
    return None


def _quote(box):
    return '"%s"' % box.replace('"', '\\"')


def from_imap(mcfg, since, mine):
    pw = _password(mcfg)
    if not (mcfg.get("user") and pw):
        raise RuntimeError("IMAP needs mail.user and a password in $%s or the macOS keychain "
                           "(service %r)" % (mcfg.get("password_env"), mcfg.get("keychain_service")))
    conn = imaplib.IMAP4_SSL(mcfg["host"], int(mcfg.get("port", 993)), timeout=30)
    try:
        conn.login(mcfg["user"], pw)
        day = since.strftime("%d-%b-%Y")

        # Message-IDs you have replied to, from the Sent folder (Gmail does not set \Answered reliably)
        replied = set()
        sent = _sent_box(conn, mcfg.get("sent_mailbox"))
        if sent and conn.select(_quote(sent), readonly=True)[0] == "OK":
            typ, ids = conn.search(None, "SINCE", day)
            for num in (ids[0].split() if ids and ids[0] else [])[-300:]:
                typ, data = conn.fetch(num, "(BODY.PEEK[HEADER.FIELDS (IN-REPLY-TO REFERENCES)])")
                if data and data[0]:
                    replied.update(re.findall(rb"<[^>]+>", data[0][1]))

        conn.select(_quote(mcfg.get("mailbox", "INBOX")), readonly=True)
        typ, ids = conn.search(None, "SINCE", day, "UNANSWERED", "NOT", "DELETED")
        nums = (ids[0].split() if ids and ids[0] else [])[-int(mcfg.get("max_messages", 60)):]
        out = []
        for num in nums:
            typ, data = conn.fetch(num, "(FLAGS BODY.PEEK[]<0.60000>)")
            if not data or not isinstance(data[0], tuple):
                continue
            flags = data[0][0].decode(errors="replace")
            msg = email.message_from_bytes(data[0][1])
            mid = (msg.get("Message-ID") or "").strip()
            if mid.encode() in replied:
                continue
            m = _message(msg, mine, mcfg["ignore"], flagged="\\Flagged" in flags)
            if m:
                out.append(m)
        return out
    finally:
        try:
            conn.logout()
        except Exception:
            pass


def _message(msg, mine, ignore, flagged=False):
    name, addr = email.utils.parseaddr(_dec(msg.get("From")))
    if not addr or addr.lower() in mine or _robot(addr, msg, ignore):
        return None
    try:
        date = email.utils.parsedate_to_datetime(msg.get("Date")).astimezone()
    except (TypeError, ValueError):
        return None
    to = [a.lower() for _, a in email.utils.getaddresses([_dec(msg.get("To", ""))])]
    mid = (msg.get("Message-ID") or "").strip()
    return {
        "id": "mail:%s" % (mid or addr + date.isoformat()),
        "subject": _dec(msg.get("Subject")) or "(no subject)",
        "from_name": name or addr.split("@")[0],
        "from_email": addr.lower(),
        "date": date,
        "snippet": _snippet(msg),
        "to_me": bool(set(to) & mine) or not mine,
        "flagged": flagged,
        # message:// opens the exact email in Apple Mail; harmless elsewhere
        "href": "message://%s" % mid.replace(" ", "") if mid else None,
    }


# ------------------------------------------------------------------ macOS Mail.app
MAIL_JXA = r"""
const Mail = Application('Mail');
const since = new Date(Date.now() - %d * 3600 * 1000);
const msgs = Mail.inbox.messages.whose({dateReceived: {_greaterThan: since}});
const subj = msgs.subject(), sender = msgs.sender(), date = msgs.dateReceived(),
      mid = msgs.messageId(), replied = msgs.wasRepliedTo(), flagged = msgs.flaggedStatus(),
      junk = msgs.junkMailStatus();
const out = [];
for (let i = subj.length - 1; i >= 0 && out.length < %d; i--) {
  if (replied[i] || junk[i]) continue;
  let snippet = "";
  try { snippet = msgs[i].content().slice(0, 1500); } catch (e) {}
  out.push({subject: subj[i], sender: sender[i], date: date[i].toISOString(),
            mid: mid[i], flagged: flagged[i], snippet});
}
JSON.stringify(out);
"""


def from_mail_app(hours, limit, mine, ignore):
    rows = util.jxa(MAIL_JXA % (hours, limit), timeout=180) or []
    out = []
    for r in rows:
        name, addr = email.utils.parseaddr(r.get("sender", ""))
        if not addr or addr.lower() in mine or any(x in addr.lower() for x in ignore):
            continue
        snippet = r.get("snippet", "")
        cut = re.split(r"\n>|\nOn .+wrote:", snippet)[0]
        out.append({
            "id": "mail:%s" % r.get("mid"),
            "subject": r.get("subject") or "(no subject)",
            "from_name": name or addr.split("@")[0],
            "from_email": addr.lower(),
            "date": dt.datetime.fromisoformat(r["date"].replace("Z", "+00:00")).astimezone(),
            "snippet": re.sub(r"\s+", " ", cut).strip()[:600],
            "to_me": True,
            "flagged": bool(r.get("flagged")),
            "href": "message://%%3C%s%%3E" % r["mid"] if r.get("mid") else None,
        })
    return out


def gather(cfg, now):
    mcfg = cfg["mail"]
    mine = {a.lower() for a in mcfg.get("my_addresses", [])}
    if mcfg.get("user"):
        mine.add(mcfg["user"].lower())
    since = now - dt.timedelta(days=int(mcfg.get("days", 5)))
    msgs, errors = [], []
    if mcfg.get("imap"):
        try:
            msgs += from_imap(mcfg, since, mine)
        except Exception as exc:
            errors.append("mail (IMAP %s): %s" % (mcfg.get("host"), exc))
    if mcfg.get("macos_mail") and util.IS_MAC:
        msgs += from_mail_app(int(mcfg.get("days", 5)) * 24, int(mcfg.get("max_messages", 60)), mine, mcfg["ignore"])
    seen, uniq = set(), []
    for m in msgs:
        if m["id"] not in seen:
            seen.add(m["id"])
            m["score"] = score(m, now)
            uniq.append(m)
    uniq.sort(key=lambda m: (-m["score"], m["date"]))
    return uniq, errors

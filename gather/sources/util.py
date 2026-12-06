"""Small helpers shared by the sources."""
import json
import platform
import re
import shutil
import subprocess

IS_MAC = platform.system() == "Darwin"
STOP = set("""a an and the of for to in on at with by from re fwd fw your you my our we i is are be
meeting call sync chat weekly daily review update meet invite invitation accepted new about
this that it its will can please just quick catch up 1 2 3 x vs am pm""".split())


def keywords(text):
    """Significant lowercase words, for matching items to each other."""
    words = re.findall(r"[A-Za-z][A-Za-z0-9+#.-]{2,}", text or "")
    return {w.lower().strip(".-") for w in words if w.lower() not in STOP}


def run(cmd, timeout=60, input=None):
    """Run a command, returning stdout or None if it is missing or fails."""
    if not shutil.which(cmd[0]):
        return None
    try:
        p = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout, input=input)
    except (subprocess.TimeoutExpired, OSError):
        return None
    return p.stdout if p.returncode == 0 else None


def jxa(script, timeout=90):
    """Run a JavaScript-for-Automation snippet on macOS and parse its JSON result."""
    if not IS_MAC:
        return None
    out = run(["osascript", "-l", "JavaScript", "-e", script], timeout=timeout)
    if not out:
        return None
    try:
        return json.loads(out)
    except json.JSONDecodeError:
        return None

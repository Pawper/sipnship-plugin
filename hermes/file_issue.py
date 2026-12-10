"""`file_issue`: a Hermes agent files one issue, in the builder's own words, when they ask.

The agent supplies the words; SipNShip files them through the project's own issue script, which sets the State
label. The sign-in is the plugin's own (this process), never the agent's: the agent has no way to file by itself.
"""
import json
import os
import re
import shutil
import subprocess
import tempfile

SCHEMA = {
    "name": "file_issue",
    "description": "File one issue for work the person asked to have written down. Only when their latest message asks.",
    "parameters": {"type": "object", "required": ["title", "words"], "properties": {
        "title": {"type": "string", "description": "A short plain title."},
        "words": {"type": "string", "description": "What they asked for, in their own words."}}},
}
_CLOSING = re.compile(r"(?i)\b(close[sd]?|fix(e[sd])?|resolve[sd]?)\s+#")  # GitHub would close that issue when this one lands


def _sh():
    """A POSIX shell: Git's own on Windows, where a bare `sh` may be missing or be another system's."""
    git = shutil.which("git")
    if os.name == "nt" and git:
        found = os.path.join(os.path.dirname(os.path.dirname(git)), "bin", "sh.exe")
        if os.path.exists(found):
            return found
    return shutil.which("sh")


def title_of(text):
    """One short plain line: the first sentence, cut at 72 characters on a word."""
    line = _CLOSING.sub("about #", " ".join(str(text).strip().split("\n")[0].split()))
    line = re.split(r"(?<=\w)[.;:](\s|$)", line)[0]
    return line if len(line) <= 72 else line[:72].rsplit(" ", 1)[0]


def file(root, title, words):
    """Files one issue, ready to be picked up. Returns its number; raises with the script's own words."""
    script = os.path.join(root, "scripts", "issue-open.sh")
    sh = _sh()
    if not sh or not os.path.exists(script):
        raise RuntimeError("this project has no issue script to file with")
    handle, path = tempfile.mkstemp(suffix=".md", prefix="sipnship-")
    with os.fdopen(handle, "w", encoding="utf-8", newline="\n") as f:
        f.write(f"{_CLOSING.sub('about #', words.strip())}\n\nFiled by SipNShip for a Hermes agent, from the person's own words.\n")
    try:
        r = subprocess.run([sh, "scripts/issue-open.sh", title_of(title), path.replace("\\", "/"), "state:ready"], cwd=root,
                           capture_output=True, text=True, encoding="utf-8", errors="replace", timeout=90,
                           env={**os.environ, "SIPNSHIP_AGENT": "Hermes", "ISSUE_OPEN_TOUCHES_LATER": "1"})
    finally:
        os.unlink(path)
    said = (r.stdout + r.stderr).strip()
    found = re.search(r"/issues/(\d+)|#(\d+)", said) if r.returncode == 0 else None
    if not found:
        raise RuntimeError(" ".join(said.split())[-300:] or "the issue script gave no answer")
    return int(found.group(1) or found.group(2))


def handle(args, root):
    """The tool's answer, as the JSON text Hermes expects."""
    args = args if isinstance(args, dict) else {}
    title, words = str(args.get("title", "")).strip(), str(args.get("words", "")).strip()
    if not title or not words:
        return json.dumps({"error": "Give a title and the person's own words."})
    try:
        return json.dumps({"filed": file(root, title, words)})
    except Exception as error:
        return json.dumps({"error": f"SipNShip could not file it: {error}"})

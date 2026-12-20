"""Prints one line per case for the "a Hermes helper is told what SipNShip will check" block. Argument: a throwaway project.

The issue is a fixture: no GitHub and no model is used. It reads the words a hand-off really produces.
"""
import importlib.util
import os
import subprocess
import sys

sys.dont_write_bytecode = True
here = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "hermes", "__init__.py")
loaded = importlib.util.spec_from_file_location("sipnship_hermes", here)
adapter = importlib.util.module_from_spec(loaded)
loaded.loader.exec_module(adapter)
project = sys.argv[1]
# A hand-off needs a model named for helpers (hermes/model.py): Maya's profile names one.
import tempfile  # noqa: E402

HOME = tempfile.mkdtemp(prefix="maya-hermes-")
with open(os.path.join(HOME, "config.yaml"), "w") as f:
    f.write('{"model": {"default": "maya-model"}}')
os.environ["HERMES_HOME"] = HOME
os.environ["GIT_AUTHOR_NAME"] = os.environ["GIT_COMMITTER_NAME"] = "t"
os.environ["GIT_AUTHOR_EMAIL"] = os.environ["GIT_COMMITTER_EMAIL"] = "t@t"
subprocess.run(["git", "-C", project, "commit", "-q", "--allow-empty", "-m", "start"], check=True)
adapter.sibling("issue")._gh = lambda folder, path: {
    "title": "The watering page says when the beds were watered", "labels": [], "state": "open",
    "body": "Show Maya's roof beds and the day each was last watered."}


def show(name, ok, got=None):
    print(f"{name}={'ok' if ok else repr(got)}")


def handoff(args, who):
    return (adapter._before_tool("delegate_task", {**args, "workdir": project}, session_id=who) or {}).get("args", {})


TOLD = ("must fail without your change and pass with it", "Editing an old test's expected value does not count", "SipNShip sends nothing")

plain = handoff({"goal": "Fix the typo on the beds page"}, "a")
root, copy = adapter.handoff("a") or ("", "")
text = plain.get("context", "")
show("folder", bool(copy) and f"Your work folder is {copy}" in text, text)
show("told", all(w in text for w in TOLD), text)
show("goal", plain.get("goal") == "Fix the typo on the beds page", plain)

named = handoff({"goal": "Work on issue 4204"}, "b")
said = named.get("context", "")
show("named-told", all(w in said for w in TOLD) and "Your work folder is" in said, said)
show("named-words", "<<<ISSUE" in said and "The watering page says when the beds were watered" in said
     and "day each was last watered" in said and named.get("goal", "").startswith("Work on issue 4204"), named)

many = handoff({"tasks": [{"goal": "Fix one"}, {"goal": "Fix two"}]}, "c")
show("every-task", len(many.get("tasks", [])) == 2 and all(all(w in t.get("context", "") for w in TOLD) for t in many["tasks"]), many)

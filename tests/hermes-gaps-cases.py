"""Prints one line per case for the "every Hermes tool and hook is judged or refused or listed" block. No model, no network.

Tools: each tool of the pinned Hermes is mapped to a hook, refused with a reason, or allowed on purpose, and the Hermes on this
computer (when it is here) has none outside the list. Hooks: each hook in hooks.json has a Hermes counterpart or a line in
hermes/gaps.txt, and the page for a person names every line. Clean folder: a helper's finished copy is judged by the same hook.
"""
import ast
import glob
import importlib.util
import json
import os
import re
import subprocess
import sys
import tempfile

sys.dont_write_bytecode = True
plugin = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
here = os.path.join(plugin, "hermes")
spec = importlib.util.spec_from_file_location("sipnship_hermes", os.path.join(here, "__init__.py"), submodule_search_locations=[here])
adapter = importlib.util.module_from_spec(spec)
sys.modules["sipnship_hermes"] = adapter
spec.loader.exec_module(adapter)
tools = adapter.sibling("tools")


def case(name, ok, got=None):
    print(f"{name}={'ok' if ok else repr(got)}")


# Tools
kinds = [tools.MAPPED, tools.REFUSED, tools.ALLOWED]
twice = sorted(n for n in tools.pinned_tools() if sum(n in k for k in kinds) != 1)
case("tool-in-one-list", not twice, twice)
case("tool-names-pinned", tools.PINNED.startswith("Hermes ") and len(tools.pinned_tools()) > 40, tools.PINNED)
for name in ("send_message", "cronjob_manage", "execute_code", "skill_manage", "manage_connections"):
    case(f"refused-{name}", bool(tools.refusal(name)) and name in tools.REFUSED)
case("mcp-prefix", bool(tools.refusal("mcp__garden__water")) and tools.refusal("web_search") is None)


def installed():
    for base in (os.environ.get("HERMES_AGENT_DIR", ""), os.path.join(os.environ.get("LOCALAPPDATA", ""), "hermes", "hermes-agent"),
                 os.path.join(os.path.expanduser("~"), ".hermes", "hermes-agent")):
        if base and os.path.isdir(os.path.join(base, "tools")):
            return base
    return None


def registered(base):
    found = set()
    for path in glob.glob(os.path.join(base, "tools", "**", "*.py"), recursive=True) + glob.glob(os.path.join(base, "plugins", "**", "*.py"), recursive=True):
        try:
            tree = ast.parse(open(path, encoding="utf-8").read())
        except (OSError, SyntaxError, UnicodeDecodeError):
            continue
        for node in ast.walk(tree):
            if isinstance(node, ast.Call) and getattr(node.func, "attr", getattr(node.func, "id", "")) in ("register", "register_tool"):
                found.update(k.value.value for k in node.keywords
                             if k.arg == "name" and isinstance(k.value, ast.Constant) and isinstance(k.value.value, str))
    return found


base = installed()
if base:
    left = sorted(registered(base) - set(tools.pinned_tools()))
    case("installed-hermes-tools-listed", not left, left)
else:
    print("installed-hermes-tools-listed=ok")  # no Hermes on this computer; the pinned list above is what the plugin is held to

# Hooks
with open(os.path.join(plugin, "hooks", "hooks.json"), encoding="utf-8") as f:
    hooks = json.load(f)["hooks"]
called = ("Bash", "Write", "Edit", "Agent")  # the Claude Code tool names hermes/__init__.py events() produces
unmapped = set()
for event, groups in hooks.items():
    for group in groups:
        for hook in group["hooks"]:
            names = re.findall(r"([\w-]+\.sh)", hook["command"].replace("hook-timed.sh", "").replace("hook-node.sh", ""))
            script = names[-1] if names else "pre-bash"
            if event == "PreToolUse" and any(re.fullmatch(group.get("matcher", ".*"), t) for t in called):
                continue
            if event == "SubagentStop" and script == "require-clean-worktree.sh":
                continue
            if script == "session-sample.sh" and event in adapter.sibling("sample").EVENTS:
                continue
            unmapped.add((event, script))
listed = set()
for line in open(os.path.join(here, "gaps.txt"), encoding="utf-8"):
    if line.strip() and not line.startswith("#"):
        parts = [p.strip() for p in line.split("|", 2)]
        listed.add((parts[0], parts[1]))
case("hook-without-counterpart-or-listing", not unmapped - listed, sorted(unmapped - listed))
case("listing-without-hook", not listed - unmapped, sorted(listed - unmapped))
page = os.path.join(os.path.dirname(plugin), "docs", "enforcement.md")  # the published plugin has no docs folder beside it
if os.path.exists(page):
    text = open(page, encoding="utf-8").read()
    missing = sorted(s for _, s in listed if s not in text)
    case("page-names-each-listing", not missing, missing)
else:
    print("page-names-each-listing=ok")

# Clean folder: a helper's finished work copy
os.environ.update({"GIT_AUTHOR_NAME": "t", "GIT_COMMITTER_NAME": "t", "GIT_AUTHOR_EMAIL": "t@t", "GIT_COMMITTER_EMAIL": "t@t"})
work = tempfile.mkdtemp(prefix="maya-copy-")
project = os.path.join(work, "p")
subprocess.run(["git", "init", "-q", project], check=True)
with open(os.path.join(project, "water.txt"), "w") as f:
    f.write("beds\n")
os.makedirs(os.path.join(project, ".claude"))  # a set-up project carries its rules, so its helper's copy does too
with open(os.path.join(project, ".claude", "session-brief.json"), "w") as f:
    f.write("{}")
subprocess.run(["git", "-C", project, "add", "-A"], check=True)
subprocess.run(["git", "-C", project, "commit", "-q", "-m", "start"], check=True)
copy = os.path.join(work, "copy").replace("\\", "/")
subprocess.run(["git", "clone", "-q", project, copy], check=True)
case("copy-clean", adapter.unclean(copy) is None, adapter.unclean(copy))
os.makedirs(os.path.join(copy, ".scratch"), exist_ok=True)
with open(os.path.join(copy, ".scratch", "note.txt"), "w") as f:
    f.write("mine")
case("copy-scratch-is-clean", adapter.unclean(copy) is None, adapter.unclean(copy))
with open(os.path.join(copy, "prune.txt"), "w") as f:
    f.write("vines\n")
said = adapter.unclean(copy) or ""
case("copy-unclean", "left its work copy unfinished" in said and "uncommitted" in said and "prune.txt" in said, said)


# The moment a helper ends: the words are given to the coordinator with the reply
class Context:
    def __init__(self):
        self.hooks = {}

    def register_hook(self, name, fn, **kw):
        self.hooks[name] = fn


checks = adapter.sibling("checks")
checks.tests_sentence = lambda *a, **k: None  # the test run has its own cases
ctx = Context()
checks.register(ctx, lambda session: (project, copy) if session == "boss" else None, None, adapter.unclean)
ctx.hooks["subagent_stop"](parent_session_id="boss", child_status="completed", child_summary="Pruned.", tool_call_history=[{"status": "ok"}])
reply = ctx.hooks["transform_llm_output"](response_text="Done.", session_id="boss") or ""
case("stop-says-so", "[Checked by SipNShip] A helper left its work copy unfinished" in reply and reply.endswith("Done."), reply)

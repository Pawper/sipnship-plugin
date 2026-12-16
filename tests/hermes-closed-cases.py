"""Prints one line per case: SipNShip's profile for Hermes rounds refuses every tool call unless a round has set it up, by whatever road
the profile is loaded (the runner, a gateway, a person's own hermes command). No Hermes is needed: the plugin's own hook is asked
directly, the way Hermes asks it. Argument: an empty folder to build in. Maya's rooftop-garden app is the sample project."""
import importlib.util
import json
import os
import sys
import tempfile

sys.dont_write_bytecode = True
base = os.path.abspath(sys.argv[1])
os.makedirs(base, exist_ok=True)
here = os.path.dirname(os.path.abspath(__file__))
plugin = os.path.join(os.path.dirname(here), "hermes", "__init__.py")
spec = importlib.util.spec_from_file_location("sipnship_rules", plugin, submodule_search_locations=[os.path.dirname(plugin)])
rules = importlib.util.module_from_spec(spec)
sys.modules["sipnship_rules"] = rules
spec.loader.exec_module(rules)

home = os.path.join(base, "rounds-profile")
os.makedirs(home, exist_ok=True)
open(os.path.join(home, "sipnship-clean-profile.txt"), "w").write("made by SipNShip\n")
plain = os.path.join(base, "builders-profile")
os.makedirs(plain, exist_ok=True)
copy = os.path.join(base, "copy")
os.makedirs(os.path.join(copy, "packages", "garden", "src"), exist_ok=True)
open(os.path.join(copy, "packages", "garden", "src", "water.ts"), "w").write("export const water = () => 1;\n")
record = os.path.join(base, "record.jsonl")
refusals = os.path.join(base, "refusals.jsonl")
NAMES = json.dumps(["packages/garden/src/water.ts"])
KEYS = ("HERMES_HOME", "SIPNSHIP_FENCE_COPY", "SIPNSHIP_FENCE_NAMES", "SIPNSHIP_FENCE_RECORD")


def ask(env, tool="read_file", args=None):
    for k in KEYS:
        os.environ.pop(k, None)
    os.environ.update(env)
    return rules._before_tool(tool, args if args is not None else {"path": "packages/garden/src/water.ts"}, session_id="s1")


def blocked(answer, words=None):
    return isinstance(answer, dict) and answer.get("action") == "block" and (words is None or words in answer.get("message", ""))


def say(name, ok, got=None):
    print(f"{name}={'ok' if ok else json.dumps(got, default=str)}")


ROUNDS = {"HERMES_HOME": home}
FULL = {**ROUNDS, "SIPNSHIP_FENCE_COPY": copy, "SIPNSHIP_FENCE_NAMES": NAMES, "SIPNSHIP_FENCE_RECORD": refusals}
WORDS = "SipNShip's own for rounds"
for name, env in {
    "no-copy-no-names-no-record": ROUNDS,
    "no-copy": {k: v for k, v in FULL.items() if k != "SIPNSHIP_FENCE_COPY"},
    "empty-copy": {**FULL, "SIPNSHIP_FENCE_COPY": ""},
    "no-names": {k: v for k, v in FULL.items() if k != "SIPNSHIP_FENCE_NAMES"},
    "empty-names": {**FULL, "SIPNSHIP_FENCE_NAMES": "[]"},
    "names-not-a-list": {**FULL, "SIPNSHIP_FENCE_NAMES": "\"packages/garden/src/water.ts\""},
    "names-not-text": {**FULL, "SIPNSHIP_FENCE_NAMES": "[1]"},
    "names-unreadable": {**FULL, "SIPNSHIP_FENCE_NAMES": "not json"},
    "no-record": {k: v for k, v in FULL.items() if k != "SIPNSHIP_FENCE_RECORD"},
}.items():
    got = ask(env)
    say(f"profile-for-rounds-refuses-when-{name}", blocked(got, WORDS), got)
# Every tool, not only the file tools, and not only a read.
for tool, args in (("terminal", {"command": "echo"}), ("write_file", {"path": "packages/garden/src/water.ts", "content": "x"}), ("file_issue", {}), ("execute_code", {"code": "1"})):
    got = ask(ROUNDS, tool, args)
    say(f"profile-for-rounds-refuses-{tool}-with-no-setup", blocked(got, WORDS), got)
lines = [json.loads(l) for l in open(refusals)]
say("every-refusal-is-recorded-as-a-refusal", len(lines) == 7 and all(l["verdict"] == "refuse" for l in lines), lines)  # 7 of the 9 setups name a record

# A round that is set up: a call inside the copy goes through and is recorded; one outside is refused and recorded.
FULL = {**FULL, "SIPNSHIP_FENCE_RECORD": record}
ok = ask(FULL)
inside = [json.loads(l) for l in open(record)] if os.path.exists(record) else []
say("set-up-round-lets-a-read-in-the-copy-through", not blocked(ok) and len(inside) == 1 and inside[0]["verdict"] == "allow" and inside[0]["tool"] == "read_file" and inside[0]["session"] == "s1", [ok, inside])
outside_file = os.path.join(tempfile.mkdtemp(prefix="sipnship-closed-"), "saved-sign-in.txt")
got = ask(FULL, "read_file", {"path": outside_file})
lines = [json.loads(l) for l in open(record)]
say("set-up-round-refuses-a-read-outside-and-records-it", blocked(got) and len(lines) == 2 and lines[1]["verdict"] == "refuse", [got, lines])
# A record that cannot be kept means the call is not done.
got = ask({**FULL, "SIPNSHIP_FENCE_RECORD": os.path.join(base, "no-such-folder", "record.jsonl")})
say("a-record-that-cannot-be-kept-refuses", blocked(got, "record"), got)

# The builder's own Hermes profile (no mark) is not changed: no copy, no names, no record, and a read is still not refused.
got = ask({"HERMES_HOME": plain})
say("the-builders-own-profile-is-not-held-to-it", not blocked(got), got)

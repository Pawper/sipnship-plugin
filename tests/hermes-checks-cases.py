"""Prints one line per case for the "SipNShip runs a helper's tests itself" block. Argument: a throwaway project
folder holding the projects hermes-run-tests-cases.js builds with `fixture`. No model, no network.
"""
import importlib.util
import json
import os
import sys

sys.dont_write_bytecode = True
here = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "hermes")
spec = importlib.util.spec_from_file_location("sipnship_hermes", os.path.join(here, "__init__.py"), submodule_search_locations=[here])
plugin = importlib.util.module_from_spec(spec)
sys.modules["sipnship_hermes"] = plugin  # as Hermes loads it: a package, so the pieces find each other
spec.loader.exec_module(plugin)
from sipnship_hermes import checks, proof  # noqa: E402

copy, clean = os.path.join(sys.argv[1], "fixture"), os.path.join(sys.argv[1], "clean")


def case(name, ok, got=None):
    print(f"{name}={'ok' if ok else repr(got)}")


case("none", checks.unverified({"tool_trace": []}) == "it ran nothing at all")
case("unrecorded", checks.unverified({}) == "there is no record of what it ran")
case("refused", checks.unverified({"tool_trace": [{"status": "error"}]}) == "everything it tried failed or was refused")
case("ran", checks.unverified({"tool_trace": [{"status": "ok"}]}) is None)

made = {"results": [{"summary": "The terminal answered: all done", "tool_trace": []}]}
text, notes = checks.mark(json.dumps(made), None)
data = json.loads(text)
case("marked", data["results"][0]["verified"] is False and data["results"][0]["summary"].startswith("UNVERIFIED: it ran nothing at all.")
     and notes == ["A helper's report is unverified: it ran nothing at all."], text)

honest = {"results": [{"summary": "Changed the watering", "tool_trace": [{"status": "ok"}]}]}
case("left", checks.mark(json.dumps(honest), None) == (None, []))
case("noresults", checks.mark("not json", None) == (None, []))

text, notes = checks.mark(json.dumps(honest), copy)
said = json.loads(text)["checked_by_sipnship"]
case("tests", said.startswith("SipNShip ran the tests for water.ts: PASSED (1 passed).") and len(notes) == 1, text)
case("proof", said.endswith("SipNShip found no proof for this change: it adds no test, and SipNShip sends only a change with a new test that fails without it."), said)
case("missing", proof.missing(copy) is not None and proof.missing(clean) is None)

claim = {"results": [{"summary": "All tests pass", "tool_trace": [{"status": "ok"}]}]}
text, notes = checks.mark(json.dumps(claim), clean)
case("claim", notes and "found no changed code to test" in notes[0], notes)


from sipnship_hermes import ship  # noqa: E402

ship.note_goal("delegate_task", {"tasks": [{"goal": "Water the beds twice."}]}, "boss")
ship.note_goal("terminal", {"goal": "ignored"}, "other")
case("goal", ship.goal_of("boss") == "Water the beds twice." and ship.goal_of("other") == "")
sentence = ship.open_change(clean, clean, "Nothing to send")
case("sent", sentence.startswith("SipNShip did not send this to GitHub: nothing changed. It stays in"), sentence)


class Context:
    def __init__(self):
        self.hooks = {}

    def register_hook(self, name, fn, **kw):
        self.hooks[name] = fn


ctx = Context()
checks.register(ctx, lambda session: ("/project", copy) if session == "boss" else None)
result = ctx.hooks["transform_tool_result"](tool_name="delegate_task", result=json.dumps(made), session_id="boss")
reply = ctx.hooks["transform_llm_output"](response_text="Done.", session_id="boss")
case("reply", result and reply.startswith("[Checked by SipNShip] A helper's report is unverified") and reply.endswith("Done."), reply)
case("once", ctx.hooks["transform_llm_output"](response_text="Done.", session_id="boss") is None)
case("other", ctx.hooks["transform_tool_result"](tool_name="terminal", result="x", session_id="boss") is None)
case("watch", ctx.hooks["pre_tool_call"](tool_name="delegate_task", args={"goal": "Water."}, session_id="s") is None and ship.goal_of("s") == "Water.")

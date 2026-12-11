"""The plugin's side of the "SipNShip sends a helper's change when the helper ran in the background" block.
Arguments: the project folder and the helper's work copy that hermes-background-cases.js built. No model, no network.
Prints one JSON line of what the hooks said and did.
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
from sipnship_hermes import checks, ship  # noqa: E402

home, copy, idle = sys.argv[1], sys.argv[2], sys.argv[3]
ISSUE = {"number": 4289, "title": "Edited comments on a held change are read again", "body": "Read an edited comment again."}


class Context:
    def __init__(self):
        self.hooks = {}

    def register_hook(self, name, fn, **kw):
        self.hooks[name] = fn


ctx = Context()
checks.register(ctx, lambda session: {"boss": (home, copy), "boss2": (home, copy), "quiet": (home, idle)}.get(session),
               lambda session: ISSUE if session in ("boss", "boss2") else None)
out = {"hooks": sorted(ctx.hooks)}

ship.note_goal("delegate_task", {"goal": "Work on issue 4289: build exactly what its text asks."}, "boss")
# What the coordinator's own tool call gets back when a helper is sent to the background: no report in it.
dispatched = json.dumps({"status": "dispatched", "delegation_id": "deleg_1", "message": "It runs in the background and reports back."})
out["dispatch_changed"] = ctx.hooks["transform_tool_result"](tool_name="delegate_task", result=dispatched, session_id="boss")
out["dispatch_reply"] = ctx.hooks["transform_llm_output"](response_text="It is running.", session_id="boss")

# The helper finishes later; the coordinator learns it from a message, but Hermes always fires this moment.
ctx.hooks["subagent_stop"](parent_session_id="boss", child_session_id="kid", child_status="completed",
                           child_summary="Done, committed.", tool_call_history=[{"status": "ok"}, {"status": "ok"}])
out["reply"] = ctx.hooks["transform_llm_output"](response_text="The helper is done.", session_id="boss")

# A foreground helper fires the same moment and then hands the report back as a tool result: the same work copy
# is checked and sent once, and the reply still says what happened.
report = json.dumps({"results": [{"summary": "Done", "tool_trace": [{"status": "ok"}]}]})
ctx.hooks["subagent_stop"](parent_session_id="boss2", child_status="completed", child_summary="Done",
                           tool_call_history=[{"status": "ok"}])
ctx.hooks["transform_tool_result"](tool_name="delegate_task", result=report, session_id="boss2")
out["again"] = ctx.hooks["transform_llm_output"](response_text="Done.", session_id="boss2")

# A helper that ran nothing is marked, whichever way it ran.
ctx.hooks["subagent_stop"](parent_session_id="quiet", child_status="completed", child_summary="Done", tool_call_history=[])
out["stranger"] = ctx.hooks["transform_llm_output"](response_text="x", session_id="quiet")
print(json.dumps(out))

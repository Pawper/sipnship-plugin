"""Prints one line per case for the "a Hermes reply links what waits on the builder" block. No model, no service.

The asks text is a fixture in the shape the asks tool gives.
"""
import importlib.util
import json
import os
import sys

sys.dont_write_bytecode = True
here = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "hermes", "__init__.py")
loaded = importlib.util.spec_from_file_location("sipnship_hermes", here, submodule_search_locations=[os.path.dirname(here)])
adapter = importlib.util.module_from_spec(loaded)
sys.modules["sipnship_hermes"] = adapter  # register() imports its neighbour checks as a package sibling
loaded.loader.exec_module(adapter)
links = adapter.sibling("links")

ASKS = """Water the beds on a schedule
Issue 41 on GitHub
Needs you
Maya's rooftop-garden app waits on a choice.
Review it: https://sipnship.dev/app/maya/rooftop-garden/work?review=41

Add a frost warning
Pull request 52 on GitHub
Needs you
Review it: https://sipnship.dev/app/maya/rooftop-garden/work?review=52

Show the compost log
Issue 60 on GitHub
Your agent is on it
Your answer: Yes
Chosen by: maya"""


def show(name, ok, got=None):
    print(f"{name}={'ok' if ok else repr(got)}")


class Ctx:
    hooks = {}

    def register_tool(self, *_):
        pass

    def register_hook(self, name, call, **more):
        self.hooks.setdefault(name, []).append(call)  # several adapters may hook one name; links registers first


adapter.register(Ctx())
tool, reply = Ctx.hooks.get("transform_tool_result", [None])[0], Ctx.hooks.get("transform_llm_output", [None])[0]
show("hooks", bool(tool and reply))
show("quiet", tool(tool_name="mcp_sipnship_asks", result=json.dumps({"result": ASKS}), session_id="s") is None)

said = reply(response_text="Two wait on you: #41 and #52. #60 is done. Not `#41` here, and #77 is unknown.", session_id="s")
show("linked", said is not None and "[#41](https://sipnship.dev/app/maya/rooftop-garden/work?review=41)" in said
     and "[#52](https://sipnship.dev/app/maya/rooftop-garden/work?review=52)" in said, said)
show("left", said is not None and "#60 is done" in said and "`#41`" in said and "#77 is unknown" in said, said)
show("twice", reply(response_text=said, session_id="s") is None)
show("other", reply(response_text="#41 waits", session_id="elsewhere") is None)
tool(tool_name="read_file", result=ASKS, session_id="t")
show("notasks", reply(response_text="#41 waits", session_id="t") is None)
tool(tool_name="mcp_sipnship_asks", result="Nothing waits on you.", session_id="s")
show("cleared", reply(response_text="#41 waits", session_id="s") is None)

"""Prints one line per case for the "a Hermes agent files an issue" block. Argument: a throwaway project.

The project's issue script is a stub that records what it was given: no GitHub and no model is used.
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
tool = adapter.sibling("file_issue")
project = sys.argv[1]
os.makedirs(project + "/scripts", exist_ok=True)
with open(project + "/scripts/issue-open.sh", "w", newline="\n") as f:
    f.write('printf "%s|%s|%s|%s|%s\\n" "$1" "$3" "$SIPNSHIP_AGENT" "$(head -n 1 "$2")" "$ISSUE_OPEN_TOUCHES_LATER" > "$(dirname "$0")/seen.txt"\n'
            'echo "https://github.com/example/app/issues/77"\n')


def show(name, ok, got=None):
    print(f"{name}={'ok' if ok else repr(got)}")


class Ctx:
    tools = {}

    def register_tool(self, name, toolset, schema, handler):
        self.tools[name] = (schema, handler)

    def register_hook(self, *_, **__):
        pass


adapter.register(Ctx())
schema, handler = Ctx.tools.get("file_issue", (None, None))
show("registered", bool(schema) and schema["name"] == "file_issue" and schema["parameters"]["required"] == ["title", "words"], schema)

said = json.loads(tool.handle({"title": "Show when beds were watered. Also more.", "words": "Fixes #12 by showing the date."}, project))
seen = open(project + "/scripts/seen.txt").read().strip().split("|")
show("filed", said == {"filed": 77}, said)
show("script", seen[0] == "Show when beds were watered" and seen[1] == "state:ready" and seen[2] == "Hermes" and seen[4] == "1", seen)
show("words", seen[3].startswith("about #12 by showing"), seen)
show("empty", "error" in json.loads(tool.handle({"title": "", "words": "x"}, project)))
os.remove(project + "/scripts/issue-open.sh")
lost = json.loads(tool.handle({"title": "A", "words": "b"}, project))
show("lost", "no issue script" in lost.get("error", ""), lost)

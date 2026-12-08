"""Prints one line per case for the "a Hermes agent meets the same rules" block. Argument: a throwaway project.

Each call is made from a folder that is not the project, as Hermes' background service does.
"""
import os
import sys

sys.dont_write_bytecode = True
sys.path.insert(0, os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "hermes"))
import importlib.util  # noqa: E402

spec = importlib.util.spec_from_file_location("sipnship_hermes", os.path.join(sys.path[0], "__init__.py"))
adapter = importlib.util.module_from_spec(spec)
spec.loader.exec_module(adapter)

project = sys.argv[1]


def case(name, tool, args, words):
    said = adapter.refusal(tool, {"workdir": project, **args})
    ok = said is None if words is None else bool(said) and words in said
    print(f"{name}={'ok' if ok else repr(said)}")


case("delete", "terminal", {"command": "rm notes.txt"}, "never deletes files")
case("force", "terminal", {"command": "git push --force origin main"}, "force")
case("merge", "terminal", {"command": "gh pr merge 12 --squash"}, "merges through its queue")
case("patch", "patch", {"patch": "*** Begin Patch\n*** Delete File: notes.txt\n*** End Patch"}, "never deletes files")
case("typed", "process", {"action": "submit", "data": "rm notes.txt"}, "never deletes files")
case("code", "execute_code", {"code": "print(1)"}, "cannot read code")
case("plain", "terminal", {"command": "git status"}, None)
case("write", "write_file", {"path": "notes.txt", "content": "hello"}, None)
case("read", "read_file", {"path": "notes.txt"}, None)

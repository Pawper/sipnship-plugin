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
case("force", "terminal", {"command": "git push --force origin main"}, "pushing is not")
case("merge", "terminal", {"command": "gh pr merge 12 --squash"}, "writing to GitHub is not")
case("patch", "patch", {"patch": "*** Begin Patch\n*** Delete File: notes.txt\n*** End Patch"}, "never deletes files")
case("typed", "process", {"action": "submit", "data": "rm notes.txt"}, "never deletes files")
case("code", "execute_code", {"code": "print(1)"}, "cannot read code")
case("plain", "terminal", {"command": "git status"}, None)
case("write", "write_file", {"path": "notes.txt", "content": "hello"}, None)
case("read", "read_file", {"path": "notes.txt"}, None)
case("push", "terminal", {"command": "git push origin HEAD"}, "not for an agent here")
case("remote", "terminal", {"command": "git remote add up https://github.com/a/b"}, "not for an agent here")
case("ghwrite", "terminal", {"command": "gh pr create --fill"}, "not for an agent here")
case("restore", "terminal", {"command": "unset GH_TOKEN; ./ship"}, "not for an agent here")

ran = adapter._before_tool("terminal", {"command": "git status", "workdir": project}) or {}
command = ran.get("args", {}).get("command", "")
print("hidden=" + ("ok" if ran.get("action") == "modify" and "GH_TOKEN='blocked-by-sipnship'" in command
                   and command.endswith("; git status") else repr(ran)))


# The pointer SipNShip writes into Hermes: it loads these rules, and refuses everything if they are gone.
class Hooks(list):
    def register_hook(self, name, call):
        self.append((name, call))


def pointed(source):
    loaded = importlib.util.spec_from_file_location("pointer", source)
    module = importlib.util.module_from_spec(loaded)
    loaded.loader.exec_module(module)
    return module


hooks = Hooks()
pointed(sys.argv[2]).register(hooks)
said = hooks[0][1](tool_name="terminal", args={"command": "rm notes.txt", "workdir": project}) or {}
print("pointer=" + ("ok" if "never deletes" in said.get("message", "") else repr(said)))
lost, hooks = pointed(sys.argv[2]), Hooks()
lost._SOURCE = project + "/nowhere.py"
lost.register(hooks)
said = hooks[0][1](tool_name="read_file", args={}) or {}
print("lost=" + ("ok" if said.get("action") == "block" else repr(said)))

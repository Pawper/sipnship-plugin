"""Prints one line per case for the "a Hermes agent meets the same rules" block. Argument: a throwaway project.

Each call is made from a folder that is not the project, as Hermes' background service does.
"""
import os
import subprocess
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

# A hand-off, then the helper's own calls: one rewrite carries both the move and the missing sign-in.
os.environ["GIT_AUTHOR_NAME"] = os.environ["GIT_COMMITTER_NAME"] = "t"
os.environ["GIT_AUTHOR_EMAIL"] = os.environ["GIT_COMMITTER_EMAIL"] = "t@t"
subprocess.run(["git", "-C", project, "commit", "-q", "--allow-empty", "-m", "start"], check=True)
given = adapter._before_tool("delegate_task", {"goal": f"Fix {project}/notes.txt", "workdir": project}, session_id="boss") or {}
root, copy = adapter.handoff("boss") or ("", "")
print("copy=" + ("ok" if copy and os.path.isdir(copy) and copy in given["args"]["context"]
                 and given["args"]["goal"] == f"Fix {copy}/notes.txt" else repr(given)))
adapter._helper_started(parent_session_id="boss", child_session_id="helper")
ran = adapter._before_tool("terminal", {"command": f"cat {root}/notes.txt", "workdir": root}, session_id="helper") or {}
sent = ran.get("args", {})
print("moved=" + ("ok" if sent.get("workdir") == copy and sent.get("command", "").endswith(f"; cat {copy}/notes.txt")
                  and "GH_TOKEN='blocked-by-sipnship'" in sent["command"] else repr(ran)))
wrote = adapter._before_tool("write_file", {"path": "notes.txt", "content": "x"}, session_id="helper") or {}
print("file=" + ("ok" if wrote.get("args", {}).get("path") == copy + "/notes.txt" else repr(wrote)))


# The pointer SipNShip writes into Hermes: it loads these rules, and refuses everything if they are gone.
class Hooks(list):
    def register_hook(self, name, call, **_):
        self.append((name, call))

    def register_tool(self, *_):
        pass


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


# A pointer written before this fix loads the file by its path with no package; it must keep working unchanged.
OLD_POINTER = """
import importlib.util, sys
def register(ctx):
    spec = importlib.util.spec_from_file_location("sipnship_rules", _SOURCE)
    module = importlib.util.module_from_spec(spec)
    sys.modules["sipnship_rules"] = module
    spec.loader.exec_module(module)
    module.register(ctx)
"""
old = {"_SOURCE": os.path.join(os.path.dirname(sys.path[0]), "hermes", "__init__.py")}
for name in [n for n in sys.modules if n.startswith("sipnship_hermes")]:
    del sys.modules[name]
exec(OLD_POINTER, old)
hooks = Hooks()
try:
    old["register"](hooks)
    said = hooks[0][1](tool_name="terminal", args={"command": "rm notes.txt", "workdir": project}) or {}
    print("oldpointer=" + ("ok" if "never deletes" in said.get("message", "") and len(hooks) >= 4 else repr(said)))
except Exception as error:
    print("oldpointer=" + repr(error))

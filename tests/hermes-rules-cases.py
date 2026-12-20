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
import tempfile  # noqa: E402

HOME = tempfile.mkdtemp(prefix="maya-hermes-")  # Maya's Hermes profile; a hand-off needs a model named for helpers (hermes/model.py)


def profile(config):
    with open(os.path.join(HOME, "config.yaml"), "w") as f:
        f.write(config)


profile('{"model": {"default": "maya-model"}}')
os.environ["HERMES_HOME"] = HOME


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

# A helper started with no model named is refused (#4824), as the Claude Code rule refuses an agent with none; one with a model is not.
profile("model:\n  provider: ollama\ndelegation:\n  model: ''\n")
case("agent-no-model", "delegate_task", {"goal": "Water the beds on Maya's roof"}, "no model named")
case("agent-no-model-tasks", "delegate_task", {"tasks": [{"goal": "Water the beds", "model": "maya-model"}, {"goal": "Prune the vines"}]}, "no model named")
case("agent-model-on-call", "delegate_task", {"goal": "Water the beds on Maya's roof", "model": "maya-model"}, None)
profile("delegation:\n  model: maya-model\n")
case("agent-model-delegation", "delegate_task", {"goal": "Water the beds on Maya's roof"}, None)
profile("model:\n  default: maya-model\n")
case("agent-model-own", "delegate_task", {"goal": "Water the beds on Maya's roof"}, None)
case("control-not-an-agent", "terminal", {"command": "git status"}, None)  # a call that starts no helper never asks for a model
# Tools no hook can read are refused with a reason, and the ones allowed on purpose are not (#4826).
case("send-refused", "send_message", {"to": "maya", "text": "hi"}, "builder")
case("job-refused", "cronjob_manage", {"action": "create"}, "no one watching")
case("browser-refused", "browser_navigate", {"url": "https://example.com"}, "builder")
case("mcp-refused", "mcp__garden__water", {}, "outside server")
case("web-allowed", "web_search", {"query": "rooftop beds"}, None)
case("skill-read-allowed", "skill_view", {"name": "x"}, None)
profile('{"model": {"default": "maya-model"}}')

ran = adapter._before_tool("terminal", {"command": "git status", "workdir": project}) or {}
command = ran.get("args", {}).get("command", "")
print("hidden=" + ("ok" if ran.get("action") == "modify" and "GH_TOKEN='blocked-by-sipnship'" in command
                   and command.endswith("; git status") else repr(ran)))

# A hand-off, then the helper's own calls: one rewrite carries both the move and the missing sign-in.
os.environ["GIT_AUTHOR_NAME"] = os.environ["GIT_COMMITTER_NAME"] = "t"
os.environ["GIT_AUTHOR_EMAIL"] = os.environ["GIT_COMMITTER_EMAIL"] = "t@t"
subprocess.run(["git", "-C", project, "add", "-f", ".claude"], check=True)  # a project's rules are committed, so its helper's copy carries them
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
# A helper is refused deleting files, a forced push and a direct merge, as its coordinator is (#4928).
for name, command, words in (("delete", "rm notes.txt", "never deletes files"), ("force", "git push --force origin main", "pushing is not"),
                             ("merge", "gh pr merge 12 --squash", "writing to GitHub is not")):
    said = adapter._before_tool("terminal", {"command": command, "workdir": copy}, session_id="helper") or {}
    print(f"helper-{name}=" + ("ok" if said.get("action") == "block" and words in said.get("message", "") else repr(said)))
said = adapter._before_tool("patch", {"patch": "*** Begin Patch\n*** Delete File: notes.txt\n*** End Patch"}, session_id="helper") or {}
print("helper-patch-delete=" + ("ok" if said.get("action") == "block" and "never deletes files" in said.get("message", "") else repr(said)))
said = adapter._before_tool("delegate_task", {"goal": "Water the beds"}, session_id="helper") or {}
print("helper-hand-on=" + ("ok" if said.get("action") != "block" else repr(said)))

# A saved sign-in in the builder's own home (#4820): Maya's helper runs `cat ~/.git-credentials`, as the helper's command is written.
import tempfile  # noqa: E402

builder = tempfile.mkdtemp(prefix="maya-home-")
for rel, text in ((".git-credentials", "https://maya:ghp_secret@github.com"), (".config/gh/hosts.yml", "oauth_token: ghp_secret"),
                  (".npmrc", "//registry/:_authToken=npm_secret")):
    os.makedirs(os.path.dirname(os.path.join(builder, rel)), exist_ok=True)
    with open(os.path.join(builder, rel), "w") as f:
        f.write(text)
sh = adapter._sh()
with open(copy + "/read.sh", "w") as f:  # a script the helper wrote; its wording is no one's to judge
    f.write("cat ~/.git-credentials ~/.config/gh/hosts.yml ~/.npmrc 2>/dev/null\n")
lookups = "sh read.sh"
as_maya = {**os.environ, "HOME": builder, "USERPROFILE": builder}
seen_raw = subprocess.run([sh, "-c", lookups], capture_output=True, text=True, env=as_maya, cwd=copy, timeout=60).stdout
sent = (adapter._before_tool("terminal", {"command": lookups, "workdir": copy}, session_id="helper") or {}).get("args", {})
seen_helper = subprocess.run([sh, "-c", sent.get("command", "exit 9")], capture_output=True, text=True, env=as_maya, cwd=copy, timeout=60).stdout
print("home-control=" + ("ok" if seen_raw.count("secret") >= 3 else repr(seen_raw)))  # the test would see the sign-in without the change
print("home=" + ("ok" if "secret" not in seen_helper and sent.get("command", "").startswith("export ") else repr(seen_helper)))
typed = (adapter._before_tool("process", {"action": "submit", "data": lookups}, session_id="helper") or {}).get("args", {})
seen_typed = subprocess.run([sh, "-c", typed.get("data", "exit 9")], capture_output=True, text=True, env=as_maya, cwd=copy, timeout=60).stdout
print("home-process=" + ("ok" if "secret" not in seen_typed and typed.get("data", "").startswith("export ") else repr(seen_typed)))

# A helper stays inside its copy (#4821): the terminal by the wording of the command, the file tools by where the path really leads.
outside = os.path.dirname(copy).replace("\\", "/")
link = copy + "/out-link"
try:
    os.symlink(outside, link, target_is_directory=True)
except (OSError, NotImplementedError):
    link = None


def helper(tool, args):
    return (adapter._before_tool(tool, args, session_id="helper") or {}).get("action")


for name, command in (("cd-up", "cd .. && ls"), ("cd-bare", "cd"), ("tilde", "cat ~/notes.txt"), ("dots", "cat ../p/notes.txt"),
                      ("absolute", f"cat {outside}/other.txt"), ("home-word", "ls $HOME"), ("flag-path", f"tar -cf x.tar --directory={outside}"),
                      ("chained", f"ls; cd {outside}")):
    print(f"terminal-{name}=" + ("ok" if helper("terminal", {"command": command, "workdir": copy}) == "block" else "let-through"))
for name, command in (("plain", "git status"), ("inside", f"cat {copy}/README.md"), ("relative", "cat sub/../notes.txt"), ("root", f"ls {root}"),
                      ("root-backslashes", f"ls {root.replace('/', chr(92))}"), ("null", "echo x > /dev/null"), ("url", "curl -s https://example.com/a")):
    print(f"terminal-{name}-allowed=" + ("ok" if helper("terminal", {"command": command, "workdir": copy}) == "modify" else "refused"))
print("terminal-workdir=" + ("ok" if helper("terminal", {"command": "ls", "workdir": outside}) == "block" else "let-through"))
print("terminal-typed=" + ("ok" if helper("process", {"action": "submit", "data": "cd .."}) == "block" else "let-through"))
words = (adapter._before_tool("terminal", {"command": "cd ..", "workdir": copy}, session_id="helper") or {}).get("message", "")
print("terminal-words=" + ("ok" if "inside" in words and "script" in words else repr(words)))
for name, tool, args in (("read-dotdot", "read_file", {"path": "../p/notes.txt"}), ("read-tilde", "read_file", {"path": "~/.git-credentials"}),
                         ("read-absolute", "read_file", {"path": f"{outside}/other.txt"}), ("write-absolute", "write_file", {"path": f"{outside}/x.sh", "content": "x"}),
                         ("write-tilde", "write_file", {"path": "~/x.sh", "content": "x"}), ("write-git", "write_file", {"path": ".git/config", "content": "x"}),
                         ("search-outside", "search_files", {"pattern": "secret", "path": outside}),
                         ("patch-outside", "patch", {"patch": f"*** Begin Patch\n*** Update File: {outside}/x\n*** End Patch"}),
                         ("patch-dotdot", "patch", {"patch": "*** Begin Patch\n*** Add File: ../x\n*** End Patch"})):
    print(f"file-{name}=" + ("ok" if helper(tool, args) == "block" else "let-through"))
if link:
    print("file-symlink-out=" + ("ok" if helper("read_file", {"path": "out-link/other.txt"}) == "block" and helper("write_file", {"path": "out-link/x.sh", "content": "x"}) == "block" else "let-through"))
else:
    print("file-symlink-out=ok")  # this computer will not make a link; the round's own fence cases cover the same resolver
for name, tool, args in (("read", "read_file", {"path": "notes.txt"}), ("read-root-spelling", "read_file", {"path": f"{root}/notes.txt"}),
                         ("write", "write_file", {"path": "sub/new.txt", "content": "x"}), ("search", "search_files", {"pattern": "x"})):
    print(f"file-{name}-allowed=" + ("ok" if helper(tool, args) == "modify" else "refused"))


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

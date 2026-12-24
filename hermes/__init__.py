"""SipNShip's rules, in Hermes.

A translator and nothing else: the rules are the hooks the Claude Code plugin declares in ../hooks/hooks.json.
A Hermes tool call is put in the shape those hooks read, the same commands are run, and a refusal is passed on in
the hook's own words. A rule added there holds here with no change to this file.

An agent here holds no GitHub sign-in: the hooks are told so (SIPNSHIP_NO_SIGN_IN), and each command is run with the
settings ../hooks/node/no-sign-in.js gives, so a script it goes on to run cannot sign in either.

Work handed to a helper happens in a work copy made by ../scripts/work-copy.sh, and the helper's commands and file
edits are moved into it. This is the only place a command is rewritten: Hermes keeps one plugin's rewrite of a key,
so a second one would undo the first. Another plugin that needs the copy asks handoff().
"""
import importlib.util
import json
import os
import re
import shutil
import subprocess
import sys
import types

FILE_TOOLS = ("read_file", "write_file", "patch", "search_files")
_copies = {}   # a coordinator's session id -> (project folder, the work copy of its latest hand-off)
_helpers = {}  # a helper's session id -> the same
PLUGIN = os.path.dirname(os.path.dirname(os.path.realpath(__file__))).replace("\\", "/")
_FILE_LINE = re.compile(r"(?m)^\*\*\* (Add|Update|Delete) File: (.+?)\s*$")


def events(tool_name, args, folder):
    """The Claude Code tool calls that stand for one Hermes call, as (tool name, tool input)."""
    args = args if isinstance(args, dict) else {}

    def shell(command):
        return ("Bash", {"command": command, "description": "A Hermes agent's command"})

    def edit(tool, path, **more):
        return (tool, {"file_path": os.path.join(folder, str(path)).replace("\\", "/"), **more})

    if tool_name == "terminal":
        return [shell(str(args.get("command", "")))]
    if tool_name in ("process", "process_manage") and args.get("data"):  # text typed into a running shell is a command too
        return [shell(str(args["data"]))]
    if tool_name == "delegate_task":  # a helper started: the agent-model rule judges it as an Agent call
        tasks = [t for t in args["tasks"] if isinstance(t, dict)] if isinstance(args.get("tasks"), list) else [args]
        return [("Agent", {"description": str(t.get("goal", ""))[:200], "prompt": f'{t.get("goal", "")}\n{t.get("context", "")}'.strip(),
                           "model": sibling("model").named(t, args)}) for t in tasks]
    if tool_name == "write_file":
        return [edit("Write", args.get("path", ""), content=str(args.get("content", "")))]
    if tool_name == "patch":
        if not isinstance(args.get("patch"), str):
            return [edit("Edit", args.get("path", ""), old_string=str(args.get("old_string", "")),
                         new_string=str(args.get("new_string", "")))]
        # One patch text can name many files; a deletion in it is the same act as `rm`.
        return [shell(f'rm "{path}"') if verb == "Delete" else edit("Edit", path)
                for verb, path in _FILE_LINE.findall(args["patch"])]
    return []


def sibling(name):
    """Another file of this plugin, loaded as a part of one package called sipnship_hermes. Hermes may load this file by
    its path alone, as an installed pointer does, and then a neighbour's own `from . import x` has no package to start
    from; so the package is made here, once, whether or not this file was loaded as one."""
    package = sys.modules.get("sipnship_hermes")
    if package is None or not hasattr(package, "__path__"):
        package = types.ModuleType("sipnship_hermes")
        package.__path__ = [os.path.dirname(os.path.realpath(__file__))]
        sys.modules["sipnship_hermes"] = package
    return importlib.import_module("sipnship_hermes." + name)


def _sh():
    """A POSIX shell: Git's own on Windows, where a bare `sh` or `bash` may be missing or be another system's."""
    git = shutil.which("git")
    if os.name == "nt" and git:
        found = os.path.join(os.path.dirname(os.path.dirname(git)), "bin", "sh.exe")
        if os.path.exists(found):
            return found
    return shutil.which("sh")


def _folder(args):
    """The folder the agent is working in. Never Hermes' own service folder, where a rule would find no project."""
    here = args.get("workdir") if isinstance(args, dict) else None
    if not here:
        try:
            from agent.runtime_cwd import resolve_agent_cwd
            here = str(resolve_agent_cwd())
        except ImportError:
            here = os.getcwd()
    return str(here)


def _project(folder):
    r = subprocess.run(["git", "-C", folder, "rev-parse", "--show-toplevel"], capture_output=True, text=True, timeout=30)
    return r.stdout.strip() if r.returncode == 0 else folder


def no_sign_in():
    """The settings that put the GitHub sign-in out of reach; raises when they cannot be had."""
    r = subprocess.run(["node", PLUGIN + "/hooks/node/no-sign-in.js"], capture_output=True, text=True, timeout=30, check=True)
    return json.loads(r.stdout)


def refusal(tool_name, args, session_id=""):
    """The hooks' own words when they refuse this call, else None."""
    kept_out = sibling("tools").refusal(tool_name)  # a tool no hook can read is refused by default, with its reason
    if kept_out:
        return kept_out
    folder = _folder(args)
    calls = events(tool_name, args, folder)
    if not calls:
        return None
    if tool_name == "delegate_task" and any(not call[1]["model"] for call in calls):
        return ("SipNShip does not hand work to a helper with no model named, because it would run on whatever default this setup has. "
                "Name one for helpers: set `delegation.model` in this Hermes profile's config.yaml (or give the call a `model`).")
    with open(PLUGIN + "/hooks/hooks.json", encoding="utf-8") as f:
        groups = json.load(f)["hooks"]["PreToolUse"]
    sh = _sh()
    if not sh:
        return "SipNShip's rules could not run here (no shell was found), so this was not done."
    env = {**os.environ, **no_sign_in(), "SIPNSHIP_NO_SIGN_IN": "1",
           "CLAUDE_PLUGIN_ROOT": PLUGIN, "CLAUDE_PROJECT_DIR": _project(folder).replace("\\", "/")}
    for claude_tool, tool_input in calls:
        event = json.dumps({"hook_event_name": "PreToolUse", "tool_name": claude_tool, "tool_input": tool_input,
                            "cwd": folder.replace("\\", "/"), "session_id": session_id}, ensure_ascii=False)
        for group in groups:
            if not re.fullmatch(group.get("matcher", ".*"), claude_tool):
                continue
            for hook in group["hooks"]:
                r = subprocess.run([sh, "-c", hook["command"]], input=event, cwd=folder, env=env, capture_output=True,
                                   text=True, encoding="utf-8", errors="replace", timeout=hook.get("timeout", 60))
                if r.returncode == 2:  # Claude Code's own meaning: refused, with the reason on standard error
                    return r.stderr.strip() or "SipNShip refused this."
    return None


def unclean(copy, session_id=""):
    """In plain words what a helper left in its work copy, as the SubagentStop hook require-clean-worktree reads it; None when it is
    clean, or when the rule cannot be run. A work copy is a clone, not a linked worktree, so the hook is told it is one."""
    sh = _sh()
    if not sh:
        return None
    with open(PLUGIN + "/hooks/hooks.json", encoding="utf-8") as f:
        groups = json.load(f)["hooks"]["SubagentStop"]
    event = json.dumps({"hook_event_name": "SubagentStop", "cwd": copy, "session_id": session_id}, ensure_ascii=False)
    env = {**os.environ, "CLAUDE_PLUGIN_ROOT": PLUGIN, "CLAUDE_PROJECT_DIR": copy, "SIPNSHIP_WORK_COPY": "1"}
    for hook in [h for g in groups for h in g["hooks"] if "require-clean-worktree" in h["command"]]:
        r = subprocess.run([sh, "-c", hook["command"]], input=event, cwd=copy, env=env, capture_output=True, text=True,
                           encoding="utf-8", errors="replace", timeout=hook.get("timeout", 20) + 30)
        if r.returncode == 2:
            return "A helper left its work copy unfinished. " + r.stderr.strip().replace("Not done yet, because a clean folder is part of done: ", "")
    return None


_home = []  # the one empty home folder of this process, made when a helper first needs it


def helper_environment():
    """The settings for a helper's command: no sign-in, and an empty home with empty config and cache folders, so a saved sign-in
    file (git's, gh's, ssh's, npm's, another tool's) is not found. The package caches stay, as a round's do (no-sign-in.js emptyHome)."""
    if not _home:
        import tempfile
        _home.append(tempfile.mkdtemp(prefix="sipnship-helper-home-").replace("\\", "/"))
    r = subprocess.run(["node", PLUGIN + "/hooks/node/no-sign-in.js", "--home", _home[0]], capture_output=True, text=True,
                       timeout=30, check=True)
    return json.loads(r.stdout)


def _export(env):
    """`export` of each setting, for a command to run behind."""
    return "export " + " ".join(f"{key}='{str(value).replace(chr(39), chr(39) + chr(92) + chr(39) + chr(39))}'" for key, value in env.items()) + "; "


def helper_refusal(tool_name, args, root, copy):
    """In plain words why a helper's call was not done, when it reaches outside its work copy; else None. The file tools are held by
    the round's own resolver (fence.py); the terminal by the wording of its command, which a script the helper writes gets past."""
    fence = sibling("fence")
    if tool_name in FILE_TOOLS:
        mine = dict(args)
        if mine.get("path") is not None:
            mine["path"] = moved(str(mine["path"]), root, copy)
        if isinstance(mine.get("patch"), str):
            mine["patch"] = moved(mine["patch"], root, copy)
        return fence.where(tool_name, mine, copy)
    if tool_name == "terminal":
        return fence.terminal_words(moved(str(args.get("command", "")), root, copy), copy,
                                    moved(str(args.get("workdir") or copy), root, copy))
    if tool_name == "process" and args.get("data"):
        return fence.terminal_words(moved(str(args["data"]), root, copy), copy)
    return None


def handoff(session_id):
    """(project folder, work copy) of this coordinator's latest hand-off, or None."""
    return _copies.get(session_id or "")


def make_copy(folder):
    """A new work copy of the project the folder is in; raises with the reason when it cannot be made."""
    sh = _sh()
    if not sh:
        raise RuntimeError("no shell was found")
    r = subprocess.run([sh, PLUGIN + "/scripts/work-copy.sh", folder.replace("\\", "/")], capture_output=True,
                       text=True, encoding="utf-8", errors="replace", timeout=450)
    if r.returncode != 0:
        raise RuntimeError(" ".join(r.stderr.split())[-400:] or "the work copy could not be made")
    return r.stdout.strip().splitlines()[-1]


def moved(text, root, copy):
    """The text with every spelling of the project's folder replaced by the work copy's."""
    spellings = [root, root.replace("/", "\\")]
    if root[1:2] == ":":
        spellings.append("/" + root[0].lower() + root[2:])
    pattern = "(?i)(" + "|".join(re.escape(x) for x in spellings) + r")(?![\w-])"
    return re.sub(pattern, lambda _: copy, text)


def redirect(tool_name, args, root, copy):
    """The arguments to change so a helper's call stays in its work copy."""
    if tool_name == "terminal":
        return {"command": moved(str(args.get("command", "")), root, copy),
                "workdir": moved(str(args.get("workdir") or copy), root, copy)}
    if tool_name == "patch" and isinstance(args.get("patch"), str):  # many files named inside one patch text
        relative = r"(?m)^(\*\*\* (?:Add|Update|Delete) File: )(?![A-Za-z]:|/)"
        return {"patch": re.sub(relative, lambda m: m.group(1) + copy + "/", moved(args["patch"], root, copy))}
    if tool_name in FILE_TOOLS:
        path = moved(str(args.get("path") or "."), root, copy)
        if not os.path.isabs(path) and not path.startswith("/"):
            path = copy if path == "." else copy + "/" + path
        return {"path": path}
    return {}


def brief(args, root, copy):
    """A hand-off's arguments with the work copy written into every task."""
    where = f"Your work folder is {copy}. It is your own copy, with packages installed. Change files only there."
    where += sibling("proof").TOLD  # what SipNShip will check afterwards, said first

    def task(item):
        out = {key: moved(value, root, copy) if isinstance(value, str) else value
               for key, value in item.items() if key in ("goal", "context")}
        out["context"] = (where + "\n" + out.get("context", "")).strip()
        return {**item, **out}

    if isinstance(args.get("tasks"), list):
        return {"tasks": [task(t) if isinstance(t, dict) else t for t in args["tasks"]]}
    return {key: value for key, value in task(args).items() if key in ("goal", "context")}


def _helper_started(parent_session_id="", child_session_id="", **_):
    where = _copies.get(parent_session_id or "")
    if where and child_session_id:
        _helpers[child_session_id] = where


ROUNDS_MARK = "sipnship-clean-profile.txt"  # written by SipNShip into the profile it makes for rounds, and nowhere else
RECORD = "SIPNSHIP_FENCE_RECORD"


def rounds_profile():
    """Whether this process loaded SipNShip's profile for rounds (by the file only SipNShip writes there), by whatever road."""
    home = os.environ.get("HERMES_HOME", "")
    return bool(home) and os.path.exists(os.path.join(home, ROUNDS_MARK))


def _record(event, **fields):
    """One line to the round's record, a file outside the copy that the agent cannot write. True when it was written."""
    where = os.environ.get(RECORD, "")
    if not where:
        return False
    try:
        import time
        with open(where, "a", encoding="utf-8", newline="") as f:
            f.write(json.dumps({"event": event, "pid": os.getpid(), "time": time.time(), **fields}) + "\n")
        return True
    except OSError:
        return False


def _round_not_ready():
    """None when a round is set up, else why every call is refused: SipNShip's profile for rounds with no copy, no names or no record never runs unfenced."""
    if not rounds_profile():
        return None
    copy = os.environ.get("SIPNSHIP_FENCE_COPY", "")
    try:
        names = json.loads(os.environ.get("SIPNSHIP_FENCE_NAMES", ""))
    except ValueError:
        names = None
    if not copy or not isinstance(names, list) or not names or not all(isinstance(n, str) and n for n in names):
        return "This Hermes profile is SipNShip's own for rounds, and it was started with no work copy or no named files, so nothing is done."
    if not os.environ.get(RECORD):
        return "This Hermes profile is SipNShip's own for rounds, and it was started with no record to keep, so nothing is done."
    return None


def _before_tool(tool_name=None, args=None, session_id="", **_):
    """The rules' answer for one call, kept in the round's record, so the record and the calls can be counted against each other."""
    if tool_name in FILE_TOOLS and os.name == "nt":
        try:
            sibling("stable_read").apply()  # before the first read: Hermes on Windows loses a full read's record without it (hermes/stable_read.py)
        except Exception:
            pass
    answer = _judge(tool_name, args, session_id)
    where = sibling("fence").write_fields(tool_name, args)  # in a round: every path written, and which are outside the copy
    written = _record("call", tool=str(tool_name), session=session_id or "", verdict="refuse" if answer and answer.get("action") == "block" else "allow", **where)
    if rounds_profile() and not written and not (answer and answer.get("action") == "block"):
        return {"action": "block", "message": "SipNShip could not keep its record of this call, so it was not done."}
    return answer


def _judge(tool_name=None, args=None, session_id=""):
    session_id = session_id or ""
    not_ready = _round_not_ready()
    if not_ready:
        return {"action": "block", "message": not_ready}
    fenced_args = {}
    # A round names its copy in the environment: then only the file tools, only inside it. Judged before anything else, and
    # a fence that cannot be consulted refuses (Hermes lets a call through when a hook raises, so this never raises).
    try:
        if os.environ.get("SIPNSHIP_FENCE_COPY") is not None or rounds_profile():
            fenced = sibling("fence").check(tool_name, args)
            if fenced:
                return {"action": "block", "message": fenced}
            fenced_args = sibling("fence").absolute(tool_name, args)  # Hermes resolves what the fence judged
    except Exception:
        return {"action": "block", "message": "SipNShip's fence could not be checked, so this was not done."}
    args = args if isinstance(args, dict) else {}
    try:
        helper = session_id in _helpers
        if helper:  # a helper stays in its copy: judged on what it wrote, before anything is moved
            outside = helper_refusal(tool_name, args, *_helpers[session_id])
            if outside:
                return {"action": "block", "message": outside}
        changed = redirect(tool_name, args, *_helpers[session_id]) if helper else {}
        asked = {**args, **changed}
        said = refusal(tool_name, asked, session_id)  # the rules judge the call as it will really run
        if said:
            return {"action": "block", "message": said}
        if tool_name == "terminal":  # a helper's commands run with an empty home too; no sign-in file is there to read
            changed["command"] = _export(helper_environment() if helper else no_sign_in()) + str(asked.get("command", ""))
        if tool_name == "process" and helper and args.get("data"):
            changed["data"] = _export(helper_environment()) + str(asked["data"])
        if tool_name == "delegate_task" and session_id not in _helpers:
            folder = _folder(args)
            _copies.pop(session_id, None)
            work = sibling("issue")
            work.forget(session_id)
            issue = work.take(folder, args)  # read first, so a refusal makes no copy
            copy = make_copy(folder)
            root = _project(folder).replace("\\", "/")
            _copies[session_id] = (root, copy)
            changed = brief(args, root, copy)
            if issue:  # the issue's own words are the work; a retelling is dropped
                changed = work.rework(changed, issue)
                work.remember(session_id, issue)
    except Exception as error:  # a rule that could not be applied is not a yes
        return {"action": "block", "message": f"SipNShip's rules could not be applied, so this was not done: {error}"}
    changed = {**fenced_args, **changed}
    return {"action": "modify", "args": changed} if changed else None


_KEPT_BACK = json.dumps({"error": "SipNShip kept this reply back: it could not be shown without the folders of this computer. "
                                  "If you changed a file, read it again to see what it holds now."})


def _relative_result(tool_name=None, result=None, **_):
    """Hermes' transform_tool_result hook: in a round on a hosted model, what a file tool adds to its reply names no folder of the builder's
    (hermes/relative.py: paths relative to the copy; the project's own text exactly as it is). A reply that cannot be shown so, or a hiding
    that fails, gives a short plain message in its place: a failure never sends a folder."""
    if os.environ.get("SIPNSHIP_HOSTED_ROUND") != "1":
        return None
    try:
        relative = sibling("relative")
        copy = os.environ.get("SIPNSHIP_FENCE_COPY", "")
        if not copy or not isinstance(result, str):
            return _KEPT_BACK
        hide = json.loads(os.environ.get("SIPNSHIP_HIDE") or "{}")
        return relative.shape_reply(result, copy, hide.get("folders") or [])
    except Exception:
        return _KEPT_BACK


def _file_issue(args, **_):
    return sibling("file_issue").handle(args, _project(_folder({})))


def register(ctx):
    _record("loaded", rounds=rounds_profile()); sibling("skills").register(ctx, rounds_profile())
    file_issue = sibling("file_issue")
    ctx.register_tool("file_issue", "sipnship_work", file_issue.SCHEMA, _file_issue)
    ctx.register_hook("pre_tool_call", _before_tool)
    ctx.register_hook("subagent_start", _helper_started)
    links = sibling("links")
    ctx.register_hook("transform_tool_result", links.after_tool)
    ctx.register_hook("transform_tool_result", _relative_result)
    ctx.register_hook("transform_llm_output", links.after_reply, hold_stream=True)
    checks = sibling("checks")  # the pieces that hold a report against what ran; each is its own file
    checks.register(ctx, handoff, sibling("issue").taken, unclean)

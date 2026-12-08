"""SipNShip's rules, in Hermes.

A translator and nothing else: the rules are the hooks the Claude Code plugin declares in ../hooks/hooks.json.
A Hermes tool call is put in the shape those hooks read, the same commands are run, and a refusal is passed on in
the hook's own words. A rule added there holds here with no change to this file.

An agent here holds no GitHub sign-in: the hooks are told so (SIPNSHIP_NO_SIGN_IN), and each command is run with the
settings ../hooks/node/no-sign-in.js gives, so a script it goes on to run cannot sign in either.
"""
import json
import os
import re
import shutil
import subprocess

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
    if tool_name == "process" and args.get("data"):  # text typed into a running shell is a command too
        return [shell(str(args["data"]))]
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
    if tool_name == "execute_code":
        return "SipNShip's rules cannot read code run this way. Use the terminal and file tools."
    folder = _folder(args)
    calls = events(tool_name, args, folder)
    if not calls:
        return None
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


def _before_tool(tool_name=None, args=None, session_id="", **_):
    try:
        said = refusal(tool_name, args, session_id or "")
        if not said and tool_name == "terminal" and isinstance(args, dict):
            exports = " ".join(f"{key}='{value}'" for key, value in no_sign_in().items())
            return {"action": "modify", "args": {"command": f"export {exports}; {args.get('command', '')}"}}
    except Exception as error:  # a rule that could not be asked is not a yes
        said = f"SipNShip's rules could not be checked, so this was not done: {error}"
    return {"action": "block", "message": said} if said else None


def register(ctx):
    ctx.register_hook("pre_tool_call", _before_tool)

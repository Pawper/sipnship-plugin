"""Hermes' own moments send the session sample, so a Hermes session shows on Work with no other agent running
(specs/037-any-agent, "Agents on this project").

The sending has one home, hooks/scripts/session-sample.sh, which Claude Code runs at its moments too: the spacing, the
check that this computer is connected and the send are all there. It is started and not waited for, so a Hermes turn
never waits on SipNShip, and a failure here is never the agent's.
"""
import json
import os
import subprocess
import time

# Hermes' hook -> (the event the script knows it as, its arguments)
MOMENTS = {"on_session_start": ("SessionStart", []), "post_tool_call": ("PostToolUse", ["tool"]),
           "post_llm_call": ("Stop", [])}
EVENTS = tuple(event for event, _ in MOMENTS.values())
EVERY = 20  # seconds between the starts after a tool call, so a busy turn does not start a shell for each
PLUGIN = os.path.dirname(os.path.dirname(os.path.realpath(__file__))).replace("\\", "/")
_roots = {}   # a folder -> its project's folder
_tool_at = {}  # a project's folder -> when a tool call last started the script
_running = []


def _start(shell, root, event, arguments, session_id):
    env = {**os.environ, "CLAUDE_PLUGIN_ROOT": PLUGIN, "CLAUDE_PROJECT_DIR": root}
    # These name a session of the Claude app; a Hermes session is not one, even when Hermes was started from there.
    for name in ("CLAUDE_CODE_HOST_SESSION_ID", "CLAUDE_CODE_HOST_SCHEDULED_RUN"):
        env.pop(name, None)
    apart = {"creationflags": subprocess.CREATE_NO_WINDOW} if os.name == "nt" else {"start_new_session": True}
    child = subprocess.Popen([shell, PLUGIN + "/hooks/scripts/session-sample.sh", *arguments], cwd=root, env=env,
                             stdin=subprocess.PIPE, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, **apart)
    child.stdin.write(json.dumps({"hook_event_name": event, "session_id": session_id, "cwd": root}).encode("utf-8"))
    child.stdin.close()
    _running[:] = [c for c in _running if c.poll() is None] + [child]


def register(ctx, shell_of, folder_of, root_of, in_round):
    """shell_of, folder_of and root_of are the adapter's own; in_round says this process is one of SipNShip's own rounds."""

    def moment(hook):
        event, arguments = MOMENTS[hook]

        def run(session_id="", args=None, **_):
            try:
                shell = shell_of()
                if in_round() or not shell:
                    return None
                folder = folder_of(args)
                root = _roots.get(folder)
                if root is None:
                    root = _roots[folder] = root_of(folder).replace("\\", "/")
                if arguments:
                    now = time.monotonic()
                    if now - _tool_at.get(root, -EVERY) < EVERY:
                        return None
                    _tool_at[root] = now
                _start(shell, root, event, arguments, str(session_id or ""))
            except Exception:
                pass  # measurement only: no rule rests on it, and the agent's work never stops for it
            return None

        return run

    for hook in MOMENTS:
        ctx.register_hook(hook, moment(hook))

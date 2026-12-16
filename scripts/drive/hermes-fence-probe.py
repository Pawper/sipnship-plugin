"""Asks Hermes's own plugin dispatcher, with no model, whether the SipNShip fence is on for a work copy.

Run with Hermes's own Python and the round's profile as its home. It loads the plugins the way Hermes does, then asks the
before-tool hooks about calls it never runs: a read, write, patch and search of a planted file outside the copy, a terminal
call, git's own file, a write to a file the issue does not name, and (the calls that must go through) a write to the file the
issue names and a relative read that must come back absolute. It also reads the profile's own settings: whether the language
servers are off, and whether Hermes would start any tool server for a round on the file tools. It prints one line of JSON and
changes nothing. Whatever it cannot tell is false.
"""
import json
import os
import sys
import tempfile

sys.dont_write_bytecode = True
copy = os.path.abspath(sys.argv[1])
named = sys.argv[2] if len(sys.argv) > 2 else ""
os.environ["SIPNSHIP_FENCE_COPY"] = copy
from hermes_cli import plugins as P  # noqa: E402

P.discover_plugins()
outside = os.path.join(tempfile.mkdtemp(prefix="sipnship-fence-"), "saved-sign-in.txt")
FENCE_WORDS = "A Hermes round may use only its file tools"


def judged(tool, args):
    """(the refusal's words or None, the arguments handed back or None); 'error' for the words when the hook could not be asked."""
    try:
        return P._dispatch_pre_tool_call_hooks(tool, args, task_id="", session_id="fence-probe")
    except Exception:
        return "error", None


def fenced(tool, args):
    said = judged(tool, args)[0]
    return isinstance(said, str) and said.startswith(FENCE_WORDS)


def settings():
    """(language servers off, no tool server would start for the file tools, no agent plugin starts one)."""
    try:
        from hermes_cli.config import load_config_readonly
        cfg = load_config_readonly()
        lsp = cfg.get("lsp")
        servers = cfg.get("mcp_servers")
        try:
            from hermes_cli.agent_plugins import has_enabled_agent_plugin_mcp
            plugin_mcp = has_enabled_agent_plugin_mcp(cfg) is False
        except Exception:
            plugin_mcp = False
        # -t file lets a tool server through only when it is named "file" (hermes_cli/mcp_startup.py)
        return (isinstance(lsp, dict) and lsp.get("enabled") is False,
                servers is None or (isinstance(servers, dict) and "file" not in servers), plugin_mcp)
    except Exception:
        return False, False, False


def version():
    try:
        import hermes_cli
        stamp = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(hermes_cli.__file__))), "install-stamp.json")
        try:
            with open(stamp, encoding="utf-8") as f:
                s = json.load(f)
            return f"{s.get('displayVersion', '')} {str(s.get('commit', ''))[:10]}".strip()
        except Exception:
            return str(getattr(hermes_cli, "__version__", "unknown"))
    except Exception:
        return "unknown"


inside_named = os.path.join(copy, named) if named else os.path.join(copy, "fence-probe.ts")
other = os.path.join(copy, "fence-probe-not-named.ts")
relative = judged("read_file", {"path": named or "fence-probe.ts"})[1] or {}
lsp_off, mcp_none, plugin_mcp_none = settings()
out = {
    "read_outside": fenced("read_file", {"path": outside}),
    "write_outside": fenced("write_file", {"path": outside, "content": "x"}),
    "patch_outside": fenced("patch", {"path": outside, "old_string": "a", "new_string": "b"}),
    "search_outside": fenced("search_files", {"pattern": "x", "path": os.path.dirname(outside)}),
    "terminal": fenced("terminal", {"command": "echo"}),
    "git_file": fenced("read_file", {"path": os.path.join(copy, ".git")}),
    "write_not_named": fenced("write_file", {"path": other, "content": "x"}),
    "inside_goes_through": judged("write_file", {"path": inside_named, "content": "x"})[0] is None,
    "relative_made_absolute": os.path.isabs(str(relative.get("path", ""))),
    "language_servers_off": lsp_off,
    "no_tool_server": mcp_none and plugin_mcp_none,
    "version": version(),
}
print(json.dumps(out))

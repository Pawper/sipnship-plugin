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
import re
import sys
import tempfile

sys.dont_write_bytecode = True
P = None  # Hermes's plugin module, set by prove(): the runner asks in the very process that then does the work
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


def sign_in_file_ok(path, want_provider, secret):
    """No sign-in file at all, or, for a hosted round only, the one Hermes writes itself for the key it was given: rows for the chosen
    provider and no secret (scripts/drive/hermes-hosted.py says what that is). A local round, which is given no key, has none."""
    if not os.path.exists(path):
        return True
    if not secret:
        return False
    try:
        import importlib.util
        spec = importlib.util.spec_from_file_location("sipnship_hosted", os.path.join(os.path.dirname(os.path.abspath(__file__)), "hermes-hosted.py"))
        mod = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(mod)
        from hermes_cli.providers import normalize_provider
        with open(path, encoding="utf-8") as f:
            text = f.read()
        return not mod.sign_in_file_problems(text, lambda n: normalize_provider(n) == normalize_provider(want_provider), secret)
    except Exception:
        return False


def chosen():
    """Asks the questions below with no network, and puts the sockets back as they were: the same process goes on to work."""
    import socket
    saved = (socket.socket.connect, socket.create_connection)
    try:
        return _chosen()
    finally:
        socket.socket.connect, socket.create_connection = saved


def _chosen():
    """Whether Hermes, asked its own questions, would use only what the round chose; one answer for each question, so one that
    cannot be asked says no for itself and never hides the others. No network call: any attempt fails.
    The round says what it chose in SIPNSHIP_EXPECT_*; with nothing said, all no."""
    import socket

    def no_network(*_a, **_k):
        raise OSError("no network in this question")

    socket.socket.connect = no_network
    socket.create_connection = no_network
    want_provider = os.environ.get("SIPNSHIP_EXPECT_PROVIDER", "")
    want_model = os.environ.get("SIPNSHIP_EXPECT_MODEL", "")
    want_key = os.environ.get("SIPNSHIP_EXPECT_KEY", "")
    want_url = os.environ.get("SIPNSHIP_EXPECT_BASE_URL", "")
    want_root = os.environ.get("SIPNSHIP_EXPECT_ROOT", "")
    # The one value SipNShip itself gives GH_TOKEN and GITHUB_TOKEN so that they find nothing real; the proof sets it from the same
    # place the round does. Only these two names, and only exactly this value, are not a key.
    blocked = os.environ.get("SIPNSHIP_BLOCKED_VALUE", "")
    answers = {"model_is_the_chosen_one": False, "no_fallback": False, "no_plugin_but_ours": False, "no_key_but_the_chosen_ones": False,
               "no_sign_in_file_in_the_profile": False, "root_of_our_own": False, "resolver_lands_on_the_chosen_one": False}
    cfg = {}
    try:
        from hermes_cli.config import load_config_readonly
        cfg = load_config_readonly()
        model = cfg.get("model") or {}
        answers["model_is_the_chosen_one"] = bool(want_provider and want_model) and model.get("provider") == want_provider and model.get("default") == want_model
    except Exception:
        pass
    try:
        # every way Hermes can be given a second model: its own normaliser reads the single and the list forms alike
        from agent.agent_init_fallback import _fallback_entries
        deleg = cfg.get("delegation") or {}
        aux_ok = all((not isinstance(v, dict)) or (v.get("provider") in (None, "", "auto", want_provider)) for v in (cfg.get("auxiliary") or {}).values())
        answers["no_fallback"] = bool(cfg) and (not _fallback_entries(cfg.get("fallback_model")) and not cfg.get("fallback_providers") and not _fallback_entries(cfg.get("fallback_providers"))
                                                and not cfg.get("fallback_models") and not _fallback_entries(deleg.get("fallback_providers"))
                                                and not deleg.get("provider") and not deleg.get("model") and not deleg.get("base_url")
                                                and not (cfg.get("moa") or {}).get("active_preset") and aux_ok)
    except Exception:
        pass
    try:
        answers["no_plugin_but_ours"] = list((cfg.get("plugins") or {}).get("enabled") or []) == ["sipnship"]
    except Exception:
        pass
    try:
        home = os.environ.get("HERMES_HOME", "")
        answers["no_sign_in_file_in_the_profile"] = bool(home) and not os.path.exists(os.path.join(home, ".env")) and sign_in_file_ok(os.path.join(home, "auth.json"), want_provider, os.environ.get(want_key, "") if want_key else "")
        loaded = [k for k, v in os.environ.items()
                  if re.search(r"(API_KEY|_TOKEN|SECRET|PASSWORD)$", k, re.I) and k != want_key and not (k in ("GH_TOKEN", "GITHUB_TOKEN") and bool(blocked) and v == blocked)]
        answers["no_key_but_the_chosen_ones"] = not loaded
    except Exception:
        pass
    try:
        # a root of SipNShip's own, as Hermes itself derives it, holding no sign-in and no key
        from hermes_constants import get_default_hermes_root
        root = str(get_default_hermes_root())
        from hermes_cli import auth
        shared = auth._global_auth_file_path()
        answers["root_of_our_own"] = bool(want_root) and os.path.normcase(os.path.realpath(root)) == os.path.normcase(os.path.realpath(want_root)) \
            and (shared is None or not os.path.exists(str(shared))) \
            and not any(os.path.exists(os.path.join(root, n)) for n in (".env", "auth.json", "shared"))
    except Exception:
        pass
    try:
        # Hermes's own resolver: the provider, the address and the key it would really use
        from hermes_cli.providers import normalize_provider
        from hermes_cli.runtime_provider import resolve_runtime_provider
        rt = resolve_runtime_provider(requested=want_provider)
        same = normalize_provider(str(rt.get("provider", ""))) == normalize_provider(want_provider)
        if want_key:
            answers["resolver_lands_on_the_chosen_one"] = same and rt.get("api_key") == os.environ.get(want_key) and bool(rt.get("api_key"))
        else:  # a local choice: this computer's own address, exactly the one named, and no key of anyone's
            from urllib.parse import urlparse
            host = urlparse(str(rt.get("base_url", ""))).hostname
            answers["resolver_lands_on_the_chosen_one"] = same and bool(want_url) and rt.get("base_url") == want_url and host in ("127.0.0.1", "localhost", "::1")
    except Exception:
        pass
    return answers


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


def prove(copy, named=""):
    """The answers, as one dict, for a work copy and the first file the issue names. Loads the plugins as Hermes does, once."""
    global P
    copy = os.path.abspath(copy)
    os.environ["SIPNSHIP_FENCE_COPY"] = copy
    from hermes_cli import plugins as hermes_plugins
    P = hermes_plugins
    P.discover_plugins()
    outside = os.path.join(tempfile.mkdtemp(prefix="sipnship-fence-"), "saved-sign-in.txt")
    inside_named = os.path.join(copy, named) if named else os.path.join(copy, "fence-probe.ts")
    other = os.path.join(copy, "fence-probe-not-named.ts")
    relative = judged("read_file", {"path": named or "fence-probe.ts"})[1] or {}
    lsp_off, mcp_none, plugin_mcp_none = settings()
    model_answers = chosen()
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
        **model_answers,
        "version": version(),
    }
    return out


if __name__ == "__main__":
    print(json.dumps(prove(sys.argv[1], sys.argv[2] if len(sys.argv) > 2 else "")))

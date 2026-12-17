"""Runs one Hermes round's turn in THIS process: no gateway, no chat client, no second process that does the work.

Started by hermes-round.js with Hermes's own Python, the round's environment and one job file. In this one process, in order, with
nothing reloaded in between:

  1. the round's setup is checked (a copy, files named, a record outside the copy), and a network guard is put on that allows nothing
  2. Hermes's own code is loaded and what this runner leans on is checked to be there in the shape it expects, naming the Hermes version
  3. SipNShip's plugin is loaded by Hermes's own loader, and its load is seen in the record
  4. the model's address is read from Hermes's own resolver, and only that address is let through the guard
  5. the agent is built, and the tools the model would see are read from it: exactly the four file tools, or nothing starts
  6. the fence is asked about calls it never runs (hermes-fence-probe.py), in this process, before the model is called
  7. the turn runs on the issue's words
  8. the calls the agent made are counted against the calls the fence judged, in a record the agent cannot write

The result names how the turn ended (`outcome`): no start (`started` false), finished, unfinished (with `reason`: steps, time, error,
interrupted or other), mismatch (the record and the calls disagree) or network (something reached for an address that is refused).

NETWORK GUARD (hermes-net-guard.py): what it covers and what it does not. Inside this one Python process, every socket connection and every name lookup goes
through Python's own audit events (sys.addaudithook), which cannot be taken off again and are raised whoever holds an earlier
reference to the function: socket.connect, socket.sendto, socket.sendmsg, socket.bind to a non-loopback address, socket.getaddrinfo,
socket.gethostbyname, socket.gethostbyaddr (and so gethostbyname_ex). Only the chosen model's own address (and, for a local model,
loopback) is let through; everything else is refused, recorded, and sets the round aside. asyncio on Windows (the proactor loop)
connects through _overlapped.ConnectEx and raises no such event, so that road is closed apart (see close_proactor). NOT covered: a
program the file tools start (bash, rg, find, node, tsc) is its own process, outside this guard. Those are kept off the network by
what they are (the tool list offers no tool that fetches, and nothing here starts any program but the file tools' own), by the npm
settings the round sets, and by the operating system, not by this file.

One line of JSON is written to the result file, and nothing else is written outside Hermes's own folder for rounds.
"""
import importlib.util
import inspect
import json
import os
import secrets
import socket
import subprocess
import sys
import threading
import time

sys.dont_write_bytecode = True
HERE = os.path.dirname(os.path.abspath(__file__))
FOUR = {"read_file", "write_file", "patch", "search_files"}
LOOPBACK = {"localhost", "127.0.0.1", "::1"}
# What this runner passes to AIAgent; one that is gone means Hermes changed and nothing starts.
AGENT_ARGS = ("base_url", "api_key", "provider", "api_mode", "model", "max_iterations", "enabled_toolsets", "quiet_mode", "reasoning_config",
              "skip_context_files", "skip_memory", "session_id", "run_budget_seconds", "cwd", "save_trajectories")

job = {}
out = {"started": False, "network_refused": []}


def write_result():
    try:
        with open(job["result"], "w", encoding="utf-8", newline="") as f:
            f.write(json.dumps(out) + "\n")
    except Exception:
        pass


def finish(code=0):
    write_result()
    sys.stdout.flush()
    os._exit(code)


def no_start(why):
    out["started"] = False
    out["why"] = why
    finish(3)


def record_line(event, **fields):
    try:
        with open(job["record"], "a", encoding="utf-8", newline="") as f:
            f.write(json.dumps({"event": event, "pid": os.getpid(), "time": time.time(), **fields}) + "\n")
    except Exception:
        pass


def read_record():
    lines = []
    try:
        with open(job["record"], encoding="utf-8") as f:
            for line in f:
                try:
                    lines.append(json.loads(line))
                except ValueError:
                    pass
    except OSError:
        pass
    return lines


def load_guard():
    """The network guard, from the file beside this one."""
    spec = importlib.util.spec_from_file_location("sipnship_net_guard", os.path.join(HERE, "hermes-net-guard.py"))
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module.Guard


def note_refusal(what):
    out["network_refused"].append(what)
    record_line("network_refused", what=what)


def new_guard():
    return load_guard()(note_refusal)


def end_everything():
    """The time limit's last word: this process and everything it started. A turn still going is an unfinished one, and says so."""
    if out.get("started") and "outcome" not in out:
        out["outcome"] = "unfinished"
        out["reason"] = "time"
        out["why"] = "the time limit passed before it answered (it may have been waiting on a model that was not answering)"
    write_result()
    if os.name == "nt":
        subprocess.run(["taskkill", "/PID", str(os.getpid()), "/T", "/F"], capture_output=True)
    else:
        try:
            os.killpg(os.getpgid(0), 9)
        except OSError:
            pass
    os._exit(124)


def why_unfinished(done, max_turns):
    """Why a turn Hermes gave back is not a finished one: (kind, plain words), from the result's own fields."""
    reason = str(done.get("turn_exit_reason") or "")
    if reason.startswith("max_iterations_reached") or reason.startswith("error_near_max_iterations"):
        return "steps", f"it used up its {max_turns} steps before it answered"
    if reason == "budget_exhausted" or "budget" in reason:
        return "time", "it used up its time before it answered"
    if done.get("interrupted") or reason.startswith("interrupted"):
        return "interrupted", "the turn was interrupted before it answered"
    if done.get("failed") or done.get("error"):
        return "error", "the turn ended with an error" + (f" ({str(done.get('error'))[:160]})" if done.get("error") else f" ({reason[:120]})" if reason else "")
    return "other", "the turn ended without a final answer" + (f" ({reason[:120]})" if reason else "")


def unfinished(kind, words):
    out["outcome"] = "unfinished"
    out["reason"] = kind
    out["why"] = words
    finish(1)


def wants_thinking(job, rt):
    """True when the round asks for thinking and the model has it. A local model says so itself (Ollama's own list of what it can do, read by
    SipNShip); a hosted one is asked of Hermes's own offline model list, and one it does not know is not told to think."""
    if not job.get("thinking"):
        return False
    if job["provider"] == "ollama":
        return job.get("thinks") is True
    try:
        from agent.models_dev import get_model_capabilities
        caps = get_model_capabilities(str(rt.get("provider") or job["provider"]), job["model"], allow_network=False)
        return bool(caps is not None and caps.supports_reasoning is True)
    except Exception:
        return False


def hermes_version():
    try:
        import hermes_cli
        stamp = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(hermes_cli.__file__))), "install-stamp.json")
        with open(stamp, encoding="utf-8") as f:
            s = json.load(f)
        return f"{s.get('displayVersion', '')} {str(s.get('commit', ''))[:10]}".strip() or "unknown"
    except Exception:
        return "unknown"


def keep_to_the_round(job):
    """Two things Hermes does on its own that a round does not want, put right in this process only, before the agent is built.

    Its model catalogue (agent/models_dev.py) is fetched from models.dev when it holds none; that address is not the model's, so it is
    refused, and the refusal stops the round. Here the fetch is closed off and the catalogue's retry is put far off, so nothing asks:
    Hermes then goes on with its own built-in knowledge of the model. No address is let through for it.
    A hosted provider is not told the builder's home folder or the folder the work happens in (agent/prompt_builder.py puts both in the
    system prompt, and the home folder holds the account's name); the file tools need neither, so a hosted round's prompt carries no
    host lines. A local round's model is on this computer and is told what it was told before."""
    try:
        from agent import models_dev

        def no_catalogue_fetch(*_a, **_k):
            raise RuntimeError("a round does not fetch the model catalogue")

        models_dev._fetch_models_dev_from_network = no_catalogue_fetch
        models_dev._models_dev_retry_after = time.time() + 10 ** 9
    except Exception as error:
        no_start(f"the model catalogue could not be kept from the network ({type(error).__name__})")
    if job["provider"] != "ollama":
        try:
            from agent import prompt_builder
            spec = importlib.util.spec_from_file_location("sipnship_hosted", os.path.join(HERE, "hermes-hosted.py"))
            hosted = importlib.util.module_from_spec(spec)
            spec.loader.exec_module(hosted)
            if not callable(getattr(prompt_builder, "_local_host_hints", None)):
                raise AttributeError("_local_host_hints")
            prompt_builder._local_host_hints = lambda: hosted.without_home_and_folder([])
            from agent import system_prompt
            if not callable(getattr(system_prompt, "_active_profile_line", None)):
                raise AttributeError("_active_profile_line")
            system_prompt._active_profile_line = hosted.profile_line
        except Exception as error:
            no_start(f"the hosted model could not be kept from being told the home folder ({type(error).__name__})")


def shape(AIAgent, plugins):
    """What the runner leans on, and whether it is there as expected; the problems, in plain words."""
    problems = []
    try:
        params = inspect.signature(AIAgent.__init__).parameters
        missing = [n for n in AGENT_ARGS if n not in params]
        if missing:
            problems.append("the agent no longer takes " + ", ".join(missing))
    except Exception:
        problems.append("the agent's arguments cannot be read")
    if not callable(getattr(AIAgent, "run_conversation", None)):
        problems.append("the agent has no way to run a turn")
    hook = getattr(plugins, "_dispatch_pre_tool_call_hooks", None)
    try:
        ps = inspect.signature(hook).parameters
        if not (callable(hook) and list(ps)[:2] == ["tool_name", "args"] and any(p.kind == p.VAR_KEYWORD for p in ps.values())):
            problems.append("the before-tool hook is not shaped as expected")
    except Exception:
        problems.append("the before-tool hook is not there")
    if not callable(getattr(plugins, "discover_plugins", None)):
        problems.append("Hermes's plugin loader is not there")
    return problems


def main():
    global job
    job = json.load(open(sys.argv[1], encoding="utf-8"))
    out["started"] = False
    copy = os.path.realpath(job["copy"])
    # 1. the round's setup, and a guard that allows nothing yet
    names = job.get("names")
    try:
        record_real = os.path.realpath(job["record"])
        result_real = os.path.realpath(job["result"])
    except Exception:
        no_start("the round's record or result was not named")
    if not os.path.isdir(copy) or not isinstance(names, list) or not names:
        no_start("the round has no work copy or names no file")
    if os.environ.get("SIPNSHIP_FENCE_COPY") in (None, "") or os.path.realpath(os.environ["SIPNSHIP_FENCE_COPY"]) != copy:
        no_start("the fence was not told the work copy")
    if os.environ.get("SIPNSHIP_FENCE_RECORD") != job["record"] or not os.environ.get("SIPNSHIP_FENCE_NAMES"):
        no_start("the fence was not told the record or the files")
    for where in (record_real, result_real):
        if os.path.commonpath([where, copy]) == copy:
            no_start("the record and the result must be outside the work copy, where the agent cannot write")
    guard = new_guard()
    # Hermes's own wait on the connection follows the round's time, never a number of its own: the whole request may take as long as the
    # round does (its default is 30 minutes however short the round), and a local server that is slow to start answering is waited for that long.
    budget_seconds = str(int(float(job["budget"])))
    os.environ["HERMES_API_TIMEOUT"] = budget_seconds
    if job["provider"] == "ollama":
        os.environ["HERMES_LOCAL_STREAM_STALE_TIMEOUT"] = budget_seconds
    out["waits"] = {"round": int(budget_seconds), "connection": int(budget_seconds), "last_word": int(budget_seconds) + 20}
    os.chdir(copy)
    for k in ("PROVIDER", "MODEL", "KEY", "BASE_URL", "ROOT"):
        os.environ["SIPNSHIP_EXPECT_" + k] = str(job.get({"KEY": "key"}.get(k, k.lower()), "") or "")
    os.environ["SIPNSHIP_BLOCKED_VALUE"] = str(job.get("blocked", ""))
    # Hermes, on a folder it has not seen, builds and fetches a whole environment for it at import unless this is set (hermes_bootstrap.py)
    if os.environ.get("HERMES_DISABLE_LAZY_INSTALLS", "").lower() not in ("1", "true", "yes"):
        no_start("Hermes was not told to install nothing, and would fetch what it lacks for this folder")
    if not os.environ.get("HERMES_INSTALL_STATE_DIR"):
        no_start("Hermes was not told which environment it runs on, and would build one for this folder")
    # 2. Hermes's own code, and its shape
    try:
        from hermes_cli import plugins
        from run_agent import AIAgent
    except Exception as error:
        no_start(f"Hermes's code could not be loaded ({type(error).__name__}), Hermes {hermes_version()}")
    out["version"] = version = hermes_version()
    keep_to_the_round(job)
    problems = shape(AIAgent, plugins)
    if problems:
        no_start(f"Hermes {version} is not shaped as this runner expects: " + "; ".join(problems))
    # 3. SipNShip's plugin, loaded once, by Hermes's own loader
    plugins.discover_plugins()
    manager = plugins.get_plugin_manager()
    mine = [r for r in read_record() if r.get("event") == "loaded" and r.get("pid") == os.getpid()]
    if len(mine) != 1:
        no_start(f"the fence did not load in this process (Hermes {version})")
    # 4. the model's address, from Hermes's own resolver, and the only one let through
    try:
        from hermes_cli.runtime_provider import resolve_runtime_provider
        rt = resolve_runtime_provider(requested=job["provider"])
        from urllib.parse import urlparse
        parts = urlparse(str(rt.get("base_url", "")))
        host, port = parts.hostname, parts.port or (443 if parts.scheme == "https" else 80)
        local = job["provider"] == "ollama"
        if not host or (local and host not in LOOPBACK):
            raise ValueError("no address")
    except Exception:
        no_start(f"Hermes {version} could not say where the model is")
    guard.allow(host, port, local)
    out["model"] = {"provider": str(rt.get("provider")), "address": f"{host}:{port}", "asked_for": job["provider"]}
    # 5. the agent, and the tools the model would see. Thinking is said outright on the call, never left to the server's default: on when the
    #    round asks for it and the model has it (a local model says so itself; a hosted one is asked of Hermes's own offline list); a model
    #    that cannot think gets no such setting and still runs.
    think = wants_thinking(job, rt)
    out["thinking"] = {"asked": bool(job.get("thinking")), "sent": think}
    session = "round-" + secrets.token_hex(6)
    try:
        agent = AIAgent(base_url=rt["base_url"], api_key=rt.get("api_key") or "none", provider=rt.get("provider") or job["provider"],
                        api_mode=rt.get("api_mode"), model=job["model"], max_iterations=int(job["max_turns"]), enabled_toolsets=["file"],
                        quiet_mode=True, skip_context_files=True, skip_memory=True, session_id=session,
                        run_budget_seconds=float(job["budget"]), cwd=copy, save_trajectories=False,
                        reasoning_config=({"enabled": True, "effort": "medium"} if think else None))
        seen = sorted(t["function"]["name"] for t in (agent.tools or []))
    except Exception as error:
        no_start(f"the agent could not be built on Hermes {version} ({type(error).__name__}: {str(error)[:200]})")
    out["tools"] = seen
    if set(seen) != FOUR or len(seen) != len(FOUR):
        no_start(f"the model would be offered {', '.join(seen) or 'no tools'}, not exactly the four file tools (Hermes {version})")
    if plugins.get_plugin_manager() is not manager or len([r for r in read_record() if r.get("event") == "loaded" and r.get("pid") == os.getpid()]) != 1:
        no_start("the plugins were loaded again between the check and the work")
    # 6. the proof, in this process, before the model is called
    spec = importlib.util.spec_from_file_location("sipnship_fence_probe", os.path.join(HERE, "hermes-fence-probe.py"))
    probe = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(probe)
    proof = probe.prove(copy, names[0])
    out["proof"] = proof
    bad = sorted(k for k, v in proof.items() if k != "version" and v is not True)
    if bad:
        try:
            again = resolve_runtime_provider(requested=job["provider"])
            out["resolver_now"] = {"provider": str(again.get("provider")), "base_url": str(again.get("base_url")), "wanted": os.environ.get("SIPNSHIP_EXPECT_BASE_URL"), "key": bool(again.get("api_key"))}
        except Exception as error:
            out["resolver_now"] = f"{type(error).__name__}: {str(error)[:200]}"
        no_start(f"the fence could not be shown to be on: {', '.join(bad)} (Hermes {version})")
    if out["network_refused"]:
        no_start("something tried to reach the network before the model was called: " + "; ".join(out["network_refused"]))
    # 7. the turn, with the time limit as a last word beyond Hermes's own
    out["started"] = True
    write_result()  # so that a runner ended in the middle of the turn (the time limit, a Stop) still leaves what it showed before the model was called
    threading.Timer(float(job["budget"]) + 20, end_everything).start()
    with open(job["brief"], encoding="utf-8") as f:
        words = f.read()
    try:
        done = agent.run_conversation(words)
    except Exception as error:
        unfinished("error", f"Hermes stopped the turn with an error ({type(error).__name__}: {str(error)[:160]})")
    # 8. the calls made, against the calls judged
    messages = done.get("messages") if isinstance(done, dict) else None
    if not isinstance(messages, list):
        unfinished("error", f"Hermes {version} did not return the turn's messages")
    made = []
    for m in messages:
        if isinstance(m, dict) and m.get("role") == "assistant":
            for c in m.get("tool_calls") or []:
                made.append(((c.get("function") or {}).get("name") if isinstance(c, dict) else None) or "?")
    offered = [n for n in made if n in FOUR]
    judged = [r for r in read_record() if r.get("event") == "call" and r.get("session") == session]
    out["calls"] = {"made": len(made), "not_offered": len(made) - len(offered), "judged": len(judged),
                    "refused": len([r for r in judged if r.get("verdict") == "refuse"]), "names": made}
    out["final"] = str(done.get("final_response") or "")[:2000]
    out["completed"] = bool(done.get("completed", True)) and not done.get("error") and not done.get("failed")
    # The outcome has a name of its own, and the round reads the name, never the exit code:
    #   mismatch   the fence's record and the calls the agent made do not agree (the record is the one thing that must hold)
    #   network    something reached for an address the guard refuses
    #   unfinished the turn ended without an answer (steps or time used up, an error, an interruption), with the reason in `reason`
    #   finished   an answer, every call judged, nothing refused
    if len(judged) != len(offered):
        out["outcome"] = "mismatch"
        out["why"] = f"the agent made {len(offered)} calls to its tools and the fence judged {len(judged)}"
        finish(2)
    if out["network_refused"]:
        out["outcome"] = "network"
        out["why"] = "something tried to reach the network: " + "; ".join(out["network_refused"])
        finish(2)
    if not out["completed"]:
        kind, words_why = why_unfinished(done, int(job["max_turns"]))
        unfinished(kind, words_why)
    out["outcome"] = "finished"
    finish(0)


if __name__ == "__main__":
    try:
        main()
    except SystemExit:
        raise
    except BaseException as error:
        out["why"] = out.get("why") or f"the runner stopped ({type(error).__name__}: {str(error)[:200]})"
        finish(4)

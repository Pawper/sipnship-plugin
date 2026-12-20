"""A helper's report is held against what actually happened, by SipNShip and not by another instruction.

Two checks, both written into what the coordinator reads and into the reply the person reads:
1. A report from a helper with no successful tool call (Hermes' own tool_trace) is marked unverified.
2. When code changed in the helper's work copy, SipNShip runs the tests for it itself, with
   ../scripts/checks/run-tests.js (shared with the Claude side). "Tests pass" is never the model's word.
This file is a thin caller: it holds no test logic, only where Hermes offers the moments.
"""
import json
import logging
import os
import re
import shutil
import subprocess

log = logging.getLogger(__name__)
PLUGIN = os.path.dirname(os.path.dirname(os.path.realpath(__file__))).replace("\\", "/")
_pending = {}  # coordinator session id -> plain sentences still to be shown with the reply
_CLAIM = re.compile(r"(?i)\btests?\b[^.\n]{0,40}\bpass(es|ed|ing)?\b|\bpass(es|ed)?\b[^.\n]{0,20}\btests?\b")


def run_script(name, *args, timeout=480):
    """The shared script's one line of JSON, as a dict. Raises when it cannot be had."""
    node = shutil.which("node")
    if not node:
        raise RuntimeError("Node is not here")
    r = subprocess.run([node, f"{PLUGIN}/scripts/checks/{name}", *args], capture_output=True, text=True,
                       encoding="utf-8", errors="replace", timeout=timeout)
    if r.returncode != 0:
        raise RuntimeError(" ".join((r.stderr or r.stdout).split())[-300:] or f"{name} failed")
    return json.loads(r.stdout.strip().splitlines()[-1])


def unverified(report):
    """Why this report is not backed by anything a tool did, or None."""
    trace = report.get("tool_trace")
    if not isinstance(trace, list):
        return "there is no record of what it ran"
    if not trace:
        return "it ran nothing at all"
    if not any(isinstance(call, dict) and call.get("status") == "ok" for call in trace):
        return "everything it tried failed or was refused"
    return None


def tests_sentence(copy, reports, root=None, goal="", issue=None):
    """One plain sentence about the tests SipNShip ran for the work copy, or None when there is nothing to say."""
    claimed = any(_CLAIM.search(str(r.get("summary", ""))) for r in reports if isinstance(r, dict))
    try:
        result = run_script("run-tests.js", copy) if copy else None
    except Exception:
        log.warning("sipnship-checks: the test run failed to start", exc_info=True)
        return "Code may have changed, and SipNShip's test run failed to start, so nothing about tests is checked."
    if result and result.get("files"):
        if result.get("verdict") != "passed":
            return result["sentence"]
        try:
            from . import proof, ship  # their own files; looked up only now, because they ask this one for run_script
            shown = proof.proof(copy)
            said = f"{result['sentence']} {shown['sentence']}"
            if root and shown["verdict"] in ("proven", "not-needed"):  # passing and proven: SipNShip itself sends it up
                said += " " + ship.open_change(root, copy, goal, issue=issue)
            return said
        except Exception:
            log.warning("sipnship-checks: the failing-first check failed to start", exc_info=True)
            return f"{result['sentence']} SipNShip could not check that a new test fails without the change."
    if claimed:
        return "A helper says tests pass, but SipNShip found no changed code to test, so that is unchecked."
    return None


def mark(result_text, copy, root=None, goal="", issue=None, said=None):
    """(the result text with unverified reports marked and SipNShip's own test sentence added, the notes to show)."""
    try:
        data = json.loads(result_text)
        reports = data["results"]
    except (ValueError, KeyError, TypeError):
        return None, []
    notes = []
    for report in reports:
        why = unverified(report) if isinstance(report, dict) else None
        if why:
            report["verified"] = False
            report["summary"] = f"UNVERIFIED: {why}. Nothing below came from running anything.\n\n{report.get('summary', '')}"
            notes.append(f"A helper's report is unverified: {why}.")
    tests = said if said is not None else tests_sentence(copy, reports, root, goal, issue)
    if tests:
        notes.append(tests)
        data["checked_by_sipnship"] = tests
    return (json.dumps(data, ensure_ascii=False) if notes else None), notes


def report_of(summary, status, history):
    """What a finished helper reported, in the shape `unverified` reads: its summary and what its tools did."""
    trace = [{"status": h.get("status")} for h in (history or []) if isinstance(h, dict)]
    return {"summary": str(summary or ""), "status": status, "tool_trace": trace}


def register(ctx, handoff, issue_of=None, unclean=None):
    """Adds the moments. handoff(session id) gives (project folder, work copy) as ../__init__.py keeps them;
    issue_of(session id) the issue a hand-off worked on, if it named one."""
    from . import ship
    _said = {}  # work copy -> the sentence about it, so a helper that finishes in one moment is checked once, not in two

    def after_tool(tool_name=None, result=None, session_id="", **_):
        if tool_name != "delegate_task" or not isinstance(result, str):
            return None
        where = handoff(session_id or "")
        issue = issue_of(session_id or "") if issue_of else None
        changed, notes = mark(result, where[1] if where else None, where[0] if where else None, ship.goal_of(session_id), issue,
                              _said.get(where[1]) if where else None)
        if notes:
            _pending.setdefault(session_id or "", []).extend(notes)
        return changed

    def stopped(parent_session_id="", child_status="", child_summary="", tool_call_history=None, **_):
        """A helper finished. Hermes may have run it in the background, and then the coordinator is told only later, by a
        message no tool result carries; this moment is the one that always happens, so the checks and the sending run here."""
        where = handoff(parent_session_id or "")
        if not where or where[1] in _said:
            return None
        notes = []
        report = report_of(child_summary, child_status, tool_call_history)
        why = unverified(report)
        if why:
            notes.append(f"A helper's report is unverified: {why}.")
        try:
            issue = issue_of(parent_session_id or "") if issue_of else None
            tests = tests_sentence(where[1], [report], where[0], ship.goal_of(parent_session_id), issue)
        except Exception:
            log.warning("sipnship-checks: the checks after a helper finished failed", exc_info=True)
            tests = "SipNShip's checks of a helper's work failed to run, so nothing about it is checked."
        if tests:
            _said[where[1]] = tests
            notes.append(tests)
        try:  # the Claude side's SubagentStop rule, run on the helper's copy: files left loose are said in plain words
            left = unclean(where[1], parent_session_id or "") if unclean else None
        except Exception:
            log.warning("sipnship-checks: the clean-folder check failed", exc_info=True)
            left = "SipNShip's check that a helper left its work copy clean failed to run, so that is unchecked."
        if left:
            notes.append(left)
        if notes:
            _pending.setdefault(parent_session_id or "", []).extend(notes)
        return None

    def say_so(response_text="", session_id="", **_):
        notes = _pending.pop(session_id or "", None)
        if not notes:
            return None
        return "\n".join(f"[Checked by SipNShip] {note}" for note in dict.fromkeys(notes)) + "\n\n" + response_text

    def watch(tool_name=None, args=None, session_id="", **_):
        ship.note_goal(tool_name, args, session_id)  # watches only; the rules' own hook is the one that rewrites a hand-off
        return None

    ctx.register_hook("pre_tool_call", watch)
    ctx.register_hook("subagent_stop", stopped)
    ctx.register_hook("transform_tool_result", after_tool)
    ctx.register_hook("transform_llm_output", say_so, hold_stream=True)

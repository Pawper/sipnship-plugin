"""SipNShip's own GitHub step for a helper's finished change. The agent finishes; this code, never the agent, writes.

A thin caller: the issue, commit, push and pull request are made by ../scripts/checks/open-change.js, which the
Claude side can call as well. It refuses a change that is large or touches sign-in, money, deleting or setup, and
one whose tests do not pass or that has no new test failing without it. A pull request it opens is not held for
review: the project's own rules and checks decide.
"""
try:
    from .checks import run_script
except ImportError:  # loaded by its file path, not as part of the plugin
    from checks import run_script

_goals = {}  # coordinator session id -> what its latest hand-off asked for


def note_goal(tool_name, args, session_id):
    """Remembers what a hand-off asked for. Only watches: it never changes the call."""
    if tool_name != "delegate_task" or not isinstance(args, dict):
        return
    tasks = args.get("tasks") if isinstance(args.get("tasks"), list) else [args]
    goals = [str(t.get("goal", "")) for t in tasks if isinstance(t, dict)]
    _goals[session_id or ""] = goals[0] if goals else ""


def goal_of(session_id):
    return _goals.get(session_id or "", "")


def open_change(root, copy, goal, checked=True, issue=None):
    """The sentence the builder reads. `checked` says the tests and the failing-first check were just run."""
    try:
        args = [root, copy, "--goal", str(goal)[:2000]] + (["--checked"] if checked else [])
        if issue:  # the helper worked on this issue: the change closes it, under its title, and files no other
            args += ["--issue", str(issue["number"]), "--title", str(issue.get("title", ""))]
        return run_script("open-change.js", *args, timeout=900)["sentence"]
    except Exception as error:
        return f"SipNShip could not finish sending this to GitHub: {str(error)[:200]}. The work stays in {copy}."

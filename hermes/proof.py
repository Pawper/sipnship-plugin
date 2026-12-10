"""A code change from a helper carries a new test that fails without it. SipNShip checks; the model's word is not used.

A thin caller: the three runs are made by ../scripts/checks/failing-first.js, which the Claude side can call as well.
"""
try:
    from .checks import run_script
except ImportError:  # loaded by its file path, not as part of the plugin
    from checks import run_script


TOLD = (" With any code change, add a new test, with its own name, to that file's test file: it must fail without your"
        " change and pass with it. Editing an old test's expected value does not count. Without such a test SipNShip sends nothing.")


def proof(copy, base=None):
    """{verdict: proven|missing, reason, sentence} for the work copy's change."""
    return run_script("failing-first.js", copy, *(["--base", base] if base else []), timeout=1500)


def missing(copy, base=None):
    """Why this change has no new test that fails without it, or None when it has one."""
    return proof(copy, base).get("reason")

"""How a Hermes round's turn ended and what it cost, kept apart from the runner (hermes-run.py) that calls it.

Money. A hosted round has a limit on money beside its limits on steps and time. The tokens are the ones Hermes itself reports for the session
(input that was not cached, input that was, output); the price is the job's, in dollars per million tokens (console/hermes-profile.js holds the
table and the date it was read). A hosted model with no known price has no money limit and says its cost is not known, and the limits on steps
and time still hold. A local model costs nothing and is never priced.
"""


def cost_of(tokens, price):
    """Dollars for those tokens at that price (dollars per million tokens: in, cached, out); None when the price is not known."""
    if not price:
        return None
    return (tokens["input"] * price["in"] + tokens["cached"] * price["cached"] + tokens["output"] * price["out"]) / 1_000_000


def tokens_so_far(agent):
    """What Hermes itself reports for the session so far."""
    count = lambda name: int(getattr(agent, name, 0) or 0)
    return {"input": count("session_input_tokens"), "cached": count("session_cache_read_tokens"), "output": count("session_output_tokens")}


def account(out, job, agent):
    """The tokens used and what they cost, written into the result of every turn that ran (a hosted round says it when it ends)."""
    try:
        used = tokens_so_far(agent)
        out["usage"] = used
        out["cost"] = cost_of(used, job.get("price")) if job.get("provider") != "ollama" else None
    except Exception:
        pass


def watch_the_money(out, job, agent):
    """Before each call to the model, a hosted round with a known price has what it has used priced; a round at its limit is given no more
    calls (the calls it has left are set to the ones it has made)."""
    limit, price = float(job.get("money_limit") or 0), job.get("price")
    if job.get("provider") == "ollama" or limit <= 0 or not price:
        return

    def before_each_call(api_call_count, _previous_tools=None):
        if not out.get("money_stopped") and cost_of(tokens_so_far(agent), price) >= limit:
            out["money_stopped"] = True
            agent.max_iterations = int(api_call_count)
    agent.step_callback = before_each_call


# Hermes's own names for a hosted provider saying a limit is reached (spec 044-model-providers, rule 2).
LIMIT_REASONS = ("rate_limit", "upstream_rate_limit", "billing")


def why_unfinished(out, job, done):
    """Why a turn Hermes gave back is not a finished one: (kind, plain words), from the result's own fields."""
    reason = str(done.get("turn_exit_reason") or "")
    if out.get("money_stopped"):
        return "money", f"it reached its limit of ${float(job.get('money_limit') or 0):.2f} before it answered"
    # A billing verdict Hermes could not confirm may be something else, so it is an ordinary error.
    if (job.get("provider") != "ollama" and done.get("failed") and done.get("failure_reason") in LIMIT_REASONS
            and not done.get("billing_unverified")):
        if isinstance(done.get("failure_resets_at"), (int, float)):
            out["limit_resets_at"] = done["failure_resets_at"]
        return "limit", "the provider says its limit is reached"
    if reason.startswith("max_iterations_reached") or reason.startswith("error_near_max_iterations"):
        return "steps", f"it used up its {int(job['max_turns'])} steps before it answered"
    if reason == "budget_exhausted" or "budget" in reason:
        return "time", "it used up its time before it answered"
    if done.get("interrupted") or reason.startswith("interrupted"):
        return "interrupted", "the turn was interrupted before it answered"
    if done.get("failed") or done.get("error"):
        return "error", "the turn ended with an error" + (f" ({str(done.get('error'))[:160]})" if done.get("error") else f" ({reason[:120]})" if reason else "")
    return "other", "the turn ended without a final answer" + (f" ({reason[:120]})" if reason else "")

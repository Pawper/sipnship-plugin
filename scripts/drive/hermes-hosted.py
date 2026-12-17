"""The parts of a hosted Hermes round that need no Hermes to be understood (specs/039-agentic-workflows): what may sit in the round's
sign-in file, and what a hosted provider is not told about the computer. Kept apart so the cases run anywhere there is a Python.

Hermes, whenever it loads a provider's pool of credentials, writes the keys it found in the environment into the profile's
`auth.json` as rows (`agent/credential_pool.py`, load_pool and its seeding from the environment). A row holds a label, the source's
name and a fingerprint of the key, never the key. That is a side effect of using a hosted key, and it cannot be switched off from
outside, so the proof accepts exactly that file and nothing more: rows for the chosen provider alone, with no secret in them. A
file holding a key, a token, a refresh token, a saved sign-in of any provider (`providers`), a row of another provider or anything
else it cannot read as that is refused, as before.
"""
import json
import re

TOP = {"version", "providers", "credential_pool", "updated_at"}
# A name that carries a secret. The fingerprint and the source's name are about the key, not the key.
SECRETISH = re.compile(r"(token|secret|password|passwd|api_?key|agent_key|credential|private|cookie|bearer|authorization)", re.I)
ABOUT_A_KEY = {"secret_fingerprint", "secret_source", "credential_pool"}


def _walk(value, path, secret, problems):
    if isinstance(value, dict):
        for k, v in value.items():
            name = str(k)
            if name not in ABOUT_A_KEY and SECRETISH.search(name) and v not in (None, "", {}, [], False, 0):
                problems.append("a value named " + name)
            _walk(v, path + [name], secret, problems)
    elif isinstance(value, list):
        for v in value:
            _walk(v, path, secret, problems)
    elif isinstance(value, str) and secret and secret in value:
        problems.append("the key itself")


def sign_in_file_problems(text, is_chosen, secret=""):
    """What is wrong with a profile's auth.json, for a round on one hosted provider; [] when it holds only that provider's secret-free rows.

    `is_chosen(name)` says whether a provider name in the file is the chosen one (Hermes's own spelling of it); `secret` is the key the round
    was given, which must not be anywhere in the file."""
    try:
        data = json.loads(text)
    except ValueError:
        return ["it is not readable"]
    if not isinstance(data, dict):
        return ["it is not readable"]
    problems = []
    extra = sorted(set(data) - TOP)
    if extra:
        problems.append("it holds " + ", ".join(extra))
    if data.get("providers") not in (None, {}):
        problems.append("it holds a saved sign-in")
    pool = data.get("credential_pool")
    if pool is not None and not isinstance(pool, dict):
        problems.append("its pool is not readable")
        pool = {}
    for name, rows in (pool or {}).items():
        if not is_chosen(str(name)):
            problems.append("it holds a row for " + str(name))
        if not isinstance(rows, list) or not all(isinstance(r, dict) for r in rows):
            problems.append("its rows are not readable")
    # A provider's own name (nebius-token-factory) is a name, not a secret: the rows are read, and the names above them are not.
    _walk({k: v for k, v in data.items() if k != "credential_pool"}, [], secret, problems)
    for rows in (pool or {}).values():
        _walk(rows, [], secret, problems)
    for name in (pool or {}):
        if secret and secret in str(name):
            problems.append("the key itself")
    return sorted(set(problems))


def profile_line(_agent=None):
    """Hermes's own line about the active profile names the folders it reads and writes, which sit under the account's home; a hosted round
    is told only that it has a profile of its own."""
    return "This session runs in a Hermes profile of its own."


def without_home_and_folder(hints):
    """What a hosted provider is told about the computer: nothing. Hermes's own hints name the user's home folder and the working folder (and
    its scratch folder), which holds the account's name; the file tools need none of it, so a hosted round sends none."""
    return []

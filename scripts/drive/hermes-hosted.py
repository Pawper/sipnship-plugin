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
import time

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


# The block Hermes adds to a coding project's system prompt (agent/coding_context.py): its first line is the project's full path, and a
# worktree line tells the agent to commit, push and open a pull request, which a round can do none of (the round's brief says so).
PUSH_SENTENCE = re.compile(r"[ ;,]*commit and push your changes, and open a PR if appropriate\.?")
ROOT_LINE = re.compile(r"^(- Root:).*$", re.M)


def round_workspace_block(block, hosted):
    """The workspace block as a round sends it: the sentence about pushing is gone from every round, and in a hosted round the root is a
    dot (branch, status and file names stay). Only what Hermes added is changed; the project's own files and the agent's words never are."""
    block = PUSH_SENTENCE.sub("", block or "")
    if hosted:
        block = ROOT_LINE.sub(r"\1 .", block)
    return block


def folders_in_prompt(prompt, folders):
    """The folders (the work copy, the home folder, the temporary folder, any other given) that still appear in a built system prompt, in any
    spelling a path takes; [] when none does. Very short names (a bare drive) are not looked for."""
    found = []
    flat_prompt = prompt.replace("\\\\", "/").replace("\\", "/").lower()
    for folder in folders:
        flat = str(folder or "").replace("\\", "/").rstrip("/").lower()
        if len(flat) > 3 and flat in flat_prompt:
            found.append(str(folder))
    return found


def make_workspace_plain(hosted):
    """Hermes's "Workspace" block (agent/coding_context.py) is built from this process's own function; put it right here, in this process only.
    Raises when Hermes no longer has the function, so the round does not start on a prompt that was not looked at."""
    from agent import coding_context
    original = coding_context.build_coding_workspace_block
    if not callable(original):
        raise AttributeError("build_coding_workspace_block")
    coding_context.build_coding_workspace_block = lambda *a, **k: round_workspace_block(original(*a, **k), hosted)


def look_at_the_prompt(agent, copy, refuse):
    """A last look, before the model is called and at every later build of the prompt: the copy's folder, the home folder and the temporary
    folder are nowhere in the system prompt the agent built, or `refuse(words)` ends the round before it starts."""
    import os
    import tempfile
    folders = [f for base in (copy, os.path.expanduser("~"), tempfile.gettempdir()) for f in (base, os.path.realpath(base))]
    build = agent._build_system_prompt

    def looked_at(*a, **k):
        prompt = build(*a, **k)
        if folders_in_prompt(prompt, folders):
            refuse("the round was not started: the prompt it built still names a folder on this computer, which a hosted provider must not be told")
        return prompt

    agent._build_system_prompt = looked_at
    try:
        looked_at(None)
    except Exception as error:
        refuse(f"the prompt could not be built to be looked at ({type(error).__name__}: {str(error)[:160]})")


def without_home_and_folder(hints):
    """What a hosted provider is told about the computer: nothing. Hermes's own hints name the user's home folder and the working folder (and
    its scratch folder), which holds the account's name; the file tools need none of it, so a hosted round sends none."""
    return []


def keep_to_the_round(job, no_start):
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
    try:
        make_workspace_plain(job["provider"] != "ollama")  # the "Workspace" block Hermes adds: no push sentence, and no path in a hosted round
    except Exception as error:
        no_start(f"the workspace block of the prompt could not be made plain ({type(error).__name__})")
    if job["provider"] != "ollama":
        try:
            from agent import prompt_builder
            if not callable(getattr(prompt_builder, "_local_host_hints", None)):
                raise AttributeError("_local_host_hints")
            prompt_builder._local_host_hints = lambda: without_home_and_folder([])
            from agent import system_prompt
            if not callable(getattr(system_prompt, "_active_profile_line", None)):
                raise AttributeError("_active_profile_line")
            system_prompt._active_profile_line = profile_line
        except Exception as error:
            no_start(f"the hosted model could not be kept from being told the home folder ({type(error).__name__})")

"""A file tool's reply, for a round on a hosted model, with the builder's folders taken out of what the tool itself added (specs/039-agentic-workflows).

The work copy sits under the builder's own home, so its full path carries the account's name; Hermes's file tools print it in what they give
back (a search's paths, a write's and a patch's resolved path, a diff's headers, a linter's output, an error's words).

What is hidden, and what never is. The project's own text is what the job needs the provider to have, so it goes through exactly as it is:
a read's `content`, a search's matched lines (`matches[].content`, and the `  <line>: <text>` rows of `matches_text`), and a diff's own lines.
Only what the tool adds is changed: path fields, a diff's two header lines, and the tool's own words (errors, warnings, hints, the linter's
output). A folder is taken out by its exact spellings; the account's name is never searched for on its own, because a project's text may
hold it (a variable called `admin`) and an agent that wrote the changed text back would put the stand-in into the project.

A reply in a shape not known here (shape_reply raises Unshowable) is not passed on and not changed: the hook keeps it back with a plain
message, so nothing leaks silently and no text is altered silently. The same message is given when the hiding itself fails.
"""
import json
import os
import re

# By what the field holds. Anything else with text in it is a shape not known: the whole reply is kept back.
PROJECT_TEXT = {"content", "base64_content"}                                    # the file's own text: never changed
PATH_FIELDS = {"path", "resolved_path", "files", "files_modified", "files_created", "files_deleted", "similar_files"}
WORDS = {"error", "message", "warning", "_warning", "_hint", "hint", "note", "limit_reason", "complete", "lsp_diagnostics", "matches_format"}
PLAIN_TEXT = {"mime_type", "dimensions", "pattern"}                             # no folder in them: a type, a size, the model's own search words


class Unshowable(Exception):
    pass


def _spellings(*folders):
    """Every way a folder may be printed (slashes, backslashes, doubled backslashes in JSON, a /c/ form), longest first."""
    spellings = set()
    for base in folders:
        if not base:
            continue
        for b in (base, os.path.realpath(base), os.path.abspath(base)):
            flat = b.replace("\\", "/")
            spellings.update({flat, flat.replace("/", "\\"), flat.replace("/", "\\\\")})
            if flat[1:2] == ":":
                spellings.add("/" + flat[0].lower() + flat[2:])
    return sorted((s.rstrip("/\\") for s in spellings if s.rstrip("/\\")), key=len, reverse=True)


def relative_to_copy(text, copy):
    """The text with the copy's folder taken out: a path inside it is left relative to it, the copy itself is a dot."""
    ordered = _spellings(copy)
    if not ordered:
        return text
    folder = "|".join(re.escape(s) for s in ordered)
    text = re.sub("(?i)(?:" + folder + r")(?:\\\\|\\|/)", "", text)
    return re.sub("(?i)(?:" + folder + r")(?![\w-])", ".", text)


def hide(text, copy, folders=()):
    """A piece of text the tool added: the copy's folder taken out, every other folder in `folders` (the home folder, the temporary folder,
    the folder the copies sit in, Hermes's own folder for rounds) shown as <folder>."""
    text = relative_to_copy(text, copy)
    ordered = _spellings(*folders)
    if ordered:
        text = re.sub("(?i)(?:" + "|".join(re.escape(s) for s in ordered) + r")(?![\w-])", "<folder>", text)
    return text


def _headers(diff, h):
    """A diff's own lines are the project's text; only its header lines (`--- a/PATH`, `+++ b/PATH`) carry a path."""
    return "".join(h(line) if re.match(r"(---|\+\+\+) [ab]/", line) else line for line in diff.splitlines(keepends=True))


def _rows(text, h):
    """matches_text: a path on a line of its own, then `  <line>: <text>` rows. Only the path lines are hidden; the rows are the project's text."""
    return "\n".join(line if re.match(r"  \d+: ", line) else h(line) for line in text.split("\n"))


def _strings(value, h):
    """Every text inside a tool's own words (the linter's dictionary) hidden; numbers and flags as they are."""
    if isinstance(value, str):
        return h(value)
    if isinstance(value, list):
        return [_strings(v, h) for v in value]
    if isinstance(value, dict):
        return {k: _strings(v, h) for k, v in value.items()}
    return value


def shape_reply(text, copy, folders=()):
    """The reply with what the tool added hidden and the project's own text untouched; raises Unshowable for a shape not known."""
    try:
        data = json.loads(text)
    except ValueError:
        raise Unshowable("not JSON")
    if not isinstance(data, dict):
        raise Unshowable("not an object")

    def h(s):
        return hide(s, copy, folders)

    out = {}
    for key, value in data.items():
        if value is None or isinstance(value, (bool, int, float)):
            out[key] = value
        elif key in PROJECT_TEXT and isinstance(value, str):
            out[key] = value
        elif key in PLAIN_TEXT and isinstance(value, str):
            out[key] = value
        elif key in PATH_FIELDS and isinstance(value, str):
            out[key] = h(value)
        elif key in PATH_FIELDS and isinstance(value, list) and all(isinstance(v, str) for v in value):
            out[key] = [h(v) for v in value]
        elif key in WORDS and isinstance(value, str):
            out[key] = h(value)
        elif key == "lint" and isinstance(value, dict):
            out[key] = _strings(value, h)
        elif key == "diff" and isinstance(value, str):
            out[key] = _headers(value, h)
        elif key == "matches_text" and isinstance(value, str):
            out[key] = _rows(value, h)
        elif key == "counts" and isinstance(value, dict) and all(isinstance(v, int) for v in value.values()):
            out[key] = {h(k): v for k, v in value.items()}
        elif key == "matches" and isinstance(value, list):
            rows = []
            for m in value:
                if not (isinstance(m, dict) and set(m) <= {"path", "line", "content"} and isinstance(m.get("path"), str) and isinstance(m.get("content"), str)):
                    raise Unshowable("a match of a shape not known")
                rows.append({k: (h(v) if k == "path" else v) for k, v in m.items()})
            out[key] = rows
        else:
            raise Unshowable("a field not known: " + key)
    return json.dumps(out, ensure_ascii=False)


def round_reply(result, kept_back):
    """A file tool's reply in this round, naming no folder of the builder's; kept_back when it cannot be shown so."""
    copy = os.environ.get("SIPNSHIP_FENCE_COPY", "")
    if not copy or not isinstance(result, str):
        return kept_back
    hidden = json.loads(os.environ.get("SIPNSHIP_HIDE") or "{}")
    return shape_reply(result, copy, hidden.get("folders") or [])

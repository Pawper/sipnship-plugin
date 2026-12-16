"""A fence round a Hermes round's work copy.

A round names its copy in the environment (SIPNSHIP_FENCE_COPY). While that is set, every tool call is judged here before it
runs: only Hermes's four file tools, with only the arguments they are known to take, and only on paths that really are
inside the copy, after links, junctions, `..`, drive letters, case, short names and the path spellings Windows has are
resolved; and inside the copy never a `.git` or installed packages. Hermes keeps its working folder only as a starting point
and denies a few system paths, so this is the fence. A call this cannot be sure of is refused: it never lets one through.
"""
import json
import ntpath
import os
import re
import shutil
import subprocess

FENCE = "SIPNSHIP_FENCE_COPY"
NAMES = "SIPNSHIP_FENCE_NAMES"  # a JSON list: the files the issue names, known before the start
FILES_RULE = os.path.join(os.path.dirname(os.path.dirname(os.path.realpath(__file__))), "scripts", "checks", "hermes-files.js")

# The four file tools, and every argument each is known to take. Another tool, or another argument, is not a yes.
ALLOWED = {
    "read_file": {"path", "offset", "limit"},
    "write_file": {"path", "content"},
    "patch": {"mode", "path", "old_string", "new_string", "replace_all", "patch"},
    "search_files": {"pattern", "target", "path", "file_glob", "limit", "offset", "order", "output_mode", "context"},
}
NEVER_INSIDE = {".git", "node_modules"}
_HEADER = re.compile(r"(?i)^\*\*\*\s+(?:Add File|Update File|Delete File|Move to|Move File to)\s*:\s*(.+?)\s*$")
_PLAIN = {"*** begin patch", "*** end patch", "*** end of file"}

_WORDS = "A Hermes round may use only its file tools, and only inside its own copy of the project, so this was not done."


class Refused(Exception):
    pass


def active():
    """Whether this process is a fenced round. A mark that is set but empty is a fence with no copy: everything is refused."""
    return os.environ.get(FENCE) is not None


def _real(path):
    return os.path.realpath(path)


def _inside(copy_real, raw):
    """The path, resolved, when it is inside the copy and not somewhere never allowed; raises Refused otherwise."""
    if not isinstance(raw, str) or not raw.strip() or "\x00" in raw:
        raise Refused("a path that is not text")
    if raw.startswith("~") or "$" in raw or "%" in raw:
        raise Refused("a path with a home or variable in it")
    if os.name == "nt":
        if raw.startswith(("\\\\", "//")):
            raise Refused("a network or extended path")
        drive, rest = ntpath.splitdrive(raw)
        if drive and not rest.startswith(("\\", "/")):
            raise Refused("a path relative to a drive")
    full = raw if os.path.isabs(raw) else os.path.join(copy_real, raw)
    real = _real(full)
    if os.name == "nt" and real.startswith("\\\\?\\"):
        real = real[4:]
    a, b = os.path.normcase(copy_real), os.path.normcase(real)
    try:
        if os.path.commonpath([a, b]) != a:
            raise Refused("a path outside the copy")
    except ValueError:
        raise Refused("a path on another drive")
    rel = os.path.relpath(b, a)
    for part in ([] if rel == "." else rel.replace("\\", "/").split("/")):
        if ":" in part:
            raise Refused("a path with a stream in it")
        if part.rstrip(". ").lower() in NEVER_INSIDE:
            raise Refused("git's own files or installed packages")
    return real


def _glob(raw):
    """A filename pattern: relative, and never climbing."""
    if not isinstance(raw, str) or "\x00" in raw:
        raise Refused("a pattern that is not text")
    if raw.startswith(("/", "\\", "~")) or ":" in raw or "$" in raw or "%" in raw or ".." in raw.replace("\\", "/").split("/"):
        raise Refused("a pattern that leaves the folder")


def _patch_text(copy_real, text):
    """Every file a patch text names must be inside the copy; a text this cannot read is refused."""
    if not isinstance(text, str):
        raise Refused("a patch that is not text")
    lines = text.replace("\r\n", "\n").split("\n")
    named = 0
    for line in lines:
        if not line.startswith("***"):
            continue
        if line.strip().lower() in _PLAIN:
            continue
        found = _HEADER.match(line)
        if not found:
            raise Refused("a patch line this cannot read")
        _inside(copy_real, found.group(1))
        named += 1
    if "*** begin patch" not in text.lower() or not named:
        raise Refused("a patch that names no file this can read")


def _writable(copy_real, reals):
    """Writes go only to the files the issue names and the tests of those files, by the one rule in hermes-files.js. Anything
    that cannot be asked is refused."""
    try:
        names = json.loads(os.environ.get(NAMES, ""))
        if not isinstance(names, list) or not all(isinstance(n, str) for n in names) or not names:
            raise Refused("no files named")
        node = shutil.which("node")
        if not node:
            raise Refused("no node")
        rels = [os.path.relpath(r, copy_real).replace("\\", "/") for r in reals]
        r = subprocess.run([node, FILES_RULE, "--judge"], input=json.dumps({"names": names, "paths": rels}), capture_output=True,
                           text=True, timeout=30)
        if r.returncode != 0 or json.loads(r.stdout.strip().splitlines()[-1]).get("refused") is not None:
            raise Refused("a file the issue does not name")
    except Refused:
        raise
    except Exception:
        raise Refused("the rule could not be asked")


def _paths_of(copy_real, tool_name, args):
    """The real paths a write or patch would touch: the path argument and every file a patch text names."""
    out = []
    if args.get("path") is not None:
        out.append(_inside(copy_real, args["path"]))
    if tool_name == "patch" and args.get("patch") is not None:
        for line in str(args["patch"]).replace("\r\n", "\n").split("\n"):
            found = _HEADER.match(line)
            if found:
                out.append(_inside(copy_real, found.group(1)))
    return out


def absolute(tool_name, args, copy=None):
    """The arguments to hand back so Hermes resolves exactly what the fence judged: relative paths made absolute, a search with
    no folder given the copy. {} when nothing needs changing. Call only after check() said yes."""
    copy = os.environ.get(FENCE) if copy is None else copy
    copy_real = _real(copy)
    changes = {}
    if tool_name in ("read_file", "write_file", "patch") and args.get("path") is not None and not os.path.isabs(args["path"]):
        changes["path"] = _inside(copy_real, args["path"])
    if tool_name == "search_files":
        if args.get("path") is None:
            changes["path"] = copy_real
        elif not os.path.isabs(args["path"]):
            changes["path"] = _inside(copy_real, args["path"])
    if tool_name == "patch" and isinstance(args.get("patch"), str):
        def hand(m):
            return m.group(0)[: m.start(1) - m.start(0)] + _inside(copy_real, m.group(1)).replace("\\", "/")
        text = re.sub(r"(?im)^\*\*\*\s+(?:Add File|Update File|Delete File|Move to|Move File to)\s*:\s*(.+?)\s*$", hand, args["patch"])
        if text != args["patch"]:
            changes["patch"] = text
    return changes


def check(tool_name, args, copy=None):
    """The words that refuse this call, or None when it is a file tool call wholly inside the copy."""
    try:
        copy = os.environ.get(FENCE) if copy is None else copy
        if not copy or not os.path.isdir(copy):
            return _WORDS
        copy_real = _real(copy)
        if tool_name not in ALLOWED or not isinstance(args, dict):
            return _WORDS
        if set(args) - ALLOWED[tool_name]:
            return _WORDS
        if tool_name in ("read_file", "write_file"):
            _inside(copy_real, args.get("path"))
            if tool_name == "write_file":
                _writable(copy_real, _paths_of(copy_real, tool_name, args))
        elif tool_name == "patch":
            if "path" in args:
                _inside(copy_real, args["path"])
            if args.get("patch") is not None:
                _patch_text(copy_real, args["patch"])
            elif "path" not in args:
                return _WORDS
            _writable(copy_real, _paths_of(copy_real, tool_name, args))
        else:  # search_files: a folder to search (the copy itself when none is named), and filename patterns that stay inside it
            _inside(copy_real, args["path"]) if "path" in args else None
            if args.get("target") == "files":
                _glob(args.get("pattern"))
            if "file_glob" in args and args["file_glob"] is not None:
                _glob(args["file_glob"])
        return None
    except Refused:
        return _WORDS
    except Exception:  # cannot decide is refused
        return _WORDS

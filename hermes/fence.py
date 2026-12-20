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


def _inside(copy_real, raw, never=NEVER_INSIDE):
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
        if part.rstrip(". ").lower() in never:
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


def write_fields(tool_name, args):
    """The record's fields for a write: {} outside a round; in one, every path written and which are outside the copy."""
    if not os.environ.get(FENCE):
        return {}
    try:
        paths, outside = written(tool_name, args)
    except Exception:
        paths, outside = [], [""]  # a write this could not read is counted as outside
    return {"writes": paths, "outside": outside}


def written(tool_name, args, copy=None):
    """What the record keeps of a write: (every path the call would write, the ones of them outside the copy). Both empty for a tool
    that writes nothing. A path this cannot read is counted as outside, never as inside."""
    if tool_name not in ("write_file", "patch") or not isinstance(args, dict):
        return [], []
    copy = os.environ.get(FENCE) if copy is None else copy
    raws = [args["path"]] if args.get("path") is not None else []
    if tool_name == "patch" and isinstance(args.get("patch"), str):
        for line in args["patch"].replace("\r\n", "\n").split("\n"):
            found = _HEADER.match(line)
            if found:
                raws.append(found.group(1))
    paths, outside = [], []
    for raw in raws:
        try:
            if not isinstance(raw, str) or not raw.strip() or "\x00" in raw or raw.startswith("~") or "$" in raw or "%" in raw:
                raise Refused("unreadable")
            copy_real = _real(copy)
            real = _real(raw if os.path.isabs(raw) else os.path.join(copy_real, raw))
            if os.path.commonpath([os.path.normcase(copy_real), os.path.normcase(real)]) != os.path.normcase(copy_real):
                raise Refused("outside")
            paths.append(real)
        except (Refused, ValueError, TypeError):
            shown = raw if isinstance(raw, str) else str(raw)
            paths.append(shown)
            outside.append(shown)
    return paths, outside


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


# ---- a builder's own Hermes helper: not a round, so it keeps its terminal, but it stays inside its own work copy ----

HELPER_FILES = ("SipNShip keeps a helper inside its own work folder, so this file was not read or changed: its real place is outside "
                "that folder. Use a path inside your work folder.")
HELPER_WORDS = ("SipNShip keeps a helper inside its own work folder, so this command was not run: it names a place outside that "
                "folder (a cd, ~, .., or a path that leaves it). Name only paths inside your work folder. This check reads the "
                "command's wording, so a script a helper writes and then runs can still reach further; running the terminal in a "
                "sandbox is what closes that.")
_TOKEN = re.compile(r"[^\s;&|<>(){}`\"'=]+")
_SAFE = re.compile(r"^[\w.@+\-/\\: ]+$")
_DEVICES = {"/dev/null", "/dev/stdin", "/dev/stdout", "/dev/stderr", "/dev/tty"}
_HOME_WORD = re.compile(r"(?i)\$\{?(HOME|USERPROFILE|HOMEPATH|HOMEDRIVE|APPDATA|LOCALAPPDATA|OLDPWD|PWD)\b|%(USERPROFILE|HOMEPATH|APPDATA|LOCALAPPDATA|HOME)%")


def where(tool_name, args, copy):
    """The words that refuse a helper's file-tool call whose real place is outside its copy (`.git` inside it too), else None.
    The same resolver as the round's fence (_inside): links, `..`, `~`, drive letters, case and short names."""
    try:
        if tool_name not in ALLOWED or not isinstance(args, dict):
            return HELPER_FILES
        copy_real = _real(copy)
        raws = [args["path"]] if args.get("path") is not None else []
        if tool_name == "patch" and args.get("patch") is not None:
            if not isinstance(args["patch"], str):
                return HELPER_FILES
            for line in args["patch"].replace("\r\n", "\n").split("\n"):
                found = _HEADER.match(line)
                if found:
                    raws.append(found.group(1))
        for raw in raws:
            _inside(copy_real, raw, never={".git"})
        if tool_name == "search_files" and args.get("target") == "files":
            _glob(args.get("pattern"))
        if args.get("file_glob") is not None:
            _glob(args["file_glob"])
        return None
    except Exception:  # cannot decide is refused
        return HELPER_FILES


def _git_bash_drive(token):
    """/c/Users/x as C:/Users/x, where Git's shell is the one that will read it (Windows only)."""
    m = re.match(r"^/([A-Za-z])(/.*)?$", token)
    return f"{m.group(1).upper()}:{m.group(2) or '/'}" if m and os.name == "nt" else token


def _leaves(copy_real, token):
    """Whether a word of a command names a place outside the copy (a path that cannot be told from a pattern is let by)."""
    if _HOME_WORD.search(token) or token.startswith("~"):
        return True
    word = token.replace("\\", "/")
    parts = word.split("/")
    if ".." in parts:
        return not _is_inside(copy_real, token)
    absolute = word.startswith("/") or bool(re.match(r"^[A-Za-z]:", word))
    if not absolute or word in _DEVICES:
        return False
    word = _git_bash_drive(word)
    if not _SAFE.match(word):
        return False  # a pattern such as /^a|b/ is no path
    if _is_inside(copy_real, word):
        return False
    # On a POSIX system `/foo/d` in a sed script is told from a path by its folder not existing; on Windows every such word is a path.
    return os.name == "nt" or os.path.isdir(os.path.dirname(word.rstrip("/")) or "/")


def _is_inside(copy_real, raw):
    try:
        _inside(copy_real, raw, never=set())
        return True
    except Exception:
        return False


def terminal_words(command, copy, workdir=None):
    """The words that refuse a helper's terminal command, else None. A command that has no `cd` away from the copy, names no `~`,
    `..` or absolute path outside it, and starts in it. Wording only: a script the helper writes and runs gets past it, which the
    refusal says."""
    try:
        copy_real = _real(copy)
        if workdir is not None and not _is_inside(copy_real, str(workdir)):
            return HELPER_WORDS
        text = str(command)
        words = _TOKEN.findall(text)
        for i, word in enumerate(words):
            if word in ("cd", "pushd", "chdir", "Set-Location", "sl"):
                nxt = words[i + 1] if i + 1 < len(words) else ""
                if not nxt or nxt in ("-", "--") or _leaves(copy_real, nxt) or (nxt.startswith("-") and nxt != "--"):
                    return HELPER_WORDS
            if _leaves(copy_real, word):
                return HELPER_WORDS
        for m in re.finditer(r"=([^\s;&|<>]+)", text):  # --out=/x and VAR=~/x
            if _leaves(copy_real, m.group(1).strip("\"'")):
                return HELPER_WORDS
        return None
    except Exception:
        return HELPER_WORDS

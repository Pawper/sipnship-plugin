"""One line per case for the "a Hermes full read is kept on Windows" block. Arguments: an empty folder, the plugin's hermes/stable_read.py.

Hermes's read tracking is stood in for by two small modules that carry its own two functions (`_file_metadata` from the path, `_file_version`
from the open file and then the path); where the open file and the path disagree on the changed time, as they do on Windows for many files,
the stand-in's version is "not known", exactly as in Hermes. No Hermes is needed.
"""
import hashlib
import importlib.util
import os
import stat
import sys
import types

folder, fix = sys.argv[1], sys.argv[2]
os.makedirs(folder, exist_ok=True)
spec = importlib.util.spec_from_file_location("stable_read_under_test", fix)
stable = importlib.util.module_from_spec(spec)
spec.loader.exec_module(stable)
SKEW = {"ns": 0}


def say(name, yes, got=""):
    print(f"{name}={'ok' if yes else 'FAILED ' + repr(got)}")


FIELDS = ("st_dev", "st_ino", "st_size", "st_mtime_ns", "st_ctime_ns")


def make():
    tracking = types.ModuleType("tools.file_tools_read_tracking")
    tools = types.ModuleType("tools.file_tools")

    def on_host(resolved):
        return True

    def metadata(resolved):
        st = os.stat(resolved)
        return tuple(getattr(st, f) for f in FIELDS)

    def version(resolved):  # Hermes's own, with the skew a Windows open file shows in its changed time
        fd = os.open(resolved, os.O_RDONLY | getattr(os, "O_BINARY", 0))
        with os.fdopen(fd, "rb") as stream:
            before = os.fstat(stream.fileno())
            digest = hashlib.sha256(stream.read()).digest()
            after = os.stat(resolved)
        seen = tuple(getattr(before, f) for f in FIELDS)
        seen = (*seen[:4], seen[4] + SKEW["ns"])
        if seen == tuple(getattr(after, f) for f in FIELDS):
            return (*seen, digest)
        return None

    tracking._on_host, tracking._file_metadata, tracking._file_version = on_host, metadata, version
    tools._file_version = version
    return tracking, tools


def stable_after_read(tracking, path):
    """Hermes's own test of a full read: the version's fields are the path's fields from before the read, and from after it."""
    before = tracking._file_metadata(path)
    got = tracking._file_version(path)
    return got is not None and got[:-1] == before == tracking._file_metadata(path)


path = os.path.join(folder, "water.ts")
open(path, "w", newline="\n").write("export const water = () => 1;\n")

# The two sources agree: nothing is changed, the fix is not even reached.
def own_skew(p):  # what this computer's own open file and path already differ by (Windows: often a millisecond), so the case is the same everywhere
    fd = os.open(p, os.O_RDONLY | getattr(os, "O_BINARY", 0))
    with os.fdopen(fd, "rb") as stream:
        return os.stat(p).st_ctime_ns - os.fstat(stream.fileno()).st_ctime_ns


SKEW["ns"] = own_skew(path)
tracking, tools = make()
plain = tracking._file_version
say("agree-is-kept", stable_after_read(tracking, path))
say("fix-is-put-on", stable.apply({"tracking": tracking, "tools": tools}) is True)
say("agree-still-kept-with-the-fix", stable_after_read(tracking, path))

# The two sources disagree on the changed time: Hermes alone loses the read, with the fix it is kept.
SKEW["ns"] = own_skew(path) + 1_000_000
tracking, tools = make()
say("disagree-is-lost-without-the-fix", stable_after_read(tracking, path) is False)
stable.apply({"tracking": tracking, "tools": tools})
say("disagree-is-kept-with-the-fix", stable_after_read(tracking, path))
say("the-name-the-read-tool-imported-is-fixed-too", tools._file_version is tracking._file_version)
say("the-fix-goes-on-once", stable.apply({"tracking": tracking, "tools": tools}) is True and tracking._file_version.__closure__ is not None and getattr(tracking._file_version, "_sipnship_stable_read", False))
first = tracking._file_version
stable.apply({"tracking": tracking, "tools": tools})
say("a-second-time-changes-nothing", tracking._file_version is first)

# What the version holds: the path's own fields and the bytes' hash, so a changed file is a different version.
before = tracking._file_version(path)
open(path, "w", newline="\n").write("export const water = () => 2;\n")
after = tracking._file_version(path)
say("changed-file-is-another-version", before is not None and after is not None and before != after)
want = hashlib.sha256(open(path, "rb").read()).digest()
say("version-holds-the-hash-of-the-bytes", after[-1] == want)

# A file that changes during the read is not known (the fix keeps Hermes's purpose): the size changes between the two looks.
real_stat, calls = os.stat, {"n": 0}


def moving(p, *a, **k):
    st = real_stat(p, *a, **k)
    calls["n"] += 1
    if calls["n"] >= 2 and str(p) == path:
        return _grown(st)
    return st


class _grown:  # a stat answer whose size grew
    def __init__(self, st):
        self._st = st

    def __getattr__(self, name):
        return self._st.st_size + 1 if name == "st_size" else getattr(self._st, name)


stable.os.stat = moving
try:
    changed = stable._version(path)
finally:
    stable.os.stat = real_stat
say("a-file-that-changes-during-the-read-is-not-known", changed is None, changed)
say("a-folder-is-not-known", stable._version(folder) is None)
say("a-missing-file-is-not-known", stable._version(os.path.join(folder, "gone.ts")) is None)
say("a-hosted-path-is-not-looked-at", stable._version(path, on_host=False) is None)

# A Hermes not shaped as expected is left alone.
odd = types.ModuleType("tools.file_tools_read_tracking")
say("a-changed-shape-is-left-alone", stable.apply({"tracking": odd, "tools": None}) is False)

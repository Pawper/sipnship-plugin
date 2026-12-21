"""A full read that Hermes on Windows does not keep, kept (specs/037-any-agent).

Hermes lets a file be overwritten after a full read only when its file tools can tell the file did not change during the read: they take the
file's version from the open file (`os.fstat`), then from its path (`os.stat`), and call the read "stable" when the two agree on device, file
number, size, modified time and changed time. On Windows with Python 3.14 the two disagree on the changed time (by about a millisecond) for
roughly a quarter to a half of all files, permanently, whether the file is new or years old and whatever is touching it. For such a file the
version comes back as "not known", the full read is not recorded, and the next write_file is refused as "last read with offset/limit
pagination (partial view)", though the agent read every line. Seen on Hermes 0.23.6 on 2026-12-20; on Linux the two always agree.

The fix is Hermes's own check with one change: the file is judged by one source, the path, read before and after the bytes are hashed. A
file written during the read still changes its size or times in that source, so the check keeps its purpose. Nothing is changed where the
two sources already agree, and on any computer but Windows nothing is touched at all.
"""
import hashlib
import os
import stat
import sys

_FIELDS = ("st_dev", "st_ino", "st_size", "st_mtime_ns", "st_ctime_ns")
_MARK = "_sipnship_stable_read"


def _version(path, on_host=True):
    """(device, file number, size, modified, changed, sha256) read from the path alone, or None when the file changed during the read."""
    if not on_host:
        return None
    try:
        first = os.stat(path)
        if not stat.S_ISREG(first.st_mode):
            return None
        fd = os.open(path, os.O_RDONLY | getattr(os, "O_NONBLOCK", 0) | getattr(os, "O_BINARY", 0))
        with os.fdopen(fd, "rb") as stream:
            digest = hashlib.sha256()
            for block in iter(lambda: stream.read(1 << 20), b""):
                digest.update(block)
        after = os.stat(path)
        version = tuple(getattr(after, name) for name in _FIELDS)
        if version != tuple(getattr(first, name) for name in _FIELDS):
            return None
        return (*version, digest.digest())
    except OSError:
        return None


def apply(modules=None):
    """Put the fix on Hermes's file tools; True when it is in place. Only on Windows, only once, and only if Hermes is shaped as expected."""
    if os.name != "nt" and modules is None:
        return False
    try:
        tracking = (modules or {}).get("tracking") or sys.modules.get("tools.file_tools_read_tracking")
        tools = (modules or {}).get("tools") or sys.modules.get("tools.file_tools")
        if tracking is None:
            import importlib
            tracking = importlib.import_module("tools.file_tools_read_tracking")
        original = getattr(tracking, "_file_version", None)
        on_host = getattr(tracking, "_on_host", None)
        if not callable(original) or not callable(on_host):
            return False
        if getattr(original, _MARK, False):
            return True

        def file_version(resolved):
            got = original(resolved)
            return got if got is not None else _version(resolved, on_host(resolved))

        setattr(file_version, _MARK, True)
        tracking._file_version = file_version
        if tools is not None and getattr(tools, "_file_version", None) is original:
            tools._file_version = file_version  # the name Hermes's read tool imported
        return True
    except Exception:
        return False

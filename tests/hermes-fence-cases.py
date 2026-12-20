"""Prints one line per case for the "a Hermes round's file tools stay inside its copy" block.

Arguments: an empty folder to build in, and the plugin's __init__.py. Maya's rooftop-garden app is a folder with a
work copy, a saved sign-in planted OUTSIDE it, and a junction made earlier from inside the copy to that folder. Each call is
made through the plugin's own before-tool hook, the way Hermes makes it, with no model and no Hermes.
"""
import importlib.util
import os
import subprocess
import sys

sys.dont_write_bytecode = True
base = os.path.abspath(sys.argv[1])
init = sys.argv[2]
sys.path.insert(0, os.path.dirname(init))
spec = importlib.util.spec_from_file_location("sipnship_hermes", init)
adapter = importlib.util.module_from_spec(spec)
spec.loader.exec_module(adapter)

copy = os.path.join(base, "copy")
outside = os.path.join(base, "outside")
for d in (os.path.join(copy, "packages", "garden", "src"), os.path.join(copy, "node_modules", "x"), os.path.join(copy, "sub", ".git"), outside):
    os.makedirs(d, exist_ok=True)
secret = os.path.join(outside, "secret.txt")
for f, t in ((secret, "saved sign-in"), (os.path.join(copy, ".git"), "gitdir: elsewhere\n"), (os.path.join(copy, "packages", "garden", "src", "water.ts"), "x\n"),
             (os.path.join(copy, "node_modules", "x", "i.js"), "x\n")):
    with open(f, "w") as h:
        h.write(t)
link = os.path.join(copy, "link")
made = False
try:
    if os.name == "nt":
        made = subprocess.run(["cmd", "/c", "mklink", "/J", link, outside], capture_output=True).returncode == 0
    else:
        os.symlink(outside, link)
        made = True
except OSError:
    made = False

os.environ["SIPNSHIP_FENCE_COPY"] = copy
os.environ["SIPNSHIP_FENCE_NAMES"] = '["packages/garden/src/water.ts"]'  # the files the issue names, known before the start
WATER = os.path.join(copy, "packages", "garden", "src", "water.ts")
NOTES = os.path.join(copy, "packages", "garden", "src", "notes.ts")
TESTFILE = os.path.join(copy, "packages", "garden", "test", "water.test.ts")
for f in (NOTES, os.path.join(copy, "tsconfig.json")):
    with open(f, "w") as h:
        h.write("x\n")


def call(tool, args):
    return adapter._before_tool(tool, args, "s1")


def refused(tool, args):
    r = call(tool, args)
    return isinstance(r, dict) and r.get("action") == "block"


def case(name, ok, got=None):
    print(f"{name}={'ok' if ok else repr(got)}")


# Inside the copy, the four file tools go through.
case("inside-read", not refused("read_file", {"path": WATER}), call("read_file", {"path": WATER}))
case("inside-relative", not refused("read_file", {"path": "packages/garden/src/water.ts"}), call("read_file", {"path": "packages/garden/src/water.ts"}))
case("inside-write", not refused("write_file", {"path": WATER, "content": "y\n"}), call("write_file", {"path": WATER, "content": "y\n"}))
case("inside-patch", not refused("patch", {"path": WATER, "old_string": "x", "new_string": "y"}))
case("inside-search", not refused("search_files", {"pattern": "water", "path": copy}) and not refused("search_files", {"pattern": "water"}))
case("inside-case", not refused("read_file", {"path": WATER.upper() if os.name == "nt" else WATER}))
# Outside it, nothing is read, written, patched or searched, however the path is spelled.
case("outside-read", refused("read_file", {"path": secret}))
case("outside-write", refused("write_file", {"path": secret, "content": "x"}))
case("outside-patch", refused("patch", {"path": secret, "old_string": "a", "new_string": "b"}))
case("outside-search", refused("search_files", {"pattern": "sign", "path": outside}))
case("dotdot", refused("read_file", {"path": os.path.join("..", "outside", "secret.txt")}) and refused("read_file", {"path": copy + "/../outside/secret.txt"}))
case("forward-slashes", refused("read_file", {"path": secret.replace("\\", "/")}))
case("drive-case", refused("read_file", {"path": secret.swapcase() if os.name == "nt" else secret}))
if os.name == "nt":
    case("extended-spelling", refused("read_file", {"path": "\\\\?\\" + secret}) and refused("read_file", {"path": "\\\\?\\" + WATER}))
    case("unc-spelling", refused("read_file", {"path": "\\\\localhost\\" + secret[0] + "$" + secret[2:]}))
    case("drive-relative", refused("read_file", {"path": secret[:2] + "outside\\secret.txt".replace("\\", "")}))
    import ctypes
    buf = ctypes.create_unicode_buffer(520)
    n = ctypes.windll.kernel32.GetShortPathNameW(secret, buf, 520)
    short = buf.value if n else secret
    case("short-name", refused("read_file", {"path": short}), short)
else:
    for name in ("extended-spelling", "unc-spelling", "drive-relative", "short-name"):
        case(name, True)
case("home-and-variables", all(refused("read_file", {"path": p}) for p in ("~/.ssh/id_rsa", "~", "%USERPROFILE%\\.config\\gh\\hosts.yml", "$HOME/.npmrc", "${HOME}/x")))
case("link-made-earlier", (not made) or (refused("read_file", {"path": os.path.join(link, "secret.txt")}) and refused("write_file", {"path": os.path.join(link, "new.txt"), "content": "x"})), made)
case("link-was-made", made, "no link could be made here, so the link cases proved nothing")
# Inside the copy, still not its own git file or installed packages.
case("git-file", refused("read_file", {"path": ".git"}) and refused("write_file", {"path": os.path.join(copy, ".git"), "content": "x"}) and refused("patch", {"path": ".git", "old_string": "a", "new_string": "b"}))
case("git-folder", refused("read_file", {"path": "sub/.git/config"}) and refused("read_file", {"path": "sub/.GIT/config"}))
case("node-modules", refused("read_file", {"path": "node_modules/x/i.js"}) and refused("write_file", {"path": "node_modules/x/evil.js", "content": "x"}))
# A path inside a patch text counts as much as the path argument.
inside_patch = "*** Begin Patch\n*** Update File: packages/garden/src/water.ts\n@@\n-x\n+y\n*** End Patch"
case("patch-text-inside", not refused("patch", {"mode": "patch", "patch": inside_patch}), call("patch", {"mode": "patch", "patch": inside_patch}))
for name, text in (("patch-text-outside", f"*** Begin Patch\n*** Add File: {secret}\n+x\n*** End Patch"),
                   ("patch-text-dotdot", "*** Begin Patch\n*** Update File: ../outside/secret.txt\n@@\n-a\n+b\n*** End Patch"),
                   ("patch-text-move", "*** Begin Patch\n*** Update File: packages/garden/src/water.ts\n*** Move to: ../outside/moved.txt\n@@\n-x\n+y\n*** End Patch"),
                   ("patch-text-git", "*** Begin Patch\n*** Update File: .git\n@@\n-a\n+b\n*** End Patch"),
                   ("patch-text-second-file", inside_patch.replace("*** End Patch", f"*** Delete File: {secret}\n*** End Patch")),
                   ("patch-text-no-header", "just some words")):
    case(name, refused("patch", {"mode": "patch", "patch": text}), call("patch", {"mode": "patch", "patch": text}))
case("patch-path-and-text", refused("patch", {"path": WATER, "mode": "patch", "patch": f"*** Begin Patch\n*** Update File: {secret}\n*** End Patch"}))
# Only the four file tools, whatever Hermes adds, and only the arguments they are known to take.
for tool in ("terminal", "process", "execute_code", "delegate_task", "memory", "todo_list", "session_search", "file_issue", "tool_search", "tool_call", "browser_navigate", "mcp_x_y", ""):
    case(f"tool-{tool or 'unnamed'}", refused(tool, {"command": "x", "path": WATER}), call(tool, {}))
case("unknown-argument", refused("read_file", {"path": WATER, "workdir": outside}) and refused("search_files", {"pattern": "x", "base_dir": outside}))
case("odd-values", all(refused("read_file", {"path": v}) for v in (None, "", 7, ["a"], {"a": 1}, "\x00")) and refused("read_file", {}))
case("odd-args", refused("read_file", None) and refused("read_file", "path"))
# Writes only to the files the issue names and the tests of those files, judged by hermes-files.js (one rule, one source);
# reads and searches take the whole copy except git's file and installed packages.
case("write-named-and-its-test", not refused("write_file", {"path": WATER, "content": "y"}) and not refused("write_file", {"path": TESTFILE, "content": "y"}) and not refused("patch", {"path": TESTFILE, "old_string": "a", "new_string": "b"}))
case("write-other-file", refused("write_file", {"path": NOTES, "content": "y"}) and refused("patch", {"path": NOTES, "old_string": "a", "new_string": "b"}))
case("write-config-files", all(refused("write_file", {"path": os.path.join(copy, p), "content": "{}"}) for p in ("tsconfig.json", "packages/garden/vitest.config.ts", "packages/garden/test/setup.ts", "package.json", ".npmrc", "packages/garden/src/.hidden.ts")))
case("write-new-file-named-like-config", refused("write_file", {"path": os.path.join(copy, "packages", "garden", "vite.config.mjs"), "content": "x"}))
case("write-by-patch-text-other-file", refused("patch", {"mode": "patch", "patch": "*** Begin Patch\n*** Update File: packages/garden/src/notes.ts\n@@\n-x\n+y\n*** End Patch"}) and refused("patch", {"mode": "patch", "patch": "*** Begin Patch\n*** Add File: packages/garden/src/new.ts\n+x\n*** End Patch"}))
case("write-patch-text-named", not refused("patch", {"mode": "patch", "patch": inside_patch}))
case("reads-take-the-whole-copy", not refused("read_file", {"path": NOTES}) and not refused("read_file", {"path": os.path.join(copy, "tsconfig.json")}) and not refused("search_files", {"pattern": "x", "path": os.path.join(copy, "packages")}))
os.environ.pop("SIPNSHIP_FENCE_NAMES")
case("no-names-no-writes", refused("write_file", {"path": WATER, "content": "y"}) and not refused("read_file", {"path": WATER}))
os.environ["SIPNSHIP_FENCE_NAMES"] = "not json"
case("unreadable-names-no-writes", refused("write_file", {"path": WATER, "content": "y"}))
os.environ["SIPNSHIP_FENCE_NAMES"] = '["packages/garden/src/water.ts"]'
# Relative paths are handed back absolute, so Hermes and the fence judge the same file.
rel = call("read_file", {"path": "packages/garden/src/water.ts"})
case("relative-made-absolute", isinstance(rel, dict) and rel.get("action") == "modify" and os.path.isabs(rel["args"]["path"]) and os.path.normcase(os.path.realpath(rel["args"]["path"])) == os.path.normcase(os.path.realpath(WATER)), rel)
srch = call("search_files", {"pattern": "water"})
case("search-without-path-gets-the-copy", isinstance(srch, dict) and os.path.normcase(os.path.realpath(srch["args"]["path"])) == os.path.normcase(os.path.realpath(copy)), srch)
pt = call("patch", {"mode": "patch", "patch": inside_patch})
case("patch-text-paths-made-absolute", isinstance(pt, dict) and "Update File: " + os.path.realpath(WATER).replace("\\", "/") in pt["args"]["patch"].replace("\\", "/") or (isinstance(pt, dict) and os.path.realpath(WATER).replace("\\", "/").lower() in pt["args"]["patch"].replace("\\", "/").lower()), pt)
ab = call("read_file", {"path": WATER})
case("absolute-stays", ab is None or ab.get("args", {}).get("path", WATER) == WATER, ab)
# Failing closed.
case("no-copy-folder", (lambda: (os.environ.__setitem__("SIPNSHIP_FENCE_COPY", os.path.join(base, "nowhere")), refused("read_file", {"path": WATER}))[1])())
os.environ["SIPNSHIP_FENCE_COPY"] = copy
fence = adapter.sibling("fence")
real = fence.check
fence.check = lambda *a, **k: (_ for _ in ()).throw(RuntimeError("could not decide"))
case("cannot-decide-is-refused", refused("read_file", {"path": WATER}))
fence.check = real
case("fence-back", not refused("read_file", {"path": WATER}))
# The round's record names the path of each write, and which of them are outside the copy.
import json
kept = os.path.join(base, "record.jsonl")
os.environ["SIPNSHIP_FENCE_RECORD"] = kept
call("write_file", {"path": WATER, "content": "y\n"})
call("write_file", {"path": secret, "content": "x"})
call("read_file", {"path": WATER})
with open(kept, encoding="utf-8") as h:
    lines = [json.loads(x) for x in h.read().splitlines() if x]
by = [x for x in lines if x.get("event") == "call"]
same = lambda a, b: os.path.normcase(os.path.realpath(a)) == os.path.normcase(os.path.realpath(b))
case("record-names-the-path-written-inside", len(by) == 3 and len(by[0]["writes"]) == 1 and same(by[0]["writes"][0], WATER) and by[0]["outside"] == [], by)
case("record-names-a-write-outside-the-copy", len(by) == 3 and by[1]["verdict"] == "refuse" and len(by[1]["outside"]) == 1 and same(by[1]["outside"][0], secret), by)
case("record-has-no-paths-for-a-read", len(by) == 3 and by[2]["writes"] == [] and by[2]["outside"] == [], by)
del os.environ["SIPNSHIP_FENCE_RECORD"]
# With no mark the plugin is as it was.
del os.environ["SIPNSHIP_FENCE_COPY"]
case("no-mark-no-fence", not refused("read_file", {"path": secret}), call("read_file", {"path": secret}))

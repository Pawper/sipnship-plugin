"""Prints one line per case for the hosted-round block: what may sit in a hosted round's sign-in file, and what a hosted provider is told.
Needs no Hermes. Maya's rooftop-garden app is the project; the key is made up."""
import copy
import importlib.util
import json
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
spec = importlib.util.spec_from_file_location("hosted", os.path.join(HERE, "..", "scripts", "drive", "hermes-hosted.py"))
hosted = importlib.util.module_from_spec(spec)
spec.loader.exec_module(hosted)

KEY = "made-up-not-a-key-4732"
ROW = {"id": "f997e0", "label": "NEBIUS_API_KEY", "auth_type": "api_key", "priority": 0, "source": "env:NEBIUS_API_KEY", "last_status": None,
       "last_status_at": None, "last_error_code": None, "last_error_reason": None, "last_error_message": None, "last_error_reset_at": None,
       "base_url": "http://127.0.0.1:1/v1", "request_count": 3, "secret_fingerprint": "sha256:ffc19481b202c283"}
FILE = {"version": 1, "providers": {}, "credential_pool": {"nebius-token-factory": [ROW]}, "updated_at": "2026-12-17T02:37:02+00:00"}
chosen = lambda n: n in ("nebius", "nebius-token-factory")


def say(name, yes, got=None):
    print(f"{name}={'ok' if yes else json.dumps(got)}")


def problems(change=None, text=None):
    data = copy.deepcopy(FILE)
    if change:
        change(data)
    return hosted.sign_in_file_problems(text if text is not None else json.dumps(data), chosen, KEY)


def row(data):
    return data["credential_pool"]["nebius-token-factory"][0]


say("the-file-hermes-writes-for-the-chosen-key-is-accepted", problems() == [], problems())
say("an-empty-pool-is-accepted", problems(lambda d: d.update(credential_pool={})) == [])
say("a-file-holding-the-key-is-refused", problems(lambda d: row(d).update(note=f"key {KEY}")) != [])
say("a-key-in-a-field-named-for-it-is-refused", problems(lambda d: row(d).update(api_key=KEY)) != [])
say("an-access-token-is-refused", problems(lambda d: row(d).update(access_token="abc")) != [])
say("a-refresh-token-is-refused", problems(lambda d: row(d).update(refresh_token="abc")) != [])
say("an-empty-token-field-is-no-secret", problems(lambda d: row(d).update(access_token=None)) == [])
say("a-saved-sign-in-of-any-provider-is-refused", problems(lambda d: d.update(providers={"nous": {"tokens": {}}})) != [])
say("a-row-for-another-provider-is-refused", problems(lambda d: d["credential_pool"].update(anthropic=[dict(ROW)])) != [])
say("something-else-in-the-file-is-refused", problems(lambda d: d.update(extra={"a": 1})) != [])
say("rows-that-are-not-rows-are-refused", problems(lambda d: d["credential_pool"].update({"nebius-token-factory": ["x"]})) != [])
say("a-file-that-cannot-be-read-is-refused", problems(text="not json") != [] and problems(text="[1]") != [])
say("a-provider-name-with-token-in-it-is-no-secret", problems(lambda d: d.update(credential_pool={"nebius-token-factory": []})) == [])
say("a-hosted-provider-is-told-no-home-or-working-folder", hosted.without_home_and_folder(["User home directory: C:\\Users\\Maya"]) == [])
rspec = importlib.util.spec_from_file_location("relative", os.path.join(HERE, "..", "hermes", "relative.py"))
relative = importlib.util.module_from_spec(rspec)
rspec.loader.exec_module(relative)
COPY = "C:/Users/Maya/AppData/Local/Temp/handoffs/hermes-61-abc"
inside = relative.relative_to_copy(json.dumps({"path": COPY + "/packages/garden/src/water.ts", "resolved_path": COPY + "/packages/garden/src/water.ts"}), COPY)
say("a-path-inside-the-copy-is-relative-to-it", json.loads(inside)["path"] == "packages/garden/src/water.ts" and "Maya" not in inside, inside)
say("the-copy-itself-is-a-dot", relative.relative_to_copy("in " + COPY + ".", COPY) == "in ..", relative.relative_to_copy("in " + COPY + ".", COPY))
back = relative.relative_to_copy(json.dumps({"path": COPY.replace("/", "\\") + "\\packages\\a.ts"}), COPY)
say("every-spelling-of-the-copy-goes", "Maya" not in back and "packages" in back, back)
say("another-folder-with-the-same-start-is-left", relative.relative_to_copy(COPY + "-other/a.ts", COPY) == COPY + "-other/a.ts", relative.relative_to_copy(COPY + "-other/a.ts", COPY))
FOLDERS = ["C:/Users/Maya", "C:/Users/Maya/AppData/Local/Temp/handoffs"]
lint = "error: cannot find module 'C:\\\\Users\\\\Maya\\\\Documents\\\\GitHub\\\\garden\\\\.scratch\\\\handoffs\\\\typescript\\\\bin\\\\tsc'"
shown = relative.hide(lint, COPY, FOLDERS)
say("a-linters-own-paths-are-hidden", "Maya" not in shown and "<folder>" in shown and "typescript" in shown, shown)
mine = "export const gardener = 'Maya'; // beds are read from C:/Users/Maya/beds"
say("the-account-name-is-never-searched-for-on-its-own", relative.hide("gardener = 'Maya'", COPY, FOLDERS) == "gardener = 'Maya'", relative.hide("gardener = 'Maya'", COPY, FOLDERS))
say("a-reply-with-no-path-is-unchanged", relative.relative_to_copy("done", COPY) == "done")


def shaped(reply):
    return json.loads(relative.shape_reply(json.dumps(reply), COPY, FOLDERS))


read = {"content": "1|export const gardener = 'Maya';\n2|// beds are read from C:/Users/Maya/beds", "total_lines": 2, "file_size": 70, "truncated": False, "is_binary": False, "not_found": False}
say("a-read-gives-the-files-text-exactly", shaped(read) == read, shaped(read))
search = {"total_count": 2, "matches": [{"path": COPY + "/packages\\garden\\src\\gardener.ts", "line": 2, "content": "// beds are read from C:/Users/Maya/beds"}],
          "complete": "Complete: 2 result rows under C:\\Users\\Maya\\AppData\\Local\\Temp\\handoffs\\x\\packages"}
got = shaped(search)
say("a-search-hides-its-paths-and-keeps-the-matched-lines", got["matches"][0]["content"] == search["matches"][0]["content"] and "Maya" not in got["matches"][0]["path"] and "Maya" not in got["complete"], got)
dense = {"total_count": 5, "matches_text": COPY + "/a.ts\n  2: // C:/Users/Maya/beds\n  3: Maya"}
say("the-path-grouped-search-text-keeps-its-rows", shaped(dense)["matches_text"] == "a.ts\n  2: // C:/Users/Maya/beds\n  3: Maya", shaped(dense))
counts = {"total_count": 1, "counts": {COPY + "/a.ts": 1}, "files": [COPY + "/a.ts"]}
say("a-count-and-a-file-list-hide-their-paths", shaped(counts) == {"total_count": 1, "counts": {"a.ts": 1}, "files": ["a.ts"]}, shaped(counts))
diff = "--- a/" + COPY + "/g.ts\n+++ b/" + COPY + "/g.ts\n@@ -1 +1 @@\n-// C:/Users/Maya/beds\n+// C:/Users/Maya/beds2\n"
patch = {"success": True, "diff": diff, "files_modified": [COPY + "/g.ts"], "lint": {"status": "error", "output": "see C:/Users/Maya/Documents/x.ts"}, "resolved_path": COPY + "/g.ts"}
got = shaped(patch)
say("a-diff-keeps-its-own-lines-and-hides-its-headers", got["diff"] == "--- a/g.ts\n+++ b/g.ts\n@@ -1 +1 @@\n-// C:/Users/Maya/beds\n+// C:/Users/Maya/beds2\n", got["diff"])
say("a-patch-reply-hides-its-paths-and-linter-output", got["files_modified"] == ["g.ts"] and got["resolved_path"] == "g.ts" and "Maya" not in json.dumps(got["lint"]) and got["success"] is True, got)
say("an-errors-words-are-hidden", "Maya" not in shaped({"error": "File not found: " + COPY + "/x.ts", "not_found": True})["error"])
for name, bad in (("a-field-not-known", {"mystery": "C:/Users/Maya/x"}), ("a-match-of-another-shape", {"matches": [{"path": "a", "line": 1, "content": "x", "extra": "C:/Users/Maya"}]}),
                  ("a-list-that-is-not-an-object", [1]), ("text-that-is-not-json", "nope")):
    try:
        relative.shape_reply(json.dumps(bad) if name != "text-that-is-not-json" else bad, COPY, FOLDERS)
        kept = False
    except relative.Unshowable:
        kept = True
    say("a-reply-of-a-shape-not-known-is-kept-back-" + name, kept)

# The hook itself, as Hermes calls it: loaded as the package it is, with a round on a hosted model set in its environment.
pspec = importlib.util.spec_from_file_location("hook_plugin", os.path.join(HERE, "..", "hermes", "__init__.py"), submodule_search_locations=[os.path.join(HERE, "..", "hermes")])
hook = importlib.util.module_from_spec(pspec)
sys.modules["hook_plugin"] = hook
pspec.loader.exec_module(hook)
os.environ.update({"SIPNSHIP_FENCE_COPY": COPY, "SIPNSHIP_HIDE": json.dumps({"folders": FOLDERS})})
os.environ.pop("SIPNSHIP_HOSTED_ROUND", None)
say("a-round-on-a-local-model-is-left-alone", hook._relative_result(tool_name="read_file", result=json.dumps(read)) is None)
os.environ["SIPNSHIP_HOSTED_ROUND"] = "1"
said = json.loads(hook._relative_result(tool_name="read_file", result=json.dumps(read)))
say("a-hosted-round-is-given-the-reply-with-the-text-exactly", said == read, said)
failures = []
os.environ["SIPNSHIP_HIDE"] = "{not json"
failures.append(hook._relative_result(tool_name="read_file", result=json.dumps(read)))
os.environ["SIPNSHIP_HIDE"] = json.dumps({"folders": FOLDERS})
failures.append(hook._relative_result(tool_name="read_file", result="not json"))
failures.append(hook._relative_result(tool_name="read_file", result=None))
del os.environ["SIPNSHIP_FENCE_COPY"]
failures.append(hook._relative_result(tool_name="read_file", result=json.dumps(read)))
say("a-failing-hide-gives-a-plain-message-and-no-folder", all(isinstance(f, str) and "kept this reply back" in f and "Maya" not in f and "gardener" not in f for f in failures), failures)
line = hosted.profile_line(object())
say("a-hosted-provider-is-told-no-folder-by-the-profile-line", "\\" not in line and "/" not in line and ":" not in line.replace("session runs", ""), line)
BLOCK = "Workspace (snapshot at session start):\n- Root: C:\\Users\\Maya\\work\\copy\n- Branch: main\n- Worktree: linked, isolated on branch main (git state shared with primary tree). Changes here do not affect the main working tree or other agents; commit and push your changes, and open a PR if appropriate.\n- Status: clean"
hosted_block = hosted.round_workspace_block(BLOCK, True)
say("a-hosted-rounds-workspace-root-is-a-dot-and-the-rest-stays", "- Root: .\n" in hosted_block and "- Branch: main" in hosted_block and "- Status: clean" in hosted_block and "Maya" not in hosted_block, hosted_block)
local_block = hosted.round_workspace_block(BLOCK, False)
say("the-sentence-about-pushing-goes-from-every-round", "push" not in hosted_block and "push" not in local_block and "PR" not in local_block and "C:\\Users\\Maya\\work\\copy" in local_block and "other agents" in local_block, local_block)
say("a-folder-left-in-a-built-prompt-is-found-in-any-spelling", hosted.folders_in_prompt("see c:/users/maya/work/copy/x and more", ["C:\\Users\\Maya\\work\\copy", "D:\\other"]) == ["C:\\Users\\Maya\\work\\copy"]
    and hosted.folders_in_prompt("see C:\\\\Users\\\\Maya\\\\work", ["C:\\Users\\Maya\\work"]) != [] and hosted.folders_in_prompt("a dot . and Root: .", ["C:\\Users\\Maya\\work\\copy", "", None]) == [], "no")
espec = importlib.util.spec_from_file_location("ends", os.path.join(HERE, "..", "scripts", "drive", "hermes-turn-end.py"))
ends = importlib.util.module_from_spec(espec)
espec.loader.exec_module(ends)
refused = {"failed": True, "error": "HTTP 429", "failure_reason": "rate_limit", "failure_resets_at": 1800000000}
kept = {}
say("a-hosted-providers-limit-is-named-with-its-time", ends.why_unfinished(kept, {"provider": "nebius", "max_turns": 40}, refused)[0] == "limit" and kept == {"limit_resets_at": 1800000000}, kept)
say("a-local-model-or-an-unsure-billing-refusal-is-an-ordinary-error", ends.why_unfinished({}, {"provider": "ollama", "max_turns": 40}, refused)[0] == "error"
    and ends.why_unfinished({}, {"provider": "nebius", "max_turns": 40}, {**refused, "failure_reason": "billing", "billing_unverified": True})[0] == "error", "no")

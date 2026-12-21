# A Hermes round names its work copy, and while it does the plugin refuses every tool but the four file tools and every path
# that is not inside the copy once links, junctions, `..`, drive letters, case, short names and \\?\ and UNC spellings are
# resolved; inside the copy never git's own file or installed packages; and a fence that cannot decide refuses.
section 'a Hermes round'"'"'s file tools stay inside its copy'
hf_m() { if command -v cygpath >/dev/null 2>&1; then cygpath -m "$1"; else printf '%s' "$1"; fi; }
hf_dir=$(mktemp -d "${TMPDIR:-/tmp}/hf-XXXXXX")
hf_py=""
for hf_p in python3 python py; do "$hf_p" -c 'pass' >/dev/null 2>&1 && { hf_py=$hf_p; break; }; done
if [ -z "$hf_py" ]; then
  echo "skipped: no Python on this machine (Hermes brings its own; the adapter runs only inside it)"
else
  eq "inside the copy the four file tools go through; outside it nothing is read, written, patched or searched however the path is spelled; links, patch texts, git's file, packages, other tools and odd arguments are refused; a fence that cannot decide refuses; with no mark the plugin is as it was" \
    "inside-read=ok inside-relative=ok inside-write=ok inside-patch=ok inside-search=ok inside-case=ok outside-read=ok outside-write=ok outside-patch=ok outside-search=ok dotdot=ok forward-slashes=ok drive-case=ok extended-spelling=ok unc-spelling=ok drive-relative=ok short-name=ok home-and-variables=ok link-made-earlier=ok link-was-made=ok git-file=ok git-folder=ok node-modules=ok patch-text-inside=ok patch-text-outside=ok patch-text-dotdot=ok patch-text-move=ok patch-text-git=ok patch-text-second-file=ok patch-text-no-header=ok patch-path-and-text=ok tool-terminal=ok tool-process=ok tool-execute_code=ok tool-delegate_task=ok tool-memory=ok tool-todo_list=ok tool-session_search=ok tool-file_issue=ok tool-tool_search=ok tool-tool_call=ok tool-browser_navigate=ok tool-mcp_x_y=ok tool-unnamed=ok unknown-argument=ok odd-values=ok odd-args=ok write-named-and-its-test=ok write-other-file=ok write-config-files=ok write-new-file-named-like-config=ok write-by-patch-text-other-file=ok write-patch-text-named=ok reads-take-the-whole-copy=ok no-names-no-writes=ok unreadable-names-no-writes=ok relative-made-absolute=ok search-without-path-gets-the-copy=ok patch-text-paths-made-absolute=ok absolute-stays=ok no-copy-folder=ok cannot-decide-is-refused=ok fence-back=ok record-names-the-path-written-inside=ok record-names-a-write-outside-the-copy=ok record-has-no-paths-for-a-read=ok no-mark-no-fence=ok" \
    "$("$hf_py" "$(hf_m "$root/tests/hermes-fence-cases.py")" "$(hf_m "$hf_dir/one")" "$(hf_m "$root/hermes/__init__.py")" 2>&1 | tr -d '\r' | tr '\n' ' ' | sed 's/ $//')"
  # On Windows Hermes loses a full read's record for a quarter to a half of all files (its open-file and path looks at the changed time
  # differ), and then refuses the write as a partial view; hermes/stable_read.py judges the file by the path alone.
  eq "a full read is kept where Hermes's two looks at a file disagree on its changed time; a file that changes during the read, a folder, a missing file, a hosted path and a Hermes not shaped as expected are not kept; it goes on once" \
    "agree-is-kept=ok fix-is-put-on=ok agree-still-kept-with-the-fix=ok disagree-is-lost-without-the-fix=ok disagree-is-kept-with-the-fix=ok the-name-the-read-tool-imported-is-fixed-too=ok the-fix-goes-on-once=ok a-second-time-changes-nothing=ok changed-file-is-another-version=ok version-holds-the-hash-of-the-bytes=ok a-file-that-changes-during-the-read-is-not-known=ok a-folder-is-not-known=ok a-missing-file-is-not-known=ok a-hosted-path-is-not-looked-at=ok a-changed-shape-is-left-alone=ok" \
    "$("$hf_py" "$(hf_m "$root/tests/hermes-stable-read-cases.py")" "$(hf_m "$hf_dir/read")" "$(hf_m "$root/hermes/stable_read.py")" 2>&1 | tr -d '\r' | tr '\n' ' ' | sed 's/ $//')"
fi

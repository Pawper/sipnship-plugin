# The file_issue tool (hermes/file_issue.py) files through the project's own issue script.
section 'a Hermes agent files an issue in the builder own words'
hf_m() { if command -v cygpath >/dev/null 2>&1; then cygpath -m "$1"; else printf '%s' "$1"; fi; }
hf_dir=$(mktemp -d "${TMPDIR:-/tmp}/hf-XXXXXX"); mkdir -p "$hf_dir/p"
hf_py=""
for hf_p in python3 python py; do "$hf_p" -c 'pass' >/dev/null 2>&1 && { hf_py=$hf_p; break; }; done
if [ -z "$hf_py" ]; then
  echo "skipped: no Python on this machine (Hermes brings its own; the adapter runs only inside it)"
else
  eq "the tool is registered, files the person's words as a ready issue through the project's issue script as the agent named Hermes, and says why when it cannot" \
    "registered=ok filed=ok script=ok words=ok empty=ok lost=ok" \
    "$("$hf_py" "$(hf_m "$root/tests/hermes-file-issue-cases.py")" "$(hf_m "$hf_dir/p")" 2>&1 | tr -d '\r' | tr '\n' ' ' | sed 's/ $//')"
fi

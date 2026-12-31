section 'main is checked once a landing, and a replaced run is not read as red (queue)'
po_dir7=$(mktemp -d); mkdir -p "$po_dir7/.github/workflows" "$po_dir7/bin" "$po_dir7/q"
printf 'on:\n  push:\n    branches: [main]\n  workflow_dispatch:\n' > "$po_dir7/.github/workflows/ci.yml"
# po_run RUNS CMD...: CMD in a project whose push to main starts its check; RUNS is how many runs main's head has.
po_run() ( po_n=$1; shift; cd "$po_dir7"; . "$root/templates/scripts/ci/queue/state.sh"; . "$root/templates/scripts/ci/queue/main-run.sh"; log_file=/dev/null; base=main; flaky_dir="$po_dir7/q"; QUEUE_OWN_TOKEN=no; QUEUE_MERGE_TOKEN=app; QUEUE_PUSH_RUN_SECONDS=0
  gh() { case "$*" in *git/ref/heads/main*) echo abc123 ;; *"runs?head_sha=abc123"*) echo "$po_n" ;; esac; }
  gh_write() { case "$*" in *dispatches*) echo started >> "$po_dir7/started" ;; esac; }; "$@" )
po_starts() { grep -c . "$po_dir7/started" 2>/dev/null || true; }
: > "$po_dir7/started"
po_run 1 ci_dispatch main >/dev/null; : > "$po_dir7/q/serial-landed"; po_run 1 main_gate_now >/dev/null
eq "when the push started main's run, the queue starts none" "0" "$(po_starts)"
: > "$po_dir7/q/serial-landed"; po_run 1 main_gate_now >/dev/null
eq "nor at the end of a landing on its checks alone" "0" "$(po_starts)"
po_run 0 ci_dispatch main >/dev/null
eq "when the push started none, the queue starts it" "1" "$(po_starts)"
# The report: run 501 was cancelled, and run 502 of the same commit took its place.
cat > "$po_dir7/bin/gh" <<'GH'
#!/bin/sh
case "$*" in
  *"-f title="*) echo filed >> "$PO7/filed" ;;
  *"per_page=20"*'!= "cancelled"'*) echo 502 ;;
esac
exit 0
GH
chmod +x "$po_dir7/bin/gh"
po_report() { : > "$po_dir7/filed"; PO7="$po_dir7" PATH="$po_dir7/bin:$PATH" GITHUB_REF=refs/heads/main GH_REPO=maya/rooftop sh "$root/templates/scripts/ci/report-red.sh" result success success cancelled "$1" abc123 2>&1; }
eq "a run replaced by a newer one on the same commit opens no red-main issue" "yes 0" "$(po_report 501 | grep -q 'was replaced' && echo yes) $(grep -c . "$po_dir7/filed" || true)"
eq "a cancelled run that nothing replaced is still reported" "no" "$(po_report 503 | grep -q 'was replaced' && echo yes || echo no)"
rm -rf "$po_dir7"

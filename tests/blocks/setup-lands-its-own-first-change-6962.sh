section 'setup lands its own first change (#6962)'
# Maya's rooftop-garden app has its setup change open and no queue on main yet. The gh stand-in answers from files and
# logs a merge, so nothing on GitHub is touched.
lf_d=$(mktemp -d)
mkdir -p "$lf_d/bin"
cat > "$lf_d/bin/gh" <<'LFGH'
#!/bin/sh
case "$*" in
  *"-X PUT"*merge*) echo merged >> "$LF_DIR/did" ;;
  *pulls/7\ --jq*) printf '%b\n' "$(cat "$LF_DIR/pull")" ;;
  *contents/scripts/ci/merge-queue.sh*) if [ -f "$LF_DIR/queue" ]; then echo scripts/ci/merge-queue.sh; else echo 'gh: Not Found (HTTP 404)'; exit 1; fi ;;
  *check-runs*) printf '%b' "$(cat "$LF_DIR/checks")" ;;
  *actions/runners*) cat "$LF_DIR/machines" ;;
esac
LFGH
chmod +x "$lf_d/bin/gh"
lf_run() { : > "$lf_d/did"; lf_rc=0; lf_out=$(LF_DIR="$lf_d" PATH="$lf_d/bin:$PATH" sh "$root/scripts/setup/land-first.sh" 7 --runners "$1" 2>&1) || lf_rc=$?; printf '%s %s' "$lf_rc" "$(grep -c merged "$lf_d/did")"; }
printf 'open\\tfalse\\tmain\\tabc123\\ttrue\\tfalse' > "$lf_d/pull"
echo 3 > "$lf_d/machines"
printf 'completed\\tsuccess\\tchecks\\ncompleted\\tskipped\\tapp' > "$lf_d/checks"
eq "green checks and no queue on main yet: setup merges it" "0 1" "$(lf_run 3)"
printf 'completed\\tfailure\\tchecks' > "$lf_d/checks"
eq "a failed check is never merged" "1 0" "$(lf_run 3)"
printf 'in_progress\\t-\\tchecks' > "$lf_d/checks"
eq "running checks are waited for" "3 0" "$(lf_run 3)"
printf 'queued\\t-\\tclassify' > "$lf_d/checks"
eq "queued checks are waited for while a machine can run them" "3 0" "$(lf_run 3)"
eq "and in a project that builds on GitHub's machines" "3 0" "$(lf_run 0)"
echo 0 > "$lf_d/machines"
eq "before the project has a build machine, checks waiting for one do not keep it out" "0 1" "$(lf_run 3)"
: > "$lf_d/checks"
eq "no check started yet is waited for" "3 0" "$(lf_run 3)"
printf 'completed\\tsuccess\\tchecks' > "$lf_d/checks"
: > "$lf_d/queue"
eq "once main has the queue it refuses, so it is never a way past it" "1 0" "$(lf_run 3)"
rm -rf "$lf_d"
unset lf_d lf_rc lf_out
unset -f lf_run

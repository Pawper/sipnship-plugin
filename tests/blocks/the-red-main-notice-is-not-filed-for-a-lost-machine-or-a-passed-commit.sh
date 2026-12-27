section 'the red main notice is not filed for a lost machine or a passed commit'
. "$root/templates/scripts/ci/red-lib.sh"
lm_lost='The self-hosted runner lost communication with the server. Verify the machine is running.'
eq "a job whose only error is the lost machine is a lost job" "yes" "$(lost_job "$lm_lost")"
eq "a stopped runner's exit code is still the machine's" "yes" "$(lost_job "$(printf 'The runner has received a shutdown signal.\nProcess completed with exit code 143.')")"
eq "a lost job that also named a failed test is not only lost" "no" "$(lost_job "$(printf '%s\nFAIL  the watering test' "$lm_lost")")"
eq "a plain exit code is not a lost machine" "no" "$(lost_job 'Process completed with exit code 1.')"
eq "nothing read is not a lost machine" "no" "$(lost_job '')"

# The report, end to end, over a stand-in gh. RM_HEAD is main's newest commit, RM_LOST the runs whose failed
# job lost its machine, RM_FAILED_<sha> the failed runs of a commit, RM_PASSED the commit with a passing run.
lm_stub=$(mktemp -d); mkdir -p "$lm_stub/bin"
cat > "$lm_stub/bin/gh" <<'LMGH'
#!/bin/sh
case "$*" in
  *"-f title="*) echo filed >> "$LM_DIR/said" ;;
  *"ci.yml/dispatches"*) echo again >> "$LM_DIR/said" ;;
  *"commits/main "*) echo "$RM_HEAD" ;;
  *"head_sha=aaaa1111&per_page=20"*'"failure"'*) printf '%s\n' $RM_FAILED_aaaa1111 ;;
  *"head_sha=bbbb2222&per_page=20"*'"failure"'*) printf '%s\n' $RM_FAILED_bbbb2222 ;;
  *"&per_page=20"*'"completed"'*) printf '%s\n' $RM_RUNNING ;;
  *"head_sha=$RM_PASSED&per_page=10"*) echo 77 ;;
  *"actions/runs/77/jobs"*) echo 3 ;;
  *"/jobs?per_page=100 --paginate"*) lm_a=$*; lm_a=${lm_a#*actions/runs/}; echo "9${lm_a%%/*}" ;;
  *"check-runs/9"*)
    lm_a=$*; lm_a=${lm_a#*check-runs/9}; lm_a=${lm_a%%/*}
    case " $RM_LOST " in *" $lm_a "*) echo "The self-hosted runner lost communication with the server." ;; *) echo "FAIL  the watering test" ;; esac ;;
  *) : ;;
esac
exit 0
LMGH
chmod +x "$lm_stub/bin/gh"
# lm_run: report run 501 of commit aaaa1111; prints what was done on GitHub.
lm_run() {
  : > "$lm_stub/said"
  lm_out=$(LM_DIR="$lm_stub" PATH="$lm_stub/bin:$PATH" GITHUB_REF=refs/heads/main GH_REPO=maya/rooftop sh "$root/templates/scripts/ci/report-red.sh" result success success failure 501 aaaa1111 2>&1)
  tr '\n' ' ' < "$lm_stub/said" | sed 's/ $//'
}
export RM_HEAD=aaaa1111 RM_LOST=501 RM_PASSED=none RM_RUNNING= RM_FAILED_aaaa1111= RM_FAILED_bbbb2222=
eq "a run that only lost a machine does not call main red, and is checked again" "again" "$(lm_run)"
lm_run >/dev/null; lm_out=$(LM_DIR="$lm_stub" PATH="$lm_stub/bin:$PATH" GITHUB_REF=refs/heads/main GH_REPO=maya/rooftop sh "$root/templates/scripts/ci/report-red.sh" result success success failure 501 aaaa1111 2>&1)
eq "and it says so" "yes" "$(printf '%s' "$lm_out" | grep -q 'No test failed, so main is not called red' && echo yes)"
RM_LOST='501 500'; RM_FAILED_aaaa1111=500
eq "a machine lost twice for one commit is not checked a third time" "" "$(lm_run)"
RM_LOST=; RM_FAILED_aaaa1111=
eq "a failed test on main's newest commit is filed" "filed" "$(lm_run)"
RM_HEAD=bbbb2222
eq "a commit main has moved past files nothing, and the newer one is checked" "again" "$(lm_run)"
RM_RUNNING=600
eq "a newer commit already being checked is left to its own run" "" "$(lm_run)"
RM_RUNNING=; RM_PASSED=bbbb2222
eq "a newer commit that passed files nothing and asks for nothing" "" "$(lm_run)"
RM_PASSED=none; RM_FAILED_bbbb2222=600
eq "when the newer commit is red too, the notice is filed" "filed" "$(lm_run)"
RM_LOST=600
eq "a newer commit that only lost a machine is not red" "again" "$(lm_run)"
unset RM_HEAD RM_LOST RM_PASSED RM_RUNNING RM_FAILED_aaaa1111 RM_FAILED_bbbb2222
rm -rf "$lm_stub"
# Main's state and the deploy hold (gate.sh): a run that only lost a machine is no result (#6324). Run 601 of
# commit bbbb2222 failed, run 600 of aaaa1111 passed; LG_SAID is what 601's failed job said, LG_RAN whether its
# tests ran.
lg_stub=$(mktemp -d); mkdir -p "$lg_stub/bin"
cat > "$lg_stub/bin/gh" <<'LGGH'
#!/bin/sh
case "$*" in
  *"status=completed&per_page=100&page=1 "*) printf '601\tbbbb2222\tfailure\t2026-10-30T22:00:00Z\tmain\n600\taaaa1111\tsuccess\t2026-10-30T20:00:00Z\tmain\n' ;;
  *"/jobs?per_page=100 --paginate"*) echo 9601 ;;
  *"actions/runs/601/jobs"*) echo "$LG_RAN" ;;
  *"actions/runs/600/jobs"*) echo yes ;;
  *"check-runs/9601/annotations"*) [ -n "$LG_SAID" ] || exit 1; echo "$LG_SAID" ;;
  *"commits/main "*) printf 'bbbb2222\t2026-10-30T19:00:00Z\n' ;;
  *) : ;;
esac
exit 0
LGGH
chmod +x "$lg_stub/bin/gh"
lg_gate() { PATH="$lg_stub/bin:$PATH" GATE_RUNS_FILE= sh "$root/templates/scripts/ci/gate.sh" "$@" | cut -f1,2 | tr '\t' ' '; }
export LG_SAID="$lm_lost" LG_RAN=yes
eq "main stays as the last run that judged it left it, not red for a lost machine" "aaaa1111 success" "$(lg_gate last)"
eq "a commit whose only run lost its machine is checked again" "run" "$(lg_gate decide schedule)"
LG_RAN=no
eq "a lost machine before the tests started is not red either" "aaaa1111 success|0" "$(lg_gate last)|$(lg_gate early-red-count)"
LG_RAN=yes; LG_SAID='FAIL  the watering test'
eq "a failed test still reads red" "bbbb2222 failure" "$(lg_gate last)"
LG_SAID=
eq "a run whose reason cannot be read still reads red" "bbbb2222 failure" "$(lg_gate last)"
unset LG_SAID LG_RAN
rm -rf "$lg_stub"
eq "the gate job may read why a job failed, here and in the template" "1 1" "$(for lg_f in "$root/templates/.github/workflows/ci.yml" "$root/../.github/workflows/ci.yml"; do awk '$0 ~ /^  gate:/ {f=1; next} /^  [a-z-]*:/ {f=0} f && /checks: read/' "$lg_f" | grep -c .; done | tr '\n' ' ' | sed 's/ $//')"
eq "the report job may read why a job failed, here and in the template" "1 1" "$(for lm_f in "$root/templates/.github/workflows/ci.yml" "$root/../.github/workflows/ci.yml"; do awk '$0 ~ /^  report-red:/ {f=1; next} /^  [a-z-]*:/ {f=0} f && /checks: read/' "$lm_f" | grep -c .; done | tr '\n' ' ' | sed 's/ $//')"
block_end

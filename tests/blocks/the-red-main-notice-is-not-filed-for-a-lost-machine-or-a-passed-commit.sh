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
eq "the report job may read why a job failed, here and in the template" "1 1" "$(for lm_f in "$root/templates/.github/workflows/ci.yml" "$root/../.github/workflows/ci.yml"; do awk '$0 ~ /^  report-red:/ {f=1; next} /^  [a-z-]*:/ {f=0} f && /checks: read/' "$lm_f" | grep -c .; done | tr '\n' ' ' | sed 's/ $//')"
block_end

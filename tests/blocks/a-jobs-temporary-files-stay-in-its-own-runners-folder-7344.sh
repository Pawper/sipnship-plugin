section 'a job'"'"'s temporary files stay in its own runner'"'"'s folder (#7344)'
. "$root/scripts/sync/sync-job-tmp.sh"
# Maya's rooftop-garden app on one computer with two runners. "shared" stands in for the one /tmp a Windows account
# has, which is the first runner's temporary folder: that runner empties it as its own jobs start and end.
jt_root=$(mktemp -d); mkdir -p "$jt_root/first" "$jt_root/second"
jt_env="$root/templates/scripts/ci/job-tmp.sh"
printf 'f=$(mktemp); echo beds > "$f"; printf "%%s\\n" "$f"; sh -c '"'"'mktemp'"'"'\n' > "$jt_root/step.sh"
# jt_step RUNNER_TEMP TMPDIR: one bash step of a job on the second runner, as the workflow starts it.
jt_step() { env RUNNER_TEMP="$1" TMPDIR="$2" BASH_ENV="$jt_env" bash --noprofile --norc -eo pipefail "$jt_root/step.sh"; }
jt_made=$(jt_step "$jt_root/second" /tmp)
rm -rf "$jt_root/first"
jt_in=0; for jt_f in $jt_made; do [ ! -f "$jt_f" ] || case "$(cd "$(dirname "$jt_f")" && pwd)" in "$(cd "$jt_root/second" && pwd)") jt_in=$((jt_in + 1)) ;; esac; done
eq "the step's own files, and a script's it starts, are in its runner's folder and outlive the other runner's clean" "2" "$jt_in"
eq "with no TMPDIR set at all, the same" "$(cd "$jt_root/second" && pwd)" "$(env -u TMPDIR RUNNER_TEMP="$jt_root/second" BASH_ENV="$jt_env" bash --noprofile --norc -c 'cd "$TMPDIR" && pwd')"
eq "a folder a job chose for itself is kept" "/var/beds" "$(env RUNNER_TEMP="$jt_root/second" TMPDIR=/var/beds BASH_ENV="$jt_env" bash --noprofile --norc -c 'echo "$TMPDIR"')"
eq "outside a runner nothing changes, and nothing is said" "/tmp" "$(env -u RUNNER_TEMP TMPDIR=/tmp BASH_ENV="$jt_env" bash --noprofile --norc -c 'echo "$TMPDIR"' 2>&1)"

# Set once where jobs start: every workflow the plugin ships for the project's own runners names it.
jt_without=""
for jt_w in ci audit deploy line-lease rules-sync board-sync state-label queue-wake mock-pictures live place place-rescue runner-check; do
  grep -q '^  BASH_ENV: scripts/ci/job-tmp.sh' "$root/templates/.github/workflows/$jt_w.yml" || jt_without="$jt_without $jt_w"
done
eq "every shipped workflow on the project's runners sets it" "" "$jt_without"
eq "and the file it names is one the plugin keeps current" "1" "$(grep -c '^scripts/ci/job-tmp.sh' "$root/templates/OWNED.txt")"

# A project set up earlier: its ci.yml is its own, so the sync adds the one line and keeps the rest.
jt_old=$(printf 'name: CI\non: push\njobs:\n  checks:\n    runs-on: self-hosted')
eq "a ci.yml with no env block gets one before its jobs" "env: BASH_ENV: jobs:" "$(job_tmp_env "$jt_old" | grep -oE '^env:|BASH_ENV:|^jobs:' | tr '\n' ' ' | sed 's/ $//')"
jt_had=$(printf 'name: CI\nenv:\n  GARDEN: roof\njobs:\n  checks:\n    runs-on: self-hosted')
eq "one with an env block keeps what it had" "1 1 1" "$(job_tmp_env "$jt_had" | grep -c '^env:') $(job_tmp_env "$jt_had" | grep -c 'GARDEN: roof') $(job_tmp_env "$jt_had" | grep -c '^  BASH_ENV: scripts/ci/job-tmp.sh')"
eq "a second sync adds nothing" "$(job_tmp_env "$jt_had")" "$(job_tmp_env "$(job_tmp_env "$jt_had")")"
mkdir -p "$jt_root/proj/.github/workflows"; printf '%s\n' "$jt_old" > "$jt_root/proj/.github/workflows/ci.yml"
eq "the sync writes it and lists the file among those it wrote" "yes .github/workflows/ci.yml 1" "$(cd "$jt_root/proj" && only="" && written="" && { job_tmp_needed; job_tmp_apply; echo $written; grep -c BASH_ENV .github/workflows/ci.yml; } | tr '\n' ' ' | sed 's/ $//')"
unset -f jt_step

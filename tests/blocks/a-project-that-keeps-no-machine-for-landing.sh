section 'a project that keeps no machine for landing'
# A person sets the variable that switches the kept machines to "never": the queue reads it and never changes it,
# whoever can write the setting. Maya's rooftop-garden app has three build machines and a sign-off place; the
# queue's real runner_labels_keep runs under set -e in a checkout of its own, with stand-ins for gh that record each
# call. A project that never set the value (empty, "on" or "off") is shown to behave as before.
. "$root/templates/scripts/ci/batch-lib.sh"
nk_ci="$root/templates/scripts/ci"
nk_words="none kept for landing, because this project asked for none: every check and deploy takes any free machine."

# The rule: only the project's own word says none; every other value is what it was.
eq "never, in any case and with a line end, is the project's word that none is kept" "yes yes yes yes" \
  "$(for v in never Never ' NEVER' "$(printf 'never\r')"; do keep_none "$v" && printf 'yes ' || printf 'no '; done | sed 's/ $//')"
eq "on, off, empty and other words are not" "no no no no no" \
  "$(for v in on off '' nevermore no; do keep_none "$v" && printf 'yes ' || printf 'no '; done | sed 's/ $//')"
eq "the queue never writes over never, whether or not it can manage the machines" "|" "$(keep_runner_var yes never)|$(keep_runner_var no never)"
eq "and writes as before for every other value: on when it can manage them, off when it cannot" "on on |off off " \
  "$(keep_runner_var yes '') $(keep_runner_var yes off) $(keep_runner_var yes on)|$(keep_runner_var no '') $(keep_runner_var no on) $(keep_runner_var no off)"
nk_bare=$(printf '11\tgarden-1\tonline\tself-hosted,windows,pr\n12\tgarden-2\tonline\tself-hosted,windows,pr')
eq "the nightly look reports no missing kept machine for a project that asked for none, read from the variable it hands on" "||" \
  "$(runner_label_problem "$nk_bare" never)|$(KEEP_RUNNER=never runner_label_problem "$nk_bare")|$(KEEP_RUNNER=Never runner_label_problem "$nk_bare")$(runner_label_problem "$nk_bare" Never)"
eq "and reports it as before when the value is empty, on or off" "1 1 1 1" \
  "$(runner_label_problem "$nk_bare" '' | grep -c '^No runner is kept') $(runner_label_problem "$nk_bare" on | grep -c '^No runner is kept') $(runner_label_problem "$nk_bare" off | grep -c '^No runner is kept') $(KEEP_RUNNER='' runner_label_problem "$nk_bare" | grep -c '^No runner is kept')"

# The queue's real function. nk_case VALUE [unreadable|varfail] [twice]: a fresh checkout whose last round published
# three kept machines; the variable holds VALUE ("-" leaves it unset, so its read says Not Found); "unreadable" makes
# the runner list fail to read, "varfail" every read of the variable fail with a server error;
# "twice" runs two rounds of one drain. Prints the calls made and "exit N". The checkout is nk_dir, made fresh by
# nk_fresh before each case, since a case runs in a subshell of its own.
nk_fresh() { nk_dir=$(mktemp -d); }
nk_case() {
  mkdir -p "$nk_dir/.github/workflows" "$nk_dir/q" "$nk_dir/state"
  cat > "$nk_dir/.github/workflows/ci.yml" <<'NKCI'
jobs:
  checks:
    runs-on: ${{ fromJSON(github.event_name == 'pull_request' && vars.CI_KEEP_RUNNER == 'on' && '["self-hosted","windows","pr"]' || '["self-hosted","windows"]') }}
  ci-passed:
    name: CI passed
    runs-on: ${{ fromJSON(vars.CI_SIGNOFF_RUNNER == 'on' && '["signoff"]' || '["self-hosted","windows"]') }}
NKCI
  cat > "$nk_dir/stubs.sh" <<'NKSTUB'
say() { printf 'say %s\n' "$1" >> ./calls; }
set_repo_var() { printf 'set %s %s\n' "$1" "$2" >> ./calls; }
gh_write() {
  printf 'gh_write %s\n' "$*" >> ./calls
  case "$*" in
    *variables/CI_KEEP_RUNNER*) # as gh answers: the body on stdout, the status on stderr, failing when not read
      if [ -f ./varfail ]; then case "$(cat ./varfail)" in refused) echo '{"message":"Resource not accessible by integration","status":"403"}'; echo 'gh: Resource not accessible by integration (HTTP 403)' >&2 ;; timeout) echo 'gh: Get "https://api.github.com": context deadline exceeded' >&2 ;; *) echo '{"message":"Server Error","status":"502"}'; echo 'gh: Server Error (HTTP 502)' >&2 ;; esac; return 1; fi
      if [ ! -f ./var ]; then echo '{"message":"Not Found","status":"404"}'; echo 'gh: Not Found (HTTP 404)' >&2; return 1; fi
      cat ./var ;;
    *variables/CI_SIGNOFF_RUNNER*) return 1 ;;
    *actions/runners\?*) [ ! -f ./unreadable ] || return 1; cat ./runners.tsv ;;
    *) : ;;
  esac
}
gh() { printf 'gh %s\n' "$*" >> ./calls; case "$*" in *actions/runners*) cat ./runners.tsv ;; *) : ;; esac; }
NKSTUB
  printf '11\tgarden-1\tonline\tself-hosted,windows,kept\tfalse\n12\tgarden-2\tonline\tself-hosted,windows,pr,kept\tfalse\n13\tgarden-3\tonline\tself-hosted,windows,pr\ttrue\n19\tgarden-signoff\tonline\tsignoff\tfalse\n' > "$nk_dir/runners.tsv"
  [ "$1" = - ] || printf '%s\n' "$1" > "$nk_dir/var"
  [ "${2:-}" != unreadable ] || : > "$nk_dir/unreadable"
  [ -z "${2:-}" ] || [ "${2:-}" = unreadable ] || printf "%s\n" "$2" > "$nk_dir/varfail"
  printf '3 machines kept for landing\n' > "$nk_dir/q/runner-kept"
  printf 'garden-1\t1000\tKept for landing\n' > "$nk_dir/q/kept.machines"
  printf '11\tgarden-1\t1000\n' > "$nk_dir/state/kept-idle"
  : > "$nk_dir/calls"
  nk_go=runner_labels_keep; [ "${3:-}" != twice ] || nk_go="runner_labels_keep; runner_labels_keep"
  (cd "$nk_dir" && HOME="$nk_dir/state" SIPNSHIP_QUEUE_STATE="$nk_dir/state" SIGNOFF_SEEN_FILE="$nk_dir/seen" sh -ec "tab=\$(printf '\t'); flaky_dir='$nk_dir/q'; log_file='$nk_dir/q/log'; gh_err=/dev/null; here='$nk_ci'; . '$nk_ci/batch-lib.sh'; . ./stubs.sh; . '$nk_ci/queue/runs.sh'; $nk_go" >/dev/null 2>&1; echo "exit $?" >> "$nk_dir/calls")
  cat "$nk_dir/calls"
}
nk_count() { printf '%s\n' "$1" | grep -c -- "$2" || true; }

nk_fresh; nk_out=$(nk_case never)
eq "never, with a sign-in able to write: no write to the variable, no label call, and the round ends well" "0|0|exit 0" \
  "$(nk_count "$nk_out" '^set CI_KEEP_RUNNER')|$(nk_count "$nk_out" '/labels')|$(printf '%s\n' "$nk_out" | tail -n 1)"
eq "what is published says none is kept: no kept line for the Queue, no kept machine for the Machines list, no note" "0 0 0 0" \
  "$(wc -c < "$nk_dir/q/runner-kept" | tr -d ' ') $(wc -c < "$nk_dir/q/kept.machines" | tr -d ' ') $(wc -c < "$nk_dir/q/runner-labels" | tr -d ' ') $(wc -c < "$nk_dir/state/kept-idle" | tr -d ' ')"
eq "nothing is lent: the queue never reads what waits to weigh a loan" "0|0" "$(nk_count "$nk_out" 'pulls?state=open')|$(nk_count "$nk_out" 'ci.yml/runs?status')"  # the one read left is the look for waiting jobs no machine can take (#4139), which has event=pull_request first
eq "its one line says in plain words that none is kept because the project asked for none" "1" "$(nk_count "$nk_out" "^say runners: $nk_words\$")"
eq "the sign-off place is handled first, exactly as before" "1" "$(nk_count "$nk_out" '^set CI_SIGNOFF_RUNNER on$')"
nk_fresh; nk_out=$(nk_case never "" twice)
eq "two rounds of one drain say it once and write nothing" "1|0|0" "$(nk_count "$nk_out" "^say runners: none kept")|$(nk_count "$nk_out" '^set CI_KEEP_RUNNER')|$(nk_count "$nk_out" '/labels')"
nk_fresh; nk_out=$(nk_case never unreadable)
eq "a sign-in that cannot read the machines: still no write, and no note asking for a right a project that keeps none never needs" "0|0|exit 0" \
  "$(nk_count "$nk_out" '^set CI_KEEP_RUNNER')|$(wc -c < "$nk_dir/q/runner-labels" | tr -d ' ')|$(printf '%s\n' "$nk_out" | tail -n 1)"
nk_fresh; nk_out=$(KEEP_LINE_STUCK=yes; export KEEP_LINE_STUCK; nk_case never)
eq "the ten-minute keep tick runs the same step and leaves the variable alone too" "0|0|1" "$(nk_count "$nk_out" '^set CI_KEEP_RUNNER')|$(nk_count "$nk_out" '/labels')|$(nk_count "$nk_out" "^say runners: none kept")"

# A project that never set the value: everything as before.
nk_fresh; nk_out=$(nk_case off)
eq "off with a sign-in able to write: turned on, the stray kept label taken off, one machine published as kept" "1|1|1 machine kept for landing" \
  "$(nk_count "$nk_out" '^set CI_KEEP_RUNNER on$')|$(nk_count "$nk_out" 'DELETE repos/{owner}/{repo}/actions/runners/12/labels/kept')|$(cat "$nk_dir/q/runner-kept")"
nk_fresh; nk_out=$(nk_case on)
eq "on: no write, the same label call, the same published line" "0|1|1 machine kept for landing" \
  "$(nk_count "$nk_out" '^set CI_KEEP_RUNNER')|$(nk_count "$nk_out" 'DELETE repos/{owner}/{repo}/actions/runners/12/labels/kept')|$(cat "$nk_dir/q/runner-kept")"
nk_fresh; nk_out=$(nk_case -)
eq "unset (the read says Not Found): read once, then turned on as before" "1|1|1" \
  "$(nk_count "$nk_out" 'variables/CI_KEEP_RUNNER')|$(nk_count "$nk_out" '^set CI_KEEP_RUNNER on$')|$(nk_count "$nk_out" '/labels/kept')"

# A read of the variable that fails for any other reason, twice: it may hold never, so nothing is written over it.
nk_fresh; nk_out=$(nk_case never varfail)
eq "a read that fails twice: read twice, nothing written over the value, and the round ends well" "2|0|exit 0" \
  "$(nk_count "$nk_out" 'variables/CI_KEEP_RUNNER')|$(nk_count "$nk_out" '^set CI_KEEP_RUNNER')|$(printf '%s\n' "$nk_out" | tail -n 1)"
eq "it says once, in plain words, that it could not read the setting, that none is kept for now and that the setting is left as it is" "1" \
  "$(nk_count "$nk_out" '^say runners: could not read whether this project keeps machines for landing, so none is kept for now and the setting is left as it is: every check and deploy takes any free machine\.$')"
eq "and no label moves and nothing is published as kept: the value is not known to be keep, so it is never guessed" "0|0|0 0" \
  "$(nk_count "$nk_out" '/labels')|$(nk_count "$nk_out" 'pulls?state=open')|$(wc -c < "$nk_dir/q/runner-kept" | tr -d ' ') $(wc -c < "$nk_dir/q/kept.machines" | tr -d ' ')"
# A run a workflow started is handed the setting (KEEP_RUNNER_HANDED); it is used only when the queue's own read fails (#4804).
nk_fresh; nk_out=$(export KEEP_RUNNER_HANDED=never; nk_case on refused)
eq "handed never, own read refused: nothing kept, no write, no label, and one line says the handed setting was used" "0|0|0|1|0|exit 0" \
  "$(nk_count "$nk_out" '^set CI_KEEP_RUNNER')|$(nk_count "$nk_out" '/labels')|$(nk_count "$nk_out" 'pulls?state=open')|$(nk_count "$nk_out" '^say runners: the queue could not read whether this project keeps machines for landing, so it used the setting the workflow handed it\.$')|$(nk_count "$nk_out" '^say runners: could not read')|$(printf '%s\n' "$nk_out" | tail -n 1)"
nk_fresh; nk_out=$(export KEEP_RUNNER_HANDED=on; nk_case never refused twice)
eq "handed on, own read refused: the machines are kept as the project asked, the handed line said once, no unread line" "1|0|exit 0" \
  "$(nk_count "$nk_out" '^say runners: the queue could not read')|$(nk_count "$nk_out" '^say runners: could not read')|$(printf '%s\n' "$nk_out" | tail -n 1)"
eq "and the kept machines are looked at, as for any project that keeps them" "1" "$([ "$(nk_count "$nk_out" 'pulls?state=open')" -gt 0 ] && echo 1 || echo 0)"
nk_fresh; nk_out=$(export KEEP_RUNNER_HANDED=never; nk_case on)
eq "handed never but the own read works and says on: the read wins, the handed value is never used" "0|0" \
  "$(nk_count "$nk_out" '^say runners: the queue could not read')|$(nk_count "$nk_out" '^say runners: none kept')"
nk_fresh; nk_out=$(export KEEP_RUNNER_HANDED=maybe; nk_case never refused)
eq "a handed word that is none of on, off and never is not trusted: as unread" "1|0" \
  "$(nk_count "$nk_out" '^say runners: could not read')|$(nk_count "$nk_out" '^say runners: the queue could not read')"
# Every way the setting can fail to be a word of the project's: refused for want of a right, timed out, a server error,
# an empty answer, a word nobody sets. With the setting at on, too: it is the read that is in doubt, never the value.
for nk_k in "never refused" "on refused" "on timeout" "on varfail" "never timeout"; do
  nk_fresh; nk_out=$(nk_case ${nk_k% *} "${nk_k#* }")
  eq "$nk_k: no write, no label, nothing kept, one line, the round ends well" "0|0|1|exit 0" \
    "$(nk_count "$nk_out" '^set CI_KEEP_RUNNER')|$(nk_count "$nk_out" '/labels')|$(nk_count "$nk_out" '^say runners: could not read')|$(printf '%s\n' "$nk_out" | tail -n 1)"
done
for nk_v in '' maybe yes; do
  nk_fresh; nk_out=$(nk_case "$nk_v")
  eq "the answer '$nk_v' is no word of the project's: no write, no label, nothing kept" "0|0|1" \
    "$(nk_count "$nk_out" '^set CI_KEEP_RUNNER')|$(nk_count "$nk_out" '/labels')|$(nk_count "$nk_out" '^say runners: could not read')"
done
nk_fresh; nk_out=$(nk_case never varfail twice)
eq "two rounds of one drain say it once and still write nothing" "1|0" \
  "$(nk_count "$nk_out" '^say runners: could not read')|$(nk_count "$nk_out" '^set CI_KEEP_RUNNER')"
eq "the rule writes nothing over an unread value, whether or not the queue can manage the machines" "|" \
  "$(keep_runner_var yes "$KEEP_VAR_UNREAD")|$(keep_runner_var no "$KEEP_VAR_UNREAD")"
nk_fresh; nk_out=$(nk_case on unreadable)
eq "on with a sign-in that cannot read the machines: turned off and the note left, as before" "1|1" \
  "$(nk_count "$nk_out" '^set CI_KEEP_RUNNER off$')|$(grep -c '^cannot' "$nk_dir/q/runner-labels")"

# The nightly look's own lines, from the shipped workflow: nothing for never, as before for on and off.
nk_a=$(mktemp -d); mkdir -p "$nk_a/.github/workflows" "$nk_a/scripts/ci"; cp "$nk_dir/.github/workflows/ci.yml" "$nk_a/.github/workflows/"; : > "$nk_a/scripts/ci/batch-lib.sh"
awk '/if grep -q .vars\.CI_KEEP_RUNNER. \.github\/workflows\/ci\.yml/ { f = 1 } f { print } f && /^            fi$/ { exit }' "$root/templates/.github/workflows/audit.yml" \
  | sed "s#^\( *\)\. scripts/ci/batch-lib\.sh\$#\1. '$nk_ci/batch-lib.sh'#" > "$nk_a/kept-look.sh"
printf '11\tgarden-1\tonline\tself-hosted,windows,pr\n12\tgarden-2\tonline\tself-hosted,windows,pr\n' > "$nk_a/runners.tsv"
nk_look() { (cd "$nk_a" && here="$nk_ci" KEEP_RUNNER="$1" ADMIN_TOKEN=x GH_REPO=maya/rooftop-garden sh -ec 'gh() { cat ./runners.tsv; }; build_only() { printf "%s\n" "$1"; }; runner=""; . ./kept-look.sh; printf "%s|ran" "$runner"' 2>/dev/null); }
eq "the nightly look's lines are found in the shipped workflow" "1" "$(grep -c 'runner_label_problem' "$nk_a/kept-look.sh")"
eq "the nightly look says nothing about kept machines for never, and speaks as before for on and off" "|ran|1|1" \
  "$(nk_look never)|$(nk_look on | grep -c 'No runner is kept')|$(nk_look off | grep -c 'cannot manage')"

# Nothing asks for a machine nobody carries: every runs-on that names the pr or kept label asks for it only while the
# value is exactly "on", in the shipped workflows and, where it has them, this checkout's own.
nk_wf="$root/templates/.github/workflows"; [ ! -d "$root/../.github/workflows" ] || nk_wf="$nk_wf $root/../.github/workflows"
eq "no workflow asks for the pr or kept label unless the value is exactly on" "" \
  "$(for d in $nk_wf; do grep -H 'runs-on:' "$d"/*.yml; done | grep -E '"(pr|kept)"' | grep -v "vars.CI_KEEP_RUNNER == 'on' &&")"
eq "the place step drops the pr label unless the value is exactly on" "1" "$(grep -c '\[ "\$keep" = on \] || labels=' "$nk_ci/place.sh")"
eq "the guide says how a project keeps none, and what it gives up" "1 1" \
  "$(grep -c 'sets the repository variable `CI_KEEP_RUNNER` to `never`' "$nk_ci/RUNNERS.md") $(grep -c 'may then wait behind changes' "$nk_ci/RUNNERS.md")"

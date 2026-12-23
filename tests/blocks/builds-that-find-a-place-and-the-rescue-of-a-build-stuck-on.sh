section 'builds that find a place, and the rescue of a build stuck on a machine that went offline'
. "$root/templates/scripts/ci/batch-lib.sh"
# pf_read FILE: each fixture line as a shell variable, pf_KEY, in one awk;
# repeated keys (runner, job, expect) are joined by newlines.
pf_read() {
  unset pf_case pf_places pf_job pf_keep pf_queued pf_gone pf_now pf_runners pf_runner pf_expect pf_words
  eval "$(awk -F'\t' '/^[a-z]/ { k = $1; v = $0; sub(/^[^\t]*\t/, "", v); a[k] = (k in a) ? a[k] "\n" v : v; if (!(k in o)) o[++n] = k }
    END { for (i = 1; i <= n; i++) { v = a[o[i]]; gsub(/'\''/, "'\''\\'\'''\''", v); printf "pf_%s='\''%s'\''\n", o[i], v } }' "$1")"
}
for pf in "$root"/tests/fixtures/place/*.txt; do
  pf_name=${pf##*/}; pf_name=${pf_name%.txt}
  pf_read "$pf"
  IFS='	' read -r pf_sys pf_kind pf_labels <<PF_EOF
$pf_job
PF_EOF
  if [ "${pf_runners:-}" = unknown ]; then pf_facts=unknown
  else pf_facts=$(own_facts "$pf_labels" "$pf_keep" "$pf_runner" "$pf_queued"); fi
  pf_out=$(place_job "$pf_places" "$pf_sys" "$pf_kind" "$pf_labels" "$pf_facts" "$pf_gone" "$pf_now")
  eq "place $pf_name: $pf_case" "$pf_expect" "$pf_out"
  eq "place $pf_name: the run's line" "$pf_words" "$(place_words "$pf_out")"
done
for rf in "$root"/tests/fixtures/rescue/*.txt; do
  rf_name=${rf##*/}; rf_name=${rf_name%.txt}
  pf_read "$rf"
  rf_want=$pf_expect; [ "$rf_want" = nothing ] && rf_want=""
  rf_got=""
  # As the drain does: an order with one place, or no wait limit, is never rescued.
  if [ "$(rescue_on "$pf_places")" = yes ]; then rf_got=$(rescue_runs "$pf_places" "$pf_job" "$pf_runner" "$pf_now"); fi
  eq "rescue $rf_name: $pf_case" "$rf_want" "$rf_got"
done
eq "a word of the order is read" "own,tenki,github" "$(places_get 'order=own,tenki,github wait=10' order)"
eq "an absent word is empty" "" "$(places_get 'order=own' wait)"
eq "a pull request's own job" "pr" "$(place_kind pull_request feature-x)"
eq "a batch's job" "batch" "$(place_kind pull_request batch-2026-11-02-1)"
eq "a rush head's job" "rush" "$(place_kind pull_request rush-12)"
eq "main's job" "main" "$(place_kind push '')"
eq "with no kept runner, none is counted kept" "2 2 0 0" "$(own_facts self-hosted,linux off "$(printf 'online\tfalse\tself-hosted,linux,pr\nonline\tfalse\tself-hosted,linux')" 0)"
eq "a runner without the job's labels does not count" "1 1 1 3" "$(own_facts self-hosted,windows on "$(printf 'online\tfalse\tself-hosted,linux,pr\nonline\tfalse\tself-hosted,windows')" 3)"
eq "the outputs are one JSON map each, keyed by the job" '{"checks":["self-hosted","linux","pr"],"app":"tenki-standard-small-2c-4g"}
{"checks":"own","app":"tenki"}' "$(printf 'checks\town\tself-hosted,linux,pr\napp\ttenki\ttenki-standard-small-2c-4g\n' | place_outputs)"
eq "a refusal is noted for an hour, beside another place's still inside its hour" "refused.github=1792999000 refused.tenki=1793000000" "$(rescue_skip 'refused.github=1792999000 refused.tenki=1792990000' tenki 1793000000)"
eq "an older refusal is dropped" "refused.tenki=1793000000" "$(rescue_skip 'refused.github=1792990000' tenki 1793000000)"
eq "the rescue's line for a machine that went off" "Your machine went offline while this build waited for it, so it was started again to find another place." "$(rescue_words own offline)"
eq "the rescue's line for a hosted place that left a build waiting" "Luxor.ai left this build waiting past your wait limit, so it was started again elsewhere, and Luxor.ai is passed over for an hour." "$(rescue_words tenki stuck)"
# A batch whose jobs ask for a machine label none of Maya's online machines carries is noticed.
us_runners=$(printf 'online\tfalse\tself-hosted,windows\nonline\ttrue\tself-hosted,windows,pr\noffline\tfalse\tself-hosted,windows,batch')
eq "a queued job asking for a label no online machine has is named" "self-hosted,windows,batch" "$(unserved_labels "$(printf 'checks\tqueued\tself-hosted,windows,batch\napp\tqueued\tself-hosted,windows')" "$us_runners")"
eq "a queued job an online machine can take is not named" "" "$(unserved_labels "$(printf 'checks\tqueued\tself-hosted,windows,pr')" "$us_runners")"
eq "a batch with a job already running has machines, so nothing is named" "" "$(unserved_labels "$(printf 'checks\tin_progress\tself-hosted,windows\napp\tqueued\tself-hosted,windows,batch')" "$us_runners")"
eq "a hosted job is never named" "" "$(unserved_labels "$(printf 'site\tqueued\tubuntu-latest')" "$us_runners")"
eq "a job asking for windows is served by a machine GitHub lists as Windows, so a waiting batch is not taken apart (#3742)" "" "$(unserved_labels "$(printf 'checks\tqueued\tself-hosted,windows\ntests\tqueued\tself-hosted,windows')" "$(printf 'online\ttrue\tself-hosted,Windows,X64,kept\nonline\ttrue\tself-hosted,Windows,X64,pr')")"
eq "and a label no machine has is still named, whatever its case" "self-hosted,windows,gpu" "$(unserved_labels "$(printf 'checks\tqueued\tself-hosted,windows,gpu')" "$(printf 'online\ttrue\tself-hosted,Windows,X64,kept\nonline\ttrue\tself-hosted,Windows,X64,pr')")"
eq "the line for a batch asking for a missing machine" "This batch asks for a kind of machine none of yours is (self-hosted,windows,batch), so its checks could never start. It was taken apart, and the changes in it are tried again one at a time." "$(unserved_words self-hosted,windows,batch)"
eq "taking such a batch apart is said on the Queue tab as well as in the log (#2881)" "1" "$(grep -c '^    queue_notice "${unserved_said:-' "$root/templates/scripts/ci/queue/rescue.sh")"
eq "the batch takes itself apart on that answer" "1" "$(grep -c 'bw_code" -eq 4' "$root/templates/scripts/ci/queue/rescue.sh")"
eq "the order with more than one place and a wait limit is rescued" "yes" "$(rescue_on 'order=own,tenki wait=10')"
# The drain calls the rescue every round, and the place job's scripts read the rules.
eq "the drain calls the rescue each round" "1" "$(grep -c '^    drain_rescue' "$root/templates/scripts/ci/merge-queue.sh")"
eq "the place workflow runs the place job's script" "1" "$(grep -c 'sh scripts/ci/place.sh' "$root/templates/.github/workflows/place.yml")"
eq "the rescue workflow is skipped with My machines only" "1" "$(grep -c "if: \${{ vars.SIPNSHIP_PLACE_RUNS_ON != '' }}" "$root/templates/.github/workflows/place-rescue.yml")"

# The placing workflows sign in as SipNShip first (#5709), and a called workflow never asks for the identity itself.
pw="$root/templates/.github/workflows/place.yml"; rw="$root/templates/.github/workflows/place-rescue.yml"
eq "the place workflow asks for no identity of its own, so no caller is refused" "0" "$(grep -v '^ *#' "$pw" | grep -c 'id-token: write')"
eq "and says how a caller grants it" "1" "$(grep -c '^#         id-token: write' "$pw")"
eq "it asks for a read of the machines, used for that read alone" "1 1" "$(grep -c 'queue-landing-token.sh machines' "$pw") $(grep -c 'ADMIN_TOKEN: ${{ steps.app.outputs.machines }}' "$pw")"
eq "the rescue grants itself the identity and asks for both tokens" "1 1 1" "$(grep -c '^  id-token: write' "$rw") $(grep -c 'queue-landing-token.sh machines' "$rw") $(grep -c 'queue-landing-token.sh variables' "$rw")"
# Maya's project: the machines are read with the machines token, and everything else with the run's own.
pl_dir=$(mktemp -d); mkdir -p "$pl_dir/bin"
printf '%s\n' '#!/bin/sh' 'case "$*" in *actions/runners*) w=runners ;; *) w=other ;; esac' 'echo "$w $GH_TOKEN" >> "$PL_LOG"' > "$pl_dir/bin/gh"; chmod +x "$pl_dir/bin/gh"
: > "$pl_dir/log"
( PATH="$pl_dir/bin:$PATH"; PL_LOG="$pl_dir/log" GH_TOKEN=run ADMIN_TOKEN=machines-only PLACE_JOBS='checks linux self-hosted' SIPNSHIP_PLACES='order=own,tenki' GITHUB_EVENT_NAME=push GITHUB_OUTPUT="$pl_dir/out" GITHUB_STEP_SUMMARY="$pl_dir/sum"; export PATH PL_LOG GH_TOKEN ADMIN_TOKEN PLACE_JOBS SIPNSHIP_PLACES GITHUB_EVENT_NAME GITHUB_OUTPUT GITHUB_STEP_SUMMARY; sh "$root/templates/scripts/ci/place.sh" >/dev/null 2>&1 )
eq "only the machines are read with the machines token" "other run|runners machines-only" "$(sort -u "$pl_dir/log" | paste -sd'|' -)"

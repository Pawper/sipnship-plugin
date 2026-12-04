section 'the queue on the service road (spec 006)'
po_open="$(printf '12\tAdd retries\tgreen\tgreen and waiting to merge\n13\tFix the chime\twaiting\tstill running CI\n14\tRename\tred\tred; the queue re-runs its failed jobs once, then names it here')"
po_say=$(publish_say "$po_open" "" "" "" "" "$(printf '2\t1\t0\t0')" "" draining "")
po_json=$(publish_json "$po_open" "" "3 4 909 905 906 907 909" "$(printf '252\t249\tWater the beds on a schedule\tsrc/lib/dates.ts\tconflicts with #249\tyes')" "$(printf '11\tFirst\tserial\t2026-10-22T18:00:00Z')" "$(printf '2\t1\t0\t0')" "" "$(printf 'abc1234\tgreen')" "deploy: due; none recorded" draining "" "12 13" "$po_say" 2026-10-22T19:00:00Z)
sv_waits="$(printf '1000\t-\tci / unit\t3\t3\t4\n1100\t-\tci / app\t1\t3\t2\n10\t-\told job\t1\t1\t9')"
eq "the wait lines are the jobs since the cutoff, in seconds, with why" '[{"job":"ci / unit","waitedSeconds":240,"why":"all 3 runners were busy"},{"job":"ci / app","waitedSeconds":120,"why":"1 of 3 runners were busy"}]' "$(service_waits_json "$sv_waits" 500)"
eq "no waits is an empty list" '[]' "$(service_waits_json "" 0)"
eq "the body is spec 001's state with the wait lines added" '{"version":1,"mode":"idle","waits":[]}' "$(service_body '{"version":1,"mode":"idle"}' '[]')"
eq "the body of a real state still parses, version 1" "yes" "$(service_body "$po_json" "$(service_waits_json "$sv_waits" 0)" | node -e 'let s="";process.stdin.on("data",d=>s+=d).on("end",()=>{const j=JSON.parse(s);console.log(j.version===1&&j.waits.length===3?"yes":"no")})')"
eq "204 is a send that worked" "ok" "$(service_outcome 204)"
eq "401 is not connected" "not_connected" "$(service_outcome 401)"
eq "413 is too large" "too_large" "$(service_outcome 413)"
eq "429 is dropped quietly" "rate_limited" "$(service_outcome 429)"
eq "a 5xx is unreachable" "unreachable" "$(service_outcome 503)"
eq "no answer at all is unreachable" "unreachable" "$(service_outcome 000)"
# A send that gets no answer once, then 204, is ok (fixtures/queue-stop/send-answers.txt).
ss_tmp=$(mktemp -d); printf 0 > "$ss_tmp/count"
ss_stub() { ss_n=$(( $(cat "$ss_tmp/count") + 1 )); printf '%s' "$ss_n" > "$ss_tmp/count"; sed -n "${ss_n}p" "$root/tests/fixtures/queue-stop/send-answers.txt"; }
ss_got=$(QUEUE_SEND_RETRY_PAUSE=0 service_send ss_stub)
eq "a send that fails once then answers 204 is ok" "ok" "$(service_outcome "$ss_got")"
eq "an unreachable line names the status" "1" "$(service_say unreachable 000 | grep -c '(status 000)')"
eq "the send waits ten seconds for the first answer" "1" "$(grep -c 'max-time 10' "$root/templates/scripts/ci/publish-state.sh")"
eq "failing under an hour leaves the issue alone" "no" "$(service_issue_too 1000 4599)"
eq "failing for an hour writes the issue as well" "yes" "$(service_issue_too 1000 4600)"
eq "no failure writes no issue" "no" "$(service_issue_too "" 99999)"


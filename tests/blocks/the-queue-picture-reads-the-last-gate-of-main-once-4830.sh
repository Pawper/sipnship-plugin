section 'the queue picture reads the last gate of main once, not every round (#4830)'
# A stand-in drain: the picture is sent three times in a row with main at the same head; gate.sh is a stub that counts its starts.
g4_d=$(mktemp -d); mkdir -p "$g4_d/bin" "$g4_d/ci" "$g4_d/q"
cp "$root"/templates/scripts/ci/*.sh "$g4_d/ci/" 2>/dev/null; mkdir -p "$g4_d/ci/queue"; cp "$root"/templates/scripts/ci/queue/*.sh "$g4_d/ci/queue/" 2>/dev/null
printf '#!/bin/sh\necho x >> "%s/gate.count"\n[ "$1" != last ] || printf "aaa111\\tsuccess\\t1000\\n"\n' "$g4_d" > "$g4_d/ci/gate.sh"
printf '#!/bin/sh\ncase "$*" in *commits/main*) echo abc1234 ;; esac\nexit 0\n' > "$g4_d/bin/gh"; chmod +x "$g4_d/bin/gh"
g4_run() { PATH="$g4_d/bin:$PATH" QUEUE_DIR="$g4_d/q" QUEUE_PUBLISH_STATE=on sh "$g4_d/ci/publish-state.sh" --mode draining --print >/dev/null 2>&1 || true; }
g4_run; g4_run; g4_run
eq "three pictures in a row start gate.sh once for its last answer" "1" "$(grep -c . "$g4_d/gate.count" 2>/dev/null || echo 0)"
rm -rf "$g4_d"
# The answer is kept for its age, never to the end of a clock slot: two reads a few seconds apart once straddled one.
g4_d=$(mktemp -d); mkdir -p "$g4_d/q"
printf '#!/bin/sh\necho x >> "%s/gate.count"\nprintf "aaa111\\tsuccess\\t1000\\n"\n' "$g4_d" > "$g4_d/gate.sh"
mkdir -p "$g4_d/bin"; printf '#!/bin/sh\nexit 0\n' > "$g4_d/bin/gh"; chmod +x "$g4_d/bin/gh"
g4_at() ( PATH="$g4_d/bin:$PATH"; here=$g4_d; . "$root/templates/scripts/ci/queue/gate-last.sh"; for g4_t in "$@"; do gate_last_cached "$g4_d/q" abc1234 "$g4_t" >/dev/null; done; grep -c . "$g4_d/gate.count" )
eq "the last gate is kept for two minutes from its read, then read again" "1 2" "$(g4_at 119 121 238) $(g4_at 239)"
rm -rf "$g4_d"
# One scan of main's finished runs answers the picture's three questions, and is kept until main has a newer finished run (#6016).
g6_d=$(mktemp -d); mkdir -p "$g6_d/q" "$g6_d/bin"
printf '#!/bin/sh\necho "$*" >> "%s/gh.count"\ncat "%s/newest" 2>/dev/null\n' "$g6_d" "$g6_d" > "$g6_d/bin/gh"; chmod +x "$g6_d/bin/gh"
printf '#!/bin/sh\necho "$1" >> "%s/gate.count"\n[ "$1" != runs ] || printf "aaa111\\tfailure\\t1000\\tyes\\t77\\n"\n[ "$1" = runs ] || [ ! -s "${GATE_RUNS_FILE:-}" ] || echo "from the kept scan"\n' "$g6_d" > "$g6_d/gate.sh"
g6_ask() ( PATH="$g6_d/bin:$PATH"; here=$g6_d; . "$root/templates/scripts/ci/queue/gate-last.sh"; for g6_w in last why failing; do gate_kept "$g6_d/q" "$g6_w" "$1" >/dev/null; done; printf '%s %s' "$(grep -c '^runs$' "$g6_d/gate.count")" "$(grep -c . "$g6_d/gh.count")" )
echo "501 1 2026-12-24T10:00:00Z" > "$g6_d/newest"
eq "a picture's three questions about main are one scan and one question to GitHub" "1 1" "$(g6_ask 1000)"
eq "...the next picture asks which run is newest and scans nothing" "1 2" "$(g6_ask 1100)"
echo "502 1 2026-12-24T10:05:00Z" > "$g6_d/newest"
eq "...a newer finished run of main makes a new scan, so no answer outlives the run it came from" "2 3" "$(g6_ask 1200)"
eq "...and so does ten minutes, for an older run that was run again" "3 4" "$(g6_ask 1801)"
: > "$g6_d/newest"
eq "a newest run that cannot be read hands no kept scan: gate.sh scans for itself" "" "$(PATH="$g6_d/bin:$PATH"; here=$g6_d; . "$root/templates/scripts/ci/queue/gate-last.sh"; gate_kept "$g6_d/q" why 5000)"
# gate.sh itself answers from a scan handed in, with no call.
printf 'aaa111\tfailure\t1000\tno\t77\n' > "$g6_d/scan"; : > "$g6_d/gh.count"
eq "gate.sh answers last and why from a scan handed in, calling nothing" "aaa111 failure 1000|nostart|0" "$(PATH="$g6_d/bin:$PATH" GATE_RUNS_FILE="$g6_d/scan" sh "$root/templates/scripts/ci/gate.sh" last | tr '\t' ' ')|$(PATH="$g6_d/bin:$PATH" GATE_RUNS_FILE="$g6_d/scan" sh "$root/templates/scripts/ci/gate.sh" why)|$(grep -c . "$g6_d/gh.count")"
# The batch's picture: none is sent within the wait of the last, one sent while members join is cut off, and the lap says its share.
g6_b() ( flaky_dir=$g6_d/q; say() { echo "$*" >> "$g6_d/said"; }; publish_now() { echo "${QUEUE_PUBLISH_SECONDS:-none}" >> "$g6_d/pub"; sleep "${G6_SLOW:-0}"; }
  . "$root/templates/scripts/ci/queue/gather.sh"; . "$root/templates/scripts/ci/queue/rules-place.sh" 2>/dev/null; "$@" )
: > "$g6_d/pub"
# The clock is held still, so a busy machine cannot put the second member past the wait. The first picture is sent beside the
# batch, so it is waited for before the second is asked for, and again before the count.
g6_two() { date() { echo 1000; }; batch_publish; wait; batch_publish; wait; }
eq "a member that joins within the wait between pictures sends no second one" "1" "$(QUEUE_BATCH_PUBLISH_SECONDS=2 g6_b g6_two; grep -c . "$g6_d/pub")"
: > "$g6_d/pub"
g6_stages() { batch_moment building; wait; bp_last=0; batch_moment cut; wait; batch_moment testing; }
eq "a picture while members join and the one at the cut are cut off at five minutes, beside the batch; a later change of stage never is" "300 300 none" "$(turn_now() { :; }; g6_b g6_stages; tr '\n' ' ' < "$g6_d/pub" | sed 's/ $//')"
: > "$g6_d/said"; : > "$g6_d/q/publish.pending"
g6_cut() { batch_publish; wait; }
eq "a picture cut off is said, and marked so the next look sends it" "1 yes" "$(G6_SLOW=1 QUEUE_BATCH_PICTURE_SECONDS=1 g6_b g6_cut; printf '%s %s' "$(grep -c 'was cut off after' "$g6_d/said")" "$([ -s "$g6_d/q/publish.pending" ] && echo yes || echo no)")"
# The batch never waits for its picture, and every other publish waits for the one still going (#6119).
g6_held() ( flaky_dir=$g6_d/q; say() { :; }; publish_now() { g6_w=0; while [ ! -e "$g6_d/go" ] && [ "$g6_w" -lt 600 ]; do sleep 0.1; g6_w=$((g6_w + 1)); done; : > "$g6_d/sent"; }
  . "$root/templates/scripts/ci/queue/gather.sh"; "$@" )
g6_beside() { batch_publish; [ -e "$g6_d/sent" ] || echo went-on; kill -0 "$bp_pid" && echo still-going; : > "$g6_d/go"; wait; }
eq "the batch goes on while its picture is still being sent" "went-on still-going" "$(g6_held g6_beside 2>/dev/null | tr '\n' ' ' | sed 's/ $//')"
mkdir -p "$g6_d/pn"; printf '#!/bin/sh\necho later >> "%s/order"\n' "$g6_d" > "$g6_d/pn/publish-state.sh"
eq "a later publish waits for the picture beside it, so an older one never lands on a newer one" "earlier later" "$( here=$g6_d/pn; flaky_dir=$g6_d/q; base=main; say() { :; }; . "$root/templates/scripts/ci/queue/gather.sh"; . "$root/templates/scripts/ci/queue/state.sh"; (sleep 2; echo earlier >> "$g6_d/order") & bp_pid=$!; publish_now landed; wait; tr '\n' ' ' < "$g6_d/order" | sed 's/ $//')"
eq "one still going past the wait is not waited out, and nothing is sent over it" "skipped yes" "$( here=$g6_d/pn; flaky_dir=$g6_d/q; base=main; say() { :; }; : > "$g6_d/order"; : > "$flaky_dir/publish.pending"; . "$root/templates/scripts/ci/queue/gather.sh"; . "$root/templates/scripts/ci/queue/state.sh"; rm -f "$g6_d/go"; (while [ ! -e "$g6_d/go" ]; do sleep 0.1; done) >/dev/null 2>&1 & bp_pid=$!; QUEUE_BATCH_PICTURE_WAIT=1 publish_now landed; printf '%s %s' "$([ -s "$g6_d/order" ] || echo skipped)" "$([ -s "$flaky_dir/publish.pending" ] && echo yes)"; : > "$g6_d/go"; wait )"
g6_lap() { date() { echo 1000; }; bt=1000; b_told=7; b_lap "#12: recording it in the batch"; b_lap "the next step"; }
eq "the lap line says how much of a step was the picture, and only for that step" "  timing: #12: recording it in the batch took 0s (7s of it telling SipNShip)|  timing: the next step took 0s" "$(g6_b g6_lap | tr '\n' '|' | sed 's/|$//')"
rm -rf "$g6_d"

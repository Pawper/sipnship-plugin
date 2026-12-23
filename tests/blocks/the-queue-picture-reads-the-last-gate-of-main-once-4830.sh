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
g4_at() ( here=$g4_d; . "$root/templates/scripts/ci/queue/gate-last.sh"; for g4_t in "$@"; do gate_last_cached "$g4_d/q" abc1234 "$g4_t" >/dev/null; done; grep -c . "$g4_d/gate.count" )
eq "the last gate is kept for two minutes from its read, then read again" "1 2" "$(g4_at 119 121 238) $(g4_at 239)"
rm -rf "$g4_d"

section 'the release is prepared beside the plan 5796'
rb_dir=$(mktemp -d); mkdir -p "$rb_dir/bin"; printf '#!/bin/sh\nexit 1\n' > "$rb_dir/bin/gh"; chmod +x "$rb_dir/bin/gh"
printf '#!/bin/sh\nexit 0\n' > "$rb_dir/none.sh"
# Each stand-in waits for the other's mark, for ten seconds at most: only a preparation still running when the plan
# runs can see the plan's mark. No time is measured.
cat > "$rb_dir/prepare.sh" <<'FAKE'
echo "release step: started" >&2
: > prepare.started
n=0; while [ ! -f plan.started ] && [ "$n" -lt 100 ]; do n=$((n + 1)); sleep 0.1; done
if [ -f plan.started ]; then echo "release: opened pull request #7 for 1.2.3 (issue #6)"; else echo "release: could not prepare 1.2.3 (the plan never ran beside it)"; fi
FAKE
cat > "$rb_dir/plan.sh" <<'FAKE'
: > plan.started
printf '%s\n' "${RELEASE_PREPARING:-no}" > plan.saw
echo "stop: nothing to propose"
FAKE
rb_run() { (cd "$rb_dir" && rm -f plan.started prepare.started && WAKE_FIX_OWED="$rb_dir/none.sh" WAKE_FIX_MAIN_OWED="$rb_dir/none.sh" WAKE_FIX_SIDE="$rb_dir/none.sh" WAKE_CLAIM_STALE="$rb_dir/none.sh" WAKE_SPEND="$rb_dir/none.sh" WAKE_AHEAD="$rb_dir/none.sh" WAKE_UPDATE=/dev/null WAKE_PREPARE="$rb_dir/prepare.sh" WAKE_PLAN="$rb_dir/plan.sh" WAKE_APPROVAL="$rb_dir/none.sh" WAKE_REQUESTS="$rb_dir/none.sh" PATH="$rb_dir/bin:$PATH" sh "$root/scripts/drive/wake-check.sh" 2>/dev/null); }
rb_out=$(rb_run)
eq "the preparation is still at work while the plan runs, and its line is said" "release: opened pull request #7 for 1.2.3 (issue #6)" "$(printf '%s\n' "$rb_out" | grep '^release:')"
eq "the plan is told the release is being prepared" "yes" "$(cat "$rb_dir/plan.saw")"
printf 'release: could not prepare 1.2.3 (no sign-in)\n' > "$rb_dir/.scratch/drive/release.txt"
rb_run > /dev/null
eq "after a try that could not prepare one, the plan proposes the release as before" "no" "$(cat "$rb_dir/plan.saw")"
printf 'echo "release: nothing to release"\n' > "$rb_dir/prepare.sh"
eq "nothing to release says nothing" "0" "$(rb_run | grep -c '^release:')"
printf 'sleep 30\n' > "$rb_dir/prepare.sh"
eq "a preparation that does not finish is said, and the look still ends with its line" "1 1" "$(export WAKE_PREPARE_SECONDS=1; rb_cut=$(rb_run); printf '%s %s' "$(printf '%s\n' "$rb_cut" | grep -c '^cut: preparing a release')" "$(printf '%s\n' "$rb_cut" | grep -c '^nothing:')")"

rm -rf "$rb_dir" 2>/dev/null || true

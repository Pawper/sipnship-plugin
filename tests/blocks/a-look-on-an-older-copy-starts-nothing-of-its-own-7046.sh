section 'a look on an older copy starts nothing of its own (drive, #7046)'
# Maya's rooftop-garden app: a look's copy of the plugin was replaced partway, or a newer copy had already proposed the round.
mc_dir=$(mktemp -d); mkdir -p "$mc_dir/bin" "$mc_dir/.scratch/drive"
cat > "$mc_dir/bin/gh" <<'FAKE'
#!/bin/sh
case "$*" in
  "auth status") exit 0 ;;
  *labels=drive*) printf '99\tdrive\t6\n' ;;
  "api user --jq .login") echo maya-drive ;;
  *issues/99/comments*) [ -f "$MC_DIR/comments" ] && cat "$MC_DIR/comments" ;;
esac
exit 0
FAKE
chmod +x "$mc_dir/bin/gh"
mc_v=$(sed -n 's/^ *"version": *"\([^"]*\)".*/\1/p' "$root/package.json" | head -n 1)
printf '#!/bin/sh\necho "plugin: moved from %s to 9.9.9"\n' "$mc_v" > "$mc_dir/moved.sh"
printf '#!/bin/sh\necho "plugin: moved from 0.0.1 to 9.9.9"\n' > "$mc_dir/other.sh"
printf '#!/bin/sh\nprintf "dispatch 41\\napproved by Auto Drive\\n"\n' > "$mc_dir/approval.sh"
printf '#!/bin/sh\necho "published: A look made by a newer plugin version already proposed the round on #99; this older look leaves it."\necho "1. dispatch 52"\n' > "$mc_dir/plan.sh"
mc_look() { ( cd "$mc_dir" && MC_DIR="$mc_dir" WAKE_SPEND=/dev/null WAKE_UPDATE="$1" WAKE_PREPARE=/dev/null WAKE_FIX_SIDE=/dev/null WAKE_CLAIM_STALE=/dev/null WAKE_FIX_OWED=/dev/null WAKE_FIX_MAIN_OWED=/dev/null WAKE_AHEAD=/dev/null WAKE_REQUESTS=/dev/null WAKE_PLAN="$mc_dir/plan.sh" WAKE_APPROVAL="$mc_dir/approval.sh" GITHUB_OUTPUT="$mc_dir/out" PATH="$mc_dir/bin:$PATH" sh "$root/scripts/drive/wake-check.sh" 2>/dev/null ); }
mc_said=$(mc_look "$mc_dir/moved.sh")
eq "a look whose own copy moved says the next look acts" "1" "$(printf '%s\n' "$mc_said" | grep -c "^nothing: the plugin moved from $mc_v to 9.9.9 during this look.*the next look acts")"
eq "it starts nothing and plans nothing" "0 no" "$(printf '%s\n' "$mc_said" | grep -c '^start:\|^published:') $(sed -n 's/^start=//p' "$mc_dir/out")"
mc_said=$(mc_look "$mc_dir/other.sh")
eq "a look run from another copy goes on, and a refused older plan takes no approved start back" "1 0" "$(printf '%s\n' "$mc_said" | grep -c '^start: ') $(printf '%s\n' "$mc_said" | grep -c 'no longer prints')"
# The refused publish: nothing the older plan kept is left, and the standing round's holds are the ones read.
. "$root/scripts/drive/publish-round-lib.sh"
mc_json='{"status":"proposed","units":[{"issues":[214],"areas":["beds"]}],"held":[{"issues":[230],"areas":[],"why":"Waits for the beds"}]}'
mc_row="41$(printf '\t')Proposed next round: 1 agent. <!-- sipnship-proposal $mc_json --> <!-- sipnship-plugin 999.0.0 -->"
printf 'status: proposed\nunit: 230 | areas: beds\n' > "$mc_dir/.scratch/drive/round.txt"
printf 'fix 7\tThe watering page\n' > "$mc_dir/.scratch/drive/plan-goals.txt"
printf 'hold 214\tRaised beds\tthe older plan held it\n' > "$mc_dir/.scratch/drive/plan-holds.txt"
: > "$mc_dir/body"
mc_skip=$( skip_for_newer_look "$mc_row" proposed "$mc_dir/body" 99 "$root/scripts/drive" "$mc_dir/.scratch/drive/round.txt" )
eq "the refusal says the next look acts" "1" "$(printf '%s\n' "$mc_skip" | grep -c 'the next look on the newer copy acts')"
eq "the older plan's other goals are not kept" "" "$(cat "$mc_dir/.scratch/drive/plan-goals.txt")"
eq "only the standing round's holds are kept" "hold 230$(printf '\t\t')Waits for the beds" "$(cat "$mc_dir/.scratch/drive/plan-holds.txt")"
printf '2026-12-06T23:00:00Z\tsipnship[bot]\tProposed next round: 1 agent.\\n\\n<!-- sipnship-proposal %s -->\n2026-12-06T23:03:00Z\tmaya\tall\n' "$mc_json" > "$mc_dir/comments"
mc_appr=$( cd "$mc_dir" && MC_DIR="$mc_dir" PRESS_MINUTES=999999999 WORKTREE_ACCESS_CHECK= COMMANDS_ACCESS_CHECK=off PATH="$mc_dir/bin:$PATH" sh "$root/scripts/drive/approval.sh" 2>/dev/null )
eq "asked again, the approval starts the standing round's unit and nothing of the older plan's" "214 0" "$(printf '%s\n' "$mc_appr" | sed -n 's/^dispatch \([0-9 ]*[0-9]\).*/\1/p') $(printf '%s\n' "$mc_appr" | grep -c '^fix \|newest look holds')"

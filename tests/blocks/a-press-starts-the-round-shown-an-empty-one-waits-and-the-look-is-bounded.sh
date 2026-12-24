section 'a press starts the round shown, an issue nothing was built on waits, and the look is bounded (drive, #3564, #5212, #5231, #5378)'
. "$root/tests/plan-ready-case.sh"
. "$root/scripts/drive/press-lib.sh"
. "$root/scripts/drive/look-steps-lib.sh"

# A press on Start approves the round the builder was shown, whatever the look it wakes publishes afterwards (#3564).
lk_dir=$(mktemp -d); mkdir -p "$lk_dir/bin"
cat > "$lk_dir/bin/gh" <<'FAKE'
#!/bin/sh
case "$*" in
  "auth status") exit 0 ;;
  *labels=drive*) printf '99\tdrive\t3\n' ;;
  "api user --jq .login") echo maya-drive ;;
  *issues/99/comments*) cat "$LK_DIR/comments" ;;
esac
exit 0
FAKE
chmod +x "$lk_dir/bin/gh"
lk_run() { printf '%s\n' "$@" > "$lk_dir/comments"; ( cd "$lk_dir" && LK_DIR="$lk_dir" WORKTREE_ACCESS_CHECK=off COMMANDS_ACCESS_CHECK=off PATH="$lk_dir/bin:$PATH" sh "$root/scripts/drive/approval.sh" 2>/dev/null ); }
lk_t=$(printf '\t')
lk_at=$(date -u +%Y-%m-%dT%H:%M:%SZ)
lk_prop() { printf '%s%smaya-drive%sProposal for Tuesday\\n%sstop: proposal ready for approval' "$lk_at" "$lk_t" "$lk_t" "$1"; }
lk_press=$(printf '%s%ssipnship[bot]%sQueue request: start-round by maya' "$lk_at" "$lk_t" "$lk_t")
lk_shown=$(lk_prop '1. dispatch 214: Watering schedule\n2. dispatch 223: Seed packets\n')
eq "the look the press wakes publishes the round again, and the press starts it" "dispatch 214: Watering schedule
dispatch 223: Seed packets
approved by maya, with Start this round" "$(lk_run "$lk_shown" "$lk_press" "$lk_shown")"
eq "a round that changed starts only what still stands, and says what it left out and why" "dispatch 214: Watering schedule
held: not started, because they were not in the round you pressed Start on (#230); press Start again to start them
held: left out of the round you pressed Start on (#223), which closed, were taken, are done or are no longer ready
approved by maya, with Start this round" "$(lk_run "$lk_shown" "$lk_press" "$(lk_prop '1. dispatch 214: Watering schedule\n2. dispatch 230: Frost alerts\n')")"
eq "a newer round with nothing the builder was shown starts nothing, saying why" "nothing: not started, because they were not in the round you pressed Start on (#230); press Start again to start them
nothing: left out of the round you pressed Start on (#214, #223), which closed, were taken, are done or are no longer ready" "$(lk_run "$lk_shown" "$lk_press" "$(lk_prop '1. dispatch 230: Frost alerts\n')")"
eq "an old press starts nothing" "nothing: the press on Start is more than 30 minutes old, so it starts nothing; press Start again" "$(lk_run "$lk_shown" "$(printf '2026-12-02T08:25:00Z%ssipnship[bot]%sQueue request: start-round by maya' "$lk_t" "$lk_t")")"
eq "a bundle is cut to the issues pressed for" "dispatch 214	Beds | Seeds" "$(press_filter "$(printf 'dispatch 214 230\tBeds | Seeds')" ' 214 ' | head -n 1)"

# An issue an agent built nothing on waits until it or its files change (#5212).
lk_row=$(printf 'issue\t42\tSoil sensors\tstate:ready\t2026-12-04T09:00:00Z\tSensors and pages.\t\tsrc/soil.ts\n')
lk_note='Nothing was built here: the probe readings are not stored yet\n<built-at 2026-12-04T09:00:00Z>'
eq "one round that built nothing holds the issue, in the agent's words" "hold	42	Soil sensors	An agent found nothing to build on it (it said: the probe readings are not stored yet); it is proposed again once the issue or its files change" "$(plan_case "$lk_row" '' "$lk_note")"
eq "an issue changed after the note is proposed again" "42" "$(plan_case "$(printf '%s' "$lk_row" | sed 's/2026-12-04T09:00:00Z/2026-12-05T09:00:00Z/')" '' "$lk_note" | cut -f1)"
eq "a person's note after it lifts the hold too" "42" "$(plan_case "$lk_row" '' "$(printf '%s\n%s' "$lk_note" 'The readings are stored now.')" | cut -f1)"
lk_moved() { (  # the plan's own look at main, over a small repository whose one commit changed FILE at WHEN
  lk_repo=$(mktemp -d); mkdir -p "$lk_repo/src"; : > "$lk_repo/$1"; gitb() { git "$@"; }; cd "$lk_repo" || exit
  git init -q . && git add -A && GIT_COMMITTER_DATE=$2 git -c user.name=maya -c user.email=maya@example.com commit -qm beds && git update-ref refs/remotes/origin/main HEAD
  plan_case "$lk_row" '' "$lk_note" | cut -f1 ); }
eq "a file of the issue changed on main after the note lifts it; an older change or another file does not" "42 hold hold" "$(lk_moved src/soil.ts 2026-12-05T09:00:00Z) $(lk_moved src/soil.ts 2026-12-01T09:00:00Z) $(lk_moved src/seeds.ts 2026-12-05T09:00:00Z)"

# Every step beside the plan is bounded and timed, and a stopped one is said (#5378).
eq "a step is given its own limit, what is left of the shared time, and never less than the floor" "30 20 10" "$(look_allow 30 0) $(look_allow 60 100) $(look_allow 60 500)"
eq "a limit set for every step stands for each one's own" "900 900" "$(WAKE_STEP_SECONDS=900 WAKE_PRE_SECONDS=100000 look_allow 30 0) $(WAKE_STEP_SECONDS=900 WAKE_PRE_SECONDS=100000 look_allow 60 500)"
eq "a look inside a minute says nothing of its time; a slower one names its longest steps" "|look: 95 seconds so far; the longest steps were the plan 70s, freeing ended claims 12s, the approval 9s" "$(look_slow_line "$(printf '1\tsending\n70\tthe plan')" 40)|$(look_slow_line "$(printf '1\tsending\n70\tthe plan\n9\tthe approval\n12\tfreeing ended claims')" 95)"
printf '#!/bin/sh\nsleep 30\necho late\n' > "$lk_dir/slow.sh"; printf '#!/bin/sh\n' > "$lk_dir/none.sh"
lk_cut=$(cd "$lk_dir" && WAKE_QUICK=yes WAKE_PRE_SECONDS=1 WAKE_STEP_FLOOR=1 WAKE_SPEND="$lk_dir/none.sh" WAKE_UPDATE=/dev/null WAKE_PREPARE=/dev/null WAKE_FIX_SIDE="$lk_dir/none.sh" WAKE_CLAIM_STALE="$lk_dir/slow.sh" WAKE_FIX_OWED="$lk_dir/none.sh" WAKE_FIX_MAIN_OWED="$lk_dir/none.sh" WAKE_AHEAD="$lk_dir/none.sh" PATH="$lk_dir/bin:$PATH" sh "$root/scripts/drive/wake-check.sh" 2>/dev/null)
eq "a step that does not finish is stopped and said, and the look still ends with its line" "1 nothing: no red change is waiting for an agent" "$(printf '%s\n' "$lk_cut" | grep -c '^cut: freeing ended claims did not finish') $(printf '%s\n' "$lk_cut" | tail -n 1)"

# A board of a few hundred issues on a slow GitHub still publishes every one of them inside the plan's limit (#5231).
lk_big=$(mktemp -d); mkdir -p "$lk_big/bin"
printf '#!/bin/sh\ncase "$*" in *issues/*/comments*) sleep 1 ;; esac\nexit 0\n' > "$lk_big/bin/gh"; chmod +x "$lk_big/bin/gh"  # waits-on-clock-ok: the sleep only makes GitHub slow; nothing here expects a limit to run out
awk 'BEGIN { for (i = 1; i <= 300; i++) printf "issue\t%d\tBed %d\tstate:ready\t2026-12-04T09:00:00Z\tb\tsrc/bed%d.ts\tsrc/bed%d.ts\n", 1000 + i, i, i, i }' > "$lk_big/facts.tsv"
lk_out=$(cd "$lk_big" && PATH="$lk_big/bin:$PATH" PLAN_SECONDS=150 PLAN_SOFT_SECONDS=1 PLAN_PUBLISH=no timeout 150 sh "$root/scripts/drive/plan.sh" --fast --dry-run --facts "$lk_big/facts.tsv" 2>/dev/null)
eq "300 ready issues with a slow comment read: the plan ends with its proposal and places every one" "1 0 yes" "$(printf '%s\n' "$lk_out" | grep -c '^proposal for ') $(printf '%s\n' "$lk_out" | grep -c 'did not finish') $(printf '%s\n' "$lk_out" | grep -q '^defer 298 unit' && echo yes)"

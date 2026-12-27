section 'a change behind a landing is brought up to date ahead of it'
# Anticipating a landing (specs/009, the line for runners, rule 7). Maya's rooftop-garden app: "Water schedule
# reminders" (#41) is about to land, with "Seed swap board" (#42) and "Frost warnings" (#43) behind it in line.
. "$root/scripts/drive/ahead-lib.sh"
. "$root/scripts/drive/wake-lib.sh"
ah_tab=$(printf '\t')
ah_sha=a41a41a41a41a41a41a41a41a41a41a41a41a41a
ah_rows="1000${ah_tab}Queue ahead: #41 $ah_sha before #42 #43
1100${ah_tab}Queue ahead: #41 $ah_sha before #42
1200${ah_tab}Looks good to me"
eq "each change named for a landing is read once, from the line the service writes" "41 $ah_sha 42
41 $ah_sha 43" "$(ahead_pairs "$ah_rows" 1300)"
eq "a line over an hour old is not acted on" "" "$(ahead_pairs "$ah_rows" 9000)"
eq "a landing is anticipated only while open with no failed check, on the commit named, never once merged" "yes no no no no" \
  "$(ahead_landing_ok "open${ah_tab}false${ah_tab}$ah_sha${ah_tab}true" "$ah_sha" 0) $(ahead_landing_ok "open${ah_tab}false${ah_tab}$ah_sha${ah_tab}true" "$ah_sha" 1) $(ahead_landing_ok "closed${ah_tab}true${ah_tab}$ah_sha" "$ah_sha" '') $(ahead_landing_ok "closed${ah_tab}false${ah_tab}$ah_sha" "$ah_sha" 0) $(ahead_landing_ok "open${ah_tab}false${ah_tab}newer${ah_tab}true" "$ah_sha" 0)"
eq "an open landing that conflicts with main, or is not yet known not to, is not anticipated" "no no" \
  "$(ahead_landing_ok "open${ah_tab}false${ah_tab}$ah_sha${ah_tab}false" "$ah_sha" 0) $(ahead_landing_ok "open${ah_tab}false${ah_tab}$ah_sha${ah_tab}null" "$ah_sha" 0)"
eq "an open change of this repository is brought up; a draft, a fork, a held and a paused one are not" "b42 . . . ." \
  "$(ahead_change_head "open${ah_tab}false${ah_tab}true${ah_tab}b42${ah_tab}feature") $(ahead_change_head "open${ah_tab}true${ah_tab}true${ah_tab}b42${ah_tab}").$(printf ' ')$(ahead_change_head "open${ah_tab}false${ah_tab}false${ah_tab}b42${ah_tab}"). $(ahead_change_head "open${ah_tab}false${ah_tab}true${ah_tab}b42${ah_tab}queue:hold"). $(ahead_change_head "open${ah_tab}false${ah_tab}true${ah_tab}b42${ah_tab}queue:paused")."
eq "a change an agent was already sent to for that commit is left to it" "yes no" \
  "$(ahead_asked "$(ahead_asked_comment 41 "$ah_sha")" "$ah_sha") $(ahead_asked "Fix agent asked: its tests are red" "$ah_sha")"
eq "the service's line wakes the drive" "yes" "$(wake_event_wanted issue_comment "Queue ahead: #41 $ah_sha before #42")"
# The whole look, over a stand-in gh: #42 is behind, #43 already holds the commit.
ah_dir=$(mktemp -d); mkdir -p "$ah_dir/bin"
cat > "$ah_dir/bin/gh" <<'AHGHEOF'
#!/bin/sh
[ "$1" = auth ] && exit 0
url=; for a in "$@"; do case "$a" in repos/*) url=$a ;; esac; done
case "$url" in
  *"labels=drive"*) printf '7\tdrive,drive:auto\t1\n' ;;
  *"/issues/7/comments"*) printf '%s\tQueue ahead: #41 a41a41a41a41a41a41a41a41a41a41a41a41a41a before #42 #43\n' "$(date -u +%s)" ;;
  *"/issues/39") case "$*" in *labels*) [ -z "${AH_WAIT_FAIL:-}" ] || exit 1; echo "${AH_WAIT:-state:in-progress}" ;; *) echo open ;; esac ;;
  *"/pulls/41") if [ -n "${AH_REASONS:-}" ]; then printf 'open\tfalse\ta41a41a41a41a41a41a41a41a41a41a41a41a41a\ttrue\t\tfalse\t\tfalse\t%s\n' "$(echo "$AH_REASONS" | tr ' ' '\t')"; elif [ -n "${AH_MOCK:-}" ]; then printf 'open\tfalse\ta41a41a41a41a41a41a41a41a41a41a41a41a41a\ttrue\t\tfalse\t\t%s\n' "$AH_MOCK"; elif [ -n "${AH_LABELS:-}${AH_LINE:-}${AH_LCLOSES:-}" ]; then printf 'open\tfalse\ta41a41a41a41a41a41a41a41a41a41a41a41a41a\ttrue\t%s\t%s\t%s\n' "${AH_LABELS:-}" "${AH_LINE:-false}" "${AH_LCLOSES:-}"; elif [ -n "${AH_MERGED:-}" ]; then printf 'closed\ttrue\ta41a41a41a41a41a41a41a41a41a41a41a41a41a\tnull\n'; else printf 'open\tfalse\ta41a41a41a41a41a41a41a41a41a41a41a41a41a\t%s\n' "${AH_MERGEABLE:-true}"; fi ;;
  *"/commits/"*"/status") echo 0 ;;
  *"/pulls?state=open"*) : ;;
  *"labels=ci-red"*) [ -z "${AH_RED_FAIL:-}" ] || exit 1; echo "${AH_RED:-}" ;;
  *"/pulls/4"[23]) case "$*" in *head.ref*) echo "issue-${url##*/}-change" ;; *) printf 'open\tfalse\ttrue\tb%s\t\t%s\t%s\n' "${url##*/}" "${AH_CLOSES-12}" "${AH_PART:-}" ;; esac ;;
  *"/issues/"*"/comments"*) case "$*" in *Claim*) case "$url" in *"/issues/${AH_HELD:-none}/"*) printf '1\t%s\tClaim: builder-1\t\n' "$(date +%s)" ;; *"/issues/${AH_NOTED:-none}/"*) printf '2\t%s\tTaken by a session of the builder\t\n' "$(date +%s)" ;; esac ;; esac ;;
  *"/issues/12"|*"/issues/42") echo open ;;
  *"/compare/"*"...b42"*) echo diverged ;;
  *"/compare/"*) echo ahead ;;
esac
AHGHEOF
chmod +x "$ah_dir/bin/gh"
eq "the look prints the change behind, with the agent's brief, and leaves the one already current" "bring-ahead 42: #41 is about to land; merge its head a41a41a41a41a41a41a41a41a41a41a41a41a41a into this change and push, so its checks run once. A change also owed a fix gets this one agent for both: merge first, then fix, then push. Note for the change: Fix agent asked: bringing this up to date ahead of #41 (a41a41a4), so its checks run once." \
  "$(cd "$ah_dir" && CLAIM_HOLD_OFF=1 PATH="$ah_dir/bin:$PATH" sh "$root/scripts/drive/ahead.sh")"
eq "the look names nothing behind a landing that conflicts with main" "" \
  "$(cd "$ah_dir" && AH_MERGEABLE=false PATH="$ah_dir/bin:$PATH" sh "$root/scripts/drive/ahead.sh")"
eq "the look names nothing behind a landing that already merged" "" \
  "$(cd "$ah_dir" && AH_MERGED=1 PATH="$ah_dir/bin:$PATH" sh "$root/scripts/drive/ahead.sh")"
ah_look() { ( cd "$ah_dir" && export CLAIM_HOLD_OFF=1 PATH="$ah_dir/bin:$PATH" && export "$@" && sh "$root/scripts/drive/ahead.sh" ); }
eq "nothing is brought up ahead of a landing held by a label or its own hold line (#5919)" "" \
  "$(ah_look AH_LABELS=queue:hold)$(ah_look AH_LABELS=queue:paused)$(ah_look AH_LINE=true)"
eq "nor ahead of one held only because the issue it closes waits on the builder, or cannot be read" "" \
  "$(ah_look AH_LCLOSES=39 AH_WAIT=state:waiting-on-owner)$(ah_look AH_LCLOSES=39 'AH_WAIT=State: waiting-on-owner')$(ah_look AH_LCLOSES=39 AH_WAIT_FAIL=1)"
eq "a landing whose issue does not wait is still anticipated" "1" "$(ah_look AH_LCLOSES=39 | grep -c '^bring-ahead 42:')"
eq "a change held only because the issue it closes waits on the builder, or cannot be read, is not brought up (#5901)" "" \
  "$(ah_look AH_CLOSES=39 AH_WAIT=state:waiting-on-owner)$(ah_look AH_CLOSES=39 AH_WAIT_FAIL=1)"
eq "one whose issue does not wait still is" "1" "$(ah_look AH_CLOSES=39 | grep -c '^bring-ahead 42:')"
eq "a change whose issue another agent has claimed is not named" "" \
  "$(cd "$ah_dir" && AH_HELD=12 CLAIM_HOLD_OFF=1 PATH="$ah_dir/bin:$PATH" sh "$root/scripts/drive/ahead.sh")"
eq "a change whose issue a plain note marks as taken is not named" "" \
  "$(cd "$ah_dir" && AH_NOTED=12 CLAIM_HOLD_OFF=1 PATH="$ah_dir/bin:$PATH" sh "$root/scripts/drive/ahead.sh")"
eq "a change that is only part of an issue is not named while that issue is claimed (#6147)" "" \
  "$(cd "$ah_dir" && AH_CLOSES= AH_PART=12 AH_HELD=12 CLAIM_HOLD_OFF=1 PATH="$ah_dir/bin:$PATH" sh "$root/scripts/drive/ahead.sh")"
eq "and is named when that issue is free" "1" "$(ah_look AH_CLOSES= AH_PART=12 | grep -c '^bring-ahead 42:')"
eq "a change closing no issue is not named while it is claimed itself" "" \
  "$(cd "$ah_dir" && AH_CLOSES= AH_HELD=42 CLAIM_HOLD_OFF=1 PATH="$ah_dir/bin:$PATH" sh "$root/scripts/drive/ahead.sh")"
eq "a fix for a red main is never brought up ahead of a landing (#5606)" "" \
  "$(cd "$ah_dir" && AH_RED=12 CLAIM_HOLD_OFF=1 PATH="$ah_dir/bin:$PATH" sh "$root/scripts/drive/ahead.sh")"
# A landing whose screens come without their mocks would refuse the push of a change that does not say why (#6373).
ah_f7=$(printf 'open\t\t\t\t\t\t\t')
eq "a change is not brought up over the landing's screens: only when the landing gives a mock reason and the change none" "yes no no" \
  "$(ahead_refused "${ah_f7}true" "open" mock) $(ahead_refused "${ah_f7}true" "${ah_f7}true" mock) $(ahead_refused "${ah_f7}false" "open" mock)"
# The same for a reason for a look or a deleted file (#6387): fields 9 to 11 are Design:, Parity: and Deletes: lines.
ah_no="${ah_f7}false${ah_tab}false${ah_tab}false${ah_tab}false"
ah_design="${ah_f7}false${ah_tab}true${ah_tab}false${ah_tab}false"
ah_parity="${ah_f7}false${ah_tab}false${ah_tab}true${ah_tab}false"
ah_deletes="${ah_f7}false${ah_tab}false${ah_tab}false${ah_tab}true"
eq "nor over a reason for a look or a deleted file only the landing gives" "yes yes yes" \
  "$(ahead_refused "$ah_design" "$ah_no" design) $(ahead_refused "$ah_parity" "$ah_no" design) $(ahead_refused "$ah_deletes" "$ah_no" delete)"
eq "a change giving its own reason is still brought up, a Design: line answering for a screen pair too" "no no no no" \
  "$(ahead_refused "$ah_design" "$ah_design" design) $(ahead_refused "$ah_parity" "$ah_design" design) $(ahead_refused "$ah_parity" "$ah_parity" design) $(ahead_refused "$ah_deletes" "$ah_deletes" delete)"
eq "and a reason for a check the project does not run holds nothing back" "no no" \
  "$(ahead_refused "$ah_design" "$ah_no" "mock delete") $(ahead_refused "$ah_deletes" "$ah_no" "mock design")"
mkdir -p "$ah_dir/scripts/ci"; : > "$ah_dir/scripts/ci/mocks.txt"
eq "the look names nothing behind a landing whose screens the change's push would be refused over" "" "$(ah_look AH_MOCK=true)"
eq "a landing with no such reason is still anticipated where screens are checked" "1" "$(ah_look AH_MOCK=false | grep -c '^bring-ahead 42:')"
rm -f "$ah_dir/scripts/ci/mocks.txt"
eq "with no screen check in the project, a mock reason holds nothing back" "1" "$(ah_look AH_MOCK=true | grep -c '^bring-ahead 42:')"
mkdir -p "$ah_dir/design" "$ah_dir/scripts/ci"; : > "$ah_dir/design/tokens.json"
eq "the look names nothing behind a landing whose reason for a look the push would miss (#6387)" "0 0" \
  "$(ah_look 'AH_REASONS=true false false' | grep -c '^bring-ahead') $(ah_look 'AH_REASONS=false true false' | grep -c '^bring-ahead')"
rm -f "$ah_dir/design/tokens.json"; : > "$ah_dir/scripts/ci/delete-check.sh"
eq "nor behind one whose reason for a deleted file it would miss" "0 1" \
  "$(ah_look 'AH_REASONS=false false true' | grep -c '^bring-ahead 42:') $(ah_look 'AH_REASONS=true true false' | grep -c '^bring-ahead 42:')"
rm -f "$ah_dir/scripts/ci/delete-check.sh"
eq "nothing is brought up while the red-main issues cannot be read" "" \
  "$(cd "$ah_dir" && AH_RED_FAIL=1 CLAIM_HOLD_OFF=1 PATH="$ah_dir/bin:$PATH" sh "$root/scripts/drive/ahead.sh")"
rm -rf "$ah_dir"
eq "the wake check looks for it before the plan, and the drive skill says what the agent does" "1 1" \
  "$(grep -c 'WAKE_AHEAD' "$root/scripts/drive/wake-check.sh") $(grep -c 'brought up to date ahead of it' "$root/skills/project-drive/SKILL.md")"

# The queue never lands a change's carried work before the change it came from (#5198): #42 took #41's commit.
ab_dir=$(mktemp -d); ab_o=$ab_dir/origin; ab_w=$ab_dir/work
git init -q -b main "$ab_w"; git -C "$ab_w" config user.email q@example.com; git -C "$ab_w" config user.name queue
printf 'beds\n' > "$ab_w/beds.md"; git -C "$ab_w" add -A; git -C "$ab_w" commit -q -m beds
git -C "$ab_w" checkout -q -b reminders; printf 'water\n' > "$ab_w/water.md"; git -C "$ab_w" add -A; git -C "$ab_w" commit -q -m reminders
ab_l=$(git -C "$ab_w" rev-parse --short=8 HEAD)
git -C "$ab_w" checkout -q -b seeds main; printf 'seeds\n' > "$ab_w/seeds.md"; git -C "$ab_w" add -A; git -C "$ab_w" commit -q -m seeds
ab_own=$(git -C "$ab_w" rev-parse HEAD); git -C "$ab_w" merge -q --no-edit "$ab_l"; ab_both=$(git -C "$ab_w" rev-parse HEAD)
git -C "$ab_w" checkout -q main; git clone -q --bare "$ab_w" "$ab_o"; git -C "$ab_w" remote add origin "$ab_o"; git -C "$ab_w" fetch -q origin
# ab_ask HEAD NOTE [DIR]: what the queue says of #42 at HEAD whose comments are NOTE.
ab_ask() (
  cd "$ab_w" || exit 1
  here="$root/templates/scripts/ci"; base=main; ab_head_is=$1; ab_note=$2
  . "$here/queue/ahead-blocks.sh"
  gh() { case "$*" in *"/pulls/"*) printf '%s\n' "${ab_merged:-false}" ;; *) printf '%s\n' "$ab_note" ;; esac; }
  gitb() { git "$@"; }
  fetch_pr_head() { printf '%s\n' "$ab_head_is"; }
  ahead_blocks 42 ${3:+"$3"}
)
ab_note=$(ahead_asked_comment 41 "$ab_l")
ab_words="it carries work from #41 that has not landed, so it is not landed yet; it lands once #41 does, or once that work is taken out of it"
# A change brought up ahead of one that landed as a squash (#5400): the squash puts a new commit in main with the same tree, so
# the commit the note names is never in main's history, and the change was refused for good. Its pull request being merged ends it.
git -C "$ab_w" checkout -q -b frost main; printf 'frost\n' > "$ab_w/frost.md"; git -C "$ab_w" add -A; git -C "$ab_w" commit -q -m frost
ab_f=$(git -C "$ab_w" rev-parse --short=8 HEAD)
git -C "$ab_w" checkout -q -b frost-behind main; git -C "$ab_w" merge -q --no-edit "$ab_f"; ab_carry=$(git -C "$ab_w" rev-parse HEAD)
git -C "$ab_w" checkout -q main; git -C "$ab_w" merge -q --squash frost; git -C "$ab_w" commit -q -m "Frost warnings (#41) [serial: drain]"; git -C "$ab_w" push -q origin main
ab_note_f=$(ahead_asked_comment 41 "$ab_f")
eq "the squash is not an ancestor of main, and has the same files" "no" "$(git -C "$ab_w" merge-base --is-ancestor "$ab_f" origin/main 2>/dev/null && echo yes || echo no)"
ab_merged=false
eq "a change carrying the commits of one that landed as a squash is still refused while its pull request is not merged" "$ab_words" "$(ab_ask "$ab_carry" "$ab_note_f")"
ab_merged=true
eq "once that pull request is merged, however it landed, the carried commits block nothing" "" "$(ab_ask "$ab_carry" "$ab_note_f")"
ab_merged=false
# ab_say PICK: the round's lines for the green changes PICK, #42 being the one carrying work.
ab_say() ( cd "$ab_w" || exit 1; here="$root/templates/scripts/ci"; base=main; . "$here/queue/ahead-blocks.sh"
  gh() { case "$*" in *"/pulls/"*) printf '%s\n' "${ab_merged:-false}" ;; *) printf '%s\n' "$ab_note_f" ;; esac; }
  gitb() { git "$@"; }; fetch_pr_head() { printf '%s\n' "$ab_carry"; }; say() { printf '%s\n' "$*"; }
  ahead_held_say 3 "$1" )
eq "the round's held line names a green change refused for carried work, with the reason, every round" "round 3: held, not merged: #42 ($ab_words)" "$(ab_say 42)"
ab_merged=true
eq "and says nothing once it may land" "" "$(ab_say 42)"
ab_merged=false
eq "a change carrying another's commits that have not landed is not landed, and says why" "$ab_words" "$(ab_ask "$ab_both" "$ab_note")"
eq "with that work out of its history it lands as usual" "" "$(ab_ask "$ab_own" "$ab_note")"
eq "a change never brought up ahead is left alone" "" "$(ab_ask "$ab_both" "Looks good to me")"
git -C "$ab_w" checkout -q -b batch main; git -C "$ab_w" merge -q --no-ff --no-edit reminders
eq "in the batch that lands the other change first, it goes with it" "" "$(ab_ask "$ab_both" "$ab_note" "$ab_w")"
git -C "$ab_w" checkout -q main; git -C "$ab_w" merge -q --no-ff --no-edit reminders; git -C "$ab_w" push -q origin main
eq "once the other change lands, it lands as usual" "" "$(ab_ask "$ab_both" "$ab_note")"
# held_ask COMMITS LABELS BODY WAITING HELD_COMMITS [HELD_OK]: what the queue says of #42, with no note on it, while
# #41 (head h41, after c41) is open with LABELS and BODY.
held_ask() (
  here="$root/templates/scripts/ci"; . "$here/queue/rules-serial.sh"; . "$here/queue/ahead-blocks.sh"
  hk_c=$1; hk_l=$2; hk_b=$3; hk_w=$4; hk_h=$5; QUEUE_HELD_OK=${6:-}; unset flaky_dir
  gh() { case "$*" in
    *"/comments"*) : ;;
    *"pulls/42/commits"*) printf '%b\n' "$hk_c" ;;
    *"pulls/41/commits"*) printf '%b\n' "$hk_h" ;;
    *"pulls?state=open"*) printf '42\037h42\037\037\n41\037h41\037%s\037%s\n' "$hk_l" "$hk_b" ;;
    *"/issues?state=open"*) printf '%s\n' "$hk_w" ;;
  esac; }
  ahead_blocks 42
)
hk_said="it carries work from #41, which is held, so it is not landed yet; it lands once #41 is approved and lands, or once that work is taken out of it"
hk_top='s1\tm0\nh41\tm0\nh42\ts1 h41'
hk_old='s1\tm0\nc41\tm0\nh42\ts1 c41'
eq "a change carrying a held one is not landed, by its label or its hold line (#5919)" "$hk_said|$hk_said" \
  "$(held_ask "$hk_top" queue:hold '' '' h41)|$(held_ask "$hk_top" '' 'Queue: hold' '' h41)"
eq "nor one carrying an earlier commit of a change held through its waiting issue" "$hk_said" "$(held_ask "$hk_old" '' 'Closes #39' 39 'c41\nh41')"
eq "once that change is approved, it is held by this no longer" "" "$(held_ask "$hk_top" '' 'Closes #39' '' h41)$(held_ask "$hk_top" queue:hold '' '' h41 41)"
eq "with the held work out of its history, or only main merged in, it lands" "" \
  "$(held_ask 's1\tm0\nh42\ts1' queue:hold '' '' h41)$(held_ask 's1\tm0\nh42\ts1 m9' queue:hold '' '' h41)"
eq "a change a held one was built on is not refused for it" "" "$(held_ask 's1\tm0\nh42\ts1' queue:hold '' '' 's1\nh42\nh41')"
eq "the queue asks it of a change landing alone and of each batch member, and the plugin ships it" "1 1 1" \
  "$(grep -c 'why=$(ahead_blocks "$pr")' "$root/templates/scripts/ci/queue/serial.sh") $(grep -c 'why=$(ahead_blocks "$pr" "$wt")' "$root/templates/scripts/ci/queue/batch.sh") $(grep -cx 'scripts/ci/queue/ahead-blocks.sh' "$root/templates/OWNED.txt")"
rm -rf "$ab_dir"

section 'drive sets right an In progress issue nobody works'
. "$root/scripts/drive/drive-lib.sh"
. "$root/scripts/drive/auto-lib.sh"
. "$root/scripts/drive/round-lib.sh"
. "$root/scripts/drive/stale-lib.sh"
. "$root/scripts/drive/answers-lib.sh"; . "$root/scripts/drive/stale-hold-lib.sh"
sl_now=1793926800
sl_old=$(date -u -d "@$(( sl_now - 18000 ))" +%Y-%m-%dT%H:%M:%SZ)
sl_new=$(date -u -d "@$(( sl_now - 1800 ))" +%Y-%m-%dT%H:%M:%SZ)
sl_facts=$(printf 'issue\t796\tSeed packets list their sowing month\tstate:in-progress\t%s\tbody\nissue\t1022\tWatering follows the season\tstate:in-progress,task\t%s\tbody\nissue\t1069\tBed photos in the list\tstate:in-progress\t%s\tbody\nissue\t1106\tReview drawer\tstate:in-progress\t%s\tbody\nissue\t1110\tFrost alerts\tstate:in-progress\t%s\tbody\nissue\t1112\tCompost reminders\tstate:ready\t%s\tbody\n' "$sl_old" "$sl_old" "$sl_old" "$sl_old" "$sl_new" "$sl_old")
sl_pulls=$(printf '1201\tyes\t1106\n1203\tno\t1110\n')
eq "an In progress issue with no pull request and nothing touched for two hours is stale and goes back to Ready" "stale	796	ready		Seed packets list their sowing month
stale	1022	ready		Watering follows the season" "$(stale_lines "$sl_facts" "$sl_pulls" '' "$sl_now" 2 | sed -n 1,2p)"
eq "one whose pull request is held for the owner waits on the owner, however recent" "stale	1106	waiting	1201	Review drawer" "$(stale_lines "$sl_facts" "$sl_pulls" '' "$sl_now" 2 | grep '	1106	')"
eq "one with an open pull request, or touched in the last two hours, is a running unit" "0" "$(stale_lines "$sl_facts" "$sl_pulls" '' "$sl_now" 2 | grep -c '	1110	')"
eq "a ready issue is never touched" "0" "$(stale_lines "$sl_facts" "$sl_pulls" '' "$sl_now" 2 | grep -c '	1112	')"
eq "a commit on a branch named for the issue in the last two hours keeps it running" "0" "$(stale_lines "$sl_facts" "$sl_pulls" "$(printf '%s\tissue-796\n' "$(( sl_now - 600 ))")" "$sl_now" 2 | grep -c '	796	')"
eq "the plan says so on a stale line, in plain words" "stale: #796 \"Seed packets list their sowing month\" was In progress with no open pull request and nothing touched in 2 hours, so nobody is on it; it is back to Ready." "$(stale_say "$(stale_lines "$sl_facts" "$sl_pulls" '' "$sl_now" 2)" 2 | sed -n 1p)"
eq "the held one's line names the pull request" "stale: #1106 \"Review drawer\" was In progress, but its pull request #1201 is held for you; it is moved to Waiting on you, with the question on it." "$(stale_say "$(stale_lines "$sl_facts" "$sl_pulls" '' "$sl_now" 2)" 2 | grep 1106)"
. "$root/templates/scripts/ci/ask-lib.sh"; . "$root/templates/scripts/ci/held-ask-lib.sh"
sl_url=https://github.com/maya/rooftop-garden/pull/1201
eq "the hold's ask passes the same check an agent's ask does" "one" "$(stale_ask 1201 'Frost alerts for the rooftop beds' "$sl_url" | ask_check)"
eq "it names what is held by its title, as a link, then asks to approve it or ask for changes" "1 Should this change go into your project?|1. Approve it|2. Ask for changes" "$(stale_ask 1201 'Frost alerts for the rooftop beds' "$sl_url" | grep -c "\[Frost alerts for the rooftop beds\]($sl_url)") $(stale_ask 1201 'x' "$sl_url" | awk '/\?$/ { printf "%s", $0 } /^[0-9]\. / { s = $0; sub(/:.*/, "", s); printf "|%s", s }')"
eq "no choice in it is reading" "0" "$(stale_ask 1201 'x' "$sl_url" | grep -ci '^[0-9]\. read')"
# A held change's ask names which of the three it is held for, in its first
# sentence (specs/022-asks' "Only a change the owner must read is held for a
# read"), one case per category; empty keeps the plain fallback, unchanged.
eq "with no category, the plain fallback sentence is unchanged" "A change your agent finished is held for your read before it goes into your project: [x]($sl_url)." "$(held_ask 1201 x "$sl_url" | sed -n 2p | awk -F'It is a pull request' '{ print $1 }' | sed 's/ $//')"
eq "a design names itself" "yes" "$(held_ask 1201 x "$sl_url" design | sed -n 2p | grep -q '^A new or amended design is held for your read' && echo yes)"
eq "a price or policy change names itself" "yes" "$(held_ask 1201 x "$sl_url" policy | sed -n 2p | grep -q '^A change to prices, policy or what is asked of users is held for your read' && echo yes)"
eq "the issue saying the owner wants to read it names that" "yes" "$(held_ask 1201 x "$sl_url" read | sed -n 2p | grep -q '^This issue says you want to read it' && echo yes)"
eq "an unknown category keeps the plain fallback too" "yes" "$(held_ask 1201 x "$sl_url" nonsense | sed -n 2p | grep -q '^A change your agent finished is held' && echo yes)"
eq "whatever the category, the shape still passes the ask check and keeps the link and mark" "one one one 3" "$(held_ask 1201 x "$sl_url" design | ask_check) $(held_ask 1201 x "$sl_url" policy | ask_check) $(held_ask 1201 x "$sl_url" read | ask_check) $(for c in design policy read; do held_ask 1201 x "$sl_url" "$c" | grep -c "\[x\]($sl_url)"; done | awk '{ s += $1 } END { print s }')"
# held_reason_category reads the newest comment whose own first line states
# why it is held (specs/022-asks' "Why it is held, when nothing asks").
eq "no comment states a reason" "" "$(printf 'Looks tidy.\n%s\nThanks for the look.\n' "$ASK_NEXT" | held_reason_category)"
eq "a stated reason with no price or policy words is read" "read" "$(printf 'Held for your read: the frost alert wording.\n' | held_reason_category)"
eq "Held because is read the same way" "read" "$(printf 'Held because the wording needs a careful read before it lands.\n' | held_reason_category)"
eq "Why it is held is read the same way" "read" "$(printf 'Why it is held: the new copy needs your eyes.\n' | held_reason_category)"
eq "a stated reason naming the subscription price is a policy change" "policy" "$(printf 'Held because this changes the subscription price.\n' | held_reason_category)"
eq "only the comment's own first line counts, not a reason mentioned further down" "" "$(printf 'Looks tidy to me.\nHeld for your read, though, on second thought.\n' | held_reason_category)"
sa_note='<!-- sipnship-status -->
<!-- sipnship-entry Nov 5, 3:00 PM -->
Merged into the batch.

<!-- sipnship-earlier -->
<details><summary>Earlier notes</summary>

<!-- sipnship-entry Nov 5, 1:00 PM -->
**Nov 5, 1:00 PM**

Held because this changes the subscription price.

<!-- sipnship-earlier -->
</details>
<!-- sipnship-earlier-end -->'
eq "a reason folded into the status note is read from its own entry" "policy" "$(printf '%s\n' "$sa_note" | held_reason_category)"
eq "a status note with no stated reason says nothing" "" "$(printf '<!-- sipnship-status -->\n<!-- sipnship-entry Nov 5, 3:00 PM -->\nMerged into the batch.\n' | held_reason_category)"
eq "the newest comment wins when more than one states a reason" "policy" "$(printf 'Held because it changes pricing.\n%s\nHeld for your read: the wording.\n' "$ASK_NEXT" | held_reason_category)"
# Its pull request held and closing another issue of the unit: the ask goes on that issue, never on this one.
eq "an issue of a unit whose held pull request closes another of its issues is not asked" "stale	1110	waiting	1201	Frost alerts" "$(stale_lines "$sl_facts" "$(printf '1201\tyes\t1110\n')" '' "$sl_now" 2 "$(printf '\t1106 1110\n')" | grep waiting)"
# stale_apply: the ask once, on the issue, with the pull request's title read over REST.
sa_dir=$(mktemp -d); mkdir -p "$sa_dir/bin"
cat > "$sa_dir/bin/gh" <<'GH'
#!/bin/sh
case "$*" in
  *"-X POST"*) printf 'POST %s\n' "$*" >> "$SA_DIR/log"; for a in "$@"; do case "$a" in body=@*) cat "${a#body=@}" >> "$SA_DIR/log" ;; esac; done ;;  # the app's note path hands the body as a file
  *"-X PUT"*) cat > /dev/null; printf 'PUT %s\n' "$*" >> "$SA_DIR/log" ;;
  *"issues/1106 "*|*"issues/1108 "*|*"issues/1109 "*) printf "open\nstate:in-progress\ntask\n" ;;
  *created_at*) cat "$SA_DIR/age" 2>/dev/null; true ;;
  *"/comments"*) cat "$SA_DIR/comments" 2>/dev/null; true ;;
  *"pulls/1201"*) printf 'Frost alerts for the rooftop beds\thttps://github.com/maya/rooftop-garden/pull/1201\topen\tyes\n' ;;
esac
GH
chmod +x "$sa_dir/bin/gh"
here="$root/scripts/drive"; app_here=$here  # a caller says where its helpers sit; a plain sh (dash) cannot tell from BASH_SOURCE
sa_line=$(printf 'stale\t1106\twaiting\t1201\tReview drawer')
(PATH="$sa_dir/bin:$PATH" SA_DIR="$sa_dir"; export PATH SA_DIR; stale_apply "$sa_line" "$sl_facts" >/dev/null)
eq "a waiting issue gets the ask naming the held change, then its State" "1 1 1 1" "$(grep -c 'POST .*issues/1106/comments' "$sa_dir/log") $(grep -c '\[Frost alerts for the rooftop beds\](https://github.com/maya/rooftop-garden/pull/1201)' "$sa_dir/log") $(grep -c 'sipnship-held-ask #1201' "$sa_dir/log") $(grep -c 'PUT .*issues/1106/labels' "$sa_dir/log")"
: > "$sa_dir/log"; held_ask 1201 'Frost alerts for the rooftop beds' "$sl_url" > "$sa_dir/comments"
eq "an issue that already carries that ask is never asked twice, and its State is still set (#3876)" "1 stale: #1106 already carries the question about #1201, so only its State is set." "$(PATH="$sa_dir/bin:$PATH" SA_DIR="$sa_dir"; export PATH SA_DIR; sa_out=$(stale_apply "$sa_line" "$sl_facts"); printf '%s %s' "$(wc -l < "$sa_dir/log" | tr -d ' ')" "$sa_out")"
# #6629: a question from hours before is asked again with the State; one from the last ten minutes is not.
sa_asked() { sa_at=$(date -u -d "$1" +%Y-%m-%dT%H:%M:%SZ); printf -- '--- comment %s %s ---\n<!-- sipnship-held-ask #1201 -->\n' "$sa_at" "$sa_at" > "$sa_dir/age"; }
: > "$sa_dir/log"; sa_asked '3 hours ago'
(PATH="$sa_dir/bin:$PATH" SA_DIR="$sa_dir"; export PATH SA_DIR; stale_apply "$sa_line" "$sl_facts" >/dev/null)
eq "an old question is posted again, then the State is set (#6629)" "1 1" "$(grep -c 'POST .*issues/1106/comments' "$sa_dir/log") $(grep -c 'PUT .*issues/1106/labels' "$sa_dir/log")"
: > "$sa_dir/log"; sa_asked '2 minutes ago'
(PATH="$sa_dir/bin:$PATH" SA_DIR="$sa_dir"; export PATH SA_DIR; stale_apply "$sa_line" "$sl_facts" >/dev/null)
eq "a question from the last ten minutes is not posted twice (#6629)" "0 1" "$(grep -c 'POST .*issues/1106/comments' "$sa_dir/log") $(grep -c 'PUT .*issues/1106/labels' "$sa_dir/log")"
rm -f "$sa_dir/age"
# stale_apply names which of the three the hold is, when it can tell (#3115): a pull
# request whose own title reads as a design draft (reads_held), or an issue that
# already carries a stated reason comment, each in the ask's first sentence.
. "$root/scripts/drive/reads-held-lib.sh"
cat > "$sa_dir/bin/gh" <<'GH'
#!/bin/sh
case "$*" in
  *"-X POST"*) printf 'POST %s\n' "$*" >> "$SA_DIR/log" ; for a in "$@"; do case "$a" in body=@*) cat "${a#body=@}" >> "$SA_DIR/log" ;; esac; done ;;
  *"-X PUT"*) cat > /dev/null; printf 'PUT %s\n' "$*" >> "$SA_DIR/log" ;;
  *"issues/1106 "*|*"issues/1108 "*|*"issues/1109 "*) printf "open\nstate:in-progress\ntask\n" ;;
  *"/comments"*) cat "$SA_DIR/comments2" 2>/dev/null; true ;;
  *"pulls/1202"*) printf 'A draft of the frost alert spec, to read before it ships\thttps://github.com/maya/rooftop-garden/pull/1202\topen\tyes\n' ;;
esac
GH
chmod +x "$sa_dir/bin/gh"
: > "$sa_dir/log"; rm -f "$sa_dir/comments2"
sa_line2=$(printf 'stale\t1108\twaiting\t1202\tFrost alert design')
(PATH="$sa_dir/bin:$PATH" SA_DIR="$sa_dir"; export PATH SA_DIR; stale_apply "$sa_line2" "$sl_facts" >/dev/null)
eq "a design draft's own title names the category, with no stated reason needed" "1" "$(grep -c '^A new or amended design is held for your read' "$sa_dir/log")"
cat > "$sa_dir/bin/gh" <<'GH'
#!/bin/sh
case "$*" in
  *"-X POST"*) printf 'POST %s\n' "$*" >> "$SA_DIR/log" ; for a in "$@"; do case "$a" in body=@*) cat "${a#body=@}" >> "$SA_DIR/log" ;; esac; done ;;
  *"-X PUT"*) cat > /dev/null; printf 'PUT %s\n' "$*" >> "$SA_DIR/log" ;;
  *"issues/1106 "*|*"issues/1108 "*|*"issues/1109 "*) printf "open\nstate:in-progress\ntask\n" ;;
  *"/comments"*) cat "$SA_DIR/comments3" 2>/dev/null; true ;;
  *"pulls/1203"*) printf 'Renames a column on the shed list\thttps://github.com/maya/rooftop-garden/pull/1203\topen\tyes\n' ;;
esac
GH
chmod +x "$sa_dir/bin/gh"
: > "$sa_dir/log"; printf 'Held because this changes the subscription price.\n' > "$sa_dir/comments3"
sa_line3=$(printf 'stale\t1109\twaiting\t1203\tShed list column')
(PATH="$sa_dir/bin:$PATH" SA_DIR="$sa_dir"; export PATH SA_DIR; stale_apply "$sa_line3" "$sl_facts" >/dev/null)
eq "a stated reason naming a price names the category as policy, with no design in its title" "1" "$(grep -c '^A change to prices, policy or what is asked of users is held' "$sa_dir/log")"
eq "the facts and the snapshot read the stale issues as they now are" "state:ready,task|ready|state:waiting-on-owner" "$(sl_stale=$(stale_lines "$sl_facts" "$sl_pulls" '' "$sl_now" 2); sl_f=$(stale_facts "$sl_facts" "$sl_stale"); sl_s=$(stale_snapshot "$(printf 'issue\t796\tSeed\tin-progress\tno\nissue\t1106\tDrawer\tin-progress\tno\n')" "$sl_stale"); printf '%s|%s|%s' "$(printf '%s\n' "$sl_f" | awk -F'\t' '$2 == 1022 { print $4 }')" "$(printf '%s\n' "$sl_s" | awk -F'\t' '$2 == 796 { print $4 }')" "$(printf '%s\n' "$sl_f" | awk -F'\t' '$2 == 1106 { print $4 }')")"
eq "a spaced state label stays spaced" "state: ready" "$(stale_facts "$(printf 'issue\t5\tT\tstate: in progress\tx\n')" "$(printf 'stale\t5\tready\t\tT')" | cut -f4)"
eq "the labels PUT drops the old State, keeps the rest and adds the new one" '{"labels":["task","state:ready"]}' "$(stale_labels_json "$(printf 'task\nstate:in-progress\n')" ready)"
sl_blocked=$(printf 'issue\t796\tSeed packets list their sowing month\tin-progress\tno\nqueue\tnone\n')
eq "before: an In progress issue nobody works stops the plan, for hours" "stop: work is in flight; nothing to propose until it lands" "$(propose_round "$sl_blocked" 2 4)"
eq "after: the same board with idle runners proposes a dispatch" "dispatch 796	Seed packets list their sowing month" "$(sl_stale=$(stale_lines "$sl_facts" "$sl_pulls" '' "$sl_now" 2); propose_round "$(stale_snapshot "$sl_blocked" "$sl_stale")" 2 4 | sed -n 1p)"
eq "plan.sh runs the stale step before it judges the round, and the skill says so" "1 1" "$(grep -c 'stale_apply' "$root/scripts/drive/plan.sh") $(grep -q "stale" "$root/skills/project-drive/SKILL.md" && echo 1 || echo 0)"


# An open pull request with no hold line or no labels (Maya's garden-bed pull requests) keeps its Closes numbers.
sl_us=$(printf '\037')
sl_list=$(printf '1201%sgarden-beds%s%s%s%s1022,1069\n1203%swatering%s%sstate:ready,task%s%s1110\n1204%sfrost%s%squeue:hold%sQueue: hold, for your read%s1106\n' "$sl_us" "$sl_us" "$sl_us" "$sl_us" "$sl_us" "$sl_us" "$sl_us" "$sl_us" "$sl_us" "$sl_us" "$sl_us" "$sl_us" "$sl_us" "$sl_us" "$sl_us")
eq "a pull request with no hold line and no labels is read with its Closes numbers" "1201	no	1022,1069" "$(pull_link_row "$sl_list" | sed -n 1p)"
eq "one with labels and no hold line is not held" "1203	no	1110" "$(pull_link_row "$sl_list" | sed -n 2p)"
eq "one held by its label is held" "1204	yes	1106" "$(pull_link_row "$sl_list" | sed -n 3p)"
sl_open=$(pull_link_row "$sl_list")
sl_two=$(printf 'issue\t1022\tWatering follows the season\tstate:in-progress\t%s\tbody\nissue\t1069\tBed photos in the list\tstate:in-progress\t%s\tbody\n' "$sl_old" "$sl_old")
eq "so the issues of those open pull requests are not stale" "" "$(stale_lines "$sl_two" "$sl_open" '' "$sl_now" 2)"
eq "and read through the old tab-collapsing way they were" "stale	1022	ready		Watering follows the season" "$(stale_lines "$sl_two" "$(printf '1201\tno\t\n')" '' "$sl_now" 2 | head -n 1)"
eq "plan.sh reads the list (and the one read's check runs) with a separator that is not whitespace" "3 1 0" "$(grep -c 'join("\\u001f")' "$root/scripts/drive/pr-read-lib.sh") $(grep -c 'pull_link_row "\$pr_list"' "$root/scripts/drive/pr-read-lib.sh") $(grep -c 'IFS="\$tab" read -r p_num' "$root/scripts/drive/pr-read-lib.sh")"
# A Ready issue an open pull request already closes is never started again.
sl_ready=$(printf 'issue\t1022\tWatering follows the season\tstate:ready\t%s\tbody\nissue\t1069\tBed photos in the list\tstate:ready\t%s\tbody\nissue\t1110\tFrost alerts\tstate:ready\t%s\tbody\nissue\t1112\tCompost reminders\tstate:ready\t%s\tbody\n' "$sl_old" "$sl_old" "$sl_old" "$sl_old")
sl_carried=$(carried_holds "$sl_ready" "$sl_open")
eq "a Ready issue a batched or plain open pull request closes gets a hold line, not a dispatch" "hold	1022	Watering follows the season	Its pull request (#1201) is already open and carries it; no agent is started on it" "$(printf '%s\n' "$sl_carried" | sed -n 1p)"
eq "a plain open pull request is named too" "hold	1110	Frost alerts	Its pull request (#1203) is already open and carries it; no agent is started on it" "$(printf "%s
" "$sl_carried" | grep "	1110	")"
eq "one whose pull request is held for the owner says so" "hold	1106	Review drawer	Its pull request (#1204) is held for your read; no agent is started on it" "$(carried_holds "$(printf "issue	1106	Review drawer	state:ready	x	body
")" "$sl_open")"
eq "a Ready issue no pull request closes gets none" "0" "$(printf '%s\n' "$sl_carried" | grep -c '	1112	')"
# A held draft that only refers to a Ready issue (Refs #N, a spec to read) holds it like one that closes it, so no ask-fix is proposed.
sl_rl=$(printf '1301%sspec-draft%s%squeue:hold%sQueue: hold, for your read%s%s1120\n1302%sfrost-spec%s%s%s%s%s1121\n' "$sl_us" "$sl_us" "$sl_us" "$sl_us" "$sl_us" "$sl_us" "$sl_us" "$sl_us" "$sl_us" "$sl_us" "$sl_us" "$sl_us")
sl_rp=$(pull_link_row "$sl_rl")
eq "a pull request that refers to an issue carries no refs field" "1301	yes	" "$(printf '%s\n' "$sl_rp" | sed -n 1p)"
sl_rf=$(printf 'issue\t1120\tRooftop watering plan\tstate:ready\t%s\tbody\nissue\t1121\tFrost alerts\tstate:ready\t%s\tbody\n' "$sl_old" "$sl_old")
eq "a Ready issue only a held draft refers to holds nothing back" "" "$(carried_holds "$sl_rf" "$sl_rp" | sed -n 1p)"
eq "one referred to by a draft that is not held is not held" "0" "$(carried_holds "$sl_rf" "$sl_rp" | grep -c '	1121	')"
eq "plan.sh reads the refers-to numbers" "1" "$(grep -c 'refs?|references|spec for' "$root/scripts/drive/pr-read-lib.sh")"
eq "plan.sh adds the carried issues to its hold lines" "1" "$(grep -c 'carried_holds "\$facts" "\$pull_links"' "$root/scripts/drive/plan-reasons-lib.sh")"
# A held change the builder answered or sent back is the agent's turn: no hold line, so the plan starts an agent on it (#3460).
. "$root/scripts/drive/left-lib.sh"
eq "a sent-back issue is not carried as held for a read" "0" "$(carried_holds "$(printf 'issue\t1106\tReview drawer\tstate:ready\tx\tbody\n')" "$sl_open" " 1106 " | grep -c '	1106	')"
eq "an issue not sent back stays carried" "1" "$(carried_holds "$(printf 'issue\t1106\tReview drawer\tstate:ready\tx\tbody\n')" "$sl_open" " 1022 " | grep -c '	1106	')"
sb_dir=$(mktemp -d); mkdir -p "$sb_dir/bin"
printf '#!/bin/sh\ncase "$*" in *issues/1106/comments*) echo "Which? Recommended."; echo "Maya answered: A\\nBuilder answer: #1106 choice 1 by maya" ;; *issues/1107/comments*) echo "Maya answered: A\\nBuilder answer: #1107 choice 1 by maya"; echo "Which? Recommended." ;; esac\n' > "$sb_dir/bin/gh"; chmod +x "$sb_dir/bin/gh"
sb_facts=$(printf 'issue\t1106\tReview drawer\tstate:ready\tx\tbody\nissue\t1107\tFrost alerts\tstate:ready\tx\tbody\n')
sb_pulls=$(printf '1204\tyes\t1106\n1205\tyes\t1107\n')
eq "only the issue whose newest comment is the builder's answer is sent back" "1106" "$(PATH="$sb_dir/bin:$PATH"; sent_back_issues "$sb_facts" "$sb_pulls" | tr -d ' ')"
eq "plan.sh frees a sent-back issue from the design and carried holds" "1 1" "$(grep -c 'carried_holds "\$facts" "\$pull_links" "\$sent_back"' "$root/scripts/drive/plan-reasons-lib.sh") $(grep -cF 'among(ENVIRON["PR_SENT_BACK"], num)' "$root/scripts/drive/plan-ready-lib.sh")"

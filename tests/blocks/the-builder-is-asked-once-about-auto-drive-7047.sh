section 'the builder is asked once about Auto Drive'
aa_dir=$(mktemp -d)
mkdir -p "$aa_dir/bin" "$aa_dir/.claude"
# The fake gh keeps the drive issue's (#99) labels in a file; AA_EVENTS is what the label history answers, AA_REPLY a reply's first line.
cat > "$aa_dir/bin/gh" <<'FAKE'
#!/bin/sh
case "$*" in
  "auth status") exit 0 ;;
  *labels=drive*) printf '99\t%s\t2\n' "$(tr '\n' ',' < "$AA_DIR/labels" | sed 's/,$//')" ;;
  *"-X POST"*issues/99/labels*) printf '%s\n' "$*" | sed 's/.*labels\[\]=//' >> "$AA_DIR/labels" ;;
  *"-X DELETE"*issues/99/labels/*) gone=$(printf '%s\n' "$*" | sed 's/.*labels\///; s/%3A/:/g'); grep -vxF "$gone" "$AA_DIR/labels" > "$AA_DIR/kept"; cp "$AA_DIR/kept" "$AA_DIR/labels" ;;
  *issues/99/events*) [ -z "$AA_EVENTS" ] || echo "$AA_EVENTS" ;;
  *issues/99/comments*) [ -z "$AA_REPLY" ] || echo "$AA_REPLY" ;;
esac
exit 0
FAKE
printf '#!/bin/sh\necho "$2" >> "$AA_DIR/posted"\n' > "$aa_dir/bin/post"
chmod +x "$aa_dir/bin/gh" "$aa_dir/bin/post"
aa_reset() { printf 'drive\n' > "$aa_dir/labels"; : > "$aa_dir/posted"; AA_REPLY=; AA_EVENTS=; }
aa_run() { (cd "$aa_dir" && SIPNSHIP_HOME="$aa_dir/home" AA_DIR="$aa_dir" AA_REPLY="$AA_REPLY" AA_EVENTS="$AA_EVENTS" AUTO_ASK_POST="$aa_dir/bin/post" PATH="$aa_dir/bin:$PATH" sh "$root/scripts/drive/auto-ask.sh" "$@" 2>&1); }
aa_labels() { tr '\n' ' ' < "$aa_dir/labels" | sed 's/ $//'; }
aa_posts() { grep -c 'Should your rounds of work start by themselves' "$aa_dir/posted"; }

aa_reset
eq "a project never asked owes the question" "ask 99" "$(aa_run)"
eq "looking does not ask or mark anything" "drive 0" "$(aa_labels) $(aa_posts)"
aa_run round > /dev/null
eq "a look with nobody there puts the question once and marks it" "drive drive:auto-asked 1" "$(aa_labels) $(aa_posts)"
eq "the question recommends one choice and names what else a round needs" "1 1 1" "$(grep -c 'Recommended\.' "$aa_dir/posted") $(grep -c 'its listener turned on' "$aa_dir/posted") $(grep -c 'land by themselves' "$aa_dir/posted")"
aa_run round > /dev/null
eq "the next look does not ask again" "1" "$(aa_posts)"
AA_REPLY='Auto off.'; aa_run round > /dev/null
eq "a reply of auto off is kept, Auto Drive stays off" "drive drive:auto-answered" "$(aa_labels)"
AA_REPLY=; aa_run round > /dev/null
eq "a builder who said no is not asked again" "1 answered: Auto Drive is off (issue 99)" "$(aa_posts) $(aa_run)"

aa_reset; aa_run round > /dev/null; AA_REPLY='auto on'; aa_run round > /dev/null
eq "a reply of auto on turns it on" "drive drive:auto drive:auto-answered" "$(aa_labels)"
aa_reset; aa_run round > /dev/null; AA_REPLY='2'; aa_run round > /dev/null
eq "a number is a reply to the proposal, never to this question" "drive drive:auto-asked" "$(aa_labels)"
aa_reset; aa_said=$(aa_run on)
eq "turning it on says what starts a round from this computer" "1" "$(printf '%s\n' "$aa_said" | grep -c '^starts: This machine is not connected')"
eq "the answer given in a session is recorded" "drive drive:auto drive:auto-answered" "$(aa_labels)"
aa_run off > /dev/null
eq "and can be taken back" "drive drive:auto-answered" "$(aa_labels)"
aa_reset; AA_EVENTS=labeled; aa_run round > /dev/null
eq "a switch that was ever on is answered, so nothing is posted" "drive drive:auto-answered 0" "$(aa_labels) $(aa_posts)"

# The wake's follow-up asks only when the proposal waits on a reply.
aa_reset; (cd "$aa_dir" && AA_DIR="$aa_dir" AUTO_ASK_POST="$aa_dir/bin/post" PATH="$aa_dir/bin:$PATH" sh "$root/scripts/drive/reply-answer.sh" 'nothing: the latest proposal on issue 99 has no reply yet')
eq "a proposal with no reply puts the question" "1" "$(aa_posts)"
aa_reset; (cd "$aa_dir" && AA_DIR="$aa_dir" AUTO_ASK_POST="$aa_dir/bin/post" PATH="$aa_dir/bin:$PATH" sh "$root/scripts/drive/reply-answer.sh" 'nothing: no open issue labeled drive')
eq "any other look asks nothing" "0" "$(aa_posts)"

# The reply "auto on" is never read as a reply to the proposal.
printf '#!/bin/sh\ncase "$*" in "auth status") ;; *labels=drive*) printf "99\\tdrive\\t2\\n" ;; "api user --jq .login") echo maya-drive ;; *issues/99/comments*) printf "2026-10-31T07:40:00Z\\tmaya-drive\\tProposal for Friday\\\\n1. dispatch 214 Watering schedule\\n2026-10-31T08:00:00Z\\tmaya\\tauto on\\n" ;; esac\nexit 0\n' > "$aa_dir/bin/gh"
printf 'schedule src/schedule/\n' > "$aa_dir/.claude/areas.txt"
eq "auto on approves and refuses no proposed work" "nothing: the latest proposal on issue 99 has no reply yet" "$(cd "$aa_dir" && PATH="$aa_dir/bin:$PATH" sh "$root/scripts/drive/approval.sh" 2>&1)"

for aa_skill in project-bootstrap project-drive hermes-project-drive; do
  eq "the $aa_skill skill asks through auto-ask.sh" "yes" "$(grep -q 'auto-ask.sh' "$root/skills/$aa_skill/SKILL.md" && echo yes)"
done

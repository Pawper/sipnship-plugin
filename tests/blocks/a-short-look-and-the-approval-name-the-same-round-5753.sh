section 'a short look and the approval after it name the same round (drive, #5753)'
# Maya's rooftop-garden app: a look ran short, its own plan stayed in the round file, and the approval approved the round
# published before it. The approval now writes the round file from the round it read.
sl_dir=$(mktemp -d); mkdir -p "$sl_dir/bin" "$sl_dir/.scratch/drive"
cat > "$sl_dir/bin/gh" <<'FAKE'
#!/bin/sh
case "$*" in
  "auth status") exit 0 ;;
  *labels=drive*) printf '99\tdrive\t6\n' ;;
  "api user --jq .login") echo maya-drive ;;
  *issues/99/comments*) cat "$SL_DIR/comments" ;;
esac
exit 0
FAKE
chmod +x "$sl_dir/bin/gh"
# The published round, as the reader gets it: line breaks written \n and every backslash doubled.
sl_json='{"status":"proposed","units":[{"issues":[214],"whyTogether":"the \\"first\\" bed","areas":["beds"],"listed":true},{"issues":[223],"areas":["seeds"]}],"held":[{"issues":[230],"areas":[],"why":"Waits for the beds"}],"sized":"2 free"}'
printf '2026-12-06T23:00:00Z\tsipnship[bot]\tProposed next round: 2 agents.\\n\\n<!-- sipnship-proposal %s -->\n2026-12-06T23:03:00Z\tmaya\tall\n' "$sl_json" > "$sl_dir/comments"
# The short look's own plan: one unit, the approved ones held.
printf 'status: proposed\nunit: 301 | areas: trellis\nhold: 214 | why: later | areas: beds\n' > "$sl_dir/.scratch/drive/round.txt"
sl_out=$( cd "$sl_dir" && SL_DIR="$sl_dir" PRESS_MINUTES=999999999 WORKTREE_ACCESS_CHECK= COMMANDS_ACCESS_CHECK=off PATH="$sl_dir/bin:$PATH" sh "$root/scripts/drive/approval.sh" 2>/dev/null )
eq "the approval approves the published round's units" "214 223" "$(printf '%s\n' "$sl_out" | sed -n 's/^dispatch \([0-9 ]*\).*/\1/p' | tr '\n' ' ' | sed 's/ *$//')"
eq "and the round file now names the same units" "214 223" "$(sed -n 's/^unit: \([0-9 ]*[0-9]\).*/\1/p' "$sl_dir/.scratch/drive/round.txt" | tr '\n' ' ' | sed 's/ *$//')"
eq "with its words read back whole" 'unit: 214 | why: the "first" bed | areas: beds | listed: yes' "$(grep '^unit: 214' "$sl_dir/.scratch/drive/round.txt")"
eq "the short look's own plan is kept beside it" "1" "$(grep -c '^unit: 301' "$sl_dir/.scratch/drive/round.unpublished.txt")"

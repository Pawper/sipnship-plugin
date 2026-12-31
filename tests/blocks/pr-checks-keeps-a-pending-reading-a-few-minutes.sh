section 'pr-checks keeps a pending reading a few minutes'
# A quick repeat of a pending reading spends one call, the head's, not the whole reading (#3717). A fake gh stands for
# GitHub and notes each call; Maya's rooftop-garden app. The folder is a checkout of its own, where a reading is kept.
ph_dir=$(mktemp -d "${TMPDIR:-/tmp}/ph-XXXXXX"); mkdir -p "$ph_dir/bin" "$ph_dir/.git"
cp -R "$root/templates/scripts" "$ph_dir/scripts"
cat > "$ph_dir/bin/gh" <<'PHGHEOF'
#!/bin/sh
echo "$2" >> "$PH_DIR/calls"
case "$2" in
  */pulls/41) cat "$PH_DIR/head" ;;
  *actions/runs\?head_sha=*) printf '7001\t2026-03-02T09:00:00Z\n' ;;
  *actions/runs/7001/jobs*) cat "$PH_DIR/jobs" ;;
esac
PHGHEOF
chmod +x "$ph_dir/bin/gh"
# ph_read [HOLD]: one reading as an agent makes it, "EXIT ROLLUP CALLS KEPT-LINES".
ph_read() {
  rm -f "$ph_dir/calls"; ph_code=0
  ph_out=$(PATH="$ph_dir/bin:$PATH" PH_DIR=$ph_dir PR_CHECKS_HOLD=${1:-180} SIPNSHIP_BUDGET_LOG="$ph_dir/log" sh "$ph_dir/scripts/pr-checks.sh" 41 2>/dev/null) || ph_code=$?
  printf '%s %s %s %s' "$ph_code" "$(printf '%s\n' "$ph_out" | tail -n 1)" "$([ "$(wc -l < "$ph_dir/calls")" -gt 1 ] && echo afresh || echo one)" "$(printf '%s\n' "$ph_out" | grep -c 'ago and kept')"
}
echo aaaa41 > "$ph_dir/head"; printf 'checks\tin_progress\t1\n' > "$ph_dir/jobs"
eq "the first reading of a pending change is read from GitHub" "2 pending afresh 0" "$(ph_read)"
eq "a quick repeat says the kept words for one call" "2 pending one 1" "$(ph_read)"
eq "and still shows each check" "1" "$(printf '%s\n' "$(PATH="$ph_dir/bin:$PATH" PH_DIR=$ph_dir SIPNSHIP_BUDGET_LOG="$ph_dir/log" sh "$ph_dir/scripts/pr-checks.sh" 41 2>/dev/null)" | grep -c '^  checks  *in_progress$')"
eq "past the hold it is read afresh" "2 pending afresh 0" "$(ph_read 0)"
echo bbbb41 > "$ph_dir/head"
eq "a new head is read afresh at once" "2 pending afresh 0" "$(ph_read)"
echo cccc41 > "$ph_dir/head"; printf 'CI passed\tsuccess\t1\n' > "$ph_dir/jobs"
eq "a finished reading is never kept" "0 green afresh 0|0 green afresh 0" "$(ph_read)|$(ph_read)"
: > "$ph_dir/jobs"; echo dddd41 > "$ph_dir/head"
eq "nor is one with no check runs yet" "2 none afresh 0|2 none afresh 0" "$(ph_read)|$(ph_read)"
rm -rf "$ph_dir"

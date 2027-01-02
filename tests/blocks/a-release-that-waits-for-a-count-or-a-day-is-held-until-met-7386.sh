section 'a release that waits for a count or a day is held until met (#7386)'
. "$root/tests/plan-ready-case.sh"
. "$root/scripts/drive/empty-round-lib.sh"
lw_t=$(printf '\t')
lw_row=$(prc_row 44 'Bed report' 'Count the watered beds.')
lw_said='Nothing was built here: waits for 2 landings\n<built-at 2026-12-04T09:00:00Z>'
lw_dir=$(mktemp -d); mkdir -p "$lw_dir/.scratch/drive"
# lw_case LANDED [COMMENTS [FACTS]]: the plan over the row, with LANDED the merge times the stand-in gh answers, in
# seconds since 1970 ("fail" for a read that fails).
lw_case() (
  cd "$lw_dir" || exit 1
  for prc_l in labels-lib owner-lib snapshot-rows-lib plan-order-lib bundle-lib guess-lib reads-held-lib areas-lib area-plan-lib left-lib asked-lib round-lib held-running-lib plan-bound-lib plan-ready-lib; do . "$root/scripts/drive/$prc_l.sh"; done
  LW_LANDED=$1; LW_SAID=${2:-$lw_said}
  gh() {
    case "$*" in
      *pulls*"&page=1"*) [ "$LW_LANDED" != fail ] || return 1; [ -z "$LW_LANDED" ] || printf '%s\n' $LW_LANDED ;;
      *pulls*) ;;
      *) printf '%s\n' "$LW_SAID" ;;
    esac
  }
  reasons=""; plan_first=""; plan_owner_asks=" "; sent_back=""; asked=""; held_only=""; idle=""; mocks_text=""; areas_text=""; past=""; pr_list=""; plan_soft=""; left_reads=${LW_READS:-0}
  plan_ready "${3:-$lw_row}"
  printf '%s%s\n' "$guesses" "$reasons" | sed '/^$/d'
)
# 2026-12-04T09:00:00Z is 1796374800.
lw_old=1796370000; lw_new=1796380000
eq "the plan holds the issue and says what it waits for" "hold${lw_t}44${lw_t}Bed report${lw_t}Waits for 2 more changes to land (1 so far), as the agent that was started on it said; no agent is started until then, or until the issue changes" "$(lw_case "$lw_old $lw_new")"
eq "once the count is met the issue is proposed again" "44" "$(lw_case "$lw_new $lw_new" | cut -f1)"
eq "a read of the landed changes that fails holds it, saying so" "1" "$(lw_case fail | grep -c 'could not be counted this look')"
lw_case "$lw_old" >/dev/null
eq "the wait is kept, so a look that reads no comments holds it too" "hold" "$(PLAN_LEFT_READS=0; export PLAN_LEFT_READS; lw_case "$lw_new" 'unread' | cut -f1)"
eq "an edit of the issue's text ends the wait" "44" "$(lw_case "$lw_old" "$lw_said" "$(prc_row 44 'Bed report' 'Count the watered and the dry beds.')" | cut -f1)"
mv "$lw_dir/.scratch/drive/landing-waits.tsv" "$lw_dir/landing-waits.before" 2>/dev/null || true
eq "a word written after the note ends the wait" "44" "$(lw_case "$lw_old" "$(printf '%s\n%s\n' "$lw_said" 'Count them now.')" | cut -f1)"
eq "a named next piece does not lift the wait" "hold" "$(lw_case "$lw_old" 'Nothing was built here: waits for 2 landings, remainder is the report\nLeft: the report\n<built-at 2026-12-04T09:00:00Z>' | cut -f1)"
eq "a day that has come proposes the issue again" "44" "$(lw_case "" 'Nothing was built here: not before 2026-01-05\n<built-at 2026-12-04T09:00:00Z>' | cut -f1)"
eq "the release note carries the condition as the agent gave it" "Nothing was built here: waits for 20 landings" "$(empty_round_note 'waits for 20 landings')"

section 'a batch takes a change that turned green before its cut (#5459)'
# The drain's list was made at LIST; #42 turned green 73 s later, #43 was green before it (the round left it out on
# purpose), #44 turned green after it too but a failed batch pointed at it.
tg_list=1800000000
tg_iso() { date -u -d "@$1" +%Y-%m-%dT%H:%M:%SZ; }
tg_run() (
  . "$root/templates/scripts/ci/queue/rules-batch.sh"
  . "$root/templates/scripts/ci/queue/rules-serial.sh"
  . "$root/templates/scripts/ci/queue/gather.sh"
  date() { if [ "$1" = +%s ]; then echo "$TG_NOW"; else command date "$@"; fi; }
  gather_look() { printf 'pending\t0\n'; for tg_n in $TG_READY; do printf 'ready\t%s\n' "$tg_n"; done; }
  pr_field() { echo "sha$1"; }
  gh() { case "$2" in *commits/sha43/check-runs*) tg_iso $((tg_list - 60)) ;; *commits/sha*/check-runs*) tg_iso $((tg_list + 73)) ;; esac; }
  red_suspects() { printf '44\tsha44\n'; }
  batch_member_hold_why() { [ "$1" != 45 ] || echo "held for the owner"; }
  batch_assembly_over() { return 1; }
  base=main; prs="41"; gather_have=""; b_merged=1; QUEUE_LIST_AT=$tg_list; QUEUE_HALVING=""; QUEUE_RUSH_ONLY=""
  "$@"
)
tg_again() { gather_again; echo "prs: $prs"; }
tg_at=$(date -d "@$((tg_list + 73))" '+%-I:%M:%S %p'); tg_was=$(date -d "@$((tg_list - 60))" '+%-I:%M:%S %p')
eq "a list more than two minutes old is read again before the cut, and a change green since joins" "#42 joins this batch: it turned green after the list was read, $tg_at
prs: 41 42" "$(TG_NOW=$((tg_list + 300)) TG_READY='41 42 43 44' tg_run tg_again)"
eq "a list under two minutes old is not read again" "prs: 41" "$(TG_NOW=$((tg_list + 100)) TG_READY='41 42' tg_run tg_again)"
tg_hand() { QUEUE_LIST_AT=""; gather_again; gather_left_say; echo "prs: $prs"; }
eq "a batch named by hand takes no one else and names no one" "prs: 41" "$(TG_NOW=$((tg_list + 300)) TG_READY='41 42' tg_run tg_hand)"
tg_left() { b_seen="41"; gather_have=" 41"; gather_left_say; }
eq "each green, unheld change the batch was never offered is named with why" "#42 waits for the next batch: turned green after the list was read, $tg_at
#43 waits for the next batch: green since $tg_was; the round did not choose it for this batch
#44 waits for the next batch: turned green after the list was read, $tg_at; it waits for a new push, since a failed batch pointed at it" "$(TG_NOW=$((tg_list + 900)) TG_READY='41 42 43 44 45' tg_run tg_left)"
tg_full() { b_seen="41"; gather_have=" 41"; b_merged=8; gather_left_say; }
eq "a full batch says so" "#42 waits for the next batch: turned green after the list was read, $tg_at; this batch is full at 8 changes" "$(TG_NOW=$((tg_list + 900)) TG_READY='42' tg_run tg_full)"
eq "the batch reads again before the cut and names who it left once it stops taking changes" "1 1" "$(grep -c '^gather_again; .*for pr in \$prs; do fetch_pr_head' "$root/templates/scripts/ci/queue/batch.sh") $(grep -c '; gather_left_say$' "$root/templates/scripts/ci/queue/batch.sh")"
eq "the drain says when its list was made" "1" "$(grep -c 'QUEUE_LIST_AT=\$(date +%s); export QUEUE_LIST_AT' "$root/templates/scripts/ci/merge-queue.sh")"
# A batch the drain closes while settling, and a rush test head it closes, take their runs with them (#3659).
tg_closed() (
  eval "$(sed -n '/^closed_batch_runs() {/,/^}/p' "$root/templates/scripts/ci/queue/old-batch.sh")"
  gh() { case "$*" in *pulls/9*) echo "$TG_REF" ;; esac; }
  cancel_branch_runs() { echo "cancel $1: $2"; }
  closed_batch_runs 9
)
eq "a closed batch's run is cancelled" "cancel batch-2026-12-22-1: its pull request #9 was closed" "$(TG_REF=batch-2026-12-22-1 tg_closed)"
eq "a branch that cannot be read cancels nothing" "" "$(TG_REF= tg_closed)"
eq "both closes while settling cancel the run" "2" "$(grep -c '; closed_batch_runs "\$1"; }' "$root/templates/scripts/ci/queue/old-batch.sh")"
tg_rush() (
  unset here  # an earlier block's helper folder is not rush.sh's: it would look for its queue libraries there
  . "$root/templates/scripts/ci/queue/rush.sh"
  flaky_dir=$(mktemp -d); tab=$(printf '\t')
  printf '12\trush-12\t77\t11\n' > "$flaky_dir/rush.heads"
  rush_chain() { :; }; queue_note_post() { :; }; gh() { :; }; gh_write() { return "${TG_PATCH:-0}"; }
  cancel_branch_runs() { echo "cancel $1: $2"; }
  rush_heads ""
  mv "$flaky_dir" "$flaky_dir.done" 2>/dev/null || true
)
eq "a closed rush test head's run is cancelled" "cancel rush-12: its test pull request #77 was closed" "$(tg_rush)"
eq "one GitHub would not close keeps its run" "" "$(TG_PATCH=1 tg_rush)"
eq "the queue's own copies are the same" "" "$(for tg_f in merge-queue.sh queue/gather.sh queue/batch.sh queue/old-batch.sh queue/rush.sh; do [ ! -f "$root/../scripts/ci/$tg_f" ] || cmp -s "$root/templates/scripts/ci/$tg_f" "$root/../scripts/ci/$tg_f" || echo "$tg_f"; done)"
block_end

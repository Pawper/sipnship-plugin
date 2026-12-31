#!/bin/sh
# A stand-in for scripts/ci/merge-queue.sh in the proving-once scenarios (#3863, tests/prove-once.sh): the queue's
# own serial, request, batch-of-one and proof functions, with gh and git stubbed. Sourced, it only defines them. Run as
# a script with PO_MODE set, it is the queue as the queue calls itself:
#   --batch --base B PR...      records the batch it was asked for, with QUEUE_RUSH_ONLY and QUEUE_HELD_OK, and says
#                               it landed;
#   --serial BECAUSE PR...      runs queue_serial under set -e, as a drain's landing, Land now and a by-hand --serial
#                               do; with PO_SERIAL_RECORD set, only records that it was asked and prints serial-out;
#   --request WHERE             runs requests_tick_body WHERE ("drain" or "batch") over the requests in requests;
#   --unproven BECAUSE PR...    runs serial_unproven_batch for PR..., as queue_serial does after serial_one;
#   --red                       runs batch_red on a red batch of one, #12.
# The real batch.sh is run by tests/prove-once-sandbox.sh instead. PO_ROOT is the plugin folder. PO_DIR is the
# scenario's folder: rules (classes.txt), files (the change's paths), checks ("name<TAB>outcome" a line), labels,
# main-files, statuses-fail (the commit statuses cannot be read), batch-rules, batch-head, held, red-main (an open red-main issue's number), requests (one
# "id<TAB>kind<TAB>pr<TAB>by<TAB>why" a line), serial-out, diff-fails, merge-sha and gh-fail-from (the call from which
# gh fails); calls is written there.
T=$PO_ROOT/templates/scripts/ci
. "$T/lib.sh"; . "$T/gate-lib.sh"; . "$T/required-parts-lib.sh"; . "$T/rules-edit-lib.sh"
. "$T/queue/rules-drain.sh"; . "$T/queue/rules-batch.sh"; . "$T/queue/rules-serial.sh"; . "$T/queue/rules-said.sh"; . "$T/queue/rules-red.sh"
. "$T/queue/rules-requests.sh"; . "$T/queue/requests.sh"; . "$T/queue/answer.sh"; . "$T/queue/halve.sh"; . "$T/queue/red.sh"; . "$T/queue/red-with.sh"; . "$T/queue/old-batch.sh"
. "$T/queue/rules-checkout.sh"; . "$T/queue/rules-generated.sh"; . "$T/queue/state.sh"; . "$T/queue/line-batch.sh"; . "$T/queue/line-read.sh"; . "$T/queue/serial.sh"; . "$T/queue/lone-full-check.sh"; . "$T/queue/rescue.sh"; . "$T/queue/gather.sh"; . "$T/queue/passed.sh"
flaky_dir=$PO_DIR/q; mkdir -p "$flaky_dir"; log_file=$flaky_dir/log; gh_err=$flaky_dir/gh.err; base=main; tab=$(printf '\t')
rules=$(cat "$PO_DIR/rules")

# gh: every call is counted; from the call named in gh-fail-from on, it fails as GitHub refusing would.
gh() {
  po_n=$(( $(cat "$PO_DIR/gh-n" 2>/dev/null || echo 0) + 1 )); echo "$po_n" > "$PO_DIR/gh-n"
  if [ -f "$PO_DIR/gh-fail-from" ] && [ "$po_n" -ge "$(cat "$PO_DIR/gh-fail-from")" ]; then echo "HTTP 403: API rate limit exceeded" >&2; return 1; fi
  case "$*" in
    *check-runs*) awk -F'\t' 'NF >= 2 { print $1 "\t" $2 "\t1" }' "$PO_DIR/checks" ;;
    *commits/*statuses*) [ ! -f "$PO_DIR/statuses-fail" ] || return 1; case "$*" in *'"CI passed"'*) cat "$PO_DIR/ci-passed-states" 2>/dev/null ;; *) cat "$PO_DIR/states" 2>/dev/null ;; esac ;;
    *"pulls/"*created_at*) cat "$PO_DIR/created-at" 2>/dev/null || true ;;
    *"pulls/"*"head.ref"*"head.sha"*) cat "$PO_DIR/batch-head" 2>/dev/null || printf 'batch-2026-12-04-020000\tbatch0\tmarked\n' ;;
    *"pulls/"*"state"*"head.sha"*"mergeable_state"*) printf 'open\thead0\tclean\n' ;;
    *pulls/*merged*) echo false ;;
    *"pulls/"*"--jq .head.sha"*) echo head0 ;;
    *"issues?labels=ci-red"*) cat "$PO_DIR/red-main" 2>/dev/null || true ;;
  esac
  return 0
}
gh_write() { printf 'gh_write %s\n' "$*" >> "$PO_DIR/calls"; [ ! -f "$PO_DIR/merge-sha" ] || cat "$PO_DIR/merge-sha"; }
gitb() {
  [ "$1" != -C ] || shift 2
  case "$1" in
    merge-base) echo base0 ;;
    diff) [ ! -f "$PO_DIR/diff-fails" ] || return 1
      case "$*" in *"origin/main..."*|*" base0 head0"*) cat "$PO_DIR/files" ;; *origin/main*) cat "$PO_DIR/main-files" 2>/dev/null || true ;; esac ;;
    show) case "$*" in *origin/main:*) cat "$PO_DIR/rules" ;; *) cat "$PO_DIR/batch-rules" 2>/dev/null || cat "$PO_DIR/rules" ;; esac ;;
    rev-parse) echo main0 ;;
  esac
  return 0
}
pr_field() {
  case "$2" in
    1) echo maya/beds-timer ;; 2) echo head0 ;; 3) echo "Water the rooftop beds on a timer" ;; 5) echo MERGEABLE ;;
    8) cat "$PO_DIR/labels" 2>/dev/null || true ;;
  esac
}
pr_held() { [ ! -f "$PO_DIR/held" ] || echo "held for the builder to read"; }
folder_blocks() { :; }; migration_blocks() { :; }; release_blocks() { :; }; ahead_blocks() { :; }; fetch_base() { return 0; }
diff_names_quiet_filter() { printf '%s\n' "$1"; }; main_wait_state() { echo green; }; required_on() { echo passed; }
known_heal() { :; }; record_flaky() { :; }; wait_quiet_main() { :; }; ci_dispatch() { :; }; serial_landed_note() { :; }
settle_merged() { :; }; rate_stop() { :; }; main_gate_now() { :; }; deploy_if_due() { :; }; ready_others() { :; }
update_inflight_block() { :; }; latest_run() { :; }; update_inflight_record() { :; }; sync_worktree() { :; }; generated_refresh() { :; }
main_red_issue() { cat "$PO_DIR/red-main" 2>/dev/null || true; }; queue_note_post() { :; }; tidy_worktree() { :; }; batch_proves() { return 1; }
# The request road: the requests file is the open requests; answers are said and kept, as requests_answer does.
requests_road_set() { req_road=issue; req_issue=""; }; requests_open() { cat "$PO_DIR/requests" 2>/dev/null || true; }
rule_issues_file() { :; }; rush_order() { :; }; rush_next_order() { :; }; rush_asked_note() { :; }; rush_tick() { :; }
rush_chain() { :; }; rush_proof() { :; }; rush_count() { echo 1; }; rush_deploy_after() { :; }; pr_rollup() { echo green; }
requests_classes() { if [ "$1" = 12 ]; then echo app; else echo docs; fi; }; held_reason() { :; }; rush_step() { :; }; worktree_of() { :; }; requests_live_members() { :; }
# The open batches' look (queue/open-batches.sh, run for real in the sandbox): a batch is in its run while the file
# batch-in-run exists.
batch_open_gate() { [ ! -f "$PO_DIR/batch-in-run" ] || { echo "A batch is in its full run (#40)"; return 1; }; }

if [ -n "${PO_MODE:-}" ]; then
  case "${1:-}" in
    --batch)
      shift; [ "${1:-}" != --base ] || shift 2
      printf 'batch %s only=%s held-ok=%s\n' "$*" "${QUEUE_RUSH_ONLY:-}" "${QUEUE_HELD_OK:-}" >> "$PO_DIR/calls"
      for po_p in "$@"; do printf '#%s merged via batch #41\n' "$po_p"; done
      exit 0 ;;
    --serial)
      if [ -n "${PO_SERIAL_RECORD:-}" ]; then printf 'serial %s\n' "$*" >> "$PO_DIR/calls"; cat "$PO_DIR/serial-out" 2>/dev/null || true; exit 0; fi
      set -e; shift; because=$1; shift; prs=$*; queue_serial ;;
    --unproven)
      set -e; shift; because=$1; shift; serial_unproven=" $*"; serial_unproven_batch; echo "rc $?" ;;
    --red)
      set -e; shift; batch_failed_test() { :; }; batch_failed_why() { echo "the beds test failed"; }; red_batch_main_cause() { :; }
      batch_red batch-2026-12-04-020000 "$(printf '12\tWater the rooftop beds on a timer')" '' ;;
    --request)
      set -e; PO_SERIAL_RECORD=1; export PO_SERIAL_RECORD; requests_tick_body "$2"
      echo "after: $(cat "$flaky_dir/requests.after" 2>/dev/null | tr '\n' ' ')done: $(cat "$flaky_dir/requests.done" 2>/dev/null | tr '\n' ' ')" ;;
  esac
fi

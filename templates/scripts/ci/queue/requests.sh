#!/bin/sh
# Requests to the queue: land this next, land now, hold, take out, release.
# Sourced by scripts/ci/merge-queue.sh; functions only.

# --- Requests to the queue: land this next, hold this, take it out ---
# A person, their agent or the dashboard's helper asks; the queue honours
# the request at the ticks it already wakes on (each drain round's start,
# each two-minute hold, each two minutes of a batch's run), so a request
# takes effect within two minutes. Read through the service road when this
# machine is connected, else as comments in a fixed form on the Merge queue
# issue. A request never merges red: "land this next" runs --serial and
# nothing else. Bounded, never fatal: a request that cannot be read is said
# once and the queue goes on without it.
req_road=""; req_id=""; req_token=""; req_issue=""
[ ! -f "$here/queue/rule-issues.sh" ] || . "$here/queue/rule-issues.sh"; [ ! -f "$here/queue/approve.sh" ] || . "$here/queue/approve.sh"
[ ! -f "$here/queue/pause.sh" ] || . "$here/queue/pause.sh"; [ ! -f "$here/queue/pause-look.sh" ] || . "$here/queue/pause-look.sh"; [ ! -f "$here/queue/release-note.sh" ] || . "$here/queue/release-note.sh"; [ ! -f "$here/queue/answer.sh" ] || . "$here/queue/answer.sh"; [ ! -f "$here/queue/line-off.sh" ] || . "$here/queue/line-off.sh"
requests_road_set() {
  # Asked at each tick: an identity token lives only minutes (service-auth.sh).
  [ -n "${QUEUE_SERVICE_AUTH_LOADED:-}" ] || { . "$here/service-auth.sh"; QUEUE_SERVICE_AUTH_LOADED=1; }
  req_road=issue
  if service_sign_in; then req_token=$sv_token; req_id=$sv_id; req_road=service; fi
  return 0
}

# requests_open: the open requests, one "id kind pr asked_by reason" a line. A read that fails leaves the flag
# requests.unread, so the tick never takes "could not read" for "nothing asked" (it then leaves every rush as it is).
requests_open() {
  rm -f "$flaky_dir/requests.unread" 2>/dev/null || true
  case "$req_road" in
    service)
      if ro_raw=$(printf 'Authorization: Bearer %s\n' "$req_token" | curl -s -f --max-time 5 -H @- "${SIPNSHIP_URL:-https://sipnship.dev}/v1/repos/$req_id/queue/requests/open" 2>/dev/null); then
        printf '%s' "$ro_raw" | tr -d '\r'; [ -z "$ro_raw" ] || echo
      else
        : > "$flaky_dir/requests.unread" 2>/dev/null || true
        [ -f "$flaky_dir/requests.unreachable" ] || { say "Requests to the queue could not be read from SipNShip; going on without them." >&2; : > "$flaky_dir/requests.unreachable" 2>/dev/null || true; }
      fi ;;
    issue)
      [ -n "$req_issue" ] || req_issue=$(cat "$flaky_dir/requests.issue" 2>/dev/null || true); if [ -z "$req_issue" ]; then
        req_issue=$(gh api "repos/{owner}/{repo}/issues?labels=queue&state=all&per_page=20" --jq '[.[] | select(.title == "Merge queue")] | .[0].number // empty' 2>/dev/null) || { : > "$flaky_dir/requests.unread" 2>/dev/null || true; return 0; }
        req_issue=$(printf '%s' "$req_issue" | tr -d '\r'); [ -z "$req_issue" ] || printf '%s\n' "$req_issue" > "$flaky_dir/requests.issue" 2>/dev/null || true
      fi
      [ -n "$req_issue" ] || return 0
      # Only a one-line comment in the exact form, whose author is the one it names.
      ro_raw=$(gh api "repos/{owner}/{repo}/issues/$req_issue/comments?per_page=100&since=$(iso_utc $(( $(date +%s) - 2 * 86400 )))" \
        --jq '.[] | select((.body | test("[\r\n]")) | not) | "\(.id)\t\(.user.login)\t\(.body)"' 2>/dev/null) || { : > "$flaky_dir/requests.unread" 2>/dev/null || true; return 0; }
      printf '%s\n' "$ro_raw" | tr -d '\r' \
        | while IFS="$tab" read -r ro_id ro_login ro_body; do
          ro_l=$(request_from_comment "$ro_id" "$ro_body")
          [ -n "$ro_l" ] || continue
          [ "$(printf '%s' "$ro_l" | cut -f4)" = "$ro_login" ] || continue
          printf '%s\n' "$ro_l"
        done ;;
  esac
  return 0
}

# requests_stands PR: its labels, a \001, then its text, as they are now; nothing when it cannot be read.
requests_stands() { gh api "repos/{owner}/{repo}/pulls/$1" --jq '([.labels[].name] | join("\n")) + "\u0001" + ((.body // "") | gsub("\r"; ""))' 2>/dev/null || true; }

# requests_waiting MEMBERS: a batch is being built, which reads no requests
# for as long as its members take. So a land request hears what it waits on
# rather than look stuck; the drain's next tick lands it.
requests_waiting() {
  [ -z "${QUEUE_IN_REQUEST:-}" ] || return 0
  requests_road_set
  requests_waiting_on "$(requests_open)" "$1" "$(cat "$flaky_dir/requests.done" 2>/dev/null)" | while IFS="$tab" read -r rw_id rw_kind rw_pr rw_out; do
    requests_answer "$rw_id" "$rw_kind" "$rw_pr" "$rw_out"
  done
  return 0
}

# requests_closed KIND SHA: how a request on a closed pull request ends. A
# batch's member shows closed, not merged, once it is on main: that landed.
requests_closed() {
  case "$1" in land-next|land-now) ;; *) echo not-open; return 0 ;; esac
  gitb fetch -q origin "$base" 2>/dev/null || true
  if [ -n "$2" ] && gitb merge-base --is-ancestor "$2" "origin/$base" 2>/dev/null; then echo landed; else echo not-open; fi
}

requests_classes() { classify_paths "$(pr_files_of "$1" "$(pr_field "$1" 2)")" "$rules"; }

# requests_live_members: the changes carried by an open batch that is in its full run, one "member<TAB>batch" a line.
# Nothing when none is, and nothing when the batches could not be read: a failed read is never "carried" (#5092).
requests_live_members() {
  turn_open_batches
  [ "${in_run:-}" != unread ] || return 0
  for rl_b in $(printf '%s\n' "${turn_batches:-}" | tr -d '\r'); do
    [ "$(turn_batch_live "$rl_b")" = live ] || continue
    for rl_m in $(batch_members "$(gh api "repos/{owner}/{repo}/pulls/$rl_b" --jq 'if .state == "open" then (.body // "") else "" end' 2>/dev/null)"); do
      printf '%s\t%s\n' "$rl_m" "$rl_b"
    done
  done
  return 0
}

# requests_drop_carried LINES: a land request for a change an open batch in its full run already carries is answered
# "already-landing" and changes nothing: the batch is never closed, nor a new one cut, for its own member (#5092).
# The requests that stay are written, one a line, to $flaky_dir/requests.kept.
requests_drop_carried() {
  rc_kept="$flaky_dir/requests.kept"; : > "$rc_kept" 2>/dev/null || true
  rc_have=""; printf '%s\n' "$1" | grep -qE '^[^	]*	land-(next|now)	' && rc_have=$(requests_live_members)
  printf '%s\n' "$1" | while IFS= read -r rc_line; do
    [ -n "$rc_line" ] || continue
    rc_id=$(printf '%s' "$rc_line" | cut -f1); rc_kind=$(printf '%s' "$rc_line" | cut -f2); rc_pr=$(printf '%s' "$rc_line" | cut -f3)
    case "$rc_kind" in
      land-next|land-now) # the requests this sets aside
        if [ -n "$rc_have" ] && ! grep -qx "$rc_id" "$flaky_dir/requests.done" 2>/dev/null; then
          rc_in=$(printf '%s\n' "$rc_have" | awk -F'\t' -v p="$rc_pr" '$1 == p { print $2; exit }')
          # A member of the batch this very run is building keeps its own answers (landed, red, left for later).
          case " $(tr '\n' ' ' < "$flaky_dir/batch.members" 2>/dev/null) " in *" $rc_pr "*) rc_in="" ;; esac
          if [ -n "$rc_in" ]; then
            say "request: #$rc_pr is already landing, in batch #$rc_in whose run is going; the request changes nothing."
            requests_answer "$rc_id" "$rc_kind" "$rc_pr" already-landing
            continue
          fi
        fi ;;
    esac
    printf '%s\n' "$rc_line" >> "$rc_kept" 2>/dev/null || true
  done
  return 0
}

# rt_at STEP: the step the tick is at, kept in a file so a failure names it
# even when it happens inside the loop's own shell.
rt_at() { printf '%s' "$1" > "$flaky_dir/requests.step" 2>/dev/null || true; }

# requests_tick WHERE: honour the open requests, and never stop the drain.
# The body runs in its own shell under set -e; a failure in it is said with
# the step it was at and the drain goes on to the open pull requests. A
# failed tick with requests open is remembered (requests.open) for the
# drain's one retry.
requests_tick() {
  [ -z "${QUEUE_IN_REQUEST:-}" ] || return 0
  rt_e=no; case $- in *e*) rt_e=yes; set +e ;; esac
  ! command -v line_off_say >/dev/null 2>&1 || line_off_say; rt_at "starting" # every pass says an off line and why (queue/line-off.sh)
  (
    set -e
    trap 'rt_rc=$?; if [ "$rt_rc" -ne 0 ]; then say "Requests could not be read through: $(cat "$flaky_dir/requests.step" 2>/dev/null) (exit $rt_rc); the drain goes on to the open pull requests."; : > "$flaky_dir/requests.failed" 2>/dev/null || true; fi' EXIT
    requests_tick_body "$1"
  )
  [ "$rt_e" != yes ] || set -e
  return 0
}

# requests_tick_body WHERE: WHERE is "drain" between rounds, or "batch"
# while a batch's full run is in flight.
requests_tick_body() {
  rt_at "signing in to the road (requests_road_set)"
  requests_road_set
  [ "$req_road" != none ] || return 0
  # Project-rule requests are filed as issues between rounds (spec 016).
  rt_at "filing rule requests (rule_issues_file)"
  [ "$1" != drain ] || rule_issues_file
  rt_at "reading the open requests (requests_open)"
  rt_lines=$(requests_open)
  # Unread is not "nothing asked": every rush, pause and restart stays as it was until a read succeeds.
  [ ! -f "$flaky_dir/requests.unread" ] || return 0
  [ "$1" != drain ] || requests_unbatched # "after the batch" only while there is one (queue/answer.sh)
  # Where the builder approves each landing, the builder's press is kept on the change itself, so every later run sees it.
  if [ -n "$rt_lines" ] && approval_asked; then rt_at "keeping the builder's yes on the change (requests_approve)"; requests_approve "$rt_lines"; fi
  # A land request on a held or paused change is answered and dropped before anything is stopped for a rush (#3897).
  if [ -n "$rt_lines" ] && command -v requests_drop_held >/dev/null 2>&1; then
    rt_at "setting aside land requests on held or paused changes (requests_drop_held)"
    requests_drop_held "$rt_lines"
    rt_lines=$(cat "$flaky_dir/requests.kept" 2>/dev/null || true)
  fi
  # A land request for a change a running batch already carries is answered and set aside first (#5092).
  if [ -n "$rt_lines" ]; then
    rt_at "setting aside land requests on changes a running batch carries (requests_drop_carried)"
    requests_drop_carried "$rt_lines"
    rt_lines=$(cat "$flaky_dir/requests.kept" 2>/dev/null || true)
  fi
  # A rush reserves the machines first, at the very tick it is read.
  rt_at "reading the rush order (rush_order)"
  rt_rush=$(rush_order "$rt_lines" "$(cat "$flaky_dir/requests.done" 2>/dev/null)")
  rt_next=$(rush_next_order "$rt_lines" "$(cat "$flaky_dir/requests.done" 2>/dev/null)"); rush_asked_note "$rt_lines"
  rt_at "reserving the machines for a rush (rush_tick)"
  rush_tick "$rt_rush" "$rt_next"
  [ -n "$rt_lines" ] || return 0
  # Open requests are known: a drain that fails from here on is retried once.
  : > "$flaky_dir/requests.open" 2>/dev/null || true
  # No batch record yet is no batch: tr on a missing file would end the drain.
  rt_at "reading the batch's members (batch.members)"
  rt_members=$({ cat "$flaky_dir/batch.members" 2>/dev/null || true; } | tr '\n' ' ')
  printf '%s\n' "$rt_lines" | while IFS="$tab" read -r rq_id rq_kind rq_pr rq_by rq_why; do
    [ -n "$rq_id" ] || continue
    grep -qx "$rq_id" "$flaky_dir/requests.done" 2>/dev/null && continue
    rt_at "honouring request $rq_id, $rq_kind #$rq_pr (requests_tick_body)"
    if [ "$rq_kind" = deploy-now ]; then requests_deploy_now "$rq_id" "$rq_by"; continue; fi
    rq_state=$(gh api "repos/{owner}/{repo}/pulls/$rq_pr" --jq '"\(.state)\t\(.head.sha)\t\(.mergeable_state // "")"' 2>/dev/null | tr -d '\r')
    [ -n "$rq_state" ] || continue
    rq_rest=${rq_state#*	}; rq_sha=${rq_rest%%	*}
    if [ "${rq_state%%	*}" != open ]; then requests_answer "$rq_id" "$rq_kind" "$rq_pr" "$(requests_closed "$rq_kind" "$rq_sha")"; continue; fi
    case "$rq_kind" in
      hold)
        gh_write api -X POST "repos/{owner}/{repo}/issues/$rq_pr/labels" -f "labels[]=queue:hold" >/dev/null 2>&1 && { requests_answer "$rq_id" hold "$rq_pr" held; ! command -v record_by >/dev/null 2>&1 || record_by hold.by "$rq_pr" "$rq_by	$rq_why"; } ;;
      pause|resume) requests_pause "$rq_id" "$rq_kind" "$rq_pr" "$rq_by" ;;
      release)
        # The one release: the hold comes off wherever it is written, its labels and the "Queue: hold" line in
        # its own text, and "released" is said only when none is left (#2514).
        rq_stood=""; ! approval_asked || rq_stood=$(requests_stands "$rq_pr")
        for rq_lab in queue:hold hold; do gh_write api -X DELETE "repos/{owner}/{repo}/issues/$rq_pr/labels/$rq_lab" >/dev/null 2>&1 || true; done
        rq_body=$(gh api "repos/{owner}/{repo}/pulls/$rq_pr" --jq '(.body // "") | gsub("\r"; "")' 2>/dev/null || true)
        if [ -n "$(held_reason queue:approved "$rq_body")" ]; then
          rq_new=$(hold_line_stripped "$rq_body")
          gh_write api -X PATCH "repos/{owner}/{repo}/pulls/$rq_pr" -f body="$rq_new" >/dev/null 2>&1 || true
        fi
        ! approval_asked || requests_release_yes "$rq_pr" "$rq_stood"
        rq_now=$(requests_stands "$rq_pr")
        [ -n "$rq_now" ] || continue
        rq_out=$(release_outcome "${rq_now%%$(printf '\001')*}" "${rq_now#*$(printf '\001')}")
        if [ "$rq_out" = released ]; then
          ! command -v record_by >/dev/null 2>&1 || record_by hold.by "$rq_pr"
          queue_note_post "$rq_pr" "$(release_note "$rq_by")" >/dev/null 2>&1 || true
        fi
        requests_answer "$rq_id" release "$rq_pr" "$rq_out" ;;
      drop)
        if [ -f "$here/../worktrees.sh" ] && rq_closed=$(sh "$here/../worktrees.sh" close "$rq_pr" "Taken out of the queue at the request of $rq_by: $rq_why" 2>/dev/null); then
          printf '%s\n' "$rq_closed" | grep -E '^(removed|git let go)' || true
          requests_answer "$rq_id" drop "$rq_pr" dropped
        fi ;;
      land-next|land-now)
        rq_conf=""; [ "$(mergeable_word "${rq_rest#*	}")" = CONFLICTING ] && rq_conf=yes
        rq_batch=no; rq_over=no
        case " $rt_members " in *" $rq_pr "*) continue ;; esac
        # Never past a hold: a change held for the builder to read is landed only by the builder letting it land
        # (the hold goes), never by a land request, whoever asked. A second guard beside the service's own refusal.
        rq_hold=$(gh api "repos/{owner}/{repo}/pulls/$rq_pr" --jq '([.labels[].name] | join("\n")) + "\u0001" + ((.body // "") | gsub("\r"; ""))' 2>/dev/null || true)
        if rq_held=$(held_reason "${rq_hold%%$(printf '\001')*}" "${rq_hold#*$(printf '\001')}") && [ -n "$rq_held" ]; then
          say "request: not landing #$rq_pr, it is $(held_phrase "$rq_held"); $rq_by's ${rq_kind#land-} request is answered \"$(held_answer_words "$rq_held")\""
          requests_answer "$rq_id" "$rq_kind" "$rq_pr" "$(held_answer "$rq_held")"
          continue
        fi
        # Asked for an hour and not landed: the request ends with one answer, never repeated each pass (#5092).
        if [ "$(rush_overdue "$rq_pr")" = yes ]; then requests_answer "$rq_id" "$rq_kind" "$rq_pr" timed-out; continue; fi
        # A rush has the machines alone: a Land next, already green, goes straight after it.
        if [ "$rq_kind" = land-next ] && [ -n "$(printf '%s' "$rt_rush" | tr -d ' \n')" ]; then requests_answer "$rq_id" land-next "$rq_pr" after-drain; continue; fi
        # The chain: behind another rush one it waits on its test head; once
        # those ahead have landed, a green test head of the same tree is
        # its result, and it merges with no further run.
        rq_ahead=$(rush_chain "$rt_rush" | awk -F'\t' -v p="$rq_pr" '$1 == p { print $2 }')
        rq_proof=""; [ -n "$rq_ahead" ] || rq_proof=$(rush_proof "$rq_pr" "$rq_sha")
        case "$(rush_step "$(pr_rollup "$rq_sha")" "$rq_conf" "$rq_ahead" "${rq_proof%%	*}" "$(printf '%s' "$rq_proof" | cut -f2)")" in
          chain) continue ;;
          proven)
            say "request: landing #$rq_pr next on its test head's green run, as $rq_by asked${rq_why:+ ($rq_why)}"
            rq_out=$(QUEUE_CHAIN_PROVEN=yes QUEUE_IN_DRAIN=1 QUEUE_IN_REQUEST=1 sh "$0" --serial --base "$base" --because "landing next at the request of $rq_by" "$rq_pr" 2>&1 | tee -a "$log_file") || true; printf '%s\n' "$rq_out"
            rm -f "$flaky_dir/pr-$rq_pr.tsv" 2>/dev/null
            if [ "$(gh api "repos/{owner}/{repo}/pulls/$rq_pr" --jq .merged 2>/dev/null)" = true ]; then requests_answer "$rq_id" "$rq_kind" "$rq_pr" landed; elif [ -n "$(request_refused "$rq_out" "$rq_pr")" ]; then requests_answer "$rq_id" "$rq_kind" "$rq_pr" refused; fi
            continue ;;
        esac
        if [ "$1" = batch ] && [ -n "$(printf '%s' "$rt_members" | tr -d ' ')" ]; then
          rq_batch=yes
          rq_over=$(classes_overlap "$(requests_classes "$rq_pr")" "$(for rq_m in $rt_members; do requests_classes "$rq_m"; echo; done)")
        fi
        case "$(land_next_step "$(pr_rollup "$rq_sha")" "$rq_conf" "$rq_batch" "$rq_over" "$(required_on "$rq_sha")")" in
          red) requests_answer "$rq_id" "$rq_kind" "$rq_pr" red ;;
          conflicts) requests_answer "$rq_id" "$rq_kind" "$rq_pr" conflicts ;;
          after-batch) requests_answer "$rq_id" "$rq_kind" "$rq_pr" next-after-batch ;;
          # Not green when the queue looked: left out this tick, never silently
          # (#2757). A step, not an end: still open, it is read fresh next tick
          # and lands on its own once its checks pass.
          # A change whose checks never ran would wait for good: they are started, and the answer says so (#5190).
          wait) if requests_never_ran "$rq_pr" "$rq_sha"; then requests_answer "$rq_id" "$rq_kind" "$rq_pr" checks-started
            else requests_answer "$rq_id" "$rq_kind" "$rq_pr" not-green; fi ;;
          serial-now)
            if [ "$rq_kind" = land-next ]; then
              # Land next goes into the next batch, at its front: the round that follows
              # this tick takes it first with whatever else is ready (rush_round_pick), one
              # run for all of them (#3697). Nothing lands here.
              :
            elif [ "$(rush_count "$rt_rush")" -ge 2 ]; then
              # Land now on several: one batch of only them, landed by the round (rush_round_pick), never one after another.
              :
            elif [ "$(prove_once_on "$rules")" = yes ] && { [ "$1" = batch ] || ! batch_open_gate cut >/dev/null 2>&1; }; then
              # Proven once (#3863): it would land as a batch of its own, and none opens while another batch is in its
              # run (this tick runs inside its wait, or a batch an earlier run opened is still in its run).
              requests_answer "$rq_id" "$rq_kind" "$rq_pr" own-batch
            elif [ "$(prove_once_on "$rules")" = yes ] && red_suspects | grep -qx "$rq_pr	$rq_sha"; then
              # Its batch went red on this very commit: answered red once, never run again until a new commit.
              requests_answer "$rq_id" "$rq_kind" "$rq_pr" batch-red
            else
              say "request: landing #$rq_pr now, as $rq_by asked${rq_why:+ ($rq_why)}"
              rq_before=$(gitb ls-remote origin "refs/heads/$base" 2>/dev/null | cut -f1 || true)
              rq_out=$(QUEUE_IN_DRAIN=1 QUEUE_IN_REQUEST=1 sh "$0" --serial --base "$base" --because "landing now at the request of $rq_by" "$rq_pr" 2>&1 | tee -a "$log_file") || true; printf '%s\n' "$rq_out"
              rm -f "$flaky_dir/pr-$rq_pr.tsv" 2>/dev/null
              if [ "$(gh api "repos/{owner}/{repo}/pulls/$rq_pr" --jq .merged 2>/dev/null)" = true ] || printf '%s\n' "$rq_out" | grep -q "^#$rq_pr merged via batch"; then requests_answer "$rq_id" "$rq_kind" "$rq_pr" landed; rush_deploy_after "$rq_before" "$rq_pr"; elif [ -n "$(request_refused "$rq_out" "$rq_pr")" ]; then requests_answer "$rq_id" "$rq_kind" "$rq_pr" refused
              # Its batch of one went red, or dropped it for a red check: answered once (#3863), not started again for this commit.
              elif [ "$(prove_once_on "$rules")" = yes ] && printf '%s\n' "$rq_out" | grep -qE "^#$rq_pr dropped: .*went red|^The batch run is not green"; then requests_answer "$rq_id" "$rq_kind" "$rq_pr" batch-red
              # Its batch stopped before merging, on the checkout's own type-check: answered once, not tried every tick.
              elif [ "$(prove_once_on "$rules")" = yes ] && printf '%s\n' "$rq_out" | grep -q "^Nothing was dropped for it\."; then requests_answer "$rq_id" "$rq_kind" "$rq_pr" queue-stopped; fi
            fi ;;
          *) : ;;
        esac ;;
    esac
  done
  return 0
}

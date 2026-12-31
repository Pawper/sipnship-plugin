#!/bin/sh
# Glue for queue/rules-red.sh (#4373): what a change proven red leaves, the stack hold and the stop. Sourced by
# scripts/ci/merge-queue.sh; functions only.
#
# Every drain reads the same record, on GitHub, never a file in its own checkout (a drain runs on whichever machine
# is free, and the checkout's clean removes .scratch/): actions/checkout cleans ignored files, so the older
# suspects.tsv held nothing from one drain to the next. Its refs are under refs/queue/ like the lock:
#   refs/queue/redhold/PR            points at the head commit the change was proven red at; it is held while its
#                                    head is that commit, so a push frees it with no bookkeeping.
#   refs/queue/redrun/MAIN/FP-STAMP  one per red batch, pointing at main's commit; the count is the refs under main's
#                                    commit with the open changes' code FP, so a landing (main moves) or a push
#                                    (FP changes) starts it over. A release deletes them.
# And so a failure that does not happen twice holds nobody (#5470, red_again):
#   refs/queue/redat/PR/HEAD         points at the commit of the newest red batch that carried PR at HEAD.
#   refs/queue/redasked/RUN          the failed jobs of run RUN, of that batch, were asked to run again, once.
#   refs/queue/redfree/PR/HEAD       what failed passed then, so PR is no longer held at HEAD.
# The local files stay only as a cache (suspects.tsv, said once).

# red_refs KIND: "ref<TAB>sha" for every ref under refs/queue/KIND/.
red_refs() {
  gh api "repos/{owner}/{repo}/git/matching-refs/queue/$1/" --jq '.[] | "\(.ref)\t\(.object.sha)"' 2>/dev/null | tr -d '\r' || true
}

# red_ref_drop REF: delete a ref (REF as refs/queue/...).
red_ref_drop() { gh_write api -X DELETE "repos/{owner}/{repo}/git/${1}" >/dev/null 2>&1 || true; }

# red_heads: the open changes' heads, "number<TAB>sha", one REST read; the queue's own batches are not changes.
red_heads() {
  gh api "repos/{owner}/{repo}/pulls?state=open&per_page=100" --jq "$QUEUE_BATCH_JQ"'.[] | select(is_batch | not) | "\(.number)\t\(.head.sha)"' 2>/dev/null | tr -d '\r' || true
}

# red_tested_head PR: the head of PR that the red batch tested, never the one it has now: a fix pushed while the red
# was being worked out is not what failed (#7042). From the batch's own merge of PR; where this batch does not carry it
# (a half's sibling named after a wake), from the mark its red batch left (refs/queue/redat/PR/HEAD); else its head now.
red_tested_head() {
  rth=$(red_batch_head "$1")
  [ -n "$rth" ] || rth=$(red_refs redat | cut -f1 | awk -F/ -v n="$1" '$4 == n { print $5; exit }')
  [ -n "$rth" ] || rth=$(red_head_now "$1")
  printf '%s\n' "$rth"
}

# red_batch_head PR: the head of PR the batch at batch_sha merged, or nothing.
red_batch_head() {
  [ -n "${batch_sha:-}" ] || return 0
  [ "${#batch_sha}" -ne 40 ] || git cat-file -e "$batch_sha^{commit}" 2>/dev/null || gitb fetch -q origin "$batch_sha" 2>/dev/null || true
  gitb log --merges -n 1 --grep="^Merge PR #$1 into batch-" --format=%P "$batch_sha" 2>/dev/null | awk '{ print $2 }' || true
}

# red_head_now PR: PR's head commit as GitHub has it now.
red_head_now() { gh api "repos/{owner}/{repo}/pulls/$1" --jq .head.sha 2>/dev/null | tr -d '\r' || true; }

# red_remote_hold PR SHA: PR is held while its head is SHA, for every drain.
red_remote_hold() {
  # A change freed at this commit and blamed again, by a later batch, is held again.
  ! red_refs redfree | cut -f1 | grep -qxF "refs/queue/redfree/$1/$2" || red_ref_drop "refs/queue/redfree/$1/$2"
  rrh_cur=$(red_refs redhold | awk -F'\t' -v r="refs/queue/redhold/$1" '$1 == r { print $2 }')
  [ "$rrh_cur" != "$2" ] || return 0
  [ -z "$rrh_cur" ] || red_ref_drop "refs/queue/redhold/$1"
  # Written, then read back; a write that did not take is tried once more, and said when it still did not, so a hold
  # is never told to the builder that the next drain cannot read (#4759).
  for rrh_try in 1 2; do
    gh_write api -X POST "repos/{owner}/{repo}/git/refs" -f ref="refs/queue/redhold/$1" -f sha="$2" >/dev/null 2>&1 || true
    [ "$(red_refs redhold | awk -F'\t' -v r="refs/queue/redhold/$1" '$1 == r { print $2 }')" != "$2" ] || return 0
  done
  echo "The hold on #$1 could not be recorded on GitHub; this queue's own list keeps it for now." >&2
  return 0
}

# red_unheld PRS: the members of a batch of two or more without the changes proven red at their current head
# (refs/queue/redhold, the local cache): such a change is never batched with others until it is pushed again,
# whichever path built the batch (a drain's list, a half, the rest after a culprit, a chain kept on a note).
# A batch of one is left as it is: that is the retry alone. Reads the head of each held member over REST.
red_unheld() {
  ru_n=$(printf '%s\n' $1 | grep -c .) || true
  ru_sus=$(red_suspects)
  if [ "${ru_n:-0}" -lt 2 ] || [ -z "$ru_sus" ]; then printf '%s\n' $1; return 0; fi
  for ru_pr in $1; do
    ru_at=$(printf '%s\n' "$ru_sus" | awk -F'\t' -v n="$ru_pr" '$1 == n { print $2 }')
    if [ -n "$ru_at" ]; then
      ru_cur=$(gh api "repos/{owner}/{repo}/pulls/$ru_pr" --jq .head.sha 2>/dev/null | tr -d '\r') || ru_cur=""
      if [ -n "$ru_cur" ] && printf '%s\n' "$ru_at" | grep -qx "$ru_cur"; then
        echo "#$ru_pr is left out of this batch: it was proven red at its current commit, and waits for a new push." >&2
        continue
      fi
    fi
    printf '%s\n' "$ru_pr"
  done
}

# red_suspects: "number<TAB>head" of every held change, from GitHub and from this checkout's cache, without
# those whose failed part has since passed when run again (red_again).
red_suspects() {
  rs_held=$({ cat "$flaky_dir/suspects.tsv" 2>/dev/null || true; red_refs redhold | sed 's|^refs/queue/redhold/||'; } | awk -F'\t' 'NF >= 2 && !s[$0]++')
  [ -n "$rs_held" ] || return 0
  red_again "$rs_held" >&2 || true
  red_pair_free "$rs_held" >&2 || true
  rs_free=$(red_refs redfree | awk -F'\t' '{ n = split($1, p, "/"); print p[n-1] "\t" p[n] }')
  printf '%s\n' "$rs_held" | grep -vxF -e "$rs_free" || true
}

# red_batch_mark MEMBERS: the batch at batch_sha went red; say on GitHub that it is the newest red batch of each
# member, so a member that is held can have what failed there run again. Also clears what is left of changes no
# longer open.
red_batch_mark() {
  [ -n "${batch_sha:-}" ] || return 0
  rmk_heads=$(red_heads)
  [ -n "$rmk_heads" ] || return 0
  # What the batch merged for each member, read once.
  rmk_tested=$(for rmk_pr in $1; do printf '%s\t%s\n' "$rmk_pr" "$(red_batch_head "$rmk_pr")"; done)
  for rmk_ref in $({ red_refs redat; red_refs redfree; red_refs redwith; } | cut -f1); do
    rmk_pr=${rmk_ref#refs/queue/red*/}; rmk_pr=${rmk_pr%%/*}
    if ! printf '%s\n' "$rmk_heads" | cut -f1 | grep -qx "$rmk_pr"; then red_ref_drop "$rmk_ref"; continue; fi
    case "$rmk_ref" in refs/queue/redat/*|refs/queue/redwith/*) case " $1 " in *" $rmk_pr "*) red_ref_drop "$rmk_ref" ;; esac ;; esac
  done
  for rmk_pr in $1; do
    rmk_head=""; ! printf '%s\n' "$rmk_heads" | cut -f1 | grep -qx "$rmk_pr" || rmk_head=$(printf '%s\n' "$rmk_tested" | awk -F'\t' -v n="$rmk_pr" '$1 == n && $2 != "" { print $2 }')
    [ -n "$rmk_head" ] || rmk_head=$(printf '%s\n' "$rmk_heads" | awk -F'\t' -v n="$rmk_pr" '$1 == n { print $2 }') # not found in the batch: its head now
    [ -z "$rmk_head" ] || gh_write api -X POST "repos/{owner}/{repo}/git/refs" -f ref="refs/queue/redat/$rmk_pr/$rmk_head" -f sha="$batch_sha" >/dev/null 2>&1 || true
    # Who it was red with (#6919): the other members, by number in the ref's name, pointing at this head, so a change
    # dropped from a batch it clashed in is tried again once one of them has landed.
    rmk_with=$(printf '%s\n' $1 | grep -vx "$rmk_pr" | sort -n | tr '\n' '-' | sed 's/-$//')
    [ -z "$rmk_head" ] || [ -z "$rmk_with" ] || gh_write api -X POST "repos/{owner}/{repo}/git/refs" -f ref="refs/queue/redwith/$rmk_pr/$rmk_with" -f sha="$rmk_head" >/dev/null 2>&1 || true
  done
  rmk_live=$(red_refs redat | cut -f2)
  red_refs redasked | while IFS="$(printf '\t')" read -r rmk_ref rmk_sha; do
    printf '%s\n' "$rmk_live" | grep -qx "$rmk_sha" || red_ref_drop "$rmk_ref"
  done
  return 0
}

# red_again HELD: for each held change ("number<TAB>head") still at that head, ask once for what failed on its red
# batch to run again, and free the change when it has passed. Never waits: a later look reads the result. One look
# a round.
red_again() {
  # The local cache folder, as keep.sh names it: a drain that reached here without it would write "/red-again.looked" (#5948).
  flaky_dir=${flaky_dir:-${QUEUE_DIR:-.scratch/queue}}; mkdir -p "$flaky_dir" 2>/dev/null || true
  ra_mark="$$ ${round:-0}"
  [ "$(cat "$flaky_dir/red-again.looked" 2>/dev/null)" != "$ra_mark" ] || return 0
  printf '%s' "$ra_mark" > "$flaky_dir/red-again.looked" 2>/dev/null || true
  ra_at=$(red_refs redat)
  [ -n "$ra_at" ] || return 0
  ra_now=$(printf '%s\n' "$1" | grep -xF -e "$(red_heads)" || true)
  for ra_row in $(printf '%s\n' "$ra_now" | tr '\t' '/'); do
    ra_sha=$(printf '%s\n' "$ra_at" | awk -F'\t' -v r="refs/queue/redat/$ra_row" '$1 == r { print $2 }')
    [ -n "$ra_sha" ] || continue
    [ "$(red_again_batch "$ra_sha")" != passed ] || red_free "${ra_row%/*}" "${ra_row#*/}"
  done
  return 0
}

# red_again_parts < statuses, newest first, as "NAME<TAB>STATE<TAB>ADDRESS": "STATE<TAB>RUN", from its newest word,
# of each part of the line's checks that ever failed there. Pure.
red_again_parts() {
  tr -d '\r' | awk -F'\t' '
    $1 ~ /^CI part: / {
      if (!($1 in st)) { st[$1] = $2; u = $3; sub(/#.*/, "", u); sub(/^.*\/actions\/runs\//, "", u); run[$1] = u; o[++n] = $1 }
      if ($2 == "failure") f[$1] = 1 }
    END { for (i = 1; i <= n; i++) if (o[i] in f) print st[o[i]] "\t" run[o[i]] }'
}

# red_again_batch SHA: "passed" when what failed on the red batch at SHA has since passed; else nothing, having
# asked once for it to run again. On the line that is each failed part's own run; without it, the batch's own run.
red_again_batch() {
  rab_parts=$(gh api "repos/{owner}/{repo}/commits/$1/statuses?per_page=100" --jq '.[] | [.context, .state, (.target_url // "")] | @tsv' 2>/dev/null | red_again_parts) || return 0
  if [ -n "$rab_parts" ]; then
    if ! printf '%s\n' "$rab_parts" | cut -f1 | grep -qvx success; then echo passed; return 0; fi
    for rab_id in $(printf '%s\n' "$rab_parts" | awk -F'\t' '$1 == "failure" && $2 ~ /^[0-9]+$/ { print $2 }' | sort -u); do red_again_ask "$rab_id" "$1"; done
    return 0
  fi
  rab_run=$(gh api "repos/{owner}/{repo}/actions/workflows/${QUEUE_CI_WORKFLOW:-ci.yml}/runs?head_sha=$1&event=pull_request&per_page=1" --jq '.workflow_runs[0] // empty | "\(.id) \(.status) \(.conclusion)"' 2>/dev/null | tr -d '\r') || return 0
  rab_id=${rab_run%% *}
  case "$rab_run" in *" completed "*) ;; *) return 0 ;; esac
  if red_refs redasked | cut -f1 | grep -qxF "refs/queue/redasked/$rab_id"; then
    case "$rab_run" in *" success") echo passed ;; esac
    return 0
  fi
  case "$rab_run" in *" success") return 0 ;; esac
  # Only a failed job of its own is worth running again; the summary failing alone says nothing.
  gh api "repos/{owner}/{repo}/actions/runs/$rab_id/jobs?per_page=100" --jq '.jobs[] | select(.conclusion == "failure" or .conclusion == "timed_out") | .name' 2>/dev/null | tr -d '\r' | grep -qvxF "${QUEUE_SUMMARY_CHECK:-CI passed}" || return 0
  red_again_ask "$rab_id" "$1"
}

# red_again_ask RUN SHA: run RUN's failed jobs again, once ever: the mark is written first, and GitHub refuses a
# second one, so two queues never both ask. A refused ask takes the mark back, to be tried at a later look.
red_again_ask() {
  gh_write api -X POST "repos/{owner}/{repo}/git/refs" -f ref="refs/queue/redasked/$1" -f sha="$2" >/dev/null 2>&1 || return 0
  if gh_write api -X POST "repos/{owner}/{repo}/actions/runs/$1/rerun-failed-jobs" >/dev/null 2>&1; then
    echo "Running what failed on a red batch once more (run $1), in case it does not fail twice." >&2
  else red_ref_drop "refs/queue/redasked/$1"; fi
  return 0
}

# red_free PR HEAD [NOTE]: what failed passed when run again (or, with NOTE, the change it was red with has landed): PR is
# no longer held, here or anywhere, and is told.
red_free() {
  gh_write api -X POST "repos/{owner}/{repo}/git/refs" -f ref="refs/queue/redfree/$1/$2" -f sha="$2" >/dev/null 2>&1 || return 0
  red_ref_drop "refs/queue/redhold/$1"
  for rf_file in "$flaky_dir/suspects.tsv" "$flaky_dir/red-batches.tsv"; do
    [ -f "$rf_file" ] || continue
    awk -F'\t' -v p="$1" -v h="$2" '!($1 == p && $2 == h)' "$rf_file" > "$rf_file.new" 2>/dev/null && mv "$rf_file.new" "$rf_file"
  done
  echo "#$1 is no longer held: what failed passed when it was run again." >&2
  queue_note_post "$1" "${3:-What failed passed when it was run again, so this change is no longer set aside. It goes into a later batch with no new push.}
<!-- merge-queue:red-freed $2 -->" >/dev/null 2>&1 || true
}

# red_streak_note: a top-level batch went red for its members' reasons; count it. A half of a halving is one
# search for a member, never counted again.
red_streak_note() {
  [ -z "${QUEUE_HALVING:-}" ] || return 0
  rsn_main=$(git rev-parse -q --verify "origin/${base:-main}" 2>/dev/null) || return 0
  gh_write api -X POST "repos/{owner}/{repo}/git/refs" -f ref="refs/queue/redrun/$rsn_main/$(red_fingerprint "$(red_heads)")-$(date +%s)$$" -f sha="$rsn_main" >/dev/null 2>&1 || true
}

# red_streak_check: at a drain round's start. Ends 1, having said so once, when the queue must make no batch.
# QUEUE_RED_RELEASE=1 is a person's release; QUEUE_RED_LIMIT sets the number (default 3).
red_streak_check() {
  rsc_refs=$(red_refs redrun)
  [ -n "$rsc_refs" ] || return 0
  rsc_main=$(git rev-parse -q --verify "origin/${base:-main}" 2>/dev/null) || return 0
  rsc_fp=$(red_fingerprint "$(red_heads)")
  # Refs of an older main belong to a landing that has happened: gone.
  for rsc_old in $(printf '%s\n' "$rsc_refs" | cut -f1 | grep -v "^refs/queue/redrun/$rsc_main/" || true); do red_ref_drop "$rsc_old"; done
  rsc_n=$(printf '%s\n' "$rsc_refs" | cut -f1 | grep -c "^refs/queue/redrun/$rsc_main/$rsc_fp-" || true)
  rsc_rel=no; [ -z "${QUEUE_RED_RELEASE:-}" ] || rsc_rel=yes
  case "$(red_streak_gate "$rsc_n" "$rsc_main" "$rsc_main" "$rsc_fp" "$rsc_fp" "${QUEUE_RED_LIMIT:-3}" "$rsc_rel")" in
    reset) for rsc_old in $(printf '%s\n' "$rsc_refs" | cut -f1); do red_ref_drop "$rsc_old"; done; rm -f "$flaky_dir/red-stop.said" 2>/dev/null; return 0 ;;
    stop)
      [ "$(cat "$flaky_dir/red-stop.said" 2>/dev/null)" = "$rsc_fp" ] || { say "round ${round:-1}: $(red_stop_say "$rsc_n")"; printf '%s' "$rsc_fp" > "$flaky_dir/red-stop.said" 2>/dev/null || true; }
      return 1 ;;
  esac
  return 0
}

# red_told PR MARK: whether PR already carries a note with MARK, the hidden line the note ends with.
red_told() { gh api "repos/{owner}/{repo}/issues/$1/comments?per_page=100" --jq '.[].body' 2>/dev/null | grep -qF -- "$2"; }

# red_hold PR WHY: a change proven red: its card says so, once per head commit (the note carries the commit).
red_hold() {
  rh_sha=$(red_tested_head "$1")
  rh_now=$(red_head_now "$1")
  if [ -n "$rh_now" ] && [ -n "$rh_sha" ] && [ "$rh_now" != "$rh_sha" ]; then
    # Pushed since the batch was tested: nothing waits for another push, and the note says so instead.
    rh_mark="<!-- merge-queue:red-pushed-since $rh_sha -->"
    red_told "$1" "$rh_mark" || queue_note_post "$1" "The tests failed on an earlier version of this change. It has been updated since, so it goes into the next batch. Nothing more is needed.
$rh_mark" >/dev/null 2>&1 || true
    return 0
  fi
  rh_mark="<!-- merge-queue:red $rh_sha${batch_sha:+ batch $batch_sha} -->"
  red_told "$1" "$rh_mark" && return 0
  queue_note_post "$1" "$(red_held_say "$2")
$rh_mark" >/dev/null 2>&1 || true
}

# red_stack_drop LISTED: LISTED (the drain's rows) without the changes stacked on a held-back change, each told
# once. Reads the commits of the listed changes only while something is held.
red_stack_drop() {
  # A held change that has been pushed again is no longer held, and neither is what stands on its old commit.
  rsd_heads=$(red_heads)
  rsd_sus=$(red_suspects | grep -xF "$rsd_heads" || true)
  [ -n "$rsd_sus" ] || { printf '%s\n' "$1"; return 0; }
  rsd_rows=$(printf '%s\n' "$1" | awk -F'\t' 'NF { print $1 }' | while read -r rsd_pr; do
    printf '%s\t%s\n' "$rsd_pr" "$(gh api "repos/{owner}/{repo}/pulls/$rsd_pr/commits?per_page=100" --jq '[.[].sha] | join(" ")' 2>/dev/null | tr -d '\r')"
  done)
  rsd_st=$(red_stacked "$rsd_rows" "$rsd_sus")
  if [ -z "$rsd_st" ]; then printf '%s\n' "$1"; return 0; fi
  while IFS="$(printf '\t')" read -r rsd_n rsd_on; do
    [ -n "$rsd_n" ] || continue
    rsd_mark="<!-- merge-queue:red-stack $rsd_on -->"
    red_told "$rsd_n" "$rsd_mark" && continue
    rsd_title=$(gh api "repos/{owner}/{repo}/pulls/$rsd_on" --jq .title 2>/dev/null | tr -d '\r') || true
    queue_note_post "$rsd_n" "$(red_stacked_say "${rsd_title:-the change it builds on}")
$rsd_mark" >/dev/null 2>&1 || true
  done <<EOF
$rsd_st
EOF
  drop_members "$1" "$(printf '%s\n' "$rsd_st" | cut -f1)"
}

# batch_body_failed BRANCH: succeeds, saying so, when the only steps that failed in the batch's latest run read the
# pull request's own text (a body rule): the batch's own description is wrong, not main and not a member, so the caller
# holds no member, counts no red batch and opens no red-main issue (#7073).
batch_body_failed() {
  bbf_run=$(latest_run "$1"); bbf_id=${bbf_run%%	*}
  [ -n "$bbf_id" ] || return 1
  bbf_steps=$(gh api "repos/{owner}/{repo}/actions/runs/$bbf_id/jobs?per_page=100" --jq '.jobs[] | select(.conclusion == "failure") | .steps[]? | select(.conclusion == "failure") | .name' 2>/dev/null | tr -d '\r')
  [ "$(red_body_rule "$bbf_steps")" = yes ] || return 1
  echo "The batch's own description failed a check ($(printf '%s' "$bbf_steps" | tr '\n' ';' | sed 's/;$//')); main and its members are not the cause. Nothing merged; no member is held and no red-main issue is opened."
}

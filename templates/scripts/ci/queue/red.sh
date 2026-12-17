#!/bin/sh
# Glue for queue/rules-red.sh (#4373): what a change proven red leaves, the stack hold and the stop. Sourced by
# scripts/ci/merge-queue.sh; functions only.
#
# Every drain reads the same record, on GitHub, never a file in its own checkout (a drain runs on whichever machine
# is free, and the checkout's clean removes .scratch/): actions/checkout cleans ignored files, so the older
# suspects.tsv held nothing from one drain to the next. Two kinds of ref, under refs/queue/ like the lock:
#   refs/queue/redhold/PR            points at the head commit the change was proven red at; it is held while its
#                                    head is that commit, so a push frees it with no bookkeeping.
#   refs/queue/redrun/MAIN/FP-STAMP  one per red batch, pointing at main's commit; the count is the refs under main's
#                                    commit with the open changes' code FP, so a landing (main moves) or a push
#                                    (FP changes) starts it over. A release deletes them.
# The local files stay only as a cache (suspects.tsv, said once).

# red_refs KIND: "ref<TAB>sha" for every ref under refs/queue/KIND/.
red_refs() {
  gh api "repos/{owner}/{repo}/git/matching-refs/queue/$1/" --jq '.[] | "\(.ref)\t\(.object.sha)"' 2>/dev/null | tr -d '\r' || true
}

# red_ref_drop REF: delete a ref (REF as refs/queue/...).
red_ref_drop() { gh_write api -X DELETE "repos/{owner}/{repo}/git/${1}" >/dev/null 2>&1 || true; }

# red_heads: the open changes' heads, "number<TAB>sha", one REST read; the queue's own batches are not changes.
red_heads() {
  gh api "repos/{owner}/{repo}/pulls?state=open&per_page=100" --jq '.[] | select((.body // "") | (contains("<!-- merge-queue:batch -->") or startswith("One integration run for the pull requests below")) | not) | "\(.number)\t\(.head.sha)"' 2>/dev/null | tr -d '\r' || true
}

# red_remote_hold PR SHA: PR is held while its head is SHA, for every drain.
red_remote_hold() {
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

# red_suspects: "number<TAB>head" of every held change, from GitHub and from this checkout's cache.
red_suspects() {
  { cat "$flaky_dir/suspects.tsv" 2>/dev/null || true; red_refs redhold | sed 's|^refs/queue/redhold/||'; } | awk -F'\t' 'NF >= 2 && !s[$0]++'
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
  rh_sha=$(gh api "repos/{owner}/{repo}/pulls/$1" --jq .head.sha 2>/dev/null | tr -d '\r') || true
  rh_mark="<!-- merge-queue:red $rh_sha -->"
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

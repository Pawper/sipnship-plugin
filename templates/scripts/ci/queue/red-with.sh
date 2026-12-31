#!/bin/sh
# The changes a dropped change was red with, and trying it again once one of them has landed (#6919). Sourced by
# scripts/ci/merge-queue.sh beside queue/red.sh; functions only.

# red_with PR HEAD: the numbers of the changes PR was red with at HEAD (its newest red batch's other members), space apart.
red_with() {
  red_refs redwith | awk -F'\t' -v r="refs/queue/redwith/$1/" -v h="$2" 'index($1, r) == 1 && $2 == h { n = split($1, p, "/"); gsub("-", " ", p[n]); print p[n]; exit }'
}

# red_with_names PR HEAD: those changes by title, for the note a dropped change gets: "Title" (#N), "Title" (#M). Nothing when unknown.
red_with_names() {
  rwn_out=""
  for rwn_p in $(red_with "$1" "$2"); do
    rwn_t=$(gh api "repos/{owner}/{repo}/pulls/$rwn_p" --jq .title 2>/dev/null | tr -d '\r') || rwn_t=""
    rwn_out="${rwn_out:+$rwn_out, }\"${rwn_t:-change $rwn_p}\" (#$rwn_p)"
  done
  printf '%s' "$rwn_out"
}

# red_with_say PR: red_with_names for PR's current head; what a dropped change's note says it was red with, "" when unknown.
red_with_say() {
  rws_head=$(red_tested_head "$1")
  [ -z "$rws_head" ] || red_with_names "$1" "$rws_head"
}

# red_pair_free HELD: HELD is "number<TAB>head" lines. A change dropped from a red batch because it went red with others
# is tried again by itself once one of them has landed, with nobody pushing (#6919): the clash is then on main, so what
# failed may be gone. It is no longer held, so the next round brings it up to date with main and gives it its checks;
# green, it joins the next batch, and red, that red is its own and its agent is sent as for any red change. The cost is
# one more full run in a batch it shares with others, a few machine minutes; the wait for a push that has nothing to
# fix has no end. Reads only the refs of held changes; a change not held or not open costs nothing.
red_pair_free() {
  rpf_tab=$(printf '\t')
  rpf_heads=$(red_heads); [ -n "$rpf_heads" ] || return 0
  while IFS="$rpf_tab" read -r rpf_pr rpf_head; do
    [ -n "$rpf_pr" ] || continue
    printf '%s\n' "$rpf_heads" | grep -qxF "$rpf_pr$rpf_tab$rpf_head" || continue
    rpf_with=$(red_with "$rpf_pr" "$rpf_head"); [ -n "$rpf_with" ] || continue
    for rpf_p in $rpf_with; do
      rpf_st=$(gh api "repos/{owner}/{repo}/pulls/$rpf_p" --jq '"\(.state) \(.merged) \(.title)"' 2>/dev/null | tr -d '\r') || rpf_st=""
      case "$rpf_st" in
        "closed true "*)
          red_free "$rpf_pr" "$rpf_head" "\"${rpf_st#closed true }\" (#$rpf_p), the change this one was red with, has landed, so this change is tried again by itself: it is brought up to date with main and given its checks, and joins the next batch when they pass. Nobody needs to push."
          for rpf_ref in $(red_refs redwith | cut -f1 | grep "^refs/queue/redwith/$rpf_pr/" || true); do red_ref_drop "$rpf_ref"; done
          break ;;
      esac
    done
  done <<EOF
$1
EOF
  return 0
}

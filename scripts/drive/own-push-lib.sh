#!/bin/sh
# When a change was last pushed by whoever builds it (specs/025-drive-wake, #6867). The queue brings a red change up to
# main with a merge GitHub itself makes; counting that as a push made a red change read as worked on for twenty minutes
# after every bring-up, so no fix was ever owed. Sourced by fix-owed.sh; reads only.

# own_commit N: "SHA<TAB>EPOCH" of the change's newest commit that is no merge.
own_commit() {
  gh api "repos/{owner}/{repo}/pulls/$1/commits?per_page=100" --jq '.[] | select((.parents | length) < 2) | "\(.sha)\t\(.commit.committer.date | fromdateiso8601)"' 2>/dev/null | tr -d '\r' | tail -n 1
}

# pushed_at N SHA: when the change was last pushed, in epoch seconds: its head commit's time, except where the head is
# a merge GitHub made of main into it (the queue's bring-up), when it is the time of its newest commit of its own.
pushed_at() {
  pa=$(gh api "repos/{owner}/{repo}/commits/$2" --jq '[(.commit.committer.date | fromdateiso8601), (.parents | length), (.committer.login // "")] | @tsv' 2>/dev/null | tr -d '\r')
  if [ "$(printf '%s\n' "$pa" | awk -F'\t' '$2 + 0 >= 2 && $3 == "web-flow" { print "yes" }')" = yes ]; then
    pa_own=$(own_commit "$1" | cut -f2)
    case "$pa_own" in ''|*[!0-9]*) ;; *) echo "$pa_own"; return 0 ;; esac
  fi
  printf '%s\n' "$pa" | cut -f1
}

# own_red N: true when the queue said this change's red is its own (red_own_note) and it has no newer commit of its own.
own_red() {
  or_said=$(gh api "repos/{owner}/{repo}/issues/$1/comments?$(comments_page $1)" --jq '.[].body' 2>/dev/null | tr -d '\r' | sed -n 's/.*<!-- merge-queue:own-red \([0-9a-fA-F]*\) -->.*/\1/p')
  [ -n "$or_said" ] || return 1
  printf '%s\n' "$or_said" | grep -qx "$(own_commit "$1" | cut -f1)"
}

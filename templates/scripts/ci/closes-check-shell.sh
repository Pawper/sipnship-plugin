#!/bin/sh
# Fail when a pull request does not close an issue, names a leftover that is
# not an open issue, names a leftover whose own body repeats the closed
# issue's title or "What done looks like" lines, or names a leftover that is
# itself already a leftover of something else. One change closes its issue;
# anything it leaves undone becomes a new issue filed before the change
# lands, named on a line of the body, written exactly: "Leftover: #M".
# Closed always means the whole ask landed. A change that builds only a first
# piece of an issue closes nothing: it says "Part of #N: <what is still to
# build>" and #N stays open (#6088). A change may close an issue only when it builds what the issue's
# "What done looks like" asks: naming the same ask again as a leftover is
# not building less of it, it is building none of it (#2399). A leftover
# whose own body already carries a "Leftover:" line is not the original ask
# either; filing a further leftover of it only compounds the chain without
# building anything, so the fix is to reopen what it traces back to, or keep
# building it directly, never a third issue asking the same thing again.
# Usage: PR_BODY="..." sh scripts/ci/closes-check.sh
#   ISSUE_STATE_CMD (tests) names a command that prints an issue's state
#   (open, closed, unverified or nothing) for the number it is given.
#   ISSUE_TITLE_CMD (tests) names a command that prints an issue's title for
#   the number it is given.
#   ISSUE_BODY_CMD (tests) names a command that prints an issue's body for
#   the number it is given.
#   ISSUE_CLOSED_CMD (tests) names a command that prints, for the number it
#   is given, "<closed_at> <state_reason> <pr|issue>" of a closed one.
#   COMMIT_MESSAGES_CMD (tests) names a command that prints the messages of the
#   pull request's commits, one a line, for the stray closing-word check (#4118).
#   ISSUE_LABELS_CMD (tests) names a command that prints an issue's labels, comma separated.
#   PR_OPENED_AT (tests) is when this pull request opened; in CI it is read
#   from the pull request named by GITHUB_REF (refs/pull/N/merge).
# A leftover that was open when the change opened and has since been built
# and closed as completed (by another change, while this one waited to land)
# is the rule's purpose met, not a failure (#3018). It costs one more read,
# made only for a closed leftover; if it cannot be read, the check fails as
# before.
rules_lib="$(dirname "$0")/rules-lib.sh"
if [ -f "$rules_lib" ]; then . "$rules_lib"; if rule_skip one-change-closes-its-issue; then exit 0; fi; fi
body=$(printf '%s\n' "${PR_BODY:-}" | tr -d '\r')

no_credential() { [ -z "${GH_TOKEN:-}" ] && [ -z "${GITHUB_TOKEN:-}" ]; }
issue_state() {
  if [ -n "${ISSUE_STATE_CMD:-}" ]; then $ISSUE_STATE_CMD "$1"; return; fi
  # No credential (the local pre-push run unsets it on purpose): cannot verify.
  no_credential && { echo unverified; return; }
  gh api "repos/${GITHUB_REPOSITORY:-{owner\}/{repo\}}/issues/$1" --jq .state 2>/dev/null
}
# A user's report is closed by a change only on a line saying it answered it (spec 035).
issue_labels() {
  if [ -n "${ISSUE_LABELS_CMD:-}" ]; then $ISSUE_LABELS_CMD "$1"; return; fi
  [ -z "${ISSUE_STATE_CMD:-}" ] || return 0
  no_credential && return
  gh api "repos/${GITHUB_REPOSITORY:-{owner\}/{repo\}}/issues/$1" --jq '[.labels[].name] | join(",")' 2>/dev/null
}
issue_title() {
  if [ -n "${ISSUE_TITLE_CMD:-}" ]; then $ISSUE_TITLE_CMD "$1"; return; fi
  no_credential && return
  gh api "repos/${GITHUB_REPOSITORY:-{owner\}/{repo\}}/issues/$1" --jq .title 2>/dev/null
}
issue_body() {
  if [ -n "${ISSUE_BODY_CMD:-}" ]; then $ISSUE_BODY_CMD "$1"; return; fi
  no_credential && return
  gh api "repos/${GITHUB_REPOSITORY:-{owner\}/{repo\}}/issues/$1" --jq .body 2>/dev/null
}
# The lines of a "What done looks like" (or "What done would look like") section, trimmed to its
# own heading's bounds, so two issues asking the same thing word for word are told apart from two
# that merely share a heading.
what_done_lines() {
  printf '%s\n' "$1" | tr -d '\r' | awk '
    /^(#+[ \t]*)?What done/ { grab = 1; next }
    grab && /^#+[ \t]/ { grab = 0 }
    grab { print }'
}

# When this pull request opened, read only when a leftover is closed.
pr_opened_at() {
  if [ -n "${PR_OPENED_AT:-}" ]; then echo "$PR_OPENED_AT"; return; fi
  no_credential && return
  pr_num=${GITHUB_REF#refs/pull/}; pr_num=${pr_num%%/*}
  case "$pr_num" in ''|*[!0-9]*) return ;; esac
  gh api "repos/${GITHUB_REPOSITORY:-{owner\}/{repo\}}/pulls/$pr_num" --jq .created_at 2>/dev/null
}
issue_closed_info() {
  if [ -n "${ISSUE_CLOSED_CMD:-}" ]; then $ISSUE_CLOSED_CMD "$1"; return; fi
  no_credential && return
  gh api "repos/${GITHUB_REPOSITORY:-{owner\}/{repo\}}/issues/$1" --jq '"\(.closed_at) \(.state_reason) \(if .pull_request then "pr" else "issue" end)"' 2>/dev/null
}
# Succeeds when leftover $1 was closed as completed after this change opened.
built_since_opened() {
  info=$(issue_closed_info "$1"); opened=$(pr_opened_at)
  [ -n "$info" ] && [ -n "$opened" ] || return 1
  set -- $info
  [ "$3" = issue ] && [ "$2" = completed ] && [ "$1" \> "$opened" ]
}

fail=0
closes_list=$(printf '%s\n' "$body" | sed -n 's/^[[:space:]]*\(closes\|fixes\|resolves\)[[:space:]]\+#\([0-9][0-9]*\).*/\2/Ip')
# "Part of #N: <what is still to build>": only a first piece is built, so #N stays open (#6088).
parts_list=$(printf '%s\n' "$body" | sed -n 's/^[[:space:]]*part of #\([0-9][0-9]*\):[[:space:]]*[^[:space:]].*/\1/Ip')
# The update the queue opens for a newer release has no issue behind it (spec 048): its branch and its line say so.
update=""
if printf '%s\n' "${GITHUB_HEAD_REF:-}" | grep -qE '^template-sync(-[0-9.]+)?$' && printf '%s\n' "$body" | grep -qE '^[[:space:]]*Plugin update: *[0-9]+\.[0-9]+\.[0-9]+[[:space:]]*$'; then update=yes; fi
# The queue's own batch is known by its marker and its branch together (#5616); a batch of only first pieces may carry
# no closing line, so it is not failed for that (#7073).
batch=""
if printf '%s\n' "${GITHUB_HEAD_REF:-}" | grep -qE '^(batch-[0-9]{4}-|rush-[0-9]+-on-)' && printf '%s\n' "$body" | grep -qE '<!-- merge-queue:(batch|rush) -->|^One integration run for the pull requests below'; then batch=yes; fi
if [ -z "$closes_list$parts_list$update$batch" ]; then
  echo "This pull request closes no issue. One change closes its issue: add a line to the body, written exactly so: Closes #N. If only a first piece of the ask is built, leave the issue open and write this line instead: Part of #N: what is still to build. If the main ask is built and something small is left, file a new issue for it and add the line Leftover: #M. A Refs line, or a Part of line that does not say what is still to build, does not count." >&2
  fail=1
fi

# The messages of this pull request's commits (COMMIT_MESSAGES_CMD in tests; in CI read from the pull request).
commit_messages() {
  if [ -n "${COMMIT_MESSAGES_CMD:-}" ]; then $COMMIT_MESSAGES_CMD; return; fi
  no_credential && return
  cm_num=${GITHUB_REF#refs/pull/}; cm_num=${cm_num%%/*}
  case "$cm_num" in ''|*[!0-9]*) return ;; esac
  gh api "repos/${GITHUB_REPOSITORY:-{owner\}/{repo\}}/pulls/$cm_num/commits?per_page=100" --jq '.[] | .commit.message | gsub("\n"; " / ")' 2>/dev/null
}
# A commit with a closing word for an issue the description does not close would close that issue when the
# change lands, though the description says the change does not build all of it (#4118).
if [ -n "$closes_list$parts_list" ]; then
  stray=$(commit_messages | tr -d '\r' | grep -oiE '\b(close[sd]?|fix(es|ed)?|resolve[sd]?)[: ]+#[0-9]+' | grep -oE '[0-9]+' | sort -un | while read -r sn; do
    printf '%s\n' "$closes_list" | grep -qx "$sn" || echo "$sn"
  done)
  for sn in $stray; do
    echo "A commit of this pull request carries a closing word for #$sn, which the description does not close, so landing it would close #$sn. Reword that commit to say Refs #$sn or nothing, or add the line Closes #$sn to the description if this change builds all of it." >&2
    fail=1
  done
fi

if ! printf '%s\n' "$body" | grep -qiE '^[[:space:]]*Feedback:[[:space:]]*answered,[[:space:]]*[^[:space:]]'; then
  for c in $closes_list; do
    case ",$(issue_labels "$c" | tr -d '\r' | tr 'A-Z' 'a-z')," in
      *,state:from-users,*) echo "#$c is a report from a user of your app, which is never work by itself. If this change answers it, add a line to the body, written exactly so: Feedback: answered, <why>. If it does not, take the closing line out." >&2; fail=1 ;;
    esac
  done
fi

# A batch carries its members' lines, so one change's Part of may sit beside another's Closes: Closes wins.
for n in $parts_list; do
  ! printf '%s\n' "$closes_list" | grep -qx "$n" || continue
  state=$(issue_state "$n")
  if [ "$state" = unverified ]; then
    echo "Part of #$n not checked here (no credential for a network call); CI checks it on the pull request."
  elif [ "$state" != open ] && ! { [ "$state" = closed ] && built_since_opened "$n"; }; then
    echo "Part of #$n: #$n is not an open issue (${state:-not found}). The line names the issue this change leaves open; name an open one, or write Closes #N for the issue this change builds." >&2
    fail=1
  fi
done

for n in $(printf '%s\n' "$body" | sed -n 's/^[[:space:]]*Leftover: *#\([0-9][0-9]*\).*/\1/p'); do
  state=$(issue_state "$n")
  if [ "$state" = unverified ]; then
    echo "Leftover: #$n not checked here (no credential for a network call); CI checks it on the pull request."
    continue
  elif [ "$state" = closed ] && built_since_opened "$n"; then
    echo "Leftover: #$n has been built since this change opened, so what it left undone is done."
    continue
  elif [ "$state" != open ]; then
    echo "Leftover: #$n is not an open issue (${state:-not found}). File the issue for what this change leaves undone before the pull request lands, then name it on the line Leftover: #M." >&2
    fail=1
    continue
  fi
  mbody=$(issue_body "$n")
  lchain=$(printf '%s\n' "$mbody" | sed -n 's/^[[:space:]]*Leftover: *#\([0-9][0-9]*\).*/\1/p' | head -n 1)
  if [ -n "$lchain" ]; then
    echo "Leftover: #$n is itself a leftover (its own body names Leftover: #$lchain), so it is not the original ask. Reopen the issue it traces back to, or keep building #$n directly; a leftover of a leftover compounds the chain without building anything." >&2
    fail=1
    continue
  fi
  mtitle=$(issue_title "$n")
  msection=$(what_done_lines "$mbody")
  for c in $closes_list; do
    ctitle=$(issue_title "$c")
    if [ -n "$mtitle" ] && [ -n "$ctitle" ] && [ "$mtitle" = "$ctitle" ]; then
      echo "Leftover: #$n repeats the exact title of #$c, which this pull request closes. A change may close an issue only when it builds what the issue's \"What done looks like\" asks; the real ask stays undone until it is built. Build it, or leave #$c open instead of filing the same ask again." >&2
      fail=1
      continue
    fi
    csection=$(what_done_lines "$(issue_body "$c")")
    if [ -n "$msection" ] && [ -n "$csection" ] && [ "$msection" = "$csection" ]; then
      echo "Leftover: #$n repeats #$c's own \"What done looks like\" lines word for word. A change may close an issue only when it builds what those lines ask; build the real ask, or leave #$c open instead of filing the same ask again." >&2
      fail=1
    fi
  done
done

# A line of a "What done looks like" section, with its own "- " bullet marker dropped, one per line (#2453).
what_done_bullets() {
  printf '%s\n' "$(what_done_lines "$1")" | sed -n 's/^[[:space:]]*-[[:space:]]\+//p'
}

# A pull request that builds part of an issue without closing it names which line, word for word:
# "Built #N: <the line>" (also read the same way from a later comment, by the service). A line with
# no text, or one that matches none of #N's own lines once #N is readable, fails (#2453, D7).
built_tab=$(printf '\t')
built_out=$(printf '%s\n' "$body" | sed -n 's/^[[:space:]]*Built #\([0-9][0-9]*\):[[:space:]]*\(.*\)$/\1'"$built_tab"'\2/p' | while IFS="$built_tab" read -r n text; do
  [ -n "$n" ] || continue
  if [ -z "$text" ]; then
    echo "FAIL:Built #$n: names no line; say exactly which line of its \"What done looks like\" this change built, word for word."
    continue
  fi
  bstate=$(issue_state "$n")
  if [ "$bstate" = unverified ]; then
    echo "Built #$n not checked here (no credential for a network call); CI checks it on the pull request."
    continue
  fi
  if ! what_done_bullets "$(issue_body "$n")" | grep -qxF "$text"; then
    echo "FAIL:Built #$n: \"$text\" matches none of #$n's own \"What done looks like\" lines; quote the line word for word."
  fi
done)
if [ -n "$built_out" ]; then
  printf '%s\n' "$built_out" | sed 's/^FAIL://' >&2
  printf '%s\n' "$built_out" | grep -q '^FAIL:' && fail=1
fi

[ "$fail" = 0 ] && echo "Closes check passed."
exit "$fail"

#!/bin/sh
# "I approve each landing" (spec 009, "The builder approves each landing"): keeps the builder's press on the change
# as the label "queue:approved", which held_reason reads. Sourced by queue/requests.sh; functions only.

# requests_approve LINES: every open request to land, "id<TAB>kind<TAB>pr<TAB>by<TAB>reason" a line, puts the label
# on its change, once for each request. A request left as a comment on the Merge queue issue counts only from
# someone who may write to the repository, since anyone may be able to comment.
requests_approve() {
  printf '%s\n' "$1" | while IFS="$tab" read -r ra_id ra_kind ra_pr ra_by ra_why; do
    case "$ra_kind" in land-next | land-now) ;; *) continue ;; esac
    ! grep -qx "$ra_id" "$flaky_dir/requests.done" "$flaky_dir/approved.done" 2>/dev/null || continue
    if [ "${req_road:-}" = issue ]; then
      ra_may=$(gh api "repos/{owner}/{repo}/collaborators/$ra_by/permission" --jq .permission </dev/null 2>/dev/null | tr -d '\r') || ra_may=""
      case "$ra_may" in admin | maintain | write) ;; *) continue ;; esac
    fi
    gh_write api -X POST "repos/{owner}/{repo}/issues/$ra_pr/labels" -f "labels[]=queue:approved" </dev/null >/dev/null 2>&1 || continue
    printf '%s\n' "$ra_id" >> "$flaky_dir/approved.done"
  done
  return 0
}

# requests_release_yes PR STOOD: what a release says about the yes. STOOD is the change as it was before
# (requests_stands). On a held change it is "Let it land", which is a yes; on one that was not held it is Cancel,
# which takes the yes back.
requests_release_yes() {
  [ -n "$2" ] || return 0
  if [ -n "$(held_reason "$(printf 'queue:approved\n%s' "${2%%$(printf '\001')*}")" "${2#*$(printf '\001')}")" ]; then
    gh_write api -X POST "repos/{owner}/{repo}/issues/$1/labels" -f "labels[]=queue:approved" >/dev/null 2>&1 || true
  else
    gh_write api -X DELETE "repos/{owner}/{repo}/issues/$1/labels/queue:approved" >/dev/null 2>&1 || true
  fi
}

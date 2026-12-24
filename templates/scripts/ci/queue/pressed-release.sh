#!/bin/sh
# A change pressed "Start this next" to the released part goes out in a release the moment it lands (#5682): the batch
# that carries it moves the release version itself, so the landing is tagged like any release, with no release change of
# its own to wait in line. The released part is the folder of QUEUE_RELEASE_TAG_FILE (default plugin/package.json), and
# only where a workflow runs on its tags; "releaseOn": "ask" in .claude/deploy.json leaves every release to a person.
# Sourced by scripts/ci/merge-queue.sh beside queue/choose.sh; functions only. Every function is safe under set -e.

# pressed_from_comments LINES: the issues whose "Start this next" request stands, one a line. LINES are the drive
# issue's comments, "login<TAB>body" a line, oldest first. A request counts in its exact form, left by the person it
# names or by the app; a later "cancelled" answer ends it. Pure.
pressed_from_comments() {
  printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' '
    $2 ~ /^Queue request: start-next #[0-9]+ by [A-Za-z0-9][A-Za-z0-9-]*(: .*)?$/ {
      split($2, w, " "); n = w[4]; who = w[6]; sub(/^#/, "", n); sub(/:$/, "", who)
      if ($1 == who || $1 ~ /\[bot\]$/) asked[n] = 1
      next
    }
    $2 ~ /^Queue answer: start-next #[0-9]+: cancelled$/ { n = $2; sub(/^Queue answer: start-next #/, "", n); sub(/:.*/, "", n); delete asked[n] }
    END { for (n in asked) print n }'
}

# pressed_issues: the standing presses, read from the drive issue (QUEUE_DRIVE_ISSUE, else the open one labeled
# "drive"). Nothing when there is none or it cannot be read.
pressed_issues() {
  pi_n=${QUEUE_DRIVE_ISSUE:-$(gh api "repos/{owner}/{repo}/issues?labels=drive&state=open&per_page=1" --jq '.[0].number // empty' 2>/dev/null | tr -dc '0-9')}
  [ -n "$pi_n" ] || return 0
  pressed_from_comments "$(gh api --paginate "repos/{owner}/{repo}/issues/$pi_n/comments?per_page=100" \
    --jq '.[] | select(.body | test("^Queue (request|answer): start-next #")) | "\(.user.login)\t\(.body | split("\n")[0])"' 2>/dev/null || true)"
  return 0
}

# pressed_release_file: the file whose version a release moves, or nothing where this project's queue releases nothing
# by itself: no such file, no workflow on its tags, or releases left to a person.
pressed_release_file() {
  pf_file=${QUEUE_RELEASE_TAG_FILE:-plugin/package.json}
  [ -f "$pf_file" ] && [ "$(release_tag_wanted "$(cat .github/workflows/*.yml 2>/dev/null)" "${QUEUE_RELEASE_TAG_PREFIX:-plugin-v}")" = yes ] || return 0
  [ "$(release_on "$(cat .claude/deploy.json 2>/dev/null)")" != ask ] || return 0
  printf '%s\n' "$pf_file"
}

# pressed_release_owed PRS: succeeds, printing the first such number, when one of PRS changes the released part and
# closes a pressed issue. A change that must run on its own is left to land as it does, never sent into a batch.
pressed_release_owed() {
  po_file=$(pressed_release_file)
  [ -n "$po_file" ] || return 1
  po_dir=$(dirname "$po_file")
  po_asked=""; po_read=""
  for po_pr in $1; do
    po_names=$(gh api --paginate "repos/{owner}/{repo}/pulls/$po_pr/files?per_page=100" --jq '.[].filename' 2>/dev/null | tr -d '\r')
    [ -n "$po_names" ] || continue
    [ "$po_dir" = . ] || printf '%s\n' "$po_names" | grep -q "^$po_dir/" || continue
    ! command -v runs_on_blocks >/dev/null 2>&1 || [ -z "$(runs_on_blocks "$po_pr")" ] || continue
    [ -n "$po_read" ] || { po_asked=" $(pressed_issues | tr '\n' ' ') "; po_read=yes; }
    [ -n "$(printf '%s' "$po_asked" | tr -d ' ')" ] || return 1
    for po_i in $(carried_refs "$(gh api "repos/{owner}/{repo}/pulls/$po_pr" --jq '.body // ""' 2>/dev/null)" "$po_pr" | sed -n 's/^Closes #//p'); do
      case "$po_asked" in *" $po_i "*) printf '%s\n' "$po_pr"; return 0 ;; esac
    done
  done
  return 1
}

# pressed_release_bump DIR BASE PRS: in the batch checkout at DIR, after its last merge, move the release version and
# commit it, when a pressed member of PRS changes the released part and no member moved the version already. The number
# is one above the newer of BASE's version and the newest release tag. The project's own bump script
# (scripts/release/bump.sh in the released folder) sets it where there is one, else the version line of the file is
# set. Says what it did; a bump that cannot be made never stops a batch.
pressed_release_bump() {
  pb_file=$(pressed_release_file)
  [ -n "$pb_file" ] || return 0
  pb_was=$(package_version "$(gitb -C "$1" show "$2:$pb_file" 2>/dev/null || true)")
  [ -n "$pb_was" ] && [ "$(package_version "$(cat "$1/$pb_file" 2>/dev/null)")" = "$pb_was" ] || return 0
  pb_pr=$(pressed_release_owed "$3") || return 0
  pb_prefix=${QUEUE_RELEASE_TAG_PREFIX:-plugin-v}
  pb_tag=$(version_max $(gitb ls-remote --tags origin "refs/tags/$pb_prefix*" 2>/dev/null | sed "s#.*refs/tags/$pb_prefix##; s#\^{}##"))
  pb_next=$(version_after "$(version_max "$pb_was" "$pb_tag")")
  pb_dir=$(dirname "$pb_file")
  if [ -f "$1/$pb_dir/scripts/release/bump.sh" ]; then sh "$1/$pb_dir/scripts/release/bump.sh" "$pb_next" --no-known >/dev/null 2>&1 || true
  else
    sed 's/^\([[:space:]]*"version"[[:space:]]*:[[:space:]]*\)"[^"]*"/\1"'"$pb_next"'"/' "$1/$pb_file" > "$1/$pb_file.new" && cat "$1/$pb_file.new" > "$1/$pb_file"
    [ ! -f "$1/$pb_file.new" ] || mv "$1/$pb_file.new" "${flaky_dir:-.scratch}/version.was"
  fi
  if [ "$(package_version "$(cat "$1/$pb_file" 2>/dev/null)")" = "$pb_next" ] && git -C "$1" add -u -- "$pb_dir" >/dev/null 2>&1 \
    && git -C "$1" commit -q -m "Release $([ "$pb_dir" = plugin ] && echo "the plugin as " || true)$pb_next" >/dev/null 2>&1; then
    say "release: #$pb_pr was pressed Start this next, so this batch releases $pb_next; it goes out when the batch lands."
  else
    git -C "$1" reset -q HEAD -- "$pb_dir" >/dev/null 2>&1 || true; git -C "$1" checkout -q -- "$pb_dir" >/dev/null 2>&1 || true
    say "release: #$pb_pr was pressed Start this next, but the version could not be moved to $pb_next; the next release carries it."
  fi
  return 0
}

#!/bin/sh
# A change brought up to date ahead of a landing (specs/009-queue-requests, "The line for runners", rule 7) carries
# that change's commits. If that change is then dropped, this one must not land its work: it lands once those commits
# are in main, or once they are out of its history (#5198). The drive's own note on the change says which commit it
# was brought up to. A change that carries a held change is refused with or without that note (#5919). Sourced by queue/deploy.sh, beside the other reasons a change may not land; functions only.

# ahead_carried NOTES: "PR COMMIT" for each landing NOTES (the change's comments, first lines) say it was brought up
# to date with, once each. Pure.
ahead_carried() {
  printf '%s\n' "${1:-}" | tr -d '\r' | sed -n 's/^Fix agent asked: bringing this up to date ahead of #\([0-9][0-9]*\) (\([0-9a-f][0-9a-f]*\)).*/\1 \2/p' | sort -u
}

# ahead_landed PR: "yes" when the pull request is merged, whichever way it landed; one read, made only for a change that
# carries commits main does not hold. A read that fails is "no", as the commits then decide.
ahead_landed() {
  [ "$(gh api "repos/{owner}/{repo}/pulls/$1" --jq '.merged' 2>/dev/null | tr -d '\r')" = true ] && echo yes || echo no
}

# ahead_held_say ROUND PICK: a green change the queue will not land for carried work is said in the round's "held, not merged"
# line with its reason, every round, not only in the batch step that refuses it (#5400). Silent for the rest.
ahead_held_say() {
  for ah_n in $2; do
    ah_why=$(ahead_blocks "$ah_n") || ah_why=""
    [ -z "$ah_why" ] || say "round $1: held, not merged: #$ah_n ($ah_why)"
  done
  return 0
}

# ahead_blocks PR [DIR]: why PR may not land, or nothing. DIR is the batch being built, whose own head counts as main:
# the change carried may be landing in this same batch. A change with no such note costs one read of its comments, and
# notes that cannot be read block nothing, as with release_blocks. Ends 0 either way.
ahead_blocks() {
  ab_why=$(ahead_noted_blocks "$@")
  [ -n "$ab_why" ] || ab_why=$(ahead_held_blocks "$1")
  [ -z "$ab_why" ] || printf '%s\n' "$ab_why"
  return 0
}

# ahead_noted_blocks PR [DIR]: the part of ahead_blocks that goes by the drive's note.
ahead_noted_blocks() {
  ab_dir=${2:-.}
  ab_notes=$(gh api --paginate "repos/{owner}/{repo}/issues/$1/comments?per_page=100" --jq '.[] | .body | split("\n")[0]' 2>/dev/null) || return 0
  ab_carried=$(ahead_carried "$ab_notes")
  [ -n "$ab_carried" ] || return 0
  ab_main=HEAD
  if [ -z "${2:-}" ]; then
    gitb fetch -q origin "$base" 2>/dev/null || true
    ab_main="origin/$base"
  fi
  ab_head=$(fetch_pr_head "$1" "$ab_dir") || { echo "it was brought up to date ahead of another change, and its commits cannot be read yet; the queue looks again"; return 0; }
  printf '%s\n' "$ab_carried" | while read -r ab_pr ab_sha; do
    # A commit this checkout does not have is in neither history: the change's head brought all of its own with it.
    gitb -C "$ab_dir" merge-base --is-ancestor "$ab_sha" "$ab_head" 2>/dev/null || continue
    ! gitb -C "$ab_dir" merge-base --is-ancestor "$ab_sha" "$ab_main" 2>/dev/null || continue
    # It landed another way (a squash or a rebase puts other commits in main, never this one): its pull request says merged (#5400).
    [ "$(ahead_landed "$ab_pr")" != yes ] || continue
    echo "it carries work from #$ab_pr that has not landed, so it is not landed yet; it lands once #$ab_pr does, or once that work is taken out of it"
    break
  done
  return 0
}

# ahead_merged_in COMMITS: the commits of another line of work a change merged in that main does not hold. COMMITS is
# "SHA<TAB>PARENT PARENT..." for each commit of the change that main lacks, so a merge of main names none. Pure.
ahead_merged_in() {
  printf '%s\n' "$1" | awk -F'\t' 'NF { own[$1] = 1; par[$1] = $2 }
    END { for (s in par) { n = split(par[s], p, " "); for (i = 2; i <= n; i++) if (p[i] in own) print p[i] } }'
}

# ahead_held_changes PR: "NUMBER<TAB>HEAD" for each other open change that is held: its label, its "Queue: hold"
# line, a pause, or an issue it closes waiting on the builder (not one the builder pressed Land on).
# Every call reads the open changes and the waiting issues afresh, so a hold added mid-run is seen. Only the working out
# of which are held, many processes a change, is kept, and only while those reads and the pressed list are the same.
ahead_held_changes() {
  ahc_rows=$(gh api --paginate "repos/{owner}/{repo}/pulls?state=open&per_page=100" --jq '.[] | "\(.number)\u001f\(.head.sha)\u001f\([.labels[].name] | join(","))\u001f\((.body // "") | gsub("[\r\n]+"; " | "))"' 2>/dev/null | tr -d '\r') || return 0
  ahc_issues=""; ! command -v prs_closing_waiting >/dev/null 2>&1 || ahc_issues=$(waiting_issue_numbers) || ahc_issues=""
  ahc_ask=" $({ cat "${flaky_dir:-/nonexistent}/rush.list" || true; cut -f3 "${flaky_dir:-/nonexistent}/rush.asked" || true; } 2>/dev/null | tr -d '\r' | tr '\n' ' ') "
  ahc_key=$(printf '%s\n' "$ahc_rows" "$ahc_issues" "$ahc_ask" "${QUEUE_HELD_OK:-}" | cksum | tr ' ' '-')
  ahc_kept="${flaky_dir:-/nonexistent}/held-changes.kept"
  if [ "$(sed -n 1p "$ahc_kept" 2>/dev/null)" != "$ahc_key" ]; then
    ahc_all=$(ahead_held_rows)
    { printf '%s\n' "$ahc_key"; printf '%s\n' "$ahc_all"; } > "$ahc_kept" 2>/dev/null || { printf '%s\n' "$ahc_all" | awk -F'\t' -v n="$1" 'NF && $1 != n'; return 0; }
  fi
  sed 1d "$ahc_kept" | awk -F'\t' -v n="$1" 'NF && $1 != n'
}

# ahead_held_rows: the held ones among ahc_rows, by ahc_issues and ahc_ask (ahead_held_changes).
ahead_held_rows() {
  ahc_wait=""
  if command -v prs_closing_waiting >/dev/null 2>&1; then
    ahc_wait=" $(prs_closing_waiting "$(printf '%s\n' "$ahc_rows" | awk -F"$(printf '\037')" 'NF { print $1 "\t" $4 }')" "$ahc_issues" | cut -f1 | tr '\n' ' ') "
  fi
  printf '%s\n' "$ahc_rows" | while IFS="$(printf '\037')" read -r ahc_n ahc_head ahc_labels ahc_body; do
    [ -n "$ahc_n" ] || continue
    case " ${QUEUE_HELD_OK:-} " in *" $ahc_n "*) continue ;; esac
    ahc_why=$(held_reason "$(printf '%s' "$ahc_labels" | tr ',' '\n')" "$(printf '%s' "$ahc_body" | sed 's/ | /\
/g')")
    if [ -z "$ahc_why" ]; then
      case "$ahc_wait" in *" $ahc_n "*) ;; *) continue ;; esac
      case "$ahc_ask" in *" $ahc_n "*) continue ;; esac
    fi
    printf '%s\t%s\n' "$ahc_n" "$ahc_head"
  done
}

# ahead_held_blocks PR: why PR may not land for carrying a held change, or nothing, with or without the drive's note
# (#5919): the held change's head is among PR's commits, or PR merged in one of its earlier commits. A change of one
# commit carries nothing and costs one read. A read that fails blocks nothing.
ahead_held_blocks() {
  command -v held_reason >/dev/null 2>&1 || return 0
  [ -f "${here:-scripts/ci}/waiting-hold-lib.sh" ] && . "${here:-scripts/ci}/waiting-hold-lib.sh"
  ahb_commits=$(gh api --paginate "repos/{owner}/{repo}/pulls/$1/commits?per_page=100" --jq '.[] | [.sha, ([.parents[].sha] | join(" "))] | @tsv' 2>/dev/null | tr -d '\r') || return 0
  [ "$(printf '%s\n' "$ahb_commits" | grep -c .)" -gt 1 ] || return 0
  ahb_own=$(printf '%s\n' "$ahb_commits" | cut -f1)
  ahb_in=$(ahead_merged_in "$ahb_commits")
  ahead_held_changes "$1" | while IFS="$(printf '\t')" read -r ahb_pr ahb_head; do
    if ! printf '%s\n' "$ahb_own" | grep -qxF "$ahb_head"; then
      [ -n "$ahb_in" ] || continue
      gh api --paginate "repos/{owner}/{repo}/pulls/$ahb_pr/commits?per_page=100" --jq '.[].sha' 2>/dev/null | tr -d '\r' | grep -qxF "$ahb_in" || continue
    fi
    echo "it carries work from #$ahb_pr, which is held, so it is not landed yet; it lands once #$ahb_pr is approved and lands, or once that work is taken out of it"
    break
  done
  return 0
}

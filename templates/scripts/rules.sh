#!/bin/sh
# One list of rules, and what is built from it. .claude/rules.txt holds the
# rules every project gets with SipNShip (the template sync refreshes it);
# .claude/rules-own.txt holds the project's own, in the same format. From
# them this script builds the table of what enforces each rule into its own
# page, docs/enforcement.md (#4302): the rules the software holds are not
# loaded into every session, so the file every agent reads (AGENTS.md, and
# CLAUDE.md when it has one) carries one line saying where the table is. A
# file that still holds the table, between the two marker lines
#
#   <!-- rules: begin ... -->
#   <!-- rules: end -->
#
# is moved once by the build: the section becomes that one line.
#
# A rule whose "applies-when" file is missing is left out. A rule named in
# .claude/rules-off.txt (one "ID YYYY-MM-DD" per line) leaves the table and
# is listed under "Switched off in this project"; a project rule with no
# hook, no check and no job is listed under "Guidance from this project, not
# checked", never in the table. In a project that develops the plugin
# itself (plugin/templates/.claude/rules.txt is there), the template's
# AGENTS.md and CLAUDE.md are built from the plugin's list alone, and the
# hooks' plugin/hooks/COUNTERPARTS.txt from its counterpart lines.
#
# Usage: sh scripts/rules.sh build   rewrite every generated part
#        sh scripts/rules.sh check   fail when one is stale (the rules step
#                                    of the checks CI job)
# A file without the marker lines has nothing to move and is left alone.
top=$(git rev-parse --show-toplevel 2>/dev/null) || top=$(cd "$(dirname "$0")/.." && pwd)
cd "$top" || exit 1

# rules_render ROOT OFF_FILE LIST...: the part between the markers.
rules_render() {
  rr_root=$1; rr_off=$2; shift 2
  rr_offs=""
  [ -n "$rr_off" ] && [ -f "$rr_off" ] && rr_offs=$(tr -d '\r' < "$rr_off")
  OFFS=$rr_offs ROOT=$rr_root awk '
    BEGIN {
      split("January February March April May June July August September October November December", month, " ")
      n = split(ENVIRON["OFFS"], ol, "\n")
      for (i = 1; i <= n; i++) {
        l = ol[i]; sub(/#.*/, "", l); if (split(l, f, /[ \t]+/) < 1 || f[1] == "") continue
        off[f[1]] = f[2] == "" ? "-" : f[2]
      }
    }
    function trim(s) { sub(/^[ \t]+/, "", s); sub(/[ \t]+$/, "", s); return s }
    function day(d,   p) {
      if (split(d, p, "-") != 3) return ""
      return month[p[2] + 0] " " (p[3] + 0) ", " p[1]
    }
    function flush(   i, applies, g, nm, tx, k) {
      if (id == "") { reset(); return }
      applies = (when == "" || system("test -e \"" ENVIRON["ROOT"] "/" when "\"") == 0)
      # A rule held by a whole CI job applies only where ci.yml has that job: a project whose CI is its own shape never lists a job it does not run.
      if (applies && job != "" && system("test -f \"" ENVIRON["ROOT"] "/.github/workflows/ci.yml\" && ! grep -Eq \"^  " job ":\" \"" ENVIRON["ROOT"] "/.github/workflows/ci.yml\"") == 0) applies = 0
      if (applies) {
        g = group
        if (kind != "watch" && (id in off)) {
          k = day(off[id])
          offl[++noff] = "- " words ": off" (k == "" ? "" : " since " k) ". Nothing holds it now; do not count on it."
        } else if (kind != "watch" && hook == "" && check == "" && job == "") {
          guide[++nguide] = "- " words
        } else {
          for (i = 1; i <= nrow; i++) {
            nm = row[i]; tx = row[i]
            sub(/ \| .*/, "", nm); sub(/^[^|]* \| /, "", tx)
            out[g] = out[g] "| " trim(nm) " | " trim(tx) " |\n"
          }
        }
      }
      reset()
    }
    function reset() { id = ""; kind = "rule"; when = ""; hook = ""; check = ""; job = ""; words = ""; nrow = 0 }
    FNR == 1 { flush(); group = (FILENAME ~ /rules-own\.txt$/) ? "own" : "sipnship" }
    { sub(/\r$/, "") }
    /^#/ { next }
    /^[ \t]*$/ { flush(); next }
    {
      key = $0; sub(/:.*/, "", key); val = $0; sub(/^[^:]*:[ \t]*/, "", val)
      if (key == "id") id = val
      else if (key == "kind") kind = val
      else if (key == "applies-when") when = val
      else if (key == "hook") hook = val
      else if (key == "check") check = val
      else if (key == "job") job = val
      else if (key == "words") words = val
      else if (key == "row") row[++nrow] = val
    }
    END {
      flush()
      head = "| Rule | Enforced by |\n|---|---|\n"
      printf "### From SipNShip\n\n%s%s", head, out["sipnship"]
      if (out["own"] != "") printf "\n### This project'"'"'s own\n\n%s%s", head, out["own"]
      if (nguide) { printf "\n### Guidance from this project, not checked\n\n"; for (i = 1; i <= nguide; i++) print guide[i] }
      if (noff) { printf "\n### Switched off in this project\n\n"; for (i = 1; i <= noff; i++) print offl[i] }
    }
  ' "$@"
}

# rules_page PART_FILE: the whole of docs/enforcement.md around the part.
rules_page() {
  printf '%s\n' "# What enforces each rule" "" \
    "Built by \`sh scripts/rules.sh build\` from \`.claude/rules.txt\` (the rules every project gets with SipNShip) and \`.claude/rules-own.txt\` (this project's own); change a rule there and rebuild, never this page. The \`rules\` step of the \`checks\` CI job fails a pull request whose page is stale. An agent is held to these by the refusals and the checks, so it does not need to read them before acting." ""
  cat "$1"
}

# rules_slim PAGE: the page with its table moved out, so it keeps one line
# saying where the table is; prints nothing when the page has no table.
rules_slim() {
  grep -q '^<!-- rules: begin' "$1" && grep -q '^<!-- rules: end -->' "$1" || return 0
  awk '
    { sub(/\r$/, "") }
    function pointer() { print "What holds each rule, and how, is in `docs/enforcement.md`, built from `.claude/rules.txt` and `.claude/rules-own.txt`; you do not need it to act, since the refusals and the checks hold you to the rules." }
    skip && /^<!-- rules: end -->/ { skip = 0; next }
    skip { next }
    /^## What enforces each rule/ { print; print ""; pointer(); said = 1; skip = 1; next }
    /^<!-- rules: begin/ { if (!said) pointer(); said = 1; skip = 1; next }
    { print }
  ' "$1"
}

# rules_counterparts LIST: the hooks' counterpart file.
rules_counterparts() {
  printf '%s\n' "# Every rule hook and what holds the same rule on the pull request." \
    "# Built by sh scripts/rules.sh build from the counterpart lines of" \
    "# templates/.claude/rules.txt; change those and rebuild, never this file." \
    "# hook | counterpart (path under plugin/templates/, \"session-only\", \"repository-setting\", or \"none yet #N\") | reason" \
    "# A path must exist. \"none yet\" needs the number of the issue that tracks the gap."
  awk '
    { sub(/\r$/, "") }
    /^[ \t]*$/ { hook = ""; next }
    /^hook:/ { hook = $0; sub(/^hook:[ \t]*/, "", hook) }
    /^counterpart:/ { c = $0; sub(/^counterpart:[ \t]*/, "", c); if (hook != "") print hook " | " c }
  ' "$1" | LC_ALL=C sort
}

tmp=$(mktemp -d "${TMPDIR:-/tmp}/rules.XXXXXX") || exit 1
trap 'rm -rf "$tmp"' EXIT

# One line per page to build: PAGE ROOT OFF_FILE LIST...
targets() {
  [ -f .claude/rules.txt ] || return 0
  own=""; [ -f .claude/rules-own.txt ] && own=.claude/rules-own.txt
  echo "docs/enforcement.md . .claude/rules-off.txt .claude/rules.txt $own"
  if [ -f plugin/templates/.claude/rules.txt ]; then
    echo "plugin/templates/docs/enforcement.md plugin/templates - plugin/templates/.claude/rules.txt"
  fi
}

mode=${1:-}
case "$mode" in
  off|on)
    # A person's own switch, in their own terminal: sets the repository
    # variable RULES_OFF with their gh sign-in, then starts the rules-sync
    # workflow; the queue drain is the fallback. An agent is refused.
    . "$top/scripts/ci/rules-lib.sh"
    id=${2:-}; why=${3:-}
    [ -n "$id" ] || { echo "Usage: sh scripts/rules.sh off ID \"reason\"  |  sh scripts/rules.sh on ID" >&2; exit 2; }
    printf '%s\n' "$(sed -n 's/^id: *//p' .claude/rules.txt .claude/rules-own.txt 2>/dev/null)" | grep -qxF "$id" || { echo "There is no rule called $id. The ids are the 'id:' lines in .claude/rules.txt and .claude/rules-own.txt." >&2; exit 2; }
    cur=$(gh api "repos/{owner}/{repo}/actions/variables/RULES_OFF" --jq .value 2>/dev/null || true)
    if [ "$mode" = off ] && rules_locked | grep -qxF "$id" && [ "$(gh api "repos/{owner}/{repo}/actions/variables/RULES_LOCKS" --jq .value 2>/dev/null || true)" != released ]; then
      echo "$id protects work that cannot be brought back, so it turns off only after the safety locks are released in Settings." >&2; exit 1
    fi
    new=$(rules_next_off "$cur" "$id" "$mode")
    if [ "$new" = "$(rules_next_off "$cur" "-" on)" ]; then echo "Already $mode: nothing to change."; exit 0; fi
    if [ -z "$new" ]; then gh api -X DELETE "repos/{owner}/{repo}/actions/variables/RULES_OFF" >/dev/null 2>&1 || true
    elif [ -n "$cur" ]; then gh api -X PATCH "repos/{owner}/{repo}/actions/variables/RULES_OFF" -f name=RULES_OFF -f value="$new" >/dev/null
    else gh api -X POST "repos/{owner}/{repo}/actions/variables" -f name=RULES_OFF -f value="$new" >/dev/null; fi
    [ -z "$why" ] || echo "Noted: $why"
    gh api -X POST "repos/{owner}/{repo}/actions/workflows/rules-sync.yml/dispatches" -f ref=main >/dev/null 2>&1 || true
    echo "Rule $id is now $mode. The change reaches the repository in a few minutes, as one pull request that lands first."
    exit 0 ;;
  build|check) ;;
  *) echo "Usage: sh scripts/rules.sh build|check|off ID \"reason\"|on ID" >&2; exit 2 ;;
esac
[ -f .claude/rules.txt ] || { echo "No .claude/rules.txt here; nothing to build."; exit 0; }

stale=0; i=0
while read -r page root off lists; do
  i=$((i + 1))
  [ "$off" = - ] && off=""
  # shellcheck disable=SC2086
  rules_render "$root" "$off" $lists > "$tmp/part$i"
  rules_page "$tmp/part$i" > "$tmp/page$i"
  if [ ! -f "$page" ]; then
    if [ "$mode" = build ]; then
      mkdir -p "$(dirname "$page")"; cat "$tmp/page$i" > "$page"; echo "Built the rules table in $page."
    else
      echo "The rules table in $page is missing: run sh scripts/rules.sh build and commit the result." >&2; stale=1
    fi
  elif [ "$mode" = build ]; then
    cmp -s "$tmp/page$i" "$page" || { cat "$tmp/page$i" > "$page"; echo "Built the rules table in $page."; }
  elif [ "$(tr -d '\r' < "$page")" != "$(cat "$tmp/page$i")" ]; then
    echo "The rules table in $page is stale: run sh scripts/rules.sh build and commit the result." >&2
    stale=1
  fi
  # The file every agent reads loses its copy of the table, once.
  base=$(dirname "$(dirname "$page")"); [ "$base" = . ] && base=""
  for rf in AGENTS.md CLAUDE.md; do
    f="${base:+$base/}$rf"
    [ -f "$f" ] || continue
    rules_slim "$f" > "$tmp/slim"
    [ -s "$tmp/slim" ] || continue
    if [ "$mode" = build ]; then
      cat "$tmp/slim" > "$f"; echo "Moved the rules table out of $f, into $page."
    else
      echo "$f still holds the rules table: run sh scripts/rules.sh build and commit the result." >&2; stale=1
    fi
  done
done <<EOF
$(targets)
EOF

cp=plugin/hooks/COUNTERPARTS.txt
if [ -f plugin/templates/.claude/rules.txt ] && [ -f "$cp" ]; then
  rules_counterparts plugin/templates/.claude/rules.txt > "$tmp/cp"
  if [ "$mode" = build ]; then
    cmp -s "$tmp/cp" "$cp" || { cat "$tmp/cp" > "$cp"; echo "Built $cp."; }
  elif [ "$(tr -d '\r' < "$cp")" != "$(cat "$tmp/cp")" ]; then
    echo "$cp is stale: run sh scripts/rules.sh build and commit the result." >&2
    stale=1
  fi
fi

[ "$mode" = check ] && [ "$stale" = 0 ] && echo "The rules tables are current."
exit "$stale"

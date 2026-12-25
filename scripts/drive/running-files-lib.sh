#!/bin/sh
# Work in progress keeps its files before it has a pull request (specs/010-work, "The drive", #5928). The approval
# already holds a unit that shares a file with an open change (fit-lib.sh); this adds the same line for work that has
# none yet: the files its issues list, and the files its branch already changes. Areas are not taken here:
# join-round-lib.sh already keeps them. Sourced by approval.sh; needs fit-lib.sh, bundle-lib.sh, idle-lib.sh and
# round-state-lib.sh.

# unlanded_units COMMENTS INPROG PULLS
# COMMENTS the drive issue's comments; INPROG the In progress issues, one a line; PULLS the pull lines
# ("NUMBER<TAB>held<TAB>CLOSES..."). One "ISSUES<TAB>KIND" line (ISSUES spaced) for each unit at work that no open pull
# request closes: a unit of the latest started round (KIND round; one naming its pull request is left to that change),
# and each other In progress issue on its own (KIND loose).
unlanded_units() {
  UU_UNITS=$(started_units "$1") UU_IN=$2 UU_PULLS=$3 awk 'BEGIN {
    n = split(ENVIRON["UU_IN"], a, /[ \t\r\n]+/); for (i = 1; i <= n; i++) if (a[i] != "") live[a[i]] = ++order
    for (i = 1; i <= n; i++) if (a[i] != "") list[++nl] = a[i]
    n = split(ENVIRON["UU_PULLS"], a, "\n"); for (i = 1; i <= n; i++) { split(a[i], f, "\t"); k = split(f[3], c, ","); for (j = 1; j <= k; j++) if (c[j] != "") closed[c[j]] = 1 }
    n = split(ENVIRON["UU_UNITS"], a, "\n")
    for (i = 1; i <= n; i++) {
      split(a[i], f, "\t"); k = split(f[2], c, " "); out = ""; skip = (f[1] != "")
      for (j = 1; j <= k; j++) { taken[c[j]] = 1; if (c[j] in closed) skip = 1; if (c[j] in live) out = out (out == "" ? "" : " ") c[j] }
      if (!skip && out != "") print out "\tround"
    }
    for (i = 1; i <= nl; i++) if (!(list[i] in taken) && !(list[i] in closed)) { taken[list[i]] = 1; print list[i] "\tloose" }
  }'
}

# issue_branches NUMS BRANCHES: the branches (BRANCHES, one ref a line) named for an issue of NUMS: issue-N or issue-N-*.
issue_branches() {
  printf '%s\n' "$2" | tr -d '\r' | awk -v nums=" $1 " '
    { b = $0; sub(/^refs\/heads\//, "", b); sub(/^origin\//, "", b)
      if (b !~ /^issue-[0-9]+(-|$)/) next
      n = b; sub(/^issue-/, "", n); sub(/-.*/, "", n)
      if (index(nums, " " n " ")) print b }'
}

# unlanded_changes COMMENTS INPROG PULLS BRANCHES
# change_clash's CHANGES lines for that work: "-<TAB>ISSUES<TAB>none<TAB>FILES". A loose issue counts only with
# evidence, a branch or a live claim, so a label left behind holds nothing. A unit with no file known prints nothing.
unlanded_changes() {
  unlanded_units "$1" "$2" "$3" | while IFS="$(printf '\t')" read -r uc_nums uc_kind; do
    uc_branches=$(issue_branches "$uc_nums" "$4")
    if [ "$uc_kind" = loose ] && [ -z "$uc_branches" ]; then [ -n "$(idle_claimed "$uc_nums")" ] || continue; fi
    uc_files=$(
      for uc_n in $uc_nums; do listed_files "$(gh api "repos/{owner}/{repo}/issues/$uc_n" --jq '.body // ""' 2>/dev/null | tr -d '\r')"; echo; done
      for uc_b in $uc_branches; do gh api "repos/{owner}/{repo}/compare/main...$uc_b" --jq '.files[].filename' 2>/dev/null | tr -d '\r'; done
    )
    uc_files=$(printf '%s\n' "$uc_files" | tr ',' '\n' | sed '/^$/d' | awk '!seen[$0]++' | tr '\n' ',')
    [ -z "${uc_files%,}" ] || printf -- '-\t%s\tnone\t%s\n' "$uc_nums" "${uc_files%,}"
  done
}

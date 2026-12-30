#!/bin/sh
# The hook side of "a report from a user of the app is never work by itself" (spec 035): an issue still in the
# feedback state is not set to In progress by hand. claim.sh refuses the same issue to every starter; this is the
# door beside it, a label typed with no claim. Sourced after lib.sh and bounded-lib.sh by require-state-label.sh
# and by the Node check, which hands it the whole decision.
. "$(dirname "${REPORT_LIB_FROM:-$0}")/../../scripts/drive/paused-lib.sh"

# in_progress_issue COMMAND
# Print the number of the issue a command sets to In progress, or nothing. Three forms: gh issue edit N
# --add-label state:in-progress, the REST form (gh api .../issues/N or .../issues/N/labels with a labels field),
# and the project's own script (sh scripts/state.sh PROJECT OWNER N "In progress"). Either label form.
in_progress_issue() {
  split_commands "$(printf '%s' "$1" | sed 's/{owner}/OWNER/g; s/{repo}/REPO/g')" | awk '
    function num(s) { sub(/^#/, "", s); sub(/.*\/issues\//, "", s); return s ~ /^[0-9]+$/ ? s : "" }
    {
      line = $0; gsub(/["\x27]/, "", line)
      n = split(line, t, /[ \t]+/)
      first = t[1]; sub(/.*[\/\\]/, "", first)
      if (first == "gh" && t[2] == "issue" && t[3] == "edit") {
        rest = line; adds = 0
        while (match(rest, /(^|[ \t])--add-label(=|[ \t]+)/)) {
          rest = substr(rest, RSTART + RLENGTH); value = rest
          if (match(value, /[ \t]-/)) value = substr(value, 1, RSTART - 1)
          if (tolower(value) ~ /state:[ \t]*in[- ]progress/) adds = 1
        }
        if (!adds) next
        for (j = 4; j <= n; j++) if (num(t[j]) != "" && t[j - 1] !~ /^-/) { print num(t[j]); exit }
        next
      }
      if (first == "gh" && t[2] == "api" && tolower(line) ~ /labels(\[\])?=([^ \t]*,)?state:[ \t]*in[- ]progress/) {
        get = 0
        for (j = 3; j <= n; j++) {
          if ((t[j] == "-X" || t[j] == "--method") && toupper(t[j + 1]) ~ /^(GET|DELETE)$/) get = 1
          if (t[j] ~ /^--method=/ && toupper(substr(t[j], 10)) ~ /^(GET|DELETE)$/) get = 1
        }
        if (get) next
        for (j = 3; j <= n; j++) if (t[j] ~ /(^|\/)issues\/[0-9]+(\/labels)?$/) {
          s = t[j]; sub(/\/labels$/, "", s); sub(/.*issues\//, "", s); print s; exit
        }
        next
      }
      if ((first == "sh" || first == "bash") && t[2] ~ /(^|\/)state\.sh$/ && t[5] ~ /^[0-9]+$/) {
        name = ""
        for (j = 6; j <= n; j++) name = name " " t[j]
        name = tolower(name); gsub(/-/, " ", name)
        if (name ~ /^ *in progress *$/) { print t[5]; exit }
      }
    }'
}

# report_start_refusal COMMAND
# The words to refuse COMMAND with when it sets a user's report to In progress, or nothing. One REST read, and only
# for such a command; a read that fails refuses nothing, so a hook never refuses on GitHub being away.
report_start_refusal() {
  rs_n=$(in_progress_issue "$1")
  [ -n "$rs_n" ] || return 0
  rs_marks=$(hook_bounded "${HOOK_NET_SECONDS:-5}" gh api "repos/{owner}/{repo}/issues/$rs_n" --jq '[.labels[]?.name] | join(",")' 2>/dev/null) || return 0
  [ "$(issue_from_users "$rs_marks")" = yes ] || return 0
  printf '%s\n' "Blocked setting #$rs_n to In progress, because it is a report from a user of your app, which is never work by itself. When the builder wants it done, file a task in their own words that links #$rs_n (sh scripts/issue-open.sh) and start that one."
}

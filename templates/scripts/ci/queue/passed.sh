#!/bin/sh
# A green change is never passed over silently. Sourced by
# scripts/ci/merge-queue.sh and scripts/ci/publish-state.sh; functions only.
#
# One afternoon a release green at 4:46 PM and another change green at 4:58 PM
# were still open at 5:02 PM though two drains had started and ended between:
# the first held the release for a change still in its checks, the second left
# both out because the round the drive had named was still running its own,
# and its last line said "Nothing is green yet". Now every round names each
# green change it leaves, with why, in its log and on the Queue tab, and a
# green change it has no reason to leave is landed with the rest.
#
# A later afternoon the same line, "this drain already tried it and it could
# not land (its line above says why)", pointed at nothing: TRIED only ever
# carried numbers, never the reason a try failed, so the promised line above
# was never written (#2398). tried_why_of recovers that reason from the
# round's own output (every `batch_line`/`batch_out` call, printed as
# "#NUMBER OUTCOME: WHY" or "#NUMBER OUTCOME"), so a later round can say it
# instead of pointing at a blank.

# request_refused TEXT PR: the queue's reason when one merge attempt's own
# stdout (TEXT) refused PR (a "#PR refused: WHY" line), else nothing. A Land
# next or Land now the queue refuses is answered "refused" with that reason on
# the change's card, never left open to read "Landing next" (#2865).
request_refused() {
  printf '%s\n' "$1" | tr -d '\r' | awk -v n="#$2 refused: " 'index($0, n) == 1 { print substr($0, length(n) + 1); exit }'
}

# tried_why_of TEXT: TEXT is one merge attempt's own stdout (batch or serial;
# queue/rules-batch.sh's batch_line, queue/batch.sh's batch_out). One
# "NUMBER<TAB>WHY" for every pull request TEXT mentions, its last line in TEXT
# (a retried pull request may print more than one); WHY is empty for one TEXT
# says landed ("merged", "merged into the batch", "merged serially" or
# "already on main"), so a caller merging this into a file kept across rounds
# can tell a pull request to clear (it is no longer open to be tried once more) from
# one this attempt never mentioned at all (left alone, its last reason kept).
tried_why_of() {
  printf '%s\n' "$1" | tr -d '\r' | awk '
    /^#[0-9]+ / {
      line = substr($0, 2)
      n = line; sub(/ .*/, "", n)
      rest = substr(line, length(n) + 2)
      ci = index(rest, ": ")
      if (ci > 0) { outcome = substr(rest, 1, ci - 1); why = substr(rest, ci + 2) } else { outcome = rest; why = "" }
      seen[n] = 1
      if (outcome == "merged" || outcome == "merged into the batch" || outcome == "merged serially" || outcome == "already on main" || index(outcome, "merged via batch") == 1) why_of[n] = ""
      else if (why != "") why_of[n] = why
      else why_of[n] = outcome  # a line that does not say landed is never read as landed (#3209)
    }
    END { for (k in seen) printf "%s\t%s\n", k, why_of[k] }' | sort -n
}

# tried_why_merge OLD NEW: OLD and NEW are tried_why_of's own lines (OLD from
# tried-why.tsv, NEW this round's); NEW's own value for a pull request wins,
# empty clearing it (landed, so the next round needs no reason for it), and
# one NEW never mentions keeps OLD's. One "NUMBER<TAB>WHY" per pull request
# that still has a reason, so the file this writes back never grows past the
# pull requests actually open and tried.
tried_why_merge() {
  { printf '%s\n' "$1"; printf '%s\n' "$2"; } | tr -d '\r' | awk -F'\t' '$1 != "" { w[$1] = $2 } END { for (k in w) if (w[k] != "") print k "\t" w[k] }' | sort -n
}

# tries_merge OLD NEW SECONDS: OLD is tries.tsv's own lines ("NUMBER<TAB>TRIES
# <TAB>MINUTES"), NEW tried_why_of's lines for one round, SECONDS how long that
# round ran. A pull request NEW gives a reason for gains one try and the
# round's minutes (rounded up); one NEW says landed (empty reason) is dropped;
# one NEW never mentions keeps its count. Kept across drain runs, so a change
# that keeps failing to land is counted past one drain (#2412).
tries_merge() {
  { printf '%s\n' "$1" | awk -F'\t' 'NF >= 3 { print "O\t" $1 "\t" $2 "\t" $3 }'; printf '%s\n' "$2" | awk -F'\t' '$1 != "" { print "N\t" $1 "\t" $2 }'; } | tr -d '\r' | awk -F'\t' -v mins="$(( (${3:-0} + 59) / 60 ))" '
    $1 == "O" { t[$2] = $3; m[$2] = $4 }
    # A stop for a batch (one opened meanwhile, one unread, one being tested, one still running or waiting when the run ended) only made the change wait: no try (#3997).
    $1 == "N" && $3 ~ /^(another batch opened while this one was being built|another batch is being tested or could not be read|the open batches could not be read just before|its batch.s checks were (still running|waiting))/ { next }
    $1 == "N" { if ($3 == "") { delete t[$2]; delete m[$2] } else { t[$2] = t[$2] + 1; m[$2] = m[$2] + mins } }
    END { for (k in t) printf "%s\t%d\t%d\n", k, t[k], m[k] }' | sort -n
}

# round_fates PICK ROUND_OUT: what became of each change a round picked as
# green, one line each (#2915): "1 green" followed by silence let a change
# be found, tried and dropped with nobody told. A change the attempt named
# gets its own outcome; one it never named is said to go back for the next
# round.
round_fates() {
  rf_seen=$(tried_why_of "$2")
  for rf_n in $1; do
    rf_row=$(printf '%s\n' "$rf_seen" | awk -F'\t' -v n="$rf_n" '$1 == n { print "seen\t" $2; f = 1 } END { if (!f) print "none\t" }')
    case "$rf_row" in
      "seen	") if printf '%s\n' "$2" | tr -d '\r' | grep -q "^#$rf_n merged into the batch" && ! printf '%s\n' "$2" | tr -d '\r' | grep -q "^#$rf_n merged via batch"; then printf '  #%s was added to the batch; it lands when the batch does.\n' "$rf_n"; else printf '  #%s landed.\n' "$rf_n"; fi ;;
      seen*) printf '  #%s did not land: %s\n' "$rf_n" "${rf_row#seen	}" ;;
      *) printf '  #%s was green and picked, but the attempt said nothing of it%s; it is put back for the next round.\n' "$rf_n" "$(child_end_words "$rf_n" "${3:-}")" ;;
    esac
  done
}

# child_end_words PR STATUS: STATUS is land_child's lines ("EXIT<TAB>STEP"
# each, one per landing the round ran). How the landing that held PR ended,
# as ", and ended with exit status N after the step "STEP"" (#3153): the
# landing whose last step names PR, else the last one run. Nothing when the
# round kept none.
child_end_words() {
  cew_row=$(printf '%s\n' "$2" | tr -d '\r' | awk -F'\t' -v tag="#$1:" 'NF >= 1 && $1 != "" { last = $0; if (index($2, tag) > 0) hit = $0 } END { print (hit != "" ? hit : last) }')
  [ -n "$cew_row" ] || return 0
  cew_step=$(printf '%s' "$cew_row" | cut -s -f2)
  # Out of working time is said as that (#3599), never as a bare exit status.
  if [ -n "${QUEUE_DRAIN_DEADLINE:-}" ] && [ "$(date +%s)" -ge "$QUEUE_DRAIN_DEADLINE" ]; then printf ', because the drain ran out of working time before it finished'; return 0; fi
  printf ', and the landing ended with exit status %s after the step "%s"' "$(printf '%s' "$cew_row" | cut -f1)" "${cew_step:-starting}"
}

# round_fates_say PICK ROUND_OUT: round_fates, said in the drain's log.
round_fates_say() {
  [ -n "$(printf '%s' "$1" | tr -d ' \n')" ] || return 0
  round_fates "$1" "$2" "$(cat "$flaky_dir/child.status" 2>/dev/null)" | while IFS= read -r rfs_line; do say "$rfs_line"; done
}

# silent_tries PICK ROUND_OUT STATUS: "NUMBER<TAB>REASON" for each change PICK holds that ROUND_OUT never names, the reason being how its landing ended.
silent_tries() {
  st_seen=$(tried_why_of "$2" | cut -f1)
  for st_n in $1; do
    printf '%s\n' "$st_seen" | grep -qx "$st_n" && continue
    printf '%s\tthe attempt said nothing of it%s\n' "$st_n" "$(child_end_words "$st_n" "${3:-}")"
  done
}

# tried_why_record ROUND_OUT [SECONDS] [PICK]:ROUND_OUT is one merge attempt's own stdout
# (merge-queue.sh's $round_out); merges its reasons over what tried-why.tsv
# already kept, in $flaky_dir, so a later round that finds the same pull
# request still green and already tried can say why instead of a placeholder
# that promised a reason and gave none (#2398); counts each failed try and its
# minutes in tries.tsv (#2412).
tried_why_record() {
  round_fates_say "${3:-}" "$1"
  # A change the attempt never named is a try too (#4472): a landing that stopped with no word left no row, so the drain never saw it as tried and never started the next one.
  tw_rows=$(printf '%s\n%s\n' "$(tried_why_of "$1")" "$(silent_tries "${3:-}" "$1" "$(cat "$flaky_dir/child.status" 2>/dev/null)")")
  tries_merge "$(cat "$flaky_dir/tries.tsv" 2>/dev/null)" "$tw_rows" "${2:-0}" > "$flaky_dir/tries.tsv.next" 2>/dev/null && mv "$flaky_dir/tries.tsv.next" "$flaky_dir/tries.tsv" 2>/dev/null
  tried_why_merge "$(cat "$flaky_dir/tried-why.tsv" 2>/dev/null)" "$tw_rows" > "$flaky_dir/tried-why.tsv.next" 2>/dev/null && mv "$flaky_dir/tried-why.tsv.next" "$flaky_dir/tried-why.tsv" 2>/dev/null
  refused_tell "$1"
}

# refusal_plain WHY: a reason the queue refuses a green change for every drain
# until someone acts (#3064), in the plain words its row on the dashboard
# gives: "KIND<TAB>REASON<TAB>STEP", or nothing for a wait that heals on its
# own. KIND is migration (a database change only a person runs), release-out
# (a release already out), release, worktree or migration-pattern.
refusal_plain() {
  rp=$(printf '%s' "$1" | tr -d '\r' | tr '\n' ' '); rp_t=$(printf '\t'); rp_again="the queue tries it again on its own."
  rp_m=$(printf '%s' "$rp" | sed -nE 's/.*it adds migration ([^ ]+), which is (not in the manual|not yet run) in [^ ;]+;.*/\1|\2/p')
  if [ -n "$rp_m" ]; then
    rp_w="which the manual does not list yet"; case "$rp_m" in *"|not yet run") rp_w="which the manual does not mark as run yet" ;; esac
    rp_f=${rp_m%%|*}; printf 'migration%sIt adds the database change %s, %s.%sRun it and mark it Done in the manual on this branch; %s\n' "$rp_t" "${rp_f##*/}" "$rp_w" "$rp_t" "$rp_again"; return 0
  fi
  rp_r=$(printf '%s' "$rp" | sed -nE 's/.*it releases ([^ ,]+), but main is already at ([^ ;]+)( and the newest release tag is ([^ ;]+))?; make it ([^ ,]+),.*/\1|\2|\4|\5/p')
  if [ -n "$rp_r" ]; then
    IFS='|' read -r rp_v rp_main rp_tag rp_to <<EOF_RP
$rp_r
EOF_RP
    rp_k=release; rp_also=""
    if [ -n "$rp_tag" ] && [ "$rp_tag" != "$rp_main" ]; then rp_also=" and the newest release is $rp_tag"; fi
    [ -z "$rp_tag" ] || [ "$(printf '%s\n%s\n' "$rp_v" "$rp_tag" | awk -F. 'NR == 1 { for (i = 1; i <= 3; i++) a[i] = $i } NR == 2 { for (i = 1; i <= 3; i++) { if (a[i] + 0 > $i + 0) { print "above"; exit } if (a[i] + 0 < $i + 0) exit } }')" = above ] || rp_k=release-out
    printf '%s%sIt releases version %s, but main is already at %s%s.%sMake it %s, or close it if that release is already out; %s\n' "$rp_k" "$rp_t" "$rp_v" "$rp_main" "$rp_also" "$rp_t" "$rp_to" "$rp_again"; return 0
  fi
  rp_n=$(printf '%s' "$rp" | sed -nE 's/.*its worktree has ([0-9]+) uncommitted file\(s\) outside \.scratch\/.*/\1/p')
  if [ -n "$rp_n" ]; then
    rp_files="$rp_n files"; [ "$rp_n" != 1 ] || rp_files="one file"
    printf 'worktree%sIts worktree has %s not yet committed.%sCommit them, or move them aside; %s\n' "$rp_t" "$rp_files" "$rp_t" "$rp_again"; return 0
  fi
  rp_p=$(printf '%s' "$rp" | sed -nE 's/.*it adds ([^ ]+) under a migrations folder that the migration glob.*/\1/p')
  [ -z "$rp_p" ] || printf 'migration-pattern%sIt adds %s in a migrations folder the queue'"'"'s migration pattern does not match, so the queue cannot check it.%sFix the migration pattern in the project'"'"'s numbering settings; %s\n' "$rp_t" "${rp_p##*/}" "$rp_t" "$rp_again"
}

# refused_note PLAIN SHA: the one comment the queue leaves on a change it
# refused (refusal_plain's line), for that head commit: the words its row
# says, then a mark the drive reads to send an agent, or not.
refused_note() {
  printf '%s\n' "$1" | awk -F'\t' -v sha="$2" '{ printf "The queue will not land this: %s%s %s%s\n\n<!-- queue-refused %s %s -->\n", tolower(substr($2, 1, 1)), substr($2, 2), toupper(substr($3, 1, 1)), substr($3, 2), $1, sha }'
}

# refused_tell ROUND_OUT: for each change ROUND_OUT says was refused for a
# reason refusal_plain reads, one comment on it per head commit (refused_note),
# so a drive with no service learns of it from GitHub, as the service does.
# Kept in refused-told.tsv; a comment already carrying the mark (another
# machine's) is never left twice. Two reads, only for a refused change.
refused_tell() {
  printf '%s\n' "$1" | tr -d '\r' | sed -nE 's/^#([0-9]+) refused: (.+)$/\1|\2/p' | while IFS='|' read -r rt_n rt_why; do
    rt_p=$(refusal_plain "$rt_why"); [ -n "$rt_p" ] || continue
    rt_sha=$(gh api "repos/{owner}/{repo}/pulls/$rt_n" --jq .head.sha 2>/dev/null </dev/null | tr -d '\r'); [ -n "$rt_sha" ] || continue
    grep -qx "$rt_n	$rt_sha" "$flaky_dir/refused-told.tsv" 2>/dev/null && continue
    if ! gh api "repos/{owner}/{repo}/issues/$rt_n/comments?per_page=100" --jq '.[].body' 2>/dev/null </dev/null | grep -q "<!-- queue-refused [a-z-]* $rt_sha -->"; then
      command -v gh_write >/dev/null 2>&1 || gh_write() { GH_TOKEN="${QUEUE_MERGE_TOKEN:-${GH_TOKEN:-}}" gh "$@"; }
      # A note that did not land leaves its reason in refused-tell.err (#6416), not nowhere: the step once failed with no word of why.
      queue_note_post "$rt_n" "$(refused_note "$rt_p" "$rt_sha")" >/dev/null 2>>"$flaky_dir/refused-tell.err" </dev/null || { printf 'refused note on #%s for %s not left (exit %s)\n' "$rt_n" "$rt_sha" "$?" >> "$flaky_dir/refused-tell.err" 2>/dev/null; continue; }
    fi
    printf '%s\t%s\n' "$rt_n" "$rt_sha" >> "$flaky_dir/refused-told.tsv" 2>/dev/null || true
  done
}

# passed_could_not PASSED TRIES AT: PASSED is "number<TAB>why" lines, TRIES
# tries.tsv's lines, AT the clock time the next look happens. A change that
# was tried and did not land says "Could not land: WHY; trying again at AT",
# and after PASSED_TRIES_LIMIT tries (default 3) says it needs a fix agent or
# an ask, with the minutes the tries cost; any other line is unchanged.
passed_could_not() {
  { printf '%s\n' "$2" | tr -d '\r' | awk -F'\t' 'NF >= 3 { print "T\t" $1 "\t" $2 "\t" $3 }'; printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' 'NF >= 2 && $2 != "" { print "P\t" $1 "\t" $2 }'; } | awk -F'\t' -v at="$3" -v limit="${PASSED_TRIES_LIMIT:-3}" '
    $1 == "T" { n[$2] = $3; m[$2] = $4; next }
    $1 == "P" {
      why = $3
      if (($2 in n) && n[$2] + 0 >= 1 && why !~ /^Could not land/) {
        if (n[$2] + 0 >= limit) why = sprintf("Could not land after %d tries: %s; it needs a fix agent or an ask, and the tries cost about %d runner minutes", n[$2], why, m[$2])
        else why = sprintf("Could not land: %s; trying again at %s", why, at)
      }
      printf "%s\t%s\n", $2, why
    }'
}

# drain_passed_over OPEN BASE PICK TRIED RUSH REDMAIN [TRIEDWHY]: the green
# changes aimed at BASE that this round leaves, one "number<TAB>why" a line in
# number order; why is empty when no reason applies, and the drain then lands
# it. OPEN is the round's rows (number, draft, mergeable, rollup, base); PICK
# what it lands; TRIED what this drain already tried; RUSH the rush change
# landing first and REDMAIN the red-main issue whose fix lands first, either
# empty. TRIEDWHY (tried_why_of's own lines, kept across rounds in
# tried-why.tsv) names the real reason a tried pull request did not land, read
# instead of a placeholder that promised one and gave none (#2398). A draft is
# not ready, so it is not named.
drain_passed_over() {
  printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' -v base="$2" -v pick=" $(printf '%s' "$3" | tr '\n' ' ') " -v tried=" $4 " -v rush="$5" -v red="$6" -v triedwhy="$(printf '%s' "${7:-}" | tr -d '\r')" '
    BEGIN { tn = split(triedwhy, twl, "\n"); for (ti = 1; ti <= tn; ti++) { split(twl[ti], twf, "\t"); if (twf[1] != "") tw[twf[1]] = twf[2] } }
    NF >= 5 && $5 == base && $2 == "false" && $4 == "green" && index(pick, " " $1 " ") == 0 {
      if (index(tried, " " $1 " ") > 0) why = ($1 in tw) ? tw[$1] : "this drain already tried it last round; the reason was not kept this time, and the next drain tries it again"
      else if (toupper($3) == "CONFLICTING") why = "it conflicts with main; its agent merges main in first"
      else if (rush != "") why = "a rush change (#" rush ") lands first, and this one right after"
      else if (red != "") why = "main is red (issue #" red "); the change that fixes it lands first"
      else why = ""
      printf "%s\t%s\n", $1, why
    }' | sort -n
}

# passed_round: the drain's look, once a round and after the pick, at the
# green changes the pick leaves (round, open, base, pick, tried, rush_now and
# rm_issue set by the round). Says each with its reason, keeps them in
# passed.tsv for the Queue tab, adds to the pick any it has no reason to
# leave, and sets passed_n for the round's last line.
passed_round() {
  pr_red=$(! command -v redmerged_held >/dev/null 2>&1 || redmerged_held) # red when merged, left until it or main moves (queue/red-merged.sh, #7035)
  [ -z "$pr_red" ] || pick=$(redmerged_without "$pick" "$pr_red" "${rush_now:-}")
  pr_lines=$(drain_passed_over "$open" "$base" "$pick" "$tried" "$(printf '%s' "${rush_now:-}" | awk '{ print $1 }')" "${rm_issue:-}" "$(cat "$flaky_dir/tried-why.tsv" 2>/dev/null)")
  [ -z "$pr_red" ] || pr_lines=$(redmerged_say "$pr_lines" "$pr_red")
  pr_at=$(date -d "@$(( $(date +%s) + ${QUEUE_DUE_STUCK_MINUTES:-10} * 60 ))" '+%-I:%M %p' 2>/dev/null)
  pr_lines=$(passed_could_not "$(printf '%s\n' "$pr_lines" | awk -F'\t' '$2 != ""')" "$(cat "$flaky_dir/tries.tsv" 2>/dev/null)" "${pr_at:-soon}"; printf '%s\n' "$pr_lines" | awk -F'\t' 'NF >= 1 && $1 != "" && $2 == ""')
  printf '%s\n' "$pr_lines" | awk -F'\t' '$2 != ""' > "$flaky_dir/passed.tsv" 2>/dev/null || true
  passed_n=$(printf '%s\n' "$pr_lines" | awk -F'\t' '$2 != "" { n++ } END { print n + 0 }')
  printf '%s\n' "$pr_lines" | awk -F'\t' '$2 != ""' | while IFS="$(printf '\t')" read -r pr_n pr_why; do
    say "round $round: #$pr_n is green and does not land in this round: $pr_why."
  done
  pr_add=$(printf '%s\n' "$pr_lines" | awk -F'\t' 'NF >= 1 && $1 != "" && $2 == "" { print $1 }')
  [ -n "$pr_add" ] || return 0
  say "round $round: $(printf '#%s ' $pr_add)green with nothing holding it back, so it lands now with the rest."
  pick=$(printf '%s\n%s\n' "$pick" "$pr_add" | sed '/^$/d' | sort -n -u)
}

# passed_open_say OPEN PASSED: OPEN (number, title, state, say per line) with
# each green change PASSED names (number<TAB>why per line) saying why it is
# not landing; any other row is unchanged.
passed_open_say() {
  { printf '%s\n' "$2" | tr -d '\r' | awk -F'\t' 'NF >= 2 && $2 != "" { printf "P\t%s\t%s\n", $1, $2 }'; printf '%s\n' "$1" | awk '{ print "O\t" $0 }'; } | awk -F'\t' -v OFS='\t' '
    $1 == "P" { why[$2] = $3; next }
    $1 == "O" && NF >= 4 { if ($4 == "green" && ($2 in why)) $5 = (why[$2] ~ /^Could not land/) ? why[$2] : "green, and not in this landing: " why[$2]; print $2, $3, $4, $5 }'
}

# drain_again_wanted TRIES PICKED LIMIT: "yes" when a round picked green
# changes, none of them is known to have landed, and one still has tries left.
# TRIES is tries.tsv's lines ("NUMBER<TAB>TRIES<TAB>MINUTES"; a change that
# landed is dropped from it), PICKED the numbers the drain tried, LIMIT the
# tries a change gets (PASSED_TRIES_LIMIT, default 3), so a change that cannot
# land never starts drains for ever (#3209). Pure.
drain_again_wanted() {
  printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' -v pk=" $(printf '%s' "$2" | tr '\n' ' ') " -v lim="${3:-3}" '
    NF >= 2 && index(pk, " " $1 " ") > 0 && $2 + 0 < lim { found = 1 }
    END { print (found ? "yes" : "no") }'
}

# drain_again_if_stuck BEGIN_SHA PICKED: at a drain's end, when main did not
# move though green changes were tried and one has tries left, start the next
# Queue drain and say so, so green changes never wait for an unrelated event.
drain_again_if_stuck() {
  [ -n "$(printf '%s' "$2" | tr -d ' \n')" ] || return 0
  [ "$(gitb ls-remote origin "refs/heads/$base" 2>/dev/null | cut -f1)" = "$1" ] || return 0
  ! command -v redmerged_held >/dev/null 2>&1 || set -- "$1" "$(redmerged_without "$2" "$(redmerged_held)" "")"; [ -n "$2" ] || return 0
  [ "$(drain_again_wanted "$(cat "$flaky_dir/tries.tsv" 2>/dev/null)" "$2" "${PASSED_TRIES_LIMIT:-3}")" = yes ] || { say "Green changes were tried and did not land, and no next drain is started: each has used its ${PASSED_TRIES_LIMIT:-3} tries, or none was recorded as tried; the schedule or a person starts one."; return 0; }
  [ -f "${QUEUE_DRAIN_WORKFLOW:-.github/workflows/queue-drain.yml}" ] || { say "Green changes did not land and main did not move; run --drain again."; return 0; }
  command -v gh_write >/dev/null 2>&1 || gh_write() { GH_TOKEN="${QUEUE_MERGE_TOKEN:-${GH_TOKEN:-}}" gh "$@"; }
  if gh_write api -X POST "repos/{owner}/{repo}/actions/workflows/queue-drain.yml/dispatches" -f ref="${base:-main}" >/dev/null 2>&1; then
    say "Green changes did not land and main did not move; the next drain starts now and tries them again."
  else
    say "Green changes did not land and main did not move, and the next drain could not be started; run --drain."
  fi
}

# Reading every open pull request for the round: REST lists them, and each one's state, red count and busy flag are overlaid on the snapshot.
# Sourced by plan.sh, which sets snapshot, tab, us and the other round variables; the function leaves rest_lines, pr_shas,
# held_since, pull_links, pr_list and the overlaid snapshot set for the caller (one shell, no subshell).

# pr_rows_joined PR_LIST SERVICE SNAPSHOT [HEADS]
# PR_LIST's rows (fields split by \037), each with more fields: the merge state the service holds for that pull
# request at that head commit (the first such answer; empty when it holds none or the row has no head), the
# snapshot's checks word for it (the pr row's fourth field; empty when the board does not have it), and what
# pr_heads_read's HEADS say of it: its merge state, head commit and that commit's time (empty when they say
# nothing). One process.
pr_rows_joined() {
  printf '%s\n' "$1" | tr -d '\r' | PRJ_SVC=$2 PRJ_SNAP=$3 PRJ_HEADS=${4:-} awk -F'\037' -v OFS='\037' '
    BEGIN {
      n = split(ENVIRON["PRJ_SVC"], s, "\n"); for (i = 1; i <= n; i++) { split(s[i], f, "\t"); k = f[2] SUBSEP f[3]; if (f[1] == "pull" && !(k in svc)) svc[k] = f[4] }
      n = split(ENVIRON["PRJ_SNAP"], s, "\n"); for (i = 1; i <= n; i++) { split(s[i], f, "\t"); if (f[1] == "pr" && !(f[2] in ci)) ci[f[2]] = f[4] }
      n = split(ENVIRON["PRJ_HEADS"], s, "\n"); for (i = 1; i <= n; i++) { split(s[i], f, "\t"); if (f[1] == "PR" && !(f[2] in hs)) { hs[f[2]] = f[4]; hh[f[2]] = f[3]; ht[f[2]] = f[5]; hd[f[2]] = f[6] } }
    }
    $1 != "" { st = ($3 != "" && (($1 SUBSEP $3) in svc)) ? svc[$1, $3] : ""; print $1, $2, $3, $4, $5, $6, $7, st, ci[$1], hs[$1], hh[$1], ht[$1] (hd[$1] != "" ? OFS "" hd[$1] : "") }'
}

# pr_heads_read
# Every open pull request's merge state (GitHub's mergeStateStatus, the REST mergeable_state in lower case), head
# commit (headRefOid), that commit's time and its check runs, in one GraphQL read (#3876): "PR<TAB>N<TAB>SHA<TAB>STATE
# <TAB>EPOCH" a pull request, then "CK", N, SHA, STATUS, CONCLUSION, NAME and RUN split by \037, a check run as the REST
# check runs read them. The time and the check runs are given only when the commit GitHub lists last is the head;
# otherwise that pull request is asked alone. Commit statuses are left out, as the REST read of check runs leaves
# them. Nothing when the read fails: every pull request is then asked alone, as before.
pr_heads_read() {
  gh api graphql -F owner='{owner}' -F name='{repo}' -f query='query($owner:String!,$name:String!){repository(owner:$owner,name:$name){
  pullRequests(states:OPEN,first:100){nodes{
    number headRefOid mergeStateStatus isDraft
    commits(last:1){nodes{commit{oid committedDate statusCheckRollup{contexts(first:100){nodes{__typename ... on CheckRun{name status conclusion detailsUrl} ... on StatusContext{context state}}}}}}}
  }}}}' --jq '.data.repository.pullRequests.nodes[] | . as $p | ($p.commits.nodes[0].commit // {}) as $c
    | (($c.oid // "") == ($p.headRefOid // "-")) as $same
    | (["PR", ($p.number | tostring), ($p.headRefOid // ""), (($p.mergeStateStatus // "") | ascii_downcase),
        (if $same then (($c.committedDate // "") | if . == "" then "" else (fromdateiso8601 | tostring) end) else "" end), (if $p.isDraft then "draft" else "" end)] | @tsv),
      ((if $same then ($c.statusCheckRollup.contexts.nodes // [])[] else empty end) | select(.__typename == "CheckRun")
        | ["CK", ($p.number | tostring), $p.headRefOid, ((.status // "") | ascii_downcase), ((.conclusion // "") | ascii_downcase),
           (.name // ""), ([(.detailsUrl // "") | match("/runs/([0-9]+)").captures[0].string] | .[0] // "")] | join("\u001f")),
      ((if $same then ($c.statusCheckRollup.contexts.nodes // [])[] else empty end) | select(.__typename == "StatusContext" and .context == "CI passed")
        | ["ST", ($p.number | tostring), $p.headRefOid, ((.state // "") | ascii_downcase)] | join("\u001f"))' 2>/dev/null | tr -d '\r'
}

# pr_head_jobs N SHA: phj_lines, the check runs pr_heads_read gave for pull request N at head SHA ("STATUS<TAB>CONCLUSION
# <TAB>NAME<TAB>RUN" a line, as head_check_lines prints them), and phj_found=yes when it gave any; no process started.
# Its lines are split by \037, so a check still running (no conclusion yet) keeps its fields in place.
pr_head_jobs() {
  phj_lines=""; phj_found=no; phj_said=""
  while IFS="$us" read -r phj_k phj_n phj_s phj_st phj_c phj_nm phj_r; do
    [ "$phj_n" = "$1" ] && [ "$phj_s" = "$2" ] || continue
    case "$phj_k" in ST) phj_said=$phj_st; continue ;; CK) ;; *) continue ;; esac
    phj_lines="${phj_lines}${phj_st}${tab}${phj_c}${tab}${phj_nm}${tab}${phj_r}
"; phj_found=yes
  done <<EOF_HEAD_JOBS
${pr_heads:-}
EOF_HEAD_JOBS
  phj_lines=${phj_lines%"
"}
  return 0
}

# pr_failed_runs BRANCH (#6910): pfr_rows, the failed pull request runs of BRANCH as "ID<TAB>SHA<TAB>EPOCH" lines. One
# read of the repository's failed runs serves every red change of the look (a call a change took a minute of on a large
# board); a read that came back full (100 rows) may have left a branch's runs out, so that branch is asked alone, as it
# was before. Called without a subshell, so the one read is kept for the look (pfr_bulk, pfr_bulk_read).
pr_failed_runs() {
  if [ -z "${pfr_bulk_read:-}" ]; then
    pfr_bulk=$(gh api "repos/{owner}/{repo}/actions/runs?event=pull_request&status=failure&per_page=100" --jq '.workflow_runs[] | [(.id | tostring), .head_sha, (.created_at | fromdateiso8601 | tostring), (.head_branch // "")] | @tsv' 2>/dev/null | tr -d '\r')
    pfr_bulk_read=yes
  fi
  pfr_rows=""
  if [ "$(printf '%s\n' "$pfr_bulk" | grep -c .)" -lt 100 ]; then
    pfr_rows=$(printf '%s\n' "$pfr_bulk" | PFR_B=$1 awk -F'\t' '$4 == ENVIRON["PFR_B"] { print $1 "\t" $2 "\t" $3 }')
    return 0
  fi
  pfr_rows=$(gh api "repos/{owner}/{repo}/actions/runs?branch=$1&event=pull_request&status=failure&per_page=100" --jq '.workflow_runs[] | [(.id | tostring), .head_sha, (.created_at | fromdateiso8601 | tostring)] | @tsv' 2>/dev/null | tr -d '\r')
}

read_open_pull_requests() {
  rest_lines=""; pr_shas=""; unread_prs=0
  # The changes the builder pressed Land on, from the queue's own lists: a waiting issue does not hold one of those.
  landing_asked=$({ cat .scratch/queue/rush.list; cut -f3 .scratch/queue/rush.asked; } 2>/dev/null | tr -d '\r' | tr '\n' ' ')
  # A design/spec/mocks change that says in its own title or body it is held for the owner's (or
  # builder's) read counts as held here too, the same wording reads_held() reads from an issue (#2598):
  # a synthetic "Queue: hold" line is reported so held_by() below needs no change.
  # A conditional read (look-cache-lib.sh's cond_get, #3203): a look that repeats this list from the
  # look before it asks GitHub only whether it changed.
  plan_prs_read=yes; pr_list=$(cond_get api "repos/{owner}/{repo}/pulls?state=open&per_page=100" --jq "$HOLD_WORDS_JQ_DEF"'.[] | [(.number | tostring), .head.ref, .head.sha, ([.labels[].name] | join(",")), (if (hold_words) != "" then "Queue: hold (read from its description: " + hold_words + ")" else ((.body // "") | [splits("\r?\n")] | map(select(test("^Queue: hold"; "i"))) | first // "") end), ((.body // "") | [scan("(?i)(?:closes|fixes|resolves) #([0-9]+)") | .[0]] | join(",")), ((.body // "") | ([scan("(?i)\\b(?:refs?|references|spec for|part of|relates to|related to|follows|continues|builds?|build issue|build is|implementation|implemented in):? #([0-9]+)") | .[0]] + [splits("\r?\n") | select(test("^spec:"; "i")) | scan("#([0-9]+)") | .[0]]) | join(",")), ((.body // "") | [scan("(?i)(?:^|\n)[ \t]*part of #([0-9]+):[ \t]*[^ \t\r\n]") | .[0]] | join(","))] | join("\u001f")' 2>/dev/null) || plan_prs_read=no  # a list that could not be read is not "no open pull requests" (#3876)
  pr_list=$(printf '%s\n' "$pr_list" | tr -d '\r')
  # One separator that is not whitespace, so a pull request with no hold line or no labels keeps its empty field; a tab would collapse it and shift the Closes numbers left.
  pull_links=$(pull_link_row "$pr_list"); pull_parts=$(pull_part_row "$pr_list")  # and the issues a change says "Part of #N: what is left" of, which the claim turns away as it does a Closes (#6321)
  # The service's own answer for a pull request's merge state (#3203), read once: GitHub is asked again
  # only for one whose head here does not match what the service last heard, or that it holds nothing for.
  pr_svc=$(service_plan_reads)
  # Every open pull request's merge state, head commit, its time and its jobs, in one read (pr_heads_read, #3876): asked one
  # pull request at a time, those were three calls each, over a minute of a 150-second plan on a board of 30. A pull request
  # that read leaves out is asked alone, as before.
  pr_heads=$(pr_heads_read)
  drop_heads=$(dropped_heads)  # changes the queue dropped as a batch's breaker (dropped-lib.sh, #5731)
  # Each row carries the service's answer for its head, the board's checks word and the one read's answers, joined in one
  # pass, so the loop starts no process of its own for them.
  if command -v plan_tick >/dev/null 2>&1; then plan_tick; else plan_el=${SECONDS:-0}; fi; pr_read_from=$plan_el; pr_out_of_time=0
  while IFS="$us" read -r p_num p_ref p_sha0 p_labels p_hold p_closes p_refs p_svc_state p_ci p_gstate p_gsha p_gtime p_draft; do
    [ -n "$p_num" ] || continue
    # A board with many open changes cannot spend the whole plan here (#3619): past PLAN_PR_SECONDS the rest are left out of this round's goals, said once below, and the plan goes on to publish.
    if command -v plan_tick >/dev/null 2>&1; then plan_tick; else plan_el=${SECONDS:-0}; fi
    if [ $(( plan_el - pr_read_from )) -ge "${PLAN_PR_SECONDS:-60}" ] 2>/dev/null; then
      unread_prs=$((unread_prs + 1)); pr_out_of_time=$((pr_out_of_time + 1))
      snapshot=$(printf '%s\n' "$snapshot" | awk -F'\t' -v n="$p_num" '!($1 == "pr" && $2 == n)'); continue
    fi
    plan_say "reading pull request $p_num"
    if [ -n "$p_svc_state" ]; then
      p_state=$p_svc_state; p_sha=$p_sha0
    elif [ -n "$p_gstate" ] && [ -n "$p_gsha" ]; then
      p_state=$p_gstate; p_sha=$p_gsha
    else
      p_info=$(gh api "repos/{owner}/{repo}/pulls/$p_num" --jq '[(.mergeable_state // ""), .head.sha] | @tsv' 2>/dev/null | tr -d '\r')
      p_state=${p_info%%"$tab"*}; p_sha=${p_info#*"$tab"}  # cut -f1 and -f2, a line with no tab read whole by both
    fi
    if [ -z "$p_sha" ] || [ -z "$p_state" ]; then  # GitHub returned it half read: left out of this round, said in one line (#2074)
      unread_prs=$((unread_prs + 1)); echo "could not read pull request $p_num from GitHub this round, so it is left out of the round's goals"
      snapshot=$(printf '%s\n' "$snapshot" | awk -F'\t' -v n="$p_num" '!($1 == "pr" && $2 == n)'); continue
    fi
    pr_shas="${pr_shas}${p_num}${tab}${p_sha}
  "; p_reds=0; p_say="no no no"
    # The head commit's jobs, read once for one whose board word is pending or red (plan-green-lib.sh's checks_say): a rollup still
    # reading pending after every job ended and one failed is red; one the board calls red whose jobs were only cancelled or
    # are still queued, the queue having stopped them for a batch, is waiting, never red; one whose jobs all passed keeps the
    # board's red, which then comes from outside them (a commit status). A change paused on purpose is never owed a fix (#3876).
    # A change paused on purpose is never owed a fix and never counts toward a set-aside, so what its checks say is not read: its
    # jobs and its failed runs are the calls that made this step the longest of the plan on a board with many paused changes (#5840).
    p_paused=no; case ",$p_labels," in *,[Qq][Uu][Ee][Uu][Ee]:[Pp][Aa][Uu][Ss][Ee][Dd],*) p_paused=yes ;; esac
    [ "$p_paused" = yes ] || case "$p_ci" in pending|red)
      pr_head_jobs "$p_num" "$p_sha"  # GraphQL's lines carry no commit status: the line's word is put in (#5178)
      if [ "$phj_found" != yes ]; then phj_lines=$(head_check_lines "$p_sha"); else case "$phj_lines" in *skipped*) phj_lines=$(line_checks "$phj_lines" "$p_sha" "$phj_said") ;; esac; fi
      case "$phj_lines" in *"	cancelled"*) phj_lines=$(check_lines_steps "$phj_lines") ;; esac
      p_say=$(checks_say "$phj_lines") ;;
    esac
    if [ "$p_ci" = pending ] && [ "${p_say%% *}" = yes ] && [ "${p_say##* }" = failed ]; then p_ci=red; snapshot=$(printf '%s\n' "$snapshot" | awk -F'\t' -v OFS='\t' -v n="$p_num" '$1 == "pr" && $2 == n { $4 = "red" } { print }'); fi
    if [ "$p_ci" = red ] && [ "${p_say##* }" = waiting ]; then p_ci=pending; snapshot=$(printf '%s\n' "$snapshot" | awk -F'\t' -v OFS='\t' -v n="$p_num" '$1 == "pr" && $2 == n { $4 = "pending" } { print }'); fi
    # A cancelled job whose own steps could not be read: neither red nor stopped this look, and read again at the next.
    if [ "$p_ci" = red ] && [ "${p_say##* }" = unknown ]; then p_ci=unread; snapshot=$(printf '%s\n' "$snapshot" | awk -F'\t' -v OFS='\t' -v n="$p_num" '$1 == "pr" && $2 == n { $4 = "unread" } { print }'); fi
    # A change the queue dropped as the one that broke a batch is red until a new push, whatever its own checks say (#5731).
    p_dropped=no
    if [ "$p_ci" != red ] && [ "$(dropped_at "$drop_heads" "$p_num" "$p_sha")" = yes ]; then
      case ",$p_labels," in *,[Qq][Uu][Ee][Uu][Ee]:[Pp][Aa][Uu][Ss][Ee][Dd],*) ;; *) p_dropped=yes; p_ci=red; snapshot=$(printf '%s\n' "$snapshot" | awk -F'\t' -v OFS='\t' -v n="$p_num" '$1 == "pr" && $2 == n { $4 = "red" } { print }') ;; esac
    fi
    p_mainred=none; p_redsay=""; p_mainn=0
    if [ "$p_ci" = red ] && [ "$p_dropped" = no ] && [ "$p_paused" = no ]; then
      pr_failed_runs "$p_ref"; p_runs=$pfr_rows
      p_reds=$(red_count "$(printf '%s\n' "$p_runs" | cut -f2)")
      p_redsay=$(printf '%s\n' "$p_runs" | cut -f2)
      # A red that main itself had at the time (the same check failing there) is not the pull request's own: it does not count
      # toward set-aside, and once main is right the pull request needs main merged in (the mainred field, round-lib.sh).
      if [ "$p_reds" -gt 0 ]; then
        [ -n "${main_checks_read:-}" ] || { main_checks=$(main_finished_checks); main_checks_read=yes; }
        p_fails=$(run_failed_checks "$p_runs")
        p_main=$(main_reds "$p_fails" "$main_checks" | grep -c .)
        p_mainn=$p_main
        if [ "$p_main" -gt 0 ]; then
          p_reds=$(( p_reds - p_main ))
          if [ "$p_reds" -le 0 ]; then
            p_reds=0
            if [ "$(main_now_green "$p_fails" "$main_checks")" = yes ]; then p_mainred=fixed; else p_mainred=waiting; fi
          fi
        fi
      fi
    fi
    # Someone else on it? Only for one the drive would send an agent to (it conflicts or is red): a head commit under 10 minutes (red) or 30 (conflicting)
    # old means an agent is at work. Comments, the drive's own posts, a worktree and a check re-run never count: none ends when an
    # agent does, so a pull request nobody works would wait for ever.
    p_busy=no; p_head=; p_wait=30; [ "$p_ci" != red ] || p_wait=10
    if [ "$p_state" = dirty ] || [ "$p_ci" = red ]; then
      p_head=$p_gtime; [ -n "$p_head" ] && [ "$p_gsha" = "$p_sha" ] || p_head=$(gh api "repos/{owner}/{repo}/commits/$p_sha" --jq '.commit.committer.date | fromdateiso8601' 2>/dev/null | tr -d '\r')
      p_busy=$(recently_touched "$p_head" "" "$(date +%s)" "$p_wait")
      # An agent that ended (every claim on the issue the change closes released, the last one after the push) is nobody: no wait at all.
      p_issue=${p_closes%%,*}
      if [ "$p_busy" = yes ] && [ -n "$p_issue" ] && [ -n "$p_head" ]; then
        p_cl=$(gh api "repos/{owner}/{repo}/issues/$p_issue/comments?$(comments_page $p_issue)" --jq 'reverse | [.[] | select(.body | test("^Claim(: | released: )"))] | reverse | .[] | [.id, (.created_at | fromdateiso8601), (.body | split("\n")[0])] | @tsv' 2>/dev/null | tr -d '\r')
        p_cl=$(printf '%s\n%s\n' "$p_cl" "$(claim_held_lines "$p_issue")" | sed '/^$/d')
        [ "$(claim_ended "$p_cl" "$p_head")" = yes ] && p_busy=no
      fi
    fi
    p_pend=no; if [ "$p_ci" = red ] && [ "$p_dropped" = no ]; then p_pend=${p_say#* }; p_pend=${p_pend%% *}; case ",$p_labels," in *,[Qq][Uu][Ee][Uu][Ee]:[Pp][Aa][Uu][Ss][Ee][Dd],*) p_pend=paused ;; esac; fi  # a red from an older commit is not the newest commit failing; a paused one is not owed a fix (#3876)
    # A red the round waits on (its newest commit's checks still running, or its reds from main) is timed from that commit.
    if [ "$p_ci" = red ] && { [ "$p_pend" = yes ] || [ "$p_mainred" = waiting ]; }; then
      [ -n "$p_head" ] || { [ -n "$p_gtime" ] && [ "$p_gsha" = "$p_sha" ] && p_head=$p_gtime; } || p_head=$(gh api "repos/{owner}/{repo}/commits/$p_sha" --jq '.commit.committer.date | fromdateiso8601' 2>/dev/null | tr -d '\r')
      held_since="${held_since:-}${p_num}${tab}${p_head}
"
    fi
    # A hold read only from the description's wording ends with the builder's answer (#4781): the label is off and the question has an approval after it.
    case "$p_hold" in "Queue: hold (read from its"*)
      held_by "$p_labels" "" >/dev/null
      if [ "$hb" != yes ] && [ "$(words_hold_cleared "$p_num" "$p_closes")" = yes ]; then p_hold=""; fi ;;
    esac
    held_by "$p_labels" "$p_hold" >/dev/null; p_at=""; p_go=""; p_rw=""; p_why=""
    # Held through its waiting issue, label or not: never landing, and no agent brings it up to date (#5901).
    [ "$hb" = yes ] || [ -z "$p_closes" ] || [ -z "${PLAN_WAITING:-}" ] || hb=$(held_through_issue "$p_num" "$p_closes" "$PLAN_WAITING" "$landing_asked")
    if [ "$hb" = yes ]; then p_why=hold
    elif [ "$p_ci" != red ]; then
      case ",$p_labels," in *,[Qq][Uu][Ee][Uu][Ee]:[Pp][Aa][Uu][Ss][Ee][Dd],*) p_why=paused ;; esac
      [ -n "$p_why" ] || [ "$p_draft" != draft ] || p_why=draft
    fi
    [ -z "$p_why" ] || hb=yes  # paused by a person, held or a draft: nobody lands it and no agent is sent (#4180)
    if [ -n "$p_why" ]; then left_closes="${left_closes:-}${p_closes},"; else live_closes="${live_closes:-}${p_closes},"; fi  # what each closes, for the round's slots (#4819)
    case "$p_head" in ''|*[!0-9]*) ;; *) p_at=$(clock_of "$p_head"); p_go=$(clock_of "$(( p_head + p_wait * 60 ))") ;; esac
    [ -z "$p_redsay" ] || p_rw=$(reds_words "$p_redsay" "$p_mainn")
    [ "$p_dropped" = no ] || p_rw=$DROPPED_WORDS
    rest_lines="${rest_lines}${p_num}${tab}${p_state}${tab}${p_reds}${tab}${hb}${tab}${p_busy}${tab}${p_pend}${tab}${p_mainred}${tab}${p_at}${tab}${p_go}${tab}${p_rw}${tab}${p_why}
"
  done <<EOF_PRS
$(pr_rows_joined "$pr_list" "$pr_svc" "$snapshot" "$pr_heads")
EOF_PRS
  [ "$pr_out_of_time" -eq 0 ] || echo "read ${pr_out_of_time} pull request(s) not at all: reading them ran past ${PLAN_PR_SECONDS:-60} seconds, so they are left out of this round's goals and read on the next look"
  LEFT_ALONE_ISSUES=$(only_left_alone "${left_closes:-}" "${live_closes:-}" | tr '\n' ' '); export LEFT_ALONE_ISSUES  # in-progress issues of a left-alone change take no slot (#4819)
  [ -n "$rest_lines" ] && snapshot=$(overlay_rest "$snapshot" "$rest_lines")
}

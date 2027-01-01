#!/bin/sh
# What may be queued, and what is wrong with a pull request that may
# not: its folder, its migrations, its head, a hold, a conflict, a red run.
# Sourced by scripts/ci/merge-queue.sh; functions only.
[ -z "${here:-}" ] || [ ! -f "$here/queue/join.sh" ] || . "$here/queue/join.sh" # lists that join line by line

# worktree_of BRANCH: the local worktree that has the branch checked out.
worktree_of() {
  command -v worktree_for_branch >/dev/null 2>&1 || return 0
  worktree_for_branch "$(worktree_branches "$(git worktree list --porcelain)")" "$1"
}

# folder_blocks PR: print why a PR may not be queued when its worktree has
# uncommitted files outside .scratch/. The folder is checked when the PR is
# queued, not after the merge, so a file written minutes before is caught.
folder_blocks() {
  fb_branch=$(pr_field "$1" 1)
  fb_path=$(worktree_of "$fb_branch")
  [ -n "$fb_path" ] || return 0
  fb_dirty=$(dirty_non_scratch "$(git -C "$fb_path" status --porcelain 2>/dev/null)")
  [ -n "$fb_dirty" ] || return 0
  printf 'its worktree has %s uncommitted file(s) outside .scratch/, first: %s\n' \
    "$(printf '%s\n' "$fb_dirty" | wc -l | tr -d ' ')" "$(printf '%s\n' "$fb_dirty" | head -n 1)"
}

# migration_blocks PR: print why a PR may not merge yet when it adds a
# migration that its own copy of the manual does not mark as done. A change
# that needs a migration run merges after the run, not before. The manual
# is SETUP.md or the "manual" line in setup-paths.txt; migrations are the
# "migration" kind in .claude/numbering.txt.

# fetch_pr_head PR [DIR]: put the pull request's head commit at
# refs/queue/pr-PR (in DIR, default here) and print it. GitHub's pull ref
# (refs/pull/N/head) can lag the branch by half an hour, so when it is not
# the head the pull request reports, the branch itself is fetched. Prints
# nothing and returns 1 when neither has the head yet, with the reason in
# $fph_why.
fetch_pr_head() {
  fph_dir=${2:-.}
  fph_want=$(pr_field "$1" 2)
  [ -z "$fph_want" ] || [ "$(git -C "$fph_dir" rev-parse -q --verify "refs/queue/pr-$1" 2>/dev/null)" != "$fph_want" ] || { printf '%s\n' "$fph_want"; return 0; } # already here (#6119)
  gitb -C "$fph_dir" fetch -q origin "+refs/pull/$1/head:refs/queue/pr-$1" 2>/dev/null || true
  fph_got=$(git -C "$fph_dir" rev-parse -q --verify "refs/queue/pr-$1" 2>/dev/null || true)
  if [ -n "$fph_want" ] && [ "$fph_got" != "$fph_want" ]; then
    fph_branch=$(pr_field "$1" 1)
    if [ -n "$fph_branch" ] && gitb -C "$fph_dir" fetch -q origin "+refs/heads/$fph_branch:refs/queue/pr-$1" 2>/dev/null; then
      fph_got=$(git -C "$fph_dir" rev-parse -q --verify "refs/queue/pr-$1" 2>/dev/null || true)
    fi
  fi
  if [ -z "$fph_got" ]; then fph_why="its head could not be fetched"; return 1; fi
  if [ -n "$fph_want" ] && [ "$fph_got" != "$fph_want" ]; then
    fph_why="GitHub's copy of it is behind its branch (has $(printf '%.7s' "$fph_got"), the branch is at $(printf '%.7s' "$fph_want")); GitHub usually catches up within minutes, so it waits for the next round, not a failure"
    return 1
  fi
  printf '%s\n' "$fph_got"
}

migration_blocks() {
  # No numbering line used to end the gate here and let unrun migrations through (#7211); now added files under migrations/ are held.
  mb_glob=""
  [ ! -f .claude/numbering.txt ] || mb_glob=$(numbering_glob "$(cat .claude/numbering.txt)" migration)
  mb_manual=SETUP.md
  [ -f "$here/setup-paths.txt" ] && mb_manual=$(setup_manual "$(cat "$here/setup-paths.txt")")
  # A gate that cannot look must block, not pass: a fetch that failed once
  # let two unrun migrations onto main.
  # Fetch the pull request into a ref of its own: FETCH_HEAD named main, so the gate compared main with itself and let three unrun migrations through.
  gitb fetch -q origin "+refs/heads/$base:refs/remotes/origin/$base" 2>/dev/null || { echo "its migrations could not be checked (fetching $base failed); it waits for the next round"; return 0; }
  mb_head=$(fetch_pr_head "$1") || { echo "its migrations could not be checked yet: $fph_why"; return 0; }
  mb_added=$(gitb diff --name-only --diff-filter=A "origin/$base...$mb_head" 2>/dev/null)
  # Files under a migrations folder the glob misses mean the glob is wrong; say so.
  mb_stray=$(printf '%s\n' "$mb_added" | tr '\\' '/' | awk '/(^|\/)migrations\//' | while IFS= read -r mb_f; do
    [ -n "$mb_f" ] || continue
    [ -n "$mb_glob" ] || { printf '%s\n' "$mb_f"; continue; }
    set -f; case "$mb_f" in $mb_glob) ;; *) printf '%s\n' "$mb_f" ;; esac; set +f
  done | head -n 1)
  if [ -n "$mb_stray" ] && [ -z "$mb_glob" ]; then echo "it adds $mb_stray under a migrations folder that the migration glob in .claude/numbering.txt (none is set) does not match; add a migration line there so the gate can see it"; return 0; fi
  [ -n "$mb_glob" ] || return 0
  if [ -n "$mb_stray" ]; then echo "it adds $mb_stray under a migrations folder that the migration glob in .claude/numbering.txt ($mb_glob) does not match; fix the glob so the gate can see it"; return 0; fi
  mb_pending=$(pending_migrations "$(gitb show "$mb_head:$mb_manual" 2>/dev/null)" "$mb_added" "$mb_glob")
  [ -n "$mb_pending" ] || return 0
  printf '%s\n' "$mb_pending" | head -n 1 | awk -F'\t' -v m="$mb_manual" '{ printf "it adds migration %s, which is %s in %s; run it, mark it Done in the manual on this branch, then queue it again\n", $1, $2, m }'
}

# release_quiet_paths: a plugin release's own files, and the lists the queue makes when a change lands
# (#3608); main moving only in them is not main moving at all (#2915, #3144).
release_quiet_paths() { printf '%s\n' "plugin/package.json" "plugin/templates/KNOWN.txt" "plugin/.claude-plugin/plugin.json" "plugin/README.md" "plugin/shipped-manifest.json"; }

# diff_names_quiet_filter NAMES: NAMES (one changed path a line) with
# release_quiet_paths left out, so classify_paths never reads a release's
# own files as main having moved (#2915). Pure.
diff_names_quiet_filter() {
  dqf_quiet=" $(release_quiet_paths | tr '\n' ' ') "
  printf '%s\n' "$1" | tr -d '\r' | while IFS= read -r dqf_f; do [ -n "$dqf_f" ] || continue; case "$dqf_quiet" in *" $dqf_f "*) continue ;; esac; printf '%s\n' "$dqf_f"; done
}

# update_inflight_block PR: why PR's own "bring main in" update may not
# start now: another pull request's is recorded and not yet resolved (its
# head still the one before its update, or its new head's checks still
# pending). At most one runs at a time (#2915). A record past
# QUEUE_UPDATE_TIMEOUT_SECONDS (40 minutes) is given up on.
update_inflight_block() {
  uib_rec=$(tail -n 1 "$flaky_dir/update-inflight.tsv" 2>/dev/null || true) # no record yet is the plain case on a fresh checkout; under set -e a failing tail ended the whole landing (#4472)
  [ -n "$uib_rec" ] || return 0
  uib_pr=$(printf '%s' "$uib_rec" | cut -f1); uib_oldhead=$(printf '%s' "$uib_rec" | cut -f2); uib_at=$(printf '%s' "$uib_rec" | cut -f3)
  [ -n "$uib_pr" ] && [ "$uib_pr" != "$1" ] || return 0
  [ $(( $(date +%s) - ${uib_at:-0} )) -lt "${QUEUE_UPDATE_TIMEOUT_SECONDS:-2400}" ] || return 0
  rm -f "$flaky_dir/pr-$uib_pr.tsv" 2>/dev/null
  uib_newhead=$(pr_field "$uib_pr" 2 || true)
  [ "$uib_newhead" = "$uib_oldhead" ] || [ "$(pr_rollup "$uib_newhead" || true)" = pending ] || return 0
  printf 'another change (#%s) is already being brought up to date with main; at most one runs at a time, so this one waits for the next round\n' "$uib_pr"
}

# update_inflight_record PR OLDHEAD: records PR's update from OLDHEAD, read by update_inflight_block.
update_inflight_record() { mkdir -p "$flaky_dir" 2>/dev/null || true; printf '%s\t%s\t%s\n' "$1" "$2" "$(date +%s)" > "$flaky_dir/update-inflight.tsv" 2>/dev/null || true; }

# runs_on_diff_changed DIFFTEXT: "yes" when a workflow diff adds or removes
# a "runs-on:" line (#2937). Pure.
runs_on_diff_changed() { if printf '%s\n' "$1" | grep -qE '^[+-][[:space:]]*runs-on:'; then echo yes; else echo no; fi; }

# runs_on_blocks PR [WT]: why PR may not join a multi-member batch: its own
# diff moves a runs-on line, risking a label none of your runners carries
# yet stalling the whole batch (#2937).
runs_on_blocks() {
  [ "$(runs_on_diff_changed "$(gitb -C "${2:-.}" diff "origin/$base...refs/queue/pr-$1" -- .github/workflows/ 2>/dev/null)")" = yes ] || return 0
  printf 'it changes which machines a build asks for; it runs alone first, not grouped with others, so a label none of your runners carries yet never stalls the rest; it lands alone on the next pass\n'
}

# serial_one PR: today's behavior for one PR.
# pr_held PR: why this pull request is held, or nothing.
pr_held() {
  # One call, not two: a pull request carries the labels of its issue. The
  # labels come first, then a record separator, then the body.
  ph_rs=$(printf '\036')
  ph_raw=$(gh api "repos/{owner}/{repo}/pulls/$1" --jq '([.labels[].name] | join("\n")) + "\u001e" + (.body // "")' 2>/dev/null)
  ph_why=$(held_reason "${ph_raw%%"$ph_rs"*}" "${ph_raw#*"$ph_rs"}"); [ -z "$ph_why" ] || [ "$ph_why" = "${PAUSED_WHY:-}" ] || [ "$ph_why" = "${APPROVAL_WHY:-}" ] || settle_held "$1"; printf '%s' "$ph_why" # a pause, or a wait for Land, asks nobody
}

# why_red PR: the failing check runs on the pull request's head, by name,
# and the first lines of each job's log that look like an error, so
# "failed CI twice" comes with its cause instead of three more calls.
why_red() {
  wr_sha=$(pr_field "$1" 2)
  wr_jobs=$(gh api "repos/{owner}/{repo}/commits/$wr_sha/check-runs?per_page=100" --jq '.check_runs[] | select(.conclusion == "failure" or .conclusion == "startup_failure" or .conclusion == "action_required" or .conclusion == "timed_out") | "\(.name)\t\(.id)"' 2>/dev/null || true)
  [ -n "$wr_jobs" ] || { echo "    (no failing check run on its head commit now; it may have gone green since)"; return 0; }
  printf '%s\n' "$wr_jobs" | while IFS="$tab" read -r wr_name wr_id; do
    [ -n "$wr_name" ] || continue
    wr_lines=$(gh api "repos/{owner}/{repo}/actions/jobs/$wr_id/logs" 2>/dev/null | tr -d '\r' | grep -E 'error|Error|FAIL|AssertionError' | grep -v '^[[:space:]]*$' | head -n 3 | cut -c1-160)
    if [ -n "$wr_lines" ]; then
      echo "    $wr_name failed:"
      printf '%s\n' "$wr_lines" | sed 's/^/      /'
    else
      echo "    $wr_name failed (its log could not be read; open the run)"
    fi
  done
}

# notify_conflict PR FILES WITH: comment on the pull request and label it
# state:blocked, once per head commit, so the owning agent finds the
# conflict on its next session instead of it waiting until someone looks.
notify_conflict() {
  nc_sha=$(pr_field "$1" 2)
  nc_seen="$flaky_dir/noticed"
  grep -qx "$1 $nc_sha" "$nc_seen" 2>/dev/null && return 0
  # A clash with main is marked in the comment itself, so a drain on
  # another machine (the scheduled one) never comments twice on one head.
  nc_mark=""
  if [ "$3" = main ] && [ -n "$nc_sha" ]; then
    if unstick_marks "$(gh api "repos/{owner}/{repo}/issues/$1/comments?per_page=100" --jq '.[].body' 2>/dev/null)" | grep -qx "clash $nc_sha"; then
      echo "$1 $nc_sha" >> "$nc_seen"; return 0
    fi
    nc_mark=$(printf '\n%s' "$(unstick_mark clash "$nc_sha")")
  fi
  queue_note_post "$1" "$(conflict_notice "$2" "$3" "${4:-}")$nc_mark" >/dev/null 2>&1 || return 0
  nc_cur=$(gh api "repos/{owner}/{repo}/issues/$1/labels" --jq '.[].name' 2>/dev/null || true)
  nc_label=$(state_label blocked "$(project_label_form)")
  state_labels_json "$nc_cur" "$nc_label" | gh_write api -X PUT "repos/{owner}/{repo}/issues/$1/labels" --input - >/dev/null 2>&1 || true
  echo "$1 $nc_sha" >> "$nc_seen"
  say "  #$1: commented with the conflicting files and labeled it $nc_label."
}

# ready_others EXCLUDE: the open pull requests aimed at the base, not
# drafts, green and not conflicting with main, other than EXCLUDE.
ready_others() {
  gh api "repos/{owner}/{repo}/pulls?state=open&per_page=100" --jq '.[] | [.number, (.draft | tostring), .head.sha, .base.ref] | @tsv' 2>/dev/null \
    | while IFS="$tab" read -r r_num r_draft r_sha r_base; do
      [ -n "$r_num" ] && [ "$r_draft" = false ] && [ "$r_base" = "$base" ] || continue
      case " $1 " in *" $r_num "*) continue ;; esac
      [ "$(pr_rollup "$r_sha")" = green ] || continue
      [ "$(mergeable_word "$(pr_field "$r_num" 5)")" != CONFLICTING ] || continue
      [ -z "$(pr_held "$r_num")" ] || continue
      printf '%s ' "$r_num"
    done
}

# run_jobs_text RUN_ID: one line per job of a CI run for outside_cause,
# "name<TAB>conclusion<TAB>failed step<TAB>annotations and error lines";
# the annotations and the log are read only for a job that did not pass.
run_jobs_text() {
  gh api "repos/{owner}/{repo}/actions/runs/$1/jobs?per_page=100" --jq '.jobs[] | [.name, (.conclusion // ""), ([.steps[]? | select(.conclusion == "failure") | .name][0] // ""), (.id | tostring)] | @tsv' 2>/dev/null | tr -d '\r' \
  | while IFS="$tab" read -r rj_name rj_conc rj_step rj_id; do
    [ -n "$rj_name" ] || continue
    rj_text=""
    case "$rj_conc" in
      success|skipped|neutral|'') ;;
      *)
        if [ "$rj_name" != "${QUEUE_SUMMARY_CHECK:-CI passed}" ]; then
          rj_text="$(gh api "repos/{owner}/{repo}/check-runs/$rj_id/annotations" --jq '[.[].message] | join("; ")' 2>/dev/null) $(gh api "repos/{owner}/{repo}/actions/jobs/$rj_id/logs" 2>/dev/null | machine_fault_clean | grep -iE "error|eperm|ebusy|lockfile|$(machine_fault_ere)" | head -n 12)"
        fi ;;
    esac
    printf '%s\t%s\t%s\t%s\n' "$rj_name" "$rj_conc" "$rj_step" "$(printf '%s' "$rj_text" | tr '\t\r\n' '   ' | cut -c1-2000)"
  done
}

# unstick_one: at a drain's end, unstick what it can of the open pull
# requests, in number order, from the rules unstick_candidates,
# unstick_busy, outside_cause and unstick_action give each one (#2565):
# every real clash is flagged at once, in the same pass, since a comment costs no runner; at most one is brought
# up to date or has its CI re-run, never two (scripts/ci/QUEUE.md, "Unsticking"). A second clash that merges cleanly
# waits for its turn, next drain. Held pull requests, an open batch's members and everything while a rush change
# lands are left alone. QUEUE_UNSTICK=off turns it off.
unstick_one() {
  [ "${QUEUE_UNSTICK:-on}" != off ] || return 0
  # A missing list means no rush.
  { [ ! -f "$flaky_dir/rush.list" ] || [ -z "$(tr -d ' \r\n' < "$flaky_dir/rush.list" 2>/dev/null)" ]; } && [ -z "$(awk -F'\t' '$6 != "batch"' "$flaky_dir/rush.paused" 2>/dev/null)" ] || return 0 # nor while checks are paused for one
  rm -f "$flaky_dir/pr-"*.tsv 2>/dev/null
  us_listed=$(gh api "repos/{owner}/{repo}/pulls?state=open&per_page=100" --jq '.[] | [.number, (.draft | tostring), .head.sha, .base.ref] | @tsv' 2>"$gh_err") || { say "Unsticking: the open pull requests could not be listed; nothing done."; return 0; }
  us_listed=$(drop_members "$us_listed" "${held:-} ${members:-} $(awk -F'\t' '$6 == "batch" { print $1 }' "$flaky_dir/rush.paused" 2>/dev/null | tr '\n' ' ')") # one waiting for a batch is passed by
  us_open=$(printf '%s\n' "$us_listed" | tr -d '\r' | while IFS="$tab" read -r us_n us_d us_sha us_b; do
    [ -n "$us_n" ] && [ "$us_d" = false ] && [ "$us_b" = "$base" ] || continue
    printf '%s\t%s\t%s\t%s\t%s\n' "$us_n" "$us_d" "$(mergeable_word "$(pr_field "$us_n" 5)")" "$(pr_rollup "$us_sha")" "$us_b"
  done)
  us_busy=$(unstick_busy "$us_open" "$base")
  gitb fetch -q origin "+refs/heads/$base:refs/remotes/origin/$base" 2>/dev/null || { say "Unsticking: $base could not be fetched; nothing done."; return 0; }
  us_started=no
  for us_pr in $(unstick_candidates "$us_open" "$base"); do
    us_row=$(printf '%s\n' "$us_open" | awk -F'\t' -v n="$us_pr" '$1 == n { print; exit }')
    us_mw=$(printf '%s' "$us_row" | cut -f3); us_roll=$(printf '%s' "$us_row" | cut -f4)
    us_head=$(fetch_pr_head "$us_pr") || continue
    us_behind=$(gitb rev-list --count "$us_head..origin/$base" 2>/dev/null || echo 0)
    us_merges=yes; us_files=""; us_union=""
    us_mt=$(merge_tree_plain --write-tree --name-only "origin/$base" "$us_head" 2>/dev/null) && us_rc=0 || us_rc=$?
    case $us_rc in
      0) ;;
      1) us_merges=no; us_files=$(printf '%s\n' "$us_mt" | sed -n '2,$p' | sed '/^$/,$d'); if joined_by_rules "$us_head" >/dev/null 2>&1; then us_merges=yes; us_union=yes; fi ;; # a clash only in joined lists is none (queue/join.sh)
      *) continue ;;
    esac
    us_runs=$(gh api "repos/{owner}/{repo}/actions/workflows/${QUEUE_CI_WORKFLOW:-ci.yml}/runs?head_sha=$us_head&per_page=10" --jq '.workflow_runs[] | [(.id | tostring), .status] | @tsv' 2>/dev/null | tr -d '\r')
    us_run=none; us_rid=""
    if [ -n "$us_runs" ]; then
      us_run=done; us_rid=$(printf '%s\n' "$us_runs" | head -n 1 | cut -f1)
      printf '%s\n' "$us_runs" | awk -F'\t' '$2 != "completed" { b = 1 } END { exit !b }' && us_run=busy
    fi
    us_cause=""
    if [ "$us_roll" = red ] && [ "$us_run" = done ]; then us_cause=$(outside_cause "$(run_jobs_text "$us_rid")" "${QUEUE_SUMMARY_CHECK:-CI passed}"); fi
    [ "$us_roll" = cancelled ] && us_cause=${us_cause:-a cancelled run}
    us_marks=$(unstick_marks "$(gh api "repos/{owner}/{repo}/issues/$us_pr/comments?per_page=100" --jq '.[].body' 2>/dev/null)")
    us_act=$(unstick_action "$(printf '%s\t%s\t%s\t%s\t%s\t%s\t%s' "$us_mw" "$us_roll" "$us_head" "$us_behind" "$us_merges" "$us_cause" "$us_run")" "$us_marks" "$us_busy")
    case "$us_act" in
      clash)
        # A comment costs no runner, so every real clash is named in the same pass, not one per drain; a clash only in the
        # generated lists is healed instead (unstick_clash), and that starts CI like an update.
        unstick_clash "$us_pr" "$us_head" "$us_files" "$us_busy" "$us_started" && us_started=yes
        continue ;;
      update)
        [ "$us_started" = no ] || { say "Unsticking: #$us_pr is also behind $base and merges cleanly; its turn is next drain, once this one's CI is running."; continue; }
        if [ "$us_union" = yes ]; then unstick_join "$us_pr" "$us_head" || true; continue; fi # GitHub's update-branch refuses a join of lists
        if gh_write api -X PUT "repos/{owner}/{repo}/pulls/$us_pr/update-branch" >/dev/null 2>"$gh_err"; then
          say "Unsticking: #$us_pr $( [ "$us_mw" = CONFLICTING ] && echo "showed a clash with $base that merges cleanly" || echo "was $us_behind commit(s) behind $base" ); merged $base into it, and CI runs on the new commit."
          # One comment with a hidden mark carrying when, so the card says main is being brought in and since when.
          queue_note_post "$us_pr" "The merge queue brought $base into this change; its checks run again on the new commit.

<!-- merge-queue:bringing-main $(date -u +%Y-%m-%dT%H:%M:%SZ) -->" >/dev/null 2>&1 || true
          sync_worktree "$(pr_field "$us_pr" 1)"
          us_started=yes
        else
          rate_stop
          say "Unsticking: GitHub refused to merge $base into #$us_pr: $(head -n 1 "$gh_err" 2>/dev/null | tr -d '\r')"
        fi
        continue ;;
      rerun)
        [ "$us_started" = no ] || { say "Unsticking: #$us_pr is also stopped outside its code; its turn is next drain, once this one's CI is running."; continue; }
        if gh_write api -X POST "repos/{owner}/{repo}/actions/runs/$us_rid/rerun-failed-jobs" >/dev/null 2>&1 || gh_write api -X POST "repos/{owner}/{repo}/actions/runs/$us_rid/rerun" >/dev/null 2>&1; then
          queue_note_post "$us_pr" "$(unstick_rerun_note "${us_cause:-no checks on its head commit}" "$us_head")" >/dev/null 2>&1 || true
          say "Unsticking: #$us_pr stopped for ${us_cause:-no checks on its head commit}, not its code; started its CI again, once for this commit."
          us_started=yes
        else
          say "Unsticking: GitHub refused to re-run CI on #$us_pr."
        fi
        continue ;;
      cannot)
        say "Unsticking: #$us_pr has no CI run on its head commit and is up to date with $base, so there is nothing to re-run; a pull request's CI starts on a push to it, so its agent pushes." ;;
    esac
  done
  return 0
}


# Sourced by session-brief.sh: the slots that read only local files and
# git, and the cached slow lines, each a function run in the background into
# its own file. Uses the hook's has, add, cached and the facts it found once.

. "$here/session-brief-handoff.sh"
. "$here/session-brief-answers.sh"

# Main
s_main() {
  has main || return 0
  if [ "$have_git" = yes ]; then
    log=$(git log --oneline -5 2>/dev/null)
    dirty=$(git status --porcelain 2>/dev/null | head -n 1)
    add "Main:"
    [ -n "$log" ] && add "$log"
    if [ -n "$dirty" ]; then add "The working tree has uncommitted changes."; else add "The working tree is clean."; fi
  else
    add "Main: (unavailable)"
  fi
}

# Queue
s_queue() {
  has queue && [ -n "$queue_glob" ] || return 0
  newest=""; newest_m=0
  for f in $queue_glob; do
    [ -f "$f" ] || continue
    m=$(stat -c %Y "$f" 2>/dev/null || stat -f %m "$f" 2>/dev/null || echo 0)
    if [ "$m" -gt "$newest_m" ]; then newest_m=$m; newest=$f; fi
  done
  if [ -n "$newest" ]; then
    now=$(date +%s)
    if [ "$(log_is_recent "$newest_m" "$now")" = yes ]; then
      add "Queue: ran in the last two hours. Last line: $(tail -n 1 "$newest" 2>/dev/null)"
      # A step an agent held until another pull request landed is due: the drain named its session.
      wake=$(brief_wake_lines "$(cat "$newest" 2>/dev/null)")
      [ -z "$wake" ] || add "$wake"
    else
      add "Queue: no run in the last two hours."
    fi
  fi
  return 0
}

# Waits for a runner this week, from the queue's own log, and the machine
# line when its runners exceed one per two cores. Local files only, no
# network call; each says nothing when there is nothing to say.
s_waits() {
  wl_file=.scratch/queue/waits.tsv
  if [ ! -f "$wl_file" ] && [ -n "$sb_common" ]; then
    wl_file="$sb_common/.scratch/queue/waits.tsv"
  fi
  if [ -f "$wl_file" ]; then
    wl=$(waits_line "$(tail -n 500 "$wl_file" 2>/dev/null)" "$(date +%s)")
    [ -n "$wl" ] && add "Runners: $wl"
  fi
  # #4915: what the service refused since yesterday, from the fallback log: posted with the builder's own sign-in, and why.
  fb_dir=$(git rev-parse --git-common-dir 2>/dev/null | tr -d '\r')
  fb_file=${SIPNSHIP_FALLBACK_LOG:-${fb_dir:+$fb_dir/sipnship-fallbacks.log}}
  if [ -n "$fb_file" ] && [ -f "$fb_file" ]; then
    fb=$(awk -F'\t' -v since="$(( $(date +%s) - 172800 ))" '$1 >= since && $3 != "" { n++; r[$3]++ } END { if (n) { s = ""; for (k in r) s = s (s == "" ? "" : ", ") r[k] " " k; print n "\t" s } }' "$fb_file" 2>/dev/null)
    [ -z "$fb" ] || add "Service refusals: ${fb%%	*} posted with your own sign-in since yesterday (${fb#*	}). A service that keeps refusing shows here."
  fi
  # #5895: a sign-in header kept in the checkout's own settings overrides every sign-in git would use, for every worktree.
  if [ -n "$fb_dir" ] && [ -f "$fb_dir/config" ]; then
    hd=$(git config --file "$fb_dir/config" --name-only --get-regexp '^http\..*extraheader$' 2>/dev/null | head -n 1 | tr -d '\r')
    [ -z "$hd" ] || add "Git sign-in: this checkout's settings hold a sign-in header ($hd), which overrides the saved sign-in and makes every push and fetch from it fail. Remove it with: git config --unset-all $hd"
  fi
  # Sign-in helpers waiting on a window nobody will answer.
  si=$(run_bounded 5 sh "$here/../../scripts/machine/git-signin-check.sh" line 2>/dev/null)
  [ -n "$si" ] && add "Runner machine: $si"
  if [ -f "$ml_file" ]; then
    ml=$(machine_brief_line "$(head -n 1 "$ml_file" 2>/dev/null)")
    [ -n "$ml" ] && add "Runner machine: $ml."
  fi
  # The watchdog's words beside the machine line: what it ended in the last
  # day (said once, when it happened), and a warning while memory is close to full.
  wd_dir=$(dirname "$ml_file")
  wd_now=$(date +%s)
  if [ -f "$wd_dir/watchdog-said.txt" ]; then
    wd=$(awk -F'\t' -v n="$wd_now" 'NF >= 2 && n - $1 < 86400 { print $2 }' "$wd_dir/watchdog-said.txt" 2>/dev/null)
    [ -n "$wd" ] && printf '%s\n' "$wd" | while IFS= read -r wd_line; do add "Runner machine: $wd_line"; done
  fi
  if [ -f "$wd_dir/temp-said.txt" ]; then
    wd=$(awk -F'\t' -v n="$wd_now" 'NF >= 2 && n - $1 < 86400 { print $2 }' "$wd_dir/temp-said.txt" 2>/dev/null)
    [ -n "$wd" ] && add "This machine: $wd"
  fi
  if [ -f "$wd_dir/watchdog-warn.txt" ]; then
    wd=$(awk -F'\t' -v n="$wd_now" 'NF >= 2 && n - $1 < 600 { print $2 }' "$wd_dir/watchdog-warn.txt" 2>/dev/null)
    [ -n "$wd" ] && add "Runner machine: $wd"
  fi
  return 0
}

# Leftover work and worktrees: local git only, one call each. The stale
# worktrees line after it comes from the board's slot, which has the facts.
s_leftover() {
  has leftover && [ "$have_git" = yes ] || return 0
  default=$(git symbolic-ref --quiet --short refs/remotes/origin/HEAD 2>/dev/null || echo main)
  refs=$(git for-each-ref --format="%(refname:short)%09%(ahead-behind:$default)" refs/heads 2>/dev/null) || refs=""
  left=$(leftover_summary "$refs" 5)
  [ -n "$left" ] && add "$left"
  wt=$(worktree_summary "$(git worktree list --porcelain 2>/dev/null)")
  [ -n "$wt" ] && add "$wt"
  return 0
}

# Template drift: the project's copies of the plugin's scripts against the
# installed plugin. Local file comparisons only, in one awk for every file.
# A project that never refreshes them runs an old merge queue while the
# plugin has moved on.
s_drift() {
  has leftover && [ -f "$here/../../templates/OWNED.txt" ] && [ -f "$here/../../scripts/sync/sync-lib.sh" ] && [ -d scripts/ci ] || return 0
  . "$here/../../scripts/sync/sync-lib.sh"
  t_counts=$(owned_drift "$(owned_paths "$(cat "$here/../../templates/OWNED.txt")")" "$here/../../templates")
  t_old=${t_counts%%	*}; t_missing=${t_counts##*	}
  if [ $((t_old + t_missing)) -gt 0 ]; then
    add "Templates: $t_old of the plugin's scripts here differ from the installed plugin and $t_missing are missing, counting features this project does not use. See which with: sh \"$(cd "$here/../.." && pwd)/scripts/sync/sync-templates.sh\""
  fi
  return 0
}

s_screens() {
  . "$here/session-brief-screens.sh"
  # Slow starts of programs, measured in the background by session-brief-slow.sh.
  mp_line=$(with_age "$(cached machine-probe)" "$sb_age")
  [ -z "$mp_line" ] || add "$mp_line"
  # The files over their size limit, the files several open pull requests
  # edit, and the CI jobs over their time limit: session-brief-hotspots.sh,
  # run in the background, printed with its age.
  if has leftover && [ -f scripts/ci/hotspots.txt ] && [ -f scripts/ci/hotspots-lib.sh ] && [ "$have_git" = yes ]; then
    hs_line=$(with_age "$(cached hotspots)" "$sb_age")
    [ -z "$hs_line" ] || add "$hs_line"
  fi
  # How many setup exceptions from the plugin's shipped copies this project
  # holds, and the oldest (#2470): session-brief-exceptions.sh, run in the
  # background, printed with its age.
  if has leftover && [ -f scripts/ci/template-exceptions.txt ] && [ "$have_git" = yes ]; then
    ex_line=$(with_age "$(cached exceptions)" "$sb_age")
    [ -z "$ex_line" ] || add "$ex_line"
  fi
  return 0
}

# Last handoff
s_handoff() {
  # The handoff comment on the drive issue, read in the background by
  # session-brief-slow.sh: when it was written, how long ago, and its link.
  if has handoff && [ -s "$sb_cache/handoff-comment" ]; then
    hc_row=$(cached handoff-comment)
    hc_epoch=$(printf '%s' "$hc_row" | cut -f1)
    hc_local=$(date -d "@$hc_epoch" '+%A %Y-%m-%d, %H:%M %Z' 2>/dev/null || date -r "$hc_epoch" '+%A %Y-%m-%d, %H:%M %Z' 2>/dev/null || echo "")
    hc_line=$(handoff_comment_line "$hc_row" "$(date +%s)" "${hc_local:-at an unknown time}")
    [ -z "$hc_line" ] || add "$hc_line"
  fi
  has handoff && [ -n "$memory_dir" ] && [ -d "$memory_dir" ] || return 0
  listing=$(for f in "$memory_dir"/handoff-*; do
    [ -f "$f" ] || continue
    m=$(stat -c %Y "$f" 2>/dev/null || stat -f %m "$f" 2>/dev/null || echo 0)
    printf '%s\t%s\n' "$m" "$f"
  done)
  pick=$(newest_handoff "$listing")
  if [ -n "$pick" ]; then
    add "Last handoff ($(basename "$pick")):"
    add "$(handoff_head "$(cat "$pick")" 2)"
  fi
  return 0
}

# Proposed next, when the project runs the drive. Read-only: nothing here
# acts, and the line says so. The plan is slow, so session-brief-slow.sh
# makes it in the background from the board this hook read, and the brief
# prints the last one with its age.
s_plan() {
  has proposal && [ -f .claude/project-drive.json ] && [ -f "$here/../../scripts/drive/plan.sh" ] || return 0
  if [ -f "$sb_cache/plan" ]; then
    plan=$(cached plan)
    goals=$(printf '%s\n' "$plan" | grep -E '^[0-9]+\. ' || true)
    if [ -n "$goals" ]; then
      add "Proposed next ($sb_age; nothing runs until you approve; /project-drive asks):"
      add "$(trim_section "$goals" 8)"
    elif [ -n "$plan" ]; then
      add "Proposed next ($sb_age): $(printf '%s\n' "$plan" | grep '^stop:' | head -n 1 | sed 's/^stop: //')"
    else
      add "Proposed next: (unavailable)"
    fi
  else
    add "Proposed next: (being read in the background; the next session start shows it)"
  fi
  brief_answers
  return 0
}

# On Windows, the worktrees or batch folder still in the search index, in plain
# words. Reads only; the drive's check is what leaves them out.
s_searchindex() {
  has leftover && [ "$have_git" = yes ] && [ -f "$here/../../scripts/search-index/search-index.sh" ] || return 0
  si_state=$(sh "$here/../../scripts/search-index/search-index.sh" check 2>/dev/null)
  . "$here/../../scripts/search-index/search-index-lib.sh"
  si_note=$(search_index_note "$si_state")
  [ -n "$si_note" ] && add "$si_note"
  return 0
}

# Unreleased plugin work, only when there is some.
s_unreleased() {
  unrel=""; repo_ver=""
  if [ -f plugin/.claude-plugin/plugin.json ] && [ -f "$here/../../scripts/drive/drive-lib.sh" ]; then
    [ -f "$here/../../templates/scripts/ci/git-bounded-lib.sh" ] && . "$here/../../templates/scripts/ci/git-bounded-lib.sh"
    . "$here/../../scripts/drive/drive-lib.sh"
    # The public release the background read cached, so this makes no network call; with none cached the count says so and falls back (#4625).
    PLUGIN_PUBLISHED_TAGS=$(cached plugin-versions | sed -n 's/.*released=\([0-9.]*\).*/\1/p'); export PLUGIN_PUBLISHED_TAGS
    unrel=$(plugin_unreleased_count 2>/dev/null)
    repo_ver=$(sed -n 's/^[[:space:]]*"version"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' plugin/.claude-plugin/plugin.json | head -n 1)
    case "$unrel" in ''|0|*[!0-9]*) ;; *) add "Plugin: $unrel unreleased commit(s) on main since the last version bump." ;; esac
  fi
  # The copy the drive runs, from the plugin's own path under a plugin cache
  # (nothing when run from a source checkout), against the released version
  # the background read cached.
  pv=$(cached plugin-versions)
  if [ "$(basename "$(dirname "$(dirname "$(dirname "$(cd "$here/../.." && pwd)")")")")" = cache ]; then
    inst=$(basename "$(cd "$here/../.." && pwd)")
    rel_ver=$(printf '%s\n' "$pv" | sed -n 's/.*released=\([0-9.]*\).*/\1/p')
    plugin_lag_line "$inst" "$rel_ver" "$repo_ver" "$unrel"
    user_ver=$(printf '%s\n' "$pv" | sed -n 's/.*user=\([0-9.]*\).*/\1/p')
    proj_vers=$(printf '%s\n' "$pv" | sed -n 's/.*project=\([0-9.,]*\).*/\1/p')
    plugin_extra_copy_line "${user_ver:-$inst}" "$proj_vers"
  fi
  return 0
}

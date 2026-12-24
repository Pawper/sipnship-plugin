#!/bin/sh
# The kept label, for the machines kept for the batch and main (scripts/ci/RUNNERS.md): a batch's jobs ask
# for it by name so they never land on an ordinary machine (#2856). Pure helpers; loaded by
# scripts/ci/batch-lib.sh, with the pr label's own helpers in rules-requests.sh.

# The kept machines also carry this label, so a batch's jobs can ask for them by name
# (the runs-on expression in ci.yml) instead of taking any machine, ordinary ones included (#2856).
KEPT_LABEL=kept

# kept_label_plan RUNNERS: the label changes that leave the kept label on exactly
# the runners that lack the pr label, one "add|remove<TAB>id<TAB>name" a line,
# nothing when it is already right. RUNNERS is the same lines runner_label_plan
# reads, as they stand once its changes are made. An offline runner is judged
# like the others, so a role that moves with its runner never needs a second
# pass. With every runner carrying pr (fewer than two online, or the queue
# cannot manage runners) no runner carries kept, and a batch's jobs then ask
# for any machine, as ci.yml says while CI_KEEP_RUNNER is not on.
kept_label_plan() {
  printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' -v pr="$KEEP_LABEL" -v kept="$KEPT_LABEL" '
    NF >= 3 && $1 != "" { l = "," $4 ","; has_pr = index(l, "," pr ",") > 0; has_kept = index(l, "," kept ",") > 0
      if (!has_pr && !has_kept) printf "add\t%s\t%s\n", $1, $2
      else if (has_pr && has_kept) printf "remove\t%s\t%s\n", $1, $2 }'
}

# plan_applied RUNNERS PLAN: RUNNERS as they stand once runner_label_plan's PLAN
# has been made, so the kept label is planned from the labels the drain just set.
plan_applied() {
  printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' -v plan="$2" -v pr="$KEEP_LABEL" '
    BEGIN { n = split(plan, pl, "\n"); for (i = 1; i <= n; i++) { split(pl[i], f, "\t"); if (f[2] != "") act[f[2]] = f[1] } }
    NF >= 3 && $1 != "" { l = $4
      if (($1 in act) && act[$1] == "add") l = (l == "" ? pr : l "," pr)
      else if (($1 in act) && act[$1] == "remove") { t = "," l ","; sub("," pr ",", ",", t); gsub(/^,|,$/, "", t); l = t }
      printf "%s\t%s\t%s\t%s\n", $1, $2, $3, l }'
}
# --- Kept machines follow the need (#2906; decided at each keep tick in
# queue/runs.sh: every drain round, and every ten minutes when no drain is owed) ---

# How long a kept machine is free before it lends itself to a waiting check (#3642): three minutes, short enough
# that a fix's checks never wait beside a machine with nothing to land.
KEEP_IDLE_SECS=180

# kept_idle_update RUNNERS PREV NOW: the kept machines that are free, one
# "id<TAB>name<TAB>since" a line. RUNNERS is "id<TAB>name<TAB>status<TAB>labels<TAB>busy";
# a kept machine is an online one without the pr label. PREV is this output
# as the last tick left it: a machine already free keeps its since, a newly
# free one is since NOW, a busy, offline or no longer kept one is dropped.
kept_idle_update() {
  printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' -v lab="$KEEP_LABEL" -v prev="$2" -v now="$3" '
    BEGIN { n = split(prev, rows, "\n"); for (i = 1; i <= n; i++) { split(rows[i], f, "\t"); if (f[1] != "") was[f[1]] = f[3] } }
    NF >= 3 && $1 != "" && $3 == "online" && $5 != "true" && index("," $4 ",", "," lab ",") == 0 { printf "%s\t%s\t%s\n", $1, $2, ($1 in was) ? was[$1] : now }'
}

# kept_idle_marked RUNNERS IDLE NOW [SECONDS]: RUNNERS with a sixth field
# "release" on each kept machine that has been free SECONDS (default
# KEEP_IDLE_SECS) or more, per IDLE (kept_idle_update's lines); the plan gives those
# places up first. Other lines keep their five fields and an empty sixth.
kept_idle_marked() {
  printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' -v idle="$2" -v now="$3" -v secs="${4:-$KEEP_IDLE_SECS}" '
    BEGIN { n = split(idle, rows, "\n"); for (i = 1; i <= n; i++) { split(rows[i], f, "\t"); if (f[1] != "" && now - f[3] >= secs) over[f[1]] = 1 } }
    NF >= 3 && $1 != "" { printf "%s\t%s\t%s\t%s\t%s\t%s\n", $1, $2, $3, $4, $5, ($1 in over) ? "release" : "" }'
}

# kept_idle_over IDLE NOW [SECONDS]: how many kept machines have been free
# SECONDS (default KEEP_IDLE_SECS) or more.
kept_idle_over() {
  printf '%s\n' "$1" | awk -F'\t' -v now="$2" -v secs="${3:-$KEEP_IDLE_SECS}" 'NF >= 3 && $1 != "" && now - $3 >= secs { c++ } END { print c + 0 }'
}

# keep_after_idle WANT RELEASED WAITING LANDING [LANDING_RUNS]: how many to keep once the
# machines free for a few minutes go back to the pull requests whose jobs
# wait (WAITING queued runs of CI). Only while no batch is in its checks
# (LANDING 0) and no main check or deploy is waiting or running (LANDING_RUNS 0,
# default none) and something waits; never fewer than one while any is kept (#3642).
keep_after_idle() {
  awk -v w="${1:-0}" -v r="${2:-0}" -v q="${3:-0}" -v l="${4:-0}" -v m="${5:-0}" 'BEGIN { k = w
    if (l + 0 == 0 && m + 0 == 0 && q + 0 > 0 && r + 0 > 0) { k = w - r; if (k < 1) k = (w >= 1) ? 1 : 0 }
    print k }'
}

# checks_wait RUNNERS QUEUED: how many checks wait for a machine. QUEUED is how many runs of CI GitHub lists as
# queued; but a run is "in progress" from its first job, so a change whose test parts waited twenty minutes for a
# machine counted for nothing and no kept machine was ever lent (#3651). So when no run is queued, every online
# machine that takes checks (the pr label) being busy counts as one waiting. RUNNERS as kept_idle_update reads it.
checks_wait() {
  [ "${2:-0}" -gt 0 ] 2>/dev/null && { echo "$2"; return 0; }
  printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' -v lab="$KEEP_LABEL" '
    NF >= 3 && $1 != "" && $3 == "online" && index("," $4 ",", "," lab ",") > 0 { n++; if ($5 == "true") b++ }
    END { print (n > 0 && b == n) ? 1 : 0 }'
}

# keep_idle_apply: runner_labels_keep's step for the kept machines that are free (#2906). Reads and sets its
# variables (rk_list, rk_want, rk_why, rk_landing, rk_online, flaky_dir). A kept machine free for ten minutes
# while pull requests' jobs wait goes back to them; when each was first seen free is kept in the user's own
# folder (the checkout is cleaned between runs), and the free ones are written for the Machines list.
keep_idle_apply() {
  ka_now=$(date +%s); ka_dir=${SIPNSHIP_QUEUE_STATE:-${HOME:-.}/.sipnship/queue}; mkdir -p "$ka_dir" 2>/dev/null || true
  ka_idle=$(kept_idle_update "$rk_list" "$(cat "$ka_dir/kept-idle" 2>/dev/null)" "$ka_now")
  ka_over=$(kept_idle_over "$ka_idle" "$ka_now"); ka_queued=0; ka_main=0; rk_lent=0
  [ "$ka_over" -eq 0 ] || ka_queued=$(gh_write api "repos/{owner}/{repo}/actions/workflows/ci.yml/runs?status=queued&per_page=1" --jq .total_count 2>/dev/null | tr -d '\r') || ka_queued=0
  [ "$ka_over" -eq 0 ] || ka_queued=$(checks_wait "$rk_list" "${ka_queued:-0}")
  # Landing work waiting or running (main's own check, a deploy) keeps the machines: a lent one must not start
  # a long job that then makes it wait (#3642). Read only when a machine could be lent.
  if [ "$ka_over" -gt 0 ] && [ "${ka_queued:-0}" -gt 0 ] && [ "$rk_landing" -eq 0 ]; then
    for ka_url in "ci.yml/runs?branch=main" "deploy.yml/runs?"; do
      for ka_st in in_progress queued; do
        ka_n=$(gh_write api "repos/{owner}/{repo}/actions/workflows/${ka_url}&status=$ka_st&per_page=1" --jq .total_count 2>/dev/null | tr -dc '0-9') || ka_n=0
        ka_main=$((ka_main + ${ka_n:-0}))
      done
    done
  fi
  ka_after=$(keep_after_idle "$rk_want" "$ka_over" "${ka_queued:-0}" "$rk_landing" "$ka_main")
  if [ "$ka_after" != "$rk_want" ]; then
    rk_lent=$((rk_want - ka_after))
    rk_why="$ka_after of $rk_online machines kept for landing, $rk_lent lent: nothing is landing, so $([ "$rk_lent" -eq 1 ] && echo "a machine free" || echo "machines free") for $((KEEP_IDLE_SECS / 60)) minutes took the changes whose checks wait, and come back when landing needs them."
    rk_want=$ka_after; rk_list=$(kept_idle_marked "$rk_list" "$ka_idle" "$ka_now")
  fi
  printf '%s\n' "$ka_idle" | sed '/^$/d' > "$ka_dir/kept-idle" 2>/dev/null || true
  kept_machines_tsv "$ka_idle" | sed '/^$/d' > "$flaky_dir/kept.machines" 2>/dev/null || true
}

# --- A queue that cannot move the labels, and a batch that waits on them (#3003) ---

# label_wait_line JOBS RUNNERS NOW [SECONDS]: the one calm line for a batch whose
# checks have waited SECONDS (default ten minutes) or more for a machine, nothing
# otherwise. JOBS is "name<TAB>status<TAB>created epoch<TAB>labels" a line (the
# run's jobs); RUNNERS is "status<TAB>busy<TAB>labels" a line. It names the label
# the job asks for beyond the ordinary ones and how many online machines carry it,
# so a batch stuck on one machine beside free ones says so instead of sitting silent.
label_wait_line() {
  { printf '%s\n' "$1" | sed 's/^/J\t/'; printf '%s\n' "$2" | sed 's/^/R\t/'; } | tr -d '\r' | awk -F'\t' -v now="$3" -v secs="${4:-600}" '
    function has(list, w) { return index("," list ",", "," w ",") > 0 }
    $1 == "R" && NF >= 4 { nr++; rs[nr] = $2; rl[nr] = $4; next }
    $1 == "J" && NF >= 5 && $3 == "queued" && $4 ~ /^[0-9]+$/ && now - $4 >= secs && now - $4 > oldest { oldest = now - $4; jl = $5 }
    END {
      if (jl == "") exit
      n = split(jl, w, ","); want = ""
      for (i = 1; i <= n; i++) if (w[i] != "self-hosted" && w[i] != "windows" && w[i] != "x64" && want == "") want = w[i]
      if (want == "") exit
      on = 0; has_n = 0
      for (j = 1; j <= nr; j++) if (rs[j] == "online") { on++; if (has(rl[j], want)) has_n++ }
      printf "A batch'"'"'s checks have waited %d minutes for a machine labelled %s; %d of %d online machines carry it.\n", int(oldest / 60), want, has_n, on }'
}

# keep_cannot_words ONLINE KEPT: the note for the Queue tab and the drain when the
# queue's token cannot manage this repository's runners, in a builder's words: what
# it means and how it is given the right. ONLINE and KEPT count the machines read
# (KEPT those carrying the kept label), or are empty when they could not be read.
keep_cannot_words() {
  kc_now="The queue cannot manage which machines are kept for landing"
  if [ -n "$1" ] && [ -n "$2" ]; then kc_now="$kc_now ($2 of $1 online machines carry the kept label as they stand)"; fi
  printf '%s, so a batch may wait on one machine while others stand free. Give the queue'"'"'s own App the repository permission Administration: read and write.\n' "$kc_now"
}

# runner_labels_json_add JSON NOTE: JSON with "runnerLabels" added when NOTE is not empty (runs.sh,
# runner_labels_keep, $flaky_dir/runner-labels's second field): the Machines list says, in the same words as the
# Queue's own needs line, that the queue's token cannot manage this repository's runners and what that costs;
# JSON as it was with no NOTE, so a project whose token can manage its runners never carries the field (#3005).
runner_labels_json_add() {
  [ -n "$2" ] || { printf '%s' "$1"; return 0; }
  printf '%s' "$1" | sed "s/^{/{\"runnerLabels\":{\"managed\":false,\"note\":$(json_str "$2" | sed 's/[&|\\]/\\&/g')},/"
}

# kept_say KEPT [LENT]: the Queue's line about the machines kept for landing, and how many are lent to
# waiting checks while nothing lands (#3642).
kept_say() {
  case "$1" in 0|"") return 0 ;; 1) ks_say="1 machine kept for landing" ;; *) ks_say="$1 machines kept for landing" ;; esac
  case "${2:-0}" in 0|"") echo "$ks_say" ;; *) echo "$ks_say, $2 lent to waiting checks while nothing lands" ;; esac
}

# keep_why_stuck ONLINE GREEN LANDING: keep_why's line for the keep tick, which runs only when no drain is owed:
# the changes waiting green are a line that is not moving, so they are no reason to keep more (#3642).
keep_why_stuck() {
  kw_k=$(keep_count "$1" 0 "$3")
  awk -v on="${1:-0}" -v g="${2:-0}" -v l="${3:-0}" -v k="$kw_k" 'BEGIN {
    if (k + 0 == 0) { print "none kept for landing: fewer than two machines online."; exit }
    w = "nothing is landing"; if (l + 0 > 0) w = "a batch is in its checks"
    if (g + 0 > 0 && l + 0 == 0) w = w ", and the " g " " (g + 0 == 1 ? "change" : "changes") " waiting green " (g + 0 == 1 ? "is" : "are") " not moving, so no more are kept for them"
    print k " of " on " machines kept for landing: " w "." }'
}

# --- A project that keeps no machine for landing ---

# KEEP_NONE: the value of the CI_KEEP_RUNNER variable by which a project says no machine is kept for landing. Only a
# person sets it; the queue reads it and never changes it, whoever is able to write the setting. "off" is the queue's
# own word (it cannot manage the machines) and is turned on again once it can; this one is the project's. The
# workflows ask for the kept machines only while the value is exactly "on", so every job then takes any machine.
KEEP_NONE=never

# keep_none VALUE: true when VALUE is the project's word that no machine is kept, in any case and with spaces and
# line ends aside; false for anything else, "on", "off" and empty among them.
keep_none() { [ "$(printf '%s' "${1:-}" | tr -d ' \r\n' | tr '[:upper:]' '[:lower:]')" = "$KEEP_NONE" ]; }

# KEEP_VAR_UNREAD: what keep_var_read gives when the variable could not be read. No person sets it, and the queue
# writes nothing over a value it could not read (keep_runner_var), so a failed read never turns "never" back "on".
KEEP_VAR_UNREAD='(unread)'

# keep_var_read: the CI_KEEP_RUNNER variable's value, read with the queue's token; empty when it is unset (the read
# says Not Found, HTTP 404). Any other failed read (a refusal, a rate limit, a server error) is tried once more, and
# if it fails again gives KEEP_VAR_UNREAD. The read's error goes to keep-var.err in flaky_dir, to tell the two apart.
keep_var_read() {
  kr_e=${flaky_dir:-.}/keep-var.err
  for kr_n in 1 2; do
    if kr_v=$(gh_write api "repos/{owner}/{repo}/actions/variables/CI_KEEP_RUNNER" --jq .value 2>"$kr_e"); then
      # A value that came back empty or is none of on, off and never is no word of the project's: it is not trusted.
      case "$(printf '%s' "$kr_v" | tr -d ' \r\n' | tr '[:upper:]' '[:lower:]')" in
        on|off|never) printf '%s\n' "$kr_v" | tr -d '\r'; return 0 ;;
      esac
      break
    fi
    ! grep -q 'HTTP 404' "$kr_e" 2>/dev/null || { echo; return 0; }
  done
  # Read refused: a workflow-started run uses the setting it was handed (KEEP_RUNNER_HANDED); a hand-started run keeps none.
  kr_h=$(printf '%s' "${KEEP_RUNNER_HANDED:-}" | tr -d ' \r\n' | tr '[:upper:]' '[:lower:]')
  case "$kr_h" in on|off|never) : > "${flaky_dir:-.}/keep-var.handed" 2>/dev/null || true; printf '%s\n' "$kr_h"; return 0 ;; esac
  printf '%s\n' "$KEEP_VAR_UNREAD"
}

# keep_var_handed_note: says once in a drain that the handed setting was used (keep_var_read leaves keep-var.handed).
keep_var_handed_note() {
  [ -f "${flaky_dir:-.}/keep-var.handed" ] && rm -f "${flaky_dir:-.}/keep-var.handed" 2>/dev/null && [ -z "${kv_handed_said:-}" ] || return 0
  kv_handed_said=yes; say "runners: the queue could not read whether this project keeps machines for landing, so it used the setting the workflow handed it."
}

# keep_var_unread VALUE: true when VALUE is KEEP_VAR_UNREAD: the setting could not be read. Then no machine is kept,
# the cheap and safe thing, and "keep" is never guessed (runner_labels_keep).
keep_var_unread() { [ "${1:-}" = "$KEEP_VAR_UNREAD" ]; }

# keep_var_note VALUE: says once in a drain, in plain words, that the setting could not be read, so none is kept and
# the setting is left as it is, when VALUE is KEEP_VAR_UNREAD; nothing otherwise. Reads and sets kv_note_said.
keep_var_note() {
  keep_var_unread "${1:-}" || return 0
  [ -z "${kv_note_said:-}" ] || return 0
  kv_note_said=yes
  say "runners: could not read whether this project keeps machines for landing, so none is kept for now and the setting is left as it is: every check and deploy takes any free machine."
}

# keep_none_apply: runner_labels_keep's whole step for the kept machines when the project keeps none (keep_none):
# no label is planned or set, nothing is lent, and the variable is never written. What is published says no machine
# is kept, so neither the Queue nor the Machines list calls one kept, and the log says why once in a drain. Reads
# and sets runner_labels_keep's rk_last_why; writes in flaky_dir and clears the record of free kept machines.
# The same step when the setting could not be read (keep_var_unread), whose own line keep_var_note has said.
keep_none_apply() {
  : > "$flaky_dir/runner-kept" 2>/dev/null || true; : > "$flaky_dir/kept.machines" 2>/dev/null || true
  : > "$flaky_dir/runner-labels" 2>/dev/null || true
  kn_dir=${SIPNSHIP_QUEUE_STATE:-${HOME:-.}/.sipnship/queue}; [ ! -s "$kn_dir/kept-idle" ] || : > "$kn_dir/kept-idle" 2>/dev/null || true
  [ ! -s "$kn_dir/kept-lent" ] || : > "$kn_dir/kept-lent" 2>/dev/null || true
  kn_why="none kept for landing, because this project asked for none: every check and deploy takes any free machine."
  if keep_var_unread "${rk_var:-}"; then kn_why="none kept for landing, because this project's setting could not be read."
  elif [ "$kn_why" != "${rk_last_why:-}" ]; then say "runners: $kn_why"; fi
  rk_last_why=$kn_why
}

# --- Jobs already waiting when the machines kept for landing change (#4139) ---

# A job keeps the machines it asked for when it joined GitHub's line. When the keeping is switched on or off the
# labels on the machines move but a waiting job's labels do not, so a job can end up asking for a set that no online
# machine carries and wait for ever beside free ones. A Linux job whose Linux machine went offline is the same fault.

# stranded_run_act JOBS RUNNERS [CHEAP]: "restart" when a run's waiting jobs can be started again without
# throwing away work, nothing otherwise. JOBS is "name<TAB>status<TAB>conclusion<TAB>labels" a line (the run's jobs,
# labels comma separated); RUNNERS is "status<TAB>labels" a line; CHEAP is the names, space separated, of jobs that
# may already have finished (the run's classify step, a few seconds). It says restart only when
#  - no job is running, and every finished job was skipped or is a CHEAP one (a run with test parts done keeps them),
#  - at least one waiting job asks for labels that no ONLINE machine carries all of (busy or idle: a job some online
#    machine could take is only waiting its turn), and
#  - the runners could be read: an empty list is a list that could not be read, and starts nothing.
# A fourth word, LINUX, the names (space separated) of the parts the project runs on its Linux machine, adds one case
# (#5633): a waiting job of such a part that asks for Windows only, while an online Linux machine is idle and no idle
# Windows machine carries what the job asks for, could start now on a faster kind of machine than the one its run
# chose when it began. The run is then started again by the same road and under the same conditions (nothing had
# begun), and its start reads the machines afresh. RUNNERS then carries a third word, busy ("true" or "false");
# without it nothing is known of idleness and this case never fires.
# A run that has a "place" job belongs to the drain's rescue of builds stuck on a machine that went offline
# (queue/rescue.sh, with its own wait limit), so there is one rule for it, not two. Only a job that asks for self-hosted can be stranded: one waiting for a GitHub-hosted machine matches no registered
# runner and is not judged here. A job for the sign-off place is left to its own rescue (signoff-lib.sh).
stranded_run_act() {
  { printf '%s\n' "$1" | sed 's/^/J\t/'; printf '%s\n' "$2" | sed 's/^/R\t/'; } | tr -d '\r' | awk -F'\t' -v cheap="${3:-classify}" -v linux="${4:-}" '
    function carried(job,   n, w, i, j, ok) {
      n = split(tolower(job), w, ",")
      for (j = 1; j <= nr; j++) { ok = 1; for (i = 1; i <= n; i++) if (w[i] != "" && index("," rl[j] ",", "," w[i] ",") == 0) { ok = 0; break }; if (ok) return 1 }
      return 0 }
    function idlecarried(job,   n, w, i, j, ok) {
      n = split(tolower(job), w, ",")
      for (j = 1; j <= nr; j++) { if (rb[j] != "false") continue; ok = 1; for (i = 1; i <= n; i++) if (w[i] != "" && index("," rl[j] ",", "," w[i] ",") == 0) { ok = 0; break }; if (ok) return 1 }
      return 0 }
    function partof(name,   p) { p = name; if (match(p, /\([^)]*\)/)) p = substr(p, RSTART + 1, RLENGTH - 2); return p }
    BEGIN { m = split(cheap, c, " "); for (i = 1; i <= m; i++) fine[c[i]] = 1; m = split(linux, c, " "); for (i = 1; i <= m; i++) lin[c[i]] = 1 }
    $1 == "R" && NF >= 3 { if ($2 == "online") { nr++; rl[nr] = tolower($3); rb[nr] = tolower($4); if (rb[nr] == "false" && index("," rl[nr] ",", ",linux-build,") > 0) idlelinux = 1 }; next }
    $1 == "J" && NF >= 5 {
      if ($2 == "place" || index($2, "place / ") == 1) placed = 1 # a placed run belongs to rescue.sh
      if ($3 == "in_progress") busy = 1
      else if ($3 == "completed") { if ($4 != "skipped" && !($2 in fine)) done = 1 }
      else if (index("," tolower($5) ",", ",self-hosted,") > 0 && index("," tolower($5) ",", ",signoff,") == 0) { n++; lab[n] = $5; nm[n] = $2 }
    }
    END { if (nr == 0 || busy || done || placed) exit
      for (i = 1; i <= n; i++) if (!carried(lab[i])) { print "restart"; exit }
      if (idlelinux) for (i = 1; i <= n; i++) if ((nm[i] in lin || partof(nm[i]) in lin) && index("," tolower(lab[i]) ",", ",linux-build,") == 0 && !idlecarried(lab[i])) { print "restart"; exit } }'
}

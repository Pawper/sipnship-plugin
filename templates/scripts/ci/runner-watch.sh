#!/bin/sh
# The runner watch, on the machine the runners share. Runs every fifteen
# minutes from a scheduled task (scripts/ci/runner-watch-install.ps1 sets
# it up; cron elsewhere), needs no admin and no hosted minutes, and sees
# what a hosted job never could: the machine's own load.
#
# Each run reads the runners and stuck runs from GitHub, samples the
# machine (processor, memory, free disk where the runners work, jobs
# running, how long jobs waited for a runner lately, every project's
# runners on this machine), keeps a day of samples under the user's
# folder, and says in one plain line when a condition starts or ends:
# on the issue labeled audit, and in the file the session brief reads.
# It never says the same thing twice (constitution: nothing nags).
#
# Usage, from the project root: sh scripts/ci/runner-watch.sh [--print]
#   --print  sample and print the verdicts; write and comment nothing
here=$(dirname "$0")
. "$here/run-lib.sh"
. "$here/pool-lib.sh"
. "$here/machine-offline-lib.sh"
. "$here/log-post-lib.sh"
print_only=no; [ "$1" = --print ] && print_only=yes
command -v gh >/dev/null 2>&1 || { echo "gh is not installed; the watch needs it to read the runners." >&2; exit 2; }
repo=$(gh repo view --json nameWithOwner --jq .nameWithOwner 2>/dev/null || git remote get-url origin 2>/dev/null | sed 's#.*github.com[:/]##; s#\.git$##')
[ -n "$repo" ] || { echo "Not in a GitHub repository." >&2; exit 2; }
home=${SIPNSHIP_HOME:-$HOME/.sipnship}
dir="$home/runner-watch"; mkdir -p "$dir" 2>/dev/null || true
key=$(printf '%s' "$repo" | tr '/' '-')
now=$(date +%s)

# 0. The watchdog (scripts/ci/watchdog.mjs): ends a runaway process of the
# agents' tools, records it first, and keeps its own one-minute task so it
# runs between these runs; it needs no setup. With --print it only reads.
if command -v node >/dev/null 2>&1 && [ -f "$here/watchdog.mjs" ]; then
  if [ "$print_only" = yes ]; then
    echo "watchdog: $(node "$here/watchdog.mjs" --print 2>&1 | head -n 3 | tr '\n' ' ')"
  else
    node "$here/watchdog.mjs" --ensure-task >/dev/null 2>&1 || true
    node "$here/watchdog.mjs" 2>&1 | sed 's/^/watchdog: /' || true
  fi
fi

# 1. The runners, as GitHub sees them. Every one is said when offline; the
# build machines alone (signoff-lib.sh: never the sign-off place, which idles)
# are counted, for how many are online and how busy they are.
listed=$(gh api "repos/$repo/actions/runners?per_page=100" --jq '.runners[] | [.name, .status, (.busy | tostring), ([.labels[].name] | join(","))] | @tsv' 2>/dev/null | tr -d '\r')
runners=$(printf '%s\n' "$listed" | cut -f1-3 | sed '/^$/d')
build=$(if [ -f "$here/signoff-lib.sh" ]; then . "$here/signoff-lib.sh"; signoff_build_runners "$listed" "$(signoff_marks)"; else printf '%s\n' "$listed"; fi | cut -f1-3 | sed '/^$/d')
jobs=$(printf '%s\n' "$build" | awk -F'\t' '$3 == "true"' | grep -c . || true)

# 2. Runs queued too long, and how long jobs waited for a runner lately.
runs=$(gh api "repos/$repo/actions/runs?per_page=40" --jq '.workflow_runs[] | [.id, .name, .head_branch, .status, (.created_at | fromdate), ((.run_started_at // .created_at) | fromdate)] | @tsv' 2>/dev/null | tr -d '\r')
stuck=$(stuck_runs "$(printf '%s\n' "$runs" | cut -f1-5)" "$now" 10)
wait_min=$(printf '%s\n' "$runs" | awk -F'\t' 'NF >= 6 && $4 == "completed" { s += ($6 - $5); n++ } END { if (n > 0) printf "%d", (s / n) / 60; else print 0 }')

# Each recent finished job on our own runners, timed against the same job
# alone on the machine: the brief carries these as runners.timings so Cost
# can say when builds slowed each other. Names and counts only.
job_times() {
  for jt_run in $(printf '%s\n' "$runs" | awk -F'\t' 'NF >= 6 && $4 == "completed" { print $1 }' | head -n 8); do
    gh api "repos/$repo/actions/runs/$jt_run/jobs?per_page=30" --jq '.jobs[] | select(.conclusion == "success" and .started_at != null and .completed_at != null and (.labels | index("self-hosted"))) | [.name, (.started_at | fromdate), (.completed_at | fromdate)] | @tsv' 2>/dev/null | tr -d '\r'
  done
}
timings=$(runner_timings "$(job_times)")

# 3. The machine.
sample_machine() {
  if [ -n "$WINDIR" ]; then
    powershell -NoProfile -Command '
      $cpu = (Get-CimInstance Win32_Processor | Measure-Object LoadPercentage -Average).Average
      $os = Get-CimInstance Win32_OperatingSystem
      $mem = [math]::Round(100 - ($os.FreePhysicalMemory / $os.TotalVisibleMemorySize * 100))
      $root = if (Test-Path "C:\actions-runner-*") { (Get-Item "C:\actions-runner-*" | Select-Object -First 1).PSDrive.Name } else { "C" }
      $disk = [math]::Round((Get-PSDrive $root).Free / 1GB)
      $here = (Get-Service "actions.runner.*" -ErrorAction SilentlyContinue | Measure-Object).Count
      $cores = (Get-CimInstance Win32_ComputerSystem).NumberOfLogicalProcessors
      $busy = (Get-Process Runner.Worker -ErrorAction SilentlyContinue | Measure-Object).Count
      "$([int]$cpu)`t$mem`t$disk`t$here`t$cores`t$busy"' 2>/dev/null | tr -d '\r'
  else
    cpu=$(awk '{ printf "%d", $1 * 100 / '"$(nproc 2>/dev/null || echo 1)"' }' /proc/loadavg 2>/dev/null || echo 0)
    mem=$(free 2>/dev/null | awk '/^Mem:/ { printf "%d", $3 * 100 / $2 }' || echo 0)
    disk=$(df -BG "${HOME:-/}" 2>/dev/null | awk 'NR == 2 { gsub(/G/, "", $4); print $4 }' || echo 0)
    here=$(pgrep -fc Runner.Listener 2>/dev/null || echo 0)
    cores=$(nproc 2>/dev/null || echo 1)
    busy=$(pgrep -fc Runner.Worker 2>/dev/null || echo 0)
    printf '%s\t%s\t%s\t%s\t%s\t%s\n' "${cpu:-0}" "${mem:-0}" "${disk:-0}" "${here:-0}" "${cores:-1}" "${busy:-0}"
  fi
}
# The machine's own slowness, for the owner's card when a computer needs a
# restart (spec 005, "Needs you"): how long a small program takes to start
# (the median of eight), uptime in hours, the kernel's paged and non-paged
# pool in GB, handles and processes, the antivirus engine's share of one
# core, and shell processes older than a day. One tab-separated line; a
# measure the system cannot give is left empty.
sample_measures() {
  if [ -n "$WINDIR" ]; then
    powershell -NoProfile -Command '
      $psi = New-Object Diagnostics.ProcessStartInfo
      $psi.FileName = "$env:WINDIR\System32\cmd.exe"; $psi.Arguments = "/c exit"; $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true
      $times = foreach ($i in 1..8) { $sw = [Diagnostics.Stopwatch]::StartNew(); $p = [Diagnostics.Process]::Start($psi); $p.WaitForExit(); $sw.Stop(); $sw.Elapsed.TotalMilliseconds }
      $sorted = @($times | Sort-Object); $start = [math]::Round($sorted[[int]($sorted.Count / 2)])
      $os = Get-CimInstance Win32_OperatingSystem
      $up = [math]::Round(((Get-Date) - $os.LastBootUpTime).TotalHours, 1)
      $mem = Get-CimInstance Win32_PerfFormattedData_PerfOS_Memory
      $paged = [math]::Round($mem.PoolPagedBytes / 1GB, 2); $nonpaged = [math]::Round($mem.PoolNonpagedBytes / 1GB, 2)
      $all = @(Get-Process -ErrorAction SilentlyContinue)
      $handles = ($all | Measure-Object HandleCount -Sum).Sum
      $null = Get-CimInstance Win32_PerfFormattedData_PerfProc_Process -ErrorAction SilentlyContinue; Start-Sleep -Seconds 1
      $av = (Get-CimInstance Win32_PerfFormattedData_PerfProc_Process -ErrorAction SilentlyContinue | Where-Object { $_.Name -eq "MsMpEng" } | Measure-Object PercentProcessorTime -Sum).Sum
      $cut = (Get-Date).AddHours(-24)
      $old = @(Get-Process cmd, bash, sh, pwsh, powershell -ErrorAction SilentlyContinue | Where-Object { $_.Id -ne $PID } | ForEach-Object { try { if ($_.StartTime -lt $cut) { 1 } } catch { } }).Count
      "$start`t$up`t$paged`t$nonpaged`t$handles`t$($all.Count)`t$([int]$av)`t$old"' 2>/dev/null | tr -d '\r'
  else
    t0=$(date +%s%N 2>/dev/null); i=0
    while [ "$i" -lt 8 ]; do sh -c : ; i=$((i + 1)); done
    t1=$(date +%s%N 2>/dev/null)
    start=""; case "$t0$t1" in *[!0-9]*|"") ;; *) start=$(( (t1 - t0) / 8000000 )) ;; esac
    up=$(awk '{ printf "%.1f", $1 / 3600 }' /proc/uptime 2>/dev/null)
    printf '%s\t%s\t\t\t\t\t\t\n' "$start" "$up"
  fi
}
# The runners on this machine by name (one a line), from the services that
# run them, so "Remove one" can pick from the machine's own list; and
# whether the scan exclusions cover the runner folders, as the one word
# present or missing, or nothing when Windows will not say to an ordinary
# sign-in. Windows only; the brief carries both (spec 012).
local_runner_names() {
  [ -n "$WINDIR" ] || return 0
  powershell -NoProfile -Command '$p = "actions.runner.'"$key"'."; Get-Service "$p*" -ErrorAction SilentlyContinue | ForEach-Object { $_.Name.Substring($p.Length) }' 2>/dev/null | tr -d '\r'
}
# agent_sessions_since SINCE
# How many agent session transcripts (Claude Code's own, every project
# on this machine) were touched after SINCE, an epoch, or every one
# found when SINCE is empty (no earlier pool record to compare against
# yet). A resumed session keeps writing the same file, so a session that
# runs all hour is counted the hour it is touched, not only the hour it
# started. Nothing, as 0, when the folder is not there (#1543).
agent_sessions_since() {
  asd="$HOME/.claude/projects"
  [ -d "$asd" ] || { echo 0; return 0; }
  case "$1" in
    ''|*[!0-9]*) find "$asd" -name '*.jsonl' 2>/dev/null | grep -c . || true ;;
    *) find "$asd" -name '*.jsonl' -newermt "@$1" 2>/dev/null | grep -c . || true ;;
  esac
}
sample_antivirus() {
  [ -n "$WINDIR" ] || return 0
  powershell -NoProfile -Command '
    $roots = @(Get-Item "C:\actions-runner-*" -ErrorAction SilentlyContinue | ForEach-Object { $_.FullName })
    if ($roots.Count -eq 0) { exit 0 }
    try { $ex = @((Get-MpPreference -ErrorAction Stop).ExclusionPath) } catch { exit 0 }
    if (($ex | Where-Object { $_ -like "N/A*" }).Count -gt 0) { exit 0 }
    $missing = @($roots | Where-Object { $r = $_.TrimEnd("\"); -not (@($ex | Where-Object { $_ -and $r.StartsWith($_.TrimEnd("\"), [StringComparison]::OrdinalIgnoreCase) }).Count) })
    if ($missing.Count -eq 0) { "present" } else { "missing" }' 2>/dev/null | tr -d '\r'
}
meas=$(sample_measures)
m=$(sample_machine)
cpu=$(printf '%s' "$m" | cut -f1); mem=$(printf '%s' "$m" | cut -f2); disk=$(printf '%s' "$m" | cut -f3); here=$(printf '%s' "$m" | cut -f4); cores=$(printf '%s' "$m" | cut -f5); busy=$(printf '%s' "$m" | cut -f6)
# The machine line: cores, runners here across repositories, busy now (a
# job's worker process), and what one runner per two cores allows.
mline=$(machine_line "${cores:-0}" "${here:-0}" "${busy:-0}")
sample=$(printf '%s\t%s\t%s\t%s\t%s\t%s\t%s' "${cpu:-0}" "${mem:-0}" "${disk:-0}" "$jobs" "$wait_min" "${here:-0}" "${cores:-0}")
# The registered runners against this machine's cores; no count in the
# repository.
status=$(runner_status "$build" "${cores:-0}")

# 4. What holds now. Whether jobs waited while the processor idled is the
# signal for one more runner; it comes from load_verdicts.
verdicts=$(load_verdicts "$sample")
# When every runner this computer carries for this repository is offline
# together, it is one computer that lost its connection, not six broken
# runners: one line, with since when and whether this hour has seen it
# before, replaces the usual one line a runner (#3171). Kept across runs
# in $dir/$key.machine-offline (since epoch, its hour, whether that hour
# recurs) and $dir/$key.machine-offline-hours (that hour, each spell it
# began, twenty kept); --print reads them but writes neither, as every
# other state here.
off_names=$(offline_names "$runners" | sed '/^$/d')
names_here=$(local_runner_names | sed '/^$/d')
mo_file="$dir/$key.machine-offline"; mo_hist="$dir/$key.machine-offline-hours"
if [ "$(whole_machine_offline "$off_names" "$names_here")" = yes ]; then
  mo_prev=$(cat "$mo_file" 2>/dev/null || true)
  mo_since=$(printf '%s' "$mo_prev" | cut -f1)
  case "$mo_since" in
    ''|*[!0-9]*)
      mo_since=$now
      mo_hour=$(offline_hour "$mo_since")
      mo_before=$(hour_seen_before "$mo_hour" "$(cat "$mo_hist" 2>/dev/null || true)")
      if [ "$print_only" != yes ]; then
        printf '%s\n' "$mo_hour" >> "$mo_hist" 2>/dev/null || true
        tail -n 20 "$mo_hist" > "$mo_hist.new" 2>/dev/null && mv "$mo_hist.new" "$mo_hist"
      fi
      ;;
    *)
      mo_hour=$(printf '%s' "$mo_prev" | cut -f2); mo_before=$(printf '%s' "$mo_prev" | cut -f3)
      ;;
  esac
  offline="machine-offline|$(machine_offline_line "$mo_since" "$mo_before")"
  [ "$print_only" != yes ] && { printf '%s\t%s\t%s\n' "$mo_since" "$mo_hour" "$mo_before" > "$mo_file" 2>/dev/null || true; }
else
  offline=$(printf '%s\n' "$runners" | awk -F'\t' 'NF >= 2 && $2 != "online" { printf "offline-%s|runner %s is %s\n", $1, $1, $2 }')
  [ "$print_only" != yes ] && rm -f "$mo_file" 2>/dev/null
fi
# A Linux build machine offline while this computer is on is started again and said so, with since when (#5631);
# its own line replaces the bare "offline" row.
lx_lines=$(linux_runners_back "$off_names" "$now" "$dir" "$key" "$print_only")
for lx_id in $(printf '%s\n' "$lx_lines" | sed -n 's/^\(linux-offline-[^|]*\)|.*/\1/p'); do
  offline=$(printf '%s\n' "$offline" | grep -v "^offline-${lx_id#linux-offline-}|" || true)
done
offline=$(printf '%s\n%s\n' "$offline" "$lx_lines" | sed '/^$/d')
online=$(printf '%s\n' "$build" | awk -F'\t' '$2 == "online"' | grep -c . || true)
short=""; [ "$online" -lt 2 ] 2>/dev/null && short="short|$status; one runner makes every job wait for the last (add one: scripts/ci/add-runner.ps1)"
stuckline=""; [ -n "$stuck" ] && stuckline="stuck|$(printf '%s\n' "$stuck" | grep -c .) run(s) queued for more than ten minutes; no runner is picking them up"
# The machine's own slowness (spec 005, "Needs you"): sample_measures'
# start-time reading against the quietest this machine has shown the watch
# (kept across runs, never reset), so a start over twice that quiet one
# says so, as a recommendation only, same words as the session brief's
# (#1803). Compared against the just-updated quiet reading, so the run
# that sets a new low never flags itself.
pq_now=$(printf '%s' "$meas" | cut -f1)
pq_quiet=$(probe_quiet_update "$pq_now" "$(cat "$dir/probe-quiet.txt" 2>/dev/null)")
probeline=$(probe_verdict "$pq_now" "$pq_quiet")
now_lines=$(printf '%s\n%s\n%s\n%s\n%s\n' "$verdicts" "$offline" "$short" "$stuckline" "$probeline" | sed '/^$/d')

if [ "$print_only" = yes ]; then
  echo "runners: $status"
  echo "machine: processor ${cpu}%, memory ${mem}%, ${disk} GB free, $jobs job(s) running, jobs waited ${wait_min} min on average, $here runner(s) on this machine, $cores cores"
  echo "machine line: $mline"
  echo "job timings: $(printf '%s\n' "$timings" | grep -c .) job(s) timed against their quiet time"
  echo "measures: $(printf '%s' "$meas" | awk -F'\t' '{ printf "programs start in %s ms, on for %s h, paged pool %s GB, non-paged pool %s GB, %s handles, %s processes, antivirus %s%% of a core, %s old shells", $1, $2, $3, $4, $5, $6, $7, $8 }')"
  if [ -n "$now_lines" ]; then printf '%s\n' "$now_lines" | sed 's/^[^|]*|/  /'; else echo "nothing to say"; fi
  exit 0
fi

# 5. Keep a day of samples, the state, and the line the brief reads.
printf '%s\t%s\n' "$now" "$sample" >> "$dir/$key.tsv" 2>/dev/null || true
tail -n 96 "$dir/$key.tsv" > "$dir/$key.tsv.new" 2>/dev/null && mv "$dir/$key.tsv.new" "$dir/$key.tsv"
prev=$(cat "$dir/$key.state" 2>/dev/null || true)
changes=$(watch_changes "$prev" "$now_lines")
printf '%s\n' "$now_lines" > "$dir/$key.state"
printf '%s\t%s\n' "$now" "$status" > "$dir/$key.latest"
# The machine line, for the session brief and the console; one per machine.
# The measures follow the line, tab-separated, in the order sample_measures gives them.
printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$now" "${cores:-0}" "${here:-0}" "${busy:-0}" "$mline" "$meas" > "$dir/machine.tsv" 2>/dev/null || true
printf '%s\n' "$pq_quiet" > "$dir/probe-quiet.txt" 2>/dev/null || true

# The kernel's pools once an hour, thirty days kept, so the trend shows
# (columns: epoch, uptime h, paged GB, non-paged GB, handles, processes,
# CI runs and agent sessions since the last record, so growth per run
# can be read, not only per hour, #1543).
last_pool=$(tail -n 1 "$dir/pool.tsv" 2>/dev/null | cut -f1)
if [ "$(pool_record_due "$last_pool" "$now")" = yes ]; then
  ci_runs=$(ci_runs_since "$runs" "$last_pool")
  sessions=$(agent_sessions_since "$last_pool")
  pool_record "$now" "$meas" "$ci_runs" "$sessions" >> "$dir/pool.tsv" 2>/dev/null || true
  pool_record_keep "$dir/pool.tsv"
fi

# The runners here by name and the scan check's one word, for the brief. The
# names are this project's own file: one computer serves several projects, and
# a shared list offered one project's runners to another (#5724).
local_runner_names | sed '/^$/d' > "$dir/$(printf '%s' "$key" | tr '[:upper:]' '[:lower:]').names.tsv" 2>/dev/null || true
sample_antivirus | sed '/^$/d' > "$dir/antivirus.txt" 2>/dev/null || true

# The job timings the brief sends beside the machine line, one job a line:
# name, start (epoch), seconds, quiet seconds, jobs beside it.
printf '%s\n' "$timings" | sed '/^$/d' > "$dir/timings.tsv" 2>/dev/null || true

# 6. Say what changed, once.
if [ -n "$changes" ]; then
  printf '%s\n' "$changes"
  tracking=$(gh api "repos/$repo/issues?labels=audit&state=open&per_page=1" --jq '.[0].number' 2>/dev/null)
  if [ -n "$tracking" ]; then
    body="Runner watch, $(date '+%Y-%m-%d %H:%M'):
$(printf '%s\n' "$changes" | sed 's/^/- /')

On the runner machine: sh scripts/ci/runner-watch.sh --print. See scripts/ci/RUNNERS.md."
    printf '%s' "$body" > "$dir/$key.comment"
    # Posted as SipNShip where the project is connected, with this machine's
    # own sign-in where it is not or the service does not take it.
    log_post audit "$tracking" "$dir/$key.comment" >/dev/null || echo "Could not comment on the audit issue #$tracking." >&2
  fi
fi
exit 0

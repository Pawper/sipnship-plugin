#!/bin/sh
# Pure helpers for the one line the runner watch says when a whole computer
# loses its connection to GitHub (#3171), instead of one broken row per
# runner it carries. Text in, text out; the watch keeps the "since" time
# and the hours it has happened before across runs, in its own state files.

# offline_names RUNNERS
# RUNNERS is one self-hosted runner per line, "name<TAB>status<TAB>busy",
# as GitHub has them registered. Print the names GitHub does not say are
# online, one a line.
offline_names() {
  printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' 'NF >= 2 && $2 != "online" { print $1 }'
}

# whole_machine_offline OFFLINE CARRIES
# OFFLINE is offline_names' output; CARRIES is this computer's own runner
# names for this repository (local_runner_names' output), one a line.
# "yes" when every name CARRIES has is among OFFLINE: the whole computer
# lost its connection, not one runner's own trouble. Carrying fewer than
# two is never "all together", since there is nothing to collapse; a name
# OFFLINE has that CARRIES does not is ignored. "no" otherwise.
whole_machine_offline() {
  carries=$(printf '%s\n' "$2" | sed '/^$/d')
  [ "$(printf '%s\n' "$carries" | grep -c .)" -ge 2 ] || { echo no; return 0; }
  printf '%s\n' "$carries" | while IFS= read -r name; do
    [ -n "$name" ] || continue
    printf '%s\n' "$1" | grep -qx "$name" || { echo missing; }
  done | grep -q . && echo no || echo yes
}

# clock_words EPOCH
# "7:10 PM", this machine's own local time (the builder's own zone, since
# this runs on their computer): the watch's one line never guesses a zone.
clock_words() {
  date -d "@$1" '+%-I:%M %p' 2>/dev/null || date -r "$1" '+%-I:%M %p' 2>/dev/null
}

# offline_hour EPOCH: the local hour (0-23) a time falls on, for comparing one spell's start against earlier ones.
offline_hour() {
  date -d "@$1" '+%H' 2>/dev/null || date -r "$1" '+%H' 2>/dev/null
}

# hour_seen_before HOUR HISTORY
# HISTORY is offline hours kept from earlier spells, one a line. "yes"
# when HOUR is among them, "no" otherwise (including an empty history).
hour_seen_before() {
  printf '%s\n' "$2" | tr -d '\r' | grep -qx "$1" && echo yes || echo no
}

# machine_offline_line SINCE_EPOCH BEFORE
# The one line for the Machines list and the audit comment, in place of
# one broken row per runner: when it began, that its own machines come
# back on their own, and, when BEFORE is "yes", that this has happened at
# this hour before.
machine_offline_line() {
  mol_before=""
  [ "$2" = yes ] && mol_before=" This has happened at this hour before."
  printf 'This computer lost its connection to GitHub at %s; its machines come back when it reconnects.%s\n' "$(clock_words "$1")" "$mol_before"
}

# linux_offline_line NAME SINCE_EPOCH RESTARTED
# The one line for a Linux build machine that is offline while this computer is on (#5631): since when, and that
# it is being put right. RESTARTED is "yes" when the watch has just started its task again (it comes back within
# minutes), "no" when it could not (the task is already running, so it needs a look at the machine itself).
linux_offline_line() {
  if [ "$3" = yes ]; then
    printf 'The Linux build machine %s has been offline since %s; its start task was run again and it should be back within minutes.\n' "$1" "$(clock_words "$2")"
  else
    printf 'The Linux build machine %s has been offline since %s; its start task is already running, so the Linux inside this computer may be stopped and needs a look.\n' "$1" "$(clock_words "$2")"
  fi
}

# linux_runners_back OFFLINE NOW DIR KEY PRINT_ONLY (#5631)
# A Linux build machine whose task is not running while GitHub says it is offline has its task started again:
# Windows' own restart setting only follows a task that fails, so when the Linux stops the task stood at "Ready"
# until the next sign-in. Prints one verdict line a machine ("linux-offline-NAME|..."), with since-when kept in
# DIR/KEY.linux-offline-NAME and removed when it is back. Windows only, no stored password; PRINT_ONLY reads and
# starts and writes nothing.
linux_runners_back() {
  [ -n "$WINDIR" ] || return 0
  lx_tasks=$(powershell -NoProfile -Command 'Get-ScheduledTask -TaskName "SipNShip Linux runner *" -ErrorAction SilentlyContinue | ForEach-Object { "$($_.TaskName.Substring(22))`t$($_.State)" }' 2>/dev/null | tr -d '\r' | sed '/^$/d')
  printf '%s\n' "$lx_tasks" | while IFS="$(printf '\t')" read -r lx_name lx_state; do
    [ -n "$lx_name" ] || continue
    lx_file="$3/$4.linux-offline-$lx_name"
    if printf '%s\n' "$1" | grep -qx "$lx_name"; then
      lx_since=$(cat "$lx_file" 2>/dev/null || true)
      case "$lx_since" in ''|*[!0-9]*) lx_since=$2 ;; esac
      lx_did=no
      if [ "$lx_state" != Running ] && [ "$5" != yes ]; then
        LX_NAME="$lx_name" powershell -NoProfile -Command 'Start-ScheduledTask -TaskName ("SipNShip Linux runner " + $env:LX_NAME)' >/dev/null 2>&1 && lx_did=yes
      fi
      [ "$5" = yes ] || printf '%s\n' "$lx_since" > "$lx_file" 2>/dev/null || true
      printf 'linux-offline-%s|%s\n' "$lx_name" "$(linux_offline_line "$lx_name" "$lx_since" "$lx_did")"
    else
      [ "$5" = yes ] || rm -f "$lx_file" 2>/dev/null
    fi
  done
}

# temp_room_warning FREE_SLOTS TOTAL_SLOTS FREE_KB: one line when a machine's temporary folder is nearly out of file
# slots (under 10 percent free, or under 50000) or room (under 200 MB); nothing otherwise, and nothing for a number
# that cannot be read. A recommendation, never a gate: the machine is named before a check fails on it for no
# reason of the change.
temp_room_warning() {
  case "$1$2$3" in *[!0-9]*) return 0 ;; esac
  [ -n "$3" ] || return 0
  trw_low=
  if [ -n "$2" ] && [ "$2" -gt 0 ] && { [ "$1" -lt 50000 ] || [ "$(( $1 * 10 ))" -lt "$2" ]; }; then trw_low="$1 of $2 file slots free"; fi
  if [ "$3" -lt 204800 ]; then trw_low="${trw_low:+$trw_low, }$(( $3 / 1024 )) MB free"; fi
  [ -n "$trw_low" ] || return 0
  printf "This machine is nearly out of room for temporary files (%s). Checks that run on it can fail for no reason of the change; clear what tests left in its temporary folder, or restart it.\n" "$trw_low"
}

section 'temp files stay in the run, and nothing it starts outlives it'
eq "every block's temp folder is inside the run's own root" "yes" "$(case "$TMPDIR" in */.scratch/tests-tmp/run-*) echo yes ;; *) echo no ;; esac)"
. "$root/templates/scripts/ci/machine-offline-lib.sh"
tt_probe=$(mktemp -d)
eq "mktemp lands in the run's root" "$TMPDIR" "$(dirname "$tt_probe")"
tt_system_tmp() { (cd "$1" && grep -rn '/tmp' --include='*.sh' hooks scripts templates 2>/dev/null | grep -v 'TMPDIR:-/tmp' | grep -v '^[^:]*:[0-9]*:[ 	]*#' | grep -v -e '^\(scripts/checks\|templates/scripts/ci\)/box\.sh:[0-9]*:.*--tmpfs /tmp --tmpfs /home/agent' -e '^\(scripts/checks\|templates/scripts/ci\)/box\.sh:[0-9]*:.*--setenv TMPDIR /tmp --setenv' -e '^templates/scripts/ci/job-tmp\.sh:[0-9]*: */tmp|/tmp/)' | head -n 5); }
eq "no script the suite runs writes to the system Temp folder, only through TMPDIR" "" "$(tt_system_tmp "$root")"
tt_fake=$(mktemp -d)
mkdir -p "$tt_fake/scripts/checks" "$tt_fake/hooks" "$tt_fake/templates"
printf '%s\n' 'bwrap --tmpfs /tmp --tmpfs /home/agent "$@"' 'bwrap --setenv TMPDIR /tmp --setenv LANG C.UTF-8 "$@"' > "$tt_fake/scripts/checks/box.sh"
eq "the sandbox's own in-memory /tmp, inside its script, is not the machine's Temp folder" "" "$(tt_system_tmp "$tt_fake")"
printf '%s\n' 'echo x > /tmp/leak' >> "$tt_fake/scripts/checks/box.sh"
eq "a real write to /tmp in the same script is still caught" "1" "$(tt_system_tmp "$tt_fake" | grep -c 'box.sh:3:echo x > /tmp/leak')"
printf '%s\n' 'bwrap --tmpfs /tmp --tmpfs /home/agent "$@"' > "$tt_fake/scripts/other.sh"
eq "the same line in any other script is still caught" "1" "$(tt_system_tmp "$tt_fake" | grep -c 'other.sh:1:')"
mkdir -p "$tt_fake/templates/scripts/ci"
printf '%s\n' 'bwrap --tmpfs /tmp --tmpfs /home/agent "$@"' > "$tt_fake/templates/scripts/ci/box.sh"
eq "the copy projects get of the sandbox script is held to the same words, and nothing wider" "1 0" "$(tt_system_tmp "$tt_fake" | grep -c 'other.sh:1:') $(tt_system_tmp "$tt_fake" | grep -c 'templates/scripts/ci/box.sh')"
mkdir -p "$TMPDIR/keep-me"
eq "the clean-up refuses a folder that is not a run's root" "yes" "$(SUITE_TMP_ROOT="$TMPDIR/keep-me" suite_tmp_clean; [ -d "$TMPDIR/keep-me" ] && echo yes)"
tt_runs() { ls "$(dirname "$SUITE_TMP_ROOT")" | grep -c '^run-'; }
tt_before=$(tt_runs)
env -u SUITE_TMP_ROOT -u RUN_PART sh "$root/tests/run.sh" --part nothing-here >/dev/null 2>&1
eq "a run that ends removes its own root, even when it fails" "$tt_before" "$(tt_runs)"
tt_rc=$(bounded 1 sh -c 'sleep 60' >/dev/null 2>&1; echo $?)
eq "a hung command is ended at its time bound" "124" "$tt_rc"
eq "nothing the suite started is still running after that" "" "$(spawned_alive)"
tt_pid=$(sleep 120 >/dev/null 2>&1 & echo $!)
spawn_note "$tt_pid" "sleep 120"
eq "a process the suite started and left running is named" "$tt_pid" "$(spawned_alive | awk '{ print $1 }' | head -n 1)"
tt_pid=$(sleep 120 >/dev/null 2>&1 & echo $!)
spawn_note "$tt_pid" "sleep 120"
eq "and it is named with the command that started it, so a failure is plain to read" "1" "$(spawned_alive | grep -c 'started as: sleep 120')"
tt_pid=$(sleep 3 >/dev/null 2>&1 & echo $!)
spawn_note "$tt_pid" "sleep 3"
eq "a process on its way out is waited for a bounded moment before it is called left behind" "" "$(spawned_alive)"
tt_pid=$(sleep 120 >/dev/null 2>&1 & echo $!)
printf '%s\t%s\t%s\t%s\n' "$tt_pid" "Thu Jan  1 00:00:00 1970 not-this-one" "$suite_run" "a process that ended long ago" >> "$SUITE_TMP_ROOT/.spawned"
eq "a number that now belongs to another process is not ours to name" "" "$(spawned_alive)"
eq "and the other process is left running, never ended" "yes" "$(kill -0 "$tt_pid" 2>/dev/null && echo yes)"
kill -9 "$tt_pid" 2>/dev/null
# Each on a process this block starts itself, in a list of its own (#7136).
tt_list=$(mktemp -d)
tt_pid=$(sleep 120 >/dev/null 2>&1 & echo $!)
printf '%s\t%s\t%s\t%s\n' "$tt_pid" "" "$suite_run" "a process that had ended when it was written down" > "$tt_list/.spawned"
eq "a line with no written identity names nothing" "" "$(SUITE_TMP_ROOT=$tt_list; spawned_alive)"
eq "and never ends the process that has its number" "yes" "$(kill -0 "$tt_pid" 2>/dev/null && echo yes)"
: > "$tt_list/.spawned"
(SUITE_TMP_ROOT=$tt_list; spawn_note "$tt_pid" "the outer run's work")
eq "a suite started inside another names nothing of the outer run's" "" "$(SUITE_TMP_ROOT=$tt_list; suite_run=inner.$suite_run; spawned_alive)"
eq "and leaves the outer run's process running" "yes" "$(kill -0 "$tt_pid" 2>/dev/null && echo yes)"
eq "no suite a block starts is handed this run's name" "" "${SUITE_RUN:-}"
eq "while the run that wrote it down still names it" "$tt_pid" "$(SUITE_TMP_ROOT=$tt_list; spawned_alive | awk '{ print $1 }')"
printf '%s\t%s\t%s\t%s\n' "$$" "$(spawn_id "$$")" "$suite_run" "this shell" > "$tt_list/.spawned"
printf '%s\t%s\t%s\t%s\n' "$PPID" "$(spawn_id "$PPID")" "$suite_run" "the shell that started this one" >> "$tt_list/.spawned"
eq "the shell running the check and the one that started it are never named or ended" "" "$(SUITE_TMP_ROOT=$tt_list; spawned_alive)"
kill -9 "$tt_pid" 2>/dev/null
# Node reads TEMP and TMP, never TMPDIR, on Windows (#6445).
if command -v node >/dev/null 2>&1; then
  eq "a folder Node makes in its temp folder is inside the run's own root" "yes" "$(case "$(node -e 'const fs=require("fs"),os=require("os"),p=require("path");process.stdout.write(fs.mkdtempSync(p.join(os.tmpdir(),"tt-node-")))' | tr '\\' '/')" in */.scratch/tests-tmp/run-*/tt-node-*) echo yes ;; *) echo no ;; esac)"
fi
eq "the CI tests steps set TEMP and TMP beside TMPDIR" "2 2" "$(grep -c 'TEMP: ${{ runner.temp }}' "$root/templates/.github/workflows/ci.yml") $(grep -c 'TMP: ${{ runner.temp }}' "$root/templates/.github/workflows/ci.yml")"
# The board read and the wake check each make a folder to count their GitHub calls in, and remove it.
tt_bin=$(mktemp -d); printf '#!/bin/sh\nexit 0\n' > "$tt_bin/gh"; chmod +x "$tt_bin/gh"
tt_proj=$(mktemp -d); git -C "$tt_proj" init -q
tt_left() { # SCRIPT PREFIX: the counting folders SCRIPT leaves in a temp folder of its own, and whether it made any
  tt_own=$(mktemp -d)
  (cd "$tt_proj" && PATH="$tt_bin:$PATH" TMPDIR="$tt_own" SIPNSHIP_QUEUE_COUNTING= bounded 120 sh -x "$root/$1" >/dev/null 2>"$tt_own.trace")
  printf '%s %s' "$(grep -c "mktemp -d $tt_own/$2-" "$tt_own.trace")" "$(ls "$tt_own" | grep -c "^$2-")"
}
eq "the board read removes the folder it counts in" "1 0" "$(tt_left hooks/scripts/board-now.sh bn)"
eq "the wake check removes the folder it counts in" "1 0" "$(tt_left scripts/drive/wake-check.sh wc)"
eq "a Temp folder over the limit is named with its count" "1" "$(temp_entries_warning 31000 5000 | grep -c "holds 31000 entries (more than 5000)")"
eq "a Temp folder under the limit says nothing" "" "$(temp_entries_warning 40 5000)"
eq "an unreadable count says nothing" "" "$(temp_entries_warning '' 5000)"
eq "kernel memory over the limit is named in gigabytes" "1" "$(kernel_pool_warning 25769803776 4294967296 | grep -c "holds 24 GB of non-paged memory (more than 4 GB)")"
eq "kernel memory under the limit says nothing" "" "$(kernel_pool_warning 1073741824 4294967296)"
eq "shells older than a day are counted and the oldest named" "1" "$(old_shells_warning "$(printf '11\t30\tsh.exe\n12\t2\tsh.exe\n13\t52\tbash.exe\n')" 24 | grep -c "has 2 shell processes running for more than 24 hours.*13 (bash.exe, 52 hours), 11 (sh.exe, 30 hours)")"
eq "no shell older than a day says nothing" "" "$(old_shells_warning "$(printf '12\t2\tsh.exe\n')" 24)"
eq "the audit runs the machine check and the CI tests steps set the job's temp folder" "2 2" "$(grep -c 'machine-upkeep.sh' "$root/templates/scripts/ci/nightly-audit.sh" | tr '\n' ' ')$(grep -c 'TMPDIR: ${{ runner.temp }}' "$root/templates/.github/workflows/ci.yml")"

eq "a temporary folder nearly out of file slots is named before checks fail on it (#5050)" "1" "$(temp_room_warning 6 1048576 900000 | grep -c "nearly out of room for temporary files (6 of 1048576 file slots free)")"
eq "a temporary folder nearly out of room is named in megabytes" "1" "$(temp_room_warning 900000 1048576 100000 | grep -c "(97 MB free)")"
eq "a temporary folder with slots and room says nothing, and an unreadable count says nothing" "" "$(temp_room_warning 900000 1048576 900000)$(temp_room_warning '' '' '')"
eq "a Linux build machine's launcher puts its temporary folder under the job's work folder, not /tmp" "1" "$(sh "$root/templates/scripts/ci/add-linux-runner.sh" --start-script /r/m1 | grep -c 'TMPDIR="/r/m1/_work/_temp"; export TMPDIR')"
eq "a check that could not make a temporary file is a machine fault, never the change's (the queue and the line re-run it)" "1 1" "$(printf 'mktemp: No space left on device (os error 28)\n' | grep -ciE "$(awk -F'\t' '$1 == "a machine with no room for temporary files" { print $2 }' "$root/templates/scripts/ci/machine-faults.txt")") $(grep -c '^a machine with no room for temporary files	' "$root/templates/scripts/ci/machine-faults.txt")"

section 'the line places a part on the kind of machine that can run it'
# The line uses every kind of machine (spec 009, "The line uses every kind of machine", #4563). A part its project lists
# for the Linux build machine may be sent there by the line, in a run that names the kind (the dispatch's os); the same
# steps then run in the machine's own bash, as the change's own Linux run runs them. Nothing here starts a live run:
# the workflow is read, and the shell a step would run in is worked out on stand-ins for each kind of machine. Maya's
# rooftop-garden app.
hk_run="$root/templates/scripts/ci/job-run.mjs"
hk_win='C:\PROGRA~1\Git\bin\bash.exe --noprofile --norc -eo pipefail {0}'
hk_bash='bash --noprofile --norc -eo pipefail {0}'
hk_expr="\${{ needs.classify.outputs.checks_linux == 'yes' && '$hk_bash' || '$hk_win' }}"
eq "on a Linux machine a step written for Git's bash on Windows runs in that machine's own bash, with the same flags" "$hk_bash" "$(node "$hk_run" shell "$hk_win" linux)"
eq "and on Windows it runs as it always did, in Git's bash by path or in plain bash" "$hk_win|$hk_bash" "$(node "$hk_run" shell "$hk_win" win32)|$(node "$hk_run" shell "$hk_bash" win32)"
eq "a job that writes its shell as an expression (the quick checks and the app's build do) is read as GitHub reads it, on both kinds" "$hk_bash|$hk_win" "$(node "$hk_run" shell "$hk_expr" linux)|$(node "$hk_run" shell "$hk_expr" win32)"
hk_dir=$(mktemp -d "$root/../.scratch/hk.XXXXXX")
cat > "$hk_dir/ci.yml" <<HKEOF
on:
  pull_request:
defaults:
  run:
    shell: '$hk_win'
jobs:
  checks:
    runs-on: x
    defaults:
      run:
        shell: $hk_expr
    steps:
      - name: Water the beds
        run: echo watered
HKEOF
eq "a part's steps, whose job writes its shell as an expression, run here in the machine's own shell and pass" "0" "$( (cd "$hk_dir" && node "$hk_run" run ci.yml checks >/dev/null 2>&1; echo $?) )"
rm -rf "$hk_dir"
eq "the run script and the part script carry no Windows-only path or tool, so a part runs the same on either kind" "0 0" "$(grep -ciE 'cygpath|\.exe|PROGRA|powershell' "$root/templates/scripts/ci/dispatched-run.sh") $(grep -ciE 'cygpath|\.exe|PROGRA|powershell' "$root/templates/scripts/ci/dispatched-part.sh")"

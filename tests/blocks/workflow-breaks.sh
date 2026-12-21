section 'workflow_breaks'
wb_changes=$(printf '.github/workflows/audit.yml\t1000\t2026-10-15\tSync templates to plugin 0.22.1\n.github/workflows/board-sync.yml\t1000\t2026-10-15\tSync templates to plugin 0.22.1\n.github/workflows/ci.yml\t500\t2026-10-10\tci\n')
wb_runs=$(printf '.github/workflows/audit.yml\tfailure\t3000\n.github/workflows/audit.yml\tfailure\t2000\n.github/workflows/audit.yml\tsuccess\t900\n.github/workflows/board-sync.yml\tfailure\t2000\n.github/workflows/board-sync.yml\tsuccess\t1500\n.github/workflows/board-sync.yml\tsuccess\t900\n.github/workflows/ci.yml\tfailure\t600\n.github/workflows/ci.yml\tfailure\t400\n')
eq "a workflow that passed before its change and failed every run since is named" "audit.yml has failed every run (2) since it was changed on 2026-10-15 (Sync templates to plugin 0.22.1)" "$(workflow_breaks "$wb_runs" "$wb_changes")"
eq "one that failed before too is not" "" "$(workflow_breaks "$(printf '.github/workflows/ci.yml\tfailure\t600\n.github/workflows/ci.yml\tfailure\t400\n')" "$wb_changes")"
eq "nor one with no run since" "" "$(workflow_breaks "$(printf '.github/workflows/audit.yml\tsuccess\t900\n')" "$wb_changes")"
eq "nor one with a pass since" "" "$(workflow_breaks "$(printf '.github/workflows/audit.yml\tsuccess\t3000\n.github/workflows/audit.yml\tfailure\t2000\n.github/workflows/audit.yml\tsuccess\t900\n')" "$wb_changes")"
eq "a cancelled run since is not a failure" "" "$(workflow_breaks "$(printf '.github/workflows/audit.yml\tcancelled\t2000\n.github/workflows/audit.yml\tsuccess\t900\n')" "$wb_changes")"
eq "the brief and the audit both run workflow-breaks.sh" "1 1" "$(grep -c 'sh scripts/ci/workflow-breaks.sh' "$root/hooks/scripts/session-brief-slow.sh") $(grep -c 'sh scripts/ci/workflow-breaks.sh' "$root/templates/scripts/ci/nightly-audit.sh")"

# A workflow that fails every time, whatever changed it. Now is 100000.
. "$root/templates/scripts/ci/workflow-failing-lib.sh"
wf_five=$(printf '.github/workflows/drive-wake.yml\tfailure\t%s\t%s\n' 99900 5 99800 4 99700 3 99600 2 99500 1)
eq "five failures in a row with no success name the workflow, with since when and its newest run" "$(printf '.github/workflows/drive-wake.yml\t5\t99500\t5')" "$(workflow_failing "$wf_five" 100000)"
eq "one success between them does not" "" "$(workflow_failing "$(printf '%s\n.github/workflows/drive-wake.yml\tsuccess\t99750\t9\n' "$wf_five")" 100000)"
eq "two failures reaching back an hour do, with a cancelled run between" "$(printf 'a.yml\t2\t96000\t2')" "$(workflow_failing "$(printf 'a.yml\tfailure\t99000\t2\na.yml\tcancelled\t98000\t3\na.yml\tstartup_failure\t96000\t1\n')" 100000)"
eq "four inside the hour do not yet, nor one failed run a day old" "" "$(workflow_failing "$(printf 'a.yml\tfailure\t%s\t1\n' 99900 99800 99700 99600; printf 'b.yml\tfailure\t10000\t2\n')" 100000)"

# The script itself, over a stand-in gh, in a sample project.
wf_dir=$(mktemp -d); mkdir -p "$wf_dir/bin" "$wf_dir/app/.github/workflows"
printf 'name: Wake\n' > "$wf_dir/app/.github/workflows/drive-wake.yml"
printf 'name: Deploy\n' > "$wf_dir/app/.github/workflows/deploy.yml"
cat > "$wf_dir/bin/gh" <<'WFGHEOF'
#!/bin/sh
case "$*" in
  *"/runs/5/jobs"*) echo 0 ;;
  *"/jobs"*) echo 2 ;;
  *"branch=main"*)
    for i in 5 4 3 2 1; do printf '.github/workflows/drive-wake.yml\tfailure\t2026-10-15T0%s:00:00Z\t%s\n' "$i" "$i"; done
    for i in 9 8 7 6; do printf '.github/workflows/deploy.yml\tfailure\t2026-10-15T0%s:00:00Z\t%s\n' "$i" "$i"; done
    printf '.github/workflows/gone.yml\tfailure\t2026-10-15T0%s:00:00Z\t1\n' 1 2 ;;
esac
WFGHEOF
chmod +x "$wf_dir/bin/gh"
eq "it names each with since when, says a run with no job is an unreadable file, and leaves a deleted workflow out" "deploy.yml has failed every run (4 in a row) since 2026-10-15 06:00
drive-wake.yml has failed every run (5 in a row) since 2026-10-15 01:00: no job starts, so GitHub could not read .github/workflows/drive-wake.yml" \
  "$(cd "$wf_dir/app" && PATH="$wf_dir/bin:$PATH" TZ=UTC0 sh "$root/templates/scripts/ci/workflow-breaks.sh" main | sort)"
rm -rf "$wf_dir"

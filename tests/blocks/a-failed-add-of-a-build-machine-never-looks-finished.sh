section 'a failed add of a build machine never looks finished'
# Adding a build machine failed in an elevated window that closed by itself, so it looked done. Now the last line of a
# failed run is one plain sentence, the documented command keeps its window, and a folder a failed try left half made
# is moved aside by the next run. Maya's rooftop-garden app has a build machine named "garden-7". Nothing is installed
# here: the one real run is refused before it looks at the machine, and the folder rules are taken from the script's own
# functions and run in a temporary folder.
ar_ps1="$root/templates/scripts/ci/add-runner.ps1"
eq "every documented elevated command keeps its window on a failure" "$(grep -c -F 'Start-Process powershell -Verb RunAs' "$ar_ps1")" "$(grep -F 'Start-Process powershell -Verb RunAs' "$ar_ps1" | grep -c -F -- '-KeepOpen')"
eq "the runners guide's command keeps its window on a failure" "1 1" "$(grep -c -F 'Start-Process powershell -Verb RunAs' "$root/templates/scripts/ci/RUNNERS.md") $(grep -F 'Start-Process powershell -Verb RunAs' "$root/templates/scripts/ci/RUNNERS.md" | grep -c -F -- '-KeepOpen')"
eq "a runner added keeps its jobs' temporary files in its own work folder" "2" "$(grep -o -E '"(TEMP|TMP)=\$tempDir"' "$ar_ps1" | wc -l | tr -d ' ')"
ar_ps=$(command -v powershell || command -v pwsh || true)
if [ -n "$ar_ps" ]; then
  ar_win() { cygpath -w "$1" 2>/dev/null || echo "$1"; }
  ar_rc=0
  ar_out=$(MSYS_NO_PATHCONV=1 "$ar_ps" -NoProfile -ExecutionPolicy Bypass -File "$(ar_win "$ar_ps1")" -Name garden-7 -Count 2 2>&1) || ar_rc=$?
  eq "a refused run ends with a failure" "1" "$ar_rc"
  eq "its last line is a plain sentence: what failed and what to do" "The install did not finish: Give -Name for one runner or -Count for several, not both. Fix what that names, then run the same command again." "$(printf '%s\n' "$ar_out" | tr -d '\r' | tail -n 1)"
  ar_d=$(mktemp -d)
  mkdir -p "$ar_d/root/garden-7" "$ar_d/root/garden-8" "$ar_d/root/garden-9"
  : > "$ar_d/root/garden-8/.runner"
  : > "$ar_d/root/garden-9/.runner"; : > "$ar_d/root/garden-9/.half-made"
  cat > "$ar_d/probe.ps1" <<'ARPROBE'
param([string]$Script, [string]$Root)
$ast = [System.Management.Automation.Language.Parser]::ParseFile($Script, [ref]$null, [ref]$null)
foreach ($f in $ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -like "*HalfMade*" }, $true)) { Invoke-Expression $f.Extent.Text }
foreach ($n in "garden-7", "garden-8", "garden-9") { Move-HalfMadeAside $Root $n | Out-Null }
(Get-ChildItem -LiteralPath $Root -Directory | ForEach-Object { $_.Name } | Sort-Object) -join " "
(Get-ChildItem -LiteralPath (Join-Path $Root "_aside") -Directory).Count
ARPROBE
  ar_got=$(MSYS_NO_PATHCONV=1 "$ar_ps" -NoProfile -ExecutionPolicy Bypass -File "$(ar_win "$ar_d/probe.ps1")" "$(ar_win "$ar_ps1")" "$(ar_win "$ar_d/root")" 2>&1 | tr -d '\r' | tr '\n' ' ')
  eq "half-made folders are moved aside, a configured one stays" "_aside garden-8 2 " "$ar_got"
  rm -rf "$ar_d"
fi

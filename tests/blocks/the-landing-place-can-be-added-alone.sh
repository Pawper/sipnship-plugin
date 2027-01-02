section 'the landing place can be added alone'
# Maya's rooftop-garden app already has its build machines and no place for landing. The one administrator run takes
# -Landing, or the place's own name, and adds or starts only the place. Nothing is installed here: a real run is refused
# before it looks at the machine, and the decision is taken from the script's own functions with a stand-in for gh.
al_ps1="$root/templates/scripts/ci/add-runner.ps1"
al_ps=$(command -v powershell || command -v pwsh || true)
if [ -n "$al_ps" ]; then
  al_win() { cygpath -w "$1" 2>/dev/null || echo "$1"; }
  al_out=$(MSYS_NO_PATHCONV=1 "$al_ps" -NoProfile -ExecutionPolicy Bypass -File "$(al_win "$al_ps1")" -Landing -Count 2 2>&1) || true
  eq "-Landing takes no name or count" "The install did not finish: -Landing adds only the landing place: leave -Name and -Count out. Fix what that names, then run the same command again." "$(printf '%s\n' "$al_out" | tr -d '\r' | tail -n 1)"
  al_d=$(mktemp -d)
  mkdir -p "$al_d/.github/workflows" "$al_d/root"
  cp "$root/templates/.github/workflows/queue-drain.yml" "$al_d/.github/workflows/queue-drain.yml"
  # The shipped queue no longer names a place (spec 009, one pool); a project set up before still does, so the copy says so.
  printf '# runs-on: ${{ vars.CI_LANDING_RUNNER }}
' >> "$al_d/.github/workflows/queue-drain.yml"
  cat > "$al_d/probe.ps1" <<'ALPROBE'
param([string]$Script, [string]$Top)
$ast = [System.Management.Automation.Language.Parser]::ParseFile($Script, [ref]$null, [ref]$null)
foreach ($f in $ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and ($n.Name -like "Get-Place*" -or $n.Name -eq "Test-HalfMade") }, $true)) { Invoke-Expression $f.Extent.Text }
function git { $Top }
function gh { $global:LASTEXITCODE = 0; if ("$args" -like "*actions/runners*") { $script:runners } else { $script:variables } }
$name = Get-PlaceName "maya/rooftop-garden"
$root = Join-Path $Top "root"
function Say { $p = Get-Place "maya/rooftop-garden" $root $name; "$($p.Why):$($p.Here)" }
$script:runners = @("garden-1`tself-hosted`twindows"); $script:variables = @()
"$name $(Say)"
$script:variables = @("QUEUE_RUNS_ON`tshed"); Say
$script:variables = @(); $script:runners = @("garden-landing`tlanding"); Say
New-Item -ItemType Directory -Force -Path (Join-Path $root $name) | Out-Null
Set-Content -LiteralPath (Join-Path (Join-Path $root $name) ".runner") -Value x
Say
$script:runners = @(); Say
ALPROBE
  al_got=$(MSYS_NO_PATHCONV=1 "$al_ps" -NoProfile -ExecutionPolicy Bypass -File "$(al_win "$al_d/probe.ps1")" "$(al_win "$al_ps1")" "$(al_win "$al_d")" 2>&1 | tr -d '\r' | tr '\n' ' ')
  eq "the place is added when missing, left alone elsewhere, started where it stands" "garden-landing : elsewhere: listed:False listed:True configured: " "$al_got"
  rm -rf "$al_d"
fi
# The place's own name is the same ask, a failure to add it alone is a failed run, and a stopped one is started.
eq "asked by its name, added alone, started when it stands" "1 1 1" "$(grep -c -F 'if ($Name -and $Name -eq $placeName) { $Landing = $true; $Name = "" }' "$al_ps1") $(grep -c -F 'if ($runnerName -eq $place -and -not $Landing) {' "$al_ps1") $(grep -c -F 'Start-PlaceService (Join-Path $Root $placeName) $placeName' "$al_ps1")"
unset al_ps1 al_ps al_out al_d al_got
unset -f al_win 2>/dev/null || true

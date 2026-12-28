section 'a build machine run makes the machine key'
# Maya adds a build machine for the rooftop-garden app at setup, at Windows' own prompt and not from the dashboard. That
# run asks the installed plugin to make this machine's key for the plugin check. Nothing is made here: the function is
# taken from the script and run against a stand-in plugin that only writes down what it was asked.
mk_ps1="$root/templates/scripts/ci/add-runner.ps1"
mk_ps=$(command -v powershell || command -v pwsh || true)
if [ -n "$mk_ps" ]; then
  mk_win() { cygpath -w "$1" 2>/dev/null || echo "$1"; }
  mk_d=$(mktemp -d)
  cat > "$mk_d/probe.ps1" <<'MKPROBE'
param([string]$Script, [string]$Dir)
$ast = [System.Management.Automation.Language.Parser]::ParseFile($Script, [ref]$null, [ref]$null)
foreach ($f in $ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq "New-PluginMachineKey" }, $true)) { Invoke-Expression $f.Extent.Text }
$ErrorActionPreference = "Stop"
function Plugin([string]$Name, [int]$Ends) {
  $at = Join-Path $Dir $Name
  New-Item -ItemType Directory -Force -Path (Join-Path $at "scripts\machine") | Out-Null
  Set-Content -LiteralPath (Join-Path $at "scripts\machine\exemption-key.ps1") -Value "param(`$Action) Add-Content -LiteralPath '$Dir\asked.txt' -Value ('$Name ' + `$Action); 'No room.'; exit $Ends"
  return $at
}
$top = Join-Path $Dir "rooftop-garden"
$user = @{ scope = "user"; installPath = (Plugin "personal" 0) }
$own = @{ scope = "project"; projectPath = $top; installPath = (Plugin "own" 0) }
$other = @{ scope = "project"; projectPath = (Join-Path $Dir "elsewhere"); installPath = (Plugin "other" 0) }
$list = Join-Path $Dir "installed.json"
$public = Join-Path $Dir "machine-key.pub"
function Run($Copies) {
  @{ plugins = @{ "sipnship@sipnship" = @($Copies) } } | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $list
  New-PluginMachineKey $list $public $top
}
Run @($other, $user, $own)
Run @($other, $user)
Run @($other)
Run @(@{ scope = "user"; installPath = (Plugin "failing" 1) })
Set-Content -LiteralPath $list -Value "not a list"
if ((New-PluginMachineKey $list $public $top) -like "The key for the plugin check was not made:*") { "unreadable said" }
New-PluginMachineKey (Join-Path $Dir "no-list.json") $public $top
Set-Content -LiteralPath $public -Value x
Run @($user)
(Get-Content -LiteralPath (Join-Path $Dir "asked.txt")) -join ", "
MKPROBE
  mk_got=$(MSYS_NO_PATHCONV=1 "$mk_ps" -NoProfile -ExecutionPolicy Bypass -File "$(mk_win "$mk_d/probe.ps1")" "$(mk_win "$mk_ps1")" "$(mk_win "$mk_d")" 2>&1 | tr -d '\r' | tr '\n' '|')
  eq "this project's copy first, else the person's; a failure is said and ends nothing; a key already there is left alone" "This machine has its key for the plugin check now.|This machine has its key for the plugin check now.|The key for the plugin check was not made: No room. The rest of this run is not affected.|unreadable said|own make, personal make, failing make|" "$mk_got"
  rm -rf "$mk_d"
fi
# The run does it itself, once, only after it is known to be the administrator's.
eq "made after the administrator check and before the first runner" "1" "$(awk '/installing a service needs it\. From any shell/ { a = 1 } /^New-PluginMachineKey / { if (a) b++ } /^foreach \(\$runnerName in \$names\)/ { a = 0 } END { print b + 0 }' "$mk_ps1")"
unset mk_ps1 mk_ps mk_d mk_got
# The script named is the one the plugin ships.
eq "the plugin ships the script the run asks" "1" "$(grep -c "ValidateSet('make', 'sign', 'wrap')" "$root/scripts/machine/exemption-key.ps1")"
unset -f mk_win 2>/dev/null || true

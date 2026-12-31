# Add a self-hosted build machine inside the Linux this computer already has (WSL), beside the Windows runners
# add-runner.ps1 installs. Tests that are shell work run faster there; ci.yml sends the parts named in
# scripts/ci/linux-parts.txt to it while it is online and idle, and every part runs on the Windows machines
# otherwise (scripts/ci/linux-machine.sh). It changes no Windows runner.
#
# Where the project's queue-drain.yml names CI_LINUX_LANDING, the same run also adds the Linux landing place: one more
# small runner, "<word>-linux-landing", carrying only the mark "linux-landing", so no test part can take it and the
# queue's run never waits behind one. It then sets the repository variable CI_LINUX_LANDING to "on". A project set up
# before gets only the place with -Landing.
#
# Usage, from the project folder, in an ordinary PowerShell (no elevation: nothing here needs it):
#   powershell -ExecutionPolicy Bypass -File scripts\ci\add-linux-runner.ps1
#   powershell -ExecutionPolicy Bypass -File scripts\ci\add-linux-runner.ps1 -Distro Ubuntu -Name sipnship-7
#   powershell -ExecutionPolicy Bypass -File scripts\ci\add-linux-runner.ps1 -Name sipnship-7 -TaskOnly   (remake only the start task)
#   powershell -ExecutionPolicy Bypass -File scripts\ci\add-linux-runner.ps1 -Check     (says what is missing, changes nothing)
#   powershell -ExecutionPolicy Bypass -File scripts\ci\add-linux-runner.ps1 -Landing   (add only the landing place)
#
# What it does: asks gh (signed in on this side only) for a one-hour registration token and hands it to the
# Linux in the environment, never on a command line and never printed (the Linux gets no sign-in of its own:
# a job uses the token GitHub gives that job); runs scripts/ci/add-linux-runner.sh in the distro, which installs
# the runner under that user's home with no root; then registers a Windows scheduled task, "SipNShip Linux
# runner <name>", that starts the runner with no window (through conhost --headless, like the runner watch) when this
# Windows user signs in and again whenever it ends; the runner's output goes to runner.log in its folder, kept short. The task
# runs the runner's own run.sh through wsl.exe, and a distro stays awake while a process runs in it: that is
# how an otherwise idle WSL is kept up. It needs no systemd and no root, and survives a restart. What it
# cannot do without root or a stored password: start before anyone has signed in to Windows (the Windows runners
# are services and do; this one is the user's own and starts at sign-in, so a computer that restarts
# unattended needs automatic sign-in for this machine to return). Everything a person must have already:
# Node and gh inside the distro (this script installs neither; -Check says what is missing).
param(
  [string]$Distro = "Ubuntu",
  [string]$Name = "",
  [string]$Labels = "self-hosted,linux,x64,linux-build",
  [switch]$Check,
  [switch]$TaskOnly,
  [switch]$Landing,
  [switch]$DryRun,
  [string]$ShowAction = ""
)
$ErrorActionPreference = "Stop"

# The pure parts: text only, no task and no Linux touched (the test runs them through -ShowAction RUNNER_FOLDER).
# The task starts the machine with no window: conhost --headless gives wsl.exe a console that is never drawn, the
# way the runner watch is started. The launcher it runs (start.sh, made by add-linux-runner.sh) writes the
# runner's output to runner.log in the runner folder and keeps it to its last 200 KB.
function Get-LinuxRunnerTaskAction([string]$Distro, [string]$RunnerFolder) {
  @{ Execute = "$env:SystemRoot\System32\conhost.exe"; Argument = "--headless wsl.exe -d $Distro --exec $RunnerFolder/start.sh" }
}
function Get-LinuxRunnerLogPath([string]$RunnerFolder) { "$RunnerFolder/runner.log" }
# True when a task's action is the old visible kind: wsl.exe started directly, so a window stays on the desktop.
function Test-LinuxRunnerTaskVisible([string]$Execute, [string]$Argument) { ($Execute -notmatch 'conhost') -or ($Argument -notmatch '--headless') }
if ($ShowAction) {
  $a = Get-LinuxRunnerTaskAction $Distro $ShowAction
  Write-Output "Execute: $($a.Execute)"; Write-Output "Argument: $($a.Argument)"; Write-Output "Log: $(Get-LinuxRunnerLogPath $ShowAction)"
  exit 0
}

if ($Check) {
  # A task of the old visible kind is named here; the Linux side's own check follows below.
  foreach ($t in @(Get-ScheduledTask -TaskName "SipNShip Linux runner *" -ErrorAction SilentlyContinue)) {
    $act = $t.Actions | Select-Object -First 1
    if (Test-LinuxRunnerTaskVisible $act.Execute $act.Arguments) {
      Write-Output "Task '$($t.TaskName)' still opens a window on the desktop. Run this script again with -TaskOnly -Name <name> to start it with no window."
    } else { Write-Output "Task '$($t.TaskName)' starts with no window." }
  }
}

$here = if ($PSScriptRoot) { $PSScriptRoot } else { Split-Path -Parent $MyInvocation.MyCommand.Path }
$inside = Join-Path $here "add-linux-runner.sh"
# wsl.exe expands a dollar sign on its own command line, so the Linux side only ever runs a script file.
$insidePath = (& wsl.exe -d $Distro -- wslpath -u ($inside -replace "\\", "/")).Trim()
if ($LASTEXITCODE -ne 0 -or -not $insidePath) { throw "Could not reach the distro '$Distro' (wsl.exe -d $Distro)." }

if ($Check) { & wsl.exe -d $Distro -- sh $insidePath --check; exit $LASTEXITCODE }

# The project is found from this script's own place, never from the folder it is run from.
$remote = (git -C (Split-Path -Parent $here) remote get-url origin).Trim()
if ($remote -match 'github\.com[:/]([^/]+)/([^/]+?)(\.git)?$') { $repo = "$($Matches[1])/$($Matches[2])" } else { throw "Could not read owner/repo from the origin remote: $remote" }

$word = (($repo -split "/")[-1].ToLower() -split "[^a-z0-9]+" | Where-Object { $_ } | Select-Object -Last 1)
$mark = "linux-landing"
$place = "$word-$mark"
if ($Landing) { $Name = $place; $Labels = $mark }
if (-not $Name) {
  # The next free name in the family the Windows runners use ("sipnship-7"): the repository's last word and a number.
  $taken = @(gh api "repos/$repo/actions/runners" --paginate --jq ".runners[].name" 2>$null)
  $top = 1
  foreach ($t in $taken) { if ($t -match "^$word-(\d+)$") { $top = [Math]::Max($top, [int]$Matches[1]) } }
  $Name = "$word-$($top + 1)"
}
$home_ = (& wsl.exe -d $Distro -- sh -c 'echo ~').Trim()
function Add-LinuxMachine([string]$Name, [string]$Labels) {
$taskName = "SipNShip Linux runner $Name"
$runnerFolder = "$home_/actions-runner-$(($repo -split '/')[1])/$Name"
$taskAction = Get-LinuxRunnerTaskAction $Distro $runnerFolder
# The place takes its one mark and none of the default labels.
$only = @(if ($Labels -eq $mark) { "--no-default-labels" })

if ($DryRun) {
  Write-Output "Dry run: would register '$Name' for $repo in $Distro with labels $Labels, then make the task '$taskName' run $($taskAction.Execute) $($taskAction.Argument) at sign-in (no window; log $(Get-LinuxRunnerLogPath $runnerFolder))."
  return
}

if (-not $TaskOnly) {
# The token lives in this process's environment only, passed through WSLENV to the one command that needs it.
$env:RUNNER_TOKEN = (gh api -X POST "repos/$repo/actions/runners/registration-token" --jq .token).Trim()
$env:WSLENV = "RUNNER_TOKEN" + $(if ($env:WSLENV) { ":" + $env:WSLENV } else { "" })
try {
  & wsl.exe -d $Distro -- sh $insidePath --repo $repo --name $Name --labels $Labels @only
  if ($LASTEXITCODE -ne 0) { throw "Adding the runner inside $Distro failed (exit code $LASTEXITCODE); nothing was started." }
} finally { Remove-Item Env:RUNNER_TOKEN -ErrorAction SilentlyContinue }
}

# Start at sign-in, restart when it ends, never time out, run on battery: the runner is a long-lived process.
if ($TaskOnly) {
  # An install made before the log existed has the old launcher: remake it (a new file moved over the old one, so a runner running now is not cut off).
  & wsl.exe -d $Distro -- sh $insidePath --write-start $runnerFolder
  if ($LASTEXITCODE -ne 0) { throw "Could not remake the launcher in $runnerFolder (exit code $LASTEXITCODE); the task was not changed." }
}
$action = New-ScheduledTaskAction -Execute $taskAction.Execute -Argument $taskAction.Argument
$trigger = New-ScheduledTaskTrigger -AtLogOn -User "$env:USERDOMAIN\$env:USERNAME"
$settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -RestartCount 999 -RestartInterval (New-TimeSpan -Minutes 1) -ExecutionTimeLimit ([TimeSpan]::Zero) -MultipleInstances IgnoreNew
if ($TaskOnly) { Stop-ScheduledTask -TaskName $taskName -ErrorAction SilentlyContinue }
Register-ScheduledTask -TaskName $taskName -Action $action -Trigger $trigger -Settings $settings -Description "Keeps the Linux build machine $Name for $repo running (and WSL awake)." -Force | Out-Null
Start-ScheduledTask -TaskName $taskName
Write-Output "Runner $Name is registered inside $Distro and started by the task '$taskName' at every sign-in."
Write-Output "It starts with no window; its output is in $(Get-LinuxRunnerLogPath $runnerFolder) inside $Distro."
if ($Labels -eq $mark) {
  gh variable set CI_LINUX_LANDING --repo $repo --body on
  if ($LASTEXITCODE -ne 0) { Write-Output "The Linux landing setting could not be turned on here; the merge queue turns it on at its next look." }
}
}

Add-LinuxMachine $Name $Labels

# The same run adds the landing place where the project uses one and no runner carries its mark yet.
$workflow = Join-Path (Split-Path -Parent (Split-Path -Parent $here)) ".github\workflows\queue-drain.yml"
if (-not $Landing -and -not $TaskOnly -and (Test-Path $workflow) -and (Select-String -LiteralPath $workflow -SimpleMatch "vars.CI_LINUX_LANDING" -Quiet)) {
  $marks = @(gh api "repos/$repo/actions/runners" --paginate --jq ".runners[].labels[].name" 2>$null)
  if ($LASTEXITCODE -eq 0 -and $marks -notcontains $mark) { Add-LinuxMachine $place $mark }
}
if (-not $DryRun) { Write-Output "Next: gh api repos/$repo/actions/runners shows it online; the parts the build machine takes are listed in scripts/ci/linux-parts.txt." }

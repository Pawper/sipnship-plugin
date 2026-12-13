# Add a self-hosted build machine inside the Linux this computer already has (WSL), beside the Windows runners
# add-runner.ps1 installs. Tests that are shell work run faster there; ci.yml sends the parts named in
# scripts/ci/linux-parts.txt to it while it is online and idle, and every part runs on the Windows machines
# otherwise (scripts/ci/linux-machine.sh). It changes no Windows runner and no repository setting.
#
# Usage, from the project folder, in an ordinary PowerShell (no elevation: nothing here needs it):
#   powershell -ExecutionPolicy Bypass -File scripts\ci\add-linux-runner.ps1
#   powershell -ExecutionPolicy Bypass -File scripts\ci\add-linux-runner.ps1 -Distro Ubuntu -Name sipnship-7
#   powershell -ExecutionPolicy Bypass -File scripts\ci\add-linux-runner.ps1 -Name sipnship-7 -TaskOnly   (remake only the start task)
#   powershell -ExecutionPolicy Bypass -File scripts\ci\add-linux-runner.ps1 -Check     (says what is missing, changes nothing)
#
# What it does: asks gh (signed in on this side only) for a one-hour registration token and hands it to the
# Linux in the environment, never on a command line and never printed (the Linux gets no sign-in of its own:
# a job uses the token GitHub gives that job); runs scripts/ci/add-linux-runner.sh in the distro, which installs
# the runner under that user's home with no root; then registers a Windows scheduled task, "SipNShip Linux
# runner <name>", that starts the runner when this Windows user signs in and again whenever it ends. The task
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
  [switch]$DryRun
)
$ErrorActionPreference = "Stop"

$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$inside = Join-Path $here "add-linux-runner.sh"
# wsl.exe expands a dollar sign on its own command line, so the Linux side only ever runs a script file.
$insidePath = (& wsl.exe -d $Distro -- wslpath -u ($inside -replace "\\", "/")).Trim()
if ($LASTEXITCODE -ne 0 -or -not $insidePath) { throw "Could not reach the distro '$Distro' (wsl.exe -d $Distro)." }

if ($Check) { & wsl.exe -d $Distro -- sh $insidePath --check; exit $LASTEXITCODE }

$remote = (git remote get-url origin).Trim()
if ($remote -match 'github\.com[:/]([^/]+)/([^/]+?)(\.git)?$') { $repo = "$($Matches[1])/$($Matches[2])" } else { throw "Could not read owner/repo from the origin remote: $remote" }

if (-not $Name) {
  # The next free name in the family the Windows runners use ("sipnship-7"): the repository's last word and a number.
  $word = (($repo -split "/")[-1].ToLower() -split "[^a-z0-9]+" | Where-Object { $_ } | Select-Object -Last 1)
  $taken = @(gh api "repos/$repo/actions/runners" --paginate --jq ".runners[].name" 2>$null)
  $top = 1
  foreach ($t in $taken) { if ($t -match "^$word-(\d+)$") { $top = [Math]::Max($top, [int]$Matches[1]) } }
  $Name = "$word-$($top + 1)"
}
$taskName = "SipNShip Linux runner $Name"
$home_ = (& wsl.exe -d $Distro -- sh -c 'echo ~').Trim()
$runSh = "$home_/actions-runner-$(($repo -split '/')[1])/$Name/start.sh"

if ($DryRun) {
  Write-Output "Dry run: would register '$Name' for $repo in $Distro with labels $Labels, then make the task '$taskName' run wsl.exe -d $Distro --exec $runSh at sign-in."
  exit 0
}

if (-not $TaskOnly) {
# The token lives in this process's environment only, passed through WSLENV to the one command that needs it.
$env:RUNNER_TOKEN = (gh api -X POST "repos/$repo/actions/runners/registration-token" --jq .token).Trim()
$env:WSLENV = "RUNNER_TOKEN" + $(if ($env:WSLENV) { ":" + $env:WSLENV } else { "" })
try {
  & wsl.exe -d $Distro -- sh $insidePath --repo $repo --name $Name --labels $Labels
  if ($LASTEXITCODE -ne 0) { throw "Adding the runner inside $Distro failed (exit code $LASTEXITCODE); nothing was started." }
} finally { Remove-Item Env:RUNNER_TOKEN -ErrorAction SilentlyContinue }
}

# Start at sign-in, restart when it ends, never time out, run on battery: the runner is a long-lived process.
$action = New-ScheduledTaskAction -Execute "wsl.exe" -Argument "-d $Distro --exec $runSh"
$trigger = New-ScheduledTaskTrigger -AtLogOn -User "$env:USERDOMAIN\$env:USERNAME"
$settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -RestartCount 999 -RestartInterval (New-TimeSpan -Minutes 1) -ExecutionTimeLimit ([TimeSpan]::Zero) -MultipleInstances IgnoreNew
if ($TaskOnly) { Stop-ScheduledTask -TaskName $taskName -ErrorAction SilentlyContinue }
Register-ScheduledTask -TaskName $taskName -Action $action -Trigger $trigger -Settings $settings -Description "Keeps the Linux build machine $Name for $repo running (and WSL awake)." -Force | Out-Null
Start-ScheduledTask -TaskName $taskName
Write-Output "Runner $Name is registered inside $Distro and started by the task '$taskName' at every sign-in."
Write-Output "Next: gh api repos/$repo/actions/runners shows it online; the parts it takes are listed in scripts/ci/linux-parts.txt."

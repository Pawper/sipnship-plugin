# Add self-hosted GitHub Actions runners on this Windows machine, each
# installed as a Windows service so it survives a restart and a logged-out
# user. Two is the recommended minimum, since a single runner makes every job
# wait for the last. Name one runner with -Name, or ask for several with
# -Count: one elevated run, so Windows asks once, for every runner and the
# antivirus exclusion together.
#
# Usage, from an elevated PowerShell in the project folder (it refuses to
# run unelevated, because installing a service needs it):
#   powershell -ExecutionPolicy Bypass -File scripts\ci\add-runner.ps1 -Name build-2
#   powershell -ExecutionPolicy Bypass -File scripts\ci\add-runner.ps1 -Count 3
# An agent can launch the elevated shell and the owner clicks the prompt:
#   Start-Process powershell -Verb RunAs -Wait -ArgumentList '-ExecutionPolicy Bypass -File scripts\ci\add-runner.ps1 -Count 3 -KeepOpen'
# -KeepOpen holds that window open when the run ends with an error, so a
# failed install is read there and never looks finished; a good run closes it.
# The last line of a failed run says what failed and what to do. A folder a
# failed try left half made is moved aside (into "_aside" under the runner
# root) by the next run, so it takes no name.
#
# To add only the queue's own landing place (below), for a project that already
# has its machines, give -Landing and no -Name or -Count; -Name "<word>-landing"
# means the same, which is what the dashboard's own request sends:
#   Start-Process powershell -Verb RunAs -Wait -ArgumentList '-ExecutionPolicy Bypass -File scripts\ci\add-runner.ps1 -Landing -KeepOpen'
# A place already added here whose service stopped is started again by it.
#
# With -Count N the runners take the next free names, the repository's own
# last word and a number ("garden-1", "garden-2"): the same rule the
# dashboard uses, counting the names GitHub lists and the folders already
# under the runner root. -Name and -Count are not given together.
#
# -ClearLeftovers is one step, run once, for a machine whose runners were added
# before they kept their temporary files to themselves: it clears the old ones
# SipNShip's tools left in the build account's Temp folder (only an
# administrator can), and points each runner already here at its own folder. It
# adds no runner; -DryRun says what it would do and changes nothing.
#   Start-Process powershell -Verb RunAs -Wait -ArgumentList '-ExecutionPolicy Bypass -File scripts\ci\add-runner.ps1 -ClearLeftovers -KeepOpen'
#
# It asks gh for a registration token (you must be signed in with gh and
# have admin rights on the repository), downloads the current runner into
# C:\actions-runner-<repo>\<Name> (one root per repository, so a second
# project's runner never lands inside the first's; -Root overrides it),
# configures it with the labels the workflows expect, and starts the
# service. It changes nothing else on the machine. Afterwards, run
# scripts/ci/runner-doctor.sh and the Runner check workflow.
#
# Worktrees folder: the runner service runs as NT AUTHORITY\NETWORK SERVICE, which
# cannot reach a folder under a person's own user folder, so a drive tick woken on
# a runner could not make a worktree for its agents. The install therefore
# grants that account modify access to the project's worktrees folder, and to
# nothing else, creating the folder when it is missing. The folder is read
# from the project: "worktreesDir" in .claude/project-drive.json, else the folder
# its existing worktrees share, else a "worktrees" folder beside the project.
# For a machine whose runners are already installed, run only the grant (it
# needs the elevated shell too; no -Name or -Count):
#   powershell -ExecutionPolicy Bypass -File scripts\ci\add-runner.ps1 -GrantWorktreesOnly
# -DryRun says what would be granted and changes nothing, elevated or not;
# -WorktreesDir names the folder when the project does not record it.
#
# Where the project's queue-drain.yml names CI_LANDING_RUNNER, the same run also
# adds the queue's own place, once per repository: one more small runner,
# "<word>-landing", carrying only the mark "landing", so no test part can take
# it and the step that lands a change never waits behind one. It then sets the
# repository variable CI_LANDING_RUNNER to "on". A project set up before gets it
# at its next run of this script, or at once with -Landing. If it cannot be added, the other runners are
# unaffected and landing runs on them as before.
#
# The "pr" label lets the runner take pull requests' jobs from its first
# one. Where ci.yml keeps one runner for the batch and main, the merge
# queue takes "pr" off exactly one online runner and keeps the rest
# labelled (scripts/ci/RUNNERS.md); nobody sets the labels by hand.
# It carries "kept" too, from the start: a batch's jobs ask for "kept", so
# while the queue cannot move labels (its token lacks the right) a batch can
# still run on any machine; the queue, when able, takes "kept" off the
# machines that are not kept (#3003).
#
# The same run also makes this machine's key for the plugin check, once, by
# the installed SipNShip plugin's own script, so a changed copy of the plugin
# can later be allowed only behind Windows' own prompt. It never fails a run.
param(
  [string]$Name = "",
  [ValidateRange(0, 20)][int]$Count = 0,
  [string]$Labels = "self-hosted,windows,x64,pr,kept",
  [string]$Root = "",
  [switch]$GrantWorktreesOnly,
  [switch]$Landing,
  [string]$WorktreesDir = "",
  [switch]$DryRun,
  [switch]$KeepOpen,
  [switch]$ClearLeftovers,
  [string]$BuildTemp = ""
)
$ErrorActionPreference = "Stop"

# Every failure ends here: one plain line, last, saying what failed and what
# to do; with -KeepOpen the window then waits to be read before it closes.
trap {
  $why = ("$($_.Exception.Message)" -replace "\s+", " ").Trim().TrimEnd(".")
  Write-Output "The install did not finish: $why. Fix what that names, then run the same command again."
  if ($KeepOpen) { try { Read-Host "Press Enter to close this window" | Out-Null } catch { Start-Sleep -Seconds 300 } }
  exit 1
}

# A folder under the runner root is half made when a try ended before the
# runner was configured: no ".runner" file, or the mark a failed set-up left.
function Test-HalfMade([string]$Dir) {
  if (-not (Test-Path -LiteralPath $Dir -PathType Container)) { return $false }
  return (-not (Test-Path -LiteralPath (Join-Path $Dir ".runner"))) -or (Test-Path -LiteralPath (Join-Path $Dir ".half-made"))
}

# Moved aside, never deleted: the name is free again and what was there is kept.
function Move-HalfMadeAside([string]$Root, [string]$Name) {
  $dir = Join-Path $Root $Name
  if (-not (Test-HalfMade $dir)) { return }
  $aside = Join-Path $Root "_aside"
  New-Item -ItemType Directory -Force -Path $aside | Out-Null
  $to = Join-Path $aside ("{0}-{1}" -f $Name, (Get-Date -Format "yyyyMMdd-HHmmssfff"))
  Move-Item -LiteralPath $dir -Destination $to
  Write-Output "An earlier try left $dir half made; it is moved to $to."
}

# The account every runner service runs as (--runasservice below), by its
# well-known SID so a translated Windows names it right: Network Service.
$ServiceSid = "*S-1-5-20"

# The project's worktrees folder, read from where the project records it:
# worktreesDir in .claude/project-drive.json, else the parent its existing
# linked worktrees share (Claude Code's own .claude/worktrees left out), else
# a "worktrees" folder named like the project beside the project's own.
function Get-WorktreesDir([string]$Given) {
  if ($Given) { return [IO.Path]::GetFullPath($Given) }
  $top = (git rev-parse --show-toplevel).Trim()
  $common = (git rev-parse --path-format=absolute --git-common-dir).Trim()
  $main = [IO.Path]::GetFullPath((Split-Path -Parent $common))
  $conf = Join-Path $top ".claude\project-drive.json"
  if (Test-Path $conf) {
    $cfg = Get-Content -Raw $conf | ConvertFrom-Json
    if ($cfg.PSObject.Properties.Name -contains "worktreesDir" -and $cfg.worktreesDir) {
      $dir = [string]$cfg.worktreesDir
      if (-not [IO.Path]::IsPathRooted($dir)) { $dir = Join-Path $main $dir }
      return [IO.Path]::GetFullPath($dir)
    }
  }
  $linked = @(git worktree list --porcelain | Where-Object { $_ -like "worktree *" } | Select-Object -Skip 1 |
    ForEach-Object { ($_ -replace "^worktree ", "") -replace "\\", "/" } |
    Where-Object { $_ -notlike "*/.claude/worktrees/*" } |
    ForEach-Object { Split-Path -Parent $_ } | Select-Object -Unique)
  if ($linked.Count -eq 1) { return [IO.Path]::GetFullPath($linked[0]) }
  return [IO.Path]::GetFullPath((Join-Path (Join-Path (Split-Path -Parent $main) "worktrees") (Split-Path -Leaf $main)))
}

# Modify access for the service account to the worktrees folder alone, made
# if missing; inherited by what is made inside. Nothing else changes.
function Grant-WorktreesAccess([string]$Dir, [bool]$Dry) {
  if ($Dry) {
    Write-Output "Dry run: would create '$Dir' if missing and grant Network Service modify access to it, and to nothing else."
    return
  }
  New-Item -ItemType Directory -Force -Path $Dir | Out-Null
  # Say before the slow part what is about to happen: the permission is written onto every file of every
  # worktree's installed packages, so a folder with many worktrees is quiet for minutes and looks stuck.
  $found = @(Get-ChildItem -LiteralPath $Dir -Directory -ErrorAction SilentlyContinue).Count
  if ($found -gt 5) {
    Write-Output "Found $found worktrees in $Dir. Giving the runners access may take a few minutes with this many; it is working, not stuck. Worktrees whose pull request has ended can be cleared first with: sh scripts/worktrees.sh prune --apply"
  } else {
    Write-Output "Found $found worktrees in $Dir; giving the runners access now."
  }
  & icacls $Dir /grant "${ServiceSid}:(OI)(CI)M" | Out-Null
  if ($LASTEXITCODE -ne 0) { throw "icacls could not grant access to $Dir (exit code $LASTEXITCODE)" }
  Write-Output "Network Service can now make worktrees in $Dir (modify access, this folder only)."
}

# TEMP and TMP for every runner already added under these roots, where its
# environment file names neither, or names the folder an earlier version gave
# it, which nothing clears. An idle runner's service is restarted so it reads
# them; a busy one reads them at its next start, so no job is ended.
function Set-RunnerTemp([string[]]$Roots, [bool]$Dry) {
  $dirs = @($Roots | ForEach-Object { Get-ChildItem -Path $_ -Directory -ErrorAction SilentlyContinue } |
    ForEach-Object { Get-ChildItem -LiteralPath $_.FullName -Directory -ErrorAction SilentlyContinue } |
    Where-Object { Test-Path -LiteralPath (Join-Path $_.FullName ".runner") })
  foreach ($runner in $dirs) {
    $dir = $runner.FullName
    $envFile = Join-Path $dir ".env"
    $have = @(if (Test-Path -LiteralPath $envFile) { Get-Content -LiteralPath $envFile })
    $never = Join-Path $dir "_work_temp"
    if (($have -like "TEMP=*") -and ($have -notcontains "TEMP=$never")) { continue }
    if ($Dry) { Write-Output "Dry run: would give $($runner.Name) its own temporary folder."; continue }
    $tempDir = Join-Path $dir "_work\_temp"
    New-Item -ItemType Directory -Force -Path $tempDir | Out-Null
    # Written whole, so a file with no last line break never has a line glued onto it.
    $kept = @($have | Where-Object { $_ -ne "TEMP=$never" -and $_ -ne "TMP=$never" })
    Set-Content -LiteralPath $envFile -Value ($kept + @("TEMP", "TMP" | ForEach-Object { "$_=$tempDir" }))
    $mark = Join-Path $dir ".service"
    $busy = @(Get-Process -Name "Runner.Worker" -ErrorAction SilentlyContinue | Where-Object { $_.Path -like "$dir\*" }).Count -gt 0
    if (-not $busy -and (Test-Path -LiteralPath $mark)) {
      try {
        Restart-Service -Name (Get-Content -Raw -LiteralPath $mark).Trim()
        Write-Output "$($runner.Name) keeps its temporary files in its own folder now."
        continue
      } catch { }
    }
    Write-Output "$($runner.Name) will keep its temporary files in its own folder from its next restart."
  }
}

# The plugin's own clearing script: beside this one, else in an installed copy of the plugin.
function Get-Cleaner([string]$Here, [string]$List) {
  $beside = Join-Path $Here "..\..\..\scripts\machine\clear-temp.js"
  if (Test-Path -LiteralPath $beside) { return [IO.Path]::GetFullPath($beside) }
  if (Test-Path -LiteralPath $List) {
    foreach ($copy in @((Get-Content -Raw -LiteralPath $List | ConvertFrom-Json).plugins."sipnship@sipnship")) {
      $at = Join-Path ([string]$copy.installPath) "scripts\machine\clear-temp.js"
      if (Test-Path -LiteralPath $at) { return $at }
    }
  }
  return ""
}

# An elevated window can open in Windows' own folder whatever its caller asked: go to the project this script sits in.
if ($PWD.Path -like "$env:SystemRoot*") { Set-Location -LiteralPath (Join-Path $PSScriptRoot "..\..") }

if ($ClearLeftovers) {
  if ($Name -or $Count -gt 0 -or $Landing -or $GrantWorktreesOnly) { throw "-ClearLeftovers installs no runner: run it on its own." }
  if (-not $DryRun) {
    $p = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
    if (-not $p.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) { throw "Run this from an elevated PowerShell; the build account's folder needs it" }
  }
  $roots = $(if ($Root) { $Root } else { "C:\actions-runner-*" })
  Set-RunnerTemp @($roots) $DryRun.IsPresent
  if (-not $BuildTemp) { $BuildTemp = Join-Path $env:SystemRoot "ServiceProfiles\NetworkService\AppData\Local\Temp" }
  $cleaner = Get-Cleaner $PSScriptRoot (Join-Path $env:USERPROFILE ".claude\plugins\installed_plugins.json")
  if (-not $cleaner -or -not (Get-Command node -ErrorAction SilentlyContinue)) { throw "The old files were not cleared: the SipNShip plugin or Node was not found on this machine" }
  Write-Output "Clearing old temporary files in the build account's folder. A large folder takes a while; it is working, not stuck."
  $how = @("--folder", $BuildTemp, "--all") + @(if ($DryRun) { "--dry-run" })
  & node $cleaner @how
  if ($LASTEXITCODE -ne 0) { throw "The old files were not all cleared (exit code $LASTEXITCODE)" }
  # And the folder an earlier version gave a runner, which nothing else clears.
  foreach ($old in @(Get-Item -Path (Join-Path $roots "*\*\_work_temp") -ErrorAction SilentlyContinue)) {
    $how[1] = $old.FullName
    & node $cleaner @how
    if ($LASTEXITCODE -ne 0) { throw "The old files were not all cleared (exit code $LASTEXITCODE)" }
  }
  return
}

if ($GrantWorktreesOnly) {
  if ($Name -or $Count -gt 0 -or $Landing) { throw "-GrantWorktreesOnly installs no runner: leave -Name, -Count and -Landing out." }
  $dir = Get-WorktreesDir $WorktreesDir
  if (-not $DryRun) {
    $p = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
    if (-not $p.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
      throw "Run this from an elevated PowerShell; changing a folder's access needs it. From any shell: Start-Process powershell -Verb RunAs -Wait -ArgumentList '-ExecutionPolicy Bypass -File scripts\ci\add-runner.ps1 -GrantWorktreesOnly -KeepOpen'"
    }
  }
  Grant-WorktreesAccess $dir $DryRun.IsPresent
  return
}

# The machine key of the plugin check, for a run that did not come through the
# listener. The installed plugin's script makes it: this project's own copy of
# the plugin first, else the one installed for the person. A key already there
# is left alone, with the signing script kept beside it. Nothing here ends the run.
function New-PluginMachineKey([string]$List, [string]$Public, [string]$Top) {
  try {
    if ((Test-Path -LiteralPath $Public) -or -not (Test-Path -LiteralPath $List)) { return }
    $copies = @((Get-Content -Raw -LiteralPath $List | ConvertFrom-Json).plugins."sipnship@sipnship")
    $mine = @($copies | Where-Object { $_.projectPath -and $Top -and ([IO.Path]::GetFullPath($_.projectPath) -eq [IO.Path]::GetFullPath($Top)) }) + @($copies | Where-Object { $_.scope -eq "user" })
    foreach ($copy in $mine) {
      $maker = Join-Path ([string]$copy.installPath) "scripts\machine\exemption-key.ps1"
      if (-not (Test-Path -LiteralPath $maker)) { continue }
      $said = @(& powershell -NoProfile -ExecutionPolicy Bypass -File $maker -Action make)
      if ($LASTEXITCODE -eq 0) { Write-Output "This machine has its key for the plugin check now." }
      else { Write-Output "The key for the plugin check was not made: $($said -join ' ') The rest of this run is not affected." }
      return
    }
  } catch { Write-Output "The key for the plugin check was not made: $($_.Exception.Message) The rest of this run is not affected." }
}

if ($DryRun) { throw "-DryRun goes with -GrantWorktreesOnly or -ClearLeftovers; installing a runner has no dry run." }
if ($Name -and $Count -gt 0) { throw "Give -Name for one runner or -Count for several, not both." }
if ($Landing -and ($Name -or $Count -gt 0)) { throw "-Landing adds only the landing place: leave -Name and -Count out." }
if (-not $Name -and $Count -lt 1 -and -not $Landing) { throw "Give -Name NAME for one runner or -Count N for several, or -Landing for the landing place alone." }

$principal = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
  $again = if ($Landing) { "-Landing" } elseif ($Name) { "-Name $Name" } else { "-Count $Count" }
  throw "Run this from an elevated PowerShell; installing a service needs it. From any shell: Start-Process powershell -Verb RunAs -Wait -ArgumentList '-ExecutionPolicy Bypass -File scripts\ci\add-runner.ps1 $again -KeepOpen'"
}

# This prompt is one the builder already answers, so the plugin check's key is made here.
$keyTop = try { (git rev-parse --show-toplevel).Trim() } catch { "" }
New-PluginMachineKey (Join-Path $env:USERPROFILE ".claude\plugins\installed_plugins.json") (Join-Path $env:ProgramData "sipnship-machine-key\machine-key.pub") $keyTop

# The repository name from the git remote, not from the API: a GraphQL
# budget that is spent must not stop a runner install.
$remote = (git remote get-url origin).Trim()
if ($remote -match 'github\.com[:/]([^/]+)/([^/]+?)(\.git)?$') { $repo = "$($Matches[1])/$($Matches[2])" } else { throw "Could not read owner/repo from the origin remote: $remote" }
if (-not $Root) { $Root = "C:\actions-runner-" + ($repo -split "/")[1] }

# The next free names: the repository's last word, then 1, 2, 3 ... skipping
# any name GitHub lists or any folder already under the root.
function Get-FreeRunnerNames([string]$Repo, [string]$Root, [int]$How) {
  $word = (($Repo -split "/")[-1].ToLower() -split "[^a-z0-9]+" | Where-Object { $_ } | Select-Object -Last 1)
  if (-not $word) { $word = "runner" }
  if ($word.Length -gt 20) { $word = $word.Substring(0, 20) }
  if ($word -notmatch "^[a-z]") { $word = "r$word" }
  $taken = @()
  $listed = gh api "repos/$Repo/actions/runners" --paginate --jq ".runners[].name" 2>$null
  if ($LASTEXITCODE -eq 0 -and $listed) { $taken += @($listed) }
  # A half-made folder takes no name: the run that picks it moves it aside.
  if (Test-Path $Root) { $taken += @(Get-ChildItem -Path $Root -Directory | Where-Object { -not (Test-HalfMade $_.FullName) } | ForEach-Object { $_.Name }) }
  $names = @()
  for ($n = 1; $names.Count -lt $How; $n++) {
    $candidate = "$word-$n"
    if ($taken -notcontains $candidate) { $names += $candidate }
  }
  return $names
}

# The queue's own place is named for the repository; asking for it by that name is asking for -Landing.
function Get-PlaceName([string]$Repo) {
  $word = (($Repo -split "/")[-1].ToLower() -split "[^a-z0-9]+" | Where-Object { $_ } | Select-Object -Last 1)
  if (-not $word) { $word = "runner" }
  return "$word-landing"
}
$placeName = Get-PlaceName $repo
if ($Name -and $Name -eq $placeName) { $Landing = $true; $Name = "" }

# Whether the place is to be added, and why not: only where the workflow names it, the queue runs on Windows,
# and GitHub lists no runner carrying the mark yet. A read that fails adds nothing; the next run asks again.
# "Why" is "" (add it), "unused", "unread", "elsewhere", "listed" or "configured".
function Get-Place([string]$Repo, [string]$Root, [string]$Name) {
  $dir = Join-Path $Root $Name
  $here = (Test-Path (Join-Path $dir ".runner")) -and -not (Test-HalfMade $dir)
  try {
    $workflow = Join-Path (git rev-parse --show-toplevel).Trim() ".github\workflows\queue-drain.yml"
    if (-not (Test-Path $workflow) -or -not (Select-String -LiteralPath $workflow -SimpleMatch "vars.CI_LANDING_RUNNER" -Quiet)) { return @{ Why = "unused" } }
    # One line a runner: its name, then its labels. No quoted text inside the filter, which PowerShell would strip.
    $listed = @(gh api "repos/$Repo/actions/runners?per_page=100" --paginate --jq ".runners[] | [.name, .labels[].name] | @tsv")
    if ($LASTEXITCODE -ne 0) { return @{ Why = "unread" } }
    $set = @(gh api "repos/$Repo/actions/variables?per_page=30" --paginate --jq ".variables[] | [.name, .value] | @tsv")
    if ($LASTEXITCODE -ne 0) { return @{ Why = "unread" } }
  } catch { return @{ Why = "unread" } }
  $marked = @($listed | Where-Object { @($_ -split "`t" | Select-Object -Skip 1) -contains "landing" } | ForEach-Object { ($_ -split "`t")[0] })
  if ($marked.Count -gt 0) { return @{ Why = "listed"; Here = ($here -and ($marked -contains $Name)) } }
  $queueOn = @($set | Where-Object { $_ -like "QUEUE_RUNS_ON`t*" } | ForEach-Object { ($_ -split "`t", 2)[1] })
  if ($queueOn.Count -gt 0 -and $queueOn[0] -and $queueOn[0] -ne "windows") { return @{ Why = "elsewhere" } }
  if ($here) { return @{ Why = "configured" } }
  return @{ Why = "" }
}

# The place is already on this machine: start its service, named in the file the runner's own setup left.
function Start-PlaceService([string]$Dir, [string]$Name) {
  $mark = Join-Path $Dir ".service"
  if (-not (Test-Path -LiteralPath $mark)) { throw "The landing place in $Dir records no service to start. Remove it with scripts\ci\remove-runner.ps1 -Name $Name, then run this again" }
  Start-Service -Name (Get-Content -Raw -LiteralPath $mark).Trim()
  Write-Output "The landing place is already added here; its service is started. Its setting turns on once GitHub sees it."
}

$found = Get-Place $repo $Root $placeName
if ($Landing) {
  switch ($found.Why) {
    "unused" { throw "This project's queue does not use a landing place yet. Bring the project's setup up to date first" }
    "unread" { throw "GitHub could not be read, so the landing place was not added. Check that gh is signed in with admin rights" }
    "elsewhere" { throw "This project's queue runs on another machine (QUEUE_RUNS_ON), so it takes no landing place" }
    "listed" {
      if (-not $found.Here) { throw "This project already has a landing place on another computer or under another name. Start it there, or remove it there first" }
      Start-PlaceService (Join-Path $Root $placeName) $placeName
      return
    }
    "configured" { throw "A landing place is set up in $(Join-Path $Root $placeName) but GitHub does not list it. Remove it with scripts\ci\remove-runner.ps1 -Name $placeName, then run this again" }
  }
}
$place = if ($found.Why -eq "") { $placeName } else { "" }

$names = if ($Landing) { @() } elseif ($Name) { @($Name) } else { Get-FreeRunnerNames $repo $Root $Count }
if ($Name -and (Test-Path (Join-Path (Join-Path $Root $Name) ".runner")) -and -not (Test-HalfMade (Join-Path $Root $Name))) { throw "A runner is already configured in $(Join-Path $Root $Name). Pick another -Name." }
if ($place) { $names = @($names) + $place }

$release = gh api repos/actions/runner/releases/latest | ConvertFrom-Json
$asset = $release.assets | Where-Object { $_.name -like "actions-runner-win-x64-*.zip" } | Select-Object -First 1
if (-not $asset) { throw "Could not find the Windows runner download in the latest release." }

$installed = @()
$failure = $null
foreach ($runnerName in $names) {
  try {
    # A registration token lasts an hour and each runner takes its own.
    $token = (gh api -X POST "repos/$repo/actions/runners/registration-token" --jq .token).Trim()
    $dir = Join-Path $Root $runnerName
    Move-HalfMadeAside $Root $runnerName
    if (Test-Path (Join-Path $dir ".runner")) { throw "A runner is already configured in $dir. Pick another -Name." }
    New-Item -ItemType Directory -Force -Path $dir | Out-Null
    $zip = Join-Path $dir $asset.name
    Write-Output "Downloading $($asset.name) to $dir"
    Invoke-WebRequest -Uri $asset.browser_download_url -OutFile $zip
    # Unpacked by Windows' own tar, which reads a zip. Expand-Archive is not used: when this shell was started from
    # a newer PowerShell it can load that shell's Archive module and stop with 'Cannot find an overload for
    # "ExtractToDirectory"', after the download and before anything is installed.
    $tar = Join-Path $env:SystemRoot 'System32\tar.exe'
    if (Test-Path $tar) { & $tar -xf $zip -C $dir; if ($LASTEXITCODE -ne 0) { throw "Could not unpack $zip (tar ended with $LASTEXITCODE)." } }
    else { Add-Type -AssemblyName System.IO.Compression.FileSystem; [System.IO.Compression.ZipFile]::ExtractToDirectory($zip, $dir) }
    Move-Item -Path $zip -Destination "$zip.downloaded" -Force

    # Nothing a runner starts may ever wait for a sign-in window: its own
    # environment file (read when the service starts) turns git's and the
    # credential manager's prompting off, so a missing sign-in fails at once.
    $envFile = Join-Path $dir ".env"
    $have = if (Test-Path $envFile) { Get-Content $envFile } else { @() }
    # TEMP and TMP point at the runner's own job temporary folder, so every step of every job keeps its temporary
    # files there (the runner empties it at the start and end of each job) and none pile up anywhere.
    $tempDir = Join-Path $dir "_work\_temp"
    New-Item -ItemType Directory -Force -Path $tempDir | Out-Null
    foreach ($line in @("GIT_TERMINAL_PROMPT=0", "GCM_INTERACTIVE=never", "TEMP=$tempDir", "TMP=$tempDir")) {
      if ($have -notcontains $line) { Add-Content -Path $envFile -Value $line }
    }

    Push-Location $dir
    try {
      # --runasservice installs and starts the Windows service under
      # NT AUTHORITY\NETWORK SERVICE. That account sees only the machine PATH,
      # which is why the doctor checks Git, Node and gh there.
      # The queue's own place carries its one mark and no default label, so no other job can take it.
      $carries = if ($runnerName -eq $place) { @("--labels", "landing", "--no-default-labels") } else { @("--labels", $Labels) }
      & .\config.cmd --unattended --url "https://github.com/$repo" --token $token `
        --name $runnerName @carries --work _work --runasservice --replace
      if ($LASTEXITCODE -ne 0) {
        Set-Content -LiteralPath (Join-Path $dir ".half-made") -Value "config.cmd ended with $LASTEXITCODE"
        throw "config.cmd failed with exit code $LASTEXITCODE"
      }
    } finally { Pop-Location }
    $installed += $dir
    Write-Output "Runner $runnerName is registered and running as a service."
    if ($runnerName -eq $place) {
      gh variable set CI_LANDING_RUNNER --repo $repo --body on
      if ($LASTEXITCODE -eq 0) { Write-Output "Landing has its own place now ($place); it never waits behind tests." }
      else { Write-Output "The landing place is added, but its setting could not be turned on here; the merge queue turns it on." }
    }
  } catch {
    # The runners that did install keep their exclusion; the one that failed is named at the end.
    $failure = "Runner $runnerName was not added: $($_.Exception.Message)"
    $half = Join-Path $Root $runnerName
    if (Test-HalfMade $half) { $failure += " (the half-made folder $half is moved aside by the next run)" }
    if ($runnerName -eq $place -and -not $Landing) {
      # The place is extra: without it landing runs on the other runners as before, so the run still succeeds.
      Write-Output "$failure. Landing runs on the other runners as before; the next run of this script tries again."
      $failure = $null
    }
    break
  }
}

# Windows Defender scans every process start and every file a job writes,
# which makes a shell suite two to four times slower. Exclude the runner's
# folders, Git, node and pnpm's store, once for all the runners just added.
# Exclusions are only ever added by this script, never removed. If Defender
# cannot be changed from here (no rights, or another antivirus), print the
# line to run by hand and go on.
if ($installed.Count -gt 0) {
  # Git on this machine uses the sign-in already given to the GitHub command
  # line, for github.com only, so there is nothing to sign in to twice and no
  # sign-in window ever opens (the empty first value clears the installer's
  # helper for that address).
  if ((Get-Command gh -ErrorAction SilentlyContinue) -and (Get-Command git -ErrorAction SilentlyContinue)) {
    & git config --global --replace-all "credential.https://github.com.helper" ""
    & git config --global --add "credential.https://github.com.helper" "!gh auth git-credential"
    Write-Output "Git will use the GitHub command line's sign-in for github.com."
  }
  $gitDir = "C:\Program Files\Git"
  $nodeCmd = Get-Command node -ErrorAction SilentlyContinue
  $nodeDir = if ($nodeCmd) { Split-Path -Parent $nodeCmd.Source } else { "" }
  $pnpmStore = ""
  if (Get-Command pnpm -ErrorAction SilentlyContinue) { $pnpmStore = (& pnpm store path 2>$null | Select-Object -First 1) }
  $works = $installed | ForEach-Object { Join-Path $_ "_work" }
  $exclusions = @($Root) + @($works) + @($gitDir, $nodeDir, $pnpmStore) | Where-Object { $_ -and (Test-Path $_) }
  $paths = ($exclusions | ForEach-Object { "'$_'" }) -join ","
  try {
    Add-MpPreference -ExclusionPath $exclusions -ErrorAction Stop
    Write-Output "Defender will skip: $($exclusions -join '; ')"
  } catch {
    Write-Output "Could not add Defender exclusions ($($_.Exception.Message)). Run this by hand as administrator:"
    Write-Output "Add-MpPreference -ExclusionPath $paths"
  }

  # The service account must be able to make worktrees in the project's
  # worktrees folder, or a drive tick woken on a runner starts agents that fail
  # at their first step. Only that folder is granted, in this same elevated run.
  # When it cannot be done from here, say what to run by hand and go on.
  try {
    Grant-WorktreesAccess (Get-WorktreesDir $WorktreesDir) $false
  } catch {
    Write-Output "Could not give the runners access to the worktrees folder ($($_.Exception.Message)). Run this by hand as administrator: powershell -ExecutionPolicy Bypass -File scripts\ci\add-runner.ps1 -GrantWorktreesOnly"
  }
}

if ($failure) { throw $failure }
Write-Output "Added $($installed.Count) runner(s): $((Split-Path -Leaf $installed) -join ', ')."
Write-Output "Next: sh scripts/ci/runner-doctor.sh, then the Runner check workflow from the Actions tab."

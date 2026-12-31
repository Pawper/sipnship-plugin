# The listener's sign-in task, put right under a Windows prompt the person is
# already answering (#7034). A task made from an administrator window can only
# be changed by an administrator, so the listener runs its own approved job
# through this script: the task's action is changed first, then the job runs.
# Only the action changes; who it runs as, when and at what level stay.
#
#   -Payload is base64 of {"node","launcher","file","args"} and, for a try on
#   another task name, "task".
param([Parameter(Mandatory = $true)][string]$Payload)
$ErrorActionPreference = 'Stop'

$job = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($Payload)) | ConvertFrom-Json
$task = if ($job.task) { [string]$job.task } else { 'SipNShip listener' }

# A task that cannot be changed never stops the job the person said Yes to.
try {
  $action = New-ScheduledTaskAction -Execute "$env:SystemRoot\System32\conhost.exe" -Argument "--headless `"$($job.node)`" `"$($job.launcher)`""
  Set-ScheduledTask -TaskName $task -Action $action | Out-Null
  Write-Output 'The task that starts the listener when you sign in is up to date.'
} catch {
  Write-Output "The sign-in task was not changed: $($_.Exception.Message)"
}

$jobArgs = @($job.args)
& powershell -ExecutionPolicy Bypass -File ([string]$job.file) @jobArgs
exit $LASTEXITCODE

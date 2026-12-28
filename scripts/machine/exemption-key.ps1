# The machine key of the plugin check (spec 012, "The administrator prompt,
# where no passkey is set up"). The private half is kept where only an
# administrator can read it, so a signature made with it shows that Windows'
# own prompt was answered at this machine.
#
#   -Action make   make the key once, if there is none, and keep a copy of this
#                  script beside it that only an administrator can change
#   -Action sign   sign one exemption: -Payload is base64 of
#                  {"machine","fingerprint","until","nonce"}. Only that
#                  sentence is ever signed, never text the caller chose whole.
#   -Action wrap   make the key if there is none, then run the administrator
#                  job named in -Payload, so no second prompt is raised.
#
# Run elevated. -Folder names another folder for a try without administrator
# rights; a folder given that way is not locked down and its key proves nothing.
param(
  [Parameter(Mandatory = $true)][ValidateSet('make', 'sign', 'wrap')][string]$Action,
  [string]$Payload = '',
  [string]$Folder = ''
)
$ErrorActionPreference = 'Stop'

$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$elevated = ([Security.Principal.WindowsPrincipal]$identity).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
$own = $Folder -eq ''
if ($own) { $Folder = Join-Path $env:ProgramData 'sipnship-machine-key' }
$private = Join-Path $Folder 'machine-key.private'
$public = Join-Path $Folder 'machine-key.pub'
$signature = Join-Path $Folder 'signature.txt'

$admins = New-Object Security.Principal.SecurityIdentifier 'S-1-5-32-544'
$system = New-Object Security.Principal.SecurityIdentifier 'S-1-5-18'
$users = New-Object Security.Principal.SecurityIdentifier 'S-1-5-32-545'

function Read-Payload {
  [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($Payload)) | ConvertFrom-Json
}

# The folder is made with its access rules in one step. One that is already there is used only when an
# administrator owns it: anything else was put there by someone who could then read the key.
function Initialize-Folder {
  if (Test-Path -LiteralPath $Folder) {
    $item = Get-Item -LiteralPath $Folder -Force
    if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'The machine key folder is a link; nothing was done.' }
    if ($own) {
      $owner = (Get-Acl -LiteralPath $Folder).GetOwner([Security.Principal.SecurityIdentifier])
      if ($owner -ne $admins -and $owner -ne $system) { throw 'The machine key folder was not made by an administrator; nothing was done.' }
    }
    return
  }
  if (-not $own) { New-Item -ItemType Directory -Path $Folder | Out-Null; return }
  $acl = New-Object Security.AccessControl.DirectorySecurity
  $acl.SetAccessRuleProtection($true, $false)
  $acl.SetOwner($admins)
  foreach ($rule in @(@($admins, 'FullControl'), @($system, 'FullControl'), @($users, 'ReadAndExecute'))) {
    $acl.AddAccessRule((New-Object Security.AccessControl.FileSystemAccessRule($rule[0], $rule[1], 'ContainerInherit,ObjectInherit', 'None', 'Allow')))
  }
  [IO.Directory]::CreateDirectory($Folder, $acl) | Out-Null
}

# The private half: its own rules, administrators and the system only, from the moment the file exists.
function Write-Private([byte[]]$bytes) {
  if ($own) {
    $acl = New-Object Security.AccessControl.FileSecurity
    $acl.SetAccessRuleProtection($true, $false)
    $acl.SetOwner($admins)
    foreach ($who in @($admins, $system)) { $acl.AddAccessRule((New-Object Security.AccessControl.FileSystemAccessRule($who, 'FullControl', 'Allow'))) }
    $stream = [IO.File]::Create($private, 4096, [IO.FileOptions]::None, $acl)
  } else {
    $stream = [IO.File]::Create($private)
  }
  try { $stream.Write($bytes, 0, $bytes.Length) } finally { $stream.Dispose() }
}

function ConvertTo-Base64Url([byte[]]$bytes) { [Convert]::ToBase64String($bytes).TrimEnd('=').Replace('+', '-').Replace('/', '_') }

# The public half in the standard form (SPKI): a fixed P-256 header, then the point.
function Write-Public($key) {
  $blob = $key.Export([Security.Cryptography.CngKeyBlobFormat]::EccPublicBlob)
  [byte[]]$head = 0x30, 0x59, 0x30, 0x13, 0x06, 0x07, 0x2A, 0x86, 0x48, 0xCE, 0x3D, 0x02, 0x01, 0x06, 0x08, 0x2A, 0x86, 0x48, 0xCE, 0x3D, 0x03, 0x01, 0x07, 0x03, 0x42, 0x00, 0x04
  [byte[]]$spki = $head + $blob[8..71]
  [IO.File]::WriteAllText($public, (ConvertTo-Base64Url $spki))
}

function Read-Key { [Security.Cryptography.CngKey]::Import([IO.File]::ReadAllBytes($private), [Security.Cryptography.CngKeyBlobFormat]::EccPrivateBlob) }

function New-MachineKey {
  Initialize-Folder
  if (-not (Test-Path -LiteralPath $private)) {
    $how = New-Object Security.Cryptography.CngKeyCreationParameters
    $how.ExportPolicy = [Security.Cryptography.CngExportPolicies]::AllowPlaintextExport
    $key = [Security.Cryptography.CngKey]::Create([Security.Cryptography.CngAlgorithm]::ECDsaP256, [NullString]::Value, $how)
    Write-Private $key.Export([Security.Cryptography.CngKeyBlobFormat]::EccPrivateBlob)
  }
  Write-Public (Read-Key)
  $kept = Join-Path $Folder 'exemption-key.ps1'
  if ($PSCommandPath -ne $kept) { Copy-Item -LiteralPath $PSCommandPath -Destination $kept -Force }
}

function Write-Signature {
  Initialize-Folder
  $p = Read-Payload
  $machine = [string]$p.machine
  if ($machine.Length -lt 1 -or $machine.Length -gt 80 -or $machine -match '[\x00-\x1f\x7f]') { throw 'Not a machine name.' }
  if ([string]$p.fingerprint -cnotmatch '^[0-9a-f]{64}$') { throw 'Not a plugin fingerprint.' }
  if ([string]$p.nonce -cnotmatch '^[A-Za-z0-9_-]{16,128}$') { throw 'Not a one-time number.' }
  if ([string]$p.until -cnotmatch '^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d\.\d{3}Z$') { throw 'Not a time.' }
  if (([DateTimeOffset]::Parse($p.until, [Globalization.CultureInfo]::InvariantCulture) - [DateTimeOffset]::UtcNow).TotalHours -gt 169) { throw 'Longer than seven days.' }
  $text = "sipnship-exemption`n$machine`n$($p.fingerprint)`n$($p.until)`n$($p.nonce)"
  $ecdsa = New-Object Security.Cryptography.ECDsaCng (Read-Key)
  $ecdsa.HashAlgorithm = [Security.Cryptography.CngAlgorithm]::Sha256
  [IO.File]::WriteAllText($signature, (ConvertTo-Base64Url $ecdsa.SignData([Text.Encoding]::UTF8.GetBytes($text))))
}

if ($own -and -not $elevated) { Write-Output 'This needs administrator rights.'; exit 1 }

if ($Action -eq 'wrap') {
  # A key that cannot be made never stops the job the person said Yes to.
  try { New-MachineKey } catch { Write-Output "The machine key was not made: $($_.Exception.Message)" }
  $job = Read-Payload
  $jobArgs = @($job.args)
  & powershell -ExecutionPolicy Bypass -File ([string]$job.file) @jobArgs
  exit $LASTEXITCODE
}

try {
  if ($Action -eq 'make') { New-MachineKey } else { Write-Signature }
} catch {
  Write-Output $_.Exception.Message
  exit 1
}
exit 0

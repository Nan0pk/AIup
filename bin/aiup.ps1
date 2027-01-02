#Requires -Version 5.1
$ErrorActionPreference = 'Stop'

$aiupScript = Join-Path $PSScriptRoot 'aiup'
if (-not (Test-Path -LiteralPath $aiupScript -PathType Leaf)) {
  [Console]::Error.WriteLine("[ERROR] Missing aiup engine at '$aiupScript'")
  exit 1
}

function Get-AiupEngineVersion {
  param([string]$Path)

  $utf8 = [System.Text.UTF8Encoding]::new($false, $true)
  $source = $utf8.GetString([System.IO.File]::ReadAllBytes($Path))
  $versions = [regex]::Matches($source, '(?m)^VERSION="([0-9]+\.[0-9]+\.[0-9]+)"$')
  if ($source -cnotmatch '\A#!/usr/bin/env bash\n' -or $versions.Count -ne 1) {
    throw "Invalid AIup engine at '$Path'."
  }
  return [version]$versions[0].Groups[1].Value
}

function Get-AiupChannelRef {
  param([string]$InstallDir = $PSScriptRoot)

  # The installers write the ref they fetched into .aiup-channel next to the
  # installed scripts; anything missing or invalid falls back to main.
  $marker = if ($InstallDir) { Join-Path $InstallDir '.aiup-channel' } else { '' }
  $ref = ''
  try {
    if (Test-Path -LiteralPath $marker -PathType Leaf) {
      $ref = ([System.IO.File]::ReadAllText($marker)).Trim()
    }
  } catch {
    $ref = ''
  }
  if ($ref -match '^[A-Za-z0-9._/-]+$' -and $ref -notlike '*..*') {
    return $ref
  }
  return 'main'
}

function Invoke-AiupSelfUpdate {
  param([string]$EnginePath)

  $timer = [System.Diagnostics.Stopwatch]::StartNew()
  $status = 'FAILED'
  $version = $null
  $staged = $null
  $updateLock = $null
  try {
    $engine = Get-Item -LiteralPath $EnginePath
    if ($engine.Attributes -band [System.IO.FileAttributes]::ReparsePoint) {
      throw 'Self-update requires an installer-managed copy in ~/.local/bin.'
    }

    # Read the installed version and replace the file under the same lock.
    $updateLock = [System.IO.FileStream]::new(
      "$EnginePath.update-lock", [System.IO.FileMode]::OpenOrCreate,
      [System.IO.FileAccess]::ReadWrite, [System.IO.FileShare]::None, 4096,
      [System.IO.FileOptions]::DeleteOnClose
    )
    $version = Get-AiupEngineVersion -Path $EnginePath
    $staged = Join-Path $engine.DirectoryName ('.aiup-update.' + [guid]::NewGuid().ToString('N'))
    $channelRef = Get-AiupChannelRef
    $null = Invoke-WebRequest -Uri "https://raw.githubusercontent.com/Nan0pk/AIup/$channelRef/bin/aiup" -UseBasicParsing -TimeoutSec 15 -MaximumRedirection 0 -OutFile $staged

    $latest = Get-AiupEngineVersion -Path $staged
    if ($latest -gt $version) {
      [System.IO.File]::Replace($staged, $EnginePath, [NullString]::Value)
      $version = $latest
      $status = 'UPDATED'
    } else {
      $status = 'UP TO DATE'
    }
    $details = "v$version"
  } catch {
    $details = $_.Exception.Message
  } finally {
    if ($staged) {
      Remove-Item -LiteralPath $staged -Force -ErrorAction SilentlyContinue
    }
    if ($updateLock) {
      $updateLock.Dispose()
    }
  }

  return @{
    Version = if ($version) { $version.ToString() } else { $null }
    Status = $status
    Details = $details
    Duration = $timer.Elapsed.TotalSeconds.ToString('0.0', [System.Globalization.CultureInfo]::InvariantCulture) + 's'
  }
}

function Write-AiupSelfUpdateResult {
  param([hashtable]$Result, [switch]$Json)

  if ($Json) {
    $architecture = if ($env:PROCESSOR_ARCHITEW6432) { $env:PROCESSOR_ARCHITEW6432 } else { $env:PROCESSOR_ARCHITECTURE }
    $arch = switch ($architecture) {
      'AMD64' { 'x86_64' }
      'ARM64' { 'aarch64' }
      'x86' { 'i686' }
      default { $architecture }
    }
    $packageManager = 'unknown'
    foreach ($manager in @('winget', 'scoop', 'choco')) {
      if (Get-Command $manager -ErrorAction SilentlyContinue) {
        $packageManager = $manager
        break
      }
    }
    [ordered]@{
      version = $Result.Version
      os = 'Windows_NT'
      arch = $arch
      pkg_manager = $packageManager
      mode = 'self-update'
      counts = [ordered]@{
        total = 1
        up_to_date = [int]($Result.Status -eq 'UP TO DATE')
        updated = [int]($Result.Status -eq 'UPDATED')
        cleaned = 0
        cached = 0
        available = 0
        skipped = 0
        failed = [int]($Result.Status -eq 'FAILED')
      }
      results = @([ordered]@{
        target = 'aiup'
        scope = 'CLI'
        status = $Result.Status
        details = $Result.Details
        duration = $Result.Duration
      })
    } | ConvertTo-Json -Depth 4
  } elseif ($Result.Status -eq 'FAILED') {
    [Console]::Error.WriteLine("aiup: Self-update failed. $($Result.Details)")
  } else {
    Write-Output "aiup: $($Result.Status) ($($Result.Details))"
  }
}

# Self-update can run before discovering Bash or any other optional tools.
if ($args -ccontains '--self-update' -and -not ($args | Where-Object { $_ -cin @('-h', '--help', '-v', '--version') })) {
  $selfUpdateOptions = @(
    '--self-update', '--json', '--no-color', '--no-clean', '--skip-clean', '--skip-cleanup',
    '-S', '--sudo', '--no-sudo', '--force-git'
  )
  foreach ($argument in $args) {
    if ($argument -cnotin $selfUpdateOptions) {
      [Console]::Error.WriteLine("aiup: --self-update cannot be combined with $argument.")
      exit 2
    }
  }

  $userDirectory = if ($env:USERPROFILE) { $env:USERPROFILE } else { $HOME }
  if ($PSScriptRoot -ne (Join-Path $userDirectory '.local\bin')) {
    [Console]::Error.WriteLine('aiup: Self-update requires an installer-managed copy in ~/.local/bin.')
    exit 1
  }

  $result = Invoke-AiupSelfUpdate -EnginePath $aiupScript
  Write-AiupSelfUpdateResult -Result $result -Json:($args -ccontains '--json')
  exit ([int]($result.Status -eq 'FAILED'))
}

function Find-GitBash {
  if ($env:AIUP_BASH -and (Test-Path -LiteralPath $env:AIUP_BASH)) {
    return $env:AIUP_BASH
  }

  $candidates = @(
    (Join-Path $env:ProgramFiles 'Git\bin\bash.exe'),
    (Join-Path $env:ProgramFiles 'Git\usr\bin\bash.exe'),
    $(if (${env:ProgramFiles(x86)}) { Join-Path ${env:ProgramFiles(x86)} 'Git\bin\bash.exe' }),
    $(if ($env:LOCALAPPDATA) { Join-Path $env:LOCALAPPDATA 'Programs\Git\bin\bash.exe' }),
    'C:\msys64\usr\bin\bash.exe'
  ) | Where-Object { $_ }

  foreach ($cand in $candidates) {
    if (Test-Path -LiteralPath $cand) {
      return $cand
    }
  }

  $gitCmd = Get-Command git.exe -ErrorAction SilentlyContinue
  if ($gitCmd) {
    $gitBash = [System.IO.Path]::GetFullPath((Join-Path (Split-Path $gitCmd.Source -Parent) '..\bin\bash.exe'))
    if (Test-Path -LiteralPath $gitBash) {
      return $gitBash
    }
  }

  $bashCmds = Get-Command bash.exe -All -ErrorAction SilentlyContinue | Where-Object {
    $_.Source -and ($_.Source -notmatch '\\(?:System32|Microsoft\\WindowsApps)\\bash\.exe$')
  }
  if ($bashCmds) {
    return ($bashCmds | Select-Object -First 1 -ExpandProperty Source)
  }

  return $null
}

$bashExe = Find-GitBash
if (-not $bashExe) {
  [Console]::Error.WriteLine('[ERROR] Git Bash / MSYS2 bash.exe was not found.')
  [Console]::Error.WriteLine('Install Git for Windows: winget install Git.Git')
  exit 1
}

$prevOutEnc = [Console]::OutputEncoding
$prevInEnc = [Console]::InputEncoding
try {
  $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
  [Console]::OutputEncoding = $utf8NoBom
  [Console]::InputEncoding = $utf8NoBom
} catch {}

# Flatten PowerShell comma-parsed arguments (e.g., `aiup -o claude,zcode`)
$flatArgs = New-Object System.Collections.Generic.List[string]
foreach ($a in $args) {
  if ($a -is [System.Array]) {
    $flatArgs.Add(($a -join ','))
  } else {
    $flatArgs.Add([string]$a)
  }
}

try {
  & $bashExe $aiupScript @flatArgs
  $rc = $LASTEXITCODE
} finally {
  try {
    [Console]::OutputEncoding = $prevOutEnc
    [Console]::InputEncoding = $prevInEnc
  } catch {}
}

exit $rc

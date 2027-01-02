#Requires -Version 5.1
# Windows PowerShell smoke test for aiup / uai wrappers
param([switch]$SelfUpdateOnly)

$ErrorActionPreference = 'Stop'

$RootDir = Split-Path $PSScriptRoot -Parent
$AiupPs1 = Join-Path $RootDir 'bin\aiup.ps1'
$UaiPs1  = Join-Path $RootDir 'bin\uai.ps1'
$AiupCmd = Join-Path $RootDir 'bin\aiup.cmd'
$UaiCmd  = Join-Path $RootDir 'bin\uai.cmd'

$pass = 0
$fail = 0

function Assert-True {
  param([string]$Name, [bool]$Condition)
  if ($Condition) {
    Write-Host "PASS: $Name"
    $script:pass++
  } else {
    Write-Host "FAIL: $Name" -ForegroundColor Red
    $script:fail++
  }
}

# Invoke-RestMethod preserves a BOM in script text passed through the pipeline.
# ASCII also lets Windows PowerShell 5.1 read a local copy without a BOM.
$installerPath = Join-Path $RootDir 'install.ps1'
$installerText = [Text.Encoding]::UTF8.GetString([IO.File]::ReadAllBytes($installerPath))
Assert-True 'install.ps1 is ASCII without a BOM for local and piped execution' (
  $installerText.StartsWith('#Requires', [StringComparison]::Ordinal) -and $installerText -notmatch '[^\x00-\x7F]'
)

# 1. Native self-update and Windows launcher dispatch without Bash.
$parseErrors = $null
$launcherAst = [System.Management.Automation.Language.Parser]::ParseFile($AiupPs1, [ref]$null, [ref]$parseErrors)
if ($parseErrors) { throw ($parseErrors | Out-String) }
foreach ($name in @('Get-AiupEngineVersion', 'Get-AiupChannelRef', 'Invoke-AiupSelfUpdate', 'Write-AiupSelfUpdateResult')) {
  $definition = $launcherAst.Find({
    param($node)
    $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq $name
  }, $false)
  if (-not $definition) { throw "Could not find $name in the Windows launcher." }
  . ([scriptblock]::Create($definition.Extent.Text))
}

function Test-AiupSelfUpdate {
  param($FixtureRoot)

  function Invoke-WebRequest {
    param($Uri, [switch]$UseBasicParsing, $TimeoutSec, $MaximumRedirection, $OutFile)
    if ($Uri -ne 'https://raw.githubusercontent.com/Nan0pk/AIup/main/bin/aiup') {
      throw "Unexpected download URL: $Uri"
    }
    [System.IO.File]::WriteAllText($OutFile, $downloadBody)
    if ($downloadFails) { throw 'Simulated interrupted download' }
  }

  $fixture = Join-Path $FixtureRoot 'aiup'
  $oldBody = "#!/usr/bin/env bash" + [char]10 + 'VERSION="1.9.0"' + [char]10
  $newBody = "#!/usr/bin/env bash" + [char]10 + 'VERSION="1.10.0"' + [char]10
  [System.IO.File]::WriteAllText($fixture, $oldBody)

  $downloadFails = $false
  $downloadBody = $newBody
  $update = Invoke-AiupSelfUpdate -EnginePath $fixture
  $json = Write-AiupSelfUpdateResult -Result $update -Json | ConvertFrom-Json
  Assert-True 'self-update replaces the engine and reports the new version' (
    $json.mode -eq 'self-update' -and $json.version -eq '1.10.0' -and $json.counts.updated -eq 1 -and
    $json.results[0].status -eq 'UPDATED' -and [System.IO.File]::ReadAllText($fixture) -ceq $newBody
  )

  $sameVersion = Invoke-AiupSelfUpdate -EnginePath $fixture
  $downloadBody = $oldBody
  $olderVersion = Invoke-AiupSelfUpdate -EnginePath $fixture
  Assert-True 'self-update skips the same or an older version' (
    $sameVersion.Status -eq 'UP TO DATE' -and $olderVersion.Status -eq 'UP TO DATE'
  )

  $downloadBody = 'VERSION="99.0.0"'
  $invalid = Invoke-AiupSelfUpdate -EnginePath $fixture
  $downloadBody = $oldBody
  $downloadFails = $true
  $interrupted = Invoke-AiupSelfUpdate -EnginePath $fixture
  Assert-True 'invalid and interrupted downloads preserve the installed engine' (
    $invalid.Status -eq 'FAILED' -and $interrupted.Status -eq 'FAILED' -and
    [System.IO.File]::ReadAllText($fixture) -ceq $newBody -and
    @(Get-ChildItem -LiteralPath $FixtureRoot -Force).Count -eq 1
  )
}

$fixtureRoot = Join-Path ([System.IO.Path]::GetTempPath()) ('aiup-self-update-smoke-' + [guid]::NewGuid().ToString('N'))
[void][System.IO.Directory]::CreateDirectory($fixtureRoot)
try {
  Test-AiupSelfUpdate -FixtureRoot $fixtureRoot

  $channelFixture = Join-Path $fixtureRoot 'channel'
  [void][System.IO.Directory]::CreateDirectory($channelFixture)
  Assert-True 'channel defaults to main without a marker' (
    (Get-AiupChannelRef -InstallDir $channelFixture) -eq 'main'
  )
  [System.IO.File]::WriteAllText((Join-Path $channelFixture '.aiup-channel'), 'arena/a174c329-aiup')
  Assert-True 'channel marker selects the installed ref' (
    (Get-AiupChannelRef -InstallDir $channelFixture) -eq 'arena/a174c329-aiup'
  )
  [System.IO.File]::WriteAllText((Join-Path $channelFixture '.aiup-channel'), 'not a ref; rm -rf /')
  Assert-True 'invalid channel marker falls back to main' (
    (Get-AiupChannelRef -InstallDir $channelFixture) -eq 'main'
  )
  [System.IO.File]::WriteAllText((Join-Path $channelFixture '.aiup-channel'), "arena/a174c329-aiup`r`n")
  Assert-True 'channel marker tolerates trailing newlines' (
    (Get-AiupChannelRef -InstallDir $channelFixture) -eq 'arena/a174c329-aiup'
  )
} finally {
  foreach ($fixtureFile in (Get-ChildItem -LiteralPath $fixtureRoot -Force)) {
    Remove-Item -LiteralPath $fixtureFile.FullName -Force -Recurse
  }
  Remove-Item -LiteralPath $fixtureRoot
}

foreach ($launcher in @($AiupPs1, $UaiPs1, $AiupCmd, $UaiCmd)) {
  & $launcher --json --self-update --check
  Assert-True "$(Split-Path $launcher -Leaf) dispatches self-update and rejects check mode" ($LASTEXITCODE -eq 2)
}

if ($SelfUpdateOnly) {
  Write-Host "PowerShell Summary: $pass passed, $fail failed"
  if ($fail -gt 0) { exit 1 }
  exit 0
}

# PowerShell launcher help + version
$verOut = & $AiupPs1 -v
Assert-True 'aiup.ps1 -v succeeds' ($LASTEXITCODE -eq 0 -and $verOut -match 'aiup version')

$uaiVer = & $UaiPs1 -v
Assert-True 'uai.ps1 -v succeeds' ($LASTEXITCODE -eq 0 -and $uaiVer -match 'aiup version')

# 2. CMD launcher help + version
$cmdVer = & $AiupCmd -v
Assert-True 'aiup.cmd -v succeeds' ($LASTEXITCODE -eq 0 -and $cmdVer -match 'aiup version')

$uaiCmdVer = & $UaiCmd -v
Assert-True 'uai.cmd -v succeeds' ($LASTEXITCODE -eq 0 -and $uaiCmdVer -match 'aiup version')

# 3. Inventory JSON via PowerShell wrapper
$invJson = & $AiupPs1 -l --json | Out-String
$invObj = $invJson | ConvertFrom-Json
Assert-True 'aiup.ps1 -l --json parses cleanly' ($LASTEXITCODE -eq 0 -and $null -ne $invObj.cli_harnesses -and $null -ne $invObj.desktop_apps)

# 4. Unquoted comma-separated targets via PowerShell wrapper (-o clean-dumps,clean-electron)
$chkJson = & $AiupPs1 -c -C -o clean-dumps,clean-electron --json | Out-String
$chkObj = $chkJson | ConvertFrom-Json
Assert-True 'aiup.ps1 handles comma-separated targets' ($LASTEXITCODE -eq 0 -and $chkObj.mode -eq 'check' -and $chkObj.results.Count -ge 1)

Write-Host "`nPowerShell Summary: $pass passed, $fail failed"
if ($fail -gt 0) { exit 1 }

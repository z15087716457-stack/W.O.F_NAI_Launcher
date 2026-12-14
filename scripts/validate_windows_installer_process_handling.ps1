param(
  [string]$MakensisPath
)

$ErrorActionPreference = 'Stop'

function Get-MakensisPath {
  if (-not [string]::IsNullOrWhiteSpace($MakensisPath)) {
    if (-not (Test-Path -LiteralPath $MakensisPath)) {
      throw "makensis.exe was not found: $MakensisPath"
    }
    return (Resolve-Path -LiteralPath $MakensisPath).Path
  }

  $command = Get-Command 'makensis.exe' -ErrorAction SilentlyContinue |
    Select-Object -First 1
  if ($command) {
    return $command.Source
  }

  foreach ($candidate in @(
      "${env:ProgramFiles(x86)}\NSIS\makensis.exe",
      "$env:ProgramFiles\NSIS\makensis.exe"
    )) {
    if (Test-Path -LiteralPath $candidate) {
      return $candidate
    }
  }

  throw 'makensis.exe was not found. Install NSIS or pass -MakensisPath.'
}

function Invoke-Makensis {
  param(
    [Parameter(Mandatory)]
    [string]$OutputPath,
    [Parameter(Mandatory)]
    [string]$InstallPath,
    [Parameter(Mandatory)]
    [string]$SourcePath,
    [Parameter(Mandatory)]
    [string]$UninstallKey,
    [string]$ProcessQueryAccess
  )

  $arguments = @(
    '/INPUTCHARSET',
    'UTF8',
    '/DVERSION=0.0.0-test',
    '/DAPP_NAME=W.O.F NAI Studio Process Test',
    '/DNO_SHORTCUTS',
    '/DAPP_EXE=nai_launcher_process_test.exe',
    '/DPUBLISHER=W.O.F Test',
    "/DUNINSTALL_KEY=$UninstallKey",
    "/DLEGACY_UNINSTALL_KEY=$UninstallKey-Legacy",
    "/DINSTALL_DIR=$InstallPath",
    "/DSOURCE_DIR=$SourcePath",
    "/DOUT_FILE=$OutputPath"
  )
  if (-not [string]::IsNullOrWhiteSpace($ProcessQueryAccess)) {
    $arguments += "/DPROCESS_QUERY_ACCESS=$ProcessQueryAccess"
  }
  $arguments += $script:NsisScript

  & $script:Makensis @arguments
  if ($LASTEXITCODE -ne 0) {
    throw "makensis.exe failed with exit code $LASTEXITCODE"
  }
  if (-not (Test-Path -LiteralPath $OutputPath)) {
    throw "NSIS did not produce the expected installer: $OutputPath"
  }
}

function Start-HiddenProcess {
  param(
    [Parameter(Mandatory)]
    [string]$Path
  )

  $process = Start-Process `
    -FilePath $Path `
    -ArgumentList @('-t', '127.0.0.1') `
    -WindowStyle Hidden `
    -PassThru
  [void]$script:StartedProcesses.Add($process)
  Start-Sleep -Milliseconds 300
  $process.Refresh()
  if ($process.HasExited) {
    throw "Test process exited unexpectedly: $Path"
  }
  return $process
}

function Invoke-SilentExecutable {
  param(
    [Parameter(Mandatory)]
    [string]$Path,
    [string]$InstallDir
  )

  $arguments = @('/S')
  if (-not [string]::IsNullOrWhiteSpace($InstallDir)) {
    # NSIS 约定：/D= 必须是最后一个参数且路径不带引号（测试用 TEMP 路径无空格）
    $arguments += "/D=$InstallDir"
  }
  $process = Start-Process `
    -FilePath $Path `
    -ArgumentList $arguments `
    -WindowStyle Hidden `
    -Wait `
    -PassThru
  return $process.ExitCode
}

function Assert-ProcessState {
  param(
    [Parameter(Mandatory)]
    [System.Diagnostics.Process]$Process,
    [Parameter(Mandatory)]
    [bool]$HasExited,
    [Parameter(Mandatory)]
    [string]$Message
  )

  $Process.Refresh()
  if ($Process.HasExited -ne $HasExited) {
    throw $Message
  }
}

$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$script:NsisScript = Join-Path $repoRoot 'installer\windows\nai_launcher.nsi'
$script:Makensis = Get-MakensisPath
$script:StartedProcesses = [System.Collections.Generic.List[System.Diagnostics.Process]]::new()
$testId = [Guid]::NewGuid().ToString('N')
$tempRoot = Join-Path $env:TEMP "nai-launcher-installer-process-$testId"
$sourceDir = Join-Path $tempRoot 'source'
$installDir = Join-Path $tempRoot 'installed'
$otherDir = Join-Path $tempRoot 'other'
$outputDir = Join-Path $tempRoot 'output'
$appName = 'nai_launcher_process_test.exe'
$uninstallKey = "Software\Aaalice\InstallerProcessTest\$testId"

try {
  foreach ($directory in @($sourceDir, $installDir, $otherDir, $outputDir)) {
    [void](New-Item -ItemType Directory -Path $directory -Force)
  }

  $ping = Join-Path $env:SystemRoot 'System32\ping.exe'
  Copy-Item -LiteralPath $ping -Destination (Join-Path $sourceDir $appName)
  Copy-Item -LiteralPath $ping -Destination (Join-Path $installDir $appName)
  Copy-Item -LiteralPath $ping -Destination (Join-Path $otherDir $appName)
  Set-Content `
    -LiteralPath (Join-Path $sourceDir 'source-version.txt') `
    -Value 'new installer payload' `
    -Encoding UTF8

  $normalInstaller = Join-Path $outputDir 'normal-setup.exe'
  Invoke-Makensis `
    -OutputPath $normalInstaller `
    -InstallPath $installDir `
    -SourcePath $sourceDir `
    -UninstallKey $uninstallKey

  $targetProcess = Start-HiddenProcess -Path (Join-Path $installDir $appName)
  $otherProcess = Start-HiddenProcess -Path (Join-Path $otherDir $appName)

  $installExit = Invoke-SilentExecutable -Path $normalInstaller
  if ($installExit -ne 0) {
    throw "Normal silent installer exited with code $installExit"
  }
  Assert-ProcessState `
    -Process $targetProcess `
    -HasExited $true `
    -Message 'The installer did not stop the executable from its own install directory.'
  Assert-ProcessState `
    -Process $otherProcess `
    -HasExited $false `
    -Message 'The installer stopped a same-named executable from another directory.'
  if (-not (Test-Path -LiteralPath (Join-Path $installDir 'source-version.txt'))) {
    throw 'The normal installer did not copy its payload.'
  }

  $uninstaller = Join-Path $installDir 'Uninstall.exe'
  $uninstallExit = Invoke-SilentExecutable -Path $uninstaller
  if ($uninstallExit -ne 0) {
    throw "Silent uninstaller exited with code $uninstallExit"
  }
  Assert-ProcessState `
    -Process $otherProcess `
    -HasExited $false `
    -Message 'The uninstaller stopped a same-named executable from another directory.'

  [void](New-Item -ItemType Directory -Path $installDir -Force)
  Copy-Item -LiteralPath $ping -Destination (Join-Path $installDir $appName)
  Set-Content `
    -LiteralPath (Join-Path $installDir 'existing-version.txt') `
    -Value 'existing installation' `
    -Encoding UTF8

  $blockedInstaller = Join-Path $outputDir 'blocked-setup.exe'
  Invoke-Makensis `
    -OutputPath $blockedInstaller `
    -InstallPath $installDir `
    -SourcePath $sourceDir `
    -UninstallKey $uninstallKey `
    -ProcessQueryAccess '0'

  $unreadableTarget = Start-HiddenProcess -Path (Join-Path $installDir $appName)
  $blockedExit = Invoke-SilentExecutable -Path $blockedInstaller
  if ($blockedExit -ne 3) {
    throw "Fail-closed installer exited with code $blockedExit instead of 3."
  }
  Assert-ProcessState `
    -Process $unreadableTarget `
    -HasExited $false `
    -Message 'The fail-closed installer stopped a process whose path it could not inspect.'
  if (-not (Test-Path -LiteralPath (Join-Path $installDir 'existing-version.txt'))) {
    throw 'The fail-closed installer modified the existing installation.'
  }
  if (Test-Path -LiteralPath (Join-Path $installDir 'source-version.txt')) {
    throw 'The fail-closed installer copied files after process inspection failed.'
  }
  if (-not (Test-Path -LiteralPath (Join-Path $installDir 'install_diagnostics.log'))) {
    throw 'The blocked installer did not write install_diagnostics.log.'
  }

  # 场景 C：查询失败但目标 exe 无进程占用（他目录实例在跑）→ 探锁放行 + 落诊断
  $idleDir = Join-Path $tempRoot 'idle'
  [void](New-Item -ItemType Directory -Path $idleDir -Force)
  Copy-Item -LiteralPath $ping -Destination (Join-Path $idleDir $appName)
  $idleExit = Invoke-SilentExecutable -Path $blockedInstaller -InstallDir $idleDir
  if ($idleExit -ne 0) {
    throw "Softened installer exited with code $idleExit instead of 0 while the target exe was idle."
  }
  if (-not (Test-Path -LiteralPath (Join-Path $idleDir 'source-version.txt'))) {
    throw 'The softened installer did not copy its payload while the target exe was idle.'
  }
  if (-not (Test-Path -LiteralPath (Join-Path $idleDir 'install_diagnostics.log'))) {
    throw 'The softened installer did not write install_diagnostics.log when proceeding.'
  }
  Assert-ProcessState `
    -Process $otherProcess `
    -HasExited $false `
    -Message 'The softened installer stopped a same-named executable from another directory.'

  $idleUninstallExit = Invoke-SilentExecutable -Path (Join-Path $idleDir 'Uninstall.exe')
  if ($idleUninstallExit -ne 0) {
    throw "Softened silent uninstaller exited with code $idleUninstallExit instead of 0."
  }
  Assert-ProcessState `
    -Process $otherProcess `
    -HasExited $false `
    -Message 'The softened uninstaller stopped a same-named executable from another directory.'

  # 场景 D：全新目录（目标 exe 不存在）→ 无锁放行
  $freshDir = Join-Path $tempRoot 'fresh'
  $freshExit = Invoke-SilentExecutable -Path $blockedInstaller -InstallDir $freshDir
  if ($freshExit -ne 0) {
    throw "Softened installer exited with code $freshExit instead of 0 on a fresh directory."
  }
  if (-not (Test-Path -LiteralPath (Join-Path $freshDir 'source-version.txt'))) {
    throw 'The softened installer did not copy its payload into a fresh directory.'
  }

  $freshUninstallExit = Invoke-SilentExecutable -Path (Join-Path $freshDir 'Uninstall.exe')
  if ($freshUninstallExit -ne 0) {
    throw "Fresh-directory silent uninstaller exited with code $freshUninstallExit instead of 0."
  }

  # A file handle can prevent overwrite even when this executable has no process.
  $lockedDir = Join-Path $tempRoot 'locked-payload'
  [void](New-Item -ItemType Directory -Path $lockedDir -Force)
  $lockedExe = Join-Path $lockedDir $appName
  Copy-Item -LiteralPath (Join-Path $env:SystemRoot 'System32\whoami.exe') -Destination $lockedExe
  $oldHash = (Get-FileHash -LiteralPath $lockedExe -Algorithm SHA256).Hash
  $newHash = (Get-FileHash -LiteralPath (Join-Path $sourceDir $appName) -Algorithm SHA256).Hash
  $registryPath = "HKCU:\$uninstallKey"
  [void](New-Item -Path $registryPath -Force)
  Set-ItemProperty -LiteralPath $registryPath -Name DisplayVersion -Value 'old-version'
  $lock = [System.IO.File]::OpenRead($lockedExe)
  try {
    $lockedExit = Invoke-SilentExecutable -Path $normalInstaller -InstallDir $lockedDir
  } finally {
    $lock.Dispose()
  }
  if ($lockedExit -ne 4) {
    throw "Payload-write failure returned $lockedExit instead of 4."
  }
  if ((Get-FileHash -LiteralPath $lockedExe -Algorithm SHA256).Hash -ne $oldHash) {
    throw 'The locked executable unexpectedly changed.'
  }
  if ((Get-ItemProperty -LiteralPath $registryPath).DisplayVersion -ne 'old-version') {
    throw 'The failed installer registered a successful update.'
  }
  $retryExit = Invoke-SilentExecutable -Path $normalInstaller -InstallDir $lockedDir
  if ($retryExit -ne 0 -or (Get-FileHash -LiteralPath $lockedExe -Algorithm SHA256).Hash -ne $newHash) {
    throw 'The installer did not replace the executable after releasing the lock.'
  }
  $retryUninstallExit = Invoke-SilentExecutable -Path (Join-Path $lockedDir 'Uninstall.exe')
  if ($retryUninstallExit -ne 0) {
    throw "Retry uninstall exited with code $retryUninstallExit."
  }

  # The non-silent update mode must complete without wizard interaction and
  # install into the explicit directory, even when the path contains spaces.
  $updateDir = Join-Path $tempRoot 'update install'
  [void](New-Item -ItemType Directory -Path $updateDir)
  $protectedData = @('user-data', 'agent-data', 'text-agent-data', 'writing-studio-data', '.studio-data-backup-fixture')
  foreach ($folder in $protectedData) {
    $dataDir = New-Item -ItemType Directory -Path (Join-Path $updateDir $folder)
    [IO.File]::WriteAllText((Join-Path $dataDir.FullName 'state.txt'), $folder)
  }
  $updateExe = Join-Path $updateDir $appName
  Copy-Item -LiteralPath (Join-Path $env:SystemRoot 'System32\whoami.exe') -Destination $updateExe
  $updateProcess = Start-Process -FilePath $normalInstaller `
    -ArgumentList "/UPDATE /D=$updateDir" -WindowStyle Hidden -PassThru
  [void]$script:StartedProcesses.Add($updateProcess)
  if (-not $updateProcess.WaitForExit(20000)) {
    throw 'The visible update did not complete automatically.'
  }
  if ($updateProcess.ExitCode -ne 0 -or
      (Get-FileHash -LiteralPath $updateExe -Algorithm SHA256).Hash -ne $newHash -or
      (Get-ItemProperty -LiteralPath $registryPath).InstallLocation -ne $updateDir) {
    throw 'The visible update did not replace the program in its original directory.'
  }

  $exit = Invoke-SilentExecutable -Path (Join-Path $updateDir 'Uninstall.exe')
  if ($exit -ne 0 -or (Test-Path -LiteralPath $updateExe)) {
    throw 'The test uninstaller failed to remove the updated program.'
  }
  foreach ($folder in $protectedData) {
    if ([IO.File]::ReadAllText((Join-Path $updateDir "$folder/state.txt")) -cne $folder) {
      throw "Update or uninstall modified private state in $folder."
    }
  }
  Write-Host 'Windows installer process isolation, lock-probe, payload-write failure, retry, visible update and private data preservation checks passed.'
} finally {
  foreach ($process in $script:StartedProcesses) {
    try {
      $process.Refresh()
      if (-not $process.HasExited) {
        Stop-Process -Id $process.Id -Force
      }
    } catch {
      Write-Warning "Failed to stop test process $($process.Id): $($_.Exception.Message)"
    }
  }

  $registryPath = "HKCU:\$uninstallKey"
  if (Test-Path -LiteralPath $registryPath) {
    Remove-Item -LiteralPath $registryPath -Recurse -Force
  }

  if (Test-Path -LiteralPath $tempRoot) {
    $resolvedTemp = [System.IO.Path]::GetFullPath($tempRoot)
    $resolvedBase = [System.IO.Path]::GetFullPath($env:TEMP).TrimEnd('\') + '\'
    if (-not $resolvedTemp.StartsWith(
        $resolvedBase,
        [System.StringComparison]::OrdinalIgnoreCase
      )) {
      throw "Refusing to remove a test directory outside TEMP: $resolvedTemp"
    }
    Remove-Item -LiteralPath $resolvedTemp -Recurse -Force
  }
}

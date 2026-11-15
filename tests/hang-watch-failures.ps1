$ErrorActionPreference = 'Stop'
$root = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..'))
$fixtureDir = Join-Path $PSScriptRoot ('results/hang-helper-' + $PID)
$ownedObserver = $null
$ownedHelper = $null
try {
    [IO.Directory]::CreateDirectory($fixtureDir) | Out-Null
    Add-Type -Path (Join-Path $root 'tools/HangObserver.cs')
    $dummy = Join-Path $fixtureDir 'blocked-helper.ps1'
    [IO.File]::WriteAllText($dummy, @'
param([switch]$Dump,[int]$TargetPid,[long]$Creation,[string]$OutputDirectory,[string]$DumpPath)
[IO.File]::WriteAllText($DumpPath+'.pid', [string]$PID)
Start-Sleep -Seconds 60
'@)
    $process = [Diagnostics.Process]::GetCurrentProcess()
    $created = $process.StartTime.ToFileTimeUtc()
    $partial = Join-Path $fixtureDir 'timeout.partial'
    $method = [EacHangObserver].GetMethod('DumpChild', [Reflection.BindingFlags]'NonPublic,Static')
    $watch = [Diagnostics.Stopwatch]::StartNew()
    $result = $method.Invoke($null, [object[]]@([IntPtr]$process.Handle,[int]$PID,[long]$created,[string]$partial,[string]$fixtureDir,[string]$dummy))
    if ($result -ne 73 -or $watch.Elapsed.TotalSeconds -gt 22) { throw "Helper timeout failed: $result" }
    $helperId = [int][IO.File]::ReadAllText($partial+'.pid')
    if (Get-Process -Id $helperId -ErrorAction SilentlyContinue) { throw 'Timed out helper is still alive' }

    # If the observer itself disappears during a stuck dump, its job object's
    # KILL_ON_JOB_CLOSE must remove that exact helper without touching target.
    $observerScript = Join-Path $fixtureDir 'observer-fixture.ps1'
    [IO.File]::WriteAllText($observerScript, @'
param([string]$Source,[string]$Dummy,[string]$Partial,[string]$Directory,[int]$TargetId,[long]$Created)
Add-Type -Path $Source
$p=[Diagnostics.Process]::GetProcessById($TargetId)
$m=[EacHangObserver].GetMethod('DumpChild',[Reflection.BindingFlags]'NonPublic,Static')
$m.Invoke($null,[object[]]@([IntPtr]$p.Handle,[int]$TargetId,[long]$Created,[string]$Partial,[string]$Directory,[string]$Dummy))
'@)
    $partial = Join-Path $fixtureDir 'observer-loss.partial'
    $shell = Join-Path $env:WINDIR 'System32/WindowsPowerShell/v1.0/powershell.exe'
    $arguments = @('-NoLogo','-NoProfile','-NonInteractive','-ExecutionPolicy','Bypass','-File',('"'+$observerScript+'"'),
        '-Source',('"'+(Join-Path $root 'tools/HangObserver.cs')+'"'),'-Dummy',('"'+$dummy+'"'),
        '-Partial',('"'+$partial+'"'),'-Directory',('"'+$fixtureDir+'"'),'-TargetId',$PID,'-Created',$created)
    $ownedObserver = Start-Process -FilePath $shell -ArgumentList $arguments -WindowStyle Hidden -PassThru
    $budget = [Diagnostics.Stopwatch]::StartNew()
    while (!(Test-Path -LiteralPath ($partial+'.pid')) -and $budget.Elapsed.TotalSeconds -lt 10) { Start-Sleep -Milliseconds 50 }
    if (!(Test-Path -LiteralPath ($partial+'.pid'))) { throw 'Observer-loss helper did not start' }
    $ownedHelper = [Diagnostics.Process]::GetProcessById([int][IO.File]::ReadAllText($partial+'.pid'))
    $ownedObserver.Kill()
    $ownedObserver.WaitForExit()
    if (!$ownedHelper.WaitForExit(4000)) { throw 'Observer loss left an orphan dump helper' }
    if ($process.HasExited) { throw 'Target was affected' }
    Write-Output 'PASS hang_helper_checks=3 timeout, timeout_cleanup, observer_loss_cleanup'
} finally {
    foreach ($owned in @($ownedObserver,$ownedHelper)) {
        if ($owned -and !$owned.HasExited) { $owned.Kill(); $owned.WaitForExit(3000) | Out-Null }
    }
    $resolved = [IO.Path]::GetFullPath($fixtureDir)
    $allowed = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot 'results')) + [IO.Path]::DirectorySeparatorChar
    if (!$resolved.StartsWith($allowed, [StringComparison]::OrdinalIgnoreCase)) { throw 'Unexpected cleanup path' }
    if (Test-Path -LiteralPath $resolved) { Remove-Item -LiteralPath $resolved -Recurse -Force }
}

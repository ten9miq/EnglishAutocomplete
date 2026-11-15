param(
    [Parameter(Mandatory=$true)][int]$TargetPid,
    [Parameter(Mandatory=$true)][long]$Creation,
    [string]$MapName,
    [Parameter(Mandatory=$true)][string]$OutputDirectory,
    [int]$ThresholdMs = 15000,
    [switch]$Dump,
    [string]$DumpPath,
    [long]$MaxBytes = 33554432
)
$ErrorActionPreference = 'Stop'
# Windows PowerShell/.NET and system DbgHelp only; no Python or downloads.
try {
    Add-Type -Path (Join-Path $PSScriptRoot 'HangObserver.cs')
    if ($Dump) {
        exit ([EacHangObserver]::Dump($TargetPid, $Creation, $DumpPath, $MaxBytes))
    }
    exit ([EacHangObserver]::Watch($TargetPid, $Creation, $MapName, $OutputDirectory, $ThresholdMs, $PSCommandPath))
} catch {
    # Do not persist exception messages or command lines, which may contain data.
    try {
        [IO.Directory]::CreateDirectory($OutputDirectory) | Out-Null
        $failure = Join-Path $OutputDirectory 'watchdog-startup.txt'
        [IO.File]::WriteAllText($failure, ('utc=' + [DateTime]::UtcNow.ToString('o') + "`ntarget_pid=$TargetPid`nstatus=watchdog-start-failed`n"))
    } catch {}
    exit 1
}

#Requires AutoHotkey v2.0+
#SingleInstance Off
#Include ..\Lib\All.ahk

if A_Args.Length && A_Args[1] = "--fixture" {
    Fixture(A_Args[2], A_Args[3])
    return
}
Checks := 0
Root := A_ScriptDir "\.."
Directory := A_ScriptDir "\results\hang-watch-" DllCall("GetCurrentProcessId", "UInt")
Owned := [], Observers := []
OnError Fail
OnExit Cleanup
DetectHiddenWindows true
DirCreate Directory

healthy := StartFixture("healthy")
WaitFor(() => HasEvent(healthy.Dir, "event=watching"), 10000, "healthy observer starts")
Sleep 2000
Assert(!FileExist(healthy.Dir "\hang-1.dmp"), "healthy heartbeat does not trigger dump")
; A forged creation time must never attach to the same PID's live process.
bad := Directory "\wrong-identity"
code := RunObserver(healthy, bad, healthy.Created + 1)
Assert(code = 1 && HasEvent(bad, "event=observer-failed") && !FileExist(bad "\hang-1.dmp"), "PID creation-time mismatch is refused")

; Exercise the actual DbgHelp IO cap with a deliberately tiny limit.
capped := Directory "\capped.dmp.partial"
code := RunWait(PowerShell() ' -File "' Root '\tools\hang_watch.ps1" -Dump -TargetPid ' healthy.Pid
    . ' -Creation ' healthy.Created ' -OutputDirectory "' Directory '" -DumpPath "' capped '" -MaxBytes 1024', , "Hide")
Assert(code = 12 && FileExist(capped) && FileGetSize(capped) > 0 && FileGetSize(capped) <= 1024,
    "native IO callback enforces dump byte cap after actual output begins")
CloseFixture(healthy)
WaitFor(() => !ProcessExist(healthy.Observer), 7000, "observer exits with normal target shutdown")
Assert(HasEvent(healthy.Dir, "event=normal-stop") || HasEvent(healthy.Dir, "event=target-exited"), "normal termination is recorded")

hung := StartFixture("hung")
WaitFor(() => HasEvent(hung.Dir, "event=dump-saved"), 25000, "native Sleep hang is dumped automatically")
Assert(ProcessExist(hung.Pid), "diagnosis does not kill or restart hung target")
report := FileRead(hung.Dir "\hang-1.txt")
Assert(InStr(report, "target_pid=" hung.Pid " creation_filetime=" hung.Created), "saved report pins exact target identity")
Assert(InStr(report, "trace_category=99") && InStr(report, "trace_stage=123") && InStr(report, "trace_detail=456"), "last numeric progress survives blocked main thread")
CheckDump(hung.Dir "\hang-1.dmp", hung.Pid)
Sleep 1800
Assert(!FileExist(hung.Dir "\hang-2.dmp"), "persistent hang produces only one capture attempt")
ProcessClose hung.Pid ; only our own disposable fixture, never user AHK
ProcessWaitClose hung.Pid, 3
WaitFor(() => !ProcessExist(hung.Observer), 7000, "observer exits after abrupt target loss")
Assert(HasEvent(hung.Dir, "event=target-exited"), "abrupt loss retains final numeric snapshot")
Assert(FileExist(hung.Dir "\hang-1.dmp"), "dump remains after the target is gone")
Assert(!FileExist(hung.Dir "\hang-1.dmp.partial"), "successful capture leaves no partial dump")
; Repeated target lifetimes share a bounded archive: two slots, then replace
; the oldest. No individual lifetime can produce a second attempt.
loop 2 {
    next := StartFixture("hung")
    WaitFor(() => HasTargetEvent(next, "event=dump-saved"), 25000, "next lifetime is archived")
    Assert(FileExist(next.Dir "\hang-1.dmp") && FileExist(next.Dir "\hang-2.dmp"), "archive retains two fixed dump slots")
    Assert(InStr(FileRead(next.Dir "\hang-1.txt") FileRead(next.Dir "\hang-2.txt"), "target_pid=" next.Pid " creation_filetime=" next.Created), "retained manifest identifies newest lifetime")
    ProcessClose next.Pid
    ProcessWaitClose next.Pid, 3
    WaitFor(() => !ProcessExist(next.Observer), 7000, "next observer also leaves no orphan")
}
FileAppend "PASS hang_watch_checks=" Checks " AHK=" A_AhkVersion "`n", "*"
ExitApp 0

Fixture(directory, mode) {
    global FixtureWatch
    journal := EacRuntimeLog(directory)
    FixtureWatch := EacHangWatch(A_ScriptDir "\..", journal, 2000, directory)
    if !FixtureWatch.HasOwnProp("ObserverPid")
        ExitApp 2
    if FileExist(directory "\fixture.txt")
        FileDelete directory "\fixture.txt"
    FileAppend DllCall("GetCurrentProcessId", "UInt") "`n" FixtureWatch.Created "`n" FixtureWatch.ObserverPid,
        directory "\fixture.txt", "UTF-8"
    if mode = "hung"
        SetTimer BlockMainThread, -500
    Persistent
}
BlockMainThread() {
    EacHangWatch.Trace(99, 123, 456)
    DllCall "Sleep", "UInt", 60000 ; genuinely blocks the OS thread and timers
}
PowerShell() => '"' A_WinDir '\System32\WindowsPowerShell\v1.0\powershell.exe" -NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass'
StartFixture(mode) {
    global Directory, Owned, Observers
    fixtureDir := Directory "\" mode
    DirCreate fixtureDir
    if FileExist(fixtureDir "\fixture.txt")
        FileDelete fixtureDir "\fixture.txt"
    Run '"' A_AhkPath '" /ErrorStdOut "' A_ScriptFullPath '" --fixture "' fixtureDir '" ' mode, , "Hide", &pid
    Owned.Push(pid)
    WaitFor(() => FileExist(fixtureDir "\fixture.txt"), 5000, "fixture publishes observer identity")
    fields := StrSplit(FileRead(fixtureDir "\fixture.txt"), "`n")
    observer := Integer(Trim(fields[3]))
    Observers.Push(observer)
    return {Pid: pid, Created: Integer(Trim(fields[2])), Observer: observer, Dir: fixtureDir}
}
RunObserver(target, directory, created) {
    global Root
    name := "Local\EAC-Hang-" target.Pid "-" target.Created
    return RunWait(PowerShell() ' -File "' Root '\tools\hang_watch.ps1" -TargetPid ' target.Pid
        . ' -Creation ' created ' -MapName "' name '" -OutputDirectory "' directory '" -ThresholdMs 1000', , "Hide")
}
CloseFixture(target) {
    PostMessage 0x111, 65405, 0, , "ahk_pid " target.Pid
    ProcessWaitClose target.Pid, 3
    if ProcessExist(target.Pid)
        throw Error("Normal fixture exit timed out")
}
HasEvent(directory, event) {
    try return !!InStr(FileRead(directory "\watchdog.log"), event)
    return false
}
HasTargetEvent(target, event) => HasEvent(target.Dir, "target_pid=" target.Pid " creation_filetime=" target.Created " " event)
WaitFor(condition, timeout, description) {
    start := A_TickCount
    while !condition.Call() {
        if A_TickCount - start > timeout
            throw Error("Timeout: " description)
        Sleep 25
    }
}
CheckDump(path, expectedPid) {
    raw := FileRead(path, "RAW")
    Assert(raw.Size > 32 && raw.Size <= 33554432 && NumGet(raw, 0, "UInt") = 0x504D444D, "real minidump header and size are valid")
    count := NumGet(raw, 8, "UInt"), directory := NumGet(raw, 12, "UInt")
    threads := false, identity := false, modules := false
    loop count {
        offset := directory + (A_Index - 1) * 12
        kind := NumGet(raw, offset, "UInt"), rva := NumGet(raw, offset + 8, "UInt")
        if kind = 3 {
            n := NumGet(raw, rva, "UInt")
            threads := n > 0 && NumGet(raw, rva + 4 + 32, "UInt") > 0 && NumGet(raw, rva + 4 + 40, "UInt") > 0
        }
        if kind = 15
            identity := NumGet(raw, rva + 8, "UInt") = expectedPid
        if kind = 4
            modules := NumGet(raw, rva, "UInt") > 0
    }
    Assert(threads && modules, "dump contains native thread stack, context and loaded modules")
    Assert(identity, "minidump process id is the hung fixture")
}
Assert(condition, description) {
    global Checks
    Checks += 1
    if !condition
        throw Error(description)
}
Fail(err, *) {
    FileAppend "FAIL " err.Message " at " err.Line "`n" err.Stack, "**"
    ExitApp 1
}
Cleanup(*) {
    global Owned, Observers, Directory
    for pid in Owned
        if ProcessExist(pid)
            try ProcessClose pid
    for pid in Observers {
        if ProcessExist(pid)
            ProcessWaitClose pid, 4
        if ProcessExist(pid)
            try ProcessClose pid
    }
    if IsSet(Directory) && DirExist(Directory)
        try DirDelete Directory, true
}

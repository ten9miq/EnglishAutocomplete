#Requires AutoHotkey v2.0+
#SingleInstance Off
#Include ..\Lib\All.ahk

if A_Args.Length && A_Args[1] = "--child" {
    RunChild(A_Args[2])
    return
}
Checks := 0
Directory := A_ScriptDir "\results\runtime-" DllCall("GetCurrentProcessId", "UInt")
DirCreate Directory
OnError Fail
OnExit Cleanup
Journal := EacRuntimeLog(Directory)
App := FaultApplication(Journal)

; The real Refresh catch must retain the process and clear all key/state guards,
; even if GUI cleanup also throws. No OS input or user window is touched.
App.Refresh()
Assert(!App.Config.Enabled && !App.Visible && !App.Target, "fault disables input before failed cleanup")
Assert(!App.EnterLatched && !App.DeleteLatched && !App.Accepting, "fault releases candidate key latches")
Assert(!App.NavigationPending && !App.QueuedNavigation.Length && !App.QueuedAccept, "fault discards deferred actions")
Assert(App.Notified && App.Fault != "", "silent suspension is made visible")
App.OnChar(false, "SensitiveInput") ; disabled callbacks must not access input
App.Tick()
journalText := FileRead(Journal.Path)
Assert(InStr(journalText, "event=error source=refresh") && InStr(journalText, "file=runtime.ahk line="), "caught fault keeps code location")
Assert(!InStr(journalText, "SensitiveInput"), "error message, extra and stack are excluded")
Assert(InStr(journalText, "event=suspended"), "suspension is recorded with Debug off")
Assert(App.HandleError(Error("SensitiveInput"), "ExitApp") = 0, "critical failures retain interpreter exit behavior")

; A separate real AHK process proves OnError aborts only the failed timer and
; that a later timer and OnExit still execute without an error dialog.
childDirectory := Directory "\child"
code := RunWait('"' A_AhkPath '" /ErrorStdOut "' A_ScriptFullPath '" --child "' childDirectory '"', , "Hide")
Assert(code = 0, "unhandled timer child exits successfully")
childLog := FileRead(childDirectory "\runtime.log")
Assert(InStr(childLog, "source=callback mode=Exit"), "OnError journals real asynchronous exception")
Assert(InStr(childLog, "event=survived") && InStr(childLog, "event=exit reason=Exit code=0"), "process remains alive then records normal exit")
Assert(!InStr(childLog, "SensitiveInput"), "unhandled error also excludes private data")

Journal.Limit := 1
Journal.Write("rotate")
Assert(FileExist(Journal.Path ".1") && InStr(FileRead(Journal.Path), "event=rotate"), "journal rotates at size limit")
Journal.Write("rotate-again")
Assert(InStr(FileRead(Journal.Path ".1"), "event=rotate") && !InStr(FileRead(Journal.Path ".1"), "source=refresh"), "rotation retains only one prior file")
unwritable := EacRuntimeLog(Directory "\missing")
DirDelete Directory "\missing"
unwritable.Write("ignored")
Assert(!FileExist(unwritable.Path), "logging failure does not escape to runtime")
FileAppend "PASS runtime_checks=" Checks " AHK=" A_AhkVersion "`n", "*"
ExitApp 0

RunChild(directory) {
    journal := EacRuntimeLog(directory)
    app := FaultApplication(journal)
    OnExit ObjBindMethod(journal, "OnExit")
    OnError ObjBindMethod(app, "HandleError")
    journal.Write("start")
    SetTimer ThrowFromTimer, -10
    SetTimer Finish, -100
    Finish() {
        if app.Config.Enabled || !app.Notified
            ExitApp 2
        journal.Write("survived")
        ExitApp 0
    }
}
ThrowFromTimer() {
    throw Error("SensitiveInput", , "SensitiveInput")
}
class FaultApplication extends EacApplication {
    __New(journal) {
        this.Config := {Enabled: true, Debug: false}
        this.Diagnostics := journal
        this.RefreshCallback := (*) => 0
        this.Visible := true, this.Target := {Unsafe: true}
        this.EnterLatched := true, this.DeleteLatched := true, this.Accepting := false
        this.NavigationPending := true, this.QueuedNavigation := ["next"], this.QueuedAccept := true
        this.Tracker := EacInputTracker()
        this.Notified := false
    }
    Snapshot(&retryTarget := false) {
        throw Error("SensitiveInput", , "SensitiveInput")
    }
    Reset(*) {
        throw Error("SensitiveInput cleanup")
    }
    NotifyFault() => this.Notified := true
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
    global Directory
    if IsSet(Directory) && DirExist(Directory)
        try DirDelete Directory, true
}

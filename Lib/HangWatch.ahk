#Requires AutoHotkey v2.0+

; The heartbeat is shared memory, so a blocked main thread cannot block its
; observer. No input text or application title is placed in this mapping.
class EacHangWatch {
    static View := 0
    Status := "起動中"
    __New(root, journal, thresholdMs := 15000, outputDirectory := "") {
        this.Mapping := 0, this.Address := 0
        this.Journal := journal
        this.PulseCallback := ObjBindMethod(this, "Pulse")
        try {
            pid := DllCall("GetCurrentProcessId", "UInt")
            times := Buffer(32, 0)
            if !DllCall("GetProcessTimes", "Ptr", DllCall("GetCurrentProcess", "Ptr"),
                "Ptr", times, "Ptr", times.Ptr + 8, "Ptr", times.Ptr + 16, "Ptr", times.Ptr + 24)
                throw OSError()
            created := NumGet(times, 0, "Int64")
            this.Created := created
            name := "Local\EAC-Hang-" pid "-" created
            this.MappingName := name
            this.Mapping := DllCall("CreateFileMappingW", "Ptr", -1, "Ptr", 0, "UInt", 4,
                "UInt", 0, "UInt", 64, "Str", name, "Ptr")
            if !this.Mapping
                throw OSError()
            this.Address := DllCall("MapViewOfFile", "Ptr", this.Mapping, "UInt", 6,
                "UInt", 0, "UInt", 0, "UPtr", 64, "Ptr")
            if !this.Address
                throw OSError()
            NumPut "UInt", 0x45414332, "UInt", pid, "Int64", created, this.Address
            NumPut "UInt", DllCall("GetCurrentThreadId", "UInt"), this.Address, 48
            this.Pulse()
            EacHangWatch.View := this.Address
            destination := outputDirectory != "" ? outputDirectory : root "\user\diagnostics"
            shell := A_WinDir "\System32\WindowsPowerShell\v1.0\powershell.exe"
            command := '"' shell '" -NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "'
                . root '\tools\hang_watch.ps1" -TargetPid ' pid ' -Creation ' created
                . ' -MapName "' name '" -OutputDirectory "' destination '" -ThresholdMs ' thresholdMs
            Run command, root, "Hide", &observerPid
            this.ObserverPid := observerPid
            SetTimer this.PulseCallback, 1000
            OnExit ObjBindMethod(this, "Stop")
            journal.Write("watchdog-start", "observer_pid=" observerPid)
        } catch as err {
            this.Status := "起動失敗（user/diagnosticsを確認）"
            this.Stop()
            journal.Error(err, "watchdog-start")
        }
    }
    Pulse() {
        if this.Address {
            NumPut "Int64", DllCall("GetTickCount64", "Int64"), this.Address, 16
            if this.HasOwnProp("ObserverPid") {
                if !ProcessExist(this.ObserverPid) {
                    if !this.HasOwnProp("ObserverFailed") {
                        this.ObserverFailed := true
                        this.Journal.Write("watchdog-exited", "observer_pid=" this.ObserverPid)
                    }
                    this.Status := "監視停止（user/diagnosticsを確認）"
                } else if NumGet(this.Address, 52, "UInt") = 1
                    this.Status := "稼働中"
            }
        }
    }
    static Trace(category, stage := 0, detail := 0) {
        if this.View {
            NumPut "UInt", category, "UInt", stage, "UInt", detail, this.View, 28
            NumPut "Int64", DllCall("GetTickCount64", "Int64"), this.View, 40
        }
    }
    Stop(*) {
        SetTimer this.PulseCallback, 0
        EacHangWatch.View := 0
        if this.Address {
            NumPut "UInt", 1, this.Address, 24
            DllCall "UnmapViewOfFile", "Ptr", this.Address
            this.Address := 0
        }
        if this.Mapping {
            DllCall "CloseHandle", "Ptr", this.Mapping
            this.Mapping := 0
        }
    }
}

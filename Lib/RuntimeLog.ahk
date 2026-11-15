#Requires AutoHotkey v2.0+

; Lifecycle metadata only. Never write error Message/Extra/Stack, input text,
; window titles, document paths, or dictionary values to this journal.
class EacRuntimeLog {
    Limit := 131072
    __New(directory) {
        try DirCreate directory
        this.Path := directory "\runtime.log"
        this.Started := A_TickCount
    }
    Write(event, detail := "") {
        ; Diagnostics must never become another application failure.
        try {
            if FileExist(this.Path) && FileGetSize(this.Path) >= this.Limit {
                if FileExist(this.Path ".1")
                    FileDelete this.Path ".1"
                FileMove this.Path, this.Path ".1"
            }
            FileAppend(FormatTime(, "yyyy-MM-dd HH:mm:ss") " pid=" DllCall("GetCurrentProcessId", "UInt")
                . " uptime_ms=" (A_TickCount - this.Started) " event=" event
                . (detail != "" ? " " detail : "") "`n", this.Path, "UTF-8")
        }
    }
    Error(err, source, mode := "caught") {
        try {
            SplitPath err.File, &file
            ; Only source-code locations under this project are useful here.
            file := RegExReplace(file, "[^A-Za-z0-9_.-]", "_")
            kind := RegExReplace(Type(err), "[^A-Za-z0-9_]", "_")
            this.Write("error", "source=" source " mode=" mode " type=" kind
                . " file=" file " line=" Integer(err.Line))
        }
    }
    OnExit(reason, code) {
        this.Write("exit", "reason=" reason " code=" code)
    }
}

#Requires AutoHotkey v2.0+

class EacDpi {
    static DisplayRevision := 0
    static AppearanceRevision := 0

    static WatchChanges() {
        static watching := false
        if watching
            return
        watching := true
        callback := ObjBindMethod(this, "OnDisplayMessage")
        ; DPI, display, settings, installed fonts, system colors and theme.
        for message in [0x02E0, 0x007E, 0x001A, 0x001D, 0x0015, 0x031A]
            OnMessage message, callback
    }

    static OnDisplayMessage(parameter, _, message, *) {
        if message = 0x02E0 || message = 0x007E
            this.DisplayRevision += 1
        else if message != 0x001A || parameter != 0x002F { ; work area is checked directly
            this.AppearanceRevision += 1
            if message = 0x001A
                this.DisplayRevision += 1
        }
    }

    static Enter(context := -4) => DllCall("SetThreadDpiAwarenessContext", "Ptr", context, "Ptr")
    static Restore(previous) {
        if previous
            DllCall "SetThreadDpiAwarenessContext", "Ptr", previous, "Ptr"
    }
    static MonitorAt(x, y) {
        previous := this.Enter()
        try {
            area := this.MonitorAreaAt(x, y)
            area.Dpi := this.ProbeMonitorDpi(area)
            return area
        } finally {
            this.Restore(previous)
        }
    }

    ; Caller holds the PMv2 context so the coordinates are physical pixels.
    static MonitorAreaAt(x, y) {
        point := (x & 0xFFFFFFFF) | (y << 32)
        monitor := DllCall("MonitorFromPoint", "Int64", point, "UInt", 2, "Ptr")
        info := Buffer(40, 0)
        NumPut "UInt", 40, info
        if !monitor || !DllCall("GetMonitorInfoW", "Ptr", monitor, "Ptr", info)
            throw Error("Monitor work area unavailable")
        area := this.ReadRect(info, 20)
        area.Handle := monitor
        area.MonitorBounds := this.ReadRect(info, 4)
        return area
    }

    static ProbeMonitorDpi(area) {
        ; The fresh PMv2 window reads the target monitor's effective DPI even
        ; when the popup or input window is on a different monitor.
        probe := DllCall("CreateWindowExW", "UInt", 0, "Str", "Static", "Str", "",
            "UInt", 0x80000000, "Int", area.MonitorBounds.Left, "Int", area.MonitorBounds.Top,
            "Int", 1, "Int", 1, "Ptr", 0, "Ptr", 0, "Ptr", 0, "Ptr", 0, "Ptr")
        if !probe
            throw Error("Monitor DPI probe unavailable")
        try dpi := DllCall("GetDpiForWindow", "Ptr", probe, "UInt")
        finally DllCall "DestroyWindow", "Ptr", probe
        if !dpi
            throw Error("Monitor DPI unavailable")
        return dpi
    }

    static WindowBounds(hwnd) {
        previous := this.Enter()
        try {
            rect := Buffer(16)
            return DllCall("GetWindowRect", "Ptr", hwnd, "Ptr", rect) ? this.ReadRect(rect) : false
        } finally this.Restore(previous)
    }

    static ReadRect(rect, offset := 0) => {Left: NumGet(rect, offset, "Int"), Top: NumGet(rect, offset + 4, "Int"),
        Right: NumGet(rect, offset + 8, "Int"), Bottom: NumGet(rect, offset + 12, "Int")}

    static SameBounds(a, b) => a && b && a.Left = b.Left && a.Top = b.Top && a.Right = b.Right && a.Bottom = b.Bottom

    static CaretToPhysical(hwnd, x, y) {
        context := DllCall("GetWindowDpiAwarenessContext", "Ptr", hwnd, "Ptr")
        if !context
            return false
        previous := this.Enter(context)
        try {
            point := Buffer(8)
            NumPut "Int", x, "Int", y, point
            ; rcCaret is in the caret HWND's own logical client coordinates.
            if !DllCall("ClientToScreen", "Ptr", hwnd, "Ptr", point)
                || !DllCall("LogicalToPhysicalPointForPerMonitorDPI", "Ptr", hwnd, "Ptr", point)
                return false
            return {X: NumGet(point, 0, "Int"), Y: NumGet(point, 4, "Int")}
        } finally {
            this.Restore(previous)
        }
    }
}

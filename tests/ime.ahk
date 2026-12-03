#Requires AutoHotkey v2.0+
#SingleInstance Off
#Include ..\Lib\All.ahk

Checks := 0
OnError((e, *) => (FileAppend("FAIL " e.Message " at " e.Line "`n" e.Stack, "**"), ExitApp(1)))
context := {Focus: 1, Thread: 2, Key: "1:1"}
for reason in ["ENG", "IMEClosed"] {
    provider := TestIme([State(0, -1, reason)])
    Assert(provider.GetState(context).Allowed, reason " remains allowed")
    Assert(provider.Composition.Calls = 0, reason " does not invoke UIA")
}
for mode in [0, 16] {
    provider := TestIme([State(1, mode)])
    result := provider.GetState(context)
    Assert(result.Allowed && result.Reason = "IMEHalfwidthAlphanumeric", "open halfwidth mode " mode)
    Assert(provider.Composition.Calls = 1 && provider.Reads = 2, "composition + mode recheck")
    for proof in [{Known: false, Active: false}, {Known: true, Active: true}] {
        provider.Composition.Proof := proof
        Assert(!provider.GetState(context).Allowed, "unknown/active composition refused")
    }
}
for mode in [1, 3, 8, 9, 17, 19, 24, 25, 27, 32, 256, 0x1000, -1] {
    provider := TestIme([State(1, mode)])
    Assert(!provider.GetState(context).Allowed, "unsafe mode refused " mode)
    Assert(provider.Composition.Calls = 0, "unsafe mode does not invoke UIA")
}
for reason in ["UnknownLayout", "UnknownIME", "UnknownConversionMode"] {
    provider := TestIme([{Known: false, Reason: reason, Layout: 0}])
    Assert(!provider.GetState(context).Allowed, reason " refused")
}
for changed in [State(0), State(1, 16), {Known: false, Reason: "UnknownIME", Layout: 0},
    {Known: true, Reason: "ENG", Layout: 0x409, Open: 0, Mode: -1}] {
    provider := TestIme([State(1, 0), changed])
    Assert(!provider.GetState(context).Allowed, "mode/layout/read change during UIA refused")
}
provider := TestIme([State(1, 0)])
provider.Current := false
Assert(!provider.GetState(context).Allowed, "focus change during UIA refused")
closed := TestIme([State(0)]).GetState(context)
opened := TestIme([State(1, 0)]).GetState(context)
Assert(closed.Key != opened.Key, "open transition invalidates old candidate identity")
Assert(opened.Key != TestIme([State(1, 16)]).GetState(context).Key, "mode transition invalidates identity")
for mode in [0, 16, 9, 25] {
    provider := TestIme([State(1, mode)])
    provider.NativePriority := true
    result := provider.GetState(context)
    Assert(!result.Allowed && result.Reason = "NativeIMEPriority", "open IME always owns conversion keys " mode)
    Assert(provider.Composition.Calls = 0, "native-priority mode does not query composition")
}
provider := RetryIme([{Ok:true,Open:0}])
Assert(provider.GetState(context).Allowed && provider.Reads = 1 && !provider.TargetChecks, "successful IME query is not retried")
provider := RetryIme([{Ok:false,Error:1460},{Ok:true,Open:0}])
Assert(provider.GetState(context).Allowed && provider.Reads = 2 && provider.TargetChecks = 3, "single timeout retries a fresh query on the same target")
provider := RetryIme([{Ok:false,Error:1460},{Ok:true,Open:1}])
Assert(!provider.GetState(context).Allowed && provider.Reads = 2, "IME opened during retry retains native priority")
for errorCode in [0,5,1400] {
    provider := RetryIme([{Ok:false,Error:errorCode},{Ok:true,Open:0}])
    Assert(!provider.GetState(context).Allowed && provider.Reads = 1, "non-timeout IME failure is not retried " errorCode)
}
for changedAt in [1,2,3] {
    provider := RetryIme([{Ok:false,Error:1460},{Ok:true,Open:0}], changedAt)
    Assert(!provider.GetState(context).Allowed, "owner/focus/layout change at retry checkpoint " changedAt " rejected")
    Assert(provider.Reads = (changedAt = 3 ? 2 : 1), "no query on changed IME target " changedAt)
}
provider := RetryIme([{Ok:false,Error:1460},{Ok:false,Error:1460},{Ok:true,Open:0}])
Assert(!provider.GetState(context).Allowed && provider.Reads = 2, "two failed queries stop without cached state or third attempt")
TestInputRecovery()
FileAppend "PASS ime_checks=" Checks " AHK=" A_AhkVersion "`n", "*"
ExitApp 0

State(open, mode := -1, reason := "IMEOpen") =>
    {Known: true, Reason: reason, Layout: 0x411, Open: open, Mode: mode}

Assert(condition, description) {
    global Checks
    Checks += 1
    if !condition
        throw Error(description)
}

TestInputRecovery() {
    DetectHiddenWindows true ; use the test script's hidden window as a process identity
    fixture := Gui()
    try {
        editor := fixture.AddEdit()
        password := fixture.AddEdit("Password")
        readonly := fixture.AddEdit("ReadOnly")
        Assert(EacFieldGuard.FocusIdentity({Focus: editor.Hwnd}), "native editable field can be observed during composition")
        Assert(!EacFieldGuard.FocusIdentity({Focus: password.Hwnd}) && !EacFieldGuard.FocusIdentity({Focus: readonly.Hwnd}),
            "native password and read-only fields do not arm IME recovery")
    } finally fixture.Destroy()
    app := ImeRecoveryApp()
    app.Arm("confi")
    app.OnChar(0, "confi")
    app.Refresh()
    Assert(app.ImeRecovery && !app.Visible && app.Tracker.Word == "", "normal refresh clears composing text but retains key observation")
    app.OnKeyDown(0, 0x1D, 0x7B)
    app.PollImeRecovery()
    Assert(app.ImeRecovery && !app.Visible, "Muhenkan alone leaves open IME in control")
    app.Ime.Open := false
    Assert(!app.PollImeRecovery() && app.ImeRecovery.OffAt, "IME OFF can precede publication of the word")
    app.Before := "予定ConFi"
    Assert(app.PollImeRecovery() && app.Visible && app.Selected = 0 && app.Tracker.Word == "ConFi"
        && app.Items[1].Word == "ConFident" && !app.ImeRecovery, "committed ASCII word restores normal unselected candidates and casing")
    app.Before .= "d"
    app.OnChar(0, "d")
    app.Refresh()
    Assert(app.Visible && app.Tracker.Word == "ConFid", "the next typed letter extends the recovered prefix")

    for pair in [["3", "予定3"], ["20261129", "20261129"]] {
        app.Arm(pair[1])
        app.Before := pair[2], app.Ime.Open := false
        Assert(app.PollImeRecovery() && app.Visible && app.Items[1].DateToken == pair[1]
            && app.Tracker.Word == "", "numeric recovery still restores a typed date " pair[1])
    }
    for pair in [["こんふぃ", ""], ["confiこんふぃ", ""], ["ｃｏｎｆｉ", ""], ["config", ""],
        ["https://confi", ""], ["xconfi", ""], ["confi", "g"]] {
        app.Arm("confi")
        app.Before := pair[1], app.After := pair[2], app.Ime.Open := false
        Assert(!app.PollImeRecovery() && !app.Visible, "unobserved, non-ASCII or unsafe token is not recovered " pair[1] pair[2])
    }
    for failure in ["new focus", "new UIA element", "unknown IME", "read-only field", "expired", "Escape"] {
        app.Arm("confi")
        app.Before := "confi", app.Ime.Open := false
        switch failure {
            case "new focus": app.Context.Key := "other"
            case "new UIA element": app.Identity := "other"
            case "unknown IME": app.Ime.Known := false
            case "read-only field": app.Readable := false
            case "expired": app.ImeRecovery.Expires := A_TickCount - 1
            case "Escape": app.OnKeyDown(0, 0x1B, 0x01)
        }
        Assert(!app.PollImeRecovery() && !app.ImeRecovery && !app.Visible, "word recovery is cancelled by " failure)
    }
}

class ImeRecoveryApp extends EacApplication {
    __New() {
        this.Config := {Enabled: true, MinLength: 2, MaxCandidates: 9, InitialCandidates: 5, DebounceMs: 30,
            Policy: (*) => {Enabled: true, Learning: false}}
        this.Tracker := EacInputTracker()
        this.Gui := {Hide: (*) => 0, Show: (*) => 0}
        this.Ime := RecoveryIme()
        this.User := {DateFormatCounts: (*) => Map()}
        this.Engine := {Search: (engine, prefix) => [{Word: prefix (SubStr(prefix, -1) = "d" ? "ent" : "dent")}]}
        this.ImeRecoveryCallback := (*) => 0
        this.RefreshCallback := (*) => 0
    }
    Arm(keys) {
        this.Reset()
        this.Context := {Hwnd: A_ScriptHwnd, Focus: A_ScriptHwnd, Thread: 1, Key: "fixture"}
        this.Before := "", this.After := "", this.Identity := "fixture", this.Readable := true
        this.Ime.Open := true, this.Ime.Known := true
        for key in StrSplit(StrUpper(keys))
            this.OnKeyDown(0, Ord(key), 0)
        this.PollImeRecovery()
        Assert(this.ImeRecovery && this.ImeRecovery.Field && !this.Visible, "physical keys bind to the open IME field " keys)
    }
    Modifiers() => 0
    CurrentContext() => this.Context.Clone()
    ImeRecoveryFocus(context) => {Context: context, Provider: "UIA", Identity: this.Identity}
    Snapshot(&retryTarget := false) {
        if !this.Ime.Open && this.Readable {
            context := this.CurrentContext()
            field := this.ImeRecoveryFocus(context)
            field.Before := this.Before, field.After := this.After, field.Anchor := {Found: true}
            return {Context: context, Field: field, Policy: this.Config.Policy(""), Ime: this.Ime.GetState(context)}
        }
        this.SafetyReason := this.Ime.Open ? "NativeIMEPriority" : "UIAReadOnlyOrRange"
        return false
    }
    RuntimeFault(err, source, record := true) {
        throw err
    }
}

class RecoveryIme extends EacImeStateProvider {
    NativePriority := true
    Known := true
    Open := true
    ReadOpenState(context) => {Known: this.Known, Layout: 0x411, Open: this.Open,
        Reason: this.Known ? (this.Open ? "IMEOpen" : "IMEClosed") : "UnknownIME"}
}

class TestIme extends EacImeStateProvider {
    Reads := 0
    Current := true
    __New(states) {
        this.States := states
        this.Composition := TestComposition()
    }
    ReadState(context) {
        this.Reads += 1
        return this.States[Min(this.Reads, this.States.Length)]
    }
    IsCurrent(context) => this.Current
}

class TestComposition {
    Calls := 0
    Proof := {Known: true, Active: false}
    GetState(context) {
        this.Calls += 1
        return this.Proof
    }
}

class RetryIme extends EacImeStateProvider {
    Reads := 0
    TargetChecks := 0
    NativePriority := true
    __New(reads, changedAt := 0) {
        this.Results := reads, this.ChangedAt := changedAt
        this.Composition := TestComposition()
    }
    ReadState(context) {
        if !this.ReadOpenStatus(context, 9, 0x411, &open)
            return {Known:false,Reason:"UnknownIME",Layout:0x411}
        return State(open, 0, open ? "IMEOpen" : "IMEClosed")
    }
    SameImeTarget(context, ime, hkl) {
        this.TargetChecks += 1
        return this.TargetChecks != this.ChangedAt
    }
    Read(ime, command, &value) {
        this.Reads += 1
        result := this.Results[Min(this.Reads,this.Results.Length)]
        this.LastQueryError := result.Ok ? 0 : result.Error
        value := result.Ok ? result.Open : 0
        return result.Ok
    }
}

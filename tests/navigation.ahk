#Requires AutoHotkey v2.0+
#SingleInstance Off
#Include ..\Lib\All.ahk

; Headless state/shortcut regression: never registers hotkeys or types anywhere.
Checks := 0
OnError((e, *) => (FileAppend("FAIL " e.Message " at " e.Line "`n" e.Stack, "**"), ExitApp(1)))
app := NavigationApp()
bindings := Map()
for binding in app.BuildBindings()
    bindings[StrLower(binding.Key)] := binding
Assert(!bindings.Has("^!tab"), "Ctrl Alt Tab is not registered")
Assert(!bindings.Has("space") && !bindings.Has("+space"), "Space and Shift Space are never candidate aliases")
for key in ["tab", "+tab", "up", "down", "enter", "^!9", "3", "numpad3"]
    Assert(bindings.Has(key), "expected candidate key " key)
Assert(!app.CanIntercept(bindings["enter"]), "preview alone never intercepts Enter")
Assert(!app.CanIntercept(bindings["up"]) && !app.CanIntercept(bindings["down"]), "preview leaves arrows to the editor")
Assert(app.Selected = 0 && !app.Navigating, "prediction starts without any selected row")
Assert(app.CandidateCount() = 5, "preview contains five candidates")
Assert(!app.CanIntercept(bindings["3"]), "preview never intercepts ordinary digits")
app.Target.Policy.Enter := true
Assert(!app.CanIntercept(bindings["enter"]), "legacy Enter setting cannot auto-select a preview row")
app.Target.Policy.Enter := false
app.OnChar(0, " ")
Assert(!app.Visible && !app.Navigating && app.Tracker.Word == "", "literal Space finishes the word and ends preview")
Assert(app.Pending.Length = 1 && app.Pending[1].Word == "confi", "Space is observed as a real word boundary")
app.Ready()
app.Action(bindings["tab"])
Assert(app.Navigating && app.Selected = 1 && !app.Committed, "first Tab selects the first candidate")
Assert(app.CanIntercept(bindings["3"]) && app.CanIntercept(bindings["numpad3"]), "Tab enables plain and keypad numbers")
Assert(!app.CanIntercept(bindings["6"]), "hidden sixth number passes through")
app.OnChar(0, "3")
Assert(app.Tracker.Word == "confi" && app.Pending.Length = 0, "candidate number notification never enters the prefix or learning")
app.OnChar(0, "`t")
app.OnChar(0, "`r")
Assert(app.Navigating && app.Tracker.Word == "confi", "Tab Enter notifications preserve conversion state")
app.Action(bindings["tab"])
Assert(app.Selected = 2, "second Tab selects the second candidate")
app.Action(bindings["tab"]), app.Action(bindings["tab"])
Assert(app.Selected = 4 && app.CandidateCount() = 5, "fourth selection still shows five")
app.Action(bindings["tab"])
Assert(app.Selected = 5 && app.CandidateCount() = 9, "fifth selection immediately expands to nine")
app.Action(bindings["+tab"])
Assert(app.Selected = 4 && app.CandidateCount() = 9, "expanded list remains expanded for the current token")
app.Action(bindings["9"])
Assert(app.Committed = 9, "expanded ninth candidate accepts a plain digit")
app.Ready()
app.Action(bindings["tab"]), app.Action(bindings["tab"])
app.Action(bindings["+tab"])
Assert(app.Selected = 1, "Shift Tab selects previous")
app.Selected := 1
app.Action(bindings["up"])
Assert(app.Selected = 9, "Up wraps to ninth candidate")
app.Action(bindings["down"])
Assert(app.Selected = 1, "Down wraps to first")
Assert(app.CanIntercept(bindings["enter"]), "conversion mode permits Enter")
app.Action(bindings["enter"])
Assert(app.Committed = 1 && !app.Navigating && !app.Visible, "Enter commits selected candidate and ends mode")
Assert(app.Selected = 0, "commit returns to unselected state")
Assert(app.CanIntercept(bindings["enter"]), "held confirm Enter stays captured after popup closes")
app.Action(bindings["enter"])
Assert(app.Committed = 1, "repeat Enter never confirms twice")
app.ReleaseEnter()
for key, binding in bindings
    Assert(!app.CanIntercept(binding), "no visible candidate passes every key through")
app.Ready()
Assert(app.CandidateCount() = 5, "a new prefix starts collapsed again")
app.Action(bindings["^!9"])
Assert(app.Committed = 9, "ninth direct candidate can be accepted")
app.Ready()
app.Action(bindings["tab"])
app.Action(bindings["esc"])
Assert(!app.Navigating && !app.Visible && !app.Committed, "Esc cancels conversion without commit")
Assert(!app.TabSelected && !app.CanIntercept(bindings["down"]), "Esc ends ownership of the arrows")
app.Ready()
app.Allowed := false
for key in ["tab", "down", "enter"]
    Assert(!app.CanIntercept(bindings[key]), "unsafe or native IME snapshot passes keys through")
app.Allowed := true
app.Ready()
app.Target.Policy.ImeStyleKeys := false
for key in ["tab", "up", "enter", "3", "numpad3"]
    Assert(!app.CanIntercept(bindings[key]), "per-app style opt out passes native keys through")
Assert(app.CanIntercept(bindings["^!space"]), "explicit accept shortcut remains available")
app.Ready()
app.Action(bindings["^!space"])
Assert(app.Committed = 1, "explicit accept can deliberately confirm first preview candidate")
app.Ready()
app.Action(bindings["tab"])
app.OnChar(0, " ")
Assert(!app.Navigating && !app.Visible && app.Tracker.Word == "" && !app.Committed,
    "literal Space during navigation ends conversion without accepting a candidate")
app.Ready()
app.Target.Policy.Keys := false
Assert(!app.CanIntercept(bindings["down"]), "disabled app never captures navigation")
app.Ready(), app.Navigating := true, app.Selected := 1, app.Allowed := false
Assert(app.CanIntercept(bindings["enter"]), "conversion Enter is swallowed if validation temporarily fails")
app.Action(bindings["enter"])
Assert(!app.Committed && !app.Navigating, "failed conversion cancels instead of submitting")
app.Ready(), app.Navigating := true, app.Selected := 1, app.Ime.Allowed := false
Assert(!app.CanIntercept(bindings["enter"]), "open native IME still owns Enter")
app.Ready()
app.Action(bindings["tab"])
Assert(app.CanIntercept(bindings["enter"]), "confirm is armed before simulated early release")
app.ReleaseEnter()
app.Action(bindings["enter"])
Assert(app.Committed = 1 && !app.EnterLatched, "key-up before handler cannot leave a stuck latch")
Assert(!app.CanIntercept(bindings["enter"]), "a separate Enter after release passes through")
app.Ready(), app.Accepting := true, app.AcceptScopeKey := "test", app.Ime.Allowed := false
Assert(!app.CanIntercept(bindings["enter"]), "new native-IME Enter is not stolen during another commit")
app.Ready()
Assert(bindings.Has("^delete") && !bindings.Has("delete"), "only Ctrl Delete is registered for forgetting")
Assert(!app.CanIntercept(bindings["^delete"]), "unselected Ctrl Delete passes through")
app.Navigating := true, app.Selected := 1
Assert(!app.CanIntercept(bindings["^delete"]), "base-only selected Ctrl Delete passes through")
app.Items[1] := {Norm: "learned", Learned: true}
Assert(app.CanIntercept(bindings["^delete"]), "selected learned Ctrl Delete can arm one removal")
app.Action(bindings["^delete"])
Assert(app.Forgot = 1 && app.DeleteLatched && !app.Selected, "forget action removes once and clears selection")
Assert(app.CanIntercept(bindings["^delete"]), "held Ctrl Delete repeats stay captured")
app.Action(bindings["^delete"])
Assert(app.Forgot = 1, "held Ctrl Delete repeat never removes next candidate")
app.ReleaseDelete()
Assert(!app.CanIntercept(bindings["^delete"]), "released Ctrl Delete returns to native behavior")
app.Ready(), app.Items[1] := {Norm: "learned", Learned: true}, app.Selected := 1, app.Navigating := true
app.Ime.Allowed := false
Assert(!app.CanIntercept(bindings["^delete"]), "IME ON prevents new Ctrl Delete interception")
app.Ime.Allowed := true, app.Allowed := false
Assert(!app.CanIntercept(bindings["^delete"]), "unsafe field prevents new Ctrl Delete interception")
app.Ready(), app.Items[1] := {Norm: "learned", Learned: true}, app.Selected := 1, app.Navigating := true
Assert(app.CanIntercept(bindings["^delete"]), "short delete press is armed")
app.ReleaseDelete()
app.Action(bindings["^delete"])
Assert(!app.DeleteLatched && app.Forgot = 2, "early Delete key-up cannot leave repeat latch stuck")
app.Ready(), app.Items[1] := {Norm: "first", Learned: true}, app.Selected := 1, app.Navigating := true
Assert(app.CanIntercept(bindings["^delete"]), "delete captures original selected row")
app.Items[1] := {Norm: "replacement", Learned: true}
app.Action(bindings["^delete"])
Assert(app.Forgot = 2, "row replacement between condition and action never deletes replacement")
app.ReleaseDelete()
dateApp := DateNavigationApp()
dateTab := false, dateDown := false
for binding in dateApp.BuildBindings() {
    if binding.Key = "Tab"
        dateTab := binding
    if binding.Key = "Down"
        dateDown := binding
}
dateApp.ReadyDate()
Assert(dateTab.Condition.Call("$Tab") && !dateApp.FullChecks && !dateApp.FocusChecks,
    "typed date Tab accepts without reading text or position in HotIf")
dateApp.ReleaseTab()
dateApp.Action(dateTab, "$Tab")
Assert(dateApp.Selected = 1 && dateApp.FullChecks = 1 && !dateApp.TabLatched, "typed date validates once after an early key-up")
dateApp.Action(dateTab, "$Tab")
Assert(dateApp.Selected = 1 && dateApp.FullChecks = 1, "one accepted Tab cannot select twice")

dateApp.ReadyDate()
Assert(!dateDown.Condition.Call("$Down"), "typed date preview leaves Down to the editor")
dateApp.Action(dateTab)
dateApp.FullChecks := 0
Assert(dateDown.Condition.Call("$Down") && dateApp.FullChecks = 1, "date arrow HotIf performs one full check")
dateApp.Action(dateDown, "$Down")
Assert(dateApp.Selected = 2 && dateApp.FullChecks = 1 && dateApp.FocusChecks = 1,
    "the same date arrow does not repeat the full check")
dateApp.Action(dateDown, "$Down")
Assert(dateApp.Selected = 1 && dateApp.FullChecks = 2 && dateApp.FocusChecks = 1,
    "an arrow proof is used only once")
for change in ["direct", "key", "modifier", "expiry", "release", "generation", "field", "items", "row", "focus", "ime", "during focus", "nested action"] {
    dateApp.ReadyDate()
    dateApp.Action(dateTab)
    dateApp.FullChecks := 0
    Assert(dateDown.Condition.Call("$Down"), "date arrow preflight succeeds before " change)
    hotkeyName := "$Down"
    switch change {
        case "direct": hotkeyName := ""
        case "key": hotkeyName := "$Up"
        case "modifier": dateApp.ModifierState := 4
        case "expiry": dateApp.DateNavigationProof.At -= 51
        case "release": dateApp.OnKeyUp(0, dateDown.Vk, 0)
        case "generation": dateApp.Tracker.Generation += 1
        case "field": dateApp.Target.Field := dateApp.Target.Field.Clone()
        case "items": dateApp.Items := dateApp.Items.Clone()
        case "row": dateApp.Selected := 2
        case "focus": dateApp.FocusKey := "elsewhere"
        case "ime": dateApp.Ime.Allowed := false
        case "during focus": dateApp.DuringFocus := (*) => dateApp.Items := dateApp.Items.Clone()
        case "nested action": dateApp.DuringFocus := (*) => dateApp.Action(dateDown, "$Down")
    }
    dateApp.Action(dateDown, hotkeyName)
    Assert(dateApp.FullChecks = (change = "nested action" ? 3 : 2) && !dateApp.DateNavigationProof,
        "unsafe or unavailable arrow proof takes the full path after " change)
    if change = "focus" || change = "ime"
        Assert(dateApp.Selected = 1, "lost focus or IME does not move the selection")
}
dateApp.ReadyDate(), dateApp.Action(dateTab)
dateApp.FullChecks := 0
dateApp.DuringFull := (*) => dateApp.OnKeyUp(0, dateDown.Vk, 0)
Assert(dateDown.Condition.Call("$Down") && !dateApp.DateNavigationProof, "invalidation during HotIf never publishes an arrow proof")
dateApp.Action(dateDown, "$Down")
Assert(dateApp.FullChecks = 2, "an arrow condition interrupted before publication uses the normal action check")

tabApp := TabNavigationApp()
tabBindings := Map()
for binding in tabApp.BuildBindings()
    tabBindings[StrLower(binding.Key)] := binding
tab := tabBindings["tab"], back := tabBindings["+tab"]
for provider in ["Native", "Sakura182", "UIA", "UIA ComboBox"] {
    for binding in [tab, back] {
        tabApp.ReadyProvider(provider)
        name := "$" binding.Key
        Assert(binding.Condition.Call(name) && !tabApp.FullChecks && !tabApp.FocusChecks && tabApp.TabNavigationProof,
            "Tab needs no editor query in HotIf for " provider " " binding.Key)
        tabApp.Action(binding, name)
        Assert(tabApp.TabSelected && tabApp.Selected = (binding = tab ? 1 : tabApp.Items.Length)
            && tabApp.FullChecks + tabApp.FocusChecks = 1 && tabApp.TabLatched,
            "first Tab makes one validation before selecting in " provider " " binding.Key)
        Assert(binding.Condition.Call(name) && tabApp.FullChecks + tabApp.FocusChecks = 1,
            "repeat Tab also avoids editor queries in HotIf")
        tabApp.Action(binding, name)
        Assert(tabApp.Selected = (binding = tab ? 2 : tabApp.Items.Length - 1)
            && tabApp.FullChecks + tabApp.FocusChecks = 2, "repeat moves to the next row after revalidation")
        tabApp.ReleaseTab()
    }
}
for change in ["same-window editor", "focus", "IME", "IME during action", "replaced items", "items replaced during action", "expired action"] {
    tabApp.ReadyProvider("UIA")
    Assert(tab.Condition.Call("$Tab"), "Tab is accepted before " change)
    switch change {
        case "same-window editor": tabApp.FocusAllowed := false
        case "focus": tabApp.FocusKey := "elsewhere"
        case "IME": tabApp.Ime.Allowed := false
        case "IME during action": tabApp.DuringFocus := (*) => tabApp.Ime.Allowed := false
        case "replaced items": tabApp.Items := tabApp.Items.Clone()
        case "items replaced during action": tabApp.DuringFocus := (*) => tabApp.Items := tabApp.Items.Clone()
        case "expired action": tabApp.TabNavigationProof.At -= 51
    }
    tabApp.Action(tab, "$Tab")
    Assert(!tabApp.Visible && !tabApp.Selected && !tabApp.Committed && !tabApp.TabNavigationProof,
        "accepted Tab cancels the old popup after " change)
    Assert(tab.Condition.Call("$Tab") && !tabApp.TabNavigationProof, "repeat from the same press stays suppressed after cancel")
    tabApp.ReleaseTab()
    Assert(!tab.Condition.Call("$Tab"), "new Tab passes normally after release")
}
for change in ["no candidates", "no recent check", "changing focus", "IME", "disabled keys", "new input"] {
    tabApp.ReadyProvider("Native")
    switch change {
        case "no candidates": tabApp.Hide(), tabApp.Items := []
        case "no recent check": tabApp.Target.TabVerifiedAt -= 651
        case "changing focus": tabApp.FocusKey := "elsewhere"
        case "IME": tabApp.Ime.Allowed := false
        case "disabled keys": tabApp.Target.Policy.Keys := false
        case "new input": tabApp.Tracker.Feed("d", "test")
    }
    Assert(!tab.Condition.Call("$Tab") && !back.Condition.Call("$+Tab") && !tabApp.TabNavigationProof && !tabApp.FullChecks,
        "new Tab and Shift Tab pass through after " change)
}
tabApp.ReadyProvider("Native")
Assert(tab.Condition.Call("$Tab"), "Native Tab is accepted before an external edit")
tabApp.Allowed := false
tabApp.Action(tab, "$Tab")
Assert(!tabApp.Visible && !tabApp.Selected && tabApp.FullChecks = 1, "Native field is revalidated outside HotIf")
tabApp.ReadyProvider("UIA")
Assert(tab.Condition.Call("$Tab"), "old candidate receives a Tab before typing")
tabApp.OnChar(0, "d")
tabApp.ShowNewCandidate()
tabApp.Action(tab, "$Tab")
Assert(tabApp.Visible && !tabApp.Selected && !tabApp.FocusChecks, "old Tab cannot select a newly typed candidate")

for provider in ["Native", "Sakura182", "UIA", "UIA ComboBox"] {
    for numberKey in ["3", "numpad3"] {
        numberBinding := tabBindings[numberKey], name := "$" numberBinding.Key
        tabApp.ReadyProvider(provider)
        Assert(!numberBinding.Condition.Call(name), "unselected number stays literal in " provider)
        Assert(tab.Condition.Call("$Tab"), "Tab is accepted before a fast digit in " provider)
        Assert(!tabBindings["6"].Condition.Call("$6"), "hidden number still stays literal before Tab finishes")
        tabApp.OnKeyDown(0, numberBinding.Vk, 0), tabApp.OnChar(0, "3")
        Assert(numberBinding.Condition.Call(name) && tabApp.TabNavigationProof && !(tabApp.FullChecks + tabApp.FocusChecks),
            "fast digit preserves Tab and needs no editor query in " provider " " numberKey)
        tabApp.Action(numberBinding, name)
        Assert(tabApp.QueuedNumber && !tabApp.Committed && tabApp.Tracker.Word == "confi", "fast digit waits for validated selection")
        tabApp.Action(tab, "$Tab")
        Assert(tabApp.Committed = 3 && !tabApp.QueuedNumber, "fast digit confirms the requested row in " provider " " numberKey)
        Assert(numberBinding.Condition.Call(name) && !tabApp.NumberProof, "repeat of confirmed digit never enters the editor")
        tabApp.Action(numberBinding, name)
        Assert(!tabBindings["2"].Condition.Call("$2"), "a different number is still ordinary input")
        tabApp.ReleaseNumber(numberBinding.Vk)
        Assert(!numberBinding.Condition.Call(name), "fresh digit passes through once the confirmed press is released")
    }
}

for revalidationSucceeds in [true, false] {
    tabApp.ReadyProvider("UIA")
    numberBinding := tabBindings["3"]
    Assert(tab.Condition.Call("$Tab"), "Tab is accepted before the live editor check")
    tabApp.DuringFocus := (*) => PressNumber(tabApp, numberBinding)
    tabApp.FocusAllowed := revalidationSucceeds
    tabApp.Action(tab, "$Tab")
    Assert(tabApp.Committed = (revalidationSucceeds ? 3 : 0) && !tabApp.QueuedNumber,
        "number arriving during the editor check is consumed according to validation")
}
tabApp.ReadyProvider("Native"), tabApp.Action(tab)
numberBinding := tabBindings["3"]
Assert(numberBinding.Condition.Call("$3"), "number is captured before keyboard release")
tabApp.ReleaseNumber(numberBinding.Vk)
tabApp.Action(numberBinding, "$3")
Assert(tabApp.Committed = 3 && !tabApp.NumberLatchedVk, "early key-up does not leave the digit latched")
tabApp.ReadyProvider("UIA"), tabApp.Action(tab)
Assert(numberBinding.Condition.Call("$3"), "shown number admitted before a focus change")
tabApp.FocusKey := "other"
tabApp.Action(numberBinding, "$3")
Assert(!tabApp.Committed, "captured number cannot confirm into another window")

FileAppend "PASS navigation_checks=" Checks " AHK=" A_AhkVersion "`n", "*"
ExitApp 0

PressNumber(app, numberBinding) {
    Assert(numberBinding.Condition.Call("$" numberBinding.Key), "in-range digit is accepted during live revalidation")
    app.Action(numberBinding, "$" numberBinding.Key)
}

Assert(condition, description) {
    global Checks
    Checks += 1
    if !condition
        throw Error(description)
}

class NavigationApp extends EacApplication {
    Allowed := true
    Committed := 0
    Forgot := 0
    __New() {
        this.Config := {Enabled: true, AcceptKey: "^!Space", NextKey: "Tab", PreviousKey: "^!Up",
            CancelKey: "Esc", DirectModifier: "^!", DebounceMs: 30, InitialCandidates: 5}
        this.RefreshCallback := ObjBindMethod(this, "Refresh")
        this.Gui := NavigationGui()
        this.Ready()
        this.Ime := NavigationIme()
    }
    Ready() {
        this.ClearSelection()
        this.NavigationPending := false, this.QueuedNavigation := [], this.QueuedAccept := false
        this.Gui.Visible := true
        this.Allowed := true
        this.Visible := true, this.Navigating := false, this.Selected := 0, this.Committed := 0
        this.Expanded := false
        this.ReleaseEnter()
        this.ReleaseTab()
        this.NumberProof := false, this.NumberLatchedVk := 0
        this.EnterActionArmed := false, this.Accepting := false
        if this.HasOwnProp("Ime")
            this.Ime.Allowed := true
        this.Tracker := EacInputTracker()
        this.Tracker.Feed("confi", "test")
        this.LearningTracker.Reset(), this.LearningTracker.Feed("confi", "test")
        this.ShownGeneration := this.Tracker.Generation
        this.Pending := []
        this.Items := [1,2,3,4,5,6,7,8,9]
        this.Target := {Context: {Key: "test"}, Ime: {Key: "test"}, Field: {Before: "confi", After: "", Position: 5},
            TabVerifiedAt: A_TickCount,
            Policy: {Enabled: true, Keys: true, Tab: false, Enter: false, ImeStyleKeys: true}}
    }
    Snapshot() => this.Allowed && this.Ime.Allowed ? this.Target : false
    CurrentContext() => this.Target.Context
    Refresh() {
        if !this.Allowed
            this.Reset()
    }
    Reset(*) {
        this.NavigationPending := false, this.QueuedNavigation := [], this.QueuedAccept := false
        this.Visible := false, this.Navigating := false, this.Selected := 0, this.Committed := 0
        this.ClearSelection()
    }
    Commit() {
        if !this.Allowed {
            this.Reset()
            return false
        }
        this.Committed := this.Selected
        this.Visible := false, this.Navigating := false, this.Selected := 0
        this.ClearSelection()
        return true
    }
    Modifiers() => 0
    DeleteLearned(item) {
        if !this.SelectedLearned() || this.Items[this.Selected] != item
            return false
        this.Forgot += 1
        this.ClearSelection()
        this.Visible := false
        return true
    }
}

class NavigationGui {
    Visible := true
    Show(*) => this.Visible := true
    Hide() => this.Visible := false
}

class NavigationIme {
    Allowed := true
    GetState(context) => {Allowed: this.Allowed, Key: "test", Reason: this.Allowed ? "IMEClosed" : "NativeIMEPriority"}
}

class DateNavigationApp extends NavigationApp {
    ReadyDate() {
        this.Ready(), this.DateNavigationProof := false
        this.Tracker.Reset(), this.Tracker.Feed("/3", "test"), this.ShownGeneration := this.Tracker.Generation
        this.Items := [{DateToken: "/3", TypedDate: true}, {DateToken: "/3", TypedDate: true}]
        this.Target.Field := {Identity: "editor", Provider: "UIA"}
        this.FullChecks := 0, this.FocusChecks := 0, this.ModifierState := 0, this.FocusKey := "test"
        this.DuringFull := false, this.DuringFocus := false
    }
    CurrentContext() => {Key: this.FocusKey}
    Modifiers() => this.ModifierState
    CanIntercept(binding, *) {
        this.FullChecks += 1
        callback := this.DuringFull, this.DuringFull := false
        if callback
            callback()
        return this.FocusKey = this.Target.Context.Key && this.Ime.Allowed && this.BindingPermitted(binding)
    }
    FocusedTarget(field, context) {
        this.FocusChecks += 1
        callback := this.DuringFocus, this.DuringFocus := false
        if callback
            callback()
        return true
    }
    RenderSelection() {
    }
}

class TabNavigationApp extends NavigationApp {
    ReadyProvider(provider) {
        this.Ready()
        this.FocusKey := "test", this.FocusAllowed := true, this.DuringFocus := false
        this.FocusChecks := 0, this.FullChecks := 0
        if SubStr(provider, 1, 3) = "UIA"
            this.Target.Field := {Identity: "editor", Provider: "UIA", Anchor: {Method: provider = "UIA" ? "UIACaret" : "UIAField"},
                VirtualFocusCandidate: provider != "UIA", FocusVerifiedAt: A_TickCount}
        else
            this.Target.Field.Provider := provider
    }
    ShowNewCandidate() {
        this.Items := this.Items.Clone()
        this.Visible := true, this.NavigationPending := false
        this.ShownGeneration := this.Tracker.Generation
    }
    Snapshot() {
        this.FullChecks += 1
        return super.Snapshot()
    }
    Commit() {
        if this.FocusKey != this.Target.Context.Key || !this.FocusAllowed || !this.Ime.Allowed {
            this.Reset()
            return false
        }
        return super.Commit()
    }
    CurrentContext() => {Key: this.FocusKey}
    FocusedTarget(field, context) {
        this.FocusChecks += 1
        if this.DuringFocus
            this.DuringFocus.Call()
        if this.FocusAllowed
            field.FocusVerifiedAt := A_TickCount
        return this.FocusAllowed
    }
}

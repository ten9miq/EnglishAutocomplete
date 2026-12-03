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
for pair in [[dateTab, "$Tab"], [dateDown, "$Down"]] {
    dateApp.ReadyDate()
    if pair[1] = dateDown {
        Assert(!dateDown.Condition.Call("$Down"), "typed date preview leaves Down to the editor")
        dateApp.Action(dateTab)
        dateApp.FullChecks := 0
    }
    next := Mod(dateApp.Selected, dateApp.Items.Length) + 1
    Assert(pair[1].Condition.Call(pair[2]) && dateApp.FullChecks = 1, "date HotIf performs one full check")
    dateApp.Action(pair[1], pair[2])
    Assert(dateApp.Selected = next && dateApp.FullChecks = 1 && dateApp.FocusChecks = 1,
        "the same date navigation key does not repeat the full check")
    dateApp.Action(pair[1], pair[2])
    Assert(dateApp.Selected = Mod(next, dateApp.Items.Length) + 1 && dateApp.FullChecks = 2 && dateApp.FocusChecks = 1,
        "a navigation proof is used only once")
}
for change in ["direct", "key", "modifier", "expiry", "release", "generation", "field", "items", "row", "focus", "ime", "during focus", "nested action"] {
    dateApp.ReadyDate()
    Assert(dateTab.Condition.Call("$Tab"), "date preflight succeeds before " change)
    hotkeyName := "$Tab"
    switch change {
        case "direct": hotkeyName := ""
        case "key": hotkeyName := "$Down"
        case "modifier": dateApp.ModifierState := 4
        case "expiry": dateApp.DateNavigationProof.At -= 51
        case "release": dateApp.OnKeyUp(0, dateTab.Vk, 0)
        case "generation": dateApp.Tracker.Generation += 1
        case "field": dateApp.Target.Field := dateApp.Target.Field.Clone()
        case "items": dateApp.Items := dateApp.Items.Clone()
        case "row": dateApp.Selected := 1
        case "focus": dateApp.FocusKey := "elsewhere"
        case "ime": dateApp.Ime.Allowed := false
        case "during focus": dateApp.DuringFocus := (*) => dateApp.Items := dateApp.Items.Clone()
        case "nested action": dateApp.DuringFocus := (*) => dateApp.Action(dateTab, "$Tab")
    }
    dateApp.Action(dateTab, hotkeyName)
    Assert(dateApp.FullChecks = (change = "nested action" ? 3 : 2) && !dateApp.DateNavigationProof,
        "unsafe or unavailable shared proof takes the full path after " change)
    if change = "focus" || change = "ime"
        Assert(!dateApp.Selected, "lost focus or IME leaves no selected row")
}
dateApp.ReadyDate(), dateApp.DuringFull := (*) => dateApp.OnKeyUp(0, dateTab.Vk, 0)
Assert(dateTab.Condition.Call("$Tab") && !dateApp.DateNavigationProof, "invalidation during HotIf never publishes a proof")
dateApp.Action(dateTab, "$Tab")
Assert(dateApp.FullChecks = 2, "a condition interrupted before publication uses the normal action check")

uiaApp := SelectedTabApp()
uiaBindings := Map()
for binding in uiaApp.BuildBindings()
    uiaBindings[StrLower(binding.Key)] := binding
uiaTab := uiaBindings["tab"], uiaBack := uiaBindings["+tab"]
uiaApp.ReadyUia()
Assert(uiaTab.Condition.Call("$Tab") && uiaApp.FocusChecks = 1 && !uiaApp.SelectedTabProof,
    "first Tab needs a live UIA check")
uiaApp.Action(uiaTab, "$Tab")
Assert(uiaApp.TabSelected && uiaApp.Selected = 1 && uiaApp.FocusChecks = 2, "first Tab actually starts selection")
Assert(uiaTab.Condition.Call("$Tab") && uiaApp.FocusChecks = 2, "second Tab uses recent UIA evidence in HotIf")
uiaApp.OnKeyUp(0, 9, 0)
uiaApp.Action(uiaTab, "$Tab")
Assert(uiaApp.Selected = 2 && !uiaApp.SelectedTabProof && uiaApp.FocusChecks = 3,
    "second Tab validates current UIA only once and survives key release before action")
uiaApp.Target.Field.FocusVerifiedAt -= 651
Assert(uiaBack.Condition.Call("$+Tab") && uiaApp.FocusChecks = 4, "expired UIA evidence uses a live check in HotIf")
uiaApp.Action(uiaBack, "$+Tab")
Assert(uiaApp.Selected = 1 && uiaApp.FocusChecks = 5, "live fallback still navigates after selection has aged")

for change in ["element in the same window", "focus", "IME", "IME during action", "replaced items", "items replaced during action", "expired action"] {
    uiaApp.ReadyUia()
    uiaApp.Action(uiaTab)
    Assert(uiaTab.Condition.Call("$Tab"), "selected Tab is accepted before " change)
    switch change {
        case "element in the same window": uiaApp.FocusAllowed := false
        case "focus": uiaApp.FocusKey := "elsewhere"
        case "IME": uiaApp.Ime.Allowed := false
        case "IME during action": uiaApp.DuringFocus := (*) => uiaApp.Ime.Allowed := false
        case "replaced items": uiaApp.Items := uiaApp.Items.Clone()
        case "items replaced during action": uiaApp.DuringFocus := (*) => uiaApp.Items := uiaApp.Items.Clone()
        case "expired action": uiaApp.SelectedTabProof.At -= 51
    }
    uiaApp.Action(uiaTab, "$Tab")
    Assert(!uiaApp.Visible && !uiaApp.TabSelected && !uiaApp.Selected && !uiaApp.SelectedTabProof,
        "accepted Tab clears a lost selection after " change)
}
uiaApp.ReadyUia(), uiaApp.Action(uiaBack)
Assert(uiaApp.Selected = uiaApp.Items.Length && uiaApp.TabSelected && uiaApp.CanIntercept(uiaBindings["up"]),
    "first Shift Tab selects the last row and enables arrows")
uiaApp.OnChar(0, "d")
Assert(!uiaApp.TabSelected && !uiaApp.CanIntercept(uiaBindings["up"]), "new text ends arrow ownership")
uiaApp.ReadyUia(), uiaApp.Target.Field.VirtualFocusCandidate := true
uiaApp.Action(uiaTab)
uiaApp.FocusChecks := 0
Assert(uiaTab.Condition.Call("$Tab") && uiaApp.FocusChecks = 1 && !uiaApp.SelectedTabProof,
    "virtual UIA keeps its existing synchronous focus check")

FileAppend "PASS navigation_checks=" Checks " AHK=" A_AhkVersion "`n", "*"
ExitApp 0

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

class SelectedTabApp extends NavigationApp {
    ReadyUia() {
        this.Ready()
        this.FocusKey := "test", this.FocusAllowed := true, this.FocusChecks := 0, this.DuringFocus := false
        this.Target.Field := {Identity: "editor", Provider: "UIA", Anchor: false,
            VirtualFocusCandidate: false, FocusVerifiedAt: A_TickCount}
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

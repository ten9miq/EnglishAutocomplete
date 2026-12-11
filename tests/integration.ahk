#Requires AutoHotkey v2.0+
#SingleInstance Off
#Include ..\Lib\All.ahk

; Uses only a fresh, disposable native Edit fixture. Never types into other apps.
Root := A_ScriptDir "\.."
DirCreate A_ScriptDir "\results"
ResultFile := A_ScriptDir "\results\integration.txt"
if FileExist(ResultFile)
    FileDelete ResultFile
Checks := 0
CaseOnly := A_Args.Length && A_Args[1] == "--case-only"
DateTimeOnly := A_Args.Length && A_Args[1] == "--date-time-only"
EmbeddedOnly := A_Args.Length && A_Args[1] == "--embedded-only"
DateIdleOnly := A_Args.Length && A_Args[1] == "--date-idle-only"
LearningBoundariesOnly := A_Args.Length && A_Args[1] == "--learning-boundaries-only"
LearningOnly := LearningBoundariesOnly || (A_Args.Length && A_Args[1] == "--learning-only")
PreviousWindow := WinExist("A")
PreviousLayout := DllCall("GetKeyboardLayout", "UInt", 0, "Ptr")
FixtureGui := false
App := false
OnError Fail
OnExit Cleanup
Path := A_ScriptDir "\results\integration-settings.ini"
FileCopy Root "\settings.default.ini", Path, true
if !LearningOnly {
    IniWrite 1, Path, "app:AutoHotkey64.exe", "Enabled"
    IniWrite 1, Path, "app:AutoHotkey64.exe", "Learning"
}
else
    IniWrite 0, Path, "Applications", "DefaultEnabled"
TestDirectory := A_ScriptDir "\results\integration-user-" DllCall("GetCurrentProcessId", "UInt")
IniWrite TestDirectory, Path, "General", "DataDirectory"
Settings := EacConfig(Root, Path)
IniWrite 0, Path, "General", "Debug"
Started := ClockMs()
App := TestApplication(Settings, false)
; Isolate keyboard/GUI tests from unrelated physical wheel activity. Production
; Start() always installs mouse invalidation; mouse behavior is tested manually.
App.Start(false)
; The resident uses I1. A learning-only run must not add synthetic test words
; to the resident's private dictionary when both hooks are running.
if LearningOnly
    App.Hook.MinSendLevel := 0
InitMs := ClockMs() - Started
Run '"' A_AhkPath '" "' A_ScriptDir '\fixture.ahk"', , , &FixturePid
fixtureHwnd := WinWait("EnglishAutocomplete disposable test fixture ahk_pid " FixturePid, , 5)
if !fixtureHwnd
    throw Error("External fixture did not start")
FixtureGui := TestWindow(fixtureHwnd)
TestEdit := TestField(ControlGetHwnd("Edit1", "ahk_id " fixtureHwnd))
Password := TestField(ControlGetHwnd("Edit2", "ahk_id " fixtureHwnd))
Other := TestField(ControlGetHwnd("Edit3", "ahk_id " fixtureHwnd))
ReadOnlyEdit := TestField(ControlGetHwnd("Edit4", "ahk_id " fixtureHwnd))
if DateIdleOnly || DateTimeOnly || EmbeddedOnly {
    WinActivate "ahk_id " fixtureHwnd
    if !WinWaitActive("ahk_id " fixtureHwnd, , 3) {
        Record("SKIP disposable fixture did not receive foreground; no keys sent")
        ExitApp 3
    }
}
TestEdit.Focus()
Sleep 120
context := EacFieldGuard.Context()
Assert(context && context.Focus == TestEdit.Hwnd, "native focus context")
Assert(App.Ime.GetState(context).Allowed, "ENG layout allowed (real OS query)")
Assert(EacFieldGuard.Read(context), "native editable safety")
if LearningOnly {
    if LearningBoundariesOnly
        RunLearningBoundaryTests()
    else
        RunLearningTests()
    Record("PASS " (LearningBoundariesOnly ? "learning_boundary_checks=" : "learning_checks=") Checks " AHK=" A_AhkVersion)
    Cleanup()
    ExitApp 0
}
if CaseOnly {
    RunCaseTests()
    Record("PASS exact_case_checks=" Checks " AHK=" A_AhkVersion)
    Cleanup()
    ExitApp 0
}
if EmbeddedOnly {
    RunEmbeddedCompletionTests()
    Record("PASS embedded_checks=" Checks " AHK=" A_AhkVersion)
    Cleanup()
    ExitApp 0
}
if DateTimeOnly {
    ; These field and keyboard tests use the default date format order.
    Settings.Policy("AutoHotkey64.exe").Learning := false
    RunDateTimeTests()
    Record("PASS date_time_checks=" Checks " AHK=" A_AhkVersion)
    Cleanup()
    ExitApp 0
}
if DateIdleOnly {
    RunDateIdleTests()
    Record("PASS date_idle_checks=" Checks " AHK=" A_AhkVersion)
    Cleanup()
    ExitApp 0
}

; Real InputHook capture of nonzero SendLevel events, typed only into our fixture.
SendLevel 1
SetKeyDelay 18, 10
TypeFixture("confi")
Assert(App.Tracker.Word == "confi", "InputHook OnChar actual events")
Assert(App.Visible && App.Items.Length == Settings.MaxCandidates, "real candidate GUI")
Assert(WinExist("A") == FixtureGui.Hwnd && EacFieldGuard.Context().Focus == TestEdit.Hwnd,
    "NoActivate preserves target focus")
expected := App.Items[1].Word
before := TestEdit.Value
Started := ClockMs()
Assert(App.Selected = 0 && !App.Navigating, "prediction is initially unselected")
App.Selected := 1
Assert(App.Commit(), "suffix-only commit")
CommitMs := ClockMs() - Started
Sleep 100
Assert(TestEdit.Value == before SubStr(expected, StrLen(before) + 1), "commit field content intact")
Assert(App.Tracker.Word == TestEdit.Value, "injected suffix not recaptured recursively")
SendLevel 1
SendFixture "x"
Sleep 100
Assert(TestEdit.Value == expected "x", "input immediately after commit")
SendFixture " "
Sleep 80

; Real global hotkeys with configured modifiers. No Enter/Tab is sent on accept.
Prepare()
TypeFixture("compu")
Assert(App.Visible, "candidate for configured hotkey")
expected := App.Items[1].Word
SendLevel 1
SendFixture "^!{Space}"
Sleep 160
Assert(TestEdit.Value == expected, "configured accept hotkey actual event")
Prepare()
TypeFixture("confi")
count := App.Items.Length
SendLevel 1
SendFixture "{Tab}"
Sleep 80
Assert(App.Selected == 1 && App.Navigating, "first Tab selects first candidate and enters conversion mode")
SendFixture "^!{Up}"
Sleep 80
Assert(App.Selected == count, "configured previous hotkey wraps to last candidate")
expected := App.Items[2].Word
SendFixture "^!2"
Sleep 120
Assert(TestEdit.Value == expected, "number hotkey accepts corresponding candidate")
Prepare()
TypeFixture("confi")
SendLevel 1
SendFixture "{Esc}"
Sleep 100
Assert(!App.Visible && TestEdit.Value == "confi", "Esc cancels without changing text")

Prepare()
TypeFixture("confi")
SendLevel 1
SendFixture "{BS}"
Sleep 100
Assert(App.Visible && App.Tracker.Word == "conf" && TestEdit.Value == "conf", "Backspace native operation + verified update")
Prepare()
TypeFixture("confi")
SendLevel 1
SendFixture "{Left}"
Sleep 100
Assert(!App.Visible && App.Tracker.Word == "", "cursor movement invalidates")
Prepare()
TypeFixture("confi")
SendLevel 1
SendFixture "{Delete}"
Sleep 100
Assert(!App.Visible && App.Tracker.Word == "", "Delete invalidates")
Prepare()
TypeFixture("confi")
Other.Focus()
Sleep 450
Assert(!App.Visible, "focus change invalidates at monitor tick")
Assert(!App.Commit(), "old target cannot receive completion")

Prepare()
TypeFixture("confi")
TestEdit.Value := "application autocorrected text"
App.Refresh()
Assert(!App.Visible && !App.Commit(), "app-side text change refuses stale completion")

Prepare()
TypeFixture("confi")
SendLevel 1
SendFixture "^a"
Sleep 100
Assert(!App.Visible && App.Tracker.Word == "", "shortcut invalidates")
Prepare()
TypeFixture("confi")
App.Target.Policy.ImeStyleKeys := false
SendLevel 1
SendFixture "{Tab}"
Sleep 100
Assert(TestEdit.Value == "confi" && EacFieldGuard.Context().Focus == Password.Hwnd,
    "style opt-out Tab passes through to next control")
Assert(!App.Visible, "password receives no candidate")
Settings.Policies["autohotkey64.exe"].ImeStyleKeys := true
Password.Focus()
Assert(!EacFieldGuard.Read(EacFieldGuard.Context()), "ES_PASSWORD refused")
SendLevel 1
SendFixture "sensitiveFixtureWord "
Sleep 150
Assert(App.User.Db.Query("SELECT count(*) FROM personal WHERE norm='sensitivefixtureword'")[1][1] == "0",
    "password field never learned")
ReadOnlyEdit.Focus()
Assert(!EacFieldGuard.Read(EacFieldGuard.Context()), "read-only refused")

Prepare()
TypeFixture("LearnFixtureWord ")
Assert(App.User.Db.Query("SELECT uses FROM personal WHERE norm='learnfixtureword'")[1][1] == "1",
    "manual typed word learned only at verified boundary")
Prepare()
TypeFixture("name@example.com ")
Assert(App.User.Db.Query("SELECT count(*) FROM personal WHERE norm LIKE '%example%'")[1][1] == "0",
    "email not learned")

Settings.Enabled := false
Prepare()
TypeFixture("DisabledFixtureWord ")
Assert(!App.Visible && App.User.Db.Query("SELECT count(*) FROM personal WHERE norm='disabledfixtureword'")[1][1] == "0",
    "global disable stops both suggestions and learning with cached app policy")
Settings.Enabled := true
Prepare()
TypeFixture("confi")
Assert(App.Visible, "global re-enable restores cached application policy")

Prepare()
SetKeyDelay 1, 1
TypeFixture("configuration")
Assert(TestEdit.Value == "configuration" && App.Tracker.Word == "configuration", "rapid input has no lost characters")
SetKeyDelay 18, 10
Record("STAGE base keyboard/safety complete; exact case tests")
RunCaseTests()
Record("STAGE CamelCase passed; performance samples")
Prepare()
TypeFixture("compu")
context := EacFieldGuard.Context()
samples := [], guiSamples := []
Loop 100 {
    t := ClockMs()
    anchor := App.Caret.GetPosition(EacFieldGuard.Context(), true)
    samples.Push(ClockMs() - t)
    t := ClockMs()
    App.Gui.Show(App.Items, Mod(A_Index, App.Items.Length) + 1, anchor)
    guiSamples.Push(ClockMs() - t)
}
Record("METRIC initialization_ms=" Round(InitMs, 3))
Record("METRIC suffix_commit_ms=" Round(CommitMs, 3))
Record("METRIC caret_p95_ms=" Round(P95(samples), 3) " n=100 Win32")
Record("METRIC gui_update_p95_ms=" Round(P95(guiSamples), 3) " n=100 native fixture")
displaySamples := []
Loop 30 {
    Prepare()
    TypeFixture("comp")
    t := ClockMs()
    SendLevel 1
    SendFixture "u"
    deadline := A_TickCount + 1000
    while (!App.Visible || App.Tracker.Word != "compu" || App.ShownGeneration != App.Tracker.Generation) && A_TickCount < deadline
        Sleep 1
    Assert(App.Visible && App.Tracker.Word == "compu", "candidate display end to end")
    displaySamples.Push(ClockMs() - t)
}
Record("METRIC candidate_display_p95_ms=" Round(P95(displaySamples), 3) " n=30 final_synthetic_key_to_GUI_including_key_duration")
Record("PASS checks=" Checks " OS=" A_OSVersion " AHK=" A_AhkVersion)
Cleanup()
ExitApp 0

RunCaseTests() {
    global App, TestEdit
    SetKeyDelay 5, 5
    App.User.Observe("computer", true)
    App.User.Observe("getUserInfo", true)
    for casePair in [["compu", "computer", "computer"], ["COMPU", "COMPUTER", "computer"],
        ["Compu", "Computer", "computer"], ["coMPu", "coMPuter", "computer"],
        ["getU", "getUserInfo", "getuserinfo"]] {
        Prepare()
        TypeFixture(casePair[1])
        candidate := 0
        for index, item in App.Items
            if item.Norm == casePair[3]
                candidate := index
        Assert(candidate, "case candidate available")
        App.Selected := candidate
        Assert(App.Commit(), "case-sensitive suffix commit")
        Sleep 90
        Assert(TestEdit.Value == casePair[2], "actual field exact case " casePair[2])
        Record("STAGE exact case passed: " casePair[2])
    }
    SetKeyDelay 18, 10
}

RunDateTimeTests() {
    global App, TestEdit, Other
    bindings := Map()
    for binding in App.KeyBindings
        bindings[StrLower(binding.Key)] := binding
    RunDateIdleTests()
    RunDateImeTests()
    RunEmbeddedCompletionTests()
    Prepare()
    TypeFixture("ka")
    Assert(App.Visible && App.Selected = 0 && App.CandidateCount() = 5, "bare date alias starts with five unselected candidates")
    Assert(App.Items[1].DateToken == "ka" && !App.Items[5].HasOwnProp("DateToken")
        && App.Items[6].DateToken == "ka", "ka shows an English word before expanding to further dates")
    Assert(!App.CanIntercept(bindings["enter"]), "unselected Enter belongs to the focused field")
    Loop 5
        App.Action(bindings["tab"])
    Assert(App.Selected = 5 && App.CandidateCount() = 9, "selecting the dictionary row expands the list")
    expected := "ka" SubStr(App.Items[5].Word, 3)
    CommitFixtureDate()
    Assert(TestEdit.Value == expected, "dictionary row still inserts its suffix")

    Prepare()
    TypeFixture("tom")
    Assert(App.Visible && App.Items[1].DateToken == "tom", "actual typing previews the next date")
    expected := SubStr(App.Items[1].Word, 6)
    Assert(App.Items[2].Word == expected, "tom offers the zero-padded month and day with weekday")
    Loop 2
        App.Action(bindings["tab"])
    CommitFixtureDate()
    Assert(TestEdit.Value == expected, "tom is replaced by the selected yearless date")

    for pair in [["yes", ""], ["29", ""], ["10/5", ""], ["2024/2/29", "2024/2/29(木)"],
        ["20261129", "20261129(日)"], [";t", ""], [";dt", ""]] {
        Prepare()
        TestEdit.Value := " tail"
        SendMessage 0xB1, 0, 0, TestEdit.Hwnd ; EM_SETSEL: type before the existing right boundary.
        EnterDateFixtureText("prefix " pair[1])
        Assert(App.Visible && App.Items[1].DateToken == pair[1], "native date preview " pair[1])
        expected := pair[2] != "" ? pair[2] : App.Items[1].Word
        App.Action(bindings["tab"])
        CommitFixtureDate()
        Assert(TestEdit.Value == "prefix " expected " tail", "date edit preserves neighboring text " pair[1])
    }

    Prepare()
    TestEdit.Value := " tail"
    SendMessage 0xB1, 0, 0, TestEdit.Hwnd
    EnterDateFixtureText("prefix 2024/2/29")
    Assert(App.Visible && !App.Items[1].ReplaceToken && App.Items[2].Word == "2024/02/29(木)",
        "full date can append in the input style or replace with a shared format")
    Loop 2
        App.Action(bindings["tab"])
    CommitFixtureDate()
    Assert(TestEdit.Value == "prefix 2024/02/29(木) tail", "full date replacement preserves neighboring text")

    for entry in [["abc", "/3", "）tail", 6], ["予定", "3", "、次", 5], ["（", "11/3", "）", 7],
        ["（", "/03", "）", 8]] {
        Prepare()
        TestEdit.Value := entry[3]
        SendMessage 0xB1, 0, 0, TestEdit.Hwnd
        EnterDateFixtureText(entry[1] entry[2])
        Assert(App.Visible && App.Items[1].DateToken == entry[2] && App.CandidateCount() = 5
            && App.Items.Length = 9, "short date shows five of nine candidates " entry[1] entry[2])
        Assert(App.CanIntercept(bindings["tab"]), "verified native date allows selection within surrounding text")
        Loop entry[4]
            App.Action(bindings["tab"])
        Assert(App.Selected = entry[4] && App.CandidateCount() = (entry[4] < 5 ? 5 : 9),
            "date selection expands at the initial row limit")
        Assert(App.CanIntercept(bindings["1"]), "selected short date allows a visible number")
        expected := App.Items[entry[4]].Word
        CommitFixtureDate()
        Assert(TestEdit.Value == entry[1] expected entry[3], "chosen short format replaces only the date")
    }

    Prepare()
    TestEdit.Value := "既存）"
    SendMessage 0xB1, 2, 2, TestEdit.Hwnd
    TypeFixture("/3")
    Assert(App.Tracker.DateRun == "/3" && App.Visible && App.Items[1].DateToken == "/3",
        "actual InputHook captures the slash trigger between existing characters")
    expected := App.Items[5].Word
    App.Action(bindings["^!5"])
    Sleep 100
    Assert(TestEdit.Value == "既存" expected "）", "direct selection inserts the fifth format in the fixture")

    keyDelay := A_KeyDelay, keyDuration := A_KeyDuration
    SetKeyDelay keyDelay, 20 ; keep injected hotkey presses down long enough to observe separate release events
    Prepare()
    TypeFixture("=>11")
    Assert(TestEdit.Value == "=>11" && App.Tracker.DateRun == "11" && App.Visible && App.Items[1].DateToken == "11",
        "actual InputHook shows a day typed immediately after an arrow")
    expected := SubStr(App.Items[1].Word, 6)
    Assert(App.Items[2].Word == expected, "the second candidate keeps the weekday without the year")
    SendFixture("{Tab}")
    Sleep 100
    Assert(App.Selected = 1, "actual Tab selects the arrow date before number confirmation")
    SendFixture("2")
    Sleep 100
    Assert(!App.Visible && TestEdit.Value == "=>" expected, "number selection replaces the date and preserves the arrow")

    for key in ["2", "{Numpad2}"] {
        Prepare()
        TypeFixture("/3")
        Assert(!App.CanIntercept(bindings["2"]) && !App.CanIntercept(bindings["numpad2"]),
            "unselected date leaves both number rows to the editor")
        expected := App.Items[2].Word
        SendFixture("{Tab}")
        Sleep 100
        Assert(App.Selected = 1, "actual Tab selects a date without editing text")
        SendFixture(key)
        Sleep 100
        Assert(!App.Visible && TestEdit.Value == expected, "actual date number commits the requested row " key)
    }
    SetKeyDelay keyDelay, keyDuration

    Prepare()
    TypeFixture("2026/12/03(/3")
    Assert(App.Visible && App.Items[1].DateToken == "/3", "a slash day follows the opening parenthesis after a date")
    expected := App.Items[1].Word
    App.Action(bindings["tab"])
    CommitFixtureDate()
    Assert(TestEdit.Value == "2026/12/03(" expected, "only the slash day following the date is replaced")

    Prepare()
    EnterDateFixtureText("1999/01/10（/3")
    Assert(App.Visible && App.Items[1].DateToken == "/3"
        && SubStr(App.Items[1].Word, 1, 10) == SubStr(A_Now, 1, 4) "/" SubStr(A_Now, 5, 2) "/03",
        "the current month is used independently of the date before the full-width parenthesis")

    Prepare()
    TypeFixture("/")
    Assert(!App.Visible && App.Tracker.DateRun == "/", "the slash alone is tracked without suggestions")
    SendFixture("{Left}{Right}")
    Sleep 100
    Assert(App.Tracker.DateRun = "" && TestEdit.Value == "/", "cursor movement resets the observed slash")
    TypeFixture("3")
    Assert(App.Tracker.DateRun == "3" && App.Visible && App.Items[1].DateToken == "/3",
        "typing after a previously entered slash restores the full date token")
    expected := App.Items[1].Word
    Assert(App.CanIntercept(bindings["tab"]), "restored slash date can be selected")
    App.Action(bindings["tab"])
    CommitFixtureDate()
    Assert(TestEdit.Value == expected, "restored slash date replaces the slash and its day")

    for entry in [["（", "/0", "）", "/03"], ["予定：", "11/", "。", "11/3"]] {
        Prepare()
        TestEdit.Value := entry[1] entry[2] entry[3]
        at := StrLen(entry[1] entry[2])
        SendMessage 0xB1, at, at, TestEdit.Hwnd
        EnterDateFixtureText("3")
        Assert(App.Visible && App.Items[1].DateToken == entry[4], "restored date keeps its entire preceding part")
        if entry[2] == "11/"
            Assert(InStr(App.Items[1].Word, "/11/03("), "restored month-day uses the entered month")
        expected := App.Items[1].Word
        App.Action(bindings["tab"])
        CommitFixtureDate()
        Assert(TestEdit.Value == entry[1] expected entry[3], "restored date preserves the text around it")
    }

    Prepare()
    EnterDateFixtureText("20261129")
    App.Action(bindings["tab"])
    Assert(App.CanIntercept(bindings["1"]) && App.CanIntercept(bindings["5"])
        && !App.CanIntercept(bindings["6"]) && !App.CanIntercept(bindings["numpad6"]),
        "only currently displayed date rows can be confirmed")
    SendFixture("6")
    Sleep 120
    Assert(!App.Visible && TestEdit.Value == "202611296", "an undisplayed number remains ordinary input")
    Prepare()
    EnterDateFixtureText("1")
    first := App.Items[1].Word
    EnterDateFixtureText("0")
    Assert(App.Visible && App.Items[1].Word != first, "second digit refreshes the current-month date")
    EnterDateFixtureText("/")
    Assert(!App.Visible, "unfinished slash date closes the popup")
    EnterDateFixtureText("5")
    Assert(App.Visible && InStr(App.Items[1].Word, "/10/05("), "month-day preview appears as soon as it is valid")
    App.Selected := 1
    Other.Focus()
    Assert(!App.Commit() && TestEdit.Value == "10/5", "focus change cancels a dated edit")

    Prepare()
    SetUnobservedDateFixtureText("予定確認", 2)
    EnterDateFixtureText("12/1")
    Assert(App.Visible && App.Selected = 0 && SubStr(App.Items[1].Word, 1, 4) == A_YYYY,
        "the two-part preview uses this year")
    EnterDateFixtureText("/")
    Assert(!App.Visible, "the second slash closes the unfinished preview")
    EnterDateFixtureText("2")
    Assert(App.Visible && App.Items[1].Word == "2012/01/02(月)", "the third part makes the first part an explicit year")
    SendFixture("{BS}")
    Sleep App.Config.DebounceMs + 30
    Assert(!App.Visible && TestEdit.Value == "予定12/1/確認", "Backspace clears the explicit-year preview")
    SendFixture("{BS}")
    Sleep App.Config.DebounceMs + 30
    Assert(App.Visible && App.Items[1].DateToken == "12/1" && SubStr(App.Items[1].Word, 1, 4) == A_YYYY,
        "Backspace restores the same-year month and day")
    EnterDateFixtureText("/2")
    App.Action(bindings["tab"])
    SendFixture("{Enter}")
    Sleep 100
    Assert(TestEdit.Value == "予定2012/01/02(月)確認", "Tab then Enter replaces only the explicit date")

    Prepare()
    EnterDateFixtureText(";d")
    App.Action(bindings["tab"])
    EnterDateFixtureText("t")
    Assert(App.Visible && App.Items[1].DateToken == ";dt" && !App.Selected, "longer shortcut invalidates the prior selection")

    for token in ["2026/02/29", "https://fixture/2024/02/29", "x/2024/02/29", "2024/02-29",
        "https://fixture/test27/10/1", "test27/2/29", "C:/folder name test27/10/1",
        "https://fixture/3", "C:/3", "\\server\share/3", "12:3", "test123", "test32", "1234567890123",
        "https://fixture/2026/12/03(/3", "C:/folder name 2026/12/03(/3", "nested/folder(/3"] {
        Prepare()
        EnterDateFixtureText(token)
        Assert(!App.Visible && TestEdit.Value == token, "native field refuses unsafe or invalid date " token)
    }
    for prefix in ["https://fixture/", "C:/", "nested/folder/", "12:", "test12", "2026/11-", "13/", "1234567890"] {
        Prepare()
        TestEdit.Value := prefix
        SendMessage 0xB1, StrLen(prefix), StrLen(prefix), TestEdit.Hwnd
        EnterDateFixtureText("3")
        Assert(!App.Visible && TestEdit.Value == prefix "3", "restoring a date retains guards for " prefix)
    }
    Prepare()
    TestEdit.Value := "(日)"
    SendMessage 0xB1, 0, 0, TestEdit.Hwnd
    EnterDateFixtureText("2024/02/29")
    Assert(!App.Visible && TestEdit.Value == "2024/02/29(日)", "weekday already after the caret prevents a duplicate")

    for entry in [["test", "3"], ["test", "11"], ["test", "11/20"], ["対応", "11/20"]] {
        Prepare()
        TestEdit.Value := "）tail"
        SendMessage 0xB1, 0, 0, TestEdit.Hwnd
        EnterDateFixtureText(entry[1] entry[2])
        Assert(App.Visible && App.Items[1].DateToken == entry[2], "native editor recognizes the date after a label")
        expected := App.Items[1].Word
        App.Action(bindings["tab"])
        CommitFixtureDate()
        Assert(TestEdit.Value == entry[1] expected "）tail", "native editor preserves the label and right boundary")
    }

    Prepare()
    EnterDateFixtureText("abc/3")
    App.Action(bindings["tab"])
    TestEdit.Value := "abc/3（日）"
    SendMessage 0xB1, 5, 5, TestEdit.Hwnd
    Assert(!App.Commit() && TestEdit.Value == "abc/3（日）", "commit rechecks the boundary after preview")

    Prepare()
    App.DateTestUia := true
    EnterDateFixtureText("2024/02/29")
    Sleep App.Config.DebounceMs + 30 ; allow the deferred UIA caret update before selecting
    Assert(App.Visible && App.Target.Field.Provider = "UIA", "live UIA snapshot reaches date preview")
    App.Action(bindings["tab"])
    CommitFixtureDate()
    Assert(TestEdit.Value == "2024/02/29(木)", "weekday is appended at the verified UIA caret")

    for timing in ["continuous", "pause after slash", "immediate"] {
        Prepare()
        TestEdit.Value := "Replace this fixture text"
        if timing == "immediate" {
            SendFixture("^a/3")
            Sleep 150
        } else {
            SendFixture("^a")
            Sleep 80
            context := EacFieldGuard.Context()
            Assert(!EacUiaFieldProvider.Read(context) && EacFieldGuard.LastReason = "TextChanged",
                "UIA rejects the noncollapsed selection before replacing its text")
            Assert(!App.Visible, "selecting all does not show a date")
            if timing == "pause after slash" {
                SendFixture("/")
                Sleep 150
                Assert(TestEdit.Value == "/" && !App.Visible, "the slash replaces the selection without showing a date")
                TypeFixture("3")
            } else
                TypeFixture("/3")
        }
        Assert(TestEdit.Value == "/3" && App.Visible && App.Items[1].DateToken == "/3",
            "typing a slash date over the full selection shows its candidates " timing)
        expected := App.Items[1].Word
        App.Action(bindings["tab"])
        CommitFixtureDate()
        Assert(TestEdit.Value == expected, "the date replacing a full selection can be committed")
    }

    Prepare()
    TypeFixture("/3")
    Assert(App.Visible && App.Target.Field.Provider = "UIA", "UIA preview before backspace")
    App.Action(bindings["tab"])
    SendFixture("{BS}")
    Sleep 150
    Assert(!App.Visible && !App.Selected && TestEdit.Value == "/", "backspace clears an already selected date")
    TypeFixture("3")
    Assert(App.Visible && App.Items[1].DateToken == "/3", "UIA preview returns when the deleted digit is retyped")
    SendFixture("{BS 2}")
    TypeFixture("/3")
    Assert(App.Visible && App.Items[1].DateToken == "/3" && TestEdit.Value == "/3",
        "UIA preview returns when the whole date is immediately retyped")

    TypeFixture("x")
    Assert(!App.Visible && TestEdit.Value == "/3x", "non-date character hides the date preview")
    SendFixture("{BS}")
    Sleep 150
    Assert(App.Visible && App.Items[1].DateToken == "/3" && TestEdit.Value == "/3",
        "UIA preview returns when backspace removes a non-date character")
    expected := App.Items[1].Word
    App.Action(bindings["tab"])
    CommitFixtureDate()
    Assert(TestEdit.Value == expected, "restored UIA date is committed after backspace")

    Prepare()
    TypeFixture("abc/3x")
    SendFixture("{BS}")
    Sleep 150
    Assert(App.Tracker.DateRun == "/3" && App.Visible && App.Items[1].DateToken == "/3",
        "removing adjoining non-date text restores the trigger after a label")
    expected := App.Items[1].Word
    App.Action(bindings["tab"])
    CommitFixtureDate()
    Assert(TestEdit.Value == "abc" expected, "restored date leaves the label intact")

    for entry in [["https://fixture/3x", "https://fixture/3x"], ["/3x", "/4x"]] {
        Prepare()
        TypeFixture(entry[1])
        if entry[1] != entry[2] {
            TestEdit.Value := entry[2]
            SendMessage 0xB1, StrLen(entry[2]), StrLen(entry[2]), TestEdit.Hwnd
        }
        SendFixture("{BS}")
        Sleep 150
        Assert(!App.Visible && TestEdit.Value == SubStr(entry[2], 1, -1),
            "backspace does not restore a date in a path or after actual text changes")
    }

    Prepare()
    TestEdit.Value := "/3x "
    SendMessage 0xB1, 4, 4, TestEdit.Hwnd
    TypeFixture("/3x")
    SendFixture("{Home}{Right 3}{BS}")
    Sleep 150
    Assert(!App.Visible && TestEdit.Value == "/3 /3x", "moving the caret clears date history before backspace")
}

RunEmbeddedCompletionTests() {
    global App, TestEdit
    useUia := App.DateTestUia
    try {
        for provider in ["Native", "UIA"] {
            App.DateTestUia := provider = "UIA"
            for token in ["confi", "3", "/03", "11/3", "27/10/1", "20261129", "2024/2/29", "2026-11-29"] {
                Prepare()
                SetUnobservedDateFixtureText("予定確認", 2)
                EnterDateFixtureText(token)
                ; Wait for the editor's deferred caret update before selecting.
                Sleep App.Config.DebounceMs + 30
                Assert(App.Visible && App.Selected = 0, "embedded preview in " provider " for " token)
                item := App.Items[1]
                Assert(token = "confi" ? !item.HasOwnProp("DateToken") : item.DateToken == token,
                    "embedded preview matches the observed token in " provider)
                expected := token = "confi" ? EacSuggestionEngine.CompletionWord(item, token) : item.Word
                App.Selected := 1
                CommitFixtureDate()
                Assert(TestEdit.Value == "予定" expected "確認", "embedded commit preserves Japanese text in " provider)
            }
            Prepare()
            SetUnobservedDateFixtureText("test確認", 4)
            EnterDateFixtureText("confi")
            Sleep App.Config.DebounceMs + 30
            Assert(App.Visible && App.Target.AppendedWord && App.Tracker.Word == "confi",
                "fresh word after the existing ASCII label in " provider)
            item := App.Items[1]
            expected := EacSuggestionEngine.CompletionWord(item, "confi")
            App.Selected := 1
            CommitFixtureDate()
            Assert(TestEdit.Value == "test" expected "確認", "appended word preserves both sides in " provider)

            Prepare()
            SetUnobservedDateFixtureText("test確認", 4)
            EnterDateFixtureText("c")
            Sleep App.Config.DebounceMs + 30
            Assert(App.Visible && App.Target.AppendedWord && App.Tracker.Word == "c", "one-letter appended preview in " provider)
            EnterDateFixtureText("o")
            Assert(App.Visible && App.Target.AppendedWord && App.Tracker.Word == "co", "second letter refreshes the preview in " provider)
            for existingLabel in [true, false] {
                for token in ["3", "/3", "11/20", "27/10/1", "20261129", "2024/2/29", "2026-11-29"] {
                    Prepare()
                    SetUnobservedDateFixtureText(existingLabel ? "test確認" : "確認", existingLabel ? 4 : 0)
                    EnterDateFixtureText(existingLabel ? token : "test" token)
                    Sleep App.Config.DebounceMs + 30
                    Assert(App.Visible && !App.Selected && App.Items[1].DateToken == token,
                        "all date forms after a typed or existing ASCII label in " provider " for " token)
                    expected := App.Items[1].Word
                    App.Selected := 1
                    CommitFixtureDate()
                    Assert(TestEdit.Value == "test" expected "確認", "the ASCII label and right text remain in " provider)
                }
            }
            Prepare()
            SetUnobservedDateFixtureText("test27/10/確認", 10)
            EnterDateFixtureText("1")
            Sleep App.Config.DebounceMs + 30
            Assert(App.Visible && App.Items[1].DateToken == "27/10/1" && App.Items[1].Word == "2027/10/01(金)",
                "typing the final day completes an existing date after the ASCII label in " provider)

            for refresh in [true, false] {
                Prepare()
                SetUnobservedDateFixtureText("test確認", 4)
                EnterDateFixtureText("3")
                Sleep App.Config.DebounceMs + 30
                Assert(App.Visible && App.Items[1].DateToken == "3", "a date after an existing ASCII label in " provider)
                App.Selected := 1
                SetUnobservedDateFixtureText("kind3確認", 5)
                if refresh {
                    App.Refresh()
                    Assert(!App.Visible && !App.Selected, "refresh cancels the changed label's selection in " provider)
                } else
                    Assert(!App.Commit(), "commit refuses an externally changed ASCII label in " provider)
                Assert(TestEdit.Value == "kind3確認", "refusing a stale candidate preserves the editor text in " provider)
            }

            for entry in [["leftRight", 4, "27/10/1", "27/10/1"], ["leftRight", 4, "11/20", "11/20"],
                ["leftRight", 4, ";kin", ";kin"], ["leftRight", 4, ":kin", ":kin"],
                ["left;Right", 5, "kin", ";kin"], ["left:Right", 5, "today", ":today"]] {
                Prepare()
                SetUnobservedDateFixtureText(entry[1], entry[2])
                EnterDateFixtureText(entry[3])
                Assert(App.Visible && !App.Selected && App.Items[1].DateToken == entry[4],
                    "date preview between existing English letters in " provider " for " entry[3])
                expected := App.Items[1].Word
                App.Selected := 1
                CommitFixtureDate()
                Assert(TestEdit.Value == "left" expected "Right",
                    "the date and any alias marker are replaced while preserving English text in " provider)
            }
            for entry in [["leftRight", 4, "kin"], ["leftmore.com", 4, "27/10/1"],
                ["leftmore/path", 4, ":kin"], ["leftmore12", 4, ";kin"], ["https://example/leftRight", 20, ";kin"]] {
                Prepare()
                SetUnobservedDateFixtureText(entry[1], entry[2])
                EnterDateFixtureText(entry[3])
                Assert(!App.DateCandidate(), "no date for an unmarked embedded alias or a path in " provider " for " entry[3])
            }
        }
    } finally App.DateTestUia := useUia
}

RunDateIdleTests() {
    global App, TestEdit
    useUia := App.DateTestUia
    App.DateTestUia := true
    try {
        for token in ["/", "/32"] {
            Prepare()
            TypeFixture(token)
            Assert(App.NoDateCandidate && !App.Visible && TestEdit.Value == token, "no date candidate is verified before idle")
            reads := App.SnapshotCalls
            Sleep 900
            Assert(App.SnapshotCalls = reads, "idle date keeps the verified field without another snapshot")
            if token == "/"
                TypeFixture("3")
            else {
                SendFixture("{BS}")
                Sleep 150
            }
            Assert(App.SnapshotCalls > reads && App.Visible && App.Items[1].DateToken == "/3" && TestEdit.Value == "/3",
                "typing or Backspace resumes UIA field reads")
        }
    } finally App.DateTestUia := useUia
}

RunDateImeTests() {
    global App, TestEdit, Other
    liveIme := App.Ime, useUia := App.DateTestUia
    App.Ime := modeledIme := DateFixtureIme()
    try {
        for provider in ["Native", "UIA"] {
            Prepare()
            App.DateTestUia := provider = "UIA"
            ArmDateImeFixture(modeledIme, "3")
            App.OnKeyDown(0, 0x1D, 0x7B)
            Assert(App.ImeRecovery && !App.Visible, "Muhenkan leaves native conversion active in " provider)
            SetUnobservedDateFixtureText("予定3確認", 3)
            modeledIme.Open := false
            App.Tick() ; no second Muhenkan notification or OnChar required
            Assert(App.Visible && App.Selected = 0 && App.Items[1].DateToken == "3" && !App.ImeRecovery,
                "IME close restores the date without a new key in " provider)
            expected := App.Items[1].Word
            App.Selected := 1
            CommitFixtureDate()
            Assert(TestEdit.Value == "予定" expected "確認", "recovered date replaces only the digits in " provider)

            Prepare()
            ArmDateImeFixture(modeledIme, "3")
            SetUnobservedDateFixtureText("test3確認", 5)
            modeledIme.Open := false
            App.Tick()
            Assert(App.Visible && !App.Selected && App.Items[1].DateToken == "3",
                "a committed IME day may follow an existing ASCII label in " provider)
            expected := App.Items[1].Word
            App.Selected := 1
            CommitFixtureDate()
            Assert(TestEdit.Value == "test" expected "確認", "IME date confirmation preserves the ASCII label in " provider)
        }

        App.DateTestUia := false
        Prepare()
        ArmDateImeFixture(modeledIme, "20261129")
        App.OnKeyDown(0, 13, 0x1C)
        modeledIme.Open := false
        App.PollImeRecovery()
        Assert(!App.Visible && App.ImeRecovery.OffAt, "IME close waits for delayed editor publication")
        SetUnobservedDateFixtureText("20261129")
        App.PollImeRecovery()
        Assert(App.Visible && App.Items[1].Word == "20261129(日)", "delayed publication yields a valid eight-digit date")
        SetUnobservedDateFixtureText("20261128")
        App.Selected := 1
        Assert(!App.Commit() && TestEdit.Value == "20261128", "changed editor text cancels recovered date acceptance")

        for entry in [["予定１３", -1], ["予定13", -1], ["予定3A1", 3], ["予定3９", 3],
            ["https://example/test3確認", 21], ["https://example/予定3", -1]] {
            Prepare()
            ArmDateImeFixture(modeledIme, "3")
            SetUnobservedDateFixtureText(entry[1], entry[2])
            modeledIme.Open := false
            App.Tick()
            Assert(!App.Visible && TestEdit.Value == entry[1], "unverified or unsafe IME date stays unchanged " entry[1])
        }

        Prepare()
        ArmDateImeFixture(modeledIme, "3")
        Other.Focus()
        modeledIme.Open := false
        App.Tick()
        Assert(!App.Visible && !App.ImeRecovery, "IME recovery cannot carry over to another field")

        Prepare()
        ArmDateImeFixture(modeledIme, "3")
        SetUnobservedDateFixtureText("3")
        App.ImeRecovery.Expires := A_TickCount - 1
        modeledIme.Open := false
        App.Tick()
        Assert(!App.Visible && !App.ImeRecovery, "expired observation cannot restore a date")

        Prepare()
        ArmDateImeFixture(modeledIme, "3")
        modeledIme.Known := false
        App.Tick()
        Assert(!App.Visible && !App.ImeRecovery, "unknown IME state cancels recovery")
    } finally {
        App.Reset()
        App.DateTestUia := useUia
        App.Ime := liveIme
    }
}

ArmDateImeFixture(ime, digits) {
    global App
    ime.Open := true, ime.Known := true
    snapshots := App.SnapshotCalls
    for digit in StrSplit(digits)
        App.OnKeyDown(0, 0x30 + Integer(digit), 0)
    App.PollImeRecovery()
    Assert(App.ImeRecovery && App.ImeRecovery.Field && App.ImeRecovery.Numeric && App.ImeRecovery.Token == digits,
        "only the identity of the composing field is captured " digits)
    Assert(!App.Visible && App.SnapshotCalls = snapshots, "no editor text snapshot while waiting for IME close")
}

SetUnobservedDateFixtureText(text, position := -1) {
    global FixtureGui, TestEdit
    context := EacFieldGuard.Context()
    Assert(context && context.Hwnd = FixtureGui.Hwnd && context.Focus = TestEdit.Hwnd,
        "modeled IME result is limited to the disposable field")
    TestEdit.Value := text
    at := position < 0 ? StrLen(text) : position
    SendMessage 0xB1, at, at, TestEdit.Hwnd
}

EnterDateFixtureText(text) {
    global App, FixtureGui, TestEdit
    context := EacFieldGuard.Context()
    Assert(context && context.Hwnd = FixtureGui.Hwnd && context.Focus = TestEdit.Hwnd, "model input only in the disposable field")
    selection := SendMessage(0xB0, 0, 0, TestEdit.Hwnd) ; EM_GETSEL
    at := selection & 0xFFFF
    Assert(at = (selection >> 16), "fixture selection is collapsed")
    ; Model the observation directly so other resident InputHooks cannot learn
    ; from the synthetic input. Commit still sends real text at SendLevel 0.
    original := TestEdit.Value
    TestEdit.Value := SubStr(original, 1, at) text SubStr(original, at + 1)
    at += StrLen(text)
    SendMessage 0xB1, at, at, TestEdit.Hwnd
    App.OnChar(0, text)
    App.Refresh()
}

CommitFixtureDate() {
    global App, FixtureGui, TestEdit
    context := EacFieldGuard.Context()
    Assert(context && context.Hwnd = FixtureGui.Hwnd && context.Focus = TestEdit.Hwnd, "disposable fixture still owns keyboard input")
    Assert(App.Commit(), "verified candidate committed")
    Sleep 100
}

RunLearningTests() {
    global App, Settings, TestEdit, Password, ReadOnlyEdit
    policy := Settings.Policy("AutoHotkey64.exe")
    Assert(!policy.Enabled && policy.Learning, "explicit default completion opt-out preserves learning-only mode")
    Prepare()
    TypeFixture("LearnFixtureWord ")
    Assert(App.User.Db.Query("SELECT uses FROM personal WHERE norm='learnfixtureword'")[1][1] == "1", "real InputHook boundary learns first use in unknown app")
    Assert(!HasLearnedCandidate("learnfixtureword"), "first use does not promote unknown word")
    Prepare()
    TypeFixture("LearnFixtureWord ")
    Assert(App.User.Db.Query("SELECT uses FROM personal WHERE norm='learnfixtureword'")[1][1] == "2", "second real boundary increments once")
    Assert(HasLearnedCandidate("learnfixtureword"), "second verified use promotes unknown word")
    RunLearningBoundaryTests()
    Prepare()
    TypeFixture("confi")
    Assert(!App.Visible && !App.Items.Length && !App.Target, "learning-only app never creates candidates")
    for binding in App.KeyBindings
        Assert(!App.CanIntercept(binding), "learning-only app passes candidate key " binding.Key)
    Assert(!App.Commit(), "learning-only app cannot commit")
    Prepare()
    TypeFixture("TabFixtureWord")
    SendFixture "{Tab}"
    Sleep 120
    Assert(EacFieldGuard.Context().Focus = Password.Hwnd, "learning-only Tab keeps native focus navigation")
    Assert(App.User.Db.Query("SELECT count(*) FROM personal WHERE norm='tabfixtureword'")[1][1] == "0", "focus-changing boundary is not learned")
    SendFixture "sensitiveFixtureWord "
    Sleep 120
    Assert(!App.Snapshot() && App.User.Db.Query("SELECT count(*) FROM personal WHERE norm='sensitivefixtureword'")[1][1] == "0", "password field remains excluded with app learning on")
    ReadOnlyEdit.Focus()
    Assert(!App.Snapshot(), "readonly field remains excluded with app learning on")
    policy.Learning := false
    Prepare()
    TypeFixture("OptoutFixtureWord ")
    Assert(App.User.Db.Query("SELECT count(*) FROM personal WHERE norm='optoutfixtureword'")[1][1] == "0", "per-app learning opt-out stops learning")
    policy.Learning := true
    Settings.Enabled := false
    Prepare()
    TypeFixture("DisabledFixtureWord ")
    Assert(App.User.Db.Query("SELECT count(*) FROM personal WHERE norm='disabledfixtureword'")[1][1] == "0", "global disable stops learning-only app")
    Settings.Enabled := true
    policy.Enabled := true
    RunCorrectionLearningTests()
    Prepare()
    TypeFixture("confi")
    Assert(App.Visible, "enabling completion restores candidate display")
    expected := App.Items[1].Word
    App.Selected := 1
    App.Hook.MinSendLevel := 1 ; match production while it sends the completion
    try {
        Assert(App.Commit(), "enabled app can commit selected word")
        Sleep 120
    } finally App.Hook.MinSendLevel := 0
    SendFixture("{Space}")
    Sleep 120
    Assert(App.User.Db.Query("SELECT uses FROM personal WHERE norm=?", [StrLower(expected)])[1][1] == "1", "verified completion updates known word usage")
    App.Ime.NativePriority := true
    Prepare()
    TypeFixture("name@example.com ")
    Assert(App.User.Db.Query("SELECT count(*) FROM personal WHERE norm LIKE '%example%'")[1][1] == "0", "email remains excluded")
}

RunCorrectionLearningTests() {
    global App, Settings
    for scenario in [{Prefix:"zznativeprobe", Uia:false}, {Prefix:"zzuiafixture", Uia:true}] {
        Prepare()
        App.DateTestUia := scenario.Uia
        try {
            word := scenario.Prefix "word"
            TypeFixture(SubStr(word, 1, -1) "x")
            SendFixture("{Backspace}d{Space}")
            Sleep 160
            rows := App.User.Db.Query("SELECT uses FROM personal WHERE norm=?", [word])
            Assert(rows.Length && rows[1][1] == "1", "real corrected word learns once in " (scenario.Uia ? "UIA" : "native"))
            TypeFixture(word " " scenario.Prefix)
            rows := App.User.Db.Query("SELECT uses FROM personal WHERE norm=?", [word])
            Assert(rows.Length && rows[1][1] == "2" && App.Visible && App.Items[1].Norm == word,
                "the next verified use promotes the corrected word")
        } finally App.DateTestUia := false
    }
    Prepare()
    debounce := Settings.DebounceMs
    Settings.DebounceMs := 250
    SetTimer App.TickCallback, 0
    try {
        TypeFixture("zztimingprobe")
        App.Refresh() ; prove the disposable native editor before the boundary
        Assert(App.LearningField && App.LearningField.Provider = "Native", "native field proven before early verification")
        SendFixture("{Space}x")
        Sleep 100
        rows := App.User.Db.Query("SELECT uses FROM personal WHERE norm='zztimingprobe'")
        Assert(rows.Length && rows[1][1] == "1", "subsequent real input cannot slide early verification to the normal 250ms debounce")
        App.Refresh()
        Assert(App.User.Db.Query("SELECT uses FROM personal WHERE norm='zztimingprobe'")[1][1] == "1",
            "later normal refresh does not repeat the early write")
    } finally {
        Settings.DebounceMs := debounce
        SetTimer App.TickCallback, 400
    }
}

RunLearningBoundaryTests() {
    global App, Settings
    ; Force several real words to arrive before the 200ms learning debounce.
    Settings.DebounceMs := 200
    SetKeyDelay 0, 0
    Prepare()
    TypeFixture("Burstword Burstword ")
    Sleep 100
    Assert(App.User.Db.Query("SELECT uses FROM personal WHERE norm='burstword'")[1][1] == "2",
        "real rapid input learns both occurrences before next-word suffix")
    Prepare()
    TypeFixture("alpha.beta,gamma-delta ")
    Sleep 100
    for word in ["alpha","beta","gamma","delta"]
        Assert(App.User.Db.Query("SELECT uses FROM personal WHERE norm=?", [word])[1][1] == "1", "real punctuation boundary " word)
    Prepare()
    TypeFixture("getUserInfo HTTPServer ")
    Sleep 100
    for word in ["getuserinfo","get","user","info","httpserver","http","server"]
        Assert(App.User.Db.Query("SELECT uses FROM personal WHERE norm=?", [word])[1][1] == "1", "real case boundary " word)
    Prepare()
    TypeFixture("Newlineword")
    SendFixture "{Enter}"
    Sleep 260
    rows := App.User.Db.Query("SELECT uses FROM personal WHERE norm='newlineword'")
    Assert(rows.Length && rows[1][1] == "1", "actual newline learns exactly once")
    Settings.DebounceMs := 30
    SetKeyDelay 10, -1
}

HasLearnedCandidate(norm) {
    global App
    for item in App.Engine.Search("learnf")
        if item.Norm == norm
            return true
    return false
}

Prepare() {
    global App, TestEdit, FixtureGui
    if WinExist("A") != FixtureGui.Hwnd
        throw Error("Test fixture lost foreground; abort typing")
    App.Reset()
    TestEdit.Value := ""
    TestEdit.Focus()
    Sleep 40
}

TypeFixture(text) {
    global FixtureGui, TestEdit, LearningOnly
    if WinExist("A") != FixtureGui.Hwnd || EacFieldGuard.Context().Focus != TestEdit.Hwnd
        throw Error("Test fixture lost focus; abort typing")
    loop parse text {
        if WinExist("A") != FixtureGui.Hwnd || EacFieldGuard.Context().Focus != TestEdit.Hwnd
            throw Error("Test fixture lost focus before next key; abort typing")
        SendLevel LearningOnly ? 0 : 1
        SendEvent "{Raw}" A_LoopField
    }
    Sleep 150
}

Assert(condition, description) {
    global Checks
    Checks += 1
    if !condition
        throw Error("FAIL " description)
}

ClockMs() {
    static frequency := 0
    if !frequency
        DllCall "QueryPerformanceFrequency", "Int64*", &frequency
    DllCall "QueryPerformanceCounter", "Int64*", &counter := 0
    return counter * 1000 / frequency
}

P95(values) {
    sorted := []
    for value in values {
        index := 1
        while index <= sorted.Length && sorted[index] < value
            index += 1
        sorted.InsertAt(index, value)
    }
    return sorted[Ceil(sorted.Length * 0.95)]
}

Record(message) {
    global ResultFile
    FileAppend message "`n", ResultFile, "UTF-8"
    FileAppend message "`n", "*", "UTF-8"
}

Fail(err, *) {
    global App, TestEdit
    if App
        Record("State fault=" App.Fault " tracker_length=" StrLen(App.Tracker.Word) " visible=" App.Visible " generation=" App.Tracker.Generation " safety=" App.SafetyReason)
    if App && App.HasOwnProp("LastReset")
        Record(App.LastReset)
    if App && App.HasOwnProp("Trace")
        for entry in App.Trace
            Record(entry)
    if IsSet(TestEdit)
        Record("Fixture value=" TestEdit.Value " foreground=" WinExist("A"))
    Record("FAIL " err.Message " at " err.File ":" err.Line " " err.Stack)
    Cleanup()
    ExitApp 1
}

class TestApplication extends EacApplication {
    Trace := []
    DateTestUia := false
    SnapshotCalls := 0
    Note(message) {
        this.Trace.Push(message)
        if this.Trace.Length > 30
            this.Trace.RemoveAt(1)
    }
    OnChar(hook, text) {
        this.Note("char=" text " prior=" this.Tracker.Word " mask=" this.InputModifierMask)
        super.OnChar(hook, text)
    }
    ImeRecoveryFocus(context) => this.DateTestUia ? EacUiaFieldProvider.FocusIdentity(context) : super.ImeRecoveryFocus(context)
    Snapshot(&retryTarget := false) {
        this.SnapshotCalls += 1
        result := super.Snapshot(&retryTarget)
        if result && this.DateTestUia {
            field := EacUiaFieldProvider.Read(result.Context, &retryTarget, this.DateRightLimit())
            if !field {
                this.SafetyReason := EacFieldGuard.LastReason
                return false
            }
            result.Field := field
        }
        if result && this.Tracker.Word != "" && !EacFieldGuard.Matches(result.Field, this.Tracker.Word)
            this.Note("mismatch word=" this.Tracker.Word " before=" result.Field.Before " pos=" result.Field.Position)
        return result
    }
    Reset(*) {
        this.Note("reset word=" this.Tracker.Word " reason=" (this.HasOwnProp("SafetyReason") ? this.SafetyReason : "none") " caller=" StrSplit(Error().Stack, "`n")[2])
        this.LastReset := Error().Stack
        super.Reset()
    }
}

class DateFixtureIme extends EacImeStateProvider {
    NativePriority := true
    Known := true
    Open := true
    ReadOpenState(context) => {Known: this.Known, Layout: 0x411, Open: this.Open,
        Reason: this.Known ? (this.Open ? "IMEOpen" : "IMEClosed") : "UnknownIME"}
    ReadState(context) {
        state := this.ReadOpenState(context)
        state.Mode := state.Open ? 0 : -1
        return state
    }
}

class TestField {
    __New(hwnd) => this.Hwnd := hwnd
    Value {
        get => ControlGetText(this.Hwnd)
        set => ControlSetText(value, this.Hwnd)
    }
    Focus() => ControlFocus(this.Hwnd)
}

class TestWindow {
    __New(hwnd) => this.Hwnd := hwnd
    Destroy() {
        if WinExist("ahk_id " this.Hwnd)
            WinClose "ahk_id " this.Hwnd
    }
}

Cleanup(*) {
    global App, FixtureGui, PreviousLayout, PreviousWindow, TestDirectory
    if App {
        App.Stop()
        App.User.Db.Close()
        App.Engine.Db.Close()
        App := false
    }
    if FixtureGui {
        FixtureGui.Destroy()
        FixtureGui := false
    }
    DllCall "ActivateKeyboardLayout", "Ptr", PreviousLayout, "UInt", 0
    if PreviousWindow && WinExist("ahk_id " PreviousWindow)
        try WinActivate "ahk_id " PreviousWindow
    if IsSet(TestDirectory) && DirExist(TestDirectory) {
        for suffix in ["", "-journal", "-wal", "-shm"]
            if FileExist(TestDirectory "\user.db" suffix)
                try FileDelete TestDirectory "\user.db" suffix
        try DirDelete TestDirectory
    }
}

SendFixture(keys) {
    global FixtureGui, LearningOnly
    context := EacFieldGuard.Context()
    if !context || context.Hwnd != FixtureGui.Hwnd
        throw Error("Test fixture lost foreground; abort synthetic key")
    SendLevel LearningOnly ? 0 : 1
    SendEvent keys
}

#Requires AutoHotkey v2.0+
#SingleInstance Off
#Include ..\Lib\All.ahk

; Own DB and modelled UIA field; no window/input or external app interaction.
Checks := 0, Personal := false, Engine := false, App := false
Root := A_ScriptDir "\.."
Fixture := A_ScriptDir "\results\continuation-" DllCall("GetCurrentProcessId")
DirCreate Fixture
settingsPath := Fixture "\settings.ini"
FileCopy Root "\settings.default.ini", settingsPath
IniWrite Fixture, settingsPath, "General", "DataDirectory"
OnError Fail
OnExit Cleanup
config := EacConfig(Root, settingsPath)
Personal := EacUserDictionary(Fixture "\user.db")
Engine := EacSuggestionEngine(Root "\data\dictionary.db", config, Personal)
Assert(Engine.Search("it-des").Length > 0, "real dictionary supplies suffix candidates after hyphen")
Personal.Observe("description", true)
for pair in [["it-des", "it-description"], ["it-DES", "it-DESCRIPTION"], ["my.file-des", "my.file-description"],
    ["file_des", "file_description"], ["name.Des", "name.Description"]] {
    item := Find(Engine.Search(pair[1]), "description")
    Assert(item && item.CompletionPrefix != "", "compound suffix candidate " pair[1])
    Assert(EacSuggestionEngine.CompletionWord(item, pair[1]) == pair[2], "existing stem and typed case preserved " pair[1])
    Assert(EacSuggestionEngine.CompletionWord(item, "changed-des") == "", "stale prefix ticket cannot complete")
}
Personal.Observe("it-design", true)
items := Engine.Search("it-des")
Assert(Find(items, "it-design") && !Find(items, "description"), "whole compound dictionary match has priority")
Personal.Delete("it-design")
Personal.Observe("config.toml", true)
Assert(Find(Engine.Search("config.t"), "config.toml"), "dotted technical word still completes as a whole")
for prefix in ["name@it-des", "https://it-des", "C:\it-des", "token_des", "secret-des", "password.des", "foo--des"]
    Assert(!Engine.Search(prefix).Length, "unsafe/unsupported prefix never gets segment fallback " prefix)
Personal.Block("description")
Assert(!Find(Engine.Search("it-des"), "description"), "personal block applies to segment candidates")
Assert(EacFieldGuard.Matches({Before: "it-des", After: ""}, "it-des"), "entire compound is verified")
Assert(!EacFieldGuard.Matches({Before: "other-des", After: ""}, "it-des"), "changed stem is rejected")
Assert(!EacFieldGuard.Matches({Before: "name@it-des", After: ""}, "it-des"), "email tail is rejected by field guard")
Assert(!EacFieldGuard.Matches({Before: "it-des", After: "c"}, "it-des"), "middle of an existing token remains protected")

App := ContinuationApp()
bindings := Map()
for binding in App.KeyBindings
    bindings[StrLower(binding.Key)] := binding
tab := bindings["tab"], enter := bindings["enter"]
loop 6 {
    App.Action(tab)
    Assert(App.Selected = 1 && App.Navigating, "selection starts before adding text")
    App.OnChar(0, "a")
    Assert(!App.Visible && !App.Gui.Visible && App.NavigationPending && !App.Selected, "new text hides old popup and invalidates selection")
    prefix := App.Tracker.Word
    App.OnKeyDown(0, 9, 0), App.OnChar(0, "`t")
    Assert(App.Tracker.Word == prefix, "Tab notification does not terminate pending word")
    Assert(App.CanIntercept(tab), "Tab stays owned while a recent valid preview is updating")
    App.Action(tab)
    Assert(App.QueuedNavigation.Length = 1 && !App.Selected, "Tab queues intent without selecting stale candidate")
    App.Before := App.Tracker.Word
    App.Refresh()
    Assert(App.Visible && App.Selected = 1 && App.Navigating && !App.NavigationPending, "fresh preview applies queued selection")
    ; Start next cycle unselected, as after a new preview.
    App.ClearSelection()
}
App.OnChar(0, "b"), App.Action(tab)
Assert(App.CanIntercept(enter), "Enter after deferred Tab cannot fall through to app Submit")
App.OnKeyDown(0, 13, 0), App.OnChar(0, "`r")
Assert(App.CanIntercept(enter), "Enter notifications preserve deferred conversion")
App.Action(enter)
Assert(App.QueuedAccept && !App.Commits, "pending Enter does not commit stale text")
App.Before := App.Tracker.Word
App.Refresh()
Assert(App.Commits = 1 && App.LastCommit == App.Tracker.Word, "deferred Enter commits only fresh verified prefix")
App.ReleaseEnter()

App.Begin(), App.OnChar(0, "x"), App.Action(bindings["+tab"])
App.Before := App.Tracker.Word, App.Refresh()
Assert(App.Selected = 9 && App.Expanded, "deferred Shift Tab selects last fresh candidate")
for reason in ["context", "ime", "focus", "policy", "expired"] {
    App.Begin(), App.OnChar(0, "x")
    switch reason {
        case "context": App.ContextKey := "other"
        case "ime": App.Ime.Allowed := false
        case "focus": App.Focused := false
        case "policy": App.Policy.Keys := false
        case "expired": App.LastInputAt -= 351
    }
    Assert(!App.CanIntercept(tab), "deferred Tab refuses unsafe or expired state " reason)
}
App.Begin(), App.OnChar(0, "x"), App.Action(tab)
App.Readable := false
App.Refresh()
Assert(!App.Selected && !App.Visible && !App.QueuedNavigation.Length, "failed fresh read discards queued selection")
App.Begin(), App.OnChar(0, "x"), App.ChangeDuringFocus := true
Assert(!App.CanIntercept(tab), "input during remote focus validation cannot arm stale navigation")
App.Begin(), App.OnChar(0, "x"), App.Action(tab)
App.CanIntercept(enter), App.Action(enter)
App.OnChar(0, "y")
App.Before := App.Tracker.Word, App.Refresh()
Assert(!App.Commits && !App.QueuedAccept && !App.Selected, "further typing cancels pending confirmation")
App.Begin(), App.OnChar(0, "x"), App.Action(tab)
App.Before := App.Tracker.Word
App.Gui.RenderProbe := ObjBindMethod(App, "CanIntercept", enter)
App.Refresh()
Assert(App.Gui.ProbeAllowed, "fresh selection owns Enter during GUI rendering")
App.Gui.RenderProbe := false
App.Begin(), App.OnChar(0, "x"), App.Action(tab)
App.Before := App.Tracker.Word
App.Gui.RenderProbe := ObjBindMethod(App, "Hide")
App.Refresh()
Assert(!App.Visible && !App.Gui.Visible, "cancel during rendering cannot resurrect a popup")
App.Gui.RenderProbe := false
App.Begin(), App.OnChar(0, "x"), App.Action(tab)
App.Before := App.Tracker.Word
App.Gui.RenderProbe := ObjBindMethod(App, "PublishReplacement")
App.Refresh()
Assert(App.Visible && App.Gui.Visible && SubStr(App.Tracker.Word, -1) == "z", "older render cannot hide a newer preview")
App.Begin(), App.OnChar(0, "x")
Assert(!App.CanIntercept(enter), "unselected Enter remains native without a queued Tab")
App.OnChar(0, " ")
Assert(!App.NavigationPending && !App.CanIntercept(tab), "word boundary clears deferred ownership")

for refreshedBeforeAction in [false, true] {
    App.Begin(), App.OnChar(0, "x"), App.Before := App.Tracker.Word
    reads := App.SnapshotCalls
    Assert(tab.Condition.Call("$Tab") && App.SnapshotCalls = reads && App.TabNavigationProof,
        "pending Tab is captured without requesting field text")
    if refreshedBeforeAction
        App.Refresh()
    App.Action(tab, "$Tab")
    if !refreshedBeforeAction {
        Assert(App.QueuedNavigation.Length = 1 && !App.Selected, "captured Tab waits for a new preview")
        App.Refresh()
    }
    Assert(App.Visible && App.Selected = 1 && App.TabSelected && !App.QueuedNavigation.Length,
        "captured Tab selects the new preview on either side of publication")
}
App.Begin(), App.OnChar(0, "x")
Assert(tab.Condition.Call("$Tab"), "first pending generation has an accepted Tab")
App.OnChar(0, "y"), App.Before := App.Tracker.Word
App.Action(tab, "$Tab"), App.Refresh()
Assert(App.Visible && !App.Selected && !App.QueuedNavigation.Length, "older Tab cannot select a later input generation")
App.Begin(), App.OnChar(0, "x"), App.LastInputAt -= 351
Assert(!tab.Condition.Call("$Tab"), "expired pending Tab passes through")

numberBinding := bindings["3"]
for outcome in ["refresh succeeds", "editor read fails", "row disappears"] {
    App.Begin(), App.OnChar(0, "x"), App.Before := App.Tracker.Word
    Assert(!numberBinding.Condition.Call("$3"), "a pending refresh alone cannot claim a digit")
    Assert(tab.Condition.Call("$Tab"), "Tab owns the pending selection")
    App.Action(tab, "$Tab")
    App.OnKeyDown(0, numberBinding.Vk, 0), App.OnChar(0, "3")
    Assert(numberBinding.Condition.Call("$3"), "number after pending Tab is captured")
    App.Action(numberBinding, "$3")
    Assert(App.QueuedNumber && !App.Commits && App.Tracker.Word == "confix", "number awaits a fresh preview without altering the prefix")
    if outcome = "editor read fails"
        App.Readable := false
    if outcome = "row disappears"
        App.Engine.Limit := 1
    App.Refresh()
    Assert(App.Commits = (outcome = "refresh succeeds" ? 1 : 0) && !App.QueuedNumber,
        "deferred number only commits a row on the valid refreshed list: " outcome)
}

; A stale browser selection must not discard the first observed letters.
; No candidate or navigation is available until a fully valid read succeeds.
App.Begin(), App.Reset(), App.Readable := false, App.ReadFailure := "TextChanged"
App.OnChar(0, "c"), App.Refresh()
Assert(App.Tracker.Word == "c" && !App.Visible && !App.Target, "failed first read preserves only observed input")
Assert(!App.CanIntercept(tab) && !App.CanIntercept(enter), "selection retry owns no candidate keys")
App.OnChar(0, "onfi"), App.Before := "confi", App.Refresh()
Assert(App.Tracker.Word == "confi" && !App.Visible, "typing during retry retains complete observed word")
App.Readable := true, App.Refresh()
Assert(App.Visible && App.Tracker.Word == "confi" && App.Target.Field.Before == "confi", "fresh safe snapshot restores complete preview")
App.Begin(), App.Readable := false, App.ReadFailure := "TextChanged", App.Refresh()
App.TextRetryAt -= 351
App.Refresh()
Assert(App.Tracker.Word == "" && !App.Visible && !App.Target, "persistent invalid selection expires after bounded retry")
App.Begin(), App.Readable := false, App.ReadFailure := "UIAReadOnlyOrRange", App.Refresh()
Assert(App.Tracker.Word == "" && !App.Visible, "known readonly field still resets immediately")
App.Begin(), App.Readable := false, App.ReadFailure := "TextChanged", App.Refresh()
App.ContextKey := "other", App.Readable := true, App.Refresh()
Assert(App.Tracker.Word == "" && !App.Visible, "focus change cannot inherit retry text")

App.Begin(), App.Reset(), App.Readable := false, App.ReadFailure := "TextChanged"
App.OnChar(0, "/"), App.Refresh()
Assert(App.Tracker.DateRun == "/" && !App.Visible, "a stale selection does not discard the first date key")
App.OnChar(0, "3"), App.Refresh()
generation := App.Tracker.Generation
Assert(App.Tracker.DateRun == "/3" && !App.Visible && !App.CanIntercept(tab) && !App.CanIntercept(enter),
    "stale Document bounds keep the date observation without taking candidate keys")
App.Before := "/3", App.Readable := true, App.Refresh()
Assert(App.Visible && App.Items[1].DateToken == "/3" && App.ShownGeneration = generation,
    "fresh Document bounds restore the date for that input generation")
for changed in ["timeout", "focus", "ime", "unknown ime", "input"] {
    App.Begin(), App.Reset(), App.Readable := false, App.ReadFailure := "TextChanged"
    App.OnChar(0, "/3"), App.Refresh()
    App.Before := "/3", App.Readable := true
    switch changed {
        case "timeout": App.Readable := false, App.TextRetryAt -= 351
        case "focus": App.ContextKey := "other"
        case "ime": App.Ime.Allowed := false, App.ReadFailure := "NativeIMEPriority"
        case "unknown ime": App.Ime.Allowed := false, App.ReadFailure := "UnknownIME"
        case "input": App.OnChar(0, " ")
    }
    App.Refresh()
    Assert(!App.Visible && !App.CanIntercept(tab) && !App.CanIntercept(enter),
        "date retry cannot restore a candidate after " changed)
    if changed != "unknown ime"
        Assert(App.Tracker.DateRun = "", "obsolete date observation discarded after " changed)
}

App.Begin(), App.Reset(), App.OnChar(0, "/"), App.Before := "/"
reads := App.SnapshotCalls
App.Refresh()
Assert(App.SnapshotCalls = reads + 1 && !App.Visible, "the incomplete date is checked once")
reads := App.SnapshotCalls
Loop 10
    App.Tick()
FileAppend "METRIC no_date_periodic_full_reads=" (App.SnapshotCalls - reads) " ticks=10" Chr(10), "*"
Assert(App.SnapshotCalls = reads && App.Tracker.DateRun == "/", "ten idle ticks after the slash perform no field reads")
App.OnChar(0, "3"), App.Before := "/3", App.Refresh()
Assert(App.SnapshotCalls = reads + 1 && App.Visible && App.Items[1].DateToken == "/3",
    "the next date key resumes field reads and candidates")

App.Begin(), App.Reset(), App.OnChar(0, "/32"), App.Before := "/32", App.Refresh()
reads := App.SnapshotCalls
Loop 10
    App.Tick()
Assert(App.SnapshotCalls = reads && !App.Visible, "an invalid calendar day avoids periodic field reads")
App.NoDateCandidate.Month := "190001"
App.Tick()
Assert(App.SnapshotCalls = reads + 1 && !App.Visible, "a new month rechecks a short date")
reads := App.SnapshotCalls
App.OnKeyDown(0, 8, 0), App.Before := "/3", App.Refresh()
Assert(App.SnapshotCalls = reads + 1 && App.Visible && App.Items[1].DateToken == "/3",
    "Backspace resumes reading and restores a valid date preview")

App.Begin(), App.Reset(), App.OnChar(0, "/"), App.Before := "/", App.Refresh()
reads := App.SnapshotCalls
App.Pending.Push({ContextKey: App.ContextKey})
App.Tick()
Assert(App.SnapshotCalls = reads + 1 && !App.Pending.Length, "pending learning still triggers a field read")
reads := App.SnapshotCalls
App.ContextKey := "other", App.Tick()
Assert(App.SnapshotCalls = reads && App.Tracker.DateRun == "", "the lightweight focus check discards old date tracking")

App.Begin(), App.Reset(), App.OnChar(0, "/3"), App.Before := "/", App.Refresh()
reads := App.SnapshotCalls
App.Before := "/3", App.Tick()
Assert(App.SnapshotCalls = reads + 1 && App.Visible, "unmatched field text can recover on the next periodic read")
App.Begin(), App.Reset(), App.OnChar(0, "/3"), App.Before := "999/3", App.Refresh()
reads := App.SnapshotCalls
App.Before := "/3", App.Tick()
Assert(App.SnapshotCalls = reads + 1 && App.Visible,
    "stale text immediately before a date cannot cache an incorrect negative result")
App.Begin(), App.Reset(), App.OnChar(0, "/3"), App.Before := "/3"
App.Readable := false, App.ReadFailure := "TextChanged", App.Refresh()
reads := App.SnapshotCalls
App.Readable := true, App.Tick()
Assert(App.SnapshotCalls = reads + 1 && App.Visible, "a transient field error is never cached as a negative result")

App.Begin(), App.Reset(), App.Readable := false, App.ReadFailure := "TextChanged", App.RetryIdentity := "editor"
App.OnChar(0, "/"), App.Refresh()
Assert(App.TextRetryTarget.Identity == "editor" && App.Tracker.DateRun == "/" && !App.Visible,
    "a transient UIA range failure keeps the slash for the same editor")
App.OnChar(0, "3"), App.Before := "/3", App.Refresh()
Assert(App.Tracker.DateRun == "/3" && !App.CanIntercept(tab) && !App.CanIntercept(enter),
    "a retry tracks further input but offers no keys before a validated snapshot")
App.Readable := true, App.Refresh()
Assert(App.Visible && !App.TextRetryTarget && App.Items[1].DateToken == "/3",
    "an independently verified read of the same editor restores the date")
for changed in ["window", "editor", "different failed editor", "unsafe", "timeout"] {
    App.Begin(), App.Reset(), App.Readable := false, App.ReadFailure := "TextChanged", App.RetryIdentity := "editor"
    App.OnChar(0, "/3"), App.Refresh()
    App.Before := "/3"
    switch changed {
        case "window": App.ContextKey := "other", App.Readable := true
        case "editor": App.FieldIdentity := "other", App.Readable := true
        case "different failed editor": App.RetryIdentity := "other"
        case "unsafe": App.ReadFailure := "UIAUnsafeField", App.RetryIdentity := ""
        case "timeout": App.TextRetryAt -= 351
    }
    App.Refresh()
    Assert(!App.Visible && !App.TextRetryTarget && App.Tracker.DateRun = "",
        "scoped retry clears its observation after " changed)
    reads := App.SnapshotCalls
    Loop 10
        App.Tick()
    Assert(App.SnapshotCalls = reads, "periodic reads do not increase after retry stops")
}

CheckDateRanking(App, Personal, bindings)
FileAppend "PASS continuation_checks=" Checks " AHK=" A_AhkVersion "`n", "*"
Cleanup()
ExitApp 0

CheckDateRanking(app, user, bindings) {
    global DateFixtureKeys, DateFixtureSendFault
    contextMethod := EacFieldGuard.GetOwnPropDesc("Context")
    EacFieldGuard.DefineProp("Context", {Call: (*) => app.CurrentContext()})
    app.DefineProp("Commit", EacApplication.Prototype.GetOwnPropDesc("Commit"))
    app.NativeField := true, app.User := user
    DateFixtureKeys := "", DateFixtureSendFault := false
    preferred := "md-slash-weekday"
    try {
        PreviewRankedDate(app, "12")
        Assert(app.Items[2].FormatId == preferred && !user.DateFormatCounts().Count, "preview shows the default order without learning")
        expected := "{Backspace 2}{Text}" app.Items[2].Word
        app.Action(bindings["tab"])
        app.Action(bindings["tab"])
        Assert(app.CanIntercept(bindings["enter"]), "selected date owns Enter")
        app.Action(bindings["enter"])
        Assert(DateFixtureKeys == expected && user.DateFormatCounts().Get(preferred, 0) = 1, "committing a date counts once after sending it")

        PreviewRankedDate(app, "/13")
        Assert(app.Items[1].FormatId == preferred, "another date and trigger use the learned order")
        app.Action(bindings["tab"])
        selected := app.Items[1]
        Assert(user.ObserveDateFormat("ymd-hyphen") && user.ObserveDateFormat("ymd-hyphen"), "fixture changes the stored order")
        app.Refresh()
        Assert(app.Selected = 1 && app.Items[1] == selected, "saved counts do not reorder an active selection")
        app.Action(bindings["esc"])
        Assert(!app.Visible && user.DateFormatCounts().Get(preferred, 0) = 1, "cancelling does not learn")

        PreviewRankedDate(app, "11/14")
        Assert(app.Items[1].FormatId == "ymd-hyphen", "the next popup reads the new ranking")
        app.Action(bindings["tab"])
        app.Before := "11/15", DateFixtureKeys := ""
        Assert(!app.Commit() && DateFixtureKeys == "" && user.DateFormatCounts().Get("ymd-hyphen", 0) = 2,
            "a rejected date confirmation neither sends keys nor learns")

        PreviewRankedDate(app, "11/16")
        app.Action(bindings["tab"])
        DateFixtureSendFault := true
        caught := false
        try app.Commit()
        catch as err
            caught := err.Message == "fixture send failed"
        DateFixtureSendFault := false
        Assert(caught && !app.Sending && user.DateFormatCounts().Get("ymd-hyphen", 0) = 2, "a failed send does not learn")

        PreviewRankedDate(app, "11/17", false)
        expected := "{Backspace 5}{Text}" app.Items[1].Word
        app.Action(bindings["tab"])
        Assert(app.Commit() && DateFixtureKeys == expected && user.DateFormatCounts().Get("ymd-hyphen", 0) = 2,
            "learning opt-out uses the saved ranking and does not update it")

        for label in ["test3", "test11", "対応11/20"] {
            PreviewRankedDate(app, label)
            Assert(app.Visible && app.Items[1].FormatId == "ymd-hyphen", "labeled date uses the saved ranking " label)
        }
        PreviewRankedDate(app, "test20261129")
        Assert(app.Visible && app.Items[1].Word == "20261129(日)" && !app.Items[1].ReplaceToken,
            "labeled four-digit year retains the original spelling")
        PreviewRankedDate(app, "test27/10/1")
        Assert(app.Visible && app.Items[1].Word == "2027/10/01(金)" && app.Items[1].ReplaceToken
            && app.Items[2].FormatId == "ymd-hyphen", "labeled two-digit year expands ahead of learned alternatives")
        PreviewRankedDate(app, "test11")
        Assert(app.Items[1].DateToken == "11" && SubStr(app.Items[1].Word, -2) == "11",
            "two digits after an ASCII label alone mean a day this month")
        app.OnChar(0, "/"), app.Before .= "/", app.Refresh()
        Assert(!app.Visible, "incomplete labeled month does not show a day candidate")
        app.OnChar(0, "20"), app.Before .= "20", app.Refresh()
        Assert(app.Visible && app.Items[1].DateToken == "11/20" && SubStr(app.Items[1].Word, 5) == "-11-20",
            "the completed month and day replace the day-only preview")
        expected := "{Backspace 5}{Text}" app.Items[1].Word
        app.Action(bindings["tab"])
        Assert(app.Commit() && DateFixtureKeys == expected, "committing a labeled date replaces only the date portion")

        for text in ["test123", "test32", "test11/32", "https://fixture/test11/20", "folder/test11/20",
            "C:/folder name test11", "test27/2/29", "folder/test27/10/1"] {
            PreviewRankedDate(app, text)
            Assert(!app.Visible || !app.DateCandidate(), "unsafe or invalid labeled date does not show a date " text)
        }
        CheckWeekdayAliases(app, bindings)
        CheckWeekdayRanking(app, user, bindings)
        CheckEmbeddedDateAliases(app, bindings)
        CheckFastNumberedDate(app, bindings)
        CheckAppendedWord(app, bindings)
        CheckAppendedUia(app, bindings)
    } finally {
        EacFieldGuard.DefineProp("Context", contextMethod)
        app.DeleteProp("Commit")
        app.NativeField := false
    }
}

CheckEmbeddedDateAliases(app, bindings) {
    global DateFixtureKeys
    for entry in [["", "kyo", true], ["予定", "kyo", false], ["日本語", "kyo", true], ["→", "kyo", true],
        ["日本語", "today", true], ["（", "today", true], ["=>", "today", true], ["予定：", "ka", false],
        ["予定:", ";d", true], ["（", ";dt", true], ["予定", "kino", true], ["予定", "kinou", true],
        ["", ":t", false, 2], ["時刻", ":t", true, 3], ["→", ":t", true, 6], ["（", ";t", true, 6],
        ["予定", "today", false, 1, "です"], ["（", "today", false, 1, "）"], ["記録", "now", true, 1, "、"],
        ["（", ";dt", true, 1, "）"], ["時刻", ":t", false, 6, "です"],
        ["prefix", ";d", true], ["prefix", ":t", false], ["from", ":kin", true, 1, "to"],
        ["from", ";today", false, 1, "to"]] {
        app.Begin(), app.Reset()
        left := entry[1], token := entry[2]
        if entry[3] && left != ""
            app.OnChar(0, left)
        app.OnChar(0, token)
        app.Before := left token, app.After := entry.Length >= 5 ? entry[5] : " tail"
        app.Refresh()
        Assert(app.Visible && app.Items[1].DateToken == token, "date alias preview " left token)
        selected := entry.Length >= 4 ? entry[4] : 1
        if selected = 6
            Assert(app.Items.Length = 6 && app.CandidateCount() = 5, "time alias initially shows five of six formats")
        expected := "{Backspace " StrLen(token) "}{Text}" app.Items[selected].Word
        DateFixtureKeys := ""
        Loop selected
            app.Action(bindings["tab"])
        if selected = 6
            Assert(app.Selected = 6 && app.CandidateCount() = 6, "Tab can select the sixth time format")
        Assert(app.Commit() && DateFixtureKeys == expected, "date alias replaces its reading and any marker " left token)
    }
    for text in ["testtoday", "test_today", "test-kyo", "www.example.test/→today", "予定Kyo",
        "std::t", "www.example.test/→:t", "https://example/path;kin", "folder/item:kin", "test;KIN"] {
        PreviewRankedDate(app, text, false)
        Assert(!app.Visible || !app.DateCandidate(), "identifier or uppercase text offers no date " text)
    }
    PreviewRankedDate(app, "（kyo", false)
    app.After := "）", app.Refresh()
    app.Action(bindings["tab"])
    Assert(app.Selected = 1, "a closing bracket allows selection of a date alias")
    app.After := "x", DateFixtureKeys := ""
    Assert(!app.Commit() && DateFixtureKeys == "", "changed right boundary prevents a selected alias from being replaced")
}

CheckFastNumberedDate(app, bindings) {
    global DateFixtureKeys
    tab := bindings["tab"], numberBinding := bindings["2"]
    PreviewRankedDate(app, "11/18", false)
    expected := "{Backspace 5}{Text}" app.Items[2].Word
    DateFixtureKeys := ""
    Assert(tab.Condition.Call("$Tab") && numberBinding.Condition.Call("$2"), "typed date owns the digit immediately after Tab")
    app.Action(numberBinding, "$2")
    Assert(DateFixtureKeys == "" && app.QueuedNumber, "date number waits for Tab validation")
    app.Action(tab, "$Tab")
    Assert(DateFixtureKeys == expected && !app.QueuedNumber, "numbered date uses the same validated replacement as Enter")
}

CheckWeekdayAliases(app, bindings) {
    global DateFixtureKeys
    minLength := app.Config.MinLength
    app.Config.MinLength := 3
    try {
        for token in ["getu", "ka", "do", "kin"] {
            PreviewRankedDate(app, token, false)
            Assert(app.Visible && app.Items[1].DateToken == token, "observed alias produces a date preview " token)
            if StrLen(token) < app.Config.MinLength
                Assert(app.Items.Length = 9, "dictionary minimum does not hide date candidates " token)
            Assert(app.CandidateCount() = 5 && RegExMatch(app.Items[2].Word, "^[0-9]{2}/[0-9]{2}\([日月火水木金土]\)$"),
                "month and day with weekday are visible on the initial page " token)
            expected := "{Backspace " StrLen(token) "}{Text}" app.Items[2].Word
            Loop 2
                app.Action(bindings["tab"])
            DateFixtureKeys := ""
            Assert(app.CanIntercept(bindings["enter"]), "selected weekday date owns Enter " token)
            app.Action(bindings["enter"])
            Assert(DateFixtureKeys == expected, "weekday commit replaces the observed token " token)
        }
        PreviewRankedDate(app, "do")
        app.OnChar(0, "g"), app.Before := "dog", app.Refresh()
        Assert(app.Visible && !app.DateCandidate(), "typing beyond a weekday alias returns to word candidates")
    } finally app.Config.MinLength := minLength
}

CheckWeekdayRanking(app, user, bindings) {
    global DateFixtureKeys
    preferred := "md-slash-weekday", legacy := "weekday-md-slash-weekday"
    Loop 3
        Assert(user.ObserveDateFormat(legacy), "fixture seeds legacy weekday history")
    PreviewRankedDate(app, "kin")
    Assert(app.Items[1].FormatId == preferred && user.DateFormatCounts().Get(preferred, 0) = 1,
        "legacy weekday history combines with earlier numerical date use for ranking")
    app.Action(bindings["tab"])
    Assert(app.Selected = 1 && user.DateFormatCounts().Get(preferred, 0) = 1, "selecting a weekday row does not record a use")
    app.Action(bindings["esc"])
    Assert(user.DateFormatCounts().Get(preferred, 0) = 1, "cancelling a weekday selection does not record a use")

    PreviewRankedDate(app, "kin")
    app.Action(bindings["tab"])
    expected := "{Backspace 3}{Text}" app.Items[1].Word
    Assert(app.CanIntercept(bindings["enter"]), "selected weekday candidate can be confirmed")
    app.Action(bindings["enter"])
    Assert(DateFixtureKeys == expected && user.DateFormatCounts().Get(preferred, 0) = 2,
        "successful confirmation counts the weekday format once")

    PreviewRankedDate(app, "tom")
    Assert(app.Items[1].FormatId == preferred, "weekday usage transfers to relative dates")
    app.Action(bindings["tab"])
    Assert(app.Commit() && user.DateFormatCounts().Get(preferred, 0) = 3,
        "confirmations using different date shortcuts share one count")

    PreviewRankedDate(app, "getu", false)
    Assert(app.Items[1].FormatId == preferred, "learning opt-out still uses the saved weekday ranking")
    app.Action(bindings["tab"])
    Assert(app.Commit() && user.DateFormatCounts().Get(preferred, 0) = 3,
        "confirmation with learning disabled does not increment the count")

    PreviewRankedDate(app, "fri")
    app.Action(bindings["tab"])
    app.Before := "friday", DateFixtureKeys := ""
    Assert(!app.Commit() && DateFixtureKeys == "" && user.DateFormatCounts().Get(preferred, 0) = 3,
        "rejected weekday confirmation does not send or count anything")

    PreviewRankedDate(app, "/14")
    Assert(app.Items[1].FormatId == preferred && user.DateFormatCounts().Get(preferred, 0) = 3
        && user.DateFormatCounts().Get(legacy, 0) = 3, "legacy and shared counts are not copied during repeated reads")
}

CheckAppendedWord(app, bindings) {
    global AppendedFixtureText
    app.Begin(), app.Reset()
    app.OnChar(0, "confi"), app.Before := "testconfi", app.After := "確", app.Refresh()
    Assert(app.Visible && app.Target.AppendedWord && app.Items[1].Norm == "confi1", "fresh letters after an existing label are searched")
    app.OnChar(0, "d"), app.Before .= "d"
    app.Action(bindings["tab"])
    Assert(app.CanIntercept(bindings["enter"]), "Enter is armed for the pending appended candidate")
    app.Action(bindings["enter"])
    Assert(app.QueuedAccept, "typing then Tab and Enter can wait for an appended candidate")
    AppendedFixtureText := ""
    app.Refresh()
    Assert(AppendedFixtureText == "1" && app.Tracker.Word == "confid1" && !app.Pending.Length,
        "appended completion sends only the extra text and does not create a learning record")
    app.ReleaseEnter()

    for pair in [["kindconfi", "確"], ["testconfi", "別"], ["testconfi", "x"]] {
        app.Begin(), app.Reset()
        app.OnChar(0, "confi"), app.Before := "testconfi", app.After := "確", app.Refresh()
        app.Action(bindings["tab"])
        app.Before := pair[1], app.After := pair[2], AppendedFixtureText := ""
        Assert(!app.CanIntercept(bindings["tab"]), "changed text cancels appended navigation")
        Assert(!app.Commit() && AppendedFixtureText == "", "changed text cancels appended confirmation")
    }

    app.Begin(), app.Reset()
    app.OnChar(0, "confi"), app.Before := "testconfi", app.Refresh()
    app.OnKeyDown(0, 8, 0), app.Before := "testconf", app.Refresh()
    Assert(app.Visible && app.Target.AppendedWord && app.Items[1].Norm == "conf1", "Backspace refreshes the observed appended word")

    app.Begin(), app.Reset()
    app.OnChar(0, "testconfi"), app.Before := "testconfi", app.Refresh()
    Assert(app.Visible && !app.Target.HasOwnProp("AppendedWord") && app.Items[1].Norm == "testconfi1",
        "a fully observed token uses only the whole prefix")
}

CheckAppendedUia(app, bindings) {
    global AppendedFixtureText
    samePosition := EacUiaFieldProvider.GetOwnPropDesc("SamePosition")
    isFocused := EacUiaFieldProvider.GetOwnPropDesc("IsFocused")
    EacUiaFieldProvider.DefineProp("SamePosition", {Call: (_, a, b) => a.Position = b.Position})
    EacUiaFieldProvider.DefineProp("IsFocused", {Call: (*) => app.Focused})
    app.NativeField := false
    try {
        for changed in ["", "position", "identity"] {
            app.Begin(), app.Reset()
            app.OnChar(0, "confi"), app.Before := "testconfi", app.After := "確", app.Refresh()
            Assert(app.Visible && app.Target.AppendedWord && app.CanIntercept(bindings["tab"]),
                "modeled UIA editor can select an appended candidate")
            app.Action(bindings["tab"])
            if changed = "position"
                app.PositionOffset += 1
            if changed = "identity"
                app.FieldIdentity := "other"
            AppendedFixtureText := ""
            if changed
                Assert(!app.CanIntercept(bindings["tab"]) && !app.Commit() && AppendedFixtureText == "",
                    "modeled UIA " changed " change invalidates the appended candidate")
            else
                Assert(app.Commit() && AppendedFixtureText == "1", "modeled UIA appended commit sends only the suffix")
        }
    } finally {
        EacUiaFieldProvider.DefineProp("SamePosition", samePosition)
        EacUiaFieldProvider.DefineProp("IsFocused", isFocused)
    }
}

PreviewRankedDate(app, token, learning := true) {
    app.Begin(), app.Reset()
    app.Policy.Learning := learning
    app.OnChar(0, token), app.Before := token
    app.Refresh()
}

; Intercept the real commit path's send without generating any OS input.
SendInput(keys) {
    global DateFixtureKeys, DateFixtureSendFault
    if DateFixtureSendFault
        throw Error("fixture send failed")
    DateFixtureKeys := keys
}

SendText(value) {
    global AppendedFixtureText
    AppendedFixtureText := value
}

Assert(condition, description) {
    global Checks
    Checks += 1
    if !condition
        throw Error(description)
}
Find(items, norm) {
    for item in items
        if item.Norm == norm
            return item
    return false
}
Fail(err, *) {
    FileAppend "FAIL " err.Message " at " err.Line "`n" err.Stack, "**"
    Cleanup()
    ExitApp 1
}
Cleanup(*) {
    global App, Engine, Personal, Fixture
    if App
        SetTimer App.RefreshCallback, 0
    if Engine
        Engine.Db.Close(), Engine := false
    if Personal
        Personal.Db.Close(), Personal := false
    loop files Fixture "\*", "F"
        FileDelete A_LoopFileFullPath
    if DirExist(Fixture)
        DirDelete Fixture
}
class ContinuationApp extends EacApplication {
    SnapshotCalls := 0
    NativeField := false
    __New() {
        this.Config := {Enabled: true, InitialCandidates: 5, MaxCandidates: 9, MinLength: 2, DebounceMs: 30,
            AcceptKey: "^!Space", NextKey: "Tab", PreviousKey: "^!Up", CancelKey: "Esc", DirectModifier: "^!"}
        this.Tracker := EacInputTracker(), this.Gui := ContinuationGui(), this.Engine := ContinuationEngine()
        this.User := {DateFormatCounts: (*) => Map()}
        this.Ime := ContinuationIme()
        this.RefreshCallback := (*) => 0
        this.KeyBindings := this.BuildBindings()
        this.Begin()
    }
    Begin() {
        this.ChangeDuringFocus := false
        this.ContextKey := "fixture", this.Focused := true, this.Readable := true
        this.ReadFailure := "Field"
        this.FieldIdentity := "editor", this.RetryIdentity := "", this.PositionOffset := 0
        this.Ime.Allowed := true
        this.Policy := {Enabled: true, Keys: true, ImeStyleKeys: true, Tab: false, Enter: false, Learning: false}
        this.Reset(), this.ReleaseEnter(), this.ReleaseTab()
        this.NumberProof := false, this.NumberLatchedVk := 0
        this.Engine.Limit := 9
        this.EnterActionArmed := false, this.Commits := 0, this.LastCommit := ""
        this.Tracker.Feed("confi", this.ContextKey), this.Before := "confi", this.After := ""
        this.LearningTracker.Reset(), this.LearningTracker.Feed("confi", this.ContextKey)
        this.Refresh()
    }
    CurrentContext() => {Key: this.ContextKey, Hwnd: 1, Focus: 2}
    Snapshot(&retryTarget := false) {
        retryTarget := false
        this.SnapshotCalls += 1
        if !this.Readable || !this.Focused || !this.Ime.Allowed {
            this.SafetyReason := this.ReadFailure
            if this.RetryIdentity != ""
                retryTarget := {Context: this.CurrentContext(), Identity: this.RetryIdentity, Provider: "UIA"}
            return false
        }
        context := this.CurrentContext()
        field := {Before: this.Before, After: this.After, Anchor: {Found: true},
            Position: StrLen(this.Before) + this.PositionOffset}
        if !this.NativeField
            field.Identity := this.FieldIdentity, field.Provider := "UIA"
        return {Context: context, Policy: this.Policy, Ime: this.Ime.GetState(context), Field: field}
    }
    FocusedTarget(field, context) {
        if this.ChangeDuringFocus
            this.Tracker.Generation += 1
        return this.Focused
    }
    Modifiers() => 0
    PublishReplacement() {
        this.Gui.RenderProbe := false
        this.OnChar(0, "z")
        this.Before := this.Tracker.Word
        this.Refresh()
        return true
    }
    Commit() {
        snapshot := this.Snapshot()
        if !snapshot || !EacFieldGuard.Matches(snapshot.Field, this.Tracker.Word) {
            this.Reset()
            return false
        }
        this.Commits += 1, this.LastCommit := this.Tracker.Word
        this.Hide()
        return true
    }
}
class ContinuationIme {
    Allowed := true
    GetState(context) => {Allowed: this.Allowed, Key: "ime", Reason: this.Allowed ? "IMEClosed" : "NativeIMEPriority"}
}
class ContinuationEngine {
    Limit := 9
    Search(prefix) {
        items := []
        loop this.Limit
            items.Push({Norm: prefix A_Index, Word: prefix A_Index, Learned: false})
        return items
    }
}
class ContinuationGui {
    Visible := false
    RenderProbe := false
    ProbeAllowed := false
    Hide() => this.Visible := false
    Show(*) {
        this.Visible := true
        if this.RenderProbe
            this.ProbeAllowed := this.RenderProbe.Call()
    }
}

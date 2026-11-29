#Requires AutoHotkey v2.0+
#SingleInstance Force
#Include Lib\All.ahk

; Local Unicode input; no clipboard, server, elevation or startup registration.
if A_LineFile = A_ScriptFullPath {
SendMode "Input"
; Allow legitimate candidate navigation/repeats, retaining a finite flood guard.
A_HotkeyInterval := 2000
A_MaxHotkeysPerInterval := 300
try DllCall("SetThreadDpiAwarenessContext", "Ptr", -4, "Ptr")
EacStarted := A_TickCount
EacRuntime := EacRuntimeLog(A_ScriptDir "\user")
EacRuntime.Write("start", "ahk=" A_AhkVersion)
OnExit ObjBindMethod(EacRuntime, "OnExit")
EacWatch := EacHangWatch(A_ScriptDir, EacRuntime)
try {
    EacSettings := EacConfig(A_ScriptDir)
    EacApp := EacApplication(EacSettings)
    EacApp.Diagnostics := EacRuntime
    OnError ObjBindMethod(EacApp, "HandleError")
    OnMessage(DllCall("RegisterWindowMessageW", "Str", "EnglishAutocomplete.Diagnostics.v1", "UInt"),
        ObjBindMethod(EacApp, "DiagnosticPacket"))
    EacInitMs := A_TickCount - EacStarted
    A_TrayMenu.Delete()
    A_TrayMenu.Add("有効 / 無効", (*) => EacToggle())
    A_TrayMenu.Add("単語を手動登録", (*) => EacRegister())
    A_TrayMenu.Add("辞書管理画面を開く", (*) => EacOpenDictionaryManager())
    A_TrayMenu.Add("設定を開く", (*) => Run('notepad.exe "' EacSettings.Path '"'))
    A_TrayMenu.Add("設定を再読込", (*) => Reload())
    A_TrayMenu.Add("診断状態", (*) => MsgBox("状態: " (EacSettings.Enabled ? "有効" : "無効")
        "`n学習DB: " (EacApp.User.Enabled ? "利用可能" : EacApp.User.Fault)
        "`n入力欄の判定: " (EacApp.HasOwnProp("SafetyReason") ? EacApp.SafetyReason : "待機")
        "`n" EacApp.Fault "`nハング診断: " EacWatch.Status "`n起動初期化: " EacInitMs " ms"))
    A_TrayMenu.Add("終了", (*) => ExitApp())
    A_IconTip := "英単語の入力補完（Ctrl+Alt+Spaceで確定）"
    try TraySetIcon(A_ScriptDir "\assets\english-autocomplete.ico")
    Persistent
    EacRuntime.Write("ready")
} catch as err {
    EacRuntime.Error(err, "startup")
    FileAppend "EnglishAutocomplete startup failed: " err.Message "`n", "**"
    ExitApp 1
}
}

EacToggle() {
    global EacSettings, EacApp, EacRuntime
    EacSettings.Enabled := !EacSettings.Enabled
    EacRuntime.Write("toggle", "enabled=" EacSettings.Enabled)
    EacApp.Reset()
    A_IconTip := "英単語の入力補完（" (EacSettings.Enabled ? "有効" : "無効") "）"
}

EacRegister() {
    global EacApp
    result := InputBox("登録する単語 (文章・認証情報は登録しないでください)", "EnglishAutocomplete")
    if result.Result = "OK"
        MsgBox EacApp.User.Observe(Trim(result.Value), true) ? "登録しました" : "登録できませんでした"
}

EacOpenDictionaryManager() {
    try Run('"' A_AhkPath '" "' A_ScriptDir '\ManageDictionary.ahk" --gui', A_ScriptDir)
    catch as err
        MsgBox "辞書管理画面を開けませんでした。`n" err.Message, "EnglishAutocomplete", "Iconx"
}

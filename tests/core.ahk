#Requires AutoHotkey v2.0+
#SingleInstance Off
#Include ..\Lib\All.ahk

SetWorkingDir A_ScriptDir
Root := A_ScriptDir "\.."
DirCreate A_ScriptDir "\results"
ResultFile := A_ScriptDir "\results\core.txt"
if FileExist(ResultFile)
    FileDelete ResultFile
OnError TestError
Checks := 0
Fixture := A_ScriptDir "\results\個人辞書-test.db"
for suffix in ["", "-journal", "-wal", "-shm"]
    if FileExist(Fixture suffix)
        FileDelete Fixture suffix
settingsPath := A_ScriptDir "\results\settings.ini"
FileCopy Root "\settings.default.ini", settingsPath, true
Settings := EacConfig(Root, settingsPath)
Assert(Settings.MinLength == 1, "default minimum prefix length")
Assert(Settings.MaxCandidates == 9, "default candidate count")
Assert(Settings.InitialCandidates == 5, "initial visible count")
Assert(Settings.OffsetX = 0 && Settings.OffsetY = 24, "default caret spacing")
Assert(Settings.PromotionCount = 2, "unknown words require two verified uses by default")
StartTime := NowMs()
Personal := EacUserDictionary(Fixture, Settings.PromotionCount)
Assert(Personal.Enabled, "SQLite native Unicode path")
LoadStart := NowMs()
Engine := EacSuggestionEngine(Root "\data\dictionary.db", Settings, Personal)
LoadMs := NowMs() - LoadStart
Assert(Engine.Db.Query("PRAGMA integrity_check")[1][1] == "ok", "dictionary integrity")
Assert(Integer(Engine.Db.Query("SELECT count(*) FROM words")[1][1]) > 100000, "full dictionary shipped")
Assert(Engine.Search("confi").Length == Settings.MaxCandidates, "prefix query returns configured candidate count")
Assert(!HasWord(Engine.Search("teacher"), "teacher's"), "unrequested possessive is omitted")
Assert(HasWord(Engine.Search("teacher'"), "teacher's"), "explicit apostrophe retains possessive completion")
Assert(HasWord(Engine.Search("it'"), "it's"), "contractions remain available")
Assert(!EacUserDictionary.Valid("teacher'", true), "partial apostrophe prefix is never a registerable word")
Assert(!EacSuggestionEngine.ValidPrefix("teacher''"), "repeated apostrophe prefix remains invalid")
Assert(Engine.Search("CONFI")[1].Norm == Engine.Search("confi")[1].Norm, "case insensitive search")
Assert(Engine.Search("zzzzzzzzzzzz").Length == 0, "unknown prefix")
IniWrite 2, settingsPath, "General", "MinLength"
Engine.Config := EacConfig(Root, settingsPath)
Assert(Engine.Config.MinLength = 2 && !Engine.Search("c").Length, "explicit two-letter minimum overrides the default")
Assert(Engine.Search("co").Length = Settings.MaxCandidates, "explicit two-letter minimum permits two-character queries")
IniWrite 0, settingsPath, "General", "MinLength"
Assert(EacConfig(Root, settingsPath).MinLength = 1, "minimum length is clamped to one")
IniDelete settingsPath, "General", "MinLength"
Assert(EacConfig(Root, settingsPath).MinLength = 1, "an omitted minimum defaults to one letter")
Engine.Config := Settings
Assert(Engine.Search("c").Length = Settings.MaxCandidates, "one letter returns a full shortlist by default")
Assert(Engine.Search("C")[1].Norm == Engine.Search("c")[1].Norm, "one-letter search is case insensitive")
for item in Engine.Search("c")
    Assert(SubStr(item.Norm, 1, 1) == "c" && StrLen(item.Norm) > 1, "one-letter prefix boundary")
Assert(!Engine.Search("1").Length && !Engine.Search("ｃ").Length, "single-character word prefix accepts only ASCII letters")
Assert(!EacUserDictionary.Valid("c", true), "a one-letter search does not enable one-letter registration")
Assert(Engine.Search("co").Length == Settings.MaxCandidates, "two characters return configured candidate count")
for item in Engine.Search("co")
    Assert(SubStr(item.Norm, 1, 2) == "co", "two-character prefix boundary")
Assert(Engine.Search("xyz@abc").Length == 0, "invalid input")
for item in Engine.Search("compu")
    Assert(SubStr(item.Norm, 1, 5) == "compu", "prefix boundary")
Assert(EacSuggestionEngine.ApplyCase("computer", "COM") == "COMPUTER", "uppercase suffix")
Assert(EacSuggestionEngine.ApplyCase("computer", "com") == "computer", "lowercase stays lowercase")
Assert(EacSuggestionEngine.ApplyCase("computer", "Com") == "Computer", "titlecase suffix")
Assert(EacSuggestionEngine.ApplyCase("confidence", "C") == "Confidence", "a single capital starts a title-case word")
Assert(EacSuggestionEngine.ApplyCase("OpenAI", "Ope") == "OpenAI", "proper case suffix")
Personal.Observe("MSAN")
Assert(!HasWord(Engine.Search("MS"), "msan"), "one-use unknown word receives no short-prefix promotion")
Personal.Observe("MSAN")
shortRank := WordPosition(Engine.Search("MS"), "msan")
Assert(shortRank > 0 && shortRank <= Settings.InitialCandidates, "two learned uses surface MSAN among first five for MS")
Assert(WordPosition(Engine.Search("ms"), "msan") = shortRank, "short-prefix priority is case insensitive")
Assert(HasWord(Engine.Search("MSA"), "msan") && !HasWord(Engine.Search("MSAN"), "msan"), "specific prefix and exact-word omission are retained")
Personal.Observe("MSATool"), Personal.Observe("MSATool"), Personal.Observe("MSATool")
Assert(WordPosition(Engine.Search("MS"), "msatool") < WordPosition(Engine.Search("MS"), "msan"), "frequency still orders learned personal words")
Personal.Observe("MSManual", true)
Assert(WordPosition(Engine.Search("MS"), "msmanual") < WordPosition(Engine.Search("MS"), "msan"), "manual registration retains higher priority")
Personal.Block("MSAN")
Assert(!HasWord(Engine.Search("MS"), "msan"), "short-prefix priority cannot bypass personal block")
Personal.Delete("MSAN"), Personal.Observe("MSAN"), Personal.Observe("MSAN")
Personal.ResetFrequency()
Assert(!HasWord(Engine.Search("MS"), "msan"), "frequency reset removes automatic short-prefix eligibility")
Assert(HasWord(Engine.Search("MS"), "msmanual"), "frequency reset preserves manual short-prefix candidate")
for word in ["MSAN","MSATool","MSManual"]
    Personal.Delete(word)

Personal.Observe("DASAN")
Assert(!HasWord(Engine.Search("DA"), "dasan"), "one-use DASAN still does not bypass promotion")
Personal.Observe("DASAN")
for prefix in ["DA","DAS","DASA"]
    Assert(WordPosition(Engine.Search(prefix), "dasan") = 1, "learned DASAN stays first as prefix grows " prefix)
savedItBoost := Settings.ITScoreBoost, savedAiBoost := Settings.AIScoreBoost
Settings.ITScoreBoost := 5000, Settings.AIScoreBoost := 5000
Assert(WordPosition(Engine.Search("DA"), "dasan") = 1, "large static technical boosts cannot hide promoted personal word")
Settings.ITScoreBoost := savedItBoost, Settings.AIScoreBoost := savedAiBoost
Personal.Observe("DATool", true)
Assert(WordPosition(Engine.Search("DA"), "datool") < WordPosition(Engine.Search("DA"), "dasan"), "manual tier stays ahead of automatic learning")
Personal.Delete("DATool")
Personal.Observe("DASAN"), Personal.Observe("day")
Assert(WordPosition(Engine.Search("DA"), "dasan") < WordPosition(Engine.Search("DA"), "day"), "one-use common word cannot use base score to outrank promoted unknown")
Personal.Observe("day")
Assert(WordPosition(Engine.Search("DA"), "dasan") < WordPosition(Engine.Search("DA"), "day"), "personal usage wins over static base score within learned tier")
for word in ["DASAN","day"]
    Personal.Delete(word)

Personal.Observe("MyInternalTool")
Assert(!HasWord(Engine.Search("myi"), "myinternaltool"), "unknown once not promoted")
Personal.Observe("MyInternalTool")
Assert(HasWord(Engine.Search("myi"), "myinternaltool"), "unknown promoted after exactly two uses")
Personal.Db.Close()
Personal := EacUserDictionary(Fixture, 3)
Engine.Personal := Personal
Assert(!HasWord(Engine.Search("myi"), "myinternaltool"), "existing two-use row hidden at old threshold")
Personal.Db.Close()
Personal := EacUserDictionary(Fixture)
Engine.Personal := Personal
Assert(HasWord(Engine.Search("myi"), "myinternaltool"), "lower threshold promotes existing two-use row without DB migration")
Assert(Personal.Db.Query("SELECT word FROM personal WHERE norm='myinternaltool'")[1][1] == "MyInternalTool", "CamelCase preserved")
Personal.Observe("myinternaltool")
Assert(Personal.Db.Query("SELECT count(*) FROM personal WHERE norm='myinternaltool'")[1][1] == "1", "normalized duplicates")
Assert(Personal.Db.Query("SELECT word FROM personal WHERE norm='myinternaltool'")[1][1] == "MyInternalTool", "automatic usage preserves learned canonical case")
Assert(Personal.Db.Query("SELECT uses FROM personal WHERE norm='myinternaltool'")[1][1] == "3", "usage increments")
for word in ["OpenAI", "Codex", "getUserInfo", "AutoHotkey", "kubectl", "kustomize", "php-fpm", "config.toml", "snake_case", "Tool2"]
    Assert(Personal.Observe(word, true), "manual technical word " word)
Assert(HasWord(Engine.Search("config.t"), "config.toml"), "dotted manual completion")
Assert(Engine.Search("ope")[1].Word == "OpenAI", "manual ranking boost")
Personal.Observe("OPENAI")
Assert(Personal.Db.Query("SELECT word FROM personal WHERE norm='openai'")[1][1] == "OpenAI", "automatic uppercase preserves manual CamelCase")
Personal.Observe("CONFIDENCE")
Assert(Engine.Search("confidenc")[1].Word == "confidence", "automatic uppercase does not override static spelling")
previousScore := Engine.Search("confidenc")[1].Score
Personal.Observe("confidence")
Assert(Engine.Search("confidenc")[1].Score = previousScore + 100, "known word usage still increases ranking score")
for word in ["name@example.com", "https://example.com", "abc123Secret", "password", "Bearer_abc", "token_abc", "config.toml", "php-fpm"]
    Assert(!Personal.Observe(word), "learning excluded " word)
Personal.Block("OpenAI")
Assert(!Personal.Observe("OpenAI", true), "blocked learning")
Assert(!HasWord(Engine.Search("ope"), "openai"), "blocked suggestion")
Personal.Block("computer")
Assert(!HasWord(Engine.Search("compu"), "computer"), "blocked standard suggestion")
Personal.Delete("OpenAI")
Assert(Personal.Observe("OpenAI", true), "delete unblocks explicit registration")
Personal.ResetFrequency()
Assert(Personal.Db.Query("SELECT uses FROM personal WHERE norm='openai'")[1][1] == "0", "frequency reset")
Personal.Db.Close()
Personal := EacUserDictionary(Fixture, 3)
Engine.Personal := Personal
Assert(Personal.Db.Query("SELECT word FROM personal WHERE norm='openai'")[1][1] == "OpenAI", "SQLite restart persistence")
Assert(HasWord(Engine.Search("ope"), "openai"), "manual survives reset and restart")
Tracker := EacInputTracker()
Tracker.Feed("confi", "1:2")
Assert(Tracker.Word == "confi", "input characters")
Tracker.Backspace()
Assert(Tracker.Word == "conf", "backspace shortens observed prefix for verification")
Tracker.Feed("abc", "1:2")
Tracker.Feed("def", "1:3")
Assert(Tracker.Word == "def", "focus invalidates")
Tracker.Reset()
Assert(Tracker.Feed("name@example.com ", "1:2")[1] == "name@example.com", "email stays one segment")
Tracker.Reset()
Tracker.Feed("compu", "1:2")
Tracker.Word := "computer", Tracker.Learned := true
Assert(Tracker.Feed(" ", "1:2").Length == 0, "completion not learned recursively")
Tracker.Reset()
Loop 20
    Tracker.Feed("abc", "1:2")
Assert(StrLen(Tracker.Word) == 60, "rapid consecutive input")
Tracker.Feed("abcdef", "1:2")
Assert(Tracker.Blocked && Tracker.Word == "", "input size bound")
Tracker.Feed(" ", "1:2")
Assert(!Tracker.Blocked, "boundary releases overlength block")
Assert(EacFieldGuard.Matches({Before: "hello compu", After: " "}, "compu"), "actual prefix match")
Assert(!EacFieldGuard.Matches({Before: "hello compu", After: "ter"}, "compu"), "middle of word refuses")
Assert(!EacFieldGuard.Matches({Before: "user@compu", After: ""}, "compu"), "email prefix refuses")
Assert(!EacFieldGuard.Matches({Before: "other", After: ""}, "compu"), "auto correction mismatch refuses")
Assert(!EacFieldGuard.Matches({Before: "Compu", After: ""}, "compu"), "case-only auto correction mismatch refuses")
Assert(EacFieldGuard.Matches({Before: "computer `r`n", After: ""}, "computer", true), "boundary learning verification")
Assert(!EacFieldGuard.Matches({Before: "computer", After: ""}, "computer", true), "no boundary no learning")
for before in ["testconfi", "予定testconfi", "前の文、testconfi", "label testconfi"]
    Assert(EacFieldGuard.MatchesAppended({Before: before, After: "確"}, "confi"), "verified appended word " before)
for pair in [["testconfi", "X"], ["testconfi", "_"], ["testconfi", "\"], ["https://server/testconfi", ""],
    ["dir/testconfi", ""], ["C:\folder name testconfi", ""], ["user@testconfi", ""],
    ["https://server/x?key=testconfi", ""], ["passwordconfi", ""], ["Authorization: Bearer testconfi", ""],
    ["testConfi", ""], ["test_confi", ""], ["confi", ""], ["123testconfi", ""]]
    Assert(!EacFieldGuard.MatchesAppended({Before: pair[1], After: pair[2]}, "confi"), "reject unsafe appended word " pair[1])
Assert(!EacFieldGuard.MatchesAppended({Before: "testconfi", After: ""}, "testconfi"), "fully observed token is not split")
Assert(!EacFieldGuard.MatchesAppended({Before: "test11", After: ""}, "11"), "numeric text is not an appended word")
clippedLabel := ""
Loop 123
    clippedLabel .= "x"
Assert(!EacFieldGuard.MatchesAppended({Before: clippedLabel "confi", After: ""}, "confi"), "clipped English label is refused")
Assert(EacFieldGuard.ObservedSuffix({Before:"confi",After:""},"iconfi") == "confi", "modal insert command is discarded only against real complete word")
Assert(EacFieldGuard.ObservedSuffix({Before:"hello confi",After:" "},"ciwconfi") == "confi", "multiple consumed commands can precede verified word")
Assert(EacFieldGuard.ObservedSuffix({Before:"c",After:""},"ic") == "c", "one verified character restores tracking before minimum length")
for pair in [["confi","confi"],["conf","confi"],["confi","conf"],["Compu","icompu"],["other","compu"],["","i"],
    ["user@confi","iconfi"],["https://confi","iconfi"],["user_confi","iconfi"],["3confi","iconfi"]]
    Assert(EacFieldGuard.ObservedSuffix({Before:pair[1],After:""},pair[2]) == "", "unverified/stale/corrected/unsafe suffix refused " pair[1])
Assert(EacFieldGuard.ObservedSuffix({Before:"confi",After:"d"},"iconfi") == "", "real text to the right still refuses mid-word completion")
CheckDateTime()
CheckDateFormatUsage()
Assert(Settings.Policy("excel.exe").Enabled && Settings.Policy("excel.exe").Keys, "Excel safe fields can complete without app opt-in")
Assert(Settings.Policy("code.exe").Enabled && Settings.Policy("code.exe").Keys, "VS Code safe fields can complete without app opt-in")
Assert(Settings.Policy("unknown.exe").Enabled && Settings.Policy("unknown.exe").Learning, "unknown app can complete and learn in verified safe fields")
for process in ["notepad.exe", "notepad++.exe", "sakura.exe", "chrome.exe", "brave.exe", "msedge.exe", "chatgpt.exe", "codex.exe"]
    Assert(Settings.Policy(process).Enabled && Settings.Policy(process).Learning, "default supported app learns " process)
Assert(!Settings.Policy("keepass.exe").Enabled && !Settings.Policy("keepass.exe").Learning, "excluded app cannot learn")
IniWrite 0, settingsPath, "app:optout.exe", "Learning"
Assert(!EacConfig(Root, settingsPath).Policy("optout.exe").Learning, "explicit per-app learning opt-out")
IniWrite 0, settingsPath, "app:optout.exe", "Enabled"
Assert(!EacConfig(Root, settingsPath).Policy("optout.exe").Enabled, "explicit per-app completion opt-out")
IniWrite 0, settingsPath, "General", "Learning"
Assert(!EacConfig(Root, settingsPath).Policy("chrome.exe").Learning, "general learning opt-out overrides enabled profile")
IniDelete settingsPath, "General", "Learning"
IniDelete settingsPath, "General", "PromotionCount"
IniDelete settingsPath, "Applications", "DefaultLearning"
IniDelete settingsPath, "Applications", "DefaultEnabled"
fallback := EacConfig(Root, settingsPath)
Assert(fallback.PromotionCount = 2 && fallback.Policy("unknown.exe").Learning && fallback.Policy("unknown.exe").Enabled, "missing INI keys enable verified-field completion and learning")
Assert(Settings.Policy("notepad.exe").Tab == false, "Tab unchanged default")
BrokenPath := A_ScriptDir "\results\broken.db"
if FileExist(BrokenPath)
    FileDelete BrokenPath
FileAppend "not a sqlite database", BrokenPath
Broken := EacUserDictionary(BrokenPath)
Assert(!Broken.Enabled && !Broken.Observe("TestingWord"), "corrupt DB safe stop")
FileDelete BrokenPath
FuturePath := A_ScriptDir "\results\future.db"
futureDb := EacSQLite(FuturePath)
futureDb.Query("PRAGMA user_version=999")
futureDb.Close()
Future := EacUserDictionary(FuturePath)
Assert(!Future.Enabled, "future schema refused")
FileDelete FuturePath
Locker := EacSQLite(Fixture)
Locker.Query("BEGIN EXCLUSIVE")
Assert(!Personal.Observe("LockedDatabaseTest", true) && !Personal.Enabled, "locked DB safe stop")
Locker.Query("ROLLBACK")
Locker.Close()
Personal.Db.Close()
Personal := EacUserDictionary(Fixture, 3)
Engine.Personal := Personal
Prefixes := ["co", "th", "pr", "con", "confi", "compu", "pro", "the", "un", "sta", "ope", "zzz", "config.t", "absolutelylongunknown"]
P95 := SearchP95(Engine, Prefixes)
Assert(P95 < 10, "prefix search P95 under 10ms")
for pair in [["one_letter", StrSplit("abcdefghijklmnopqrstuvwxyz")], ["two_letter", ["co", "th", "pr", "un", "st", "op"]]] {
    shortP95 := SearchP95(Engine, pair[2])
    Assert(shortP95 < 10, pair[1] " prefix search P95 under 10ms")
    Record("METRIC prefix_" pair[1] "_p95_ms=" Round(shortP95, 3) " n=1000 includes SQLite+personal+ranking")
}
memory := Buffer(A_PtrSize == 8 ? 80 : 44, 0)
NumPut "UInt", memory.Size, memory
DllCall "psapi\GetProcessMemoryInfo", "Ptr", DllCall("GetCurrentProcess", "Ptr"), "Ptr", memory, "UInt", memory.Size
WorkingSet := NumGet(memory, A_PtrSize == 8 ? 16 : 12, "UPtr") / 1048576
Record("METRIC dictionary_open_ms=" Round(LoadMs, 3))
Record("METRIC prefix_p95_ms=" Round(P95, 3) " n=1000 includes SQLite+personal+ranking")
Record("METRIC working_set_mb=" Round(WorkingSet, 2) " test_process_after_benchmark")
Record("PASS checks=" Checks " AHK=" A_AhkVersion " OS=" A_OSVersion " x64=" (A_PtrSize == 8))

SearchP95(engine, prefixes) {
    sorted := []
    Loop 1000 {
        prefix := prefixes[Mod(A_Index - 1, prefixes.Length) + 1]
        start := NowMs()
        engine.Search(prefix)
        sample := NowMs() - start
        index := 1
        while index <= sorted.Length && sorted[index] < sample
            index += 1
        sorted.InsertAt(index, sample)
    }
    return sorted[Ceil(sorted.Length * 0.95)]
}
Personal.Db.Close()
Engine.Db.Close()
FileDelete Fixture
ExitApp 0

CheckDateTime() {
    global Engine
    stamp := "20261129143508"
    dayFormats := ["2026/11/29(日)", "11/29(日)", "2026-11-29", "20261129", "2026年11月29日",
        "2026/11/29", "11/29", "2026_11_29", "11_29"]
    timeFormats := ["14:35", "14:35:08", "PM 2:35", "PM 2:35:08", "午後2時35分", "午後2時35分08秒"]
    for entry in [["today", dayFormats], ["kyo", dayFormats], [";d", dayFormats], [":t", timeFormats], [";t", timeFormats],
        ["now", ["14:35", "2026-11-29 14:35", "2026/11/29(日) 14:35", "20261129_1435"]],
        [";dt", ["2026-11-29 14:35", "2026/11/29(日) 14:35", "20261129_1435", "2026-11-29_14-35"]]] {
        items := DateItems(entry[1], stamp)
        Assert(items.Length = entry[2].Length, "date format count " entry[1])
        for n, expected in entry[2]
            Assert(items[n].Word == expected && items[n].ReplaceToken && !items[n].Learned, "date format " entry[1] " " n)
    }
    for entry in [[";t", "000508", "AM 12:05", "午前12時05分"], [":t", "090508", "AM 9:05", "午前9時05分"],
        [":t", "120508", "PM 12:05", "午後12時05分"]] {
        items := DateItems(entry[1], "20261129" entry[2])
        Assert(items[3].Word == entry[3] && items[4].Word == entry[3] ":08"
            && items[5].Word == entry[4] && items[6].Word == entry[4] "08秒", "12-hour time formats " entry[2])
    }
    limited := DateItems(":t", stamp, [], 5)
    Assert(limited.Length = 5 && limited[5].Word == "午後2時35分", "configured limit still caps time formats")
    for token in ["tom", "tomorrow"]
        Assert(DateItems(token, "20261231235959")[1].Word == "2027/01/01(金)", "tomorrow across year " token)
    for token in ["yes", "yesterday"]
        Assert(DateItems(token, "20240301000001")[1].Word == "2024/02/29(木)", "yesterday across leap month " token)
    for index, token in ["sun", "mon", "tue", "wed", "thu", "fri", "sat"] {
        items := DateItems(token, "20261227143508") ; Sunday
        expected := ["2027/01/03(日)", "2026/12/28(月)", "2026/12/29(火)", "2026/12/30(水)",
            "2026/12/31(木)", "2027/01/01(金)", "2027/01/02(土)"][index]
        Assert(items.Length = 9 && items[1].Word == expected && items[1].ReplaceToken && !items[1].Learned,
            "next weekday and ordinary date formats " token)
    }
    Assert(DateItems("wed", "20260908120000")[2].Word == "09/09(水)", "weekday month and day are zero-padded")
    counts := Map("weekday-md-slash-weekday", 3, "md-slash-weekday", 2, "ymd-hyphen", 4, "md-compact", 10)
    for entry in [["kin", "11/20(金)"], ["today", "11/19(木)"], ["/3", "11/03(火)"]] {
        items := DateItems(entry[1], "20261119120000", [], 6, counts)
        Assert(items[1].FormatId == "md-slash-weekday" && items[1].Word == entry[2]
            && items[2].FormatId == "ymd-hyphen" && items[6].FormatId == "md-compact",
            "legacy and shared usage combine within each format group " entry[1])
    }
    for aliases in [["sun", "niti", "nichi"], ["mon", "getu", "getsu"], ["tue", "ka"],
        ["wed", "sui"], ["thu", "moku"], ["fri", "kin"], ["sat", "do"]] {
        expected := DateItems(aliases[1], stamp)
        for index, token in aliases {
            if index = 1
                continue
            items := DateItems(token, stamp)
            Assert(items.Length = expected.Length, "weekday alias format count " token)
            for formatIndex, item in items
                Assert(item.Word == expected[formatIndex].Word && item.DateToken == token && item.ReplaceToken,
                    "weekday alias date and replacement " token)
        }
    }
    december := "20271206143508"
    for entry in [["asu", "12/07(火)"], ["asatte", "12/08(水)"], ["siasatte", "12/09(木)"],
        ["kinou", "12/05(日)"], ["kino", "12/05(日)"], ["ototoi", "12/04(土)"]] {
        items := DateItems(entry[1], december)
        Assert(items.Length = 9 && items[2].Word == entry[2], "relative reading " entry[1])
    }
    Assert(DateItems("asatte", "20261230235959")[1].Word == "2027/01/01(金)"
        && DateItems("ototoi", "20240301000001")[1].Word == "2024/02/28(水)", "relative readings cross calendar boundaries")
    shared := ["2027/12/07(火)", "12/07(火)", "2027-12-07", "20271207", "2027年12月7日",
        "2027/12/07", "12/07", "2027_12_07", "12_07", "1207"]
    for token in ["tom", "ka", "7", "/7", "12/7", "2027/12/7"] {
        ; Test generation of all ten formats before applying the configured limit (at most nine).
        items := DateItems(token, december, [], 11)
        offset := token == "2027/12/7" ? 1 : 0
        Assert(items.Length = shared.Length + offset, "shared format count " token)
        for index, expected in shared
            Assert(items[index + offset].Word == expected, "common date format and order " token " " index)
    }
    Assert(DateItems("mon", "20261228235959")[1].Word == "2027/01/04(月)", "same weekday means seven days later")
    Assert(DateItems("thu", "20240227235959")[1].Word == "2024/02/29(木)", "next weekday across leap day")
    for token in ["Mon", "Getu", "monday", "dog", "kata", "Asu", "asattex", "otot"]
        Assert(!DateItems(token, stamp).Length, "date shortcuts require exact lowercase " token)
    for entry in [["1", "2026/11/01(日)"], ["10", "2026/11/10(火)"], ["29", "2026/11/29(日)"],
        ["/29", "2026/11/29(日)"], ["10/5", "2026/10/05(月)"], ["2026-1-5", "2026-1-5(月)", false],
        ["2024/2/29", "2024/2/29(木)", false], ["20261129", "20261129(日)", false]] {
        items := DateItems(entry[1], stamp)
        item := items[1]
        Assert(item.Word == entry[2] && item.TypedDate && !item.Learned
            && item.ReplaceToken = (entry.Length = 2), "typed date " entry[1])
        if entry.Length = 3
            Assert(items.Length = 9 && items[2].ReplaceToken, "date with a year offers both append and replace " entry[1])
    }
    items := DateItems("2027/12/07", december)
    Assert(items[1].Word == shared[1] && !items[1].ReplaceToken && items[1].FormatId == "ymd-slash-weekday",
        "deduplicated format can append and learn the shared style")
    for index, item in items
        Assert(item.Word != "2027/12/07" && (index = 1 || item.Word != shared[1]), "skip duplicate and unchanged full date")
    shortFormats := ["2026/11/03(火)", "11/03(火)", "2026-11-03", "20261103", "2026年11月3日",
        "2026/11/03", "11/03", "2026_11_03", "11_03", "1103"]
    for token in ["3", "03", "/3", "/03", "11/3"] {
        items := DateItems(token, stamp)
        Assert(items.Length = 9, "short date format count " token)
        for index, item in items {
            Assert(item.Word == shortFormats[index] && item.DateToken == token && item.TypedDate
                && item.ReplaceToken && !item.Learned, "short date format " token " " index)
        }
    }
    for limit in [1, 2, 3, 4, 5, 9] {
        items := DateItems("11/03", stamp, [], limit)
        Assert(items.Length = limit, "short date count without identical candidate and limit " limit)
        for index, item in items
            Assert(item.Word == shortFormats[index + (index >= 7)], "short date order with limit " limit " " index)
    }
    Assert(DateItems("12", "20261203143508")[2].Word == "12/12(土)", "month and day with weekday ranks second")
    yearEnd := "20261211143508"
    for entry in [["3/4", "2026/03/04"], ["12/1", "2026/12/01"], ["27/3/4", "2027/03/04"],
        ["27/2/1", "2027/02/01"], ["12/1/2", "2012/01/02"], ["00/2/29", "2000/02/29"],
        ["24/2/29", "2024/02/29"], ["99/12/31", "2099/12/31"]] {
        item := DateItems(entry[1], yearEnd)[1]
        Assert(SubStr(item.Word, 1, 10) == entry[2] && item.ReplaceToken, "resolved full year " entry[1])
    }
    items := DateItems("27/10/1", yearEnd, [], 9, Map("md-slash-weekday", 10, "ymd-hyphen", 5))
    Assert(items.Length = 9 && items[1].Word == "2027/10/01(金)" && items[1].FormatId == "ymd-slash-weekday"
        && items[1].ReplaceToken && items[2].Word == "10/01(金)" && items[3].Word == "2027-10-01",
        "two-digit year leads with the full year and preserves the remaining learned order")
    for index, item in items
        Assert(index = 1 || item.Word != items[1].Word, "do not duplicate the promoted full year")
    counts := Map("md-slash", 9, "ymd-compact", 3, "ymd-hyphen", 2, "md-slash-weekday", 2)
    items := DateItems("11/03", stamp, [], 6, counts)
    Assert(items.Length = 6 && items[1].Word == "20261103" && items[2].Word == "11/03(火)"
        && items[3].Word == "2026-11-03" && items[6].Word == "2026/11/03",
        "date counts rank within groups before the limit, skip identical text and keep the default tie order")
    learned := Map("md-slash-weekday", 1)
    Assert(DateItems("/12", "20261203143508", [], 1, learned)[1].Word == "12/12(土)"
        && DateItems("12/13", "20261203143508", [], 1, learned)[1].Word == "12/13(日)",
        "one format ID ranks different dates from both short input forms")
    ids := Map()
    for item in DateItems("3", stamp, [], 10)
        ids[item.FormatId] := true
    Assert(ids.Count = 10 && DateItems("today", stamp, [], 1, counts)[1].FormatId == "ymd-compact"
        && !DateItems("2026-11-03", stamp, [], 1, counts)[1].HasOwnProp("FormatId"),
        "shared dates have distinct format IDs and the original nonstandard append has none")
    for token in ["0", "32", "31", "/", "/0", "/31", "/32", "10/", "10/50", "13/1", "2/29", "1900/02/29", "2026/11-29",
        "27/2/29", "27/13/1", "27/10/", "27-10-1", "27/10-1", "7/10/1", "271001",
        "202611299", "2026/11/29(日)", "https://example/2026/11/29", "YES", "yest", "Kyo", ";D", ";date"]
        Assert(!DateItems(token, stamp).Length, "invalid or incomplete date " token)
    Assert(DateItems("/30", stamp)[1].Word == "2026/11/30(月)", "last day of the current month")
    Assert(DateItems("/29", "20240229143508")[1].Word == "2024/02/29(木)", "slash day valid in leap month")
    Assert(!DateItems("/29", "20260228143508").Length, "slash day invalid in a common February")
    Assert(DateItems("2/29", "20240229143508")[1].Word == "2024/02/29(木)", "short leap day valid this year")
    words := Engine.Search("ka")
    Assert(words.Length, "dictionary candidates exist for ka")
    for limit in [1, 2, 3, 4, 5, 9] {
        initial := Min(limit, 5)
        dates := DateItems("ka", december, words, limit, false, initial)
        Assert(dates.Length = limit && dates[1].Word == shared[1], "date first with candidate limit " limit)
        if limit > 1
            Assert(dates[initial] = words[1], "dictionary candidate appears in the initial rows " limit)
    }
    dates := DateItems("ka", december, words, 9, false, 5)
    Assert(dates[6].Word == shared[5] && dates[9].Word == shared[8], "remaining dates stay ordered after the dictionary row")
    dates := DateItems("ka", december, words, 3, false, 1)
    Assert(dates[1].Word == shared[1] && dates[3] = words[1], "one initial row shows the first date before expansion")
    for entry in [["date 29", " ", "29"], ["予定：3", "、", "3"], ["label:3", "。", "3"],
        ["予定3", "", "3"], ["かな03", "、", "03"], ["スケジュールー29", "）", "29"],
        ["予定3", "件", "3"], ["予定/03", "か", "/03"], ["対応11/20", "ま", "11/20"],
        ["予定20261129", "確", "20261129"], ["予定2026-11-29", "カ", "2026-11-29"],
        ["予定2026/11/29", "確", "2026/11/29"], ["予定3", "「", "3"], ["予定3", "・", "3"],
        ["test3", "", "3"], ["test11", "。", "11"], ["v2", "", "2"],
        ["test11/20", "", "11/20"], ["対応11/20", "】", "11/20"],
        ["（11/3", "）", "11/3"], ["prefix;29", "", "29"], ["abc/3", "", "/3"], ["予定/3", "】", "/3"],
        ["2026/12/03(/3", "", "/3"], ["2026/12/03（/3", "）", "/3"], ["abc2026/12/03(/3", "", "/3"],
        ["予定：2026/12/03(/3", "", "/3"], ["11/3(/3", "", "/3"], ["=>11", "", "11"],
        ["変更前->11/3", "）", "11/3"], ["候補→/11", "", "/11"], ["再調整⇒20261129", "", "20261129"],
        ["予定,11", "、", "11"], ["予定，11", "、", "11"], ["test3", "x", "3"],
        ["test11/20", "x", "11/20"], ["from27/10/1", "to", "27/10/1"]]
        Assert(EacDateTimeSuggestions.Matches({Before: entry[1], After: entry[2]}, entry[3], true),
            "numeric date matches context " entry[1] entry[2])
    for entry in [["https://example/29", "", "/29"], ["www.example.com/3", "", "/3"], ["C:/3", "", "/3"],
        ["C:3", "", "3"], ["file:/3", "", "/3"],
        ["\\server\share/3", "", "/3"], ["./folder/3", "", "/3"], ["nested/folder/3", "", "/3"],
        ["https://example/2026/12/03(/3", "", "/3"], ["C:/2026/12/03(/3", "", "/3"],
        ["C:/folder name 2026/12/03(/3", "", "/3"], ["\\server\share/2026/12/03（/3", "", "/3"],
        ["nested/folder(/3", "", "/3"], ["nested/2026/12/03(/3", "", "/3"], ["2026/12/03(folder/3", "", "/3"],
        ["2026/02/29(/3", "", "/3"],
        ["test123", "", "23"], ["test11", "0", "11"], ["test3", "x1", "3"], ["test11/20", "x.com", "11/20"],
        ["test27/10/1", "x/path", "27/10/1"], ["test27/10/1", "example@host", "27/10/1"],
        ["https://example/test11", "", "11"], ["C:/folder name test3", "", "3"],
        ["nested/test11/20", "", "11/20"], ["./test11/20", "", "11/20"], ["www.exampletest11", "", "11"],
        ["mail@example27/10/1", "", "27/10/1"], ["folder.test27/10/1", "", "27/10/1"],
        ["nested/test27/10/1", "", "27/10/1"], ["C:/folder name test/3", "", "/3"],
        ["予定3", "９", "3"], ["予定3", "_", "3"],
        ["予定3", "．", "3"], ["予定3", "%", "3"], ["予定3", "\", "3"],
        ["nested/予定3", "件", "3"], ["nested/予定20261129", "確", "20261129"],
        ["https://example/予定3", "", "3"], ["C:/folder name予定3", "", "3"],
        ["12:3", "", "3"], ["１２：3", "", "3"], ["113", "", "3"],
        ["3.3", "", "3"], ["1,11", "", "11"], ["１，11", "", "11"], ["11", ",", "11"], ["11", "，", "11"],
        ["abc>11", "", "11"], ["https://example/=>11", "", "11"], ["C:/folder name=>11", "", "11"],
        ["C:/folder name,11", "", "11"], ["203", "", "/3"], ["2026/11/29", "(", "2026/11/29"],
        ["2026/11/29", "（", "2026/11/29"], ["29", "1", "29"], ["29", "/", "29"]]
        Assert(!EacDateTimeSuggestions.Matches({Before: entry[1], After: entry[2]}, entry[3], true),
            "numeric date refuses adjoining text " entry[1] entry[2])
    for token in ["3", "/3", "11/20", "27/10/1", "2026/11/29", "2026-11-29", "20261129"] {
        field := {Before: "test" token, After: "確認"}
        Assert(EacDateTimeSuggestions.Matches(field, token, true, &label) && label == "test",
            "all numerical dates can follow an existing ASCII label " token)
    }
    for left in ["", "予定 ", "予定", "（", "=>", "→", "予定:", "予定，"]
        Assert(EacDateTimeSuggestions.Matches({Before: left "today", After: " tail"}, "today", false),
            "relative date accepts a preceding boundary " left)
    for left in ["test", "test_", "test-", "test.", "std::", "https://example/→", "C:/folder name予定"]
        Assert(!EacDateTimeSuggestions.Matches({Before: left "today", After: ""}, "today", false),
            "relative date refuses a preceding identifier or path " left)
    for right in ["です", "確認", "）", "」", "、次へ", "。", "→次", " "]
        Assert(EacDateTimeSuggestions.Matches({Before: "（today", After: right}, "today", false),
            "relative date accepts a prose boundary on the right " right)
    for right in ["x", "1", "１", "_name", "-value", ".example", "@example", "/path", "://example"]
        Assert(!EacDateTimeSuggestions.Matches({Before: "（today", After: right}, "today", false),
            "relative date refuses an identifier or URL continuation on the right " right)
    for token in [";kin", ":kin", ";today", ":kyo", ";now", ";d", ":t"] {
        Assert(DateItems(token, stamp).Length && EacDateTimeSuggestions.Matches({Before: "from" token, After: "to"}, token, false),
            "a marked alias can replace its marker between English words " token)
    }
    for left in ["https://example/test", "C:/folder name test", "folder/test", "name@example", "std:"]
        Assert(!EacDateTimeSuggestions.Matches({Before: left ":kin", After: "to"}, ":kin", false),
            "marking an alias retains the left path and identifier guards")
    for right in ["12", "x2", "tail.com", "tail/path", "tail_name"]
        Assert(!EacDateTimeSuggestions.Matches({Before: "from;kin", After: right}, ";kin", false),
            "marking an alias retains the right numeric and path guards")
    Assert(EacDateTimeSuggestions.ObservedAliasToken({Before: "from:kin"}, "kin") == ":kin"
        && EacDateTimeSuggestions.ObservedAliasToken({Before: "from;kin"}, ";kin") == ";kin"
        && EacDateTimeSuggestions.ObservedAliasToken({Before: "from;kin"}, "in") == ""
        && EacDateTimeSuggestions.ObservedAliasToken({Before: "fromkin"}, "kin") == "",
        "an existing marker is usable only with the complete newly observed reading")
    Assert(EacDateTimeSuggestions.ObservedTypedToken({Before: "（/03", After: "）"}, "3") == "/03",
        "a numeric suffix can restore the preceding slash and zero")
    Assert(EacDateTimeSuggestions.ObservedTypedToken({Before: "11/3", After: ""}, "3") == "11/3",
        "a numeric suffix restores the month rather than falling back to the day")
    Assert(EacDateTimeSuggestions.ObservedTypedToken({Before: "2026/11-3", After: ""}, "3") == "2026/11-3",
        "restoration keeps the full invalid run for date validation")
    Assert(EacDateTimeSuggestions.ObservedTypedToken({Before: "/3", After: ""}, "4") == ""
        && EacDateTimeSuggestions.ObservedTypedToken({Before: "/3", After: ""}, "") == "",
        "restoration requires matching observed text")
    tracker := EacInputTracker()
    tracker.Feed(";d", "date")
    Assert(tracker.Word == ";d", "dedicated date shortcut is tracked")
    tracker.Feed("t", "date")
    Assert(tracker.Word == ";dt", "longer dedicated shortcut keeps the entire token")
    tracker.Reset()
    tracker.Feed("text;d", "date")
    Assert(tracker.Blocked, "semicolon in an existing word still ends ordinary word tracking")
    Assert(EacDateTimeSuggestions.AliasToken(tracker.DateAliasTail) == ";d"
        && EacDateTimeSuggestions.Matches({Before: "text;d", After: ""}, ";d", false),
        "the tracked semicolon is an explicit date boundary")
    tracker.Feed("（kyox", "date")
    tracker.Backspace()
    Assert(EacDateTimeSuggestions.AliasToken(tracker.DateAliasTail) == "kyo",
        "date alias tracking keeps the observed letters after punctuation and Backspace")
    tracker.Reset()
    tracker.Feed("text;d", "date")
    tracker.Feed("（/31", "date")
    Assert(tracker.Blocked && tracker.DateRun == "/31", "numeric tracking continues when word tracking is blocked")
    tracker.Backspace()
    Assert(tracker.Blocked && tracker.DateRun == "/3", "backspace shortens a date within blocked word tracking")
    tracker.Feed(" ", "date")
    Assert(tracker.DateRun = "", "a separator clears the numeric run")
    tracker.Feed("12345678901234567890", "date")
    Assert(StrLen(tracker.DateRun) = 11 && !EacDateTimeSuggestions.Describe(tracker.DateRun),
        "long numeric runs cannot become short dates")
    tracker.Feed("/3", "different context")
    Assert(tracker.DateRun == "/3", "numeric tracking resets on a context change")
    tracker.Feed("x ", "different context")
    Assert(tracker.DateRun = "", "non-date characters hide the numeric run")
    tracker.Backspace()
    Assert(tracker.DateRun = "", "deleting only a separator does not restore an obscured date")
    tracker.Backspace()
    Assert(tracker.DateRun == "/3", "deleting the rest of the suffix restores the observed numeric run")
    tracker.Feed("x", "new context")
    tracker.Backspace()
    Assert(tracker.DateRun = "", "backspace cannot recover date observations from a different context")
}

CheckDateFormatUsage() {
    path := A_ScriptDir "\results\date-formats-v1.db"
    if FileExist(path)
        FileDelete path
    db := EacSQLite(path), user := false, locker := false
    try {
        db.Query("CREATE TABLE personal(norm TEXT PRIMARY KEY, word TEXT NOT NULL, uses INTEGER NOT NULL DEFAULT 0, last_used INTEGER NOT NULL DEFAULT 0, manual INTEGER NOT NULL DEFAULT 0, blocked INTEGER NOT NULL DEFAULT 0) WITHOUT ROWID")
        db.Query("INSERT INTO personal(norm,word,uses,manual) VALUES('legacyword','LegacyWord',7,1)")
        db.Query("PRAGMA user_version=1")
        db.Close()
        user := EacUserDictionary(path)
        Assert(user.Enabled && user.Find("legacy")[1][3] == "7" && user.DateFormatCounts().Count = 0,
            "opening a version 1 database adds date usage and preserves personal words")
        Assert(user.ObserveDateFormat("md-slash-weekday") && user.ObserveDateFormat("md-slash-weekday")
            && user.ObserveDateFormat("ymd-compact"), "format counts are stored independently")
        Assert(user.ObserveDateFormat("weekday-md-slash-weekday"), "weekday count can be added to an existing database schema")
        user.Db.Close()
        user := EacUserDictionary(path)
        counts := user.DateFormatCounts()
        Assert(counts.Count = 3 && counts["md-slash-weekday"] = 2 && counts["ymd-compact"] = 1
            && counts["weekday-md-slash-weekday"] = 1, "both groups of format counts survive reopening the database")
        locker := EacSQLite(path)
        locker.Query("BEGIN EXCLUSIVE")
        Assert(user.DateFormatCounts().Count = 0 && !user.ObserveDateFormat("md-slash-weekday"),
            "a locked database falls back and does not report recording usage")
        locker.Query("ROLLBACK")
        Assert(user.DateFormatCounts()["md-slash-weekday"] = 2, "failed recording leaves the stored count unchanged")
        user.ResetFrequency()
        Assert(user.DateFormatCounts().Count = 3, "word frequency reset retains both groups of date format counts")
        user.Clear()
        Assert(user.DateFormatCounts().Count = 0 && !user.Find("legacy").Length, "full reset removes words and date format counts")
    } finally {
        if locker
            locker.Close()
        if user
            user.Db.Close()
        db.Close()
        FileDelete path
    }
}

DateItems(token, stamp, words := unset, limit := 9, counts := false, initial := 0) {
    date := EacDateTimeSuggestions.Describe(token)
    return date ? EacDateTimeSuggestions.Candidates(date, token, stamp, words ?? [], limit, counts, initial) : []
}

Assert(condition, description) {
    global Checks
    Checks += 1
    if !condition
        throw Error("FAIL " description)
}

HasWord(items, norm) {
    for item in items
        if item.Norm == norm
            return true
    return false
}

WordPosition(items, norm) {
    for item in items
        if item.Norm == norm
            return A_Index
    return 0
}

NowMs() {
    static frequency := 0
    if !frequency
        DllCall "QueryPerformanceFrequency", "Int64*", &frequency
    DllCall "QueryPerformanceCounter", "Int64*", &counter := 0
    return counter * 1000 / frequency
}

Record(message) {
    global ResultFile
    FileAppend message "`n", ResultFile, "UTF-8"
    FileAppend message "`n", "*", "UTF-8"
}

TestError(err, *) {
    Record("FAIL " err.Message " at " err.File ":" err.Line " " err.Stack)
    ExitApp 1
}

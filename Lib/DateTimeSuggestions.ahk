#Requires AutoHotkey v2.0+

class EacDateTimeSuggestions {
    static RightContextLimit := 32
    static Weekdays := Map(
        "sun", 1, "niti", 1, "nichi", 1,
        "mon", 2, "getu", 2, "getsu", 2,
        "tue", 3, "ka", 3,
        "wed", 4, "sui", 4,
        "thu", 5, "moku", 5,
        "fri", 6, "kin", 6,
        "sat", 7, "do", 7)

    static Describe(token) {
        if token != "" && token == StrLower(token) {
            switch token {
                case ";d": return {Kind: "Day", Offset: 0}
                case ";t", ":t": return {Kind: "Time"}
                case ";dt": return {Kind: "DateTime"}
            }
            alias := this.IsMarkedAlias(token) ? SubStr(token, 2) : token
            switch alias {
                case "today", "kyo": return {Kind: "Day", Offset: 0}
                case "tom", "tomorrow", "asu": return {Kind: "Day", Offset: 1}
                case "asatte": return {Kind: "Day", Offset: 2}
                case "siasatte": return {Kind: "Day", Offset: 3}
                case "yes", "yesterday", "kinou", "kino": return {Kind: "Day", Offset: -1}
                case "ototoi": return {Kind: "Day", Offset: -2}
                case "now": return {Kind: "Now"}
            }
            if this.Weekdays.Has(alias)
                return {Kind: "Weekday", Day: this.Weekdays[alias]}
        }
        if RegExMatch(token, "^/([0-9]{1,2})\z", &date)
            return {Kind: "Typed", Year: 0, Month: 0, Day: Integer(date[1]), Short: true, DayOnly: true}
        if !RegExMatch(token, "^[0-9]")
            return false
        if RegExMatch(token, "^([0-9]{4})([/-])([0-9]{1,2})\2([0-9]{1,2})\z", &date)
            return {Kind: "Typed", Year: Integer(date[1]), Month: Integer(date[3]), Day: Integer(date[4])}
        if RegExMatch(token, "^([0-9]{4})([0-9]{2})([0-9]{2})\z", &date)
            return {Kind: "Typed", Year: Integer(date[1]), Month: Integer(date[2]), Day: Integer(date[3])}
        if RegExMatch(token, "^([0-9]{2})/([0-9]{1,2})/([0-9]{1,2})\z", &date)
            return {Kind: "Typed", Year: 2000 + Integer(date[1]), Month: Integer(date[2]), Day: Integer(date[3]), TwoDigitYear: true}
        if RegExMatch(token, "^([0-9]{1,2})/([0-9]{1,2})\z", &date)
            return {Kind: "Typed", Year: 0, Month: Integer(date[1]), Day: Integer(date[2]), Short: true}
        if RegExMatch(token, "^[0-9]{1,2}\z")
            return {Kind: "Typed", Year: 0, Month: 0, Day: Integer(token), Short: true, DayOnly: true}
        return false
    }

    static AliasToken(observed) =>
        RegExMatch(observed, "[;:]?[A-Za-z]+\z", &alias) ? alias[0] : ""

    static IsMarkedAlias(token) => RegExMatch(token, "^[;:]")

    static ObservedAliasToken(field, observed) {
        if !field
            return ""
        alias := this.AliasToken(observed)
        actual := this.AliasToken(field.Before)
        ; The marker may already be in the field, but the whole reading must
        ; have been entered. Do not infer an alias from part of an English word.
        if actual == alias || (this.IsMarkedAlias(actual) && SubStr(actual, 2) == alias)
            return actual
        return ""
    }

    static PlainAsciiAfter(after) {
        ; A word must end inside the captured text, or at the end of a shorter
        ; snapshot. Keep addresses, filenames and digit suffixes out.
        return (StrLen(after) < this.RightContextLimit && RegExMatch(after, "^[A-Za-z]+\z"))
            || RegExMatch(after, "^[A-Za-z]+[\s\p{Han}\p{Hiragana}\p{Katakana}々ー\p{Pe}\p{Pf}、。！？；，・,;!→⇒〜～]")
    }

    static ObservedTypedToken(field, observed) {
        if !field || observed = "" || !RegExMatch(field.Before, "[0-9/-]+\z", &run)
            return ""
        ; Navigation can clear the input hook's prefix. Accept only the whole
        ; run ending in the exact observed text, then apply the date guards.
        token := run[0]
        return SubStr(token, -StrLen(observed)) == observed ? token : ""
    }

    static Matches(field, token, typed, &label := "") {
        if typed
            return this.MatchesTyped(field, token, &label)
        if !field || token = ""
            return false
        after := SubStr(field.After, 1, 1)
        marked := this.IsMarkedAlias(token)
        if after != "" && !RegExMatch(after, "^[\s\p{Han}\p{Hiragana}\p{Katakana}々ー\p{Pe}\p{Pf}、。！？；：，・,;!→⇒〜～]$")
            && !(marked && this.PlainAsciiAfter(field.After))
            return false
        offset := StrLen(field.Before) - StrLen(token)
        if offset < 0 || !(SubStr(field.Before, offset + 1) == token)
            return false
        left := SubStr(field.Before, 1, offset)
        previous := SubStr(field.Before, offset, 1)
        if marked {
            RegExMatch(left, "[^\r\n]*\z", &line)
            RegExMatch(left, "\S*\z", &segment)
            nearby := segment[0]
            if (StrLen(field.Before) >= 128 && StrLen(nearby) = offset)
                || EacFieldGuard.HasPathMarker(line[0]) || InStr(SubStr(left, -1) SubStr(token, 1, 1), "::")
                || RegExMatch(nearby, "[./@?=&#%\\]")
                return false
            label := nearby
            return true
        }
        if offset = 0 || RegExMatch(previous, "^\s$")
            return true
        ; Japanese text and punctuation can start an alias. Keep separators
        ; used in identifiers, addresses or paths inside their tokens.
        if !RegExMatch(previous, "^[\p{Han}\p{Hiragana}\p{Katakana}々ー\p{P}\p{S}]$")
            || RegExMatch(previous, "^[\p{Pc}./\\@'-]$")
            return false
        RegExMatch(left, "[^\r\n]*\z", &line)
        return !InStr(SubStr(line[0], -2) SubStr(token, 1, 1), "::") && !EacFieldGuard.HasPathMarker(line[0])
    }

    static MatchesTyped(field, token, &label := "") {
        if !field || token = ""
            return false
        offset := StrLen(field.Before) - StrLen(token)
        if offset < 0 || !(SubStr(field.Before, offset + 1) == token)
            return false
        after := SubStr(field.After, 1, 1)
        asciiAfter := this.PlainAsciiAfter(field.After)
        if !asciiAfter && (!EacFieldGuard.IsTokenBoundary(after) || RegExMatch(after, "[\p{N}(（,，．：\\+＋=＝*＊%％‰−－]"))
            return false

        left := SubStr(field.Before, 1, offset)
        RegExMatch(left, "\S*\z", &segment)
        nearby := segment[0]
        ; A clipped segment cannot establish whether it began inside a path.
        if (StrLen(field.Before) >= 128 && StrLen(nearby) = offset)
            || EacFieldGuard.HasPathMarker(nearby token)
            return false
        if asciiAfter {
            RegExMatch(left, "[^\r\n]*\z", &line)
            if EacFieldGuard.HasPathMarker(line[0])
                return false
        }

        if offset = 0
            return true
        previous := SubStr(left, -1)
        ; Recognize a plain label from the editor even when it was entered earlier.
        if RegExMatch(nearby, "^[^./@:?=&#%+\\]*[A-Za-z]\z") {
            RegExMatch(left, "[^\r\n]*\z", &line)
            if EacFieldGuard.HasPathMarker(line[0])
                return false
            label := nearby
            return true
        }
        if SubStr(token, 1, 1) = "/"
            return !RegExMatch(previous, "^[\p{N}-]$")
                && (!InStr(nearby, "/") || this.FollowsParenthesisAfterDate(left, nearby))
        if previous = ":" || previous = "："
            return offset = 1 || !RegExMatch(SubStr(left, -2, 1), "^[\p{N}:：]$")
        if RegExMatch(left, "(?:=>|->|[→⇒]|(?<!\p{N})[,，])\z")
            || (!InStr(nearby, "/") && RegExMatch(previous, "^[\p{Han}\p{Hiragana}\p{Katakana}々ー]$")) {
            ; A drive or UNC path can span whitespace before a label or separator.
            RegExMatch(left, "[^\r\n]*\z", &line)
            return !EacFieldGuard.HasPathMarker(line[0])
        }
        return !!RegExMatch(previous, "^[\s(\[<{;!?、。！？；（［｛〔〈《「『【]$")
    }

    static FollowsParenthesisAfterDate(left, nearby) {
        ; Only slashes belonging to a valid, separately delimited prior date
        ; may precede the opening parenthesis.
        if !RegExMatch(nearby, "^([^/]*?)([0-9]+/[0-9/]+)[(（]\z", &earlier)
            return false
        RegExMatch(left, "[^\r\n]*\z", &line)
        if EacFieldGuard.HasPathMarker(line[0])
            return false ; a Windows path can also extend across spaces
        date := this.Describe(earlier[2])
        text := earlier[1] earlier[2]
        return date && this.TypedStamp(date, A_Now) != ""
            && this.MatchesTyped({Before: text, After: ""}, earlier[2])
    }

    static HasDateFormats(date) => date.Kind = "Typed" || date.Kind = "Day" || date.Kind = "Weekday"

    static Candidates(date, token, now, words, limit, formatCounts := false, initialLimit := 0) {
        typed := date.Kind = "Typed"
        dateFormats := this.HasDateFormats(date)
        formats := []
        if dateFormats {
            stamp := this.DateStamp(date, now)
            if stamp != "" {
                formats := this.DateFormats(stamp, formatCounts)
                if date.HasOwnProp("TwoDigitYear")
                    this.PrioritizeTypedFormat(formats, this.SlashDate(stamp) this.WeekdaySuffix(stamp), true)
                else if typed && !date.HasOwnProp("Short")
                    this.PrioritizeTypedFormat(formats, token this.WeekdaySuffix(stamp))
            }
        } else {
            for value in this.TimeValues(date, now)
                formats.Push({Word: value})
        }
        reserveWord := words.Length && limit > 1
        items := []
        for item in formats {
            if item.Word == token
                continue
            if items.Length >= limit - (reserveWord ? 1 : 0)
                break
            if !item.HasOwnProp("ReplaceToken")
                item.ReplaceToken := true
            item.Translation := typed ? (item.ReplaceToken ? "日付" : "曜日") : "日時"
            item.Learned := false
            item.DateToken := token, item.TypedDate := typed
            items.Push(item)
        }
        ; Keep the first date at row one for the application's date checks.
        wordIndex := 1
        if dateFormats && reserveWord && initialLimit > 1 && items.Length >= initialLimit {
            items.InsertAt(initialLimit, words[wordIndex])
            wordIndex += 1
        }
        while wordIndex <= words.Length && items.Length < limit {
            items.Push(words[wordIndex])
            wordIndex += 1
        }
        return items
    }

    static DateStamp(date, now) {
        if date.Kind = "Typed"
            return this.TypedStamp(date, now)
        offset := date.Kind = "Weekday" ? Mod(date.Day - Integer(FormatTime(now, "WDay")) + 6, 7) + 1 : date.Offset
        return DateAdd(now, offset, "Days")
    }

    static PrioritizeTypedFormat(formats, value, replaceToken := false) {
        original := {Word: value}
        for index, item in formats {
            if item.Word == value {
                original := formats.RemoveAt(index)
                break
            }
        }
        original.ReplaceToken := replaceToken
        formats.InsertAt(1, original)
    }

    static TimeValues(date, now) {
        hour := SubStr(now, 9, 2), minute := SubStr(now, 11, 2)
        time := hour ":" minute
        if date.Kind = "Time" {
            hour24 := Integer(hour)
            hour12 := Mod(hour24 + 11, 12) + 1
            second := SubStr(now, 13, 2)
            periodEnglish := hour24 < 12 ? "AM" : "PM"
            periodJapanese := hour24 < 12 ? "午前" : "午後"
            english := periodEnglish " " hour12 ":" minute
            japanese := periodJapanese hour12 "時" minute "分"
            return [time, time ":" second, english, english ":" second, japanese, japanese second "秒"]
        }
        iso := SubStr(now, 1, 4) "-" SubStr(now, 5, 2) "-" SubStr(now, 7, 2)
        slash := this.SlashDate(now) this.WeekdaySuffix(now)
        compact := SubStr(now, 1, 8) "_" hour minute
        if date.Kind = "Now"
            return [time, iso " " time, slash " " time, compact]
        return [iso " " time, slash " " time, compact, iso "_" hour "-" minute]
    }

    static DateFormats(stamp, counts) {
        slash := this.SlashDate(stamp)
        monthDay := SubStr(slash, 6)
        compact := SubStr(stamp, 1, 8)
        weekday := this.WeekdaySuffix(stamp)
        japanese := SubStr(stamp, 1, 4) "年" Integer(SubStr(stamp, 5, 2)) "月" Integer(SubStr(stamp, 7, 2)) "日"
        basic := [
            {FormatId: "ymd-slash-weekday", Word: slash weekday},
            {FormatId: "md-slash-weekday", Word: monthDay weekday},
            {FormatId: "ymd-hyphen", Word: StrReplace(slash, "/", "-")},
            {FormatId: "ymd-compact", Word: compact},
            {FormatId: "ymd-japanese", Word: japanese}]
        additional := [
            {FormatId: "ymd-slash", Word: slash},
            {FormatId: "md-slash", Word: monthDay},
            {FormatId: "ymd-underscore", Word: StrReplace(slash, "/", "_")},
            {FormatId: "md-underscore", Word: StrReplace(monthDay, "/", "_")},
            {FormatId: "md-compact", Word: SubStr(compact, 5)}]
        formats := this.RankFormats(basic, counts)
        formats.Push(this.RankFormats(additional, counts)*)
        return formats
    }

    static RankFormats(formats, counts) {
        if !counts || !counts.Count
            return formats
        sorted := []
        for item in formats {
            uses := this.FormatUses(counts, item.FormatId)
            index := sorted.Length + 1
            ; Keep the default order when the usage counts are equal.
            while index > 1 && uses > this.FormatUses(counts, sorted[index - 1].FormatId)
                index -= 1
            sorted.InsertAt(index, item)
        }
        return sorted
    }

    ; Rank with legacy weekday counts without copying them into the shared IDs.
    static FormatUses(counts, id) => counts.Get(id, 0) + counts.Get("weekday-" id, 0)

    static TypedStamp(date, now) {
        year := date.HasOwnProp("Short") ? Integer(SubStr(now, 1, 4)) : date.Year
        month := date.HasOwnProp("DayOnly") ? Integer(SubStr(now, 5, 2)) : date.Month
        day := date.Day
        if year < 1601 || year > 9999 || month < 1 || month > 12 || day < 1
            return ""
        days := [31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31][month]
        if month = 2 && Mod(year, 4) = 0 && (Mod(year, 100) != 0 || Mod(year, 400) = 0)
            days += 1
        return day <= days ? Format("{:04}{:02}{:02}000000", year, month, day) : ""
    }

    static SlashDate(stamp) => SubStr(stamp, 1, 4) "/" SubStr(stamp, 5, 2) "/" SubStr(stamp, 7, 2)
    static WeekdaySuffix(stamp) => "(" SubStr("日月火水木金土", Integer(FormatTime(stamp, "WDay")), 1) ")"
}

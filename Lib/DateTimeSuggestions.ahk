#Requires AutoHotkey v2.0+

class EacDateTimeSuggestions {
    static Describe(token) {
        if token != "" && token == StrLower(token) {
            switch token {
                case "today", ";d": return {Kind: "Day", Offset: 0}
                case "tom", "tomorrow": return {Kind: "Day", Offset: 1}
                case "yes", "yesterday": return {Kind: "Day", Offset: -1}
                case "now": return {Kind: "Now"}
                case ";t": return {Kind: "Time"}
                case ";dt": return {Kind: "DateTime"}
            }
        }
        if !RegExMatch(token, "^[0-9]")
            return false
        if RegExMatch(token, "^([0-9]{4})([/-])([0-9]{1,2})\2([0-9]{1,2})\z", &date)
            return {Kind: "Typed", Year: Integer(date[1]), Month: Integer(date[3]), Day: Integer(date[4])}
        if RegExMatch(token, "^([0-9]{4})([0-9]{2})([0-9]{2})\z", &date)
            return {Kind: "Typed", Year: Integer(date[1]), Month: Integer(date[2]), Day: Integer(date[3])}
        if RegExMatch(token, "^([0-9]{1,2})/([0-9]{1,2})\z", &date)
            return {Kind: "Typed", Year: 0, Month: Integer(date[1]), Day: Integer(date[2]), Short: true}
        if RegExMatch(token, "^[0-9]{1,2}\z")
            return {Kind: "Typed", Year: 0, Month: 0, Day: Integer(token), Short: true, DayOnly: true}
        return false
    }

    static Matches(field, token) {
        if !EacFieldGuard.Matches(field, token)
            return false
        offset := StrLen(field.Before) - StrLen(token)
        return (offset = 0 || RegExMatch(SubStr(field.Before, offset, 1), "^\s$"))
            && (field.After = "" || RegExMatch(SubStr(field.After, 1, 1), "^\s$"))
    }

    static Candidates(date, token, now, words, limit) {
        values := this.Values(date, token, now)
        reserveWord := words.Length && limit > 1
        items := []
        for value in values {
            if items.Length >= limit - (reserveWord ? 1 : 0)
                break
            typed := date.Kind = "Typed"
            items.Push({Word: value, Translation: typed ? "曜日" : "日時", Learned: false,
                DateToken: token, TypedDate: typed, ReplaceToken: !typed || date.HasOwnProp("Short")})
        }
        for word in words {
            if items.Length >= limit
                break
            items.Push(word)
        }
        return items
    }

    static Values(date, token, now) {
        if date.Kind = "Typed" {
            stamp := this.TypedStamp(date, now)
            if stamp = ""
                return []
            base := date.HasOwnProp("Short") ? this.SlashDate(stamp) : token
            return [base this.WeekdaySuffix(stamp)]
        }
        if date.Kind = "Day" {
            stamp := DateAdd(now, date.Offset, "Days")
            year := SubStr(stamp, 1, 4), month := SubStr(stamp, 5, 2), day := SubStr(stamp, 7, 2)
            return [this.SlashDate(stamp) this.WeekdaySuffix(stamp), year "-" month "-" day,
                SubStr(stamp, 1, 8), year "年" Integer(month) "月" Integer(day) "日"]
        }
        hour := SubStr(now, 9, 2), minute := SubStr(now, 11, 2)
        time := hour ":" minute
        if date.Kind = "Time"
            return [time, time ":" SubStr(now, 13, 2)]
        iso := SubStr(now, 1, 4) "-" SubStr(now, 5, 2) "-" SubStr(now, 7, 2)
        slash := this.SlashDate(now) this.WeekdaySuffix(now)
        compact := SubStr(now, 1, 8) "_" hour minute
        if date.Kind = "Now"
            return [time, iso " " time, slash " " time, compact]
        return [iso " " time, slash " " time, compact, iso "_" hour "-" minute]
    }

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

#Requires AutoHotkey v2.0+

class EacApplication {
    static TabFocusMaxAge := 650
    Visible := false
    Sending := false
    Selected := 0
    ShownGeneration := -1
    Target := false
    Pending := []
    LearningTracker := EacLearningTracker()
    LearningField := false
    LearningCorrection := false
    EarlyLearningRefresh := false
    Items := []
    Fault := ""
    Diagnostics := false
    InputModifierMask := 0
    LastInputAt := 0
    Navigating := false
    Expanded := false
    CommitCount := 0
    ReconcileCount := 0
    ExcelStart := false
    TextRetryAt := 0
    TextRetryTarget := false
    NoDateCandidate := false
    ImeRecovery := false
    ImeRecoveryPolling := false
    DateNavigationProof := false
    TabNavigationProof := false
    TabValidationProof := false
    TabSelected := false
    TabLatched := false
    TabReleaseSerial := 0
    Accepting := false
    AcceptScopeKey := ""
    EnterLatched := false
    EnterActionArmed := false
    EnterReleaseSerial := 0
    EnterArmedSerial := 0
    ReleaseBindings := []
    MouseBindings := []
    NavigationPending := false
    QueuedNavigation := []
    QueuedAccept := false
    NumberProof := false
    QueuedNumber := false
    NumberLatchedVk := 0
    DeleteLatched := false
    DeleteActionArmed := false
    DeleteReleaseSerial := 0
    DeleteArmedSerial := 0
    DeleteArmedItem := false

    __New(config, start := true) {
        this.Config := config
        this.User := EacUserDictionary(config.DataDirectory "\user.db", config.PromotionCount)
        this.Engine := EacSuggestionEngine(config.Root "\data\dictionary.db", config, this.User)
        this.Tracker := EacInputTracker()
        this.Gui := EacSuggestionGui(config)
        this.Caret := EacCaretProvider(config.CaretMode)
        this.Ime := EacImeStateProvider()
        this.Ime.NativePriority := true ; an open IME owns conversion and its keys
        this.RefreshCallback := ObjBindMethod(this, "Refresh")
        this.TickCallback := ObjBindMethod(this, "Tick")
        this.ImeRecoveryCallback := ObjBindMethod(this, "PollImeRecovery")
        this.KeyBindings := []
        if start
            this.Start()
    }

    Start(watchMouse := true) {
        this.Hook := InputHook("V L0 I1")
        this.Hook.KeyOpt("{All}", "N")
        this.Hook.OnChar := ObjBindMethod(this, "OnChar")
        this.Hook.OnKeyDown := ObjBindMethod(this, "OnKeyDown")
        this.Hook.OnKeyUp := ObjBindMethod(this, "OnKeyUp")
        this.InstallKeys()
        if watchMouse
            this.InstallMouse()
        this.Hook.Start()
        SetTimer this.TickCallback, 400
    }

    Stop() {
        if this.HasOwnProp("Hook")
            this.Hook.Stop()
        SetTimer this.TickCallback, 0
        SetTimer this.RefreshCallback, 0
        SetTimer this.ImeRecoveryCallback, 0
        this.Reset()
        for group in [this.KeyBindings, this.ReleaseBindings, this.MouseBindings] {
            for binding in group {
                if binding.Condition
                    HotIf binding.Condition
                else
                    HotIf
                Hotkey binding.Key, "Off"
            }
        }
        HotIf
        this.EnterLatched := false, this.EnterActionArmed := false, this.Accepting := false
        this.TabLatched := false, this.TabNavigationProof := false
        this.NumberLatchedVk := 0
        this.DeleteLatched := false, this.DeleteActionArmed := false
        this.DeleteArmedItem := false
    }

    CanWatchMouse(*) {
        ; HotIf must gate activation, not just return early from the handler:
        ; every unconditional wheel callback counts toward A_MaxHotkeysPerInterval.
        ; Only cached state is inspected; no focus, IME, SQL, or app-text queries.
        return this.Visible || this.Tracker.Word != "" || this.Tracker.DateTail != "" || this.Tracker.Blocked
            || this.Pending.Length || this.ExcelStart || this.ImeRecovery
    }

    InstallMouse() {
        condition := ObjBindMethod(this, "CanWatchMouse")
        HotIf condition
        try {
            for key in ["~*LButton", "~*RButton", "~*MButton", "~*WheelUp", "~*WheelDown"] {
                handler := ObjBindMethod(this, key = "~*LButton" ? "OnLeftButton" : "Reset")
                Hotkey key, handler, "On"
                this.MouseBindings.Push({Key: key, Condition: condition})
            }
        } finally HotIf
    }

    OnLeftButton(*) {
        item := this.Gui.DeleteAtPointer()
        if item
            this.DeleteLearned(item)
        else
            this.Reset()
    }

    Reset(*) {
        this.ImeRecovery := false
        this.ResetInput()
    }

    ResetInput() {
        this.NavigationPending := false, this.QueuedNavigation := [], this.QueuedAccept := false
        this.InputModifierMask := 0
        this.ExcelStart := false
        this.NoDateCandidate := false
        this.TextRetryTarget := false
        this.ClearSelection()
        this.Visible := false
        this.Gui.Hide()
        this.Tracker.Reset()
        this.ResetLearning()
        this.Items := []
        this.Target := false
    }

    ResetLearning() {
        this.LearningTracker.Reset(), this.Pending := []
        this.LearningField := false, this.LearningCorrection := false, this.EarlyLearningRefresh := false
    }

    Hide() {
        this.NavigationPending := false, this.QueuedNavigation := [], this.QueuedAccept := false
        this.ClearSelection()
        this.Visible := false
        this.Gui.Hide()
    }

    OnChar(hook, text) {
        EacHangWatch.Trace(5)
        if this.Sending || !this.Config.Enabled
            return
        if (this.EnterLatched || this.Accepting) && (text = "`r" || text = "`n" || text = "`r`n")
            return
        ; Some InputHook notifications can precede the hotkey action for the
        ; same key. Candidate-control characters must not finish the prefix.
        dateCandidate := this.DateCandidate()
        if (this.Visible || this.NavigationPending) && this.Target {
            policy := this.Target.Policy
            if (text = "`t" && (policy.ImeStyleKeys || policy.Tab))
                || ((text = "`r" || text = "`n" || text = "`r`n")
                    && ((this.Navigating && this.Selected > 0) || (this.NavigationPending && this.QueuedNavigation.Length))
                    && (policy.Enter || policy.ImeStyleKeys))
                return
            if RegExMatch(text, "^[1-9]$") && this.NumberCanSelect(Integer(text))
                return ; the suppressed number key may notify before its action
        }
        continuing := (this.Visible || this.NavigationPending) && this.Target && !dateCandidate
            && RegExMatch(text, "^[A-Za-z0-9_'.-]+$")
            && !EacDateTimeSuggestions.Describe(this.Tracker.Word text)
            && !EacDateTimeSuggestions.Describe(EacDateTimeSuggestions.AliasToken(this.Tracker.DateAliasTail text))
        this.ClearSelection()
        this.QueuedNavigation := [], this.QueuedAccept := false
        this.TextRetryAt := 0
        ; Injected hotkey handling may release modifiers at SendLevel 0, whose
        ; key-up notifications are deliberately ignored by this InputHook.
        this.InputModifierMask &= this.Modifiers()
        this.LastInputAt := A_TickCount
        context := this.CurrentContext()
        if !context {
            this.Reset()
            return
        }
        if this.TextRetryTarget && context.Key != this.TextRetryTarget.Context.Key
            this.TextRetryTarget := false
        this.BindExcelEditor(context)
        ; Do not leave a visibly selected, stale popup on screen while key
        ; interception is invalidated. A recent safe target may defer Tab to
        ; the fresh preview; no old item is ever committed during this wait.
        this.Visible := false
        this.NavigationPending := continuing && context.Key = this.Target.Context.Key
        this.Gui.Hide()
        this.Tracker.Feed(text, context.Key)
        queued := false
        for observation in this.LearningTracker.Feed(text, context.Key) {
            if this.Pending.Length < 128 {
                this.Pending.Push(observation)
                queued := true
            }
        }
        if this.Tracker.Word == text && RegExMatch(text, "^[A-Za-z]$")
            && EacUia.ExcelCellContext(context, "EXCEL7")
            this.ExcelStart := context
        proof := this.LearningField
        this.ScheduleInputRefresh(queued && proof && proof.Provider = "Native" && proof.Key = context.Key
            && proof.Thread = context.Thread && proof.Epoch = this.LearningTracker.Epoch && RegExMatch(text, "^[\s,]+\z"))
    }

    ScheduleInputRefresh(early := false) {
        ; Subsequent keys may supersede the candidate list but may not postpone
        ; the one pending verification of an already observed word boundary.
        if this.EarlyLearningRefresh
            return
        this.EarlyLearningRefresh := early
        SetTimer this.RefreshCallback, (early ? -1 : -this.Config.DebounceMs)
    }

    BindExcelEditor(context) {
        ; Excel delivers the first printable key to EXCEL7, then creates the
        ; EXCEL6 sibling editor. Carry only that observed letter. The normal
        ; snapshot still has to prove the entire token, IME, caret and target.
        source := this.ExcelStart
        if !source || context.Key = source.Key
            return
        this.ExcelStart := false
        if A_TickCount - source.Tick <= 350 && this.Tracker.ContextKey = source.Key
            && StrLen(this.Tracker.Word) = 1 && !this.Tracker.Blocked && !this.Target && !this.Pending.Length
            && source.Hwnd = context.Hwnd && source.Thread = context.Thread
            && EacUia.ExcelCellContext(source, "EXCEL7") && EacUia.ExcelCellContext(context)
            && DllCall("GetParent","Ptr",source.Focus,"Ptr") = DllCall("GetParent","Ptr",context.Focus,"Ptr")
            this.Tracker.ContextKey := context.Key
    }

    OnKeyDown(hook, vk, sc) {
        if this.Sending
            return
        proof := this.DateNavigationProof
        if proof && (proof.Used || proof.Binding.Vk != vk)
            this.DateNavigationProof := false
        digit := vk >= 0x31 && vk <= 0x39 ? vk - 0x30 : vk >= 0x61 && vk <= 0x69 ? vk - 0x60 : 0
        if digit && !(this.Modifiers() | this.InputModifierMask) && this.NumberCanSelect(digit)
            return ; preserve the Tab and the observed prefix for the numbered action
        if vk != 9 {
            this.TabNavigationProof := false, this.TabValidationProof := false
            if this.NumberProof
                this.NumberProof.Cancelled := true
        }
        if vk = 0x2E && this.DeleteLatched
            return
        bit := this.ModifierBit(vk)
        if bit {
            if bit != 4 || (this.ImeRecovery && this.ImeRecovery.Numeric)
                this.ImeRecovery := false
            this.InputModifierMask |= bit
            return
        }
        if this.Visible || this.NavigationPending {
            for binding in this.KeyBindings
                if binding.Vk = vk && (this.Modifiers() | this.InputModifierMask) = binding.Modifiers
                    && this.BindingPermitted(binding)
                    return
        }
        this.ObserveImeRecoveryKey(vk, sc)
        if this.InputModifierMask & 11 || GetKeyState("Ctrl") || GetKeyState("Alt")
            || GetKeyState("LWin") || GetKeyState("RWin") {
            this.Reset() ; copy/paste/undo/shortcuts invalidate observed text
            return
        }
        if vk = 8 {
            this.LastInputAt := A_TickCount
            this.Tracker.Backspace()
            proof := this.LearningField
            context := proof ? this.CurrentContext() : false
            if proof && context && !(this.InputModifierMask | this.Modifiers()) && context.Key = proof.Key
                && context.Thread = proof.Thread && this.LearningTracker.Epoch = proof.Epoch
                && this.LearningTracker.UnitStart = proof.UnitStart && this.LearningTracker.Backspace() {
                this.LearningCorrection := proof
                ; Do not replay Feed: earlier pending units retain their offsets.
                retained := []
                for observation in this.Pending {
                    if observation.HasOwnProp("Journal") && observation.Epoch = proof.Epoch
                        && observation.End <= this.LearningTracker.Total
                        retained.Push(observation)
                }
                this.Pending := retained
            } else this.ResetLearning()
            this.Hide()
            this.ScheduleInputRefresh()
            return
        }
        if vk = 13 || vk = 9 {
            context := EacFieldGuard.Context()
            if context {
                this.Tracker.Feed(" ", context.Key)
                ; Learning waits for OnChar's actual newline/tab. Never invent
                ; a space that is absent from the input field (e.g. Submit).
                this.Hide()
                this.ScheduleInputRefresh()
            }
            return
        }
        ; Delete/navigation, IME keys, layout switch, escape, function keys.
        if vk = 0x2E || (vk >= 0x21 && vk <= 0x28) || vk = 0x1B
            || (vk >= 0x15 && vk <= 0x1F) || (vk >= 0x70 && vk <= 0x87)
            || (vk >= 0xF0 && vk <= 0xF4) || vk = 0x5B || vk = 0x5C {
            if this.ImeRecovery
                this.ResetInput()
            else this.Reset()
        }
    }

    OnKeyUp(hook, vk, sc) {
        this.DateNavigationProof := false
        bit := this.ModifierBit(vk)
        if bit
            this.InputModifierMask &= ~bit
    }

    ModifierBit(vk) {
        if vk = 0x11 || vk = 0xA2 || vk = 0xA3
            return 1
        if vk = 0x12 || vk = 0xA4 || vk = 0xA5
            return 2
        if vk = 0x10 || vk = 0xA0 || vk = 0xA1
            return 4
        if vk = 0x5B || vk = 0x5C
            return 8
        return 0
    }

    ObserveImeRecoveryKey(vk, sc) {
        watch := this.ImeRecovery
        now := A_TickCount
        if watch && (watch.OffAt || now >= watch.Expires)
            this.ImeRecovery := watch := false
        digit := (vk >= 0x30 && vk <= 0x39) ? vk - 0x30 : (vk >= 0x60 && vk <= 0x69) ? vk - 0x60 : -1
        numeric := digit >= 0
        letter := vk >= 0x41 && vk <= 0x5A
        if !watch && !numeric && !letter
            return
        modifiers := this.InputModifierMask | this.Modifiers()
        if !this.Config.Enabled || (modifiers & (letter ? 11 : 15)) {
            this.ImeRecovery := false
            return
        }
        if !numeric && !letter {
            ; These keys remain native. In particular, another hook may consume
            ; Muhenkan, so this event can extend the watch but never arms it.
            if watch && (sc = 0x7B || sc = 0x29 || vk = 0x1C || vk = 0x1D || vk = 0x79
                || (vk = 13 && watch.Field)) {
                watch.Expires := now + 10000
                SetTimer this.ImeRecoveryCallback, -1
            } else this.ImeRecovery := false
            return
        }
        context := this.CurrentContext()
        if !context {
            this.ImeRecovery := false
            return
        }
        key := numeric ? String(digit) : Chr(vk + 0x20)
        if watch && numeric = watch.Numeric && context.Key = watch.Context.Key && context.Thread = watch.Context.Thread {
            ; Keep one extra character so an overlong token cannot be truncated to a valid one.
            watch.Token := SubStr(watch.Token key, 1, numeric ? 9 : 65)
            watch.Revision += 1
            watch.Expires := now + 10000
            return
        }
        this.ImeRecovery := {Context: context, Token: key, Numeric: numeric, Expires: now + 10000,
            Revision: 0, Field: false, Layout: 0, OffAt: 0}
        SetTimer this.ImeRecoveryCallback, -1
    }

    ImeRecoveryFocus(context) => EacFieldGuard.FocusIdentity(context)

    PollImeRecovery() {
        watch := this.ImeRecovery
        if !watch || this.ImeRecoveryPolling || this.Sending || this.Accepting
            return false
        this.ImeRecoveryPolling := true
        try {
            revision := watch.Revision
            context := this.CurrentContext()
            if !this.Config.Enabled || A_TickCount >= watch.Expires || !context
                || context.Key != watch.Context.Key || context.Thread != watch.Context.Thread {
                if this.ImeRecovery = watch
                    this.ImeRecovery := false
                return false
            }
            ime := this.Ime.ReadOpenState(context)
            if this.ImeRecovery != watch || watch.Revision != revision
                return false
            if !ime.Known || (ime.Layout & 0xFFFF) != 0x411 || (watch.Field && ime.Layout != watch.Layout) {
                this.ImeRecovery := false
                return false
            }
            if !watch.Field {
                policy := false
                if ime.Open
                    try policy := this.Config.Policy(WinGetProcessName("ahk_id " context.Hwnd))
                if !policy || !policy.Enabled {
                    this.ImeRecovery := false
                    return false
                }
                field := this.ImeRecoveryFocus(context) ; identity only while composing
                if this.ImeRecovery = watch && watch.Revision = revision {
                    if field
                        watch.Field := field, watch.Layout := ime.Layout
                    else this.ImeRecovery := false
                }
                return false
            }
            if ime.Open {
                if watch.OffAt
                    this.ImeRecovery := false ; the IME reopened during recovery
                return false
            }
            if !watch.OffAt
                watch.OffAt := A_TickCount
            if A_TickCount - watch.OffAt >= 350 {
                this.ImeRecovery := false
                return false
            }
            if watch.Numeric {
                date := EacDateTimeSuggestions.Describe(watch.Token)
                if !date || !EacDateTimeSuggestions.TypedStamp(date, A_Now) {
                    this.ImeRecovery := false
                    return false
                }
            } else if StrLen(watch.Token) > 64 {
                this.ImeRecovery := false
                return false
            }
            retryTarget := false
            snapshot := this.Snapshot(&retryTarget)
            if this.ImeRecovery != watch || watch.Revision != revision
                return false
            field := snapshot ? snapshot.Field : retryTarget
            if field && (field.Context.Key != context.Key || !EacFieldGuard.SameTarget(field, watch.Field)) {
                this.ImeRecovery := false
                return false
            }
            if snapshot && (!snapshot.Policy.Enabled || snapshot.Ime.Reason != "IMEClosed"
                || snapshot.Ime.Layout != ime.Layout) {
                this.ImeRecovery := false
                return false
            }
            token := snapshot ? (watch.Numeric ? EacDateTimeSuggestions.ObservedTypedToken(field, watch.Token)
                : SubStr(field.Before, -StrLen(watch.Token))) : ""
            if StrLower(token) == watch.Token {
                matched := watch.Numeric ? EacDateTimeSuggestions.MatchesTyped(field, token)
                    : RegExMatch(token, "^[A-Za-z]+\z") && EacFieldGuard.Matches(field, token)
                if !matched {
                    this.ImeRecovery := false
                    return false
                }
                previousCritical := A_IsCritical
                Critical "On"
                try {
                    if this.ImeRecovery != watch || watch.Revision != revision
                        || A_TickCount - watch.OffAt >= 350 || A_TickCount >= watch.Expires
                        return false
                    this.ImeRecovery := false
                    this.ResetInput()
                    if watch.Numeric {
                        this.Tracker.ContextKey := context.Key
                        this.Tracker.SetDateTail(token)
                    } else {
                        this.Tracker.Feed(token, context.Key)
                        this.LearningTracker.Feed(token, context.Key)
                    }
                    generation := this.Tracker.Generation
                } finally Critical previousCritical
                this.Refresh(snapshot, generation)
                return true
            }
            ; An OFF transition can precede publication of the committed text.
            if snapshot || this.SafetyReason = "TextChanged"
                SetTimer this.ImeRecoveryCallback, -this.Config.DebounceMs
            else this.ImeRecovery := false
        } catch as err {
            this.RuntimeFault(err, "ime-recovery")
        } finally {
            this.ImeRecoveryPolling := false
        }
        return false
    }

    DateRightLimit() {
        if this.Tracker.DateRun != "" || (this.ImeRecovery && this.ImeRecovery.Numeric)
            || EacDateTimeSuggestions.Describe(EacDateTimeSuggestions.AliasToken(this.Tracker.DateAliasTail))
            return EacDateTimeSuggestions.RightContextLimit
        return 1
    }

    Snapshot(&retryTarget := false) {
        retryTarget := false
        this.SafetyReason := "Disabled"
        if !this.Config.Enabled
            return false
        this.SafetyReason := "NoContext"
        context := EacFieldGuard.Context()
        if !context
            return false
        try policy := this.Config.Policy(WinGetProcessName("ahk_id " context.Hwnd))
        catch
            return false
        ; Learning is independent of candidate display, including unknown apps.
        if !policy.Enabled && !policy.Learning
            return false
        ime := this.Ime.GetState(context)
        if !ime.Allowed {
            this.SafetyReason := ime.Reason
            return false
        }
        this.SafetyReason := "Field"
        rightLimit := policy.Enabled ? this.DateRightLimit() : 1
        field := EacFieldGuard.Read(context, &retryTarget, rightLimit)
        if !field {
            this.SafetyReason := EacFieldGuard.LastReason
            return false
        }
        if ime.Reason = "IMEHalfwidthAlphanumeric" {
            ; Composition queries must not validate text captured before a
            ; remote provider changed it. Keep the same local text/caret snapshot.
            verified := EacFieldGuard.Read(context, , rightLimit)
            if !verified || !EacFieldGuard.SamePosition(verified, field)
                || !(verified.Before == field.Before) || !(verified.After == field.After) {
                this.SafetyReason := "TextChanged"
                return false
            }
        }
        current := EacFieldGuard.Context()
        if !current || current.Key != context.Key
            return false
        verifiedIme := this.Ime.GetState(context)
        if !verifiedIme.Allowed || verifiedIme.Key != ime.Key {
            this.SafetyReason := verifiedIme.Allowed ? "IMEChanged" : verifiedIme.Reason
            return false
        }
        this.SafetyReason := "OK"
        return {Context: context, Field: field, Policy: policy, Ime: ime}
    }

    Tick() {
        EacHangWatch.Trace(4)
        if !this.Config.Enabled
            return
        if this.ImeRecovery && this.PollImeRecovery()
            return
        if this.Tracker.Word = "" && this.Tracker.DateRun = "" && !this.Visible && !this.Pending.Length
            && !EacDateTimeSuggestions.Describe(EacDateTimeSuggestions.AliasToken(this.Tracker.DateAliasTail))
            return ; no caret or UIA work while idle
        emptyDate := this.NoDateCandidate
        if emptyDate && emptyDate.Generation = this.Tracker.Generation
            && !this.Visible && !this.Pending.Length && !this.TextRetryAt && !this.ExcelStart
            && !this.NavigationPending && !this.Accepting && !this.Sending
            && (emptyDate.Month = "" || emptyDate.Month = SubStr(A_Now, 1, 6)) {
            ; Keep only the cheap native focus check for a verified no-result.
            context := this.CurrentContext()
            if emptyDate.Generation = this.Tracker.Generation
                && (!context || context.Key != this.Tracker.ContextKey)
                this.Reset()
            return
        }
        if this.Visible && this.Target && this.Target.Field.HasOwnProp("Identity")
            && this.ShownGeneration = this.Tracker.Generation {
            ; A stable preview/selection needs only a lightweight focus/IME
            ; keepalive. Re-reading rich text every 400ms can race AX updates and
            ; erase the conversion state even though the user changed no text.
            target := this.Target
            context := this.CurrentContext()
            if !context || context.Key != target.Context.Key {
                this.Reset()
                return
            }
            ime := this.Ime.GetState(context)
            if !ime.Allowed {
                if ime.Reason != "UnknownIME"
                    this.Reset()
                return
            }
            if ime.Key != target.Ime.Key {
                this.Reset()
                return
            }
            if !EacFieldGuard.StillFocused(target.Field, context) {
                target.TabVerifiedAt := 0
                if target.Field.HasOwnProp("FocusVerifiedAt")
                    target.Field.FocusVerifiedAt := 0
                if EacUia.LastHresult != -2146233083
                    this.Reset()
                return
            }
            if !this.Visible || target != this.Target || this.ShownGeneration != this.Tracker.Generation
                return
            target.TabVerifiedAt := A_TickCount
            if target.HasOwnProp("AnchorDisplayRevision") {
                bounds := EacDpi.WindowBounds(context.Hwnd)
                if target.AnchorDisplayRevision != EacDpi.DisplayRevision
                    || (bounds && target.AnchorWindowBounds && !EacDpi.SameBounds(bounds, target.AnchorWindowBounds)) {
                    this.Refresh()
                    return
                }
                if bounds && !target.AnchorWindowBounds
                    target.AnchorWindowBounds := bounds
            }
            this.Gui.Show(this.Items, this.Selected, target.Field.Anchor, this.CandidateCount())
            return
        }
        this.Refresh()
    }

    Refresh(recoveredSnapshot := false, recoveredGeneration := -1) {
        EacHangWatch.Trace(2)
        earlyLearning := this.EarlyLearningRefresh
        this.EarlyLearningRefresh := false
        if this.Sending || this.Accepting
            return
        this.NoDateCandidate := false
        try {
            generation := this.Tracker.Generation
            if recoveredSnapshot && recoveredGeneration != generation
                return
            if this.ExcelStart {
                context := this.CurrentContext()
                if context && context.Key = this.ExcelStart.Key && A_TickCount - this.ExcelStart.Tick <= 350 {
                    SetTimer this.RefreshCallback, -this.Config.DebounceMs
                    return
                }
                if context
                    this.BindExcelEditor(context)
            }
            retryTarget := false
            snapshot := recoveredSnapshot ? recoveredSnapshot : this.Snapshot(&retryTarget)
            if generation != this.Tracker.Generation
                return ; a newer input callback already armed its own refresh
            if this.LearningCorrection && !this.MatchesLearningField(snapshot, this.LearningCorrection)
                this.ResetLearning()
            if !snapshot || (this.Tracker.ContextKey != "" && snapshot.Context.Key != this.Tracker.ContextKey) {
                if !snapshot && (this.SafetyReason = "TextChanged" || this.SafetyReason = "UnknownIME") {
                    if retryTarget {
                        if (this.Tracker.ContextKey != "" && this.Tracker.ContextKey != retryTarget.Context.Key)
                            || (this.TextRetryTarget && (this.TextRetryTarget.Context.Key != retryTarget.Context.Key
                                || !EacFieldGuard.SameTarget(this.TextRetryTarget, retryTarget))) {
                            this.Reset()
                            return
                        }
                        this.TextRetryTarget := retryTarget
                    }
                    this.Hide()
                    if !this.TextRetryAt
                        this.TextRetryAt := A_TickCount
                    if A_TickCount - this.TextRetryAt > 350 {
                        this.Reset()
                        return
                    }
                    SetTimer this.RefreshCallback, -this.Config.DebounceMs
                    return
                }
                if !snapshot && this.SafetyReason = "NativeIMEPriority" && this.ImeRecovery
                    this.ResetInput()
                else this.Reset()
                return
            }
            snapshot.TabVerifiedAt := A_TickCount
            this.TextRetryAt := 0
            if this.TextRetryTarget {
                if this.TextRetryTarget.Context.Key != snapshot.Context.Key
                    || !EacFieldGuard.SameTarget(this.TextRetryTarget, snapshot.Field) {
                    this.Reset()
                    return
                }
                this.TextRetryTarget := false
            }
            if this.Target && !EacFieldGuard.SameTarget(snapshot.Field, this.Target.Field) {
                this.Reset()
                return
            }
            this.RememberLearningField(snapshot)
            this.FlushLearning(snapshot)
            if this.LearningCorrection && !this.Pending.Length
                && this.LearningTracker.UnitStart != this.LearningCorrection.UnitStart
                this.LearningCorrection := false
            if earlyLearning && this.Pending.Length
                this.ScheduleInputRefresh() ; one ordinary retry if publication lagged
            if !snapshot.Policy.Enabled {
                this.Hide()
                this.Items := [], this.Target := false
                return ; validated learning only: no search, popup or key capture
            }
            prefix := this.Tracker.Word
            if prefix != "" && !EacFieldGuard.Matches(snapshot.Field, prefix) {
                actual := EacFieldGuard.ObservedSuffix(snapshot.Field, prefix)
                if actual = "" {
                    ; Native text can precede its asynchronous InputHook callback.
                    ; A separately observed date may still match the field.
                    prefix := ""
                } else {
                    this.Hide()
                    this.Tracker.Word := prefix := actual
                    this.ResetLearning()
                    this.LearningTracker.Feed(actual, snapshot.Context.Key)
                    this.Tracker.Learned := false
                    this.ReconcileCount += 1
                    this.Tracker.Generation += 1
                    generation := this.Tracker.Generation
                }
            }
            appended := !recoveredSnapshot && prefix = "" && !this.Tracker.Blocked
                && StrLen(this.Tracker.Word) >= this.Config.MinLength
                && EacFieldGuard.MatchesAppended(snapshot.Field, this.Tracker.Word)
            shownAppended := this.Target && this.Target.HasOwnProp("AppendedWord")
            if this.ShownGeneration = generation && shownAppended
                && (!appended || !this.WordInputMatches(snapshot.Field, this.Target)) {
                this.Reset()
                return
            }
            if appended
                snapshot.AppendedWord := true
            word := appended ? this.Tracker.Word : prefix
            wordPrefix := StrLen(word) >= this.Config.MinLength && EacSuggestionEngine.ValidPrefix(word)
            numericDate := this.Tracker.DateRun != ""
            dateToken := numericDate ? EacDateTimeSuggestions.ObservedTypedToken(snapshot.Field, this.Tracker.DateRun)
                : this.ObservedDateAlias(snapshot.Field)
            date := EacDateTimeSuggestions.Describe(dateToken)
            ; A provider can briefly include obsolete text to the left of the
            ; observed keys. Do not cache a negative result for a longer token.
            fullyObservedDate := numericDate && dateToken == this.Tracker.DateRun
            invalidDateToken := fullyObservedDate && !date
            dateLabel := ""
            if date && ((date.Kind = "Typed") != numericDate
                || !EacDateTimeSuggestions.Matches(snapshot.Field, dateToken, numericDate, &dateLabel))
                date := false
            if !wordPrefix && !date {
                if invalidDateToken && generation = this.Tracker.Generation
                    this.NoDateCandidate := {Generation: generation, Month: ""}
                this.Hide()
                return
            }
            shownDate := this.DateCandidate()
            if date && shownDate && this.Target && this.Target.HasOwnProp("DateLabel")
                && this.ShownGeneration = generation && dateToken == shownDate.DateToken
                && !(dateLabel == this.Target.DateLabel) {
                this.Reset()
                return
            }
            snapshot.DateLabel := dateLabel
            if this.ShownGeneration != this.Tracker.Generation
                || appended != shownAppended
                || !((date ? dateToken : "") == (shownDate ? shownDate.DateToken : "")) {
                items := wordPrefix ? this.Engine.Search(word) : []
                if date {
                    now := A_Now
                    counts := EacDateTimeSuggestions.HasDateFormats(date) ? this.User.DateFormatCounts() : false
                    items := EacDateTimeSuggestions.Candidates(date, dateToken, now, items, this.Config.MaxCandidates, counts,
                        this.Config.InitialCandidates)
                }
                if generation != this.Tracker.Generation
                    return
                this.Items := items
                if !items.Length && fullyObservedDate && date && !wordPrefix
                    this.NoDateCandidate := {Generation: generation, Month: date.HasOwnProp("Short") ? SubStr(now, 1, 6) : ""}
                this.ClearSelection(this.NavigationPending)
            }
            if !this.Items.Length {
                this.Hide()
                return
            }
            anchor := snapshot.Field.HasOwnProp("Anchor") && snapshot.Field.Anchor
                ? snapshot.Field.Anchor : this.Caret.GetPosition(snapshot.Context)
            if generation != this.Tracker.Generation
                return
            if !anchor.Found {
                this.Hide()
                return
            }
            if snapshot.Field.HasOwnProp("Identity") && snapshot.Context.HasOwnProp("Hwnd") {
                snapshot.AnchorDisplayRevision := EacDpi.DisplayRevision
                snapshot.AnchorWindowBounds := EacDpi.WindowBounds(snapshot.Context.Hwnd)
            }
            ; GUI calls can pump input. Publish the freshly validated logical
            ; selection atomically BEFORE rendering, so an Enter arriving in
            ; Show cannot fall into the native editor during a false-visible gap.
            previousCritical := A_IsCritical
            Critical "On"
            try {
                if generation != this.Tracker.Generation
                    return
                queued := this.QueuedNavigation
                accept := this.QueuedAccept
                this.Target := snapshot
                this.ShownGeneration := generation
                for action in queued
                    this.AdvanceSelection(action, true)
                this.Visible := true
                this.NavigationPending := false, this.QueuedNavigation := [], this.QueuedAccept := false
                if accept && this.Navigating && this.Selected > 0 {
                    this.AcceptScopeKey := snapshot.Context.Key
                    this.Accepting := true
                }
            } finally Critical previousCritical
            if accept && this.Accepting {
                ; No need to render a candidate which is already confirmed.
                try this.Commit()
                finally this.Accepting := false
                return
            }
            if this.CommitQueuedNumber()
                return
            this.Gui.Show(this.Items, this.Selected, anchor, this.CandidateCount())
            if !this.Visible || generation != this.Tracker.Generation || this.Target != snapshot {
                ; A nested input/confirm/cancel or a newer publication owns the
                ; state now. Never resurrect an obsolete popup or hide a new one.
                if !this.Visible
                    this.Gui.Hide()
                return
            }
        } catch as err {
            this.RuntimeFault(err, "refresh")
        }
    }

    HandleError(err, mode) {
        if this.Diagnostics
            this.Diagnostics.Error(err, "callback", mode)
        ; Critical interpreter/native errors cannot be recovered by OnError.
        if mode = "ExitApp"
            return 0
        this.RuntimeFault(err, "callback", false)
        return 1 ; abort the failed thread, never continue a partial operation
    }

    RuntimeFault(err, source, record := true) {
        ; Invalidate key interception before cleanup, which can itself fail.
        this.Config.Enabled := false
        this.Visible := false, this.Target := false
        this.NavigationPending := false, this.QueuedNavigation := [], this.QueuedAccept := false
        this.EnterLatched := false, this.EnterActionArmed := false, this.Accepting := false
        this.NumberProof := false, this.NumberLatchedVk := 0
        this.DeleteLatched := false, this.DeleteActionArmed := false, this.DeleteArmedItem := false
        this.Fault := "実行時エラーで補完を停止しました。トレイから設定を再読込してください。"
        if record && this.Diagnostics
            this.Diagnostics.Error(err, source)
        try SetTimer this.RefreshCallback, 0
        try this.Reset()
        if this.Diagnostics {
            this.Diagnostics.Write("suspended", "source=" source)
            this.NotifyFault()
        }
    }

    NotifyFault() {
        try A_IconTip := "EnglishAutocomplete: エラーで停止（設定を再読込）"
        try TrayTip this.Fault, "EnglishAutocomplete"
    }

    FlushLearning(snapshot) {
        previousCritical := A_IsCritical
        Critical "On"
        try {
            pending := this.Pending, this.Pending := []
            epoch := this.LearningTracker.Epoch
            generation := this.Tracker.Generation
        } finally Critical previousCritical
        retained := []
        for observation in pending {
            if !snapshot.Policy.Learning || observation.ContextKey != snapshot.Context.Key
                continue
            if generation != this.Tracker.Generation {
                retained.Push(observation)
                continue
            }
            if observation.HasOwnProp("Journal") {
                state := this.LearningTracker.Verify(snapshot.Field, observation)
                if state = "Ready"
                    this.User.Observe(observation.Word)
                else if state = "Wait"
                    retained.Push(observation)
            } else if A_TickCount - observation.Tick < 500
                && EacFieldGuard.Matches(snapshot.Field, observation.Word, observation.Boundary)
                this.User.Observe(RTrim(observation.Word, ".,!?;:"))
        }
        Critical "On"
        try {
            merged := []
            for observation in retained {
                if epoch = this.LearningTracker.Epoch && merged.Length < 128
                    merged.Push(observation)
            }
            for observation in this.Pending {
                if merged.Length < 128
                    merged.Push(observation)
            }
            this.Pending := merged
        } finally Critical previousCritical
    }

    MatchesLearningField(snapshot, proof) => snapshot && snapshot.Policy.Learning
        && snapshot.Context.Key = proof.Key && snapshot.Context.Thread = proof.Thread && snapshot.Ime.Key = proof.ImeKey
        && this.LearningTracker.Epoch = proof.Epoch && EacFieldGuard.SameTarget(snapshot.Field, proof)

    RememberLearningField(snapshot) {
        tracker := this.LearningTracker
        if !snapshot.Policy.Learning || tracker.ContextKey != snapshot.Context.Key
            || !snapshot.HasOwnProp("Ime") || !snapshot.Context.HasOwnProp("Thread")
            || !(snapshot.Ime.Reason = "ENG" || snapshot.Ime.Reason = "IMEClosed") {
            this.LearningField := false
            return
        }
        field := snapshot.Field
        if this.LearningField && this.LearningField.Epoch = tracker.Epoch
            && !this.MatchesLearningField(snapshot, this.LearningField) {
            this.ResetLearning()
            return
        }
        if tracker.MatchesTail(field) {
            ; Retain editor identity for later revisions, without caching field text.
            this.LearningField := {Key:snapshot.Context.Key, Thread:snapshot.Context.Thread, ImeKey:snapshot.Ime.Key,
                Epoch:tracker.Epoch, UnitStart:tracker.UnitStart,
                Provider:field.HasOwnProp("Provider") ? field.Provider : "Native",
                Identity:field.HasOwnProp("Identity") ? field.Identity : ""}
        }
    }

    HotkeyCondition(binding, hotkeyName := "") {
        this.DateNavigationProof := false
        if hotkeyName != "" && this.IsTabNavigation(binding)
            return this.CaptureTab(binding, hotkeyName)
        if hotkeyName != "" && this.IsPlainNumber(binding)
            return this.CaptureNumber(binding, hotkeyName)
        date := this.DateCandidate()
        target := this.Target
        if hotkeyName = "" || !this.Visible || this.NavigationPending || this.Sending || this.Accepting
            || !date || !date.TypedDate || !target || !target.Field.HasOwnProp("Identity")
            || !(binding.Action = "next" || binding.Action = "previous")
            || !(binding.Vk = 0x26 || binding.Vk = 0x28)
            || (binding.Modifiers & ~4) || this.Modifiers() != binding.Modifiers
            return this.CanIntercept(binding)

        proof := {Binding: binding, HotkeyName: hotkeyName, Generation: this.Tracker.Generation,
            Target: target, Field: target.Field, Items: this.Items, Date: date, Selected: this.Selected,
            Navigating: this.Navigating, Expanded: this.Expanded, At: 0, Used: false}
        this.DateNavigationProof := proof
        allowed := this.CanIntercept(binding)
        if this.DateNavigationProof = proof {
            if allowed && this.DateNavigationMatches(proof, binding, hotkeyName)
                proof.At := A_TickCount
            else
                this.DateNavigationProof := false
        }
        return allowed
    }

    CaptureTab(binding, hotkeyName) {
        this.TabNavigationProof := false
        target := this.Target
        if !target || !target.HasOwnProp("TabVerifiedAt") || !target.TabVerifiedAt
            || A_TickCount - target.TabVerifiedAt > EacApplication.TabFocusMaxAge {
            this.LastTabDecision := 2
            return this.TabLatched
        }
        ; Native focus and IME still gate a new press. Editor reads and UIA
        ; can wait for the action after Windows has released the key hook.
        proof := {Binding: binding, HotkeyName: hotkeyName, Pending: this.NavigationPending,
            Generation: this.Tracker.Generation, Target: target, Field: target.Field,
            Items: this.Items, Selected: this.Selected, ReleaseSerial: this.TabReleaseSerial}
        if !this.TabNavigationMatches(proof) {
            this.LastTabDecision := 3
            return this.TabLatched
        }
        if !this.NavigationTargetValid(binding, false) || !this.TabNavigationMatches(proof)
            return this.TabLatched
        proof.At := A_TickCount
        this.TabNavigationProof := proof
        return true
    }

    TabNavigationMatches(proof) {
        target := this.Target
        if !target || !this.Items.Length || this.Sending || this.Accepting
            || proof.Generation != this.Tracker.Generation || !this.BindingPermitted(proof.Binding)
            return false
        if this.NavigationPending
            return proof.Pending && proof.Target = target && proof.Field = target.Field
                && this.PendingNavigationValid()
        if !this.Visible || proof.Generation != this.ShownGeneration
            return false
        if proof.Pending ; the refresh can publish the same input before the action runs
            return target.Context.Key = proof.Target.Context.Key && target.Ime.Key = proof.Target.Ime.Key
                && EacFieldGuard.SameTarget(target.Field, proof.Field)
        return proof.Target = target && proof.Field = target.Field && proof.Items = this.Items
            && proof.Selected = this.Selected
    }

    DateNavigationMatches(proof, binding, hotkeyName) {
        return proof.Binding = binding && proof.HotkeyName == hotkeyName
            && this.Visible && !this.NavigationPending && !this.Sending && !this.Accepting
            && proof.Generation = this.Tracker.Generation && proof.Generation = this.ShownGeneration
            && proof.Target = this.Target && proof.Field = this.Target.Field
            && proof.Items = this.Items && proof.Date = this.DateCandidate()
            && proof.Selected = this.Selected && proof.Navigating = this.Navigating && proof.Expanded = this.Expanded
            && this.BindingPermitted(binding) && this.Modifiers() = binding.Modifiers
    }

    RecheckDateNavigation(binding, hotkeyName) {
        proof := this.DateNavigationProof
        if !proof
            return false
        if !proof.At || proof.Used || A_TickCount - proof.At > 50
            || !this.DateNavigationMatches(proof, binding, hotkeyName) {
            this.DateNavigationProof := false
            return false
        }
        ; Only movement of the existing selection can use this proof. Confirm
        ; still reads the current text and caret independently.
        proof.Used := true
        try return this.NavigationTargetValid(binding) && this.DateNavigationProof = proof
            && A_TickCount - proof.At <= 50 && this.DateNavigationMatches(proof, binding, hotkeyName)
        finally {
            if this.DateNavigationProof = proof
                this.DateNavigationProof := false
        }
    }

    CanIntercept(binding, *) {
        if binding.Vk = 9
            this.LastTabDecision := 1
        if binding.Action = "forget" && this.DeleteLatched
            return true
        plainEnter := binding.Vk = 13 && binding.Modifiers = 0
        if plainEnter && this.EnterLatched
            return true ; the entire consumed press remains ours until key-up
        if plainEnter && this.Accepting {
            context := this.CurrentContext()
            if !context || context.Key != this.AcceptScopeKey
                return false
            ime := this.Ime.GetState(context)
            if !ime.Allowed && ime.Reason != "UnknownIME"
                return false ; a new press with native IME ON belongs to that IME
            return this.ArmEnter()
        }
        if this.CanDeferTab(binding) {
            this.LastTabDecision := 8
            return true
        }
        if plainEnter && this.CanDeferEnter(binding)
            return this.ArmEnter()
        if !this.Visible || this.Sending || this.ShownGeneration != this.Tracker.Generation || !this.Target {
            if binding.Vk = 9
                this.LastTabDecision := 2
            return false
        }
        if !this.BindingPermitted(binding) {
            if binding.Vk = 9
                this.LastTabDecision := 3
            return false
        }
        if binding.Action = "number" && binding.Number > this.Items.Length
            return false
        if binding.Vk = 13 && binding.Modifiers = 0 && this.Navigating {
            ; Once conversion has started, a failed text validation must cancel
            ; it, not fall through to a chat application's Send/Submit action.
            context := this.CurrentContext()
            if !context || context.Key != this.Target.Context.Key
                return false
            ime := this.Ime.GetState(context)
            allowed := (ime.Allowed && ime.Key = this.Target.Ime.Key) || (!ime.Allowed && ime.Reason = "UnknownIME")
            return allowed && this.ArmEnter()
        }
        dateCandidate := this.DateCandidate()
        if this.Target.Field.HasOwnProp("Identity") && !(dateCandidate && dateCandidate.TypedDate)
            && !this.Target.HasOwnProp("AppendedWord")
            && (binding.Action = "next" || binding.Action = "previous") {
            ; Navigation changes only our popup. Fresh focus/safety metadata is
            ; sufficient; defer expensive text/endpoint checks to Commit.
            return this.NavigationTargetValid(binding)
        }
        target := this.Target
        snapshot := this.Snapshot()
        allowed := snapshot && target = this.Target && snapshot.Context.Key = target.Context.Key
            && snapshot.Ime.Key = target.Ime.Key
            && EacFieldGuard.SameTarget(snapshot.Field, target.Field)
            && ((binding.Action != "forget" && !(binding.Action = "number" && dateCandidate)
                && !snapshot.Field.HasOwnProp("Identity"))
                || EacFieldGuard.SamePosition(snapshot.Field, target.Field))
            && (dateCandidate && binding.Action != "forget" ? this.DateInputMatches(snapshot.Field, dateCandidate)
                : this.WordInputMatches(snapshot.Field, target))
            && EacFieldGuard.StillFocused(snapshot.Field, snapshot.Context)
        return allowed && (binding.Action != "forget" || this.ArmDelete())
    }

    BindingPermitted(binding) {
        if !this.Target || !this.Config.Enabled || !this.Target.Policy.Enabled || !this.Target.Policy.Keys
            return false
        policy := this.Target.Policy
        if binding.Action = "forget" && !this.SelectedLearned()
            return false
        if binding.StyleOnly && !policy.ImeStyleKeys
            return false
        if !this.TabSelected && binding.Modifiers = 0 && (binding.Vk = 0x26 || binding.Vk = 0x28)
            && (binding.Action = "next" || binding.Action = "previous")
            return false
        if binding.Action = "number" && binding.Modifiers = 0 {
            if !this.Navigating || binding.Number > this.CandidateCount()
                return false
        }
        if binding.Vk = 9 && (binding.Modifiers & ~4) = 0 && !policy.ImeStyleKeys && !policy.Tab
            return false
        if binding.Vk = 13 && binding.Modifiers = 0
            && ((!this.Navigating || this.Selected < 1) && !(this.NavigationPending && this.QueuedNavigation.Length)
                || (!policy.Enter && !policy.ImeStyleKeys))
            return false
        return true
    }

    CurrentContext() => EacFieldGuard.Context()

    FocusedTarget(field, context) => EacFieldGuard.NavigationFocused(field, context)

    NavigationTargetValid(binding, checkField := true) {
        generation := this.Tracker.Generation
        target := this.Target
        if !target
            return false
        context := this.CurrentContext()
        if !context || context.Key != target.Context.Key {
            if binding.Vk = 9
                this.LastTabDecision := 4
            return false
        }
        ime := this.Ime.GetState(context)
        if !ime.Allowed || ime.Key != target.Ime.Key {
            if binding.Vk = 9
                this.LastTabDecision := 5
            return false
        }
        focused := !checkField || this.FocusedTarget(target.Field, context)
        if binding.Vk = 9
            this.LastTabDecision := focused ? 7 : 6
        return focused && target = this.Target && generation = this.Tracker.Generation
    }

    IsTabNavigation(binding) => binding.Vk = 9 && (binding.Modifiers & ~4) = 0
        && (binding.Action = "next" || binding.Action = "previous")

    IsPlainNumber(binding) => binding.Action = "number" && binding.Modifiers = 0

    NumberCanSelect(number) {
        target := this.Target
        if !target || !this.Config.Enabled || this.Sending || this.Accepting
            || !target.Policy.Enabled || !target.Policy.Keys || !target.Policy.ImeStyleKeys
            || number > this.CandidateCount()
            return false
        if this.Visible && this.ShownGeneration = this.Tracker.Generation && this.Navigating && this.Selected > 0
            return true
        if this.NavigationPending && this.PendingNavigationValid() && this.QueuedNavigation.Length
            return true
        proof := this.TabValidationProof ? this.TabValidationProof : this.TabNavigationProof
        return proof && A_TickCount - proof.At <= (proof = this.TabValidationProof ? 350 : 50)
            && this.TabNavigationMatches(proof)
    }

    CaptureNumber(binding, hotkeyName) {
        if binding.Vk = this.NumberLatchedVk
            return true ; consume repeats of the accepted key until release
        if this.NumberProof && this.NumberProof.Binding.Vk = binding.Vk && !this.NumberProof.Released
            return true ; the first action for this press is already queued
        if this.NumberProof && A_TickCount - this.NumberProof.At > 50
            this.NumberProof := false
        if this.NumberProof || this.QueuedNumber || !this.NumberCanSelect(binding.Number)
            return false
        target := this.Target
        if !target || !target.HasOwnProp("TabVerifiedAt") || !target.TabVerifiedAt
            || A_TickCount - target.TabVerifiedAt > EacApplication.TabFocusMaxAge
            return false
        proof := {Binding: binding, HotkeyName: hotkeyName, Pending: this.NavigationPending,
            Generation: this.Tracker.Generation, Target: target, Field: target.Field,
            Items: this.Items, Item: this.Items[binding.Number], Released: false, Cancelled: false}
        if !this.NavigationTargetValid(binding, false) || this.NumberProof || this.QueuedNumber || !this.NumberMatches(proof)
            return false
        proof.At := A_TickCount
        this.NumberProof := proof
        return true
    }

    NumberMatches(proof) {
        target := this.Target
        if !target || proof.Cancelled || proof.Generation != this.Tracker.Generation || !this.NumberCanSelect(proof.Binding.Number)
            return false
        if proof.Pending
            return target.Context.Key = proof.Target.Context.Key && target.Ime.Key = proof.Target.Ime.Key
                && EacFieldGuard.SameTarget(target.Field, proof.Field)
        return proof.Target = target && proof.Field = target.Field && proof.Items = this.Items
            && proof.Item = this.Items[proof.Binding.Number]
    }

    CanDeferTab(binding) {
        return this.NavigationPending && !this.Sending && !this.Accepting
            && this.IsTabNavigation(binding) && this.PendingNavigationValid()
            && this.BindingPermitted(binding) && this.NavigationTargetValid(binding)
    }

    PendingNavigationValid() => A_TickCount - this.LastInputAt <= 350 && this.Items.Length
        && !this.Tracker.Blocked && EacSuggestionEngine.ValidPrefix(this.Tracker.Word)

    CanDeferEnter(binding) {
        return this.NavigationPending && this.QueuedNavigation.Length && !this.Sending && !this.Accepting
            && binding.Vk = 13 && binding.Modifiers = 0
            && A_TickCount - this.LastInputAt <= 350 && this.Items.Length
            && !this.Tracker.Blocked && EacSuggestionEngine.ValidPrefix(this.Tracker.Word)
            && this.BindingPermitted(binding) && this.NavigationTargetValid(binding)
    }

    AdvanceSelection(action, fromTab := false) {
        if !this.Items.Length
            return
        if !this.Navigating || this.Selected < 1
            this.Selected := action = "previous" ? this.Items.Length : 1
        else
            this.Selected := Mod(this.Selected - 1 + (action = "previous" ? -1 : 1) + this.Items.Length, this.Items.Length) + 1
        this.Navigating := true
        this.TabSelected := this.TabSelected || fromTab
        if this.Selected >= this.Config.InitialCandidates
            this.Expanded := true
    }

    Action(binding, hotkeyName := "", *) {
        if hotkeyName != "" && this.IsTabNavigation(binding) {
            this.HandleCapturedTab(binding, hotkeyName)
            return
        }
        if hotkeyName != "" && this.IsPlainNumber(binding) {
            this.HandleCapturedNumber(binding, hotkeyName)
            return
        }
        if hotkeyName = ""
            this.DateNavigationProof := false
        if this.CanDeferTab(binding) {
            this.QueueTab(binding)
            return
        }
        if binding.Vk = 13 && binding.Modifiers = 0 && this.CanDeferEnter(binding) {
            if !this.EnterActionArmed
                return
            this.EnterActionArmed := false
            this.EnterLatched := this.EnterReleaseSerial = this.EnterArmedSerial
            this.QueuedAccept := true
            SetTimer this.RefreshCallback, -1
            return
        }
        if binding.Action = "forget" {
            if !this.DeleteActionArmed
                return
            this.DeleteActionArmed := false
            this.DeleteLatched := this.DeleteReleaseSerial = this.DeleteArmedSerial
            item := this.DeleteArmedItem
            this.DeleteArmedItem := false
            if item
                this.DeleteLearned(item)
            return
        }
        plainEnter := binding.Vk = 13 && binding.Modifiers = 0
        if plainEnter {
            ; The hotkey condition armed exactly one action. Repeats do nothing.
            ; A key-up which ran before this handler invalidates only the latch,
            ; not the already captured confirm action.
            if !this.EnterActionArmed
                return
            this.EnterActionArmed := false
            this.EnterLatched := this.EnterReleaseSerial = this.EnterArmedSerial
            if this.Accepting || !this.Visible || !this.Navigating || this.Selected < 1
                return
        } else {
            if this.Accepting {
                if binding.Action = "cancel"
                    this.Reset()
                return
            }
            if !this.RecheckDateNavigation(binding, hotkeyName) && !this.CanIntercept(binding)
                return
        }
        if binding.Action = "cancel" {
            this.Reset()
            return
        }
        if binding.Action = "next" || binding.Action = "previous" {
            this.AdvanceSelection(binding.Action, this.IsTabNavigation(binding))
            this.RenderSelection()
            return
        }
        if binding.Action = "number"
            this.Selected := binding.Number
        if binding.Action = "first" || this.Selected < 1
            this.Selected := 1
        this.Navigating := true
        this.AcceptScopeKey := this.Target.Context.Key
        this.Accepting := true
        try this.Commit()
        finally this.Accepting := false
    }

    HandleCapturedTab(binding, hotkeyName) {
        proof := this.TabNavigationProof
        if !proof || proof.Binding != binding || proof.HotkeyName != hotkeyName
            return
        this.TabNavigationProof := false
        this.TabValidationProof := proof
        try this.ApplyCapturedTab(proof)
        finally {
            if this.TabValidationProof = proof
                this.TabValidationProof := false
        }
    }

    ApplyCapturedTab(proof) {
        binding := proof.Binding
        this.TabLatched := this.TabReleaseSerial = proof.ReleaseSerial
        target := this.Target, selected := this.Selected
        if A_TickCount - proof.At <= 50 && this.TabNavigationMatches(proof) {
            if this.NavigationPending && this.NavigationTargetValid(binding, false)
                && this.NavigationPending && this.TabNavigationMatches(proof) {
                this.QueueTab(binding) ; Refresh validates the new snapshot before selection.
                return
            }
            if !this.NavigationPending && this.TabNavigationMatches(proof) {
                target := this.Target, selected := this.Selected
                if this.CanIntercept(binding) && this.NavigationTargetValid(binding, false) && this.TabValidationProof = proof
                    && target = this.Target && selected = this.Selected && this.TabNavigationMatches(proof) {
                    this.AdvanceSelection(binding.Action, true)
                    if !this.CommitQueuedNumber()
                        this.RenderSelection()
                    return
                }
            }
        }
        ; A captured press belongs to this popup even if the read fails. It
        ; must never be injected into the editor or a newly focused window.
        if proof.Target = target && target = this.Target && proof.Generation = this.Tracker.Generation
            && selected = this.Selected
            this.Reset()
    }

    HandleCapturedNumber(binding, hotkeyName) {
        previousCritical := A_IsCritical
        Critical "On"
        try {
            proof := this.NumberProof
            if !proof || proof.Binding != binding || proof.HotkeyName != hotkeyName
                return
            this.NumberProof := false
            if !proof.Released
                this.NumberLatchedVk := binding.Vk
        } finally Critical previousCritical
        if A_TickCount - proof.At > 50 || !this.NumberMatches(proof)
            return
        this.QueuedNumber := proof
        if this.Visible && this.Navigating
            this.CommitQueuedNumber()
    }

    CommitQueuedNumber() {
        proof := this.QueuedNumber
        if !proof
            return false
        this.QueuedNumber := false
        if !this.Visible || !this.Navigating || !this.NumberMatches(proof)
            return false
        this.Selected := proof.Binding.Number
        this.AcceptScopeKey := this.Target.Context.Key
        this.Accepting := true
        try this.Commit()
        finally this.Accepting := false
        return true
    }

    QueueTab(binding) {
        this.LastTabDecision := 8
        if this.QueuedNavigation.Length < 32
            this.QueuedNavigation.Push(binding.Action)
        SetTimer this.RefreshCallback, -1
    }

    ClearSelection(preservePendingTab := false) {
        this.DateNavigationProof := false
        if !preservePendingTab || !this.TabNavigationProof || !this.TabNavigationProof.Pending
            this.TabNavigationProof := false
        if !preservePendingTab {
            this.TabValidationProof := false
            if this.NumberProof
                this.NumberProof.Cancelled := true
            this.QueuedNumber := false
        }
        this.TabSelected := false
        this.Selected := 0, this.Navigating := false, this.Expanded := false
    }
    DateCandidate() {
        if !this.Items.Length || !IsObject(this.Items[1]) || !this.Items[1].HasOwnProp("DateToken")
            return false
        return this.Items[1]
    }

    ObservedDateAlias(field) {
        date := EacDateTimeSuggestions.ObservedAliasToken(field, this.Tracker.DateAliasTail)
        return date != "" ? date : EacDateTimeSuggestions.ObservedAliasToken(field, this.Tracker.Word)
    }

    DateInputMatches(field, item) {
        observed := item.TypedDate ? EacDateTimeSuggestions.ObservedTypedToken(field, this.Tracker.DateRun)
            : this.ObservedDateAlias(field)
        label := ""
        expectedLabel := this.Target && this.Target.HasOwnProp("DateLabel") ? this.Target.DateLabel : ""
        return item.DateToken == observed && EacDateTimeSuggestions.Matches(field, observed, item.TypedDate, &label)
            && label == expectedLabel
    }
    WordInputMatches(field, target) {
        if !target.HasOwnProp("AppendedWord")
            return EacFieldGuard.Matches(field, this.Tracker.Word)
        return EacFieldGuard.MatchesAppended(field, this.Tracker.Word)
            && EacFieldGuard.SamePosition(field, target.Field)
            && field.Before == target.Field.Before && field.After == target.Field.After
    }

    SelectedLearned() => this.Navigating && this.Selected >= 1 && this.Selected <= this.Items.Length
        && IsObject(this.Items[this.Selected]) && this.Items[this.Selected].HasOwnProp("Learned") && this.Items[this.Selected].Learned

    DeleteLearned(item) {
        generation := this.Tracker.Generation
        if this.Accepting || this.Sending || !this.Visible || !this.Target || !this.SelectedLearned()
            || this.Items[this.Selected] != item || this.ShownGeneration != generation
            || !this.Config.Enabled || !this.Target.Policy.Enabled || !this.Target.Policy.Keys
            return false
        snapshot := this.Snapshot()
        if !snapshot || !snapshot.Policy.Enabled || !snapshot.Policy.Keys
            || snapshot.Context.Key != this.Target.Context.Key || snapshot.Ime.Key != this.Target.Ime.Key
            || !EacFieldGuard.SameTarget(snapshot.Field, this.Target.Field)
            || !EacFieldGuard.SamePosition(snapshot.Field, this.Target.Field)
            || !this.WordInputMatches(snapshot.Field, this.Target)
            || !EacFieldGuard.StillFocused(snapshot.Field, snapshot.Context)
            return false
        current := this.CurrentContext()
        ime := this.Ime.GetState(snapshot.Context)
        if !current || current.Key != snapshot.Context.Key || !ime.Allowed || ime.Key != snapshot.Ime.Key
            || generation != this.Tracker.Generation || !this.SelectedLearned() || this.Items[this.Selected] != item
            return false
        ; Bound SQL rechecks manual/blocked state under a write transaction.
        ; A failed write never pretends that the candidate was deleted.
        if !this.User.ForgetLearned(item.Norm)
            return false
        this.Pending := []
        this.ClearSelection()
        this.ShownGeneration := -1
        this.Refresh()
        return true
    }
    CanReleaseDelete(*) => this.DeleteLatched
    ArmDelete() {
        if !this.DeleteActionArmed {
            this.DeleteArmedSerial := this.DeleteReleaseSerial
            this.DeleteArmedItem := this.Items[this.Selected]
            this.DeleteActionArmed := true
        }
        return true
    }
    ReleaseDelete(*) {
        this.DeleteReleaseSerial += 1
        this.DeleteLatched := false
    }
    CandidateCount() => this.Expanded ? this.Items.Length : Min(this.Config.InitialCandidates, this.Items.Length)
    ArmEnter() {
        if !this.EnterActionArmed {
            this.EnterArmedSerial := this.EnterReleaseSerial
            this.EnterActionArmed := true
        }
        return true
    }
    CanReleaseEnter(*) => this.EnterLatched
    ReleaseEnter(*) {
        this.EnterReleaseSerial += 1
        this.EnterLatched := false
    }

    CanReleaseTab(*) => this.TabLatched
    ReleaseTab(*) {
        this.TabReleaseSerial += 1
        this.TabLatched := false
    }

    WatchNumberRelease(vk, *) => vk = this.NumberLatchedVk || this.NumberProof && this.NumberProof.Binding.Vk = vk

    ReleaseNumber(vk, *) {
        if vk = this.NumberLatchedVk
            this.NumberLatchedVk := 0
        if this.NumberProof && this.NumberProof.Binding.Vk = vk
            this.NumberProof.Released := true
    }

    RenderSelection() {
        if this.Selected >= this.Config.InitialCandidates
            this.Expanded := true
        if this.Target && this.Target.Field.HasOwnProp("Identity") && this.Target.Field.Anchor {
            this.Gui.Show(this.Items, this.Selected, this.Target.Field.Anchor, this.CandidateCount())
            if !this.Visible
                this.Gui.Hide()
        } else
            this.Refresh()
    }

    Commit() {
        EacHangWatch.Trace(3)
        if this.Accepting && this.Selected < 1
            return false
        generation := this.Tracker.Generation
        target := this.Target
        snapshot := this.Snapshot()
        if !snapshot || !snapshot.Policy.Enabled || !target || target != this.Target || snapshot.Context.Key != target.Context.Key
            || snapshot.Ime.Key != target.Ime.Key
            || !EacFieldGuard.SameTarget(snapshot.Field, target.Field)
            || (snapshot.Field.HasOwnProp("Identity") && !EacFieldGuard.SamePosition(snapshot.Field, target.Field))
            || !this.Visible || this.Selected < 1 || this.Selected > this.Items.Length {
            this.Reset()
            return false
        }
        item := this.Items[this.Selected]
        dateEdit := item.HasOwnProp("DateToken")
        appended := target.HasOwnProp("AppendedWord")
        prefix := dateEdit ? item.DateToken : this.Tracker.Word
        replace := false
        if dateEdit {
            if target != this.Target || this.ShownGeneration != generation
                || !this.DateInputMatches(snapshot.Field, item)
                || !EacFieldGuard.SamePosition(snapshot.Field, target.Field) {
                this.Reset()
                return false
            }
            replace := item.ReplaceToken
            suffix := replace ? item.Word : SubStr(item.Word, StrLen(prefix) + 1)
        } else {
            if !this.WordInputMatches(snapshot.Field, target) {
                this.Reset()
                return false
            }
            word := EacSuggestionEngine.CompletionWord(item, prefix)
            if StrLower(SubStr(word, 1, StrLen(prefix))) != StrLower(prefix) {
                this.Reset()
                return false
            }
            suffix := SubStr(word, StrLen(prefix) + 1)
        }
        if suffix = ""
            return false
        verifiedIme := this.Ime.GetState(snapshot.Context)
        if !verifiedIme.Allowed || verifiedIme.Key != snapshot.Ime.Key
            || !EacFieldGuard.StillFocused(snapshot.Field, snapshot.Context) {
            this.Reset()
            return false
        }
        current := EacFieldGuard.Context()
        finalIme := this.Ime.GetState(snapshot.Context)
        if !current || current.Key != snapshot.Context.Key || !finalIme.Allowed
            || finalIme.Key != snapshot.Ime.Key || generation != this.Tracker.Generation || !this.Visible
            || this.Target != target || this.ShownGeneration != generation
            || this.Selected < 1 || this.Selected > this.Items.Length || this.Items[this.Selected] != item {
            this.Reset()
            return false
        }
        this.Sending := true
        try {
            if !dateEdit
                this.Hide()
            SendLevel 0
            if replace
                SendInput "{Backspace " StrLen(prefix) "}{Text}" suffix
            else
                SendText suffix
            if dateEdit {
                this.Hide()
                this.Tracker.Reset()
                this.ResetLearning()
                if snapshot.Policy.Learning && item.HasOwnProp("FormatId")
                    this.User.ObserveDateFormat(item.FormatId)
            } else {
                this.Tracker.Word := prefix suffix
                this.Tracker.Learned := true
                this.Tracker.Generation += 1
                observation := this.LearningTracker.Complete(suffix, prefix suffix, snapshot.Context.Key)
                if !appended
                    this.Pending.Push(observation)
            }
            this.CommitCount += 1
        } finally {
            this.Sending := false
        }
        SetTimer this.RefreshCallback, -this.Config.DebounceMs
        return true
    }

    InstallKeys() {
        for binding in this.BuildBindings() {
            HotIf binding.Condition
            Hotkey "$" binding.Key, ObjBindMethod(this, "Action", binding)
            HotIf
            this.KeyBindings.Push(binding)
            if this.IsPlainNumber(binding) {
                release := "~*" binding.Key " up"
                condition := ObjBindMethod(this, "WatchNumberRelease", binding.Vk)
                HotIf condition
                Hotkey release, ObjBindMethod(this, "ReleaseNumber", binding.Vk)
                HotIf
                this.ReleaseBindings.Push({Key: release, Condition: condition})
            }
        }
        ; Key-up must not depend on InputHook: suppressed hotkey events can
        ; bypass its notifications. The passive fallback observes ordinary key
        ; releases without changing their native behavior.
        condition := ObjBindMethod(this, "CanReleaseEnter")
        HotIf condition
        Hotkey "$*Enter up", ObjBindMethod(this, "ReleaseEnter")
        this.ReleaseBindings.Push({Key: "*Enter up", Condition: condition})
        HotIf
        Hotkey "~*Enter up", ObjBindMethod(this, "ReleaseEnter")
        this.ReleaseBindings.Push({Key: "~*Enter up", Condition: false})
        condition := ObjBindMethod(this, "CanReleaseTab")
        HotIf condition
        Hotkey "$*Tab up", ObjBindMethod(this, "ReleaseTab")
        this.ReleaseBindings.Push({Key: "*Tab up", Condition: condition})
        HotIf
        Hotkey "~*Tab up", ObjBindMethod(this, "ReleaseTab")
        this.ReleaseBindings.Push({Key: "~*Tab up", Condition: false})
        condition := ObjBindMethod(this, "CanReleaseDelete")
        HotIf condition
        Hotkey "$*Delete up", ObjBindMethod(this, "ReleaseDelete")
        this.ReleaseBindings.Push({Key: "*Delete up", Condition: condition})
        HotIf
        Hotkey "~*Delete up", ObjBindMethod(this, "ReleaseDelete")
        this.ReleaseBindings.Push({Key: "~*Delete up", Condition: false})
    }

    BuildBindings() {
        definitions := [[this.Config.AcceptKey, "accept"], [this.Config.NextKey, "next"],
            [this.Config.PreviousKey, "previous"], [this.Config.CancelKey, "cancel"],
            ["Enter", "accept"]]
        ; Standard conversion keys are candidate-only aliases. Explicit custom
        ; shortcuts remain authoritative when an alias has the same spelling.
        aliases := [["Tab", "next"], ["+Tab", "previous"], ["Down", "next"], ["Up", "previous"]]
        primary := Map()
        for definition in definitions
            primary[StrLower(definition[1])] := true
        if !primary.Has("^delete")
            definitions.Push(["^Delete", "forget"])
        for alias in aliases
            if !primary.Has(StrLower(alias[1]))
                definitions.Push([alias[1], alias[2], 0, true])
        loop 9 {
            definitions.Push([this.Config.DirectModifier A_Index, "number", A_Index])
            definitions.Push([String(A_Index), "number", A_Index, true])
            definitions.Push(["Numpad" A_Index, "number", A_Index, true])
        }
        used := Map(), bindings := []
        for definition in definitions {
            key := definition[1]
            if key = ""
                continue
            if used.Has(StrLower(key))
                throw Error("Duplicate candidate hotkey: " key)
            used[StrLower(key)] := true
            if !RegExMatch(key, "^([\^!+#]*)([A-Za-z0-9]+)$", &match)
                throw Error("Candidate keys support simple ^!+# modifiers and one key")
            numberAlias := definition.Length >= 4 && definition[4] && definition[2] = "number"
            if match[1] = "" && !numberAlias && !RegExMatch(match[2], "i)^(?:Tab|Enter|Esc|Escape|Up|Down|F\d+)$")
                throw Error("Unmodified text keys cannot be candidate hotkeys")
            mask := (InStr(match[1], "^") ? 1 : 0) | (InStr(match[1], "!") ? 2 : 0)
                | (InStr(match[1], "+") ? 4 : 0) | (InStr(match[1], "#") ? 8 : 0)
            binding := {Key: key, Action: definition[2], Number: definition.Length >= 3 ? definition[3] : 0,
                StyleOnly: definition.Length >= 4 ? definition[4] : false,
                Vk: GetKeyVK(match[2]), Modifiers: mask}
            binding.Condition := ObjBindMethod(this, "HotkeyCondition", binding)
            bindings.Push(binding)
        }
        return bindings
    }

    Modifiers() => (GetKeyState("Ctrl") ? 1 : 0) | (GetKeyState("Alt") ? 2 : 0)
        | (GetKeyState("Shift") ? 4 : 0) | ((GetKeyState("LWin") || GetKeyState("RWin")) ? 8 : 0)

    DiagnosticPacket(query := 0, *) {
        ; Read-only, cached numeric status. No field text, word, URL or title.
        if query = 15
            return (this.NavigationPending ? 1 : 0) | (this.QueuedAccept ? 2 : 0) | (this.QueuedNavigation.Length << 8)
        if query = 2
            return EacUiaFieldProvider.Stage | (EacUia.LastProperty << 8) | (EacUia.LastVariantType << 32)
        if query = 3
            return EacUia.LastHresult
        if query = 4
            return EacUiaFieldProvider.BoundsStart
        if query = 5
            return EacUiaFieldProvider.BoundsEnd
        if query = 6
            return EacUiaFieldProvider.BoundsFlags
        if query = 7
            return EacUiaFieldProvider.LastControlType
        if query = 8
            return EacUiaFieldProvider.FocusStage | (EacUia.MsaaStage << 8)
        if query = 9
            return EacUia.MsaaState
        if query = 10
            return this.HasOwnProp("LastTabDecision") ? this.LastTabDecision : 0
        if query = 11
            return this.Ime.LastFailure
        if query = 12
            return StrLen(this.Tracker.Word) | (this.Tracker.Blocked ? 256 : 0)
        if query = 13
            return this.Tracker.Generation | (this.ShownGeneration << 32)
        if query = 14
            return this.ReconcileCount
        reasons := ["OK", "Disabled", "NoContext", "UnknownField", "UIAUnsafeField",
            "UIAWindowMismatch", "UIAReadOnlyOrRange", "UIARange", "UIATextUnit",
            "UIACaretUnavailable", "TextChanged", "FocusChanged", "UIAUnavailable",
            "NativeIMEPriority", "IMEChanged", "UnknownIME", "UnknownLayout", "Field"]
        code := 0
        if this.HasOwnProp("SafetyReason")
            for index, reason in reasons
                if reason = this.SafetyReason
                    code := index
        return (this.Config.Enabled ? 1 : 0) | (this.Visible ? 2 : 0) | (this.Navigating ? 4 : 0)
            | (this.HasOwnProp("Hook") && this.Hook.InProgress ? 8 : 0)
            | (this.Items.Length << 4) | (this.Selected << 8) | (code << 16) | (this.CommitCount << 32)
    }
}

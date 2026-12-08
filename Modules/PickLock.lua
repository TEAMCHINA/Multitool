-- PickLock: as a rogue, when a locked box sits in the trade window's "will not be traded" slot, a
-- Pick Lock button appears under the trade window, and the Interact key does the same. First press
-- casts Pick Lock on that slot; the next press, once the trade has taken the spell, accepts the
-- trade. (Casting and accepting are protected actions, so each needs your own key press.)
local _, ns = ...
local Multitool = ns.Multitool

local PickLock = Multitool:RegisterModule("PickLock", {
    desc = "Rogue: Pick Lock button on lockboxes in the trade window's no-trade slot.",
})

local PICK_LOCK_ID = 1804
local NO_TRADE_SLOT = 7 -- TRADE_ENCHANT_SLOT: the "will not be traded" slot
local button
local scanner
local owner = CreateFrame("Frame") -- holds the override bindings

local function spellName()
    return (C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(PICK_LOCK_ID))
        or (GetSpellInfo and GetSpellInfo(PICK_LOCK_ID)) or "Pick Lock"
end

local function knowsPickLock()
    if C_SpellBook and C_SpellBook.IsSpellKnown then return C_SpellBook.IsSpellKnown(PICK_LOCK_ID) end
    return IsSpellKnown and IsSpellKnown(PICK_LOCK_ID)
end

-- Is the trade partner's item in the no-trade slot a locked box? Read from its tooltip.
local function lockedItemInSlot()
    if not GetTradeTargetItemLink(NO_TRADE_SLOT) then return false end
    scanner = scanner or CreateFrame("GameTooltip", "MultitoolPickLockScanner", nil, "GameTooltipTemplate")
    scanner:SetOwner(UIParent, "ANCHOR_NONE")
    scanner:SetTradeTargetItem(NO_TRADE_SLOT)
    for i = 1, scanner:NumLines() do
        local line = _G["MultitoolPickLockScannerTextLeft" .. i]
        if line and line:GetText() == LOCKED then return true end
    end
    return false
end

local pickMacro, pickText

-- /mtpl turns on a trace of a trade: the cast press, every trade/cast event with its timing, the
-- mode decisions and the accept attempt. It collects in the copy window (Multitool.ShowCopy).
local tracing = false
local traceLines, traceStart = {}, 0
local traceTimer
local function dbg(msg)
    if not tracing then return end
    local now = GetTime()
    if #traceLines == 0 then traceStart = now end
    traceLines[#traceLines + 1] = ("+%.2fs %s"):format(now - traceStart, tostring(msg))
    if traceTimer then traceTimer:Cancel() end
    -- Shown a moment after the last line, so one window covers the whole sequence.
    traceTimer = C_Timer.NewTimer(1.0, function()
        traceTimer = nil
        Multitool.ShowCopy(table.concat(traceLines, "\n"))
    end)
end
-- A spell cast on the no-trade slot is held by the trade and only lands when both sides accept,
-- so the box still reads Locked until the trade completes. After the cast press, the trade takes
-- the spell a moment later (TRADE_TARGET_ITEM_CHANGED), and only then does the button (and
-- Interact) switch to accepting. Accepting earlier would be cancelled by that very change.
-- (The addon can't accept for you: AcceptTrade is a protected function, so it has to be your press.)
local sent, sentAt = false, 0
local applied = false -- the trade has taken the spell

-- "pick": cast Pick Lock on the slot. "accept": click the Trade button (shown once the trade has
-- taken the spell).
local function setMode(mode)
    if mode == "accept" then
        button:SetAttribute("macrotext", "/click TradeFrameTradeButton")
        button:SetText(TRADE_ACCEPT or "Accept Trade")
    else
        button:SetAttribute("macrotext", pickMacro)
        button:SetText(pickText)
    end
end

local function update(_, event)
    if event == "PLAYER_REGEN_DISABLED" then
        -- Still allowed here: lockdown starts right after this event.
        ClearOverrideBindings(owner)
        return
    end
    if event == "TRADE_SHOW" or event == "TRADE_CLOSED" then sent, applied = false, false end
    if not button or InCombatLockdown() then return end
    local _, class = UnitClass("player")
    local mode
    if PickLock.active and class == "ROGUE" and TradeFrame and TradeFrame:IsShown() and knowsPickLock() then
        local hasItem = GetTradeTargetItemLink(NO_TRADE_SLOT) ~= nil
        local locked = hasItem and lockedItemInSlot()
        dbg(("update(%s): hasItem=%s locked=%s sent=%s applied=%s"):format(tostring(event), tostring(hasItem),
            tostring(locked), tostring(sent), tostring(applied)))
        if not hasItem then
            sent, applied = false, false
        elseif applied and event == "TRADE_TARGET_ITEM_CHANGED" and locked and GetTime() - sentAt > 1 then
            sent, applied = false, false -- the partner swapped in a different box
        end
        if hasItem and sent and applied then
            mode = "accept"
        elseif locked then
            mode = "pick"
        end
    end
    dbg("update: mode=" .. tostring(mode))
    if mode then
        setMode(mode)
        button:ClearAllPoints()
        button:SetPoint("TOP", TradeFrame, "BOTTOM", 0, 2)
        button:Show()
        -- The Interact key presses the button (as in Fishing).
        ClearOverrideBindings(owner)
        for _, key in ipairs({ GetBindingKey("INTERACTTARGET") }) do
            SetOverrideBindingClick(owner, true, key, "MultitoolPickLockButton")
        end
    else
        button:Hide()
        ClearOverrideBindings(owner)
    end
end

function PickLock:OnInit()
    local name = spellName()
    button = CreateFrame("Button", "MultitoolPickLockButton", UIParent,
        "SecureActionButtonTemplate,UIPanelButtonTemplate")
    button:SetSize(140, 26)
    pickText = name
    pickMacro = ("/cast %s\n/click TradeRecipientItem%dItemButton")
        :format(name, NO_TRADE_SLOT)
    button:SetFrameStrata("HIGH")
    button:RegisterForClicks("AnyUp", "AnyDown")
    button:SetAttribute("type", "macro")
    setMode("pick")
    button:Hide()
    -- After the cast press, wait for the trade to take the spell, then switch to accept-only.
    button:HookScript("PostClick", function()
        dbg(("button pressed: macro=%s sent=%s"):format(
            button:GetAttribute("macrotext") == pickMacro and "pick" or "accept", tostring(sent)))
        if not sent and button:GetAttribute("macrotext") == pickMacro then
            sent, sentAt, applied = true, GetTime(), false
            -- If no item-changed event ever arrives, switch anyway after a moment.
            C_Timer.After(1.0, function()
                if sent and not applied then
                    applied = true
                    dbg("no item-changed event within 1s: switching to accept anyway")
                    update()
                end
            end)
        end
    end)
    local events = CreateFrame("Frame")
    local UPDATE_EVENTS = {
        TRADE_SHOW = true, TRADE_CLOSED = true, TRADE_UPDATE = true, TRADE_TARGET_ITEM_CHANGED = true,
        PLAYER_REGEN_ENABLED = true, PLAYER_REGEN_DISABLED = true, UPDATE_BINDINGS = true,
    }
    for e in pairs(UPDATE_EVENTS) do events:RegisterEvent(e) end
    -- Extra events, only to show in the trace.
    for _, e in ipairs({ "TRADE_ACCEPT_UPDATE", "TRADE_PLAYER_ITEM_CHANGED", "TRADE_MONEY_CHANGED",
        "TRADE_REQUEST_CANCEL", "UI_ERROR_MESSAGE", "UI_INFO_MESSAGE" }) do
        pcall(events.RegisterEvent, events, e) -- an event this client doesn't know is just skipped
    end
    for _, e in ipairs({ "UNIT_SPELLCAST_SENT", "UNIT_SPELLCAST_START", "UNIT_SPELLCAST_SUCCEEDED",
        "UNIT_SPELLCAST_FAILED", "UNIT_SPELLCAST_INTERRUPTED", "UNIT_SPELLCAST_FAILED_QUIET" }) do
        pcall(events.RegisterUnitEvent, events, e, "player")
    end
    events:SetScript("OnEvent", function(self, event, ...)
        if tracing then
            local args = {}
            for i = 1, select("#", ...) do args[i] = tostring((select(i, ...))) end
            dbg("event " .. event .. (#args > 0 and (" (" .. table.concat(args, ", ") .. ")") or ""))
        end
        if not UPDATE_EVENTS[event] then return end
        if sent and not applied and event == "TRADE_TARGET_ITEM_CHANGED" then
            applied = true -- the trade took the spell; accepting is safe from here
            dbg("trade took the spell: switching to accept")
        end
        update(self, event)
    end)
end

SLASH_MTPL1 = "/mtpl"
SlashCmdList["MTPL"] = function()
    tracing = not tracing
    wipe(traceLines)
    Multitool.Print("PickLock trace " .. (tracing and "on: do a trade with a lockbox; the log opens afterwards" or "off"))
end

function PickLock:OnEnable()
    self.active = true
    update()
end

function PickLock:OnDisable()
    self.active = false
    update()
end

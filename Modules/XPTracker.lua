-- XPTracker: a stopwatch for experience, laid out like the GoldTracker. Starts when the game loads
-- (or when you press reset) and shows the XP gained since, the time elapsed and XP per hour, plus
-- the last 5 kills: mob level, name, XP given and how many more kills like it a level would take.
-- Hidden by default at the level cap; once you show or hide it yourself that choice is kept.
-- Nothing about the run is saved: a reload or a new session starts a new one.
-- /mtxp [show|hide|reset]; with no argument it toggles the window.
local _, ns = ...
local Multitool = ns.Multitool

local XPTracker = Multitool:RegisterModule("XPTracker", {
    desc = "XP gained, time, XP per hour and the last 5 kills (/mtxp show|hide|reset). Hidden at level 60 by default.",
    perCharacter = true,   -- shown/hidden and window position are saved per character
    defaults = { point = "CENTER", x = 0, y = 0 },   -- window state only, not the run; "shown" is set on first init
})

local MAX_LEVEL = 60
local KILLS = 5
local TITLE_H = 20
local ROW_H = 14

local startTime, pausedTime
local gained = 0
local lastXP, lastMax, lastLevel
local ring = {}   -- the last KILLS distinct mobs killed, newest first (ring[1] is the top row)
local mobLevels = {}                          -- mob name -> level, learnt from target / mouseover / nameplates
local killPattern
local frame

-- nil for a secret value (restricted data the addon may read but not store or index by).
local function plain(v)
    if type(issecretvalue) == "function" and issecretvalue(v) then return nil end
    return v
end

local function thousands(n)
    n = math.floor(n + 0.5)
    local s = tostring(math.abs(n)):reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
    return (n < 0 and "-" or "") .. s
end

local function clock(sec)
    sec = math.floor(sec)
    return ("%d:%02d:%02d"):format(sec / 3600, (sec / 60) % 60, sec % 60)
end

-- Turns a game format string ("%s dies, you gain %d experience.") into a capture pattern.
local function toPattern(fmt)
    fmt = fmt:gsub("([%^%$%(%)%%%.%[%]%*%+%-%?])", "%%%1")
    fmt = fmt:gsub("%%%%s", "(.+)"):gsub("%%%%d", "(%%d+)")
    return fmt
end

local function reset()
    startTime = GetTime()
    pausedTime = nil
    gained = 0
    wipe(ring)
    if frame then frame.pause:SetPaused(false) end
end

local function togglePause()
    if pausedTime then
        startTime = startTime + (GetTime() - pausedTime)
        pausedTime = nil
        frame.pause:SetPaused(false)
    else
        pausedTime = GetTime()
        frame.pause:SetPaused(true)
    end
end

local function addKill(name, xp)
    local lvl = mobLevels[name]
    -- Same mob (name and level) already listed: drop the old entry so the new one takes the top row.
    for i = #ring, 1, -1 do
        if ring[i].name == name and ring[i].level == lvl then table.remove(ring, i) end
    end
    table.insert(ring, 1, { level = lvl, name = name, xp = xp })
    ring[KILLS + 1] = nil   -- the oldest falls off the end
end

local function update()
    if not (frame and frame:IsShown()) then return end
    local elapsed = (pausedTime or GetTime()) - startTime
    frame.xp:SetText(thousands(gained) .. " XP")
    frame.time:SetText(clock(elapsed))
    -- Under a few seconds the rate is meaningless noise.
    local remaining = (UnitXPMax("player") or 0) - (UnitXP("player") or 0)
    if elapsed >= 5 then
        local perSec = gained / elapsed
        local text = thousands(perSec * 3600) .. " XP/hr"
        if perSec > 0 and remaining > 0 then
            local mins = math.ceil(remaining / perSec / 60)
            local h, m = math.floor(mins / 60), mins % 60
            text = text .. (" (%s to level)"):format(h > 0 and ("%dhr %dm"):format(h, m) or ("%dm"):format(m))
        end
        frame.rate:SetText(text)
    else
        frame.rate:SetText("--")
    end
    for i = 1, KILLS do
        local row = frame.rows[i]
        local k = ring[i]
        if k then
            local lvl = k.level
            row.lvl:SetText(lvl and (lvl > 0 and lvl or "??") or "?")
            row.name:SetText(k.name)
            row.xp:SetText("+" .. thousands(k.xp))
            row.need:SetText(k.xp > 0 and remaining > 0 and thousands(math.ceil(remaining / k.xp)) or "-")
        else
            row.lvl:SetText("") row.name:SetText("") row.xp:SetText("") row.need:SetText("")
        end
    end
end

local function setShown(on)
    XPTracker.settings.shown = on and true or false
    if frame then frame:SetShown(on) end
    update()
end

-- A small button with a picture, a hover highlight and a tooltip (text may be a function).
local function iconButton(parent, texture, tip, onClick, size)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(size or 23, size or 23)
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetAllPoints()
    b.icon:SetTexture(texture)
    b:SetHighlightTexture("Interface/Buttons/UI-Common-MouseHilight", "ADD")
    b:SetScript("OnClick", onClick)
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:SetText(type(tip) == "function" and tip() or tip)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", GameTooltip_Hide)
    return b
end

local function build()
    local s = XPTracker.settings
    local f = CreateFrame("Frame", "MultitoolXPTracker", UIParent, "BackdropTemplate")
    local rowsTop = TITLE_H + 66   -- includes padding under the column headings
    f:SetSize(280, rowsTop + KILLS * ROW_H + 8)
    f:SetPoint(s.point, UIParent, s.point, s.x, s.y)
    f:SetBackdrop({ bgFile = "Interface/Buttons/WHITE8x8", edgeFile = "Interface/Tooltips/UI-Tooltip-Border",
        edgeSize = 10, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
    f:SetBackdropColor(0.05, 0.05, 0.05, 0.8)
    f:SetMovable(true) f:EnableMouse(true) f:SetClampedToScreen(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local p, _, _, x, y = self:GetPoint()
        s.point, s.x, s.y = p, x, y
    end)

    -- Title bar: name on the left, close on the right.
    local bar = f:CreateTexture(nil, "BACKGROUND", nil, 1)
    bar:SetPoint("TOPLEFT", 3, -3)
    bar:SetPoint("TOPRIGHT", -3, -3)
    bar:SetHeight(TITLE_H)
    bar:SetColorTexture(0.18, 0.18, 0.2, 0.95)
    f.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    f.title:SetPoint("LEFT", bar, "LEFT", 6, 0)
    f.title:SetText("XP Tracker")
    f.close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    f.close:SetSize(TITLE_H + 2, TITLE_H + 2)
    f.close:SetPoint("RIGHT", bar, "RIGHT", 2, 0)
    f.close:SetScript("OnClick", function() setShown(false) end)

    -- Pause/play, alone on the right.
    f.pause = iconButton(f, "Interface/TimeManager/PauseButton",
        function() return pausedTime and "Resume" or "Pause" end, togglePause)
    f.pause:SetPoint("TOPRIGHT", -8, -(TITLE_H + 6))
    function f.pause:SetPaused(paused)
        self.icon:SetTexture(paused and "Interface/TimeManager/PlayButton" or "Interface/TimeManager/PauseButton")
    end
    f.xp = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    f.xp:SetPoint("TOPLEFT", 9, -(TITLE_H + 10))
    -- Reset: just after the XP figure, drawn as the bare icon (no border).
    f.reset = iconButton(f, "Interface/Buttons/UI-RefreshButton", "Reset", function() reset() update() end, 18)
    f.reset:SetPoint("LEFT", f.xp, "RIGHT", 6, 0)
    f.time = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.time:SetPoint("TOPLEFT", 9, -(TITLE_H + 34))
    f.rate = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.rate:SetPoint("TOPRIGHT", -9, -(TITLE_H + 34))
    f.rate:SetJustifyH("RIGHT")

    -- Column headings, then the kill rows (newest first).
    local function cell(y, template, justify, left, right)
        local fs = f:CreateFontString(nil, "OVERLAY", template)
        fs:SetJustifyH(justify)
        if left then fs:SetPoint("TOPLEFT", left, -y) end
        if right then fs:SetPoint("TOPRIGHT", right, -y) end
        return fs
    end
    local headY = TITLE_H + 48
    local function heading(text, justify, left, right)
        local fs = cell(headY, "GameFontNormalSmall", justify, left, right)
        fs:SetText(text)
    end
    heading("Lv", "LEFT", 9)
    heading("Mob", "LEFT", 36)
    heading("XP", "RIGHT", nil, -62)
    heading("To lvl", "RIGHT", nil, -9)

    f.rows = {}
    for i = 1, KILLS do
        local y = rowsTop + (i - 1) * ROW_H - 2
        local row = {}
        row.lvl = cell(y, "GameFontHighlightSmall", "LEFT", 9)
        row.name = cell(y, "GameFontHighlightSmall", "LEFT", 36)
        row.name:SetWidth(130) row.name:SetWordWrap(false)
        row.xp = cell(y, "GameFontHighlightSmall", "RIGHT", nil, -62)
        row.need = cell(y, "GameFontHighlightSmall", "RIGHT", nil, -9)
        f.rows[i] = row
    end

    local acc = 0
    f:SetScript("OnUpdate", function(_, dt)
        acc = acc + dt
        if acc >= 0.5 then acc = 0 update() end
    end)
    f:SetShown(s.shown)
    return f
end

local function learnLevel(unit)
    if UnitExists(unit) and not UnitIsPlayer(unit) then
        -- Names and levels can come back as secret values, which can't be used as keys.
        local name, lvl = plain(UnitName(unit)), plain(UnitLevel(unit))
        if name and lvl then mobLevels[name] = lvl end
    end
end

local function onXPUpdate()
    local xp, max, level = UnitXP("player"), UnitXPMax("player"), UnitLevel("player")
    if lastXP and not pausedTime then
        local delta = xp - lastXP
        if level > lastLevel then delta = (lastMax - lastXP) + xp end   -- levelled up: count the rest of the old bar
        if delta > 0 then gained = gained + delta end
    end
    lastXP, lastMax, lastLevel = xp, max, level
end

function XPTracker:OnInit()
    if self.settings.shown == nil then self.settings.shown = UnitLevel("player") < MAX_LEVEL end
    killPattern = toPattern(COMBATLOG_XPGAIN_FIRSTPERSON or "%s dies, you gain %d experience.")
    lastXP, lastMax, lastLevel = UnitXP("player"), UnitXPMax("player"), UnitLevel("player")
    reset()
    frame = build()
    local ev = CreateFrame("Frame")
    ev:RegisterEvent("PLAYER_XP_UPDATE")
    ev:RegisterEvent("PLAYER_LEVEL_UP")
    ev:RegisterEvent("CHAT_MSG_COMBAT_XP_GAIN")
    ev:RegisterEvent("PLAYER_TARGET_CHANGED")
    ev:RegisterEvent("UPDATE_MOUSEOVER_UNIT")
    ev:RegisterEvent("NAME_PLATE_UNIT_ADDED")
    ev:RegisterEvent("PLAYER_ENTERING_WORLD")
    ev:SetScript("OnEvent", function(self, event, arg1)
        if not Multitool:IsEnabled("XPTracker") then return end
        if event == "PLAYER_XP_UPDATE" or event == "PLAYER_LEVEL_UP" then
            onXPUpdate()
        elseif event == "CHAT_MSG_COMBAT_XP_GAIN" then
            local msg = plain(arg1)
            local name, amount
            if type(msg) == "string" then name, amount = msg:match(killPattern) end
            if name and amount then addKill(name, tonumber(amount)) end
        elseif event == "PLAYER_TARGET_CHANGED" then
            learnLevel("target")
        elseif event == "UPDATE_MOUSEOVER_UNIT" then
            learnLevel("mouseover")
        elseif event == "NAME_PLATE_UNIT_ADDED" then
            learnLevel(arg1)
        elseif event == "PLAYER_ENTERING_WORLD" then
            lastXP, lastMax, lastLevel = UnitXP("player"), UnitXPMax("player"), UnitLevel("player")
        end
        update()
    end)
    update()
end

function XPTracker:OnEnable()
    if frame then frame:SetShown(self.settings.shown) end
end
function XPTracker:OnDisable()
    if frame then frame:Hide() end
end

SLASH_MTXP1 = "/mtxp"
SlashCmdList["MTXP"] = function(arg)
    if not Multitool:IsEnabled("XPTracker") then
        Multitool.Print("XPTracker is off (/mtool on XPTracker)")
        return
    end
    arg = (arg or ""):lower():match("^%s*(%S*)")
    if arg == "show" then
        setShown(true)
    elseif arg == "hide" then
        setShown(false)
    elseif arg == "reset" then
        reset() update()
    elseif arg == "" then
        setShown(not frame:IsShown())
    else
        Multitool.Print("usage: /mtxp [show|hide|reset]")
    end
end

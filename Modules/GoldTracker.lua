-- GoldTracker: a stopwatch for gold. Starts when the game loads (or when you press reset) from your
-- current gold, and shows the gold gained since, the time elapsed, and gold per hour.
-- Nothing about the run is saved: a reload or a new session starts a new one.
-- /mtgt [show|hide|reset]; with no argument it toggles the window.
local _, ns = ...
local Multitool = ns.Multitool

local GoldTracker = Multitool:RegisterModule("GoldTracker", {
    desc = "Gold gained, time and gold per hour since login or reset (/mtgt show|hide|reset).",
    defaults = { shown = true, point = "CENTER", x = 0, y = 150 },   -- window state only, not the run
})

local startMoney, startTime
local pausedMoney, pausedTime   -- set while paused: the readings the run is frozen at
local frame

local function coins(copper)
    local sign = copper < 0 and "-" or ""
    copper = math.floor(math.abs(copper) + 0.5)
    local f = (C_CurrencyInfo and C_CurrencyInfo.GetCoinTextureString) or GetCoinTextureString
    if f then return sign .. f(copper) end
    return ("%s%dg %ds %dc"):format(sign, copper / 10000, (copper / 100) % 100, copper % 100)
end

local function clock(sec)
    sec = math.floor(sec)
    return ("%d:%02d:%02d"):format(sec / 3600, (sec / 60) % 60, sec % 60)
end

local function reset()
    startMoney, startTime = GetMoney(), GetTime()
    pausedMoney, pausedTime = nil, nil
    if frame then frame.pause:SetPaused(false) end
end

-- Pausing freezes the clock and the gold. On resuming, the start values move forward by what
-- happened while paused, so gold earned or spent during the pause isn't counted.
local function togglePause()
    if pausedTime then
        startMoney = startMoney + (GetMoney() - pausedMoney)
        startTime = startTime + (GetTime() - pausedTime)
        pausedMoney, pausedTime = nil, nil
        frame.pause:SetPaused(false)
    else
        pausedMoney, pausedTime = GetMoney(), GetTime()
        frame.pause:SetPaused(true)
    end
end

local function update()
    if not (frame and frame:IsShown()) then return end
    local gained = (pausedMoney or GetMoney()) - startMoney
    local elapsed = (pausedTime or GetTime()) - startTime
    frame.gold:SetText(coins(gained))
    if gained >= 0 then frame.gold:SetTextColor(1, 1, 1) else frame.gold:SetTextColor(1, 0.35, 0.35) end
    frame.time:SetText(clock(elapsed))
    -- Under a few seconds the rate is meaningless noise.
    frame.rate:SetText(elapsed >= 5 and (coins(gained / elapsed * 3600) .. "/hr") or "--")
end

local function setShown(on)
    GoldTracker.settings.shown = on and true or false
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

local TITLE_H = 20

local function build()
    local s = GoldTracker.settings
    local f = CreateFrame("Frame", "MultitoolGoldTracker", UIParent, "BackdropTemplate")
    f:SetSize(236, 80)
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
    f.title:SetText("Gold Tracker")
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
    f.gold = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    f.gold:SetPoint("TOPLEFT", 9, -(TITLE_H + 10))
    -- Reset: just after the gold figure, drawn as the bare icon (no border).
    f.reset = iconButton(f, "Interface/Buttons/UI-RefreshButton", "Reset", function() reset() update() end, 18)
    f.reset:SetPoint("LEFT", f.gold, "RIGHT", 6, 0)
    f.time = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.time:SetPoint("TOPLEFT", 9, -(TITLE_H + 34))
    f.rate = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.rate:SetPoint("TOPRIGHT", -9, -(TITLE_H + 34))
    f.rate:SetJustifyH("RIGHT")

    local acc = 0
    f:SetScript("OnUpdate", function(_, dt)
        acc = acc + dt
        if acc >= 0.5 then acc = 0 update() end
    end)
    f:SetShown(s.shown)
    return f
end

function GoldTracker:OnInit()
    reset()
    frame = build()
    local ev = CreateFrame("Frame")
    ev:RegisterEvent("PLAYER_MONEY")
    ev:RegisterEvent("PLAYER_ENTERING_WORLD")
    ev:SetScript("OnEvent", function(self, event)
        if event == "PLAYER_ENTERING_WORLD" then
            -- Gold can read 0 until the world is up: take the starting value now, once.
            self:UnregisterEvent(event)
            reset()
        end
        update()
    end)
    update()
end

function GoldTracker:OnEnable()
    if frame then frame:SetShown(self.settings.shown) end
end
function GoldTracker:OnDisable()
    if frame then frame:Hide() end
end

SLASH_MTGT1 = "/mtgt"
SlashCmdList["MTGT"] = function(arg)
    if not Multitool:IsEnabled("GoldTracker") then
        Multitool.Print("GoldTracker is off (/mtool on GoldTracker)")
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
        Multitool.Print("usage: /mtgt [show|hide|reset]")
    end
end

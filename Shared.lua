-- Shared helpers for modules. Loaded right after Core.lua.
local _, ns = ...
local Multitool = ns.Multitool

-- Run fn once the named addon has loaded: now if it already has, else on its ADDON_LOADED.
-- For modules that extend other addons; list those under ## OptionalDeps in the toc.
local waiting = {} -- addon name -> { fn, ... }
local loadWatcher
local function isLoaded(addon)
    if C_AddOns and C_AddOns.IsAddOnLoaded then return C_AddOns.IsAddOnLoaded(addon) end
    return IsAddOnLoaded and IsAddOnLoaded(addon)
end
function Multitool:WhenLoaded(addon, fn)
    if isLoaded(addon) then
        fn()
        return
    end
    waiting[addon] = waiting[addon] or {}
    table.insert(waiting[addon], fn)
    if not loadWatcher then
        loadWatcher = CreateFrame("Frame")
        loadWatcher:RegisterEvent("ADDON_LOADED")
        loadWatcher:SetScript("OnEvent", function(_, _, name)
            local fns = waiting[name]
            if not fns then return end
            waiting[name] = nil
            for _, f in ipairs(fns) do f() end
        end)
    end
end

-- Text on the screen: the one place modules put messages at the top of the screen.
--
--   Multitool.ShowText(key, text, opts)   show (or replace) the message called `key`
--   Multitool.HideText(key)               take it away
--
-- Each key is its own message, so a persistent one ("Resting...") and a passing one (a warning)
-- don't disturb each other. Showing a key again replaces its text and restarts its timer.
-- opts (all optional):
--   color   {r, g, b}            default white
--   size    font size            default 24
--   outline "OUTLINE" / "THICKOUTLINE"   default "OUTLINE"
--   y       offset from the top of the screen, negative is down      default -100
--   hold    seconds to stay at full strength; nil = stays until HideText
--   fade    seconds to fade out after `hold`                         default 1
--   sound   "klaxon", a sound kit ID, or a sound file path; played once each time it's shown
--
-- The klaxon look and sound are borrowed from a friend's Multitool (its Warnings.lua). The sound is
-- Media/Klaxon.ogg, made by tools/gen-klaxon.sh; the game only finds a new or replaced sound file
-- after a restart, not a /reload.
local KLAXON = "Interface\AddOns\Multitool\Media\Klaxon.ogg"
local KLAXON_FALLBACK = (SOUNDKIT and SOUNDKIT.RAID_WARNING) or 8959
local textFrames = {} -- key -> frame

local function playSound(sound)
    -- On the Master channel, so it plays even with sound effects turned off.
    if sound == "klaxon" then
        if not PlaySoundFile(KLAXON, "Master") then PlaySound(KLAXON_FALLBACK, "Master") end
    elseif type(sound) == "number" then
        PlaySound(sound, "Master")
    elseif type(sound) == "string" then
        PlaySoundFile(sound, "Master")
    end
end

function Multitool.ShowText(key, text, opts)
    opts = opts or {}
    local f = textFrames[key]
    if not f then
        f = CreateFrame("Frame", "MultitoolText_" .. tostring(key), UIParent)
        f:SetSize(1024, 80)
        f:SetFrameStrata("HIGH")
        f.label = f:CreateFontString(nil, "OVERLAY")
        f.label:SetPoint("TOP")
        f.label:SetShadowOffset(2, -2)
        f.label:SetShadowColor(0, 0, 0, 1)
        f:SetScript("OnUpdate", function(self, dt)
            if not self.hold then return end
            self.elapsed = self.elapsed + dt
            if self.elapsed >= self.hold + self.fade then
                self:Hide()
            elseif self.elapsed > self.hold then
                self:SetAlpha(1 - (self.elapsed - self.hold) / self.fade)
            end
        end)
        textFrames[key] = f
    end
    local c = opts.color or { 1, 1, 1 }
    f:ClearAllPoints()
    f:SetPoint("TOP", UIParent, "TOP", 0, opts.y or -100)
    f.label:SetFont(STANDARD_TEXT_FONT, opts.size or 24, opts.outline or "OUTLINE")
    f.label:SetTextColor(c[1], c[2], c[3])
    f.label:SetText(text)
    f.hold, f.fade, f.elapsed = opts.hold, opts.fade or 1, 0
    f:SetAlpha(1)
    f:Show()
    playSound(opts.sound)
end

function Multitool.HideText(key)
    local f = textFrames[key]
    if f then f:Hide() end
end

-- The warning: big red text with the klaxon, fading after a few seconds.
function Multitool.Warn(text)
    Multitool.ShowText("warning", text, {
        color = { 1, 0.1, 0.1 }, size = 36, outline = "THICKOUTLINE", y = -140,
        hold = 4, fade = 1, sound = "klaxon",
    })
end

local copyFrame
-- Show text in a movable box that can be selected and copied (Ctrl+A, Ctrl+C). Esc closes it.
function Multitool.ShowCopy(text)
    if not copyFrame then
        local f = CreateFrame("Frame", "MultitoolCopyFrame", UIParent, "BackdropTemplate")
        f:SetSize(600, 400)
        f:SetPoint("CENTER")
        f:SetFrameStrata("DIALOG")
        f:SetBackdrop({ bgFile = "Interface/Buttons/WHITE8x8",
            edgeFile = "Interface/Buttons/WHITE8x8", edgeSize = 1 })
        f:SetBackdropColor(0, 0, 0, 0.9)
        f:SetBackdropBorderColor(0.2, 0.8, 1, 1)
        f:EnableMouse(true)
        f:SetMovable(true)
        f:RegisterForDrag("LeftButton")
        f:SetScript("OnDragStart", f.StartMoving)
        f:SetScript("OnDragStop", f.StopMovingOrSizing)
        local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
        close:SetPoint("TOPRIGHT", 2, 2)
        local hint = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        hint:SetPoint("TOPLEFT", 10, -10)
        hint:SetText("Ctrl+A then Ctrl+C to copy. Esc to close.")
        local sf = CreateFrame("ScrollFrame", "MultitoolCopyScroll", f, "UIPanelScrollFrameTemplate")
        sf:SetPoint("TOPLEFT", 10, -32)
        sf:SetPoint("BOTTOMRIGHT", -30, 10)
        local eb = CreateFrame("EditBox", nil, sf)
        eb:SetMultiLine(true)
        eb:SetFontObject(ChatFontNormal)
        eb:SetWidth(550)
        eb:SetAutoFocus(false)
        eb:SetScript("OnEscapePressed", function() f:Hide() end)
        sf:SetScrollChild(eb)
        f.edit = eb
        copyFrame = f
    end
    copyFrame.edit:SetText(text)
    copyFrame:Show()
    copyFrame.edit:SetFocus()
    copyFrame.edit:HighlightText()
end

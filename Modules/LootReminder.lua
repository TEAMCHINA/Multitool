-- LootReminder: when a boss dies in a dungeon, a chime and a big on-screen line remind you to loot it.
-- Cleared as soon as you open any loot window, or after a few seconds.
local _, ns = ...
local Multitool = ns.Multitool

local LootReminder = Multitool:RegisterModule("LootReminder", {
    desc = "Chime + on-screen reminder to loot each dungeon boss when it dies (/mtlr test).",
    defaults = { duration = 8, delay = 1.5 },
})

local frame = CreateFrame("Frame")
local alert, hideTimer
local queued -- boss name waiting for combat to end (nil = nothing queued)

local function buildAlert()
    local f = CreateFrame("Frame", "MultitoolLootReminder", UIParent)
    f:SetSize(600, 60)
    f:SetPoint("TOP", UIParent, "TOP", 0, -180)
    f:SetFrameStrata("HIGH")
    f.text = f:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
    f.text:SetAllPoints()
    f.text:SetTextColor(1, 0.82, 0)
    f:Hide()
    return f
end

local function hide()
    if hideTimer then hideTimer:Cancel() hideTimer = nil end
    if alert then alert:Hide() end
end

local function show(boss)
    alert = alert or buildAlert()
    alert.text:SetText(("Loot %s!"):format(boss and boss ~= "" and boss or "the boss"))
    alert:Show()
    PlaySound(SOUNDKIT and SOUNDKIT.READY_CHECK or 8960, "Master")
    if hideTimer then hideTimer:Cancel() end
    hideTimer = C_Timer.NewTimer(LootReminder.settings.duration, hide)
end

-- Show now, or hold it until combat ends so the timer doesn't run out mid-fight.
local function request(boss)
    if UnitAffectingCombat("player") or InCombatLockdown() then
        queued = boss or ""
    else
        show(boss)
    end
end

frame:SetScript("OnEvent", function(_, event, ...)
    if event == "ENCOUNTER_END" then
        local _, name, _, _, success = ...
        local _, instanceType = IsInInstance()
        if success == 1 and instanceType == "party" then
            -- A moment for the corpse to become lootable.
            C_Timer.After(LootReminder.settings.delay, function() request(name) end)
        end
    elseif event == "PLAYER_REGEN_ENABLED" then
        if queued then
            local boss = queued
            queued = nil
            show(boss)
        end
    elseif event == "LOOT_OPENED" then
        queued = nil
        hide()
    end
end)

function LootReminder:OnEnable()
    frame:RegisterEvent("ENCOUNTER_END")
    frame:RegisterEvent("LOOT_OPENED")
    frame:RegisterEvent("PLAYER_REGEN_ENABLED")
end

function LootReminder:OnDisable()
    frame:UnregisterAllEvents()
    queued = nil
    hide()
end

SLASH_MTLR1 = "/mtlr"
SlashCmdList["MTLR"] = function()
    request("Test Boss")
end

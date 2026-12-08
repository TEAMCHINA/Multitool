-- SaltShaker: a warning (big red text + klaxon) when your Salt Shaker is off cooldown and you're in
-- a rest area (inn or city). Once per visit: it warns again only after you leave and come back, or
-- after the next cooldown runs out. Nothing happens if the Salt Shaker isn't in your bags.
-- /mtss shows the warning as a test.
local _, ns = ...
local Multitool = ns.Multitool

local SaltShaker = Multitool:RegisterModule("SaltShaker", {
    desc = "Warns when the Salt Shaker is off cooldown while you're in a rest area (/mtss = test).",
})

local SALT_SHAKER = 15846
local POLL = 15 -- seconds; the game fires no event when a cooldown runs out
-- Bags and item cooldowns aren't reliable right after login or a loading screen: the cooldown can
-- read as ready before the real one arrives, which would warn falsely. So nothing is checked until
-- this long after entering the world (the same wait the other Multitool's gear alerts use).
local SETTLE = 3

local frame = CreateFrame("Frame")
local ticker
local warned = false
local settled = false

local function itemCount()
    return (C_Item and C_Item.GetItemCount and C_Item.GetItemCount(SALT_SHAKER)) or GetItemCount(SALT_SHAKER) or 0
end

local function hasShaker()
    return itemCount() > 0
end

local function rawCooldown()
    local getCD = (C_Container and C_Container.GetItemCooldown) or GetItemCooldown
    return getCD(SALT_SHAKER)
end

local function ready()
    local start, duration = rawCooldown()
    return not start or duration == 0 or start + duration <= GetTime()
end

local function check(source)
    if type(source) ~= "string" then source = "?" end -- a ticker passes itself, not a name
    -- In combat the game hides item cooldowns ("secret" values that can't be compared or printed),
    -- and a warning then is no use anyway. Do nothing; the next check after combat picks it up.
    if InCombatLockdown() or UnitAffectingCombat("player") then return end
    if not settled or not Multitool:IsEnabled("SaltShaker") or not hasShaker() then return end
    -- While the game is busy with item data (an auction house scan, say) the shaker's spell can
    -- briefly be missing, and its cooldown then reads 0: indistinguishable from "ready". With no
    -- spell data the reading means nothing, so skip this check rather than act on it.
    if C_Item and C_Item.GetItemSpell and not C_Item.GetItemSpell(SALT_SHAKER) then
        return
    end
    local okReady, isReady = pcall(ready)
    if not okReady then return end -- cooldown unreadable right now (secret value): try again later
    if not isReady then
        warned = false -- used: warn again when this cooldown ends
        return
    end
    if not IsResting() then
        warned = false -- left the rest area: warn again on the next visit
        return
    end
    if not warned then
        warned = true
        Multitool.Warn("SALT SHAKER READY")
    end
end

local settleTimer
frame:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_ENTERING_WORLD" then
        settled = false
        if settleTimer then settleTimer:Cancel() end
        settleTimer = C_Timer.NewTimer(SETTLE, function()
            settleTimer = nil
            settled = true
            check("settled")
        end)
    else
        check(event)
    end
end)

function SaltShaker:OnEnable()
    frame:RegisterEvent("PLAYER_ENTERING_WORLD")
    frame:RegisterEvent("PLAYER_UPDATE_RESTING")
    frame:RegisterEvent("BAG_UPDATE_COOLDOWN")
    frame:RegisterEvent("PLAYER_REGEN_ENABLED") -- out of combat: check straight away
    if not ticker then ticker = C_Timer.NewTicker(POLL, function() check("ticker") end) end
    check("enable")
end

function SaltShaker:OnDisable()
    frame:UnregisterAllEvents()
    if ticker then ticker:Cancel() ticker = nil end
end

SLASH_MTSS1 = "/mtss"
SlashCmdList["MTSS"] = function()
    Multitool.Warn("SALT SHAKER READY")
end

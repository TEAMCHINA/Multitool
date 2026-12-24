-- PersonalSpace: an on-screen alert (and optional sound) when a friendly player is standing within a few
-- yards of you, for staying clear of splash damage (fireballs, cleaves, ground effects that hit everyone near
-- the target). It never says who; only how many.
--   Group members (party/raid): exact distance from UnitDistanceSquared.
--   Other friendly players: friendly nameplates plus an item range check, so the radius snaps up to the next
--   check distance (5, 8, 10, 15 ... yards). Needs friendly nameplates on (nameplateShowFriends).
-- The game may hide some unit data from addons in combat ("secret values"); whatever comes back hidden is
-- skipped, and /mtspace debug says what was hidden on the last scans so it's clear what works.
--   /mtspace            toggle the alert on/off
--   /mtspace radius N | sound on|off | combat on|off | unlock | test | debug
local _, ns = ...
local Multitool = ns.Multitool

local PersonalSpace = Multitool:RegisterModule("PersonalSpace", {
    desc = "Alerts when a friendly player is within a few yards, e.g. to dodge splash damage (/mtspace).",
    defaults = {
        radius = 8,
        sound = true,
        soundKit = 8959,         -- SOUNDKIT.RAID_WARNING
        onlyInCombat = true,
        cooldown = 2,            -- seconds between sounds
        point = "CENTER", x = 0, y = 180,
    },
})

local issecret = issecretvalue or function() return false end
local SCAN_EVERY = 0.15
local HOLD = 0.6             -- keeps the alert up this long after the last hit so it doesn't flicker

-- range-check items by distance (yards), as in StealthPing
local ITEMS = { { 5, 37727 }, { 8, 34368 }, { 10, 32321 }, { 15, 33069 }, { 20, 10645 }, { 25, 24268 }, { 30, 835 } }

local frame, unlocked = nil, false
local lastHit, lastSound = 0, 0
local stats = {}          -- last scan, for /mtspace debug

---------------------------------------------------------------------------
-- measuring

local function itemInRange(id, unit)
    if C_Item and C_Item.IsItemInRange then return C_Item.IsItemInRange(id, unit) end
    if IsItemInRange then return IsItemInRange(id, unit) end
end

-- the range-check item for the current radius: the first one at or beyond it
local function checkItem()
    local r = PersonalSpace.settings.radius
    for _, it in ipairs(ITEMS) do
        if it[1] >= r then return it[2], it[1] end
    end
    local last = ITEMS[#ITEMS]
    return last[2], last[1]
end

local function groupUnits()
    local list = {}
    if IsInRaid() then
        for i = 1, GetNumGroupMembers() do list[#list + 1] = "raid" .. i end
    else
        for i = 1, GetNumSubgroupMembers() do list[#list + 1] = "party" .. i end
    end
    return list
end

-- true / false / nil (hidden or unavailable) for one group member
local function groupNear(unit)
    if not UnitExists(unit) or UnitIsUnit(unit, "player") then return false end
    local dead = UnitIsDeadOrGhost(unit)
    if issecret(dead) then stats.groupHidden = stats.groupHidden + 1; return nil end
    if dead then return false end
    if not UnitDistanceSquared then stats.noDistanceApi = true; return nil end
    local d, checked = UnitDistanceSquared(unit)
    if issecret(d) or issecret(checked) then stats.groupHidden = stats.groupHidden + 1; return nil end
    if not checked then return false end    -- too far or out of sight: not close
    local r = PersonalSpace.settings.radius
    return d <= r * r
end

local function nameplateNear(unit, item)
    if not UnitExists(unit) then return false end
    local player = UnitIsPlayer(unit)
    local friend = UnitIsFriend("player", unit)
    if issecret(player) or issecret(friend) then stats.plateHidden = stats.plateHidden + 1; return nil end
    if not player or not friend or UnitIsUnit(unit, "player") then return false end
    if UnitInParty(unit) or UnitInRaid(unit) then return false end   -- counted as a group member
    local near = itemInRange(item, unit)
    if issecret(near) then stats.rangeHidden = stats.rangeHidden + 1; return nil end
    if near == nil then stats.rangeUnavailable = stats.rangeUnavailable + 1 end
    return near == true
end

local function scan()
    stats = { groupHidden = 0, plateHidden = 0, rangeHidden = 0, rangeUnavailable = 0, groupChecked = 0,
        platesChecked = 0, near = 0 }
    local item = checkItem()
    for _, unit in ipairs(groupUnits()) do
        stats.groupChecked = stats.groupChecked + 1
        local ok, res = pcall(groupNear, unit)
        if ok and res then stats.near = stats.near + 1 end
        if not ok then stats.groupHidden = stats.groupHidden + 1 end
    end
    for i = 1, 40 do
        local unit = "nameplate" .. i
        if UnitExists(unit) then
            stats.platesChecked = stats.platesChecked + 1
            local ok, res = pcall(nameplateNear, unit, item)
            if ok and res then stats.near = stats.near + 1 end
            if not ok then stats.plateHidden = stats.plateHidden + 1 end
        end
    end
    return stats.near
end

---------------------------------------------------------------------------
-- alert

local function build()
    local s = PersonalSpace.settings
    frame = CreateFrame("Frame", "MultitoolPersonalSpace", UIParent)
    frame:SetSize(360, 40)
    frame:SetPoint(s.point, UIParent, s.point, s.x, s.y)
    frame:SetFrameStrata("HIGH")
    frame:SetMovable(true)
    frame:SetClampedToScreen(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", function(self) if unlocked then self:StartMoving() end end)
    frame:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local point, _, _, x, y = self:GetPoint()
        s.point, s.x, s.y = point, x, y
    end)
    frame.text = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
    frame.text:SetAllPoints()
    frame.text:SetTextColor(1, 0.25, 0.1)
    frame.bg = frame:CreateTexture(nil, "BACKGROUND")
    frame.bg:SetAllPoints()
    frame.bg:SetColorTexture(0, 0, 0, 0.35)
    frame:Hide()
end

local function show(count)
    local s = PersonalSpace.settings
    frame.text:SetText(count == 1 and ("Player within %d yd"):format(s.radius)
        or ("%d players within %d yd"):format(count, s.radius))
    frame:Show()
    frame:EnableMouse(unlocked)
    local now = GetTime()
    lastHit = now
    if s.sound and now - lastSound >= s.cooldown then
        lastSound = now
        PlaySound(s.soundKit, "Master")
    end
end

local driver = CreateFrame("Frame")
local acc = 0
driver:SetScript("OnUpdate", function(_, dt)
    acc = acc + dt
    if acc < SCAN_EVERY then return end
    acc = 0
    local s = PersonalSpace.settings
    if s.onlyInCombat and not UnitAffectingCombat("player") then
        if not unlocked then frame:Hide() end
        return
    end
    local count = scan()
    if count > 0 then
        show(count)
    elseif GetTime() - lastHit > HOLD and not unlocked then
        frame:Hide()
    end
end)
driver:Hide()

function PersonalSpace:OnEnable()
    if not frame then build() end
    driver:Show()
end

function PersonalSpace:OnDisable()
    driver:Hide()
    if frame then frame:Hide() end
end

---------------------------------------------------------------------------
-- commands

local function debugDump()
    local s = PersonalSpace.settings
    local o = {}
    o[#o + 1] = ("radius=%d (nameplate check snaps to %d yd) sound=%s onlyInCombat=%s"):format(s.radius,
        select(2, checkItem()), tostring(s.sound), tostring(s.onlyInCombat))
    o[#o + 1] = "UnitDistanceSquared available: " .. tostring(UnitDistanceSquared ~= nil)
    o[#o + 1] = "item range check available: " .. tostring((C_Item and C_Item.IsItemInRange) ~= nil or IsItemInRange ~= nil)
    o[#o + 1] = "nameplateShowFriends=" .. tostring(C_CVar and C_CVar.GetCVar("nameplateShowFriends"))
    o[#o + 1] = "in combat: " .. tostring(UnitAffectingCombat("player"))
    o[#o + 1] = "last scan:"
    for _, k in ipairs({ "groupChecked", "groupHidden", "platesChecked", "plateHidden", "rangeHidden",
        "rangeUnavailable", "near" }) do
        o[#o + 1] = ("  %s = %s"):format(k, tostring(stats[k]))
    end
    if stats.noDistanceApi then o[#o + 1] = "  group members can't be measured: no UnitDistanceSquared" end
    o[#o + 1] = ""
    o[#o + 1] = "hidden counts above zero during combat mean the game withholds that data there."
    Multitool.ShowCopy(table.concat(o, "\n"))
end

SLASH_MTSPACE1 = "/mtspace"
SlashCmdList["MTSPACE"] = function(input)
    local cmd, arg = (input or ""):match("^%s*(%S*)%s*(.-)%s*$")
    cmd, arg = cmd:lower(), arg:lower()
    local s = PersonalSpace.settings
    if cmd == "" then
        Multitool:SetEnabled("PersonalSpace", not Multitool:IsEnabled("PersonalSpace"))
        Multitool.Print("personal space alert: " .. (Multitool:IsEnabled("PersonalSpace") and "on" or "off"))
        return
    end
    if not Multitool:IsEnabled("PersonalSpace") then Multitool.Print("personal space is off (/mtspace)"); return end
    if cmd == "radius" then
        local v = tonumber(arg)
        if not v or v < 1 or v > 30 then Multitool.Print("usage: /mtspace radius <1-30 yards>"); return end
        s.radius = v
        Multitool.Print(("radius %d yd (other players' nameplates are checked at %d yd)"):format(v, select(2, checkItem())))
    elseif cmd == "sound" then
        s.sound = (arg ~= "off")
        Multitool.Print("sound " .. (s.sound and "on" or "off"))
    elseif cmd == "combat" then
        s.onlyInCombat = (arg ~= "off")
        Multitool.Print(s.onlyInCombat and "alert only in combat" or "alert any time")
    elseif cmd == "unlock" then
        unlocked = not unlocked
        if unlocked then
            frame.text:SetText("Player within " .. s.radius .. " yd")
            frame:Show()
            frame:EnableMouse(true)
            Multitool.Print("drag the alert to move it; /mtspace unlock again to lock")
        else
            frame:EnableMouse(false)
            frame:Hide()
        end
    elseif cmd == "test" then
        show(1)
    elseif cmd == "debug" then
        debugDump()
    else
        Multitool.Print("/mtspace | radius N | sound on|off | combat on|off | unlock | test | debug")
    end
end

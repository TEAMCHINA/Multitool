-- StealthPing: while you are stealthed, a sonar ping loops when you get close to a mob on your
-- "sees stealth" list. Distance comes from range brackets (item range checks) on nameplate units, so
-- it is accurate to about 5 yards, not exact. The detection radius is estimated from the level
-- difference (base + perLevel per level, clamped), or set per mob.
--   /mts add [yards]  add the targeted mob (every mob with its NPC ID) to the list
--   /mts remove       remove the targeted mob      /mts list   show the list
--   /mts base <yd>    radius at equal level        /mts perlevel <yd>   yards per level of difference
--   /mts margin <yd>  how far outside the radius the warning starts (default 5)
--   /mts sound <id|path>   /mts test   /mts unlock   /mts on|off (this party)   /mts range (debug)
-- Off while you are in a group unless you answer yes to the prompt shown when you join one.
local _, ns = ...
local Multitool = ns.Multitool

local StealthPing = Multitool:RegisterModule("StealthPing", {
    desc = "Sonar ping when stealthed near mobs on your see-stealth list (/mts).",
    defaults = {
        list = {},            -- key (NPC ID) -> { name =, radius = (optional override) }
        base = 20,            -- detection radius in yards at equal level
        perLevel = 1,         -- yards added per level the mob is above you (subtracted below)
        minRadius = 5,
        maxRadius = 45,
        margin = 5,           -- warn when the mob may be within radius + margin
        sound = 3175,         -- SOUNDKIT.MAP_PING; a number is a sound kit, a string a sound file path
        point = "CENTER", x = -300, y = 100,
    },
})

-- {range in yards, item that has that range}: harmful-range items as used by LibRangeCheck
local ITEMS = {
    { 5, 37727 }, { 8, 34368 }, { 10, 32321 }, { 15, 33069 }, { 20, 10645 }, { 25, 24268 },
    { 30, 835 }, { 35, 24269 }, { 38, 140786 }, { 40, 28767 }, { 45, 23836 },
}
local MARK_X = 7            -- raid target index of the red X
local SCAN_EVERY = 0.2
local MAX_ROWS = 8

local partyOn = false       -- stealth warnings confirmed for the current party
local wasInGroup = false
local unlocked = false
local entries = {}          -- latest scan, nearest first
local frame, rows
local nextPing = 0
local warnedSecret = false
local askOnStealth = false  -- joined a group and haven't been asked yet
local wasStealthed = false

---------------------------------------------------------------------------
-- helpers

-- The game hides some unit data from addon code ("secret values": GUIDs, names, results of range checks
-- in some places). A secret can't be compared, concatenated or split, so every read is checked first.
local issecret = issecretvalue or function() return false end
local function S(v) return issecret(v) and "<secret>" or tostring(v) end

local function itemInRange(id, unit)
    if C_Item and C_Item.IsItemInRange then return C_Item.IsItemInRange(id, unit) end
    if IsItemInRange then return IsItemInRange(id, unit) end
end

-- (lo, hi): the unit is farther than lo and no farther than hi. hi is nil past the last check; both
-- are nil when no check returned an answer (then the distance is unknown).
local function bracket(unit)
    local lo, answered = 0, false
    for _, it in ipairs(ITEMS) do
        local r = itemInRange(it[2], unit)
        if issecret(r) then r = nil end
        if r == true then return lo, it[1] end
        if r == false then lo, answered = it[1], true end
    end
    if answered then return lo, nil end
end

-- (key, guid, byName): the NPC ID from the GUID. When the GUID is secret the mob's name is used
-- instead (byName = true), and when that is secret too there is no key.
local function npcKey(unit)
    local guid = UnitGUID(unit)
    if not guid then return nil end
    if issecret(guid) then
        local name = UnitName(unit)
        if name and not issecret(name) then return name, nil, true end
        return nil
    end
    local id = select(6, strsplit("-", guid))
    if id and id ~= "" then return id, guid end
    local name = UnitName(unit)
    if name and not issecret(name) then return name, guid, true end
end

local function listEntry(key, byName)
    local list = StealthPing.settings.list
    if not byName then return list[key] end
    for _, e in pairs(list) do
        if e.name == key then return e end
    end
end

local function radiusFor(unit, entry)
    local s = StealthPing.settings
    if entry and entry.radius then return entry.radius end
    local level = UnitLevel(unit)
    local mine = UnitLevel("player")
    if issecret(level) or not level or level < 1 then level = mine + 10 end   -- "??" skull level
    local r = s.base + s.perLevel * (level - mine)
    return math.max(s.minRadius, math.min(s.maxRadius, r))
end

local function isActive()
    return Multitool:IsEnabled("StealthPing") and (not IsInGroup() or partyOn)
end

local function playPing()
    local snd = StealthPing.settings.sound
    if type(snd) == "number" then PlaySound(snd, "Master") else PlaySoundFile(snd, "Master") end
end

---------------------------------------------------------------------------
-- scanning

local function consider(unit, seen)
    if not UnitExists(unit) or not UnitCanAttack("player", unit) or UnitIsDead(unit) then return end
    local key, guid, byName = npcKey(unit)
    if not key or (guid and seen[guid]) then return end
    local entry = listEntry(key, byName)
    if not entry then return end
    if guid then
        seen[guid] = true
    elseif unit == "target" then
        for _, e in ipairs(entries) do
            if UnitIsUnit(e.unit, "target") then return end   -- already listed through its nameplate
        end
    end
    local lo, hi = bracket(unit)
    local radius = radiusFor(unit, entry)
    local margin = StealthPing.settings.margin
    local state = "far"
    if hi and hi <= radius then state = "inside"
    elseif hi and hi <= radius + margin then state = "warn"
    elseif lo and not hi and lo < radius + margin then state = "warn" end
    entries[#entries + 1] = { unit = unit, key = key, name = entry.name or UnitName(unit),
        lo = lo, hi = hi, radius = radius, state = state }
end

local function scan()
    wipe(entries)
    if not isActive() then return end
    local seen = {}
    local failed = false
    for i = 1, 40 do
        if not pcall(consider, "nameplate" .. i, seen) then failed = true end
    end
    if not pcall(consider, "target", seen) then failed = true end
    if failed and #entries == 0 and not warnedSecret then
        warnedSecret = true
        Multitool.Print("stealth ping: the game is hiding unit data here, so mobs can't be checked (try /mts range)")
    end
    table.sort(entries, function(a, b) return (a.hi or 999) < (b.hi or 999) end)
end

---------------------------------------------------------------------------
-- display

local COLORS = { inside = "ff4444", warn = "ffaa33", far = "aaaaaa" }

local function distText(e)
    if e.hi then return ("%d-%d yd"):format(e.lo, e.hi) end
    if e.lo and e.lo > 0 then return (">%d yd"):format(e.lo) end
    return "? yd"
end

local function refreshFrame()
    if not frame then return end
    local n = math.min(#entries, MAX_ROWS)
    if n == 0 and not unlocked then frame:Hide(); return end
    frame:Show()
    frame:SetHeight(26 + math.max(n, 1) * 16)
    for i = 1, MAX_ROWS do
        local row, e = rows[i], entries[i]
        if e and i <= n then
            row.entry = e
            row.text:SetText(("|cff%s%s|r"):format(COLORS[e.state], e.name))
            row.dist:SetText(("|cff%s%s|r |cff777777r%d|r"):format(COLORS[e.state], distText(e), e.radius))
            row:Show()
        else
            row.entry = nil
            row:Hide()
        end
    end
    frame.empty:SetShown(n == 0)
end

local function removeKey(key)
    local entry = StealthPing.settings.list[key]
    if not entry then return end
    StealthPing.settings.list[key] = nil
    Multitool.Print("stealth list: removed " .. tostring(entry.name or key))
    scan()
    refreshFrame()
end

local function targetEntry(e)
    if InCombatLockdown() then Multitool.Print("can't change target in combat"); return end
    if UnitExists(e.unit) then
        TargetUnit(e.unit)
        pcall(SetRaidTarget, e.unit, MARK_X)
    end
end

local function build()
    local s = StealthPing.settings
    frame = CreateFrame("Frame", "MultitoolStealthPing", UIParent, "BackdropTemplate")
    frame:SetSize(230, 42)
    frame:SetPoint(s.point, UIParent, s.point, s.x, s.y)
    frame:SetBackdrop({ bgFile = "Interface/Tooltips/UI-Tooltip-Background",
        edgeFile = "Interface/Tooltips/UI-Tooltip-Border", edgeSize = 12,
        insets = { left = 3, right = 3, top = 3, bottom = 3 } })
    frame:SetBackdropColor(0, 0, 0, 0.7)
    frame:SetMovable(true)
    frame:SetClampedToScreen(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local point, _, _, x, y = self:GetPoint()
        s.point, s.x, s.y = point, x, y
    end)
    local title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    title:SetPoint("TOPLEFT", 8, -6)
    title:SetText("Sees stealth")
    frame.empty = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    frame.empty:SetPoint("TOPLEFT", 8, -22)
    frame.empty:SetText("none nearby (drag to move)")

    rows = {}
    for i = 1, MAX_ROWS do
        local row = CreateFrame("Button", nil, frame)
        row:SetSize(214, 16)
        row:SetPoint("TOPLEFT", 8, -20 - (i - 1) * 16)
        row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        row:SetHighlightTexture("Interface/QuestFrame/UI-QuestTitleHighlight", "ADD")
        row.text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row.text:SetPoint("LEFT")
        row.text:SetJustifyH("LEFT")
        row.dist = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row.dist:SetPoint("RIGHT")
        row.text:SetPoint("RIGHT", row.dist, "LEFT", -4, 0)
        row:SetScript("OnClick", function(self, button)
            local e = self.entry
            if not e then return end
            if button == "RightButton" then removeKey(e.key) else targetEntry(e) end
        end)
        row:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText("Click: target and mark X\nRight-click: remove from list")
            GameTooltip:Show()
        end)
        row:SetScript("OnLeave", GameTooltip_Hide)
        rows[i] = row
    end
    frame:Hide()
end

---------------------------------------------------------------------------
-- party handling

StaticPopupDialogs["MULTITOOL_STEALTHPING_PARTY"] = {
    text = "Do you want to turn on Stealth warnings in this party?",
    button1 = YES, button2 = NO,
    OnAccept = function() partyOn = true; Multitool.Print("stealth warnings on for this party") end,
    -- no answer within 5 seconds (or Escape) counts as No: warnings stay off in this party
    timeout = 5, whileDead = true, hideOnEscape = true,
}

local function checkGroup()
    if IsInGroup() then
        if not wasInGroup then
            wasInGroup = true
            partyOn = false
            askOnStealth = true     -- asked the first time you stealth, not when you join
        end
    else
        wasInGroup = false
        partyOn = false
        askOnStealth = false
        StaticPopup_Hide("MULTITOOL_STEALTHPING_PARTY")
    end
end

---------------------------------------------------------------------------
-- main loop

local driver = CreateFrame("Frame")
local acc = 0
driver:SetScript("OnUpdate", function(_, dt)
    acc = acc + dt
    if acc >= SCAN_EVERY then
        acc = 0
        scan()
        refreshFrame()
    end
    local stealthed = IsStealthed()
    if stealthed and not wasStealthed and askOnStealth and IsInGroup() and not partyOn then
        askOnStealth = false
        StaticPopup_Show("MULTITOOL_STEALTHPING_PARTY")
    end
    wasStealthed = stealthed
    if #entries > 0 and stealthed then
        local worst
        for _, e in ipairs(entries) do
            if e.state == "inside" then worst = "inside"; break end
            if e.state == "warn" then worst = "warn" end
        end
        if worst then
            local now = GetTime()
            if now >= nextPing then
                playPing()
                nextPing = now + (worst == "inside" and 0.45 or 1.0)
            end
        end
    end
end)
driver:Hide()

driver:SetScript("OnEvent", function(_, event)
    checkGroup()
end)

function StealthPing:OnInit()
    BINDING_HEADER_MULTITOOL = "Multitool"
end

function StealthPing:OnEnable()
    if not frame then build() end
    for _, it in ipairs(ITEMS) do
        if C_Item and C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(it[2]) end
    end
    driver:RegisterEvent("GROUP_ROSTER_UPDATE")
    driver:RegisterEvent("PLAYER_ENTERING_WORLD")
    driver:Show()
    checkGroup()
end

function StealthPing:OnDisable()
    driver:UnregisterAllEvents()
    driver:Hide()
    wipe(entries)
    if frame then frame:Hide() end
    StaticPopup_Hide("MULTITOOL_STEALTHPING_PARTY")
end

---------------------------------------------------------------------------
-- commands

local function targetUnit()
    if UnitExists("target") then return "target" end
    if UnitExists("mouseover") then return "mouseover" end
end

local function debugRange()
    local unit = targetUnit()
    local s = StealthPing.settings
    local o = {}
    o[#o + 1] = ("module enabled=%s active=%s inGroup=%s partyOn=%s stealthed=%s"):format(
        tostring(Multitool:IsEnabled("StealthPing")), tostring(isActive()), tostring(IsInGroup()),
        tostring(partyOn), tostring(IsStealthed()))
    o[#o + 1] = ("base=%s perLevel=%s min=%s max=%s margin=%s sound=%s"):format(s.base, s.perLevel,
        s.minRadius, s.maxRadius, s.margin, tostring(s.sound))
    o[#o + 1] = "nameplateShowEnemies=" .. tostring(C_CVar and C_CVar.GetCVar("nameplateShowEnemies"))
    o[#o + 1] = "C_Item.IsItemInRange=" .. tostring(C_Item and C_Item.IsItemInRange ~= nil)
        .. " IsItemInRange=" .. tostring(IsItemInRange ~= nil)
    if not unit then
        o[#o + 1] = "(no target: target a mob and run again)"
    else
        local guid = UnitGUID(unit)
        local key, _, byName = npcKey(unit)
        local entry = key and listEntry(key, byName)
        o[#o + 1] = ("unit=%s name=%s guid=%s key=%s byName=%s level=%s canAttack=%s listed=%s"):format(unit,
            S(UnitName(unit)), issecret(guid) and "<secret>" or "readable", S(key), tostring(byName),
            S(UnitLevel(unit)), S(UnitCanAttack("player", unit)), tostring(entry ~= nil))
        o[#o + 1] = "radius used = " .. S(radiusFor(unit, entry))
        for _, it in ipairs(ITEMS) do
            o[#o + 1] = ("  %2d yd (item %d): %s"):format(it[1], it[2], S(itemInRange(it[2], unit)))
        end
        local lo, hi = bracket(unit)
        o[#o + 1] = "bracket: lo=" .. S(lo) .. " hi=" .. S(hi)
    end
    o[#o + 1] = "listed mobs: " .. (function() local n = 0 for _ in pairs(s.list) do n = n + 1 end return n end)()
    o[#o + 1] = "nearby entries: " .. #entries
    Multitool.ShowCopy(table.concat(o, "\n"))
end

SLASH_MTSTEALTH1 = "/mts"
SLASH_MTSTEALTH2 = "/mtstealth"   -- same command, in case another addon takes /mts
local function handleCommand(input)
    local cmd, arg = (input or ""):match("^%s*(%S*)%s*(.-)%s*$")
    cmd = cmd:lower()
    local s = StealthPing.settings
    if not Multitool:IsEnabled("StealthPing") then Multitool.Print("stealth ping is disabled (/mtool)"); return end
    if cmd == "add" then
        local unit = targetUnit()
        if not unit then Multitool.Print("target a mob first (nothing targeted or under the mouse)"); return end
        local attackable = UnitCanAttack("player", unit)
        if not issecret(attackable) and not attackable then
            Multitool.Print("target an enemy mob first"); return
        end
        local key, _, byName = npcKey(unit)
        local name = UnitName(unit)
        if not key or issecret(name) or not name then
            Multitool.Print("the game is hiding that mob's identity right now, so it can't be added here"); return
        end
        local entry = { name = name, radius = tonumber(arg) }
        if byName then
            for k, e in pairs(s.list) do if e.name == name then s.list[k] = nil end end
            key = name
        end
        s.list[key] = entry
        Multitool.Print(("added %s (radius %d yd%s)"):format(entry.name, radiusFor(unit, entry),
            entry.radius and ", set by you" or ", from level difference"))
    elseif cmd == "remove" or cmd == "rem" then
        local unit = targetUnit()
        local key, _, byName = unit and npcKey(unit)
        if key and byName then
            for k, e in pairs(s.list) do if e.name == key then key = k; break end end
        end
        if key and s.list[key] then removeKey(key) else Multitool.Print("target a mob that is on the list") end
    elseif cmd == "list" then
        local lines = {}
        for key, e in pairs(s.list) do
            lines[#lines + 1] = ("%s (id %s)%s"):format(e.name or "?", key, e.radius and (" radius " .. e.radius) or "")
        end
        table.sort(lines)
        Multitool.ShowCopy(#lines > 0 and table.concat(lines, "\n") or "(list is empty)")
    elseif cmd == "base" or cmd == "perlevel" or cmd == "margin" then
        local v = tonumber(arg)
        if not v then Multitool.Print("usage: /mts " .. cmd .. " <yards>"); return end
        s[cmd == "perlevel" and "perLevel" or cmd] = v
        Multitool.Print(cmd .. " = " .. v)
    elseif cmd == "sound" then
        if arg == "" then Multitool.Print("sound = " .. tostring(s.sound)); return end
        s.sound = tonumber(arg) or arg
        playPing()
    elseif cmd == "test" then
        playPing()
    elseif cmd == "unlock" then
        unlocked = not unlocked
        Multitool.Print(unlocked and "list window shown - drag to move, /mts unlock again to hide when empty"
            or "list window shows only when listed mobs are nearby")
        refreshFrame()
    elseif cmd == "on" or cmd == "off" or cmd == "party" then
        -- turns the warnings on or off for the current party (they are always on when solo)
        if cmd == "party" then partyOn = not partyOn else partyOn = (cmd == "on") end
        askOnStealth = false
        StaticPopup_Hide("MULTITOOL_STEALTHPING_PARTY")
        if IsInGroup() then
            Multitool.Print("stealth warnings in this party: " .. (partyOn and "on" or "off"))
        else
            Multitool.Print("you're not in a group: stealth warnings are always on while solo")
        end
    elseif cmd == "range" then
        debugRange()
    else
        Multitool.Print("/mts add [yards] | remove | list | base N | perlevel N | margin N | sound id | test | unlock | on | off | range")
    end
end

-- Runs the command and reports a failure in the copy window, so a command never fails silently.
SlashCmdList["MTSTEALTH"] = function(input)
    local ok, err = pcall(handleCommand, input)
    if not ok then
        Multitool.ShowCopy("/mts " .. tostring(input) .. "\n\nerror: " .. tostring(err))
    end
end

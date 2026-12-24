-- SwipeHistory: remembers the last 10 units your mouse passed over and lists them in a movable window.
--   Left-click a tile: target that unit (by name).   Right-click: mark it with a skull (then back to your target).
--   "PvP only" tracks players only. It starts on whenever you are in a battleground or arena and goes back to
--   your own setting (the one you chose outside) when you leave; flipping it inside one affects only that visit.
-- The game hides unit data from addons in combat, so nothing is recorded while you are in combat, and any value
-- that comes back hidden ("secret") makes that swipe be ignored.
-- The tiles are secure buttons running /target macros, which is what lets them target during combat. A secure
-- button's action can only be changed out of combat, so the list is frozen (and Clear / PvP only disabled)
-- until combat ends.
--   /mtswipe toggles the window; /mtswipe clear | pvp | friendly
local _, ns = ...
local Multitool = ns.Multitool

local SwipeHistory = Multitool:RegisterModule("SwipeHistory", {
    desc = "Window listing the last 10 units you mouse-overed; click to target, right-click to skull (/mtswipe).",
    defaults = { shown = true, pvpOnly = false, friendly = false, point = "CENTER", x = 350, y = 0 },
})

local MAX = 10
local SKULL = 8
local ROW_H = 18

local issecret = issecretvalue or function() return false end

local entries = {}          -- newest first: { guid, name, full, class, player, level, hostile, t }
local inPvp = false         -- in a battleground or arena
local pvpVisit = true       -- the PvP-only state for the current battleground visit
local frame, rows, check, friendlyCheck

---------------------------------------------------------------------------
-- state

local function pvpOnly()
    if inPvp then return pvpVisit end
    return SwipeHistory.settings.pvpOnly
end

local function updateZone()
    local _, kind = IsInInstance()
    local now = (kind == "pvp" or kind == "arena")
    if now and not inPvp then pvpVisit = true end   -- entering: PvP-only on, whatever the saved choice is
    inPvp = now
end

---------------------------------------------------------------------------
-- recording

local function capture()
    if InCombatLockdown() then return end
    if not UnitExists("mouseover") or UnitIsUnit("mouseover", "player") then return end
    local guid = UnitGUID("mouseover")
    local player = UnitIsPlayer("mouseover")
    if not guid or issecret(guid) or issecret(player) then return end
    if pvpOnly() and not player then return end
    local name, realm = UnitName("mouseover")
    if not name or issecret(name) then return end
    -- Forever overloads the realm slot with a last name, so "First Last" is name plus realm
    local full = (realm and realm ~= "" and not issecret(realm)) and (name .. " " .. realm) or name
    local class = select(2, UnitClass("mouseover"))
    if issecret(class) then class = nil end
    local level = UnitLevel("mouseover")
    if issecret(level) then level = nil end
    local hostile = UnitCanAttack("player", "mouseover")
    if issecret(hostile) then hostile = nil end
    local friend = UnitIsFriend("player", "mouseover")
    if issecret(friend) then return end
    if friend and not SwipeHistory.settings.friendly then return end

    for i = #entries, 1, -1 do
        if entries[i].guid == guid then table.remove(entries, i) end
    end
    table.insert(entries, 1, { guid = guid, name = name, full = full, class = player and class or nil,
        player = player and true or false, level = level, hostile = hostile, friend = friend and true or false,
        t = GetTime() })
    while #entries > MAX do entries[#entries] = nil end
end

---------------------------------------------------------------------------
-- window

local function age(t)
    local d = GetTime() - t
    if d < 60 then return ("%ds"):format(d) end
    return ("%dm"):format(d / 60)
end

-- The text of a tile, from the entry it holds. Safe in combat.
local function paint(row)
    local e = row.entry
    if not e then return end
    local color = e.class and RAID_CLASS_COLORS[e.class]
    if color then
        row.name:SetTextColor(color.r, color.g, color.b)
    elseif e.hostile then
        row.name:SetTextColor(1, 0.35, 0.35)
    else
        row.name:SetTextColor(1, 1, 1)
    end
    row.name:SetText(e.player and e.full or e.name)   -- players show First Last
    row.level:SetText(e.level and (e.level > 0 and tostring(e.level) or "??") or "")
    row.info:SetText(age(e.t))
end

-- Out of combat the tiles are rebuilt from the list (this is the only place their macros are set); in
-- combat only the ages are updated.
local function refresh()
    if not frame or not frame:IsShown() then return end
    if InCombatLockdown() then
        for i = 1, MAX do paint(rows[i]) end
        return
    end
    for i = 1, MAX do
        local row, e = rows[i], entries[i]
        row.entry = e
        if e then
            row:SetAttribute("type1", "macro")
            row:SetAttribute("macrotext1", "/target " .. e.full)
            row:SetAttribute("type2", "macro")
            row:SetAttribute("macrotext2", ("/target %s\n/tm %d\n/targetlasttarget"):format(e.full, SKULL))
            paint(row)
            row:Show()
        else
            row:SetAttribute("type1", nil)
            row:SetAttribute("type2", nil)
            row:Hide()
        end
    end
    check:SetChecked(pvpOnly())
    friendlyCheck:SetChecked(SwipeHistory.settings.friendly)
end

local function clearList()
    if InCombatLockdown() then Multitool.Print("can't change the list in combat"); return end
    wipe(entries)
    refresh()
end

local function setPvpOnly(on)
    if InCombatLockdown() then Multitool.Print("can't change the list in combat"); return end
    if inPvp then pvpVisit = on else SwipeHistory.settings.pvpOnly = on end
    if on then   -- drop what's already listed that the mode wouldn't have kept
        for i = #entries, 1, -1 do
            if not entries[i].player then table.remove(entries, i) end
        end
    end
    refresh()
end

local function setFriendly(on)
    if InCombatLockdown() then Multitool.Print("can't change the list in combat"); return end
    SwipeHistory.settings.friendly = on
    if not on then   -- drop friendly units already listed
        for i = #entries, 1, -1 do
            if entries[i].friend then table.remove(entries, i) end
        end
    end
    refresh()
end

local function build()
    local s = SwipeHistory.settings
    frame = CreateFrame("Frame", "MultitoolSwipeHistory", UIParent, "BackdropTemplate")
    frame:SetSize(230, 56 + MAX * ROW_H)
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
    title:SetPoint("TOPLEFT", 10, -8)
    title:SetText("Recent mouseovers")

    local clear = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    clear:SetSize(44, 18)
    clear:SetPoint("TOPRIGHT", -8, -6)
    clear:SetText("Clear")
    clear:SetScript("OnClick", clearList)

    check = CreateFrame("CheckButton", nil, frame, "UICheckButtonTemplate")
    check:SetSize(22, 22)
    check:SetPoint("TOPLEFT", 6, -22)
    local label = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    label:SetPoint("LEFT", check, "RIGHT", 0, 1)
    label:SetText("PvP only")
    check:SetScript("OnClick", function(self)
        setPvpOnly(self:GetChecked() and true or false)
        self:SetChecked(pvpOnly())   -- stays as it was when the change was refused in combat
    end)

    friendlyCheck = CreateFrame("CheckButton", nil, frame, "UICheckButtonTemplate")
    friendlyCheck:SetSize(22, 22)
    friendlyCheck:SetPoint("LEFT", label, "RIGHT", 14, -1)
    local friendlyLabel = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    friendlyLabel:SetPoint("LEFT", friendlyCheck, "RIGHT", 0, 1)
    friendlyLabel:SetText("Friendly")
    friendlyCheck:SetScript("OnClick", function(self)
        setFriendly(self:GetChecked() and true or false)
        self:SetChecked(s.friendly)   -- stays as it was when the change was refused in combat
    end)

    rows = {}
    for i = 1, MAX do
        local row = CreateFrame("Button", nil, frame, "SecureActionButtonTemplate")
        row:SetSize(214, ROW_H)
        row:SetPoint("TOPLEFT", 8, -48 - (i - 1) * ROW_H)
        row:RegisterForClicks("AnyUp", "AnyDown")   -- the secure template picks the one the key-down setting wants
        row:SetHighlightTexture("Interface/QuestFrame/UI-QuestTitleHighlight", "ADD")
        -- three fixed columns, so nothing shifts as the numbers change: level | name | age
        row.level = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        row.level:SetPoint("LEFT", 2, 0)
        row.level:SetWidth(22)
        row.level:SetJustifyH("RIGHT")
        row.info = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        row.info:SetPoint("RIGHT", -2, 0)
        row.info:SetWidth(28)
        row.info:SetJustifyH("RIGHT")
        row.name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        row.name:SetPoint("LEFT", row.level, "RIGHT", 6, 0)
        row.name:SetPoint("RIGHT", row.info, "LEFT", -4, 0)
        row.name:SetJustifyH("LEFT")
        row.name:SetWordWrap(false)   -- one line: a name too long for the tile is cut with "..."
        row.name:SetMaxLines(1)
        -- After a left-click out of combat, say so if the macro hit a different unit than the tile's.
        row:HookScript("PostClick", function(self, button)
            local e = self.entry
            if not e or button ~= "LeftButton" or InCombatLockdown() then return end
            C_Timer.After(0.2, function()
                if InCombatLockdown() or self.entry ~= e then return end
                local guid = UnitExists("target") and UnitGUID("target")
                if guid and not issecret(guid) and guid ~= e.guid then
                    Multitool.Print(("targeted another unit named %s (the one in the list isn't in range)"):format(e.name))
                elseif not guid then
                    Multitool.Print("couldn't target " .. e.name .. " (out of range or not loaded)")
                end
            end)
        end)
        row:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_LEFT")
            local e = self.entry
            GameTooltip:SetText(e and (e.player and e.full or e.name) or "")
            GameTooltip:AddLine("Click: target\nRight-click: mark with skull", 1, 1, 1)
            GameTooltip:Show()
        end)
        row:SetScript("OnLeave", GameTooltip_Hide)
        row:Hide()
        rows[i] = row
    end

    frame:SetScript("OnShow", refresh)
    local acc = 0
    frame:SetScript("OnUpdate", function(_, dt)
        acc = acc + dt
        if acc >= 1 then acc = 0; refresh() end   -- keeps the ages current
    end)
    frame:SetShown(s.shown)
end

local events = CreateFrame("Frame")
events:SetScript("OnEvent", function(_, event)
    if event == "UPDATE_MOUSEOVER_UNIT" then
        if pcall(capture) then refresh() end
    else
        updateZone()
        refresh()   -- PLAYER_REGEN_ENABLED lands here too: the tiles catch up after combat
    end
end)

function SwipeHistory:OnEnable()
    if not frame then build() end
    updateZone()
    events:RegisterEvent("UPDATE_MOUSEOVER_UNIT")
    events:RegisterEvent("PLAYER_ENTERING_WORLD")
    events:RegisterEvent("ZONE_CHANGED_NEW_AREA")
    events:RegisterEvent("PLAYER_REGEN_ENABLED")
    frame:SetShown(self.settings.shown)
    refresh()
end

function SwipeHistory:OnDisable()
    events:UnregisterAllEvents()
    if frame then frame:Hide() end
end

SLASH_MTSWIPE1 = "/mtswipe"
SlashCmdList["MTSWIPE"] = function(arg)
    arg = strtrim(arg or ""):lower()
    if not Multitool:IsEnabled("SwipeHistory") then Multitool.Print("swipe history is disabled (/mtool)"); return end
    if arg == "clear" then
        clearList()
    elseif arg == "friendly" then
        setFriendly(not SwipeHistory.settings.friendly)
        Multitool.Print("friendly units: " .. (SwipeHistory.settings.friendly and "tracked" or "ignored"))
    elseif arg == "pvp" then
        setPvpOnly(not pvpOnly())
        Multitool.Print("PvP only: " .. (pvpOnly() and "on" or "off"))
    else
        local on = not frame:IsShown()
        SwipeHistory.settings.shown = on
        frame:SetShown(on)
    end
end

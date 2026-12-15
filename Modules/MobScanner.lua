-- MobScanner: type a creature's name into the strip just below the world map (M) and press
-- Scan. While you move around, the units the game shows you are checked against it, and when a
-- living one turns up you get the klaxon and a short line at the top of the screen.
--
-- What it can see is only what the game exposes to addons, from three sources (the same ones the
-- RareScanner and DungeonJournal addons rely on):
--   * vignettes: the game's rare markers on the minimap and world map. Reported by the server across
--     the whole zone, but only for creatures the game marks (rares and similar).
--   * unit tokens: enemy nameplates (about 40 yards; enemy nameplates must be on, Shift+V by
--     default) and, while scanning, friendly NPC nameplates (the strip's checkbox turns that CVar on and
--     puts it back afterwards), your target, your mouseover, and what your group members are targeting.
-- It can't list every creature in the zone. The name matches if it contains what you typed,
-- ignoring capitals. Each individual creature is announced once per scan.
local _, ns = ...
local Multitool = ns.Multitool

local MobScanner = Multitool:RegisterModule("MobScanner", {
    desc = "Scan for a named creature as you move; alerts when a living one is in view (strip on the map).",
    defaults = {
        name = "",
        friendlyPlates = true,   -- turn friendly NPC nameplates on while scanning
        savedFriendly = nil,     -- the CVar's value from before we turned it on (nil: not ours to restore)
    },
})

local POLL = 1 -- seconds; units die and respawn without a nameplate event
local frame = CreateFrame("Frame")
local ticker
local scanning = false
local want = ""           -- lower-cased text being searched for
local announced = {}      -- GUID -> true, so one creature alerts once
local strip
local found -- { name, unit } of the creature found by this scan (nil until one is)
local mapButton -- the magnifying glass on the minimap, shown while a scan is running
local setScanning, updateButton, placeMapButton -- defined further down

local function setStatus(text)
    if strip then strip.status:SetText(text) end
end

---------------------------------------------------------------------------
-- Minimap button: a small magnifying glass on the minimap's upper-right corner, always shown while scanning.
-- Hover says what's being scanned for; click stops the scan.
---------------------------------------------------------------------------
local function buildMapButton()
    -- Our own button rather than a LibDBIcon one: minimap-managing addons (OpenMap_MiniMap) lay
    -- out and hover-hide every LibDBIcon button, and this one should always be seen while scanning.
    -- Its name avoids their patterns ("LibDBIcon10_..." or "...Minimap...Button"), so it's left alone.
    -- Parented to UIParent, not to Minimap: those addons fade the Minimap frame and everything
    -- parented to it. It's anchored to the Minimap instead (see placeMapButton).
    local b = CreateFrame("Button", "MultitoolMobScannerButton", UIParent, "SecureActionButtonTemplate,BackdropTemplate")
    b:SetSize(24, 24)
    b:SetFrameStrata("HIGH")
    b:SetFrameLevel(100)
    -- (the search icon on a dark plate, with rounded corners and a white border)
    b:SetBackdrop({ bgFile = "Interface/Buttons/WHITE8x8", edgeFile = "Interface/Tooltips/UI-Tooltip-Border",
        edgeSize = 10, insets = { left = 2, right = 2, top = 2, bottom = 2 } })
    b:SetBackdropColor(0.05, 0.05, 0.05, 0.9)
    b:SetBackdropBorderColor(1, 1, 1, 1)
    local icon = b:CreateTexture(nil, "ARTWORK")
    icon:SetTexture("Interface/Common/UI-Searchbox-Icon")
    icon:SetPoint("TOPLEFT", 4, -4)
    icon:SetPoint("BOTTOMRIGHT", -4, 4)
    local hl = b:CreateTexture(nil, "HIGHLIGHT")
    hl:SetTexture("Interface/Buttons/WHITE8x8")
    hl:SetPoint("TOPLEFT", 3, -3)
    hl:SetPoint("BOTTOMRIGHT", -3, 3)
    hl:SetVertexColor(1, 1, 1, 0.2)
    -- Targeting is protected, so the left click is a secure macro ("/targetexact <name>"), set up by
    -- armButton once the creature is found. Not found yet, or a right click: PostClick stops the scan.
    b:RegisterForClicks("AnyDown", "AnyUp")
    b:SetAttribute("type2", nil)
    b:SetScript("PostClick", function(_, mouse)
        if found and mouse ~= "RightButton" then
            MobScanner:CheckTargeted()
        else
            setScanning(false)
        end
    end)
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        if found then
            GameTooltip:SetText(("%s found!"):format(found.name), 1, 0.3, 0.3)
            GameTooltip:AddLine("Click to target it", 0.8, 0.8, 0.8)
            GameTooltip:AddLine("Right-click to stop scanning", 0.8, 0.8, 0.8)
        else
            GameTooltip:SetText(("Scanning for %s"):format(MobScanner.settings.name or "?"), 1, 1, 1)
            GameTooltip:AddLine("Click to stop", 0.8, 0.8, 0.8)
        end
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    b:Hide()
    mapButton = b
    -- It isn't a child of the Minimap, so follow it hiding and showing (a cinematic, say).
    Minimap:HookScript("OnShow", function() C_Timer.After(0, updateButton) end)
    Minimap:HookScript("OnHide", function() C_Timer.After(0, updateButton) end)
    -- OpenMap re-anchors and resizes the Minimap as the zoom changes: re-hang the button after it.
    -- Deferred a frame: these hooks fire inside Blizzard's own layout code (Edit Mode re-anchors the
    -- Minimap when a battleground loads), and our code must not run inside that call stack.
    local queued
    local function follow()
        if queued then return end
        queued = true
        C_Timer.After(0, function()
            queued = false
            if mapButton:IsShown() then placeMapButton() end
        end)
    end
    for _, fn in ipairs({ "SetPoint", "ClearAllPoints", "SetSize", "SetWidth" }) do
        if Minimap[fn] then hooksecurefunc(Minimap, fn, follow) end
    end
end

-- On the map's upper-right corner, inside it (the lower corners hold OpenMap's "+" and the zoom buttons).
-- OpenMap shrinks and moves the Minimap frame itself at far zoom, but keeps it hung on a fixed
-- full-size container (an unnamed frame). Hung on that, the button stays put as the map moves;
-- with OpenMap off, the Minimap's own anchor is a named Blizzard frame and the Minimap is used.
local function mapContainer()
    local _, rel = Minimap:GetPoint(1)
    if type(rel) == "table" and rel ~= UIParent and rel ~= Minimap and rel.GetName and rel:GetName() == nil
        and rel.GetObjectType and rel:GetObjectType() == "Frame" then
        return rel
    end
    return Minimap
end

function placeMapButton()
    if InCombatLockdown() then return end   -- a secure button can't be moved in combat
    mapButton:ClearAllPoints()
    mapButton:SetPoint("TOPRIGHT", mapContainer(), "TOPRIGHT", -5, -5)
end

-- Dark plate normally, red once the creature has been found.
local function paintButton()
    if not mapButton then return end
    if found then mapButton:SetBackdropColor(0.75, 0.05, 0.05, 0.95)
    else mapButton:SetBackdropColor(0.05, 0.05, 0.05, 0.9) end
end

-- Point the left click at the creature that was found (or clear it). Secure attributes can't change
-- in combat; it's done when combat ends.
local function armButton()
    if not mapButton then return end
    if InCombatLockdown() then MobScanner.armPending = true return end
    MobScanner.armPending = false
    if found then
        mapButton:SetAttribute("type1", "macro")
        mapButton:SetAttribute("macrotext1", "/targetexact " .. found.name)
    else
        mapButton:SetAttribute("type1", nil)
        mapButton:SetAttribute("macrotext1", nil)
    end
end

function updateButton()
    if not mapButton then return end
    paintButton()
    if InCombatLockdown() then MobScanner.armPending = true return end
    armButton()
    local show = scanning and Multitool:IsEnabled("MobScanner") and Minimap:IsVisible() or false
    if show then placeMapButton() end
    mapButton:SetShown(show)
    if not mapButton:IsShown() and GameTooltip:IsOwned(mapButton) then GameTooltip:Hide() end
end

---------------------------------------------------------------------------
-- Scanning
---------------------------------------------------------------------------
-- Values can be unreadable ("secret") in some situations; treat those as missing.
local function plain(v)
    if type(issecretvalue) == "function" and issecretvalue(v) then return nil end
    return v
end

-- Does this name contain what's being searched for?
local function nameMatches(name)
    name = plain(name)
    return type(name) == "string" and name:lower():find(want, 1, true) ~= nil
end

-- Name of the unit if it's a living creature that matches, else nil. Any error (or unreadable
-- value) just means no match this time.
local function matches(unit)
    local ok, name = pcall(function()
        if not plain(UnitExists(unit)) then return nil end
        if plain(UnitIsUnit("player", unit)) or plain(UnitIsPlayer(unit)) then return nil end
        if plain(UnitIsDead(unit)) ~= false then return nil end -- dead, or unreadable
        local n = plain(UnitName(unit))
        if nameMatches(n) then return n end
    end)
    return ok and name or nil
end

-- A moment after the click: say so if nothing was targeted (the creature isn't in range).
function MobScanner:CheckTargeted()
    if not found then return end
    local name = found.name
    C_Timer.After(0.3, function()
        if found and found.name == name and not matches("target") then
            setStatus(("Can't target %s from here: not in range."):format(name))
        end
    end)
end

local function alert(name, unit)
    found = { name = name, unit = unit }
    paintButton()
    armButton()
    setStatus(("Found %s!"):format(name))
    Multitool.ShowText("mobscan", name .. " found!", {
        color = { 1, 0.82, 0 }, size = 30, outline = "THICKOUTLINE", y = -190,
        hold = 5, fade = 1, sound = "klaxon",
    })
end

local function checkUnit(unit)
    if not scanning then return end
    local name = matches(unit)
    if not name then return end
    local ok, guid = pcall(UnitGUID, unit)
    guid = ok and plain(guid) or unit
    if announced[guid] then return end
    announced[guid] = true
    alert(name, unit)
end

-- Vignettes: rare markers anywhere on the zone's map and minimap, however far away.
local function sweepVignettes()
    if not (C_VignetteInfo and C_VignetteInfo.GetVignettes) then return end
    for _, vguid in ipairs(C_VignetteInfo.GetVignettes() or {}) do
        local info = C_VignetteInfo.GetVignetteInfo(vguid)
        if info and (info.onWorldMap or info.onMinimap) and nameMatches(info.name) then
            local key = plain(info.objectGUID) or vguid
            if not announced[key] then
                announced[key] = true
                alert(info.name)
            end
        end
    end
end

-- What the group is targeting: creatures near them that aren't near you.
local function sweepGroupTargets()
    local prefix, n
    if IsInRaid() then prefix, n = "raid", GetNumGroupMembers() else prefix, n = "party", GetNumSubgroupMembers() end
    for i = 1, n do checkUnit(prefix .. i .. "target") end
end

local function sweep()
    if not scanning then return end
    if C_NamePlate and C_NamePlate.GetNamePlates then
        for _, plate in ipairs(C_NamePlate.GetNamePlates() or {}) do
            if plate.namePlateUnitToken then checkUnit(plate.namePlateUnitToken) end
        end
    end
    checkUnit("target")
    checkUnit("mouseover")
    sweepGroupTargets()
    sweepVignettes()
end

-- Button changes put off by combat are made when it ends.
local regen = CreateFrame("Frame")
regen:RegisterEvent("PLAYER_REGEN_ENABLED")
regen:SetScript("OnEvent", function()
    if MobScanner.armPending then updateButton() end
    if MobScanner.platesPending then
        MobScanner.platesPending = false
        MobScanner.applyFriendlyPlates()
    end
end)

frame:SetScript("OnEvent", function(_, event, unit)
    if event == "NAME_PLATE_UNIT_ADDED" then
        checkUnit(unit)
    elseif event == "VIGNETTE_MINIMAP_UPDATED" or event == "VIGNETTES_UPDATED" then
        sweepVignettes()
    elseif event == "UNIT_TARGET" then
        if unit and (unit:find("^party") or unit:find("^raid")) then checkUnit(unit .. "target") end
    elseif event == "PLAYER_TARGET_CHANGED" then
        checkUnit("target")
    elseif event == "UPDATE_MOUSEOVER_UNIT" then
        checkUnit("mouseover")
    end
end)

-- Friendly NPC nameplates, so friendly creatures can be found too. The CVar's old value is kept in the
-- saved settings, so it's put back even after a crash or a logout mid-scan.
local FRIENDLY_CVAR = "nameplateShowFriendlyNPCs"
local function applyFriendlyPlates()
    local st = MobScanner.settings
    if not st then return end
    if InCombatLockdown() then MobScanner.platesPending = true return end
    if scanning and st.friendlyPlates then
        if st.savedFriendly == nil then st.savedFriendly = GetCVar(FRIENDLY_CVAR) end
        if GetCVar(FRIENDLY_CVAR) ~= "1" then SetCVar(FRIENDLY_CVAR, "1") end
    elseif st.savedFriendly ~= nil then
        SetCVar(FRIENDLY_CVAR, st.savedFriendly)
        st.savedFriendly = nil
    end
end
MobScanner.applyFriendlyPlates = applyFriendlyPlates

function setScanning(on)
    scanning = on
    applyFriendlyPlates()
    found = nil
    if ticker then ticker:Cancel() ticker = nil end
    frame:UnregisterAllEvents()
    if on then
        wipe(announced)
        frame:RegisterEvent("NAME_PLATE_UNIT_ADDED")
        frame:RegisterEvent("PLAYER_TARGET_CHANGED")
        frame:RegisterEvent("UPDATE_MOUSEOVER_UNIT")
        frame:RegisterEvent("UNIT_TARGET")
        pcall(frame.RegisterEvent, frame, "VIGNETTE_MINIMAP_UPDATED") -- an event this client lacks is skipped
        pcall(frame.RegisterEvent, frame, "VIGNETTES_UPDATED")
        ticker = C_Timer.NewTicker(POLL, sweep)
        if GetCVarBool and not GetCVarBool("nameplateShowEnemies") then
            setStatus("Scanning, but enemy nameplates are off (Shift+V): only target/mouseover are seen")
        else
            setStatus("Scanning...")
        end
        sweep()
    else
        setStatus("Stopped.")
        Multitool.HideText("mobscan")
    end
    if strip then strip.toggle:SetText(on and "Stop" or "Scan") end
    updateButton()
end

---------------------------------------------------------------------------
-- The strip on the map
---------------------------------------------------------------------------
local function start()
    local text = strtrim(strip.edit:GetText() or "")
    if text == "" then
        setStatus("Enter a creature name.")
        return
    end
    MobScanner.settings.name = text
    want = text:lower()
    setScanning(true)
end

local function buildStrip()
    local map = WorldMapFrame
    local f = CreateFrame("Frame", "MultitoolMobScanner", map, "BackdropTemplate")
    f:SetSize(520, 56)
    -- Just below the map window. If the map fills the screen there's no room below it, so the
    -- strip is clamped back onto the screen (over the map's bottom edge).
    f:SetPoint("TOP", map, "BOTTOM", 0, 2)
    f:SetClampedToScreen(true)
    f:SetBackdrop({ bgFile = "Interface/Buttons/WHITE8x8", edgeFile = "Interface/Tooltips/UI-Tooltip-Border",
        edgeSize = 10, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
    f:SetBackdropColor(0.05, 0.05, 0.05, 0.85)
    f:EnableMouse(true)

    local label = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    label:SetPoint("TOPLEFT", 10, -10)
    label:SetText("Mob scanner")

    f.edit = CreateFrame("EditBox", nil, f, "InputBoxTemplate")
    f.edit:SetSize(150, 20)
    f.edit:SetPoint("LEFT", label, "RIGHT", 10, 0)
    f.edit:SetAutoFocus(false)
    f.edit:SetText(MobScanner.settings.name or "")
    f.edit:SetScript("OnEnterPressed", function(self)
        self:ClearFocus()
        start()
    end)
    f.edit:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)

    f.toggle = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    f.toggle:SetSize(60, 22)
    f.toggle:SetPoint("LEFT", f.edit, "RIGHT", 6, 0)
    f.toggle:SetText(scanning and "Stop" or "Scan")
    f.toggle:SetScript("OnClick", function()
        if scanning then setScanning(false) else start() end
    end)

    f.status = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.status:SetPoint("LEFT", f.toggle, "RIGHT", 10, 0)
    f.status:SetPoint("RIGHT", f, "TOPRIGHT", -8, -15)
    f.status:SetJustifyH("LEFT")
    f.status:SetWordWrap(false)
    f.status:SetText(scanning and "Scanning..." or "")
    -- Second row: options.
    f.friendly = CreateFrame("CheckButton", nil, f, "UICheckButtonTemplate")
    f.friendly:SetSize(22, 22)
    f.friendly:SetPoint("TOPLEFT", 6, -30)
    f.friendly:SetChecked(MobScanner.settings.friendlyPlates)
    f.friendly.label = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.friendly.label:SetPoint("LEFT", f.friendly, "RIGHT", 2, 0)
    f.friendly.label:SetText("Show friendly NPC nameplates while scanning")
    f.friendly:SetScript("OnClick", function(self)
        MobScanner.settings.friendlyPlates = self:GetChecked() and true or false
        if InCombatLockdown() then
            setStatus("Nameplate setting changes after combat.")
            MobScanner.platesPending = true
        else
            applyFriendlyPlates()
        end
    end)
    f.friendly:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Friendly NPC nameplates", 1, 1, 1)
        GameTooltip:AddLine("Lets the scan see friendly creatures too. Your own setting is put back when the scan stops.", 0.8, 0.8, 0.8, true)
        GameTooltip:Show()
    end)
    f.friendly:SetScript("OnLeave", function() GameTooltip:Hide() end)
    strip = f
end

local function setup()
    if strip or not WorldMapFrame then return end
    buildStrip()
    strip:SetShown(Multitool:IsEnabled("MobScanner"))
end

function MobScanner:OnInit()
    -- A scan can't survive a reload: put the CVar back if the last session ended mid-scan.
    applyFriendlyPlates()
    buildMapButton()
    if WorldMapFrame then
        setup()
    else
        Multitool:WhenLoaded("Blizzard_WorldMap", setup)
    end
end

function MobScanner:OnEnable()
    if strip then strip:Show() end
end

function MobScanner:OnDisable()
    if scanning then setScanning(false) end
    if strip then strip:Hide() end
end

-- /mtscan: report on the minimap button and the scan, in the copy window. "/mtscan test" also forces
-- the button on (stop it again with a click, or "/mtscan test" once more).
SLASH_MTSCAN1 = "/mtscan"
local forced = false
-- tostring of one value; T(f()) is safe when f returns nothing, where tostring(f()) would error
local function T(v) return tostring(v) end
SlashCmdList["MTSCAN"] = function(input)
    local lines = {}
    local function P(msg) lines[#lines + 1] = T(msg) end
    local ok, err = pcall(function()
        if (input or ""):lower():find("test") then
            forced = not forced
            if mapButton then
                if forced then placeMapButton() mapButton:Show() else updateButton() end
            end
            P("test mode " .. (forced and "ON: button forced shown" or "OFF"))
        end
        P("module enabled=" .. T(Multitool:IsEnabled("MobScanner")) .. " scanning=" .. T(scanning)
            .. " name=" .. T(MobScanner.settings and MobScanner.settings.name))
        P("strip built=" .. T(strip ~= nil) .. (strip and (" shown=" .. T(strip:IsShown())) or ""))
        P("mapButton built=" .. T(mapButton ~= nil))
        P(("Minimap: shown=%s alpha=%s size=%sx%s level=%s strata=%s parent=%s"):format(
            T(Minimap:IsShown()), T(Minimap:GetAlpha()), T(Minimap:GetWidth()),
            T(Minimap:GetHeight()), T(Minimap:GetFrameLevel()), T(Minimap:GetFrameStrata()),
            T(Minimap:GetParent() and Minimap:GetParent():GetName())))
        if mapButton then
            local b = mapButton
            P(("button: shown=%s visible=%s alpha=%s effAlpha=%s scale=%s effScale=%s size=%sx%s"):format(
                T(b:IsShown()), T(b:IsVisible()), T(b:GetAlpha()),
                T(b:GetEffectiveAlpha()), T(b:GetScale()), T(b:GetEffectiveScale()),
                T(b:GetWidth()), T(b:GetHeight())))
            P(("button: parent=%s strata=%s level=%s ignoreParentAlpha=%s"):format(
                T(b:GetParent() and b:GetParent():GetName()), T(b:GetFrameStrata()),
                T(b:GetFrameLevel()), T(b:IsIgnoringParentAlpha())))
            for i = 1, b:GetNumPoints() do
                local pt, rel, rp, x, y = b:GetPoint(i)
                P(("button point %d: %s -> %s %s (%s, %s)"):format(i, T(pt),
                    T(rel and rel.GetName and rel:GetName() or rel), T(rp), T(x), T(y)))
            end
            P(("button rect: left=%s bottom=%s right=%s top=%s (screen %sx%s)"):format(T(b:GetLeft()),
                T(b:GetBottom()), T(b:GetRight()), T(b:GetTop()),
                T(GetScreenWidth()), T(GetScreenHeight())))
            local regions = { b:GetRegions() }
            for i, r in ipairs(regions) do
                if r.GetTexture then
                    P(("texture %d: %s shown=%s alpha=%s"):format(i, T(r:GetTexture()), T(r:IsShown()),
                        T(r:GetAlpha())))
                end
            end
        end
    end)
    if not ok then P("error: " .. T(err)) end
    Multitool.ShowCopy(table.concat(lines, "\n"))
end

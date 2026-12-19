-- NextFlight: pick a flight destination ahead of time (e.g. while auto-running to a flight master).
-- The next time a flight map opens, that destination is taken for you. The list of destinations comes
-- from flight maps you have opened: every flight point the map shows is remembered, so open each
-- flight master's map once and it appears in the picker afterwards.
-- /mtnext toggles the picker, /mtnext <name> picks a destination by name, /mtnext clear cancels.
local _, ns = ...
local Multitool = ns.Multitool

local NextFlight = Multitool:RegisterModule("NextFlight", {
    desc = "Pick your next flight destination ahead of time; it is taken when you next open a flight map.",
    defaults = { known = {} },   -- faction -> { [node name] = true }, learned from flight maps you open
})

local ROWS, ROW_H = 14, 20

local pending            -- destination name chosen, waiting for the next flight map
local frame, rows, scrollOffset, search

local function faction() return UnitFactionGroup("player") or "Neutral" end

local function knownNames(filter)
    local known = NextFlight.settings.known[faction()] or {}
    local list = {}
    filter = filter and filter:lower() or ""
    for name in pairs(known) do
        if filter == "" or name:lower():find(filter, 1, true) then list[#list + 1] = name end
    end
    table.sort(list)
    return list
end

-- Flight map accessors: classic-style globals, with the C_TaxiMap list as a fallback.
local function taxiNodes()
    local nodes = {}
    if NumTaxiNodes then
        for i = 1, NumTaxiNodes() do
            nodes[#nodes + 1] = { index = i, name = TaxiNodeName(i), type = TaxiNodeGetType(i) }
        end
    elseif C_TaxiMap and C_TaxiMap.GetAllTaxiNodes and GetTaxiMapID then
        for _, n in ipairs(C_TaxiMap.GetAllTaxiNodes(GetTaxiMapID()) or {}) do
            nodes[#nodes + 1] = { index = n.slotIndex, name = n.name, type = n.state == 1 and "REACHABLE"
                or n.state == 0 and "CURRENT" or "DISTANT" }
        end
    end
    return nodes
end

local function sameName(a, b)
    if not (a and b) then return false end
    if a == b then return true end
    -- the map sometimes adds ", Zone"; compare the part before the comma too
    return a:match("^[^,]+") == b:match("^[^,]+")
end

local function refresh()
    if not frame then return end
    local list = knownNames(search:GetText())
    local maxOffset = math.max(0, #list - ROWS)
    scrollOffset = math.min(scrollOffset, maxOffset)
    for i = 1, ROWS do
        local row, name = rows[i], list[scrollOffset + i]
        if name then
            row.name = name
            row.text:SetText(name)
            if name == pending then row.text:SetTextColor(0.3, 1, 0.3) else row.text:SetTextColor(1, 1, 1) end
            row:Show()
        else
            row.name = nil
            row:Hide()
        end
    end
    if pending then
        frame.status:SetText("Next flight: |cff55ff55" .. pending .. "|r")
    else
        frame.status:SetText(#list == 0 and "No flight points known yet - open a flight map first."
            or "Click a destination to take it on your next flight.")
    end
    frame.clear:SetEnabled(pending ~= nil)
end

local function setPending(name)
    pending = name
    if name then Multitool.Print("next flight: " .. name) else Multitool.Print("next flight cleared") end
    refresh()
end

local function build()
    frame = CreateFrame("Frame", "MultitoolNextFlight", UIParent, "BasicFrameTemplateWithInset")
    frame:SetSize(300, 420)
    frame:SetPoint("CENTER", 0, 40)
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
    frame:SetFrameStrata("DIALOG")
    frame.TitleText:SetText("Next flight")
    tinsert(UISpecialFrames, "MultitoolNextFlight")

    search = CreateFrame("EditBox", nil, frame, "InputBoxTemplate")
    search:SetSize(250, 20)
    search:SetPoint("TOPLEFT", 20, -32)
    search:SetAutoFocus(false)
    search:SetScript("OnTextChanged", function() scrollOffset = 0; refresh() end)
    search:SetScript("OnEscapePressed", search.ClearFocus)

    frame.status = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    frame.status:SetPoint("BOTTOMLEFT", 14, 40)
    frame.status:SetPoint("BOTTOMRIGHT", -14, 40)
    frame.status:SetJustifyH("LEFT")

    frame.clear = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    frame.clear:SetSize(100, 22)
    frame.clear:SetPoint("BOTTOM", 0, 12)
    frame.clear:SetText("Clear")
    frame.clear:SetScript("OnClick", function() setPending(nil) end)

    rows = {}
    for i = 1, ROWS do
        local row = CreateFrame("Button", nil, frame)
        row:SetSize(262, ROW_H)
        row:SetPoint("TOPLEFT", 16, -58 - (i - 1) * ROW_H)
        row:SetHighlightTexture("Interface/QuestFrame/UI-QuestTitleHighlight", "ADD")
        row.text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        row.text:SetPoint("LEFT", 4, 0)
        row.text:SetPoint("RIGHT", -4, 0)
        row.text:SetJustifyH("LEFT")
        row:SetScript("OnClick", function(self)
            if not self.name then return end
            setPending(self.name ~= pending and self.name or nil)
        end)
        rows[i] = row
    end

    frame:EnableMouseWheel(true)
    frame:SetScript("OnMouseWheel", function(_, delta)
        scrollOffset = math.max(0, scrollOffset - delta * 3)
        refresh()
    end)
    frame:SetScript("OnShow", refresh)
    frame:Hide()
end

local function toggle()
    if not Multitool:IsEnabled("NextFlight") then
        Multitool.Print("next flight is disabled (/mtool)")
        return
    end
    if not frame then
        scrollOffset = 0
        local ok, err = pcall(build)
        if not ok then Multitool.Print("next flight failed to open: " .. tostring(err)); return end
    end
    if frame:IsShown() then frame:Hide() else frame:Show() end
end
Multitool.ToggleNextFlight = toggle

local events = CreateFrame("Frame")
events:SetScript("OnEvent", function()
    if not Multitool:IsEnabled("NextFlight") then return end
    local nodes = taxiNodes()
    local known = NextFlight.settings.known
    local f = faction()
    known[f] = known[f] or {}
    for _, n in ipairs(nodes) do
        if n.name and n.type ~= "NONE" then known[f][n.name] = true end
    end
    if frame and frame:IsShown() then refresh() end

    if not pending then return end
    local target
    for _, n in ipairs(nodes) do
        if sameName(n.name, pending) then target = n; break end
    end
    if not target then
        Multitool.Print("next flight: " .. pending .. " isn't on this flight map")
        return
    end
    if target.type == "CURRENT" then
        Multitool.Print("next flight: already at " .. pending)
        setPending(nil)
    elseif target.type == "REACHABLE" then
        local name = pending
        pending = nil
        if frame then refresh() end
        Multitool.Print("flying to " .. name)
        TakeTaxiNode(target.index)
    else
        Multitool.Print("next flight: " .. pending .. " can't be reached from here directly")
    end
end)

function NextFlight:OnEnable()
    events:RegisterEvent("TAXIMAP_OPENED")
    BINDING_HEADER_MULTITOOL = "Multitool"
    BINDING_NAME_MULTITOOL_NEXTFLIGHT = "Toggle next flight picker"
end

function NextFlight:OnDisable()
    events:UnregisterAllEvents()
    pending = nil
    if frame then frame:Hide() end
end

SLASH_MTNEXT1 = "/mtnext"
SlashCmdList["MTNEXT"] = function(arg)
    arg = strtrim(arg or "")
    if arg == "" then toggle(); return end
    if not Multitool:IsEnabled("NextFlight") then Multitool.Print("next flight is disabled (/mtool)"); return end
    if arg:lower() == "clear" then setPending(nil); return end
    local matches = knownNames(arg)
    for _, name in ipairs(matches) do
        if name:lower() == arg:lower() then setPending(name); return end
    end
    if #matches == 1 then setPending(matches[1])
    elseif #matches == 0 then Multitool.Print("no known flight point matches '" .. arg .. "'")
    else Multitool.Print(#matches .. " flight points match '" .. arg .. "' - be more specific") end
end

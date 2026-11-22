-- GroupFinder: role sort/filter for Blizzard's LFGBrowseFrame.
-- Currently only the discovery probe (/mtgf) is implemented; the real hooks
-- depend on what the probe finds on this client.
local _, ns = ...
local Multitool = ns.Multitool
local P = Multitool.Print

local GroupFinder = Multitool:RegisterModule("GroupFinder", {
    desc = "Role filter and sort buttons for the group finder (/mtgf = debug probe).",
    defaults = {
        roles = { TANK = true, HEALER = true, DAMAGER = true },
        sortBy = "role",
        showLocation = true,
    },
})

local function sortedKeys(t, filter)
    local keys = {}
    for k, v in pairs(t) do
        if type(k) == "string" and (not filter or k:lower():find(filter, 1, true)) then
            keys[#keys + 1] = k .. (type(v) == "function" and "()" or ("<" .. type(v) .. ">"))
        end
    end
    table.sort(keys)
    return keys
end

local lines = {}
local function out(msg) lines[#lines + 1] = tostring(msg) end

local copyFrame
local function showCopy(text)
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

local function printList(title, list)
    out(title .. " (" .. #list .. ")")
    if #list > 0 then out("  " .. table.concat(list, ", ")) end
end

local function probe(arg)
    arg = (arg or ""):lower()

    if arg == "api" or arg == "" then
        if C_LFGList then
            printList("C_LFGList", sortedKeys(C_LFGList))
        else
            out("C_LFGList is nil")
        end
        local globals = {}
        for k, v in pairs(_G) do
            if type(k) == "string" and type(v) == "function"
                and (k:find("^LFGBrowse") or k:find("^LFGList") or k:find("LFGBrowse")) then
                globals[#globals + 1] = k
            end
        end
        table.sort(globals)
        printList("global LFGBrowse*/LFGList* functions", globals)
    end

    if arg == "frame" or arg == "" then
        local f = _G.LFGBrowseFrame
        if not f then out("LFGBrowseFrame is nil (open the group finder once, or its addon is load-on-demand)") return end
        printList("LFGBrowseFrame fields", sortedKeys(f))
        local kids = {}
        for _, child in ipairs({ f:GetChildren() }) do
            kids[#kids + 1] = (child:GetName() or "<anon>") .. ":" .. child:GetObjectType()
        end
        printList("LFGBrowseFrame children", kids)
    end

    if arg == "results" then
        local fn = C_LFGList and (C_LFGList.GetSearchResults or C_LFGList.GetFilteredSearchResults)
        if not fn then out("no search-results getter found; run /mtgf api") return end
        local a, b = fn()
        out(("results getter returned %s, %s"):format(tostring(a), tostring(b)))
        local ids = type(b) == "table" and b or (type(a) == "table" and a) or nil
        local id = ids and ids[1]
        if not id then out("no results; run a search in the group finder first") return end
        if C_LFGList.GetSearchResultInfo then
            local info = C_LFGList.GetSearchResultInfo(id)
            if type(info) == "table" then
                printList("GetSearchResultInfo(" .. tostring(id) .. ")", sortedKeys(info))
            else
                out("GetSearchResultInfo returned " .. tostring(info))
            end
        end
    end
end

-- /mtgf members: role data per result (needs a search with results showing)
local function dumpVal(v, depth)
    depth = depth or 0
    if type(v) ~= "table" then return tostring(v) end
    if depth >= 2 then return "{...}" end
    local parts = {}
    for k, x in pairs(v) do
        parts[#parts + 1] = tostring(k) .. "=" .. dumpVal(x, depth + 1)
    end
    table.sort(parts)
    return "{" .. table.concat(parts, ", ") .. "}"
end

local function probeMembers()
    local f = _G.LFGBrowseFrame
    if not f then out("LFGBrowseFrame is nil") return end
    out("frame.totalResults = " .. tostring(f.totalResults))
    out("frame.results type = " .. type(f.results) .. ", #=" .. tostring(f.results and #f.results))
    for i = 1, math.min(3, f.results and #f.results or 0) do
        out(("frame.results[%d] = %s"):format(i, dumpVal(f.results[i])))
    end
    local fn = C_LFGList.GetFilteredSearchResults
    local _, ids = fn()
    if type(ids) ~= "table" or not ids[1] then out("no results; run a search first") return end
    out("=== role summary (all results) ===")
    for n = 1, #ids do
        local id = ids[n]
        local info = C_LFGList.GetSearchResultInfo(id)
        local p1 = C_LFGList.GetSearchResultPlayerInfo(id, 1)
        out(("%s members=%s assigned=%s lfgRoles=%s"):format(tostring(id),
            tostring(info and info.numMembers),
            tostring(type(p1) == "table" and p1.assignedRole),
            dumpVal(type(p1) == "table" and p1.lfgRoles, 1)))
    end
    out("=== details (first 3) ===")
    for n = 1, math.min(3, #ids) do
        local id = ids[n]
        local info = C_LFGList.GetSearchResultInfo(id)
        out(("--- result %s: %s, numMembers=%s"):format(tostring(id), tostring(info and info.name), tostring(info and info.numMembers)))
        out("MemberCounts: " .. dumpVal(C_LFGList.GetSearchResultMemberCounts(id)))
        for m = 1, math.min(info and info.numMembers or 0, 5) do
            out(("PlayerInfo(%d): %s"):format(m, dumpVal({ C_LFGList.GetSearchResultPlayerInfo(id, m) })))
        end
        out("LeaderInfo: " .. dumpVal({ C_LFGList.GetSearchResultLeaderInfo(id) }))
        local p1 = C_LFGList.GetSearchResultPlayerInfo(id, 1)
        out("lfgRoles (full): " .. dumpVal(type(p1) == "table" and p1.lfgRoles, 1))
    end
end

-- /mtgf rows: layout of the visible list rows (to place a location label)
local function describeFrame(fr, indent, depth)
    local pad = string.rep("  ", indent)
    local name = fr.GetName and fr:GetName() or "<anon>"
    out(("%s[%s] %s  size=%dx%d"):format(pad, fr:GetObjectType(), tostring(name), fr:GetWidth() or 0, fr:GetHeight() or 0))
    for k, v in pairs(fr) do
        if type(k) == "string" and type(v) ~= "function" then
            local extra = ""
            if type(v) == "table" and v.GetObjectType then extra = " <" .. v:GetObjectType() .. ">" end
            if type(v) ~= "table" or extra ~= "" then
                out(("%s  .%s = %s%s"):format(pad, k, type(v) == "table" and "(widget)" or tostring(v), extra))
            end
        end
    end
    for _, r in ipairs({ fr:GetRegions() }) do
        local t = r:GetObjectType()
        local txt = t == "FontString" and (" text=" .. tostring(r:GetText())) or ""
        local tex = t == "Texture" and (" tex=" .. tostring(r:GetTexture() or r:GetAtlas())) or ""
        local p, rel, rp, x, y = r:GetPoint(1)
        out(("%s  region %s %s%s%s  point=%s/%s/%s,%s"):format(pad, t, tostring(r:GetName() or r:GetParentKey()), txt, tex,
            tostring(p), tostring(rp), tostring(x), tostring(y)))
    end
    if depth > 0 then
        for _, c in ipairs({ fr:GetChildren() }) do describeFrame(c, indent + 1, depth - 1) end
    end
end

local function probeRows()
    local f = _G.LFGBrowseFrame
    if not (f and f.ScrollBox and f.ScrollBox.ForEachFrame) then out("no ScrollBox:ForEachFrame") return end
    local n = 0
    f.ScrollBox:ForEachFrame(function(row)
        n = n + 1
        if n <= 4 then
            out("=== visible row " .. n .. " ===")
            describeFrame(row, 0, 2)
        end
    end)
    out("visible rows: " .. n)
end

SLASH_MTGF1 = "/mtgf"
SlashCmdList["MTGF"] = function(input)
    wipe(lines)
    local arg = (input or ""):lower()
    if arg == "members" or arg == "rows" then
        local ok, err = pcall(arg == "rows" and probeRows or probeMembers)
        if not ok then out("error: " .. tostring(err)) end
    else
        probe(input)
    end
    showCopy(#lines > 0 and table.concat(lines, "\n") or "(no output)")
end

---------------------------------------------------------------------------
-- Role filter / sort for LFGBrowseFrame
---------------------------------------------------------------------------
local ROLES = { "TANK", "HEALER", "DAMAGER" }
local ROLE_LABEL = { TANK = "T", HEALER = "H", DAMAGER = "D" }
local ROLE_PRIORITY = { TANK = 1, HEALER = 2, DAMAGER = 3 }
local SORTS = { "default", "role", "level" }

local active = false     -- module enabled
local hooked = false     -- UpdateResultList hook installed
local busy = false       -- re-entrancy guard
local buttons = {}
local sortButton
local updateAllRows  -- defined below; refreshes the location labels on visible rows

-- Set of roles present in a search result (group counts, or the solo player's chosen roles).
-- Roles a solo player queued as. lfgRoles ({tank=, healer=, dps=} booleans) is the source of
-- truth; assignedRole and the member counts are unreliable (e.g. a healer-only player can
-- have assignedRole=DAMAGER), so assignedRole is only a fallback when lfgRoles is all false.
local LFG_KEYS = { tank = "TANK", healer = "HEALER", dps = "DAMAGER" }

local function rolesOf(id)
    local set, any = {}, false
    local p = C_LFGList.GetSearchResultPlayerInfo(id, 1)
    if type(p) == "table" then
        if type(p.lfgRoles) == "table" then
            for key, role in pairs(LFG_KEYS) do
                if p.lfgRoles[key] then set[role] = true; any = true end
            end
        end
        if not any and ROLE_PRIORITY[p.assignedRole] then
            set[p.assignedRole] = true
            any = true
        end
    end
    return set, any
end

local function bestPriority(set)
    local best = 99
    for r in pairs(set) do
        if ROLE_PRIORITY[r] < best then best = ROLE_PRIORITY[r] end
    end
    return best
end

local function leaderLevel(id)
    local p = C_LFGList.GetSearchResultPlayerInfo(id, 1)
    return type(p) == "table" and p.level or 0
end

local function refreshList()
    local f = _G.LFGBrowseFrame
    if f and f.UpdateResultList then f:UpdateResultList() end
end

local function updateButtons()
    local s = GroupFinder.settings
    for role, b in pairs(buttons) do
        local on = s.roles[role]
        b:SetAlpha(on and 1 or 0.4)
    end
    if sortButton then sortButton:SetText("Sort: " .. s.sortBy) end
end

local function applyFilterAndSort()
    local f = _G.LFGBrowseFrame
    if not (active and f) or busy then return end
    busy = true
    local ok, err = pcall(function()
        local s = GroupFinder.settings
        local _, all = C_LFGList.GetFilteredSearchResults()
        if type(all) ~= "table" then return end
        -- Keep Blizzard's own ordering as the base if its sorter works in place.
        local base = {}
        for i, id in ipairs(all) do base[i] = id end
        if LFGBrowseUtil_SortSearchResults then
            local sorted = LFGBrowseUtil_SortSearchResults(base)
            if type(sorted) == "table" then base = sorted end
        end

        local kept, meta = {}, {}
        for _, id in ipairs(base) do
            local set, any = rolesOf(id)
            local info = C_LFGList.GetSearchResultInfo(id)
            local isGroup = info and (info.numMembers or 1) > 1
            -- Groups are never filtered out; only individuals are filtered by role.
            local pass = isGroup or not any
            if not pass then
                for role in pairs(set) do
                    if s.roles[role] then pass = true break end
                end
            end
            if pass then
                kept[#kept + 1] = id
                meta[id] = { isGroup = isGroup, pri = bestPriority(set),
                    level = leaderLevel(id), pos = #kept }
            end
        end

        -- Sort only the individuals, and only within the slots they already occupy,
        -- so Blizzard's placement of the groups section is left untouched.
        if s.sortBy == "role" or s.sortBy == "level" then
            local slots, people = {}, {}
            for i, id in ipairs(kept) do
                if not meta[id].isGroup then
                    slots[#slots + 1] = i
                    people[#people + 1] = id
                end
            end
            table.sort(people, function(a, b)
                local x, y = meta[a], meta[b]
                if s.sortBy == "role" then
                    if x.pri ~= y.pri then return x.pri < y.pri end
                elseif x.level ~= y.level then
                    return x.level > y.level
                end
                return x.pos < y.pos
            end)
            for n, i in ipairs(slots) do kept[i] = people[n] end
        end

        f.results = kept
        f.totalResults = #kept
        if f.UpdateResults then f:UpdateResults() end
        updateAllRows()
    end)
    busy = false
    if not ok then Multitool.Print("GroupFinder error: " .. tostring(err)) end
end

local function createUI(f)
    local prev
    for _, role in ipairs(ROLES) do
        local b = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
        b:SetSize(24, 22)
        b:SetText(ROLE_LABEL[role])
        if prev then
            b:SetPoint("RIGHT", prev, "LEFT", -2, 0)
        else
            -- Just above the window's top-right corner, clear of the dropdowns.
            b:SetPoint("BOTTOMRIGHT", f, "TOPRIGHT", -4, 2)
        end
        b:SetScript("OnClick", function()
            local s = GroupFinder.settings
            s.roles[role] = not s.roles[role]
            updateButtons()
            refreshList()
        end)
        b:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
            GameTooltip:SetText("Show " .. role:lower() .. " listings")
            GameTooltip:Show()
        end)
        b:SetScript("OnLeave", function() GameTooltip:Hide() end)
        buttons[role] = b
        prev = b
    end
    sortButton = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    sortButton:SetSize(90, 22)
    sortButton:SetPoint("RIGHT", prev, "LEFT", -4, 0)
    sortButton:SetScript("OnClick", function()
        local s = GroupFinder.settings
        for i, name in ipairs(SORTS) do
            if name == s.sortBy then
                s.sortBy = SORTS[i % #SORTS + 1]
                break
            end
        end
        updateButtons()
        refreshList()
    end)
    updateButtons()
end

local function setVisible(show)
    for _, b in pairs(buttons) do b:SetShown(show) end
    if sortButton then sortButton:SetShown(show) end
end

local function trySetup()
    local f = _G.LFGBrowseFrame
    if not f or hooked or not f.UpdateResultList then return end
    hooked = true
    createUI(f)
    hooksecurefunc(f, "UpdateResultList", applyFilterAndSort)
    installLocationUpdater(f)
    setVisible(active)
end

-- Location label: after the class icon on rows for individual players (not groups/headings).
local function updateRow(row)
    local text
    if active and GroupFinder.settings.showLocation and row.resultID and row.ClassIcon then
        local info = C_LFGList.GetSearchResultInfo(row.resultID)
        if info and (info.numMembers or 1) <= 1 then
            local p = C_LFGList.GetSearchResultPlayerInfo(row.resultID, 1)
            text = type(p) == "table" and p.areaName or nil
        end
    end
    local label = row.MultitoolLocation
    if text and text ~= "" then
        if not label then
            label = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            -- Same baseline as the name/level text (the icon sits 5px below it).
            label:SetPoint("BOTTOMLEFT", row.ClassIcon, "BOTTOMRIGHT", 6, 5)
            label:SetTextColor(0.6, 0.8, 1)
            row.MultitoolLocation = label
        end
        label:SetText(text)
        label:Show()
    elseif label then
        label:Hide()
    end
end

function updateAllRows()
    local f = _G.LFGBrowseFrame
    if f and f.ScrollBox and f.ScrollBox.ForEachFrame then
        f.ScrollBox:ForEachFrame(updateRow)
    end
end

-- Rows are recycled while scrolling, so refresh the labels a few times a second while shown.
local function installLocationUpdater(f)
    local elapsed = 0
    local ticker = CreateFrame("Frame", nil, f)
    ticker:SetScript("OnUpdate", function(_, dt)
        elapsed = elapsed + dt
        if elapsed < 0.2 then return end
        elapsed = 0
        pcall(updateAllRows)
    end)
end

local loader = CreateFrame("Frame")
loader:RegisterEvent("ADDON_LOADED")
loader:SetScript("OnEvent", function()
    if active and not hooked then trySetup() end
end)

function GroupFinder:OnEnable()
    active = true
    if hooked then
        setVisible(true)
        updateButtons()
        refreshList()
    else
        trySetup()
    end
end

function GroupFinder:OnDisable()
    active = false
    if hooked then
        setVisible(false)
        refreshList()   -- restores Blizzard's unfiltered list (hook is a no-op while disabled)
        updateAllRows() -- hides the location labels
    end
end

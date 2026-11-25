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
        minLevel = 0,  -- 0 = no minimum
        classes = {},  -- CLASSFILE = false for hidden classes; missing = shown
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
-- Plain role icons (no circular frame): the LFG role sheet, 256x256 with 66px cells.
-- Cell positions are the ones Details uses for the same sheet. (The PORTRAITROLES sheet is the
-- circular one, so it's not used here.)
local ROLE_SHEET = "Interface\\LFGFrame\\UI-LFG-ICON-ROLES"
local ROLE_COORDS = {
    TANK = { 0 / 256, 66 / 256, 67 / 256, 132 / 256 },
    HEALER = { 67 / 256, 132 / 256, 0 / 256, 66 / 256 },
    DAMAGER = { 67 / 256, 132 / 256, 67 / 256, 132 / 256 },
}
local ROLE_NOUN = { TANK = "tanks", HEALER = "healers", DAMAGER = "DPS" }

-- Both Blizzard role sheets have a circular frame, so the plain icons come from BigWigs' own
-- role art (used in place; its license doesn't allow copying). Without BigWigs installed we
-- fall back to the circled sheet.
local BIGWIGS_ICONS = {
    TANK = "Interface\\AddOns\\BigWigs\\Media\\Icons\\Menus\\Role_Tank",
    HEALER = "Interface\\AddOns\\BigWigs\\Media\\Icons\\Menus\\Role_Healer",
    DAMAGER = "Interface\\AddOns\\BigWigs\\Media\\Icons\\Menus\\Role_Damage",
}

local function bigWigsInstalled()
    if C_AddOns and C_AddOns.DoesAddOnExist then
        return C_AddOns.DoesAddOnExist("BigWigs")
    end
    local getInfo = (C_AddOns and C_AddOns.GetAddOnInfo) or GetAddOnInfo
    return getInfo and getInfo("BigWigs") ~= nil
end

local function setRoleIcon(tex, role)
    if bigWigsInstalled() then
        tex:SetTexture(BIGWIGS_ICONS[role])
        tex:SetTexCoord(0, 1, 0, 1)
    else
        tex:SetTexture(ROLE_SHEET)
        tex:SetTexCoord(unpack(ROLE_COORDS[role]))
    end
end
local ROLE_PRIORITY = { TANK = 1, HEALER = 2, DAMAGER = 3 }
local SORTS = { "default", "role", "level" }

local active = false     -- module enabled
local hooked = false     -- UpdateResultList hook installed
local busy = false       -- re-entrancy guard
local buttons = {}
local sortButton
local minTab, minBox, minBorder, minLabel   -- minimum-level tab, input, inset border, caption
local classButton, classWindow   -- class filter button and its checkbox popup
local updateClassUI              -- defined in createUI; syncs checkboxes and button
local updateAllRows  -- defined below; refreshes the location labels on visible rows
local installLocationUpdater  -- defined below; starts the periodic label refresh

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

local function leaderClass(id)
    local p = C_LFGList.GetSearchResultPlayerInfo(id, 1)
    return type(p) == "table" and p.classFilename or nil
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
    if minBox and not minBox:HasFocus() then
        minBox:SetText((s.minLevel or 0) > 0 and tostring(s.minLevel) or "")
    end
    if updateClassUI then updateClassUI() end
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
            -- Class filter, individuals only; an unknown class is let through.
            if pass and not isGroup then
                local class = leaderClass(id)
                if class and s.classes and s.classes[class] == false then pass = false end
            end
            -- Minimum level applies to individuals only; an unknown level (0) is let through.
            local minLevel = s.minLevel or 0
            if pass and not isGroup and minLevel > 0 then
                local level = leaderLevel(id)
                if level > 0 and level < minLevel then pass = false end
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
    -- Class filter button: the rightmost control, just above the window's top-right corner,
    -- clear of the dropdowns. The role buttons chain to its left.
    classButton = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    classButton:SetSize(76, 22)   -- wide enough for "9 Classes"
    classButton:SetText("Classes")
    classButton:SetPoint("BOTTOMRIGHT", f, "TOPRIGHT", -4, 2)

    local prev = classButton
    for _, role in ipairs(ROLES) do
        local b = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
        b:SetSize(24, 22)
        local icon = b:CreateTexture(nil, "OVERLAY")
        icon:SetSize(16, 16)
        icon:SetPoint("CENTER", b, "CENTER", 0, 0)
        setRoleIcon(icon, role)
        b:SetPoint("RIGHT", prev, "LEFT", -(prev == classButton and 6 or 2), 0)
        -- Tooltip says what the button is doing right now: "Showing tanks" / "Hiding tanks".
        local function showTip(self)
            GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
            local showing = GroupFinder.settings.roles[role]
            GameTooltip:SetText((showing and "Showing " or "Hiding ") .. ROLE_NOUN[role])
            GameTooltip:Show()
        end
        b:SetScript("OnClick", function(self)
            local s = GroupFinder.settings
            s.roles[role] = not s.roles[role]
            updateButtons()
            refreshList()
            showTip(self)  -- the mouse is still over the button, so refresh its tooltip
        end)
        b:SetScript("OnEnter", showTip)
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

    -- Minimum level: empty = no minimum; digits only.
    -- The control is a red tab, same template and height as the buttons, holding a caption
    -- and the input. The tab itself ignores the mouse so it never shows a pressed state.
    minTab = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    minTab:SetSize(96, 22)   -- wider on the left only: more room between the caption and the box
    minTab:SetPoint("RIGHT", sortButton, "LEFT", -2, 0)
    minTab:EnableMouse(false)
    local tabLevel = minTab:GetFrameLevel()

    minLabel = minTab:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    minLabel:SetPoint("LEFT", minTab, "LEFT", 10, 0)
    minLabel:SetText("Min Lvl")

    -- Small dark inset in the tab's right end: the box proper, brighter edge while typing.
    minBorder = CreateFrame("Frame", nil, f, "BackdropTemplate")
    minBorder:SetSize(28, 16)
    minBorder:SetPoint("RIGHT", minTab, "RIGHT", -10, 0)  -- 2px narrower, same center as before
    minBorder:SetFrameLevel(tabLevel + 1)
    minBorder:SetBackdrop({
        bgFile = "Interface/Buttons/WHITE8x8",
        edgeFile = "Interface/Buttons/WHITE8x8",
        edgeSize = 1,
    })
    minBorder:SetBackdropColor(0, 0, 0, 0.75)
    minBorder:SetBackdropBorderColor(0.5, 0.5, 0.5)  -- grey when not focused (like the buttons' edge)

    minBox = CreateFrame("EditBox", nil, f)
    minBox:SetPoint("TOPLEFT", minBorder, "TOPLEFT", 2, -1)
    minBox:SetPoint("BOTTOMRIGHT", minBorder, "BOTTOMRIGHT", -2, 1)
    minBox:SetFrameLevel(tabLevel + 2)
    minBox:SetAutoFocus(false)
    minBox:SetNumeric(true)
    minBox:SetMaxLetters(2)
    minBox:SetFontObject(GameFontHighlight)
    minBox:SetJustifyH("CENTER")
    minBox:SetScript("OnEditFocusGained", function() minBorder:SetBackdropBorderColor(1, 0.82, 0) end)
    minBox:SetScript("OnEditFocusLost", function() minBorder:SetBackdropBorderColor(0.5, 0.5, 0.5) end)
    minBox:SetScript("OnTextChanged", function(self, userInput)
        if not userInput then return end   -- ignore our own SetText calls
        GroupFinder.settings.minLevel = tonumber(self:GetText()) or 0
        refreshList()
    end)
    minBox:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    minBox:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)

    -- Class filter popup: a "Select all" row, then one class-colored checkbox per class.
    local classes = {}
    for file, name in pairs(LOCALIZED_CLASS_NAMES_MALE or {}) do
        classes[#classes + 1] = { file = file, name = name }
    end
    table.sort(classes, function(a, b) return a.name < b.name end)

    local function classRGB(file)
        local c = RAID_CLASS_COLORS and RAID_CLASS_COLORS[file]
        if c then return c.r, c.g, c.b end
        return 1, 1, 1
    end

    local ROW = 24
    classWindow = CreateFrame("Frame", "MultitoolClassFilter", UIParent, "BackdropTemplate")
    classWindow:SetSize(200, 44 + (#classes + 1) * ROW)
    classWindow:SetPoint("TOPRIGHT", classButton, "BOTTOMRIGHT", 0, -4)
    classWindow:SetFrameStrata("DIALOG")
    classWindow:SetBackdrop({
        bgFile = "Interface/DialogFrame/UI-DialogBox-Background",
        edgeFile = "Interface/DialogFrame/UI-DialogBox-Border",
        edgeSize = 16,
        insets = { left = 4, right = 4, top = 4, bottom = 4 },
    })
    classWindow:EnableMouse(true)
    classWindow:Hide()
    tinsert(UISpecialFrames, "MultitoolClassFilter")  -- Esc closes it

    local title = classWindow:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOP", 0, -12)
    title:SetText("Show classes")
    local close = CreateFrame("Button", nil, classWindow, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", 2, 2)

    local checks = {}
    local function addRow(index, label, r, g, b)
        local cb = CreateFrame("CheckButton", nil, classWindow, "UICheckButtonTemplate")
        cb:SetSize(24, 24)
        cb:SetPoint("TOPLEFT", 14, -30 - (index - 1) * ROW)
        cb:SetHitRectInsets(0, -140, 0, 0)  -- the label is clickable too
        local text = cb:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        text:SetPoint("LEFT", cb, "RIGHT", 2, 0)
        text:SetText(label)
        text:SetTextColor(r, g, b)
        return cb
    end

    local selectAll = addRow(1, "Select all", 1, 0.82, 0)
    for i, c in ipairs(classes) do
        local cb = addRow(i + 1, c.name, classRGB(c.file))
        cb:SetScript("OnClick", function(self)
            GroupFinder.settings.classes[c.file] = self:GetChecked() and true or false
            updateClassUI()
            refreshList()
        end)
        checks[c.file] = cb
    end
    selectAll:SetScript("OnClick", function(self)
        local on = self:GetChecked() and true or false
        for _, c in ipairs(classes) do
            GroupFinder.settings.classes[c.file] = on
        end
        updateClassUI()
        refreshList()
    end)

    function updateClassUI()
        local s = GroupFinder.settings
        local count = 0
        for _, c in ipairs(classes) do
            local shown = s.classes[c.file] ~= false
            checks[c.file]:SetChecked(shown)
            if shown then count = count + 1 end
        end
        selectAll:SetChecked(count == #classes)
        if count == #classes then
            classButton:SetText("Classes")   -- no filter active
        else
            classButton:SetText(count .. (count == 1 and " Class" or " Classes"))
        end
    end

    classButton:SetScript("OnClick", function()
        classWindow:SetShown(not classWindow:IsShown())
    end)
    classButton:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:SetText("Showing:")
        local any = false
        for _, c in ipairs(classes) do
            if GroupFinder.settings.classes[c.file] ~= false then
                any = true
                GameTooltip:AddLine(c.name, classRGB(c.file))
            end
        end
        if not any then GameTooltip:AddLine("No classes", 0.6, 0.6, 0.6) end
        GameTooltip:Show()
    end)
    classButton:SetScript("OnLeave", function() GameTooltip:Hide() end)

    updateButtons()
end

local function setVisible(show)
    for _, b in pairs(buttons) do b:SetShown(show) end
    if sortButton then sortButton:SetShown(show) end
    if minBox then minBox:SetShown(show) end
    if minBorder then minBorder:SetShown(show) end
    if classButton then classButton:SetShown(show) end
    if classWindow and not show then classWindow:Hide() end
    if minTab then minTab:SetShown(show) end  -- its caption is a region of the tab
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
    local text, unknown
    if active and GroupFinder.settings.showLocation and row.resultID and row.ClassIcon then
        local info = C_LFGList.GetSearchResultInfo(row.resultID)
        -- No info yet: fall back on which kind of data display Blizzard gave the row.
        local solo = info and (info.numMembers or 1) <= 1
        if not info then
            local d = row.DataDisplay
            solo = d and d.Solo and d.Solo:IsShown() or false
        end
        if solo then
            local p = info and C_LFGList.GetSearchResultPlayerInfo(row.resultID, 1)
            text = type(p) == "table" and p.areaName or nil
            if not text or text == "" then
                text, unknown = "UNKNOWN...", true  -- the client hasn't given us a zone (yet)
            end
        end
    end
    local label = row.MultitoolLocation
    if text and text ~= "" then
        if not label then
            label = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            -- Same baseline as the name/level text (the icon sits 5px below it).
            label:SetPoint("BOTTOMLEFT", row.ClassIcon, "BOTTOMRIGHT", 6, 5)
            row.MultitoolLocation = label
        end
        if unknown then
            label:SetTextColor(1, 0.1, 0.1)
        else
            label:SetTextColor(0.6, 0.8, 1)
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

-- Rows are recycled while scrolling, so refresh the labels ~20 times a second while shown
-- (only the ~7 visible rows exist, so this is cheap).
function installLocationUpdater(f)
    local elapsed = 0
    local ticker = CreateFrame("Frame", nil, f)
    ticker:SetScript("OnUpdate", function(_, dt)
        elapsed = elapsed + dt
        if elapsed < 0.05 then return end
        elapsed = 0
        local ok, err = pcall(updateAllRows)
        if not ok and not GroupFinder.reportedLocError then
            GroupFinder.reportedLocError = true  -- report once, not five times a second
            Multitool.Print("GroupFinder location error: " .. tostring(err))
        end
    end)
end

-- /mtgf loc: why are the location labels (not) showing?
do
    local orig = SlashCmdList["MTGF"]
    SlashCmdList["MTGF"] = function(input)
        if (input or ""):lower() ~= "loc" then return orig(input) end
        wipe(lines)
        local f = _G.LFGBrowseFrame
        out(("active=%s hooked=%s showLocation=%s"):format(tostring(active), tostring(hooked),
            tostring(GroupFinder.settings and GroupFinder.settings.showLocation)))
        out("LFGBrowseFrame=" .. tostring(f ~= nil) .. " ScrollBox.ForEachFrame="
            .. tostring(f and f.ScrollBox and f.ScrollBox.ForEachFrame ~= nil))
        if f and f.ScrollBox and f.ScrollBox.ForEachFrame then
            f.ScrollBox:ForEachFrame(function(row)
                local label = row.MultitoolLocation
                local ok, err = pcall(updateRow, row)
                local info = row.resultID and C_LFGList.GetSearchResultInfo(row.resultID)
                local p = row.resultID and C_LFGList.GetSearchResultPlayerInfo(row.resultID, 1)
                out(("row resultID=%s ClassIcon=%s members=%s areaName=%s | updateRow ok=%s%s | label=%s shown=%s text=%s"):format(
                    tostring(row.resultID), tostring(row.ClassIcon ~= nil),
                    tostring(info and info.numMembers), tostring(type(p) == "table" and p.areaName),
                    tostring(ok), ok and "" or (" err=" .. tostring(err)),
                    tostring(row.MultitoolLocation ~= nil),
                    tostring(row.MultitoolLocation and row.MultitoolLocation:IsShown()),
                    tostring(row.MultitoolLocation and row.MultitoolLocation:GetText())))
            end)
        end
        showCopy(table.concat(lines, "\n"))
    end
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

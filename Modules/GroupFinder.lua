-- GroupFinder: role sort/filter for Blizzard's LFGBrowseFrame.
-- Currently only the discovery probe (/mtgf) is implemented; the real hooks
-- depend on what the probe finds on this client.
local _, ns = ...
local Multitool = ns.Multitool
local P = Multitool.Print

local GroupFinder = Multitool:RegisterModule("GroupFinder", {
    desc = "Role filter and sort buttons for the group finder (/mtgf = debug probe).",
    perCharacter = true,   -- filters, sort and favorites are saved per character
    defaults = {
        roles = { TANK = true, HEALER = true, DAMAGER = true },
        sortBy = "role",
        showLocation = true,
        showGroups = true,
        minLevel = 0,  -- 0 = no minimum
        descFilter = "",  -- only show entries whose description contains this
        classes = {},  -- CLASSFILE = false for hidden classes; missing = shown
        groupClasses = {},  -- same, for groups: hide a group that has any unchecked class in it
        favorites = {},   -- activityID -> true; listed first in the activity dropdown
        favoritesOn = true,   -- false = leave the activity dropdown alone (/mtgf favorites off)
        groupRoles = {},  -- ROLE = { min =, max = } member counts a group must have; nil = no limit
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

local showCopy = Multitool.ShowCopy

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

SLASH_MTGF1 = "/mtgf"
SlashCmdList["MTGF"] = function(input)
    local sub, val = (input or ""):lower():match("^%s*(%S*)%s*(%S*)")
    if sub == "favorites" then
        -- /mtgf favorites [on|off]: one line in chat, no debug window
        local settings = GroupFinder.settings
        if val == "debug" then
            showCopy(GroupFinder.menuDebug or "open the activity dropdown first, then run this again")
            return
        end
        if val == "on" or val == "off" then
            settings.favoritesOn = (val == "on")
            Multitool.Print("favorites turned " .. val .. " (takes effect the next time the activity menu opens)")
            return
        end
        Multitool.Print("favorites are " .. (settings.favoritesOn == false and "off" or "on"))
        return
    end
    wipe(lines)
    local arg = (input or ""):lower()
    if arg == "members" then
        local ok, err = pcall(probeMembers)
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
local SORTS = { "default", "role", "level", "class" }

local active = false     -- module enabled
local hooked = false     -- UpdateResultList hook installed
local busy = false       -- re-entrancy guard
local buttons = {}
local sortButton
local descTab, descBox, descBorder, descLabel, descClear  -- description-filter tab under the window
local minTab, minBox, minBorder, minLabel  -- minimum-level tab, input, inset border, caption
local classButton, classWindow   -- class filter button and its checkbox popup
local groupButton                -- shows/hides group listings
local groupArrow, groupWindow    -- the arrow beside it and its class filter popup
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

-- Localized class name of the leader, for sorting; unknown classes sort last.
local function className(id)
    local file = leaderClass(id)
    return file and (LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[file]) or file or "~"
end

-- A listing is a group when it has several members. (The open-slot counts can't tell them apart:
-- individuals report open tank/healer/damage slots too.)
local function isGroupResult(id, info)
    info = info or C_LFGList.GetSearchResultInfo(id)
    return info and (info.numMembers or 1) > 1 or false
end

-- True when any member of a group listing is a class unchecked in the group filters.
local function hasHiddenClass(id, info)
    local hidden = GroupFinder.settings.groupClasses
    if not (hidden and next(hidden)) then return false end
    for m = 1, (info and info.numMembers or 1) do
        local p = C_LFGList.GetSearchResultPlayerInfo(id, m)
        local class = type(p) == "table" and p.classFilename
        if class and hidden[class] == false then return true end
    end
    return false
end

-- True when a group's count of some role (or its total size, key TOTAL) falls outside the min/max set
-- for it (inclusive).
local function rolesOutOfRange(id)
    local limits = GroupFinder.settings.groupRoles
    if not (limits and next(limits)) then return false end
    local counts = C_LFGList.GetSearchResultMemberCounts(id)
    if type(counts) ~= "table" then return false end
    for role, limit in pairs(limits) do
        local n = counts[role] or 0
        if role == "TOTAL" then
            local info = C_LFGList.GetSearchResultInfo(id)
            n = info and info.numMembers
            if not n then
                n = 0
                for _, v in pairs(counts) do if type(v) == "number" then n = n + v end end
            end
        end
        if (limit.min and n < limit.min) or (limit.max and n > limit.max) then return true end
    end
    return false
end

local applyFilterAndSort   -- defined further down
-- Re-applies the filters to the list on screen. Deliberately not f:UpdateResultList(): running that
-- from an addon click would make Blizzard's code write its state under our taint.
local function refreshList()
    applyFilterAndSort(true)
end

local function updateButtons()
    local s = GroupFinder.settings
    for role, b in pairs(buttons) do
        local on = s.roles[role]
        b:SetAlpha(on and 1 or 0.4)
    end
    -- Both halves of the combo dim together.
    if groupButton then groupButton:SetAlpha(s.showGroups ~= false and 1 or 0.4) end
    if groupArrow then groupArrow:SetAlpha(s.showGroups ~= false and 1 or 0.4) end
    if sortButton then sortButton:SetText("Sort: " .. s.sortBy) end
    if minBox and not minBox:HasFocus() then
        minBox:SetText((s.minLevel or 0) > 0 and tostring(s.minLevel) or "")
    end
    if descBox and not descBox:HasFocus() then descBox:SetText(s.descFilter or "") end
    if updateClassUI then updateClassUI() end
end

-- Replaces what the result list shows with the filtered, sorted entries. This only builds a new data
-- provider for the scroll box (same node shapes Blizzard uses: a divider node per section with the
-- results as its children) and hands it over. It does NOT write LFGBrowseFrame.results/.totalResults
-- or call UpdateResults: values an addon writes there are tainted, and the group finder's own code
-- then taints its category/tab state and refuses to Search() when you list or join.
local function showResults(f, kept, meta)
    local sb = f.ScrollBox
    if not (sb and sb.SetDataProvider and CreateTreeDataProvider) then return end
    local dp = CreateTreeDataProvider()
    local index = 0
    for _, wantGroups in ipairs({ true, false }) do
        local section
        for _, id in ipairs(kept) do
            if meta[id].isGroup == wantGroups then
                if not section then section = dp:Insert({ dividerType = wantGroups and 2 or 1 }) end
                index = index + 1
                section:Insert({ category = wantGroups and 2 or 1, index = index, resultID = id })
            end
        end
    end
    sb:SetDataProvider(dp, (ScrollBoxConstants and ScrollBoxConstants.RetainScrollPosition) or true)
end

-- force: rebuild even while the module is off (with no filtering), to put Blizzard's list back.
function applyFilterAndSort(force)
    local f = _G.LFGBrowseFrame
    if not f or busy or not (active or force == true) then return end
    local filtering = active
    busy = true
    local ok, err = pcall(function()
        local s = GroupFinder.settings
        -- Blizzard's own list and order, read only: we never write to the frame's own fields.
        local base = {}
        if type(f.results) == "table" and #f.results > 0 then
            for i, id in ipairs(f.results) do base[i] = id end
        else
            local _, all = C_LFGList.GetFilteredSearchResults()
            if type(all) ~= "table" then return end
            for i, id in ipairs(all) do base[i] = id end
        end

        local kept, meta = {}, {}
        for _, id in ipairs(base) do
            local set, any = rolesOf(id)
            local info = C_LFGList.GetSearchResultInfo(id)
            local isGroup = isGroupResult(id, info)
            -- Groups are hidden only by the Groups toggle; the role buttons filter individuals.
            local pass = isGroup or not any
            if filtering then
                if isGroup then pass = s.showGroups ~= false and not hasHiddenClass(id, info) and not rolesOutOfRange(id) end
                if not pass and not isGroup then
                    for role in pairs(set) do
                        if s.roles[role] then pass = true break end
                    end
                end
                -- Class filter, individuals only; an unknown class is let through.
                if pass and not isGroup then
                    local class = leaderClass(id)
                    if class and s.classes and s.classes[class] == false then pass = false end
                end
                -- Description filter: case-insensitive substring of the entry's description.
                local want = (s.descFilter or ""):lower()
                if pass and want ~= "" then
                    local comment = info and info.comment or ""
                    if not comment:lower():find(want, 1, true) then pass = false end
                end
                -- Minimum level applies to individuals only; an unknown level (0) is let through.
                local minLevel = s.minLevel or 0
                if pass and not isGroup and minLevel > 0 then
                    local level = leaderLevel(id)
                    if level > 0 and level < minLevel then pass = false end
                end
            else
                pass = true
            end
            if pass then
                kept[#kept + 1] = id
                meta[id] = { isGroup = isGroup, pri = bestPriority(set),
                    level = leaderLevel(id), class = className(id), pos = #kept }
            end
        end

        -- Sort only the individuals, and only within the slots they already occupy,
        -- so Blizzard's placement of the groups section is left untouched.
        if filtering and (s.sortBy == "role" or s.sortBy == "level" or s.sortBy == "class") then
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
                elseif s.sortBy == "class" then
                    -- By class name, then highest level first within a class.
                    if x.class ~= y.class then return x.class < y.class end
                    if x.level ~= y.level then return x.level > y.level end
                elseif x.level ~= y.level then
                    return x.level > y.level
                end
                return x.pos < y.pos
            end)
            for n, i in ipairs(slots) do kept[i] = people[n] end
        end

        -- Remembered for the "Groups" / "Players" heading rows.
        local nGroups = 0
        for _, id in ipairs(kept) do
            if meta[id].isGroup then nGroups = nGroups + 1 end
        end
        GroupFinder.counts = { groups = nGroups, players = #kept - nGroups }
        showResults(f, kept, meta)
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

    -- Groups toggle: between the class button and the role buttons. The word is used rather than
    -- an icon, since there's no stock "three people" texture to rely on.
    groupButton = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    groupButton:SetSize(56, 22)
    groupButton:SetText("Groups")
    -- Combo button: the word toggles groups, the arrow stuck to its right opens the group filters.
    groupArrow = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    groupArrow:SetSize(20, 22)
    groupArrow:SetPoint("RIGHT", classButton, "LEFT", -2, 0)
    local arrow = groupArrow:CreateTexture(nil, "OVERLAY")
    arrow:SetTexture("Interface/ChatFrame/ChatFrameExpandArrow")
    arrow:SetSize(12, 12)
    arrow:SetPoint("CENTER")
    arrow:SetRotation(-math.pi / 2)   -- the texture points right; turn it to point down
    groupButton:SetPoint("RIGHT", groupArrow, "LEFT", 0, 0)
    -- Join the two into one [Groups|v]: collapse the rounded end caps where they meet (the middle
    -- texture is anchored to the cap, so it then runs to the button's edge) and draw a divider.
    for _, cap in ipairs({ groupButton.Right, groupArrow.Left }) do
        cap:SetWidth(0.001)
        cap:SetAlpha(0)
    end
    local divider = groupArrow:CreateTexture(nil, "OVERLAY")
    divider:SetColorTexture(0, 0, 0, 0.7)
    divider:SetWidth(1)
    divider:SetPoint("TOPLEFT", 0, -3)
    divider:SetPoint("BOTTOMLEFT", 0, 4)
    local function showGroupTip(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:SetText((GroupFinder.settings.showGroups ~= false and "Showing" or "Hiding") .. " groups")
        GameTooltip:Show()
    end
    groupButton:SetScript("OnClick", function(self)
        local s = GroupFinder.settings
        s.showGroups = (s.showGroups == false)   -- toggle; a missing value counts as shown
        updateButtons()
        refreshList()
        showGroupTip(self)
    end)
    groupButton:SetScript("OnEnter", showGroupTip)
    groupButton:SetScript("OnLeave", function() GameTooltip:Hide() end)

    local prev = groupButton
    for _, role in ipairs(ROLES) do
        local b = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
        b:SetSize(24, 22)
        local icon = b:CreateTexture(nil, "OVERLAY")
        icon:SetSize(16, 16)
        icon:SetPoint("CENTER", b, "CENTER", 0, 0)
        setRoleIcon(icon, role)
        b:SetPoint("RIGHT", prev, "LEFT", -(prev == groupButton and 6 or 2), 0)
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

    -- Description filter: a red tab under the window, ~90% of its width.
    descTab = CreateFrame("Frame", nil, f, "BackdropTemplate")
    -- Rounded border; the tab tucks 6px behind the window so only its bottom corners show.
    descTab:SetHeight(33)
    descTab:SetPoint("TOP", f, "BOTTOM", 0, 6)
    descTab:SetFrameLevel(math.max(0, f:GetFrameLevel() - 1))
    descTab:SetBackdrop({
        bgFile = "Interface/Buttons/WHITE8x8",
        edgeFile = "Interface/Tooltips/UI-Tooltip-Border",
        edgeSize = 12,
        insets = { left = 3, right = 3, top = 3, bottom = 3 },
    })
    descTab:SetBackdropColor(0.15, 0.15, 0.15, 0.95)
    descTab:SetBackdropBorderColor(0.45, 0.45, 0.45)
    local function sizeDescTab() descTab:SetWidth(math.max(100, f:GetWidth() * 0.9)) end
    sizeDescTab()
    f:HookScript("OnSizeChanged", sizeDescTab)
    local descLevel = descTab:GetFrameLevel()

    descLabel = descTab:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    descLabel:SetPoint("LEFT", descTab, "LEFT", 14, -2)
    descLabel:SetText("Description")

    -- Red X on the right end: clears the filter.
    descClear = CreateFrame("Button", nil, f)
    descClear:SetSize(20, 20)
    descClear:SetPoint("RIGHT", descTab, "RIGHT", -12, -2)
    descClear:SetFrameLevel(descLevel + 2)
    local xText = descClear:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    xText:SetPoint("CENTER", 0, 1)
    xText:SetText("X")
    xText:SetTextColor(0.9, 0.1, 0.1)
    descClear:SetScript("OnEnter", function() xText:SetTextColor(1, 0.4, 0.4) end)
    descClear:SetScript("OnLeave", function() xText:SetTextColor(0.9, 0.1, 0.1) end)
    descClear:SetScript("OnClick", function()
        GroupFinder.settings.descFilter = ""
        descBox:SetText("")
        descBox:ClearFocus()
        refreshList()
    end)

    descBorder = CreateFrame("Frame", nil, f, "BackdropTemplate")
    descBorder:SetHeight(20)
    descBorder:SetPoint("LEFT", descLabel, "RIGHT", 10, 0)
    descBorder:SetPoint("RIGHT", descClear, "LEFT", -6, 0)
    descBorder:SetFrameLevel(descLevel + 1)
    descBorder:SetBackdrop({
        bgFile = "Interface/Buttons/WHITE8x8",
        edgeFile = "Interface/Buttons/WHITE8x8",
        edgeSize = 1,
    })
    descBorder:SetBackdropColor(0, 0, 0, 0.6)
    descBorder:SetBackdropBorderColor(0.4, 0.4, 0.4)

    descBox = CreateFrame("EditBox", nil, f)
    descBox:SetPoint("TOPLEFT", descBorder, "TOPLEFT", 4, -1)
    descBox:SetPoint("BOTTOMRIGHT", descBorder, "BOTTOMRIGHT", -4, 1)
    descBox:SetFrameLevel(descLevel + 2)
    descBox:SetAutoFocus(false)
    descBox:SetMaxLetters(60)
    descBox:SetFontObject(GameFontHighlight)
    descBox:SetScript("OnEditFocusGained", function() descBorder:SetBackdropBorderColor(1, 0.82, 0) end)
    descBox:SetScript("OnEditFocusLost", function() descBorder:SetBackdropBorderColor(0.4, 0.4, 0.4) end)
    descBox:SetScript("OnTextChanged", function(self, userInput)
        if not userInput then return end
        GroupFinder.settings.descFilter = self:GetText()
        refreshList()
    end)
    descBox:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    descBox:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)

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
    -- A popup with a "Select all" row and one checkbox per class. `key` is the settings table it
    -- edits (CLASSFILE = false when unchecked). Returns the window and a function that syncs the
    -- checkboxes and answers how many classes are checked.
    local function classPopup(frameName, heading, anchor, key)
        local win = CreateFrame("Frame", frameName, UIParent, "BackdropTemplate")
        win:SetSize(200, 44 + (#classes + 1) * ROW)
        win:SetPoint("TOPRIGHT", anchor, "BOTTOMRIGHT", 0, -4)
        win:SetFrameStrata("DIALOG")
        win:SetBackdrop({
            bgFile = "Interface/DialogFrame/UI-DialogBox-Background",
            edgeFile = "Interface/DialogFrame/UI-DialogBox-Border",
            edgeSize = 16,
            insets = { left = 4, right = 4, top = 4, bottom = 4 },
        })
        win:EnableMouse(true)
        win:Hide()
        tinsert(UISpecialFrames, frameName)  -- Esc closes it

        local title = win:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        title:SetPoint("TOP", 0, -12)
        title:SetText(heading)
        local close = CreateFrame("Button", nil, win, "UIPanelCloseButton")
        close:SetPoint("TOPRIGHT", 2, 2)

        local function addRow(index, label, r, g, b)
            local cb = CreateFrame("CheckButton", nil, win, "UICheckButtonTemplate")
            cb:SetSize(24, 24)
            cb:SetPoint("TOPLEFT", 14, -30 - (index - 1) * ROW)
            cb:SetHitRectInsets(0, -140, 0, 0)  -- the label is clickable too
            local text = cb:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
            text:SetPoint("LEFT", cb, "RIGHT", 2, 0)
            text:SetText(label)
            text:SetTextColor(r, g, b)
            return cb
        end

        local checks = {}
        local selectAll = addRow(1, "Select all", 1, 0.82, 0)
        for i, c in ipairs(classes) do
            local cb = addRow(i + 1, c.name, classRGB(c.file))
            cb:SetScript("OnClick", function(self)
                GroupFinder.settings[key][c.file] = self:GetChecked() and true or false
                updateClassUI()
                refreshList()
            end)
            checks[c.file] = cb
        end
        selectAll:SetScript("OnClick", function(self)
            local on = self:GetChecked() and true or false
            for _, c in ipairs(classes) do
                GroupFinder.settings[key][c.file] = on
            end
            updateClassUI()
            refreshList()
        end)

        local function sync()
            local set, count = GroupFinder.settings[key], 0
            for _, c in ipairs(classes) do
                local shown = set[c.file] ~= false
                checks[c.file]:SetChecked(shown)
                if shown then count = count + 1 end
            end
            selectAll:SetChecked(count == #classes)
            return count
        end
        return win, sync
    end

    local syncClasses, syncGroupClasses
    classWindow, syncClasses = classPopup("MultitoolClassFilter", "Show classes", classButton, "classes")
    groupWindow, syncGroupClasses = classPopup("MultitoolGroupFilter", "Group filters", groupArrow, "groupClasses")

    -- Under the classes in the group popup: how many of each role a group must have.
    local ROLE_LABEL = { TANK = "Tanks", HEALER = "Healers", DAMAGER = "DPS", TOTAL = "Players" }
    local LIMIT_ROWS = { "TANK", "HEALER", "DAMAGER", "TOTAL" }   -- TOTAL: the group's whole size
    local top = -30 - (#classes + 1) * ROW - 8
    groupWindow:SetHeight(groupWindow:GetHeight() + 24 + #LIMIT_ROWS * ROW)
    local function caption(text, x, y)
        local fs = groupWindow:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        fs:SetPoint("TOPLEFT", x, y)
        fs:SetText(text)
    end
    caption("Roles", 18, top)
    caption("Min", 100, top)
    caption("Max", 144, top)
    local roleBoxes = {}
    for i, role in ipairs(LIMIT_ROWS) do
        local y = top - 18 - (i - 1) * ROW
        local label = groupWindow:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        label:SetPoint("TOPLEFT", 18, y - 4)
        label:SetText(ROLE_LABEL[role])
        for bound, x in pairs({ min = 104, max = 148 }) do
            local box = CreateFrame("EditBox", nil, groupWindow, "InputBoxTemplate")
            box:SetSize(28, 20)
            box:SetPoint("TOPLEFT", x, y)
            box:SetAutoFocus(false)
            box:SetNumeric(true)
            box:SetMaxLetters(2)
            box:SetJustifyH("CENTER")
            box:SetScript("OnTextChanged", function(self, userInput)
                if not userInput then return end
                local limits = GroupFinder.settings.groupRoles
                local limit = limits[role] or {}
                limit[bound] = tonumber(self:GetText())   -- empty = no limit
                limits[role] = (limit.min or limit.max) and limit or nil
                updateClassUI()
                refreshList()
            end)
            box:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
            box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
            roleBoxes[#roleBoxes + 1] = { box = box, role = role, bound = bound }
        end
    end

    function updateClassUI()
        local count = syncClasses()
        if count == #classes then
            classButton:SetText("Classes")   -- no filter active
        else
            classButton:SetText(count .. (count == 1 and " Class" or " Classes"))
        end
        -- A star on the Groups button says its class filter is hiding some groups.
        local limits = GroupFinder.settings.groupRoles
        for _, r in ipairs(roleBoxes) do
            if not r.box:HasFocus() then
                local v = limits[r.role] and limits[r.role][r.bound]
                r.box:SetText(v and tostring(v) or "")
            end
        end
        local filtered = syncGroupClasses() < #classes or next(limits) ~= nil
        groupButton:SetText(filtered and "Groups*" or "Groups")
    end

    -- Only one of the two popups at a time: they overlap.
    classButton:SetScript("OnClick", function()
        groupWindow:Hide()
        classWindow:SetShown(not classWindow:IsShown())
    end)
    groupArrow:SetScript("OnClick", function()
        classWindow:Hide()
        groupWindow:SetShown(not groupWindow:IsShown())
    end)
    groupArrow:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:SetText("Group filters")
        local any = false
        for _, c in ipairs(classes) do
            if GroupFinder.settings.groupClasses[c.file] == false then
                if not any then GameTooltip:AddLine("Hiding groups with:", 1, 1, 1) end
                any = true
                GameTooltip:AddLine(c.name, classRGB(c.file))
            end
        end
        for _, role in ipairs(LIMIT_ROWS) do
            local limit = GroupFinder.settings.groupRoles[role]
            if limit then
                GameTooltip:AddLine(("%s: %s to %s"):format(ROLE_LABEL[role], limit.min or "any", limit.max or "any"), 1, 1, 1)
            end
        end
        GameTooltip:Show()
    end)
    groupArrow:SetScript("OnLeave", function() GameTooltip:Hide() end)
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
    if groupButton then groupButton:SetShown(show) end
    if groupArrow then groupArrow:SetShown(show) end
    if classWindow and not show then classWindow:Hide() end
    if groupWindow and not show then groupWindow:Hide() end
    if minTab then minTab:SetShown(show) end  -- its caption is a region of the tab
    if descTab then descTab:SetShown(show) end
    if descBox then descBox:SetShown(show) end
    if descClear then descClear:SetShown(show) end
    if descBorder then descBorder:SetShown(show) end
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
        local solo = info and not isGroupResult(row.resultID, info)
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

-- Description line: "<Playstyle> - <description>" on the last line of group entries.
local function playstyleName(info)
    local ps = info and info.playstyle
    if not ps or ps == 0 then return nil end
    if C_LFGList.GetPlaystyleString then
        local ok, s = pcall(C_LFGList.GetPlaystyleString, ps, info.activityID and C_LFGList.GetActivityInfoTable
            and C_LFGList.GetActivityInfoTable(info.activityID) or nil)
        if ok and type(s) == "string" and s ~= "" then return s end
    end
    return ({ "Standard", "Relaxed", "Competitive" })[ps]
end

-- Look at the row's visible text on its left side (the right side holds role icons/counts).
-- Returns: the FontString holding the playstyle (matched by name, else the lowest left-side
-- text when the listing has a playstyle), and the left offset of the row's text column.
local function findPlaystyleText(row, name, hasPlaystyle, mine)
    local rowLeft, rowWidth = row:GetLeft(), row:GetWidth()
    if not rowLeft or not rowWidth or rowWidth <= 0 then return nil, 8 end
    local exact, lowest, lowestBottom, minLeft
    local function scan(frame, depth)
        for _, r in ipairs({ frame:GetRegions() }) do
            if r ~= mine and r.GetObjectType and r:GetObjectType() == "FontString" and r:IsShown() then
                local t, l, b = r:GetText(), r:GetLeft(), r:GetBottom()
                -- Empty text counts too: Blizzard keeps an (empty) playstyle line on every row.
                if l and b and (l - rowLeft) < rowWidth * 0.6 then
                    if name and not exact and t and t ~= "" and t:find(name, 1, true) then exact = r end
                    if not lowestBottom or b < lowestBottom then lowest, lowestBottom = r, b end
                    if not minLeft or l < minLeft then minLeft = l end
                end
            end
        end
        if depth < 2 then
            for _, c in ipairs({ frame:GetChildren() }) do
                if c:IsShown() then scan(c, depth + 1) end
            end
        end
    end
    scan(row, 0)
    local x = minLeft and math.max(0, minLeft - rowLeft) or 8
    if exact then return exact, x end
    return lowest, x   -- the row's last line, whatever it is
end

local function updateDescription(row)
    local comment, info
    if active and row.resultID then
        info = C_LFGList.GetSearchResultInfo(row.resultID)
        comment = info and info.comment
        if comment == "" then comment = nil end
    end
    local label = row.MultitoolDescription
    if comment then
        if not label then
            label = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            label:SetJustifyH("LEFT")
            label:SetWordWrap(false)
            row.MultitoolDescription = label
        end
        local hasPlaystyle = info and info.playstyle and info.playstyle ~= 0
        local anchor, x = findPlaystyleText(row, playstyleName(info), hasPlaystyle, label)
        label:ClearAllPoints()
        local prefix = ""
        if anchor then
            -- Same baseline as the last line, starting just after its rendered text
            -- (the FontString itself may be wider than its text).
            local w = anchor:GetStringWidth() or 0
            if w >= 1 then prefix = "- " end   -- only a dash after a playstyle
            -- Same font as that line, and centered on it, so size and height match.
            local font, size, flags = anchor:GetFont()
            if font then label:SetFont(font, size, flags) end
            label:SetPoint("LEFT", anchor, "LEFT", w >= 1 and (w + 4) or 0, 0)
        else
            label:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", x, 4)
        end
        -- Stop well short of the role icons on the right.
        label:SetPoint("RIGHT", row, "RIGHT", -90, 0)
        label:SetText(prefix .. comment)
        label:Show()
    elseif label then
        label:Hide()
    end
end

-- Heading rows (a CategoryLabel and no result) read "Groups (N)" / "Players (N)" with the number
-- left after filtering. Which heading it is comes from the word itself; any count already in the
-- text (ours from a moment ago, or Blizzard's) is replaced.
local function updateHeading(row)
    local label = row.CategoryLabel
    local counts = GroupFinder.counts
    if not (active and label and counts and not row.resultID) then return end
    local text = label:GetText()
    if type(text) ~= "string" then return end
    local base = text:gsub("%s*%(%d+%)%s*$", "")
    local word = base:lower():match("^%s*(%a+)%s*$")
    local n = (word == "groups" or word == "group") and counts.groups
        or (word == "players" or word == "player") and counts.players
    if not n then return end
    local want = ("%s (%d)"):format(base, n)
    if text ~= want then label:SetText(want) end
end

function updateAllRows()
    local f = _G.LFGBrowseFrame
    if f and f.ScrollBox and f.ScrollBox.ForEachFrame then
        f.ScrollBox:ForEachFrame(updateHeading)
    end
    f = _G.LFGBrowseFrame
    if f and f.ScrollBox and f.ScrollBox.ForEachFrame then
        f.ScrollBox:ForEachFrame(updateDescription)
    end
    f = _G.LFGBrowseFrame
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

-- /mtgf menurows: how an OPEN dropdown menu is laid out, to see whether its real row frames can be
-- reordered / decorated from outside (no changes to the menu's descriptions, which taints the dropdown).
-- Type it, open the activity dropdown and rest the mouse on a row; 5 seconds later the frames are dumped.
do
    local orig = SlashCmdList["MTGF"]
    SlashCmdList["MTGF"] = function(input)
        if (input or ""):lower() ~= "menurows" then return orig(input) end
        Multitool.Print("menurows: open the activity dropdown and rest the mouse on a row (5 seconds)")
        C_Timer.After(5, function()
            local o = {}
            local ok, err = pcall(function()
                local focus = GetMouseFoci and GetMouseFoci()[1] or GetMouseFocus and GetMouseFocus()
                if not focus then o[#o + 1] = "nothing under the mouse" return end
                local function pts(fr)
                    local t = {}
                    for i = 1, fr:GetNumPoints() do
                        local p, rel, rp, x, y = fr:GetPoint(i)
                        t[#t + 1] = ("%s>%s:%s(%.0f,%.0f)"):format(p, rel and (rel:GetName() or rel:GetObjectType()) or "nil", rp, x or 0, y or 0)
                    end
                    return table.concat(t, " ")
                end
                local function describeFrame(fr, label)
                    o[#o + 1] = ("%s: name=%s type=%s size=%.0fx%.0f level=%d strata=%s shown=%s  points: %s"):format(label,
                        tostring(fr:GetName()), fr:GetObjectType(), fr:GetWidth(), fr:GetHeight(), fr:GetFrameLevel(), fr:GetFrameStrata(),
                        tostring(fr:IsShown()), pts(fr))
                    local ks = {}
                    for k, v in pairs(fr) do
                        if type(k) == "string" and type(v) ~= "function" then
                            ks[#ks + 1] = k .. "=" .. (type(v) == "table" and (v.GetObjectType and ("<" .. v:GetObjectType() .. ">") or "{table}") or tostring(v))
                        end
                    end
                    table.sort(ks)
                    o[#o + 1] = "   fields: " .. table.concat(ks, ", ")
                end
                local fr, depth = focus, 0
                while fr and depth < 5 do
                    describeFrame(fr, "level " .. depth .. (depth == 0 and " (under mouse)" or ""))
                    fr = fr:GetParent()
                    depth = depth + 1
                end
                -- the siblings of the frame under the mouse: the other rows
                local parent = focus:GetParent()
                if parent then
                    local n = 0
                    for i, c in ipairs({ parent:GetChildren() }) do
                        n = n + 1
                        if n <= 14 then
                            local desc = c.GetElementDescription and c:GetElementDescription()
                            local text = desc and desc.text
                            local fs = c.fontString and c.fontString.GetText and c.fontString:GetText()
                            o[#o + 1] = ("  sibling %d: %s size=%.0fx%.0f shown=%s top=%s desc.text=%s fontString=%s data=%s points: %s"):format(i,
                                c:GetObjectType(), c:GetWidth(), c:GetHeight(), tostring(c:IsShown()), tostring(c:GetTop() and math.floor(c:GetTop())),
                                tostring(text), tostring(fs), tostring(desc and desc.data), pts(c))
                        end
                    end
                    o[#o + 1] = "siblings in all: " .. n
                end
                local desc = focus.GetElementDescription and focus:GetElementDescription()
                o[#o + 1] = "row under mouse has GetElementDescription: " .. tostring(desc ~= nil)
            end)
            if not ok then o[#o + 1] = "error: " .. tostring(err) end
            Multitool.ShowCopy(table.concat(o, "\n"))
        end)
    end
end

-- /mtgf menu: the next dropdown menu that opens is described in the copy window (owner, tag and
-- the first entries), so the activity menu's structure can be seen.
do
    local armed, hookedMenu = false, false
    local function describe(owner, desc)
        local o = {}
        o[#o + 1] = "owner: " .. tostring(owner and owner.GetName and owner:GetName())
        local p, chain = owner, {}
        for _ = 1, 4 do
            p = p and p.GetParent and p:GetParent()
            if not p then break end
            chain[#chain + 1] = tostring(p.GetName and p:GetName())
        end
        o[#o + 1] = "parents: " .. table.concat(chain, " < ")
        o[#o + 1] = "tag: " .. tostring(desc and desc.tag)
        local keys = {}
        for k, v in pairs(desc or {}) do keys[#keys + 1] = tostring(k) .. "<" .. type(v) .. ">" end
        table.sort(keys)
        o[#o + 1] = "desc keys: " .. table.concat(keys, ", ")
        local n = 0
        local ok, err = pcall(function()
            for i, e in desc:EnumerateElementDescriptions() do
                n = n + 1
                if n <= 10 then
                    local d = {}
                    for k, v in pairs(e) do
                        if type(v) == "string" or type(v) == "number" or type(v) == "boolean" then
                            d[#d + 1] = tostring(k) .. "=" .. tostring(v)
                        end
                    end
                    table.sort(d)
                    o[#o + 1] = ("  [%s] %s"):format(tostring(i), table.concat(d, " "))
                    if n <= 2 then
                        local fk = {}
                        for k, v in pairs(e) do
                            if type(v) ~= "string" and type(v) ~= "number" and type(v) ~= "boolean" then
                                fk[#fk + 1] = tostring(k) .. "<" .. type(v) .. ">"
                            end
                        end
                        table.sort(fk)
                        o[#o + 1] = "     other fields: " .. table.concat(fk, ", ")
                    end
                end
            end
        end)
        local dk = {}
        for k, v in pairs(owner or {}) do
            local key = tostring(k)
            if key:lower():find("menu") or key:lower():find("select") or key:lower():find("gener") then
                dk[#dk + 1] = key .. "<" .. type(v) .. ">"
            end
        end
        table.sort(dk)
        o[#o + 1] = "owner menu fields: " .. table.concat(dk, ", ")
        o[#o + 1] = "entries: " .. n .. (ok and "" or (" (error: " .. tostring(err) .. ")"))
        showCopy(table.concat(o, "\n"))
    end
    local orig = SlashCmdList["MTGF"]
    SlashCmdList["MTGF"] = function(input)
        if (input or ""):lower() ~= "menu" then return orig(input) end
        armed = true
        if not hookedMenu and Menu and Menu.GetManager then
            hookedMenu = true
            hooksecurefunc(Menu.GetManager(), "OpenMenu", function(_, owner, desc)
                if not armed then return end
                armed = false
                C_Timer.After(0, function() describe(owner, desc) end)
            end)
        end
        Multitool.Print("open the activity dropdown now; its structure will be shown")
    end
end

-- Favorite activities: starred activities are listed first in the activity dropdown, under a "Favorites"
-- title, and each activity row gets a star at its right edge to turn the favorite on and off.
-- Nothing here touches the game's menu DATA. Changing a row's description (AddInitializer) or the menu's
-- element list (Menu.ModifyMenu / Insert) writes our values into tables Blizzard's own code later reads,
-- which taints the dropdown (ActivityDropdown.text) and makes the group finder's Search() fail after
-- you change the category or join a group. Instead, once the menu has opened and been laid out, we only
-- work on its frames: the real row buttons of starred activities are re-anchored to the top (clicking
-- them is still Blizzard's own, secure handler) and the stars are our own little frames on top of rows.
do
    local HEAD_H = 26
    local FOOT_H = 10   -- the rule under the last favorite
    local stars = setmetatable({}, { __mode = "k" })    -- row frame -> its star
    local state = setmetatable({}, { __mode = "k" })    -- menu frame -> { rows = ordered rows, header, baseHeight }

    local function hasAtlas(name)
        return C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(name) ~= nil
    end
    local function pickAtlas(list)
        for _, name in ipairs(list) do if hasAtlas(name) then return name end end
    end
    local STAR_ON = { "auctionhouse-icon-favorite", "PetJournal-FavoritesIcon", "poi-workorders" }
    local STAR_OFF = { "auctionhouse-icon-favorite-off" }

    local function paintStar(star, on)
        local onAtlas, offAtlas = pickAtlas(STAR_ON), pickAtlas(STAR_OFF)
        star.icon:SetShown(onAtlas ~= nil)
        star.fallback:SetShown(onAtlas == nil)
        if onAtlas then
            star.icon:SetAtlas((on or not offAtlas) and onAtlas or offAtlas)
            star.icon:SetDesaturated(not on and not offAtlas)
            star.icon:SetAlpha(on and 1 or (offAtlas and 0.8 or 0.35))
        else
            star.fallback:SetText(on and "|cffffd100*|r" or "|cff777777*|r")
        end
    end

    local function enabled()
        return active and GroupFinder.settings.favoritesOn ~= false
    end

    local function descOf(row)
        return row.GetElementDescription and row:GetElementDescription() or nil
    end

    -- an activity row is a checkbox whose text is indented; the group header ("Dungeons") is not
    local function rowID(d)
        if type(d) == "table" and d.isCheckbox and type(d.text) == "string" and d.text:find("^%s") then
            return d.data
        end
    end

    local layout   -- defined below; re-orders the open menu

    -- Menu rows are pooled and reused, so a star never trusts what it was last given: it asks its row
    -- which activity it is showing now every time.
    local function refreshStar(star)
        local row = star:GetParent()
        local id = enabled() and rowID(descOf(row)) or nil
        star.id = id
        if not id then
            star.shown = nil
            star:Hide()
            return
        end
        local on = GroupFinder.settings.favorites[id] and true or false
        if star.shown ~= id or star.painted ~= on then
            star.shown, star.painted = id, on
            paintStar(star, on)
        end
        star:Show()
    end

    local function attachStar(row)
        local star = stars[row]
        if not star then
            star = CreateFrame("Button", nil, row)
            star:SetSize(16, 16)
            -- the row keeps its hover highlight while the pointer is over the star
            if star.SetPropagateMouseMotion then star:SetPropagateMouseMotion(true) end
            star:SetPoint("RIGHT", -6, 0)
            star.icon = star:CreateTexture(nil, "OVERLAY")
            star.icon:SetAllPoints()
            star.fallback = star:CreateFontString(nil, "OVERLAY", "GameFontNormal")
            star.fallback:SetAllPoints()
            star:SetScript("OnClick", function(self)
                refreshStar(self)
                if not self.id then return end
                local favs = GroupFinder.settings.favorites
                favs[self.id] = (not favs[self.id]) or nil
                refreshStar(self)
                -- move the row up or back down right away (frames only: nothing of Blizzard's is called)
                pcall(layout, self:GetParent():GetParent())
            end)
            star:SetScript("OnEnter", function(self)
                refreshStar(self)
                if not self.id then return end
                GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                GameTooltip:SetText(GroupFinder.settings.favorites[self.id] and "Remove from favorites"
                    or "Add to favorites")
                GameTooltip:Show()
            end)
            star:SetScript("OnLeave", GameTooltip_Hide)
            star:SetScript("OnUpdate", refreshStar)   -- cheap: repaints only when the row changed
            stars[row] = star
        end
        refreshStar(star)
    end

    -- The menu's rows in the order the game laid them out. Only valid while the game's own layout is in
    -- place (a fresh open, or right after it has re-laid the menu out), never after we have moved rows.
    local function menuRows(menu, st)
        local rows = {}
        for _, c in ipairs({ menu:GetChildren() }) do
            if c:IsShown() and descOf(c) then rows[#rows + 1] = c end
        end
        table.sort(rows, function(a, b) return (a:GetTop() or -1) > (b:GetTop() or -1) end)
        st.rows = rows
        -- the height the game gave the menu: if it is still the one we set, the game never reset it
        if menu:GetHeight() ~= st.setHeight then st.baseHeight = menu:GetHeight() end
        return rows
    end

    local hookedHide = setmetatable({}, { __mode = "k" })

    -- Selecting a checkbox makes the game lay the menu out again, which undoes our anchors. While the
    -- Favorites title is up it checks (every frame, only while the menu is open) that the rows are still
    -- where we put them, and redoes the arrangement if not.
    local function intact(st)
        for _, e in ipairs(st.expect or {}) do
            local ok, _, rel = pcall(e.row.GetPoint, e.row, 1)
            if not ok or rel ~= e.rel or not e.row:IsShown() then return false end
        end
        return true
    end

    local function makeHeader(menu)
        local h = CreateFrame("Frame", nil, menu)
        h:SetHeight(HEAD_H)
        h.label = h:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        h.label:SetPoint("LEFT", 2, 3)
        h.label:SetText("Favorites")
        h.line = h:CreateTexture(nil, "ARTWORK")
        h.line:SetColorTexture(0.5, 0.5, 0.5, 0.5)
        h.line:SetPoint("BOTTOMLEFT", 0, 3)
        h.line:SetPoint("BOTTOMRIGHT", 0, 3)
        h.line:SetHeight(1)
        -- the rule that closes the section, under the last favorite (child of the title, so it shows and
        -- hides with it; its place in the row chain is set in layout)
        h.footer = CreateFrame("Frame", nil, h)
        h.footer:SetHeight(FOOT_H)
        h.footer.line = h.footer:CreateTexture(nil, "ARTWORK")
        h.footer.line:SetColorTexture(0.5, 0.5, 0.5, 0.5)
        h.footer.line:SetPoint("LEFT", 0, 0)
        h.footer.line:SetPoint("RIGHT", 0, 0)
        h.footer.line:SetHeight(1)
        h:SetScript("OnUpdate", function(self)
            local st = state[menu]
            if st and st.moved and not intact(st) then
                st.rows = nil   -- the game laid the rows out again: read them fresh
                pcall(layout, menu)
            end
        end)
        return h
    end

    function layout(menu)
        if not (menu and menu:IsShown()) then return end
        local st = state[menu]
        if not st then st = {} state[menu] = st end
        -- this menu frame is reused for other dropdowns (the category menu): the title must not follow it
        if not hookedHide[menu] then
            hookedHide[menu] = true
            menu:HookScript("OnHide", function()
                local s2 = state[menu]
                if s2 and s2.header then s2.header:Hide() end
                state[menu] = nil
            end)
        end
        local rows = st.rows or menuRows(menu, st)
        if #rows == 0 then return end
        local favs = GroupFinder.settings.favorites
        local fav, rest = {}, {}
        for _, row in ipairs(rows) do
            local id = rowID(descOf(row))
            if id then attachStar(row) end
            if id and enabled() and favs[id] then fav[#fav + 1] = row else rest[#rest + 1] = row end
        end
        if #fav == 0 and not st.moved then return end   -- nothing to change, leave the game's layout alone
        st.moved = true
        st.expect = {}
        local function put(row, rel, x, y)
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", rel, rel == menu and "TOPLEFT" or "BOTTOMLEFT", x, y)
            st.expect[#st.expect + 1] = { row = row, rel = rel }
        end
        -- The group's own checkbox row ("Dungeons") stays first: it is the parent of the activities, so
        -- the Favorites section sits under it and checking a favorite updates the row above it.
        local lead
        if #fav > 0 and rest[1] and not rowID(descOf(rest[1])) then lead = table.remove(rest, 1) end
        local prev
        if lead then
            put(lead, menu, 8, -8)
            prev = lead
        end
        if #fav > 0 then
            local header = st.header or makeHeader(menu)
            st.header = header
            header:SetWidth(rows[1]:GetWidth())
            header:ClearAllPoints()
            if prev then header:SetPoint("TOPLEFT", prev, "BOTTOMLEFT", 0, 0)
            else header:SetPoint("TOPLEFT", menu, "TOPLEFT", 8, -8) end
            st.expect[#st.expect + 1] = { row = header, rel = prev or menu }
            -- same font as the rows' own text, so the title is no smaller than what it sits above
            local sample = (lead or rows[1]).fontString
            if sample and sample.GetFont then
                local font, size, flags = sample:GetFont()
                if font and size then header.label:SetFont(font, size, flags) end
            end
            header:Show()
            prev = header
            for _, row in ipairs(fav) do
                put(row, prev, 0, 0)
                prev = row
            end
            local footer = header.footer
            footer:SetWidth(rows[1]:GetWidth())
            footer:ClearAllPoints()
            footer:SetPoint("TOPLEFT", prev, "BOTTOMLEFT", 0, 0)
            st.expect[#st.expect + 1] = { row = footer, rel = prev }
            prev = footer
        elseif st.header then
            st.header:Hide()
        end
        for _, row in ipairs(rest) do
            if prev then put(row, prev, 0, 0) else put(row, menu, 8, -8) end
            prev = row
        end
        -- the rows are in the same menu, just reordered; the Favorites title and its closing rule add their heights
        st.setHeight = st.baseHeight + (#fav > 0 and (HEAD_H + FOOT_H) or 0)
        menu:SetHeight(st.setHeight)
        if #fav == 0 then st.moved = false end   -- back to the game's own layout: nothing left to guard
    end

    -- The open menu is a frame with no parent, anchored under the dropdown that opened it.
    local function findMenu(owner)
        local fr = EnumerateFrames()
        while fr do
            if fr.isMenuProxy and fr:IsShown() then
                local ok, _, rel = pcall(fr.GetPoint, fr, 1)
                if ok and rel == owner then return fr end
            end
            fr = EnumerateFrames(fr)
        end
    end

    local function onOpen(_, owner)
        -- next frame, once the game has laid the menu out
        C_Timer.After(0, function()
            local menu = findMenu(owner)
            if not menu then return end
            local st = state[menu]
            if st and st.header then st.header:Hide() end   -- never carry our title into another dropdown's menu
            state[menu] = nil   -- a new open: start from the game's fresh layout
            if enabled() and owner == _G.LFGBrowseFrameActivityDropdown then pcall(layout, menu) end
        end)
    end

    local registered
    local function install()
        if registered then return true end
        if not (Menu and Menu.GetManager) then return false end
        registered = true
        hooksecurefunc(Menu.GetManager(), "OpenMenu", onOpen)
        return true
    end
    GroupFinder.InstallFavorites = install
end

-- /mtgf provider: what the result list's scroll box is really fed (element shapes, heading rows), so the
-- filter can edit the list's data provider instead of writing LFGBrowseFrame.results. Run it with
-- results showing, ideally with both groups and individual players in the list.
do
    local orig = SlashCmdList["MTGF"]
    SlashCmdList["MTGF"] = function(input)
        if (input or ""):lower() ~= "provider" then return orig(input) end
        local o = {}
        local ok, err = pcall(function()
            local f = _G.LFGBrowseFrame
            if not f then o[#o + 1] = "LFGBrowseFrame is nil" return end
            local sb = f.ScrollBox
            o[#o + 1] = "ScrollBox: " .. tostring(sb)
            local dp = sb and sb.GetDataProvider and sb:GetDataProvider()
            local okSize, size = pcall(function() return dp and dp.GetSize and dp:GetSize(false) end)
            o[#o + 1] = "DataProvider: " .. tostring(dp) .. "  size=" .. tostring(okSize and size or "?")
            -- A tree data provider: nodes carry the element data and may have child nodes (headings).
            local n = 0
            local function walk(node, depth)
                local kids = node.GetNodes and node:GetNodes()
                for _, child in ipairs(kids or {}) do
                    n = n + 1
                    if n <= 40 then
                        local data = child.GetData and child:GetData()
                        o[#o + 1] = ("%s[%d] %s"):format(("  "):rep(depth), n, dumpVal(data, 0))
                    end
                    walk(child, depth + 1)
                end
            end
            local root = dp and (dp.GetRootNode and dp:GetRootNode() or dp.node)
            if root then
                o[#o + 1] = "root node: " .. tostring(root)
                walk(root, 0)
            elseif dp and dp.Enumerate then
                for i, node in dp:Enumerate(nil, nil, false) do
                    n = n + 1
                    if n <= 40 then
                        local data = type(node) == "table" and node.GetData and node:GetData() or node
                        o[#o + 1] = ("[%s] %s"):format(tostring(i), dumpVal(data, 0))
                    end
                end
            end
            if n > 40 then o[#o + 1] = ("... %d elements in all"):format(n) end
            o[#o + 1] = ("-- frame.results #=%s totalResults=%s"):format(tostring(f.results and #f.results), tostring(f.totalResults))
            for i = 1, math.min(5, f.results and #f.results or 0) do
                o[#o + 1] = ("frame.results[%d] = %s"):format(i, dumpVal(f.results[i], 0))
            end
            -- The frame's own methods and data fields, to see what rebuilds the list.
            local fns, data = {}, {}
            for k, v in pairs(f) do
                if type(k) == "string" then
                    if type(v) == "function" then fns[#fns + 1] = k
                    elseif type(v) ~= "table" or not v.GetObjectType then data[#data + 1] = k .. "=" .. (type(v) == "table" and "{table}" or tostring(v)) end
                end
            end
            table.sort(fns) table.sort(data)
            o[#o + 1] = "-- frame methods: " .. table.concat(fns, ", ")
            o[#o + 1] = "-- frame data: " .. table.concat(data, ", ")
        end)
        if not ok then o[#o + 1] = "error: " .. tostring(err) end
        Multitool.ShowCopy(table.concat(o, "\n"))
    end
end

-- /mtgf taint: which fields of the group finder's frames did an addon write (the "Search() blocked"
-- error means secure code read something tainted). issecurevariable answers per field, and names the
-- addon that tainted it. Run it after listing or joining, when the error has shown up.
do
    local orig = SlashCmdList["MTGF"]
    SlashCmdList["MTGF"] = function(input)
        if (input or ""):lower() ~= "taint" then return orig(input) end
        local o = {}
        local function scan(label, t)
            if type(t) ~= "table" then return end
            for k in pairs(t) do
                if type(k) == "string" or type(k) == "number" then
                    local secure, who = issecurevariable(t, k)
                    if not secure then o[#o + 1] = ("%s.%s  tainted by %s"):format(label, tostring(k), tostring(who)) end
                end
            end
        end
        -- every LFG* global table (frames, mixins, dropdowns), not just the browse frame
        local names = {}
        for k, v in pairs(_G) do
            if type(k) == "string" and k:find("^LFG") and type(v) == "table" then names[#names + 1] = k end
        end
        table.sort(names)
        for _, n in ipairs(names) do
            local f = _G[n]
            scan(n, f)
            if type(f) == "table" and f.ScrollBox then scan(n .. ".ScrollBox", f.ScrollBox) end
        end
        for k, v in pairs(_G) do
            if type(k) == "string" and (k:find("^LFG") or k:find("^LFGBrowse")) then
                local secure, who = issecurevariable(_G, k)
                if not secure then o[#o + 1] = ("_G.%s  tainted by %s"):format(k, tostring(who)) end
            end
        end
        if #o == 0 then o[1] = "nothing tainted found on the group finder frames" end
        Multitool.ShowCopy(table.concat(o, "\n"))
    end
end

local loader = CreateFrame("Frame")
loader:RegisterEvent("ADDON_LOADED")
loader:SetScript("OnEvent", function()
    if active and not hooked then trySetup() end
    if active and GroupFinder.InstallFavorites then GroupFinder.InstallFavorites() end
end)

function GroupFinder:OnEnable()
    active = true
    if GroupFinder.InstallFavorites then GroupFinder.InstallFavorites() end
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

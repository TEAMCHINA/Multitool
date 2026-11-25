-- MacroIcons: adds a search box and hover tooltips to the macro icon picker. Icon info comes
-- from MacroIconData.lua (tools/gen-macro-icons.js), keyed by fileID; the client only knows IDs.
-- Ported from Joe Drago's Multitool (MacroIcons.lua), adapted to this module system.
local _, ns = ...
local Multitool = ns.Multitool

local MacroIcons = Multitool:RegisterModule("MacroIcons", {
    desc = "Search box and hover tooltips for the macro icon picker (/mticons dump = dev).",
})

local QUESTION_MARK_ICON = 134400

local active = false     -- module enabled
local search             -- the search box, once the picker is hooked
local hooked = false

local info, haystack -- fileID -> data line, fileID -> lowercased search text

-- "Spell_Fire_FireBolt02" -> "spell fire fire bolt 02", so CamelCase parts count as word starts.
local function splitWords(file)
    return (file:gsub("(%l)(%u)", "%1 %2"):gsub("(%a)(%d)", "%1 %2"):gsub("_", " "))
end

-- Search text fields, tab separated: file, split file, info lines, kind. Starts with a tab
-- so every field is preceded by one.
local function buildIndex()
    if info then
        return
    end
    info, haystack = {}, {}
    for line in (ns.macroIconData or ""):gmatch("[^\n]+") do
        local id, kind, file, rest = line:match("^(%d+)\t([^\t]*)\t([^\t]*)(.*)$")
        if id then
            id = tonumber(id)
            info[id] = line
            haystack[id] = ("\t" .. file .. "\t" .. splitWords(file) .. rest .. "\t" .. kind):lower()
        end
    end
    ns.macroIconData = nil
end

local function escape(s)
    return (s:gsub("%W", "%%%0"))
end

local function parseQuery(text)
    local q = { words = {}, prefix = {}, whole = {} }
    for word in text:lower():gmatch("%S+") do
        local pattern = escape(word)
        table.insert(q.words, word)
        table.insert(q.prefix, (word:find("^%w") and "%f[%w]" or "") .. pattern)
        table.insert(q.whole, (word:find("^%w") and "%f[%w]" or "") .. pattern .. (word:find("%w$") and "%f[^%w]" or ""))
    end
    if #q.words == 0 then
        return nil
    end
    local phrase = escape(table.concat(q.words, " "))
    q.phrase = #q.words > 1 and "%f[%w]" .. phrase
    q.nameStart = "\t%a+: " .. phrase
    return q
end

local function inField(field, patterns)
    for _, pattern in ipairs(patterns) do
        if not field:find(pattern) then
            return false
        end
    end
    return true
end

-- Every query word must start a word somewhere in the icon's info, in any order (with
-- `loose`, it may appear anywhere). Points per word: 3 in the file name, 2 elsewhere, +1 as
-- a whole word. Bonuses: all words in one field +4, the words in order as a phrase +6, the
-- query starting a spell or item name +2.
local function scoreIcon(icon, q, loose)
    local hay = haystack[icon]
    if not hay then
        return nil
    end
    local nameEnd = select(2, hay:find("^\t[^\t]*\t[^\t]*")) or 0
    local score = 0
    for i, word in ipairs(q.words) do
        local at = hay:find(q.prefix[i])
        if at then
            score = score + (at <= nameEnd and 3 or 2)
        elseif loose and hay:find(word, 1, true) then
            score = score + 1
        else
            return nil
        end
        if hay:find(q.whole[i]) then
            score = score + 1
        end
    end
    if #q.words > 1 then
        for field in hay:gmatch("[^\t]+") do
            if inField(field, q.prefix) then
                score = score + 4
                break
            end
        end
    end
    if q.phrase and hay:find(q.phrase) then
        score = score + 6
    end
    if hay:find(q.nameStart) then
        score = score + 2
    end
    return score
end

local function showTooltip(button)
    if not active then
        return
    end
    local icon = button:GetSelection()
    if type(icon) ~= "number" then
        return
    end
    buildIndex()
    GameTooltip:SetOwner(button, "ANCHOR_RIGHT")
    local line = info[icon]
    if line then
        local fields = { strsplit("\t", line) }
        GameTooltip:AddDoubleLine(fields[3], fields[2] .. " icon", 1, 1, 1, 0.5, 0.5, 0.5)
        for i = 4, #fields do
            if fields[i]:find("^%+") then
                GameTooltip:AddLine(fields[i], 0.5, 0.5, 0.5)
            else
                GameTooltip:AddLine(fields[i], 1, 0.82, 0, true)
            end
        end
    else
        GameTooltip:AddLine("Unknown icon", 1, 1, 1)
    end
    GameTooltip:AddLine("File ID " .. icon, 0.5, 0.5, 0.5)
    GameTooltip:Show()
end

local function hookPopup()
    local popup = MacroPopupFrame
    if hooked or not (popup and popup.IconSelector and popup.GetIconByIndex) then
        return
    end
    hooked = true
    local selector = popup.IconSelector
    local border = popup.BorderBox

    -- Mixin methods are copied onto the frame, so these replace them for this frame only.
    -- Every list lookup Blizzard makes goes through these three.
    local baseGet, baseNum, baseIndexOf = popup.GetIconByIndex, popup.GetNumIcons, popup.GetIndexOfIcon
    local entries        -- unfiltered indices, one per distinct icon
    local entryIcons     -- unfiltered index -> icon
    local filtered       -- visible position -> unfiltered index
    local positions      -- icon -> visible position

    function popup:GetIconByIndex(index)
        if filtered then
            index = filtered[index]
            if not index then
                return nil
            end
        end
        return baseGet(self, index)
    end

    function popup:GetNumIcons()
        return filtered and #filtered or baseNum(self)
    end

    function popup:GetIndexOfIcon(icon)
        if filtered then
            return positions[icon]
        end
        return baseIndexOf(self, icon)
    end

    search = CreateFrame("EditBox", nil, border, "SearchBoxTemplate")
    search:SetHeight(20)
    search:SetPoint("LEFT", border.IconSelectionText, "RIGHT", 14, 0)
    search:SetPoint("RIGHT", border.IconTypeDropdown, "LEFT", -14, 0)
    search.Instructions:SetText("Search icons")
    search:SetShown(active)

    -- Sort keys pack score and original order into one number: best score first,
    -- Blizzard's order within a score.
    local function matchKeys(q, loose)
        local keys = {}
        for _, index in ipairs(entries) do
            local score = scoreIcon(entryIcons[index], q, loose)
            if score then
                table.insert(keys, (1000 - score) * 1000000 + index)
            end
        end
        table.sort(keys)
        return keys
    end

    local function applyFilter()
        local q = active and parseQuery(search:GetText()) or nil
        if not q then
            filtered, positions = nil, nil
        else
            buildIndex()
            if not entries then
                entries, entryIcons = {}, {}
                local seen = {}
                for i = 1, baseNum(popup) do
                    local icon = baseGet(popup, i)
                    if type(icon) == "number" and icon ~= QUESTION_MARK_ICON and not seen[icon] then
                        seen[icon] = true
                        table.insert(entries, i)
                        entryIcons[i] = icon
                    end
                end
            end

            -- Only look inside words ("fury" -> Thunderfury) when nothing starts with them.
            local keys = matchKeys(q, false)
            if #keys == 0 then
                keys = matchKeys(q, true)
            end

            filtered, positions = {}, {}
            for pos, key in ipairs(keys) do
                local index = key % 1000000
                filtered[pos] = index
                positions[entryIcons[index]] = pos
            end
        end

        selector:UpdateSelections()
        popup:ReevaluateSelectedIcon()
    end
    MacroIcons.applyFilter = applyFilter

    search:HookScript("OnTextChanged", applyFilter)

    -- Tab moves between the macro name and the search box.
    search:SetScript("OnTabPressed", function()
        border.IconSelectorEditBox:SetFocus()
    end)
    border.IconSelectorEditBox:HookScript("OnTabPressed", function()
        if active then
            search:SetFocus()
        end
    end)

    -- The All/Spell/Item dropdown changes what's underneath the filter.
    hooksecurefunc(popup, "SetIconFilterInternal", function()
        entries = nil
        if filtered then
            applyFilter()
        end
    end)

    -- Dragging a spell or item onto the picker swaps the grid for a drop target.
    hooksecurefunc(popup, "UpdateStateFromCursorType", function(self)
        search:SetShown(active and self.BorderBox.IconTypeDropdown:IsShown())
    end)

    -- Start each visit unfiltered; the spellbook icons at the front can change in between.
    popup:HookScript("OnHide", function()
        entries = nil
        search:SetText("")
        search:ClearFocus()
    end)

    local setup = selector:GetSetupCallback()
    selector:SetSetupCallback(function(button, selectionIndex, icon)
        setup(button, selectionIndex, icon)
        if not button.multitoolTooltip then
            button.multitoolTooltip = true
            button:HookScript("OnEnter", showTooltip)
            button:HookScript("OnLeave", GameTooltip_Hide)
        end
    end)
end

local isAddOnLoaded = (C_AddOns and C_AddOns.IsAddOnLoaded) or IsAddOnLoaded

function MacroIcons:OnInit()
    -- The macro UI is load-on-demand.
    if isAddOnLoaded("Blizzard_MacroUI") then
        hookPopup()
    else
        local loader = CreateFrame("Frame")
        loader:RegisterEvent("ADDON_LOADED")
        loader:SetScript("OnEvent", function(self, _, name)
            if name == "Blizzard_MacroUI" then
                self:UnregisterAllEvents()
                hookPopup()
            end
        end)
    end
end

function MacroIcons:OnEnable()
    active = true
    if search and MacroPopupFrame and MacroPopupFrame:IsShown() then
        search:SetShown(MacroPopupFrame.BorderBox.IconTypeDropdown:IsShown())
    end
end

function MacroIcons:OnDisable()
    active = false
    if search then
        search:SetText("") -- clears any filter; OnTextChanged restores the full grid
        search:ClearFocus()
        search:Hide()
    end
end

-- Snapshots the client's macro icon lists into SavedVariables, for regenerating
-- MacroIconData.lua after a patch (see tools/gen-macro-icons.js).
local function dumpIcons()
    local lists = {
        looseSpell = GetLooseMacroIcons,
        looseItem = GetLooseMacroItemIcons,
        spell = GetMacroIcons,
        item = GetMacroItemIcons,
    }
    local dump = { build = { GetBuildInfo() } }
    local counts = {}
    for key, fn in pairs(lists) do
        local t = {}
        fn(t)
        dump[key] = t
        table.insert(counts, key .. "=" .. #t)
    end
    MultitoolDB = MultitoolDB or {}
    MultitoolDB.iconDump = dump
    table.sort(counts)
    Multitool.Print("saved icon lists (" .. table.concat(counts, ", ") .. "). /reload to write them to disk.")
end

SLASH_MTICONS1 = "/mticons"
SlashCmdList["MTICONS"] = function(input)
    if (input or ""):lower():match("^%s*dump%s*$") then
        dumpIcons()
    else
        Multitool.Print("usage: /mticons dump  (saves the client's icon lists for tools/gen-macro-icons.js)")
    end
end

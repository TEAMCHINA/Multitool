-- QuestZone: the objective tracker (the quest list beside the minimap, not the map's quest log)
-- puts the quests for the zone you're in at the top, tracked or not. With no quests here it's
-- left alone and keeps its default order.
--
-- Done through the quest watch list rather than by hooking the tracker's layout: untracked quests
-- for this zone are tracked (and untracked again when you leave), and the watch list is reordered
-- so zone quests come first. The tracker draws the watch list in order.
local _, ns = ...
local Multitool = ns.Multitool

local QuestZone = Multitool:RegisterModule("QuestZone", {
    desc = "Objective tracker lists the current zone's quests first (tracking them if needed).",
    defaults = { autoTracked = {} }, -- questID -> true for quests this module started tracking
})

local frame = CreateFrame("Frame")
local pending = false
local working = false

-- Names of the current zone map and its parents up to the zone level, e.g. a city inside a zone.
local function zoneNames()
    local names, mapID = {}, C_Map.GetBestMapForUnit("player")
    local zoneType = Enum.UIMapType and Enum.UIMapType.Zone or 3
    while mapID do
        local info = C_Map.GetMapInfo(mapID)
        if not info then break end
        names[info.name] = true
        if info.mapType and info.mapType <= zoneType then break end
        mapID = info.parentMapID
    end
    local zone = GetZoneText()
    if zone and zone ~= "" then names[zone] = true end
    return names, C_Map.GetBestMapForUnit("player")
end

-- Quest IDs in the log that belong to this zone: filed under its header, or with a POI on its map.
local function zoneQuests()
    local names, mapID = zoneNames()
    local found = {}
    if mapID and C_QuestLog.GetQuestsOnMap then
        for _, q in ipairs(C_QuestLog.GetQuestsOnMap(mapID) or {}) do
            if C_QuestLog.IsOnQuest(q.questID) then found[q.questID] = true end
        end
    end
    local header
    for i = 1, C_QuestLog.GetNumQuestLogEntries() do
        local info = C_QuestLog.GetInfo(i)
        if info then
            if info.isHeader then
                header = info.title
            elseif not info.isHidden and not info.isTask and header and names[header] then
                found[info.questID] = true
            end
        end
    end
    return found
end

-- The watch list as the game keeps it.
local function watchedInOrder()
    local list = {}
    for i = 1, C_QuestLog.GetNumQuestWatches() do
        local id = C_QuestLog.GetQuestIDForQuestWatchIndex(i)
        if id then list[#list + 1] = id end
    end
    return list
end

-- Header and footer: drawn on the tracker's own blocks, so the tracker's layout is never touched.
-- Each tracker module (quests, campaign quests) gets its own pair around its local quests. They
-- hang off the first and last local block and follow them when the tracker re-lays out.
local MODULES = { "QuestObjectiveTracker", "CampaignQuestObjectiveTracker" }
local GOLD = { 1, 0.82, 0 }
local marks = {} -- module name -> { header, footer }
local hooked = {}
local localQuests, localLabel, overflow = {}, "", 0

-- Room (px) the header and footer take, and the padding outside them.
local HEADER_ROOM, PAD, FOOTER_ROOM, MORE_ROOM = 20, 6, 2, 12

local function makeMark(name)
    local m = {}
    m.header = CreateFrame("Frame", nil, UIParent)
    m.header:SetHeight(HEADER_ROOM)
    m.header.text = m.header:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    m.header.text:SetPoint("LEFT")
    m.header.line = m.header:CreateTexture(nil, "ARTWORK")
    m.header.line:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 0.5)
    m.header.line:SetHeight(1)
    m.header.line:SetPoint("LEFT", m.header.text, "RIGHT", 4, 0)
    m.header.line:SetPoint("RIGHT")
    m.footer = CreateFrame("Frame", nil, UIParent)
    m.footer:SetHeight(2)
    m.footer.line = m.footer:CreateTexture(nil, "ARTWORK")
    m.footer.line:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 0.5)
    m.footer.line:SetHeight(1)
    m.footer.line:SetPoint("TOPLEFT")
    m.footer.line:SetPoint("TOPRIGHT")
    m.footer.more = m.footer:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    m.footer.more:SetPoint("TOPRIGHT", m.footer.line, "BOTTOMRIGHT", 0, -1)
    marks[name] = m
    return m
end

local function decorate(name, showMore)
    local module = _G[name]
    local m = marks[name]
    if m then m.header:Hide() m.footer:Hide() end
    if not (Multitool:IsEnabled("QuestZone") and type(module) == "table" and next(localQuests)) then return end
    local first, last
    for _, byTemplate in pairs(module.usedBlocks or {}) do
        if type(byTemplate) == "table" then
            for _, block in pairs(byTemplate) do
                if type(block) == "table" and localQuests[block.id] and block.IsShown and block:IsShown() then
                    local top = block:GetTop()
                    if top then
                        if not first or top > first:GetTop() then first = block end
                        if not last or top < last:GetTop() then last = block end
                    end
                end
            end
        end
    end
    if not first then return end
    m = m or makeMark(name)
    m.header:SetParent(first)
    m.header:ClearAllPoints()
    m.header:SetPoint("BOTTOMLEFT", first, "TOPLEFT", 0, 1)
    m.header:SetPoint("BOTTOMRIGHT", first, "TOPRIGHT", 0, 1)
    m.header.text:SetText(localLabel)
    m.header:Show()
    m.footer:SetParent(last)
    m.footer:ClearAllPoints()
    m.footer:SetPoint("TOPLEFT", last, "BOTTOMLEFT", 0, -1)
    m.footer:SetPoint("TOPRIGHT", last, "BOTTOMRIGHT", 0, -1)
    if showMore and overflow > 0 then
        m.footer.more:SetText(("+ %d more"):format(overflow))
        m.footer:SetHeight(14)
    else
        m.footer.more:SetText("")
        m.footer:SetHeight(2)
    end
    m.footer:Show()
end

local function decorateAll()
    for _, name in ipairs(MODULES) do
        local ok, err = pcall(decorate, name, name == MODULES[1])
        if not ok then
            local m = marks[name]
            if m then m.header:Hide() m.footer:Hide() end
            if not QuestZone.said then
                QuestZone.said = true
                Multitool.Print("QuestZone: header/footer failed: " .. tostring(err))
            end
        end
    end
end

local run = {} -- module name -> "in" while laying out local blocks, "done" once past them

-- Padding is real spacing: the block that starts the local group, and the one after it ends, are
-- moved down a little as the tracker adds them, and everything after follows. Made as a post-hook
-- on AddBlock, so the tracker's layout itself is untouched; it re-anchors blocks every layout.
local stats = { addBlock = 0, nudged = 0, skipped = "" }
local function nudge(block, dy)
    if InCombatLockdown() then
        stats.skipped = "combat"
        return
    end
    -- Blocks hang from the one above (TOP to its BOTTOM) and span the module (LEFT and RIGHT);
    -- only the TOP anchor moves, and everything below follows it.
    for i = 1, block:GetNumPoints() do
        local point, rel, relPoint, x, y = block:GetPoint(i)
        if point == "TOP" then
            -- Left alone if the tracker didn't re-anchor it since we last moved it.
            if block.mtSetY and block.mtSetY == y then stats.skipped = "same y " .. tostring(y) return end
            stats.nudged = stats.nudged + 1
            y = (y or 0) - dy
            block.mtSetY = y
            block:SetPoint(point, rel, relPoint, x or 0, y)
            return
        end
    end
    stats.skipped = "no TOP anchor"
end

local function onAddBlock(name, block)
    stats.addBlock = stats.addBlock + 1
    if not (QuestZone.active and next(localQuests)) then return end
    local isLocal = localQuests[block.id]
    if isLocal and not run[name] then
        run[name] = "in"
        nudge(block, HEADER_ROOM + PAD)
    elseif not isLocal and run[name] == "in" then
        run[name] = "done"
        nudge(block, FOOTER_ROOM + PAD + (name == MODULES[1] and overflow > 0 and MORE_ROOM or 0))
    end
end

local function installHooks()
    for _, name in ipairs(MODULES) do
        local module = _G[name]
        if type(module) == "table" and not hooked[name] then
            if type(module.AddBlock) == "function" then
                hooksecurefunc(module, "AddBlock", function(_, block) onAddBlock(name, block) end)
            end
            for _, method in ipairs({ "Update", "LayoutContents", "EndLayout" }) do
                if type(module[method]) == "function" then
                    hooked[name] = true
                    -- Blizzard finishes positioning after some of these; look again next frame.
                    hooksecurefunc(module, method, function()
                        run[name] = nil
                        decorateAll()
                        C_Timer.After(0, decorateAll)
                    end)
                end
            end
        end
    end
end

-- The tracker draws quests in watch-list order. To get local quests first, the watch list itself is
-- reordered: each non-local quest is un-watched and watched again, which puts it at the end, so the
-- locals end up in front. (This used to replace C_QuestLog.GetQuestIDForQuestWatchIndex with a
-- reordering function of ours; any Blizzard code calling it then ran tainted, and the tracker's
-- scenario section failed reading auras. The game's own functions are never replaced now.)
local function reorderWatches(here)
    local list = watchedInOrder()
    local seenOther, needed = false, false
    for _, id in ipairs(list) do
        if here[id] then
            if seenOther then needed = true break end
        else
            seenOther = true
        end
    end
    if not needed then return end
    for _, id in ipairs(list) do
        if not here[id] then
            local watchType = C_QuestLog.GetQuestWatchType(id)
            C_QuestLog.RemoveQuestWatch(id)
            C_QuestLog.AddQuestWatch(id, watchType)
        end
    end
end

local function refresh()
    pending = false
    if not Multitool:IsEnabled("QuestZone") or working then return end
    -- The quest log isn't populated until a bit after login; try again on the next event.
    if C_QuestLog.GetNumQuestLogEntries() == 0 then
        frame:RegisterEvent("QUEST_LOG_UPDATE")
        return
    end
    -- Loaded; from here only zone changes and new quests re-run this, so untracking by hand sticks.
    frame:UnregisterEvent("QUEST_LOG_UPDATE")
    working = true

    local auto = QuestZone.settings.autoTracked
    local here = zoneQuests()
    localQuests, localLabel = here, GetZoneText() or ""
    overflow = 0

    -- Leaving a zone: stop tracking what we started tracking, unless it's still local.
    for questID in pairs(auto) do
        if not here[questID] then
            if C_QuestLog.GetQuestWatchType(questID) then C_QuestLog.RemoveQuestWatch(questID) end
            auto[questID] = nil
        end
    end

    if next(here) then
        for questID in pairs(here) do
            if not C_QuestLog.GetQuestWatchType(questID) then
                -- Max watches reached: AddQuestWatch just declines.
                C_QuestLog.AddQuestWatch(questID)
                if C_QuestLog.GetQuestWatchType(questID) then auto[questID] = true end
            end
        end
    end

    if next(here) and not InCombatLockdown() then reorderWatches(here) end

    -- Local quests the watch list had no room for (the tracker's quest limit).
    for questID in pairs(here) do
        if not C_QuestLog.GetQuestWatchType(questID) then overflow = overflow + 1 end
    end
    working = false
    -- Ask the tracker to lay out again with the new order.
    if ObjectiveTrackerFrame and ObjectiveTrackerFrame.MarkDirty then pcall(ObjectiveTrackerFrame.MarkDirty, ObjectiveTrackerFrame) end
    installHooks()
    decorateAll()
    C_Timer.After(0.5, decorateAll)
end

local function schedule()
    if pending then return end
    pending = true
    C_Timer.After(0.5, refresh)
end

frame:SetScript("OnEvent", schedule)

function QuestZone:OnEnable()
    QuestZone.active = true
    frame:RegisterEvent("PLAYER_ENTERING_WORLD")
    frame:RegisterEvent("ZONE_CHANGED_NEW_AREA")
    frame:RegisterEvent("QUEST_ACCEPTED")
    schedule()
end

function QuestZone:OnDisable()
    QuestZone.active = false
    localQuests = {}
    decorateAll()
    frame:UnregisterAllEvents()
end

-- /mtqz: dump what this client's tracker looks like, for debugging.
SLASH_MTQZ1 = "/mtqz"
SlashCmdList["MTQZ"] = function()
    local lines = {}
    local function P(msg) lines[#lines + 1] = tostring(msg) end
    local ok, err = pcall(function()
        refresh()
        local names = zoneNames()
        local zn = {}
        for n in pairs(names) do zn[#zn + 1] = n end
        P("zone names: " .. table.concat(zn, ", ") .. " | mapID " .. tostring(C_Map.GetBestMapForUnit("player")))
        local n = 0
        for id in pairs(localQuests) do
            n = n + 1
            P(("local: %d %s watch=%s"):format(id, tostring(C_QuestLog.GetTitleForQuestID(id)), tostring(C_QuestLog.GetQuestWatchType(id))))
        end
        P(("AddBlock hook calls %d, nudged %d, last skip: %s, run: %s/%s"):format(stats.addBlock, stats.nudged,
            stats.skipped, tostring(run[MODULES[1]]), tostring(run[MODULES[2]])))
        P(("local quests %d, overflow %d, watches %d/%s, hooked: %s"):format(n, overflow,
            C_QuestLog.GetNumQuestWatches(), tostring(Constants and Constants.QuestWatchConsts and Constants.QuestWatchConsts.MAX_QUEST_WATCHES),
            tostring(next(hooked) ~= nil)))
        for i, id in ipairs(watchedInOrder()) do
            P(("watch %d: %d %s%s"):format(i, id, tostring(C_QuestLog.GetTitleForQuestID(id)), localQuests[id] and " [local]" or ""))
        end
        for _, name in ipairs({ "QuestObjectiveTracker", "CampaignQuestObjectiveTracker", "ObjectiveTrackerFrame", "QuestWatchFrame" }) do
            local m = _G[name]
            if not m then
                P(name .. ": nil")
            else
                local methods = {}
                for _, k in ipairs({ "Update", "LayoutContents", "EndLayout", "AddBlock", "MarkDirty" }) do
                    if type(m[k]) == "function" then methods[#methods + 1] = k end
                end
                P(name .. ": methods " .. table.concat(methods, ","))
                for tmpl, byT in pairs(m.usedBlocks or {}) do
                    if type(byT) == "table" then
                        for id, block in pairs(byT) do
                            local pts = {}
                            if type(block) == "table" and block.GetNumPoints then
                                for i = 1, block:GetNumPoints() do
                                    local pt, rel, rp, x, y = block:GetPoint(i)
                                    pts[#pts + 1] = ("%s>%s:%s %s,%s"):format(pt, rel and rel.GetName and rel:GetName() or tostring(rel), rp, tostring(x), tostring(y))
                                end
                            end
                            P(("  block id=%s local=%s top=%s setY=%s points=[%s]"):format(tostring(id), tostring(localQuests[id] ~= nil),
                                tostring(type(block) == "table" and block.GetTop and block:GetTop()), tostring(type(block) == "table" and block.mtSetY), table.concat(pts, "; ")))
                        end
                    end
                end
            end
        end
    end)
    if not ok then P("error: " .. tostring(err)) end
    Multitool.ShowCopy(table.concat(lines, "\n"))
end

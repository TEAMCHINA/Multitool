-- QuestItemCleanup: finds quest items in your bags that nothing needs any more.
-- An item counts as still relevant when
--   * an objective of a quest in your log asks for it (matched by item name), or
--   * it starts a quest (the bag's "this begins a quest" flag) that you haven't done yet.
-- Everything else is listed as "unused". That is a strong hint, not proof: an item can belong to a
-- quest you haven't picked up yet, or be a key you reuse, so nothing is deleted without a prompt.
-- /mtqi opens the list. Each row has [ignore] (moves that item to the grey section at the bottom)
-- and [delete] (picks the item up and asks before deleting it). Ignored rows have a single
-- [restore] button; /mtqi reset restores them all.
local _, ns = ...
local Multitool = ns.Multitool

local QI = Multitool:RegisterModule("QuestItemCleanup", {
    desc = "Lists quest items in your bags that no quest in your log needs (/mtqi).",
    defaults = { ignored = {} },   -- itemID -> true; hidden from the list
})

local QUEST_CLASS = (Enum and Enum.ItemClass and Enum.ItemClass.Questitem) or 12
local MAX_BAG = (NUM_BAG_SLOTS or 4)
local ROWS, ROW_H = 18, 20

local function numSlots(bag) return C_Container.GetContainerNumSlots(bag) end
local function slotInfo(bag, slot) return C_Container.GetContainerItemInfo(bag, slot) end

-- Lower-cased text of every objective of every quest in the log, joined into one string per quest.
local function logObjectiveText()
    local texts = {}
    for i = 1, C_QuestLog.GetNumQuestLogEntries() do
        local info = C_QuestLog.GetInfo(i)
        if info and not info.isHeader and info.questID then
            local parts = {}
            for _, o in ipairs(C_QuestLog.GetQuestObjectives(info.questID) or {}) do
                if o.text then parts[#parts + 1] = o.text:lower() end
            end
            texts[#texts + 1] = { id = info.questID, title = info.title, text = table.concat(parts, "\n") }
        end
    end
    return texts
end

-- Returns a list of { bag, slot, link, count, status, why }, status being "needed", "starter" or "unused".
function QI:Scan()
    local quests = logObjectiveText()
    local out = {}
    for bag = 0, MAX_BAG do
        for slot = 1, numSlots(bag) do
            local info = slotInfo(bag, slot)
            if info and info.itemID then
                local classID = select(6, C_Item.GetItemInfoInstant(info.itemID))
                local isQuest, startsID, startsActive
                if C_Container.GetContainerItemQuestInfo then
                    local q = C_Container.GetContainerItemQuestInfo(bag, slot)
                    if type(q) == "table" then
                        isQuest, startsID, startsActive = q.isQuestItem, q.questID, q.isActive
                    end
                end
                if classID == QUEST_CLASS or isQuest or startsID then
                    local name = (info.itemName or C_Item.GetItemNameByID(info.itemID) or ""):lower()
                    local status, why = "unused", "no quest in your log asks for it"
                    if name ~= "" then
                        for _, q in ipairs(quests) do
                            if q.text:find(name, 1, true) then
                                status, why = "needed", q.title or ("quest " .. q.id)
                                break
                            end
                        end
                    end
                    if status ~= "needed" and startsID then
                        if C_QuestLog.IsQuestFlaggedCompleted(startsID) then
                            why = "starts a quest you already finished"
                        elseif C_QuestLog.IsOnQuest(startsID) then
                            status, why = "needed", "its quest is in your log"
                        else
                            status, why = "starter", "starts a quest you haven't taken"
                        end
                    end
                    out[#out + 1] = { itemID = info.itemID, bag = bag, slot = slot, link = info.hyperlink, count = info.stackCount or 1,
                                      status = status, why = why,
                                      ignored = QI.settings.ignored[info.itemID] and true or false }
                end
            end
        end
    end
    return out
end

local COLORS = { needed = "|cff33ff33", starter = "|cffffd100", unused = "|cffff5555" }
local LABEL = { needed = "needed", starter = "starter", unused = "unused" }

StaticPopupDialogs["MULTITOOL_QI_DELETE"] = {
    text = "Delete %s?",
    button1 = DELETE or "Delete",
    button2 = CANCEL,
    OnAccept = function()
        if CursorHasItem() then DeleteCursorItem() end
    end,
    OnCancel = function() ClearCursor() end,
    timeout = 0, whileDead = true, hideOnEscape = true,
}

local frame, refresh
local function build()
    local f = CreateFrame("Frame", "MultitoolQuestItemCleanup", UIParent, "BasicFrameTemplateWithInset")
    f:SetSize(460, 60 + ROWS * ROW_H)
    f:SetPoint("CENTER")
    f:SetMovable(true) f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    f:SetFrameStrata("DIALOG")
    f.TitleText:SetText("Quest items")
    f.rows = {}
    for i = 1, ROWS do
        local r = CreateFrame("Button", nil, f)
        r:SetSize(430, ROW_H)
        r:SetPoint("TOPLEFT", 14, -30 - (i - 1) * ROW_H)
        r:SetHighlightTexture("Interface/QuestFrame/UI-QuestTitleHighlight")

        local function textButton(label, anchorTo, onClick)
            local b = CreateFrame("Button", nil, r)
            b:SetSize(50, ROW_H)
            b:SetPoint("RIGHT", anchorTo, anchorTo == r and "RIGHT" or "LEFT", 0, 0)
            b.text = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
            b.text:SetAllPoints()
            b.text:SetText("[" .. label .. "]")
            b:SetScript("OnEnter", function(self) self.text:SetTextColor(1, 1, 1) end)
            b:SetScript("OnLeave", function(self) self.text:SetTextColor(1, 0.82, 0) end)
            b:SetScript("OnClick", function() if r.entry then onClick(r.entry) end end)
            return b
        end
        r.delete = textButton("delete", r, function(e)
            if InCombatLockdown() then return end
            ClearCursor()
            C_Container.PickupContainerItem(e.bag, e.slot)
            if CursorHasItem() then StaticPopup_Show("MULTITOOL_QI_DELETE", e.link) end
        end)
        -- On normal rows this ignores the item; on greyed-out ignored rows it restores it.
        r.ignore = textButton("ignore", r.delete, function(e)
            QI.settings.ignored[e.itemID] = (not e.ignored) or nil
            refresh()
        end)

        r.text = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        r.text:SetPoint("TOPLEFT") r.text:SetPoint("BOTTOMRIGHT", r.ignore, "BOTTOMLEFT")
        r.text:SetJustifyH("LEFT")
        r:SetScript("OnEnter", function(self)
            if not self.entry then return end
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetBagItem(self.entry.bag, self.entry.slot)
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine(self.entry.why, 1, 1, 1, true)
            GameTooltip:Show()
        end)
        r:SetScript("OnLeave", GameTooltip_Hide)
        f.rows[i] = r
    end
    f.foot = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    f.foot:SetPoint("BOTTOMLEFT", 16, 10)
    f.foot:SetText("|cff33ff33needed|r in a quest   |cffffd100starter|r begins a quest   |cffff5555unused|r nothing wants it   |cff808080ignored|r")
    return f
end

function refresh()
    if not frame or not frame:IsShown() then return end
    local list = QI:Scan()
    local rank = { unused = 1, starter = 2, needed = 3 }
    local active = 0
    for _, e in ipairs(list) do if not e.ignored then active = active + 1 end end
    -- Ignored items go last, after everything still active.
    table.sort(list, function(a, b)
        if a.ignored ~= b.ignored then return not a.ignored end
        if a.status ~= b.status then return rank[a.status] < rank[b.status] end
        return (a.link or "") < (b.link or "")
    end)
    frame.TitleText:SetText(("Quest items (%d)"):format(active))
    for i, r in ipairs(frame.rows) do
        local e = list[i]
        r.entry = e
        if e then
            local stack = e.count > 1 and (" x" .. e.count) or ""
            r.ignore:ClearAllPoints()
            if e.ignored then
                -- Grey row with a single [restore] button.
                r.text:SetText(("|cff808080%-7s %s%s|r"):format("ignored",
                    (e.link or "?"):gsub("|c%x%x%x%x%x%x%x%x", "|cff808080"), stack))
                r.ignore.text:SetText("[restore]")
                r.delete:Hide()
                r.ignore:SetPoint("RIGHT", r, "RIGHT", 0, 0)
            else
                r.text:SetText(("%s%-7s|r %s%s"):format(COLORS[e.status], LABEL[e.status], e.link or "?", stack))
                r.ignore.text:SetText("[ignore]")
                r.delete:Show()
                r.ignore:SetPoint("RIGHT", r.delete, "LEFT", 0, 0)
            end
            r:Show()
        else
            r:Hide()
        end
    end
end

local ev = CreateFrame("Frame")
ev:SetScript("OnEvent", refresh)

function QI:OnEnable()
    ev:RegisterEvent("BAG_UPDATE_DELAYED")
    ev:RegisterEvent("QUEST_LOG_UPDATE")
end
function QI:OnDisable()
    ev:UnregisterAllEvents()
    if frame then frame:Hide() end
end

SLASH_MTQI1 = "/mtqi"
SlashCmdList["MTQI"] = function(arg)
    if (arg or ""):lower():match("^%s*reset") then
        wipe(QI.settings.ignored)
        Multitool.Print("ignore list cleared")
        refresh()
        return
    end
    if not Multitool:IsEnabled("QuestItemCleanup") then
        Multitool.Print("QuestItemCleanup is off (/mtool on QuestItemCleanup)")
        return
    end
    frame = frame or build()
    frame:Show()
    refresh()
end

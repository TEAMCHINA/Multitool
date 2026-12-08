-- DungeonJournalExtras: additions to the ForeverDungeonJournal addon, made from outside it so they
-- survive its updates.
--   * Dungeon tracker boss loot (right-click a boss): Ctrl-click (the DRESSUP modifier) previews
--     the item in the dressing room, as the journal's own loot lists do.
--   (The appearance-collected tooltip line is the AppearanceTip module, for all item tooltips.)
-- Hooks DungeonJournal's public FDJ.TrackerLootIcon; if an update renames it, this is skipped with
-- one chat message.
local _, ns = ...
local Multitool = ns.Multitool

local DJX = Multitool:RegisterModule("DungeonJournalExtras", {
    desc = "DungeonJournal: Ctrl-click tracker boss loot to preview it.",
})

local ADDON = "ForeverDungeonJournal"

local function active()
    return Multitool:IsEnabled("DungeonJournalExtras")
end

local function itemLink(id)
    local getInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    return getInfo and select(2, getInfo(id))
end

---------------------------------------------------------------------------
-- Ctrl-click to preview
---------------------------------------------------------------------------
local function onLootIconClick(self)
    if not active() then return end
    local id = self.item and tonumber(self.item[1])
    if not (id and IsModifiedClick("DRESSUP") and not IsModifiedClick("CHATLINK") and DressUpItemLink) then
        return
    end
    DressUpItemLink(itemLink(id) or ("item:" .. id))
end

---------------------------------------------------------------------------
-- Install
---------------------------------------------------------------------------
local installed = false
local function install()
    if installed then return end
    installed = true
    local FDJ = _G.ForeverDungeonJournal_NS
    if type(FDJ) ~= "table" then
        Multitool.Print("DungeonJournalExtras: DungeonJournal's namespace not found; nothing hooked")
        return
    end

    -- The tracker looks this up each time it makes a loot icon, so wrapping it reaches every icon.
    local makeIcon = FDJ.TrackerLootIcon
    if type(makeIcon) == "function" then
        FDJ.TrackerLootIcon = function(...)
            local b = makeIcon(...)
            if b and b.HookScript then b:HookScript("OnClick", onLootIconClick) end
            return b
        end
    else
        Multitool.Print("DungeonJournalExtras: FDJ.TrackerLootIcon not found; Ctrl-click preview skipped")
    end
end

function DJX:OnInit()
    Multitool:WhenLoaded(ADDON, install)
end

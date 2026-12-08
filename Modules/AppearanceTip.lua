-- AppearanceTip: item tooltips say whether you've collected the item's appearance (from this item
-- or any other with the same look). Items with no appearance (bags, rings, trinkets, consumables...)
-- get no line. Covers every item tooltip: bags, chat links, vendors, addons like DungeonJournal.
local _, ns = ...
local Multitool = ns.Multitool

local AppearanceTip = Multitool:RegisterModule("AppearanceTip", {
    desc = "Item tooltips show whether you've collected the item's appearance.",
})

-- Comparison tooltips show what you're wearing; a line there is just noise.
local SKIP = { ShoppingTooltip1 = true, ShoppingTooltip2 = true }

-- true / false, or nil when the item has no appearance to collect.
local function appearanceCollected(item)
    local T = C_TransmogCollection
    if not (T and T.GetItemInfo and T.PlayerHasTransmogItemModifiedAppearance) then return nil end
    local appearanceID, sourceID = T.GetItemInfo(item)
    if not appearanceID and type(item) == "string" then
        -- Some links don't resolve but their item ID does.
        local id = C_Item and C_Item.GetItemInfoInstant and C_Item.GetItemInfoInstant(item)
        if id then appearanceID, sourceID = T.GetItemInfo(id) end
    end
    if not sourceID then return nil end
    if T.PlayerHasTransmogItemModifiedAppearance(sourceID) then return true end
    -- Not from this item, but maybe the same look from another one.
    if appearanceID and T.GetAllAppearanceSources then
        for _, src in ipairs(T.GetAllAppearanceSources(appearanceID) or {}) do
            if T.PlayerHasTransmogItemModifiedAppearance(src) then return true end
        end
    end
    return false
end
Multitool.AppearanceCollected = appearanceCollected

local function onItemTooltip(tooltip, data)
    if not Multitool:IsEnabled("AppearanceTip") then return end
    if not (tooltip and tooltip.GetItem) or SKIP[tooltip:GetName() or ""] then return end
    local _, link, id = tooltip:GetItem()
    local item = link or id or (data and data.id)
    if not item then return end
    local ok, collected = pcall(appearanceCollected, item)
    if not ok or collected == nil then return end
    if collected then
        tooltip:AddLine("Appearance collected", 0.25, 1.0, 0.35)
    else
        tooltip:AddLine("Appearance not collected", 1.0, 0.35, 0.35)
    end
end

function AppearanceTip:OnInit()
    if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum.TooltipDataType then
        TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, onItemTooltip)
    else
        for _, tip in ipairs({ GameTooltip, ItemRefTooltip }) do
            tip:HookScript("OnTooltipSetItem", onItemTooltip)
        end
    end
end

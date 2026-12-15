-- WaylaidCrates: hover a "Waylaid Crate: <tier> <family>" and the tooltip lists every item that can
-- fill it with Auctionator's current price for the whole stack, cheapest marked.
-- Crate contents come from Method's WoW Forever guide; item IDs are checked against the item's name
-- when the game knows it, and a name that can't be resolved is shown as "no price".
local _, ns = ...
local Multitool = ns.Multitool

local WaylaidCrates = Multitool:RegisterModule("WaylaidCrates", {
    desc = "Waylaid Crate tooltips list the Auctionator price of each possible fill (needs Auctionator).",
})

local CALLER = "Multitool"

-- name -> item ID (nil = look the name up)
local IDS = {
    ["Copper Ore"]=2770, ["Tin Ore"]=2771, ["Iron Ore"]=2772, ["Silver Ore"]=2775, ["Gold Ore"]=2776,
    ["Mithril Ore"]=3858, ["Truesilver Ore"]=7911, ["Thorium Ore"]=10620, ["Dark Iron Ore"]=11370,
    ["Copper Bar"]=2840, ["Bronze Bar"]=2841, ["Silver Bar"]=2842, ["Iron Bar"]=3575, ["Tin Bar"]=3576,
    ["Gold Bar"]=3577, ["Steel Bar"]=3859, ["Mithril Bar"]=3860, ["Truesilver Bar"]=6037,
    ["Dark Iron Bar"]=11371, ["Thorium Bar"]=12359,
    ["Silverleaf"]=765, ["Mageroyal"]=785, ["Peacebloom"]=2447, ["Earthroot"]=2449, ["Briarthorn"]=2450,
    ["Bruiseweed"]=2453, ["Wild Steelbloom"]=3355, ["Kingsblood"]=3356, ["Liferoot"]=3357,
    ["Khadgar's Whisker"]=3358, ["Grave Moss"]=3369, ["Stranglekelp"]=3820, ["Fadeleaf"]=3818,
    ["Wintersbite"]=3819, ["Goldthorn"]=3821, ["Firebloom"]=4625, ["Purple Lotus"]=8831,
    ["Arthas' Tears"]=8836, ["Sungrass"]=8838, ["Blindweed"]=8839, ["Ghost Mushroom"]=8845,
    ["Gromsblood"]=8846, ["Dreamfoil"]=13463, ["Golden Sansam"]=13464, ["Mountain Silversage"]=13465,
    ["Plaguebloom"]=13466, ["Icecap"]=13467,
    ["Linen Cloth"]=2589, ["Wool Cloth"]=2592, ["Silk Cloth"]=4306, ["Mageweave Cloth"]=4338,
    ["Runecloth"]=14047, ["Light Leather"]=2318, ["Medium Leather"]=2319, ["Heavy Leather"]=4234,
    ["Thick Leather"]=4304, ["Rugged Leather"]=8170,
    ["Bolt of Linen Cloth"]=2996, ["Bolt of Woolen Cloth"]=2997, ["Bolt of Silk Cloth"]=4305,
    ["Bolt of Mageweave"]=4339, ["Bolt of Runecloth"]=14048,
    ["Cured Light Hide"]=4231, ["Cured Medium Hide"]=4233, ["Cured Heavy Hide"]=4236, ["Cured Thick Hide"]=8172,
    ["Strange Dust"]=10940, ["Soul Dust"]=11083, ["Vision Dust"]=11137, ["Dream Dust"]=11176,
    ["Greater Magic Essence"]=10939, ["Greater Astral Essence"]=11082, ["Greater Mystic Essence"]=11135,
    ["Greater Nether Essence"]=11174,
    ["Small Glimmering Shard"]=10978, ["Large Glimmering Shard"]=11084, ["Small Glowing Shard"]=11138,
    ["Large Glowing Shard"]=11139, ["Small Radiant Shard"]=11177, ["Large Radiant Shard"]=11178,
    ["Small Brilliant Shard"]=14343, ["Large Brilliant Shard"]=14344,
}

-- Key = the part of the crate's name after "Waylaid Crate: ". Options separated by "|".
local CRATES = {}
for key, spec in pairs({
    ["Apprentice Ore"] = "20 Copper Ore|20 Tin Ore",
    ["Journeyman Ore"] = "10 Silver Ore|20 Iron Ore",
    ["Expert Ore"] = "10 Gold Ore|20 Mithril Ore",
    ["Artisan Ore"] = "10 Truesilver Ore|20 Thorium Ore|20 Dark Iron Ore",
    ["Apprentice Ingots"] = "20 Copper Bar|20 Tin Bar|10 Bronze Bar",
    ["Journeyman Ingots"] = "10 Silver Bar|20 Iron Bar",
    ["Expert Ingots"] = "20 Mithril Bar|15 Steel Bar|10 Gold Bar",
    ["Artisan Ingots"] = "2 Dark Iron Bar|10 Truesilver Bar|20 Thorium Bar",
    ["Apprentice Herbs"] = "20 Peacebloom|20 Silverleaf|10 Earthroot|10 Mageroyal|10 Briarthorn",
    ["Journeyman Herbs"] = "10 Stranglekelp|10 Bruiseweed|10 Wild Steelbloom|10 Grave Moss|10 Kingsblood",
    ["Earthly Expert Herbs"] = "20 Liferoot|10 Fadeleaf|10 Goldthorn|10 Khadgar's Whisker",
    ["Flowering Expert Herbs"] = "10 Wintersbite|10 Firebloom|20 Purple Lotus|10 Arthas' Tears",
    ["Earthly Artisan Herbs"] = "10 Golden Sansam|20 Sungrass|10 Blindweed|10 Ghost Mushroom|10 Gromsblood",
    ["Flowering Artisan Herbs"] = "20 Dreamfoil|20 Mountain Silversage|20 Plaguebloom|20 Icecap",
    ["Apprentice Parts"] = "16 Handful of Copper Bolts|16 Copper Tube|4 Copper Modulator",
    ["Journeyman Parts"] = "8 Bronze Tube|7 Whirring Bronze Gizmo|4 Bronze Framework|45 Gold Power Core",
    ["Expert Parts"] = "8 Iron Strut|5 Mithril Tube|12 Unstable Trigger|5 Mithril Casing",
    ["Artisan Parts"] = "5 Thorium Widget|5 Truesilver Transformer|2 Thorium Tube",
    ["Apprentice Textiles"] = "40 Linen Cloth|20 Light Leather",
    ["Journeyman Textiles"] = "20 Wool Cloth|40 Silk Cloth|20 Medium Leather",
    ["Expert Textiles"] = "40 Mageweave Cloth|20 Heavy Leather",
    ["Artisan Textiles"] = "40 Runecloth|20 Thick Leather|20 Rugged Leather",
    ["Apprentice Fabrics"] = "2 Cured Light Hide|20 Bolt of Linen Cloth",
    ["Journeyman Fabrics"] = "6 Bolt of Woolen Cloth|10 Bolt of Silk Cloth|2 Cured Medium Hide",
    ["Expert Fabrics"] = "8 Bolt of Mageweave|2 Cured Heavy Hide",
    ["Artisan Fabrics"] = "8 Bolt of Runecloth|2 Cured Thick Hide",
    ["Apprentice Curiosities"] = "20 Strange Dust|4 Greater Magic Essence|6 Small Glimmering Shard|2 Large Glimmering Shard",
    ["Journeyman Curiosities"] = "20 Soul Dust|4 Greater Astral Essence|6 Small Glowing Shard|2 Large Glowing Shard",
    ["Expert Curiosities"] = "20 Vision Dust|4 Greater Mystic Essence|6 Small Radiant Shard|2 Large Radiant Shard",
    ["Artisan Curiosities"] = "20 Dream Dust|4 Greater Nether Essence|6 Small Brilliant Shard|2 Large Brilliant Shard",
}) do
    local list = {}
    for part in (spec .. "|"):gmatch("([^|]+)|") do
        local qty, name = part:match("^(%d+) (.+)$")
        list[#list + 1] = { tonumber(qty), name }
    end
    CRATES[key] = list
end

local function plain(v)
    if type(issecretvalue) == "function" and issecretvalue(v) then return nil end
    return v
end

local function resolveID(name)
    local id = IDS[name]
    if id then
        -- If the game already knows the item, make sure our ID really is that item.
        local known = C_Item.GetItemInfo and C_Item.GetItemInfo(id)
        if type(known) == "string" and known:lower() ~= name:lower() then id = nil end
    end
    if not id then id = C_Item.GetItemInfoInstant(name) end
    return id
end

local function ahPrice(itemID)
    local api = Auctionator and Auctionator.API and Auctionator.API.v1
    if not (api and api.GetAuctionPriceByItemID and itemID) then return nil end
    local ok, p = pcall(api.GetAuctionPriceByItemID, CALLER, itemID)
    return ok and p or nil
end

local function coins(c)
    if GetCoinTextureString then return GetCoinTextureString(math.floor(c + 0.5)) end
    return ("%dg %ds %dc"):format(c / 10000, (c / 100) % 100, c % 100)
end

local function crateKey(tooltip, data)
    local name
    if data and data.lines and data.lines[1] then name = plain(data.lines[1].leftText) end
    if not name and tooltip.GetItem then name = tooltip:GetItem() end
    if type(name) ~= "string" then return nil end
    return name:match("^Waylaid Crate:%s*(.+)$")
end

local function onItemTooltip(tooltip, data)
    if not Multitool:IsEnabled("WaylaidCrates") then return end
    if not tooltip or (tooltip:GetName() or ""):find("^ShoppingTooltip") then return end
    local key = crateKey(tooltip, data)
    local list = key and CRATES[key]
    if not list then return end
    local rows, cheapest = {}, nil
    for i, opt in ipairs(list) do
        local unit = ahPrice(resolveID(opt[2]))
        local total = unit and unit * opt[1]
        rows[i] = { opt, total }
        if total and (not cheapest or total < rows[cheapest][2]) then cheapest = i end
    end
    tooltip:AddLine(" ")
    tooltip:AddLine("Fill with (any one) - AH price", 1, 0.82, 0)
    for i, row in ipairs(rows) do
        local best = i == cheapest
        tooltip:AddDoubleLine(("%dx %s"):format(row[1][1], row[1][2]),
            row[2] and coins(row[2]) or "no price",
            best and 0.25 or 1, best and 1 or 1, best and 0.35 or 1,
            row[2] and 1 or 0.7, row[2] and 1 or 0.7, row[2] and 1 or 0.7)
    end
    tooltip:Show()
end

function WaylaidCrates:OnInit()
    if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum.TooltipDataType then
        TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, onItemTooltip)
    else
        for _, tip in ipairs({ GameTooltip, ItemRefTooltip }) do
            tip:HookScript("OnTooltipSetItem", onItemTooltip)
        end
    end
end

-- /mtcrate [item id or link]: why a crate's fills have no price (ids, names, what Auctionator answers).
SLASH_MTCRATE1 = "/mtcrate"
SlashCmdList["MTCRATE"] = function(input)
    local lines = {}
    local function P(m) lines[#lines + 1] = tostring(m) end
    local ok, err = pcall(function()
        local api = Auctionator and Auctionator.API and Auctionator.API.v1
        P("Auctionator API: " .. (api and "present" or "missing"))
        local item = (input or ""):match("|c.-|r") or tonumber((input or ""):match("%d+")) or 248713
        local data = C_TooltipInfo and C_TooltipInfo.GetItemByID and C_TooltipInfo.GetItemByID(C_Item.GetItemInfoInstant(item))
        local first = data and data.lines and data.lines[1] and plain(data.lines[1].leftText)
        P(("crate %s first line: %s"):format(tostring(item), tostring(first)))
        P("crate key: " .. tostring(first and type(first) == "string" and first:match("^Waylaid Crate:%s*(.+)$")))
        local key = type(first) == "string" and first:match("^Waylaid Crate:%s*(.+)$")
        for _, opt in ipairs(key and CRATES[key] or {}) do
            local id = IDS[opt[2]]
            local gname = id and C_Item.GetItemInfo and C_Item.GetItemInfo(id)
            local final = resolveID(opt[2])
            P(("%dx %s  table id=%s gameName=%s resolved=%s price=%s"):format(opt[1], opt[2],
                tostring(id), tostring(gname), tostring(final), tostring(ahPrice(final))))
        end
    end)
    if not ok then P("error: " .. tostring(err)) end
    Multitool.ShowCopy(table.concat(lines, "\n"))
end

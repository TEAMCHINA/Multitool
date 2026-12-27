-- RecipeValue: hover a pattern/recipe and its tooltip gains the cost to craft (reagents at Auctionator's
-- prices) and the auction value of what it makes, so you can tell if it's worth buying.
-- Prices come from Auctionator's public API (Auctionator.API.v1); nothing is shown without it.
-- /mtrecipe dumps what the game reports for the last recipe you hovered, for when no line appears.
local _, ns = ...
local Multitool = ns.Multitool

local RecipeValue = Multitool:RegisterModule("RecipeValue", {
    desc = "Recipe tooltips show craft cost and auction value of the result; gear tooltips show disenchant odds and value (needs Auctionator; /mtrecipe dumps data).",
})

local CALLER = "Multitool"
local RECIPE_CLASS = (Enum and Enum.ItemClass and Enum.ItemClass.Recipe) or 9
local SKIP = { ShoppingTooltip1 = true, ShoppingTooltip2 = true }
local lastItem -- item (link or id) of the last recipe hovered, for /mtrecipe

local function plain(v)
    if type(issecretvalue) == "function" and issecretvalue(v) then return nil end
    return v
end

local function ahPrice(itemID)
    local api = Auctionator and Auctionator.API and Auctionator.API.v1
    if not (api and api.GetAuctionPriceByItemID) then return nil end
    local ok, p = pcall(api.GetAuctionPriceByItemID, CALLER, itemID)
    return ok and p or nil
end

-- How many of an item were listed at the last scan that saw it. Not in Auctionator's public API:
-- its database keeps, per day, the highest total quantity seen (history is newest day first).
-- Internal, so guarded; nil when Auctionator has no quantity for the item.
local function ahListed(itemID)
    local db = Auctionator and Auctionator.Database
    if not (db and db.GetPriceHistory and itemID) then return nil end
    local ok, history = pcall(db.GetPriceHistory, db, tostring(itemID))
    if not ok or type(history) ~= "table" then return nil end
    for _, day in ipairs(history) do
        if type(day.available) == "number" then return day.available end
    end
    return nil
end

local function coins(c)
    if GetCoinTextureString then return GetCoinTextureString(math.floor(c + 0.5)) end
    return ("%dg %ds %dc"):format(c / 10000, (c / 100) % 100, c % 100)
end

-- What a pattern's tooltip says about itself (this client embeds the crafted item's tooltip in it):
--   resultID   the first embedded line that carries a tooltipID is the crafted item's
--   spellID    the "Teaches you how to ..." line's spell: the recipe's own
--   reagentText the line after that one, "Name (qty), Name (qty), ..."
local function readTooltip(data)
    if type(data) ~= "table" or type(data.lines) ~= "table" then return nil end
    local resultID, spellID, reagentText
    for i, l in ipairs(data.lines) do
        if i > 1 and not resultID and plain(l.tooltipID) then resultID = plain(l.tooltipID) end
        local text = plain(l.leftText)
        if not spellID and type(text) == "string" and text:find("Teaches you how to", 1, true) then
            spellID = plain(l.spellID)
            local nextLine = data.lines[i + 1]
            reagentText = nextLine and plain(nextLine.leftText)
        end
    end
    return resultID, spellID, reagentText
end

-- Reagents { {itemID, qty}, ... } and whether every one could be identified, from the game's recipe
-- data when it answers for the spell.
local function schematicReagents(spellID)
    local T = C_TradeSkillUI
    if not (spellID and T and T.GetRecipeSchematic) then return nil end
    local ok, schem = pcall(T.GetRecipeSchematic, spellID, false)
    if not ok or type(schem) ~= "table" then return nil end
    local reagents = {}
    for _, slot in ipairs(schem.reagentSlotSchematics or {}) do
        local r = slot.reagents and slot.reagents[1]
        if r and r.itemID then reagents[#reagents + 1] = { r.itemID, slot.quantityRequired or 1 } end
    end
    if #reagents == 0 then return nil end
    return reagents, true
end

-- Otherwise from the tooltip's reagent line. A name becomes an item ID only if the game can look it up.
local function textReagents(text)
    if type(text) ~= "string" then return nil end
    local reagents, complete = {}, true
    for name, qty in text:gmatch("%s*([^,]-)%s*%((%d+)%)%s*,?") do
        local id = C_Item.GetItemInfoInstant(name)
        if not id and C_Item.GetItemInfo then
            local ok, _, link = pcall(C_Item.GetItemInfo, name)
            if ok and link then id = C_Item.GetItemInfoInstant(link) end
        end
        reagents[#reagents + 1] = { id, tonumber(qty), name }
        if not id then complete = false end
    end
    if #reagents == 0 then return nil end
    return reagents, complete
end

local function analyse(item, data)
    local itemID = C_Item.GetItemInfoInstant(item)
    if not itemID then return nil end
    if not (data and data.lines) and C_TooltipInfo and C_TooltipInfo.GetItemByID then
        data = C_TooltipInfo.GetItemByID(itemID)
    end
    local resultID, spellID, reagentText = readTooltip(data)
    if not resultID then return nil end
    local reagents, known = schematicReagents(spellID)
    if not reagents then reagents, known = textReagents(reagentText) end
    if not reagents then return nil end
    local cost, complete = 0, known
    for _, r in ipairs(reagents) do
        local p = r[1] and ahPrice(r[1])
        if p then cost = cost + p * r[2] else complete = false end
    end
    return { cost = cost, complete = complete, sell = ahPrice(resultID), resultID = resultID }
end

-- What the crafted item disenchants into: one line per possible result with its chance, quantity
-- range and Auctionator price (each), then the average value of a disenchant.
local EXCLUDED_SLOTS = { INVTYPE_BODY = true, INVTYPE_TABARD = true, INVTYPE_BAG = true, INVTYPE_QUIVER = true }
local function addDisenchant(tooltip, itemID)
    if not (itemID and ns.DisenchantResults and C_Item.GetItemInfo) then return end
    local _, _, quality, ilvl, _, _, _, _, equipLoc, _, _, classID = C_Item.GetItemInfo(itemID)
    if not (plain(quality) and plain(ilvl) and plain(classID)) or EXCLUDED_SLOTS[equipLoc or ""] then return end
    local results = ns.DisenchantResults(classID, quality, ilvl)
    if not results then return end
    tooltip:AddLine(" ")
    local value, partial = 0, false
    for _, r in ipairs(results) do
        local chance = (r.pct % 1 == 0) and ("%d%%"):format(r.pct) or ("%.1f%%"):format(r.pct)
        local qty = (r.min == r.max) and "" or (" (%d-%d)"):format(r.min, r.max)
        local price = ahPrice(r.id)
        tooltip:AddDoubleLine(("%s %s%s"):format(chance, r.name:lower(), qty),
            price and coins(price) or "no price", 0.8, 0.8, 0.8, price and 1 or 0.7, price and 1 or 0.7, price and 1 or 0.7)
        if price then value = value + price * r.pct / 100 * (r.min + r.max) / 2 else partial = true end
    end
    tooltip:AddDoubleLine("Disenchant value", coins(value) .. (partial and " +?" or ""), 1, 0.82, 0, 1, 1, 1)
    tooltip:AddLine(" ")
end

local function onItemTooltip(tooltip, data)
    if not Multitool:IsEnabled("RecipeValue") then return end
    if not tooltip or SKIP[tooltip:GetName() or ""] then return end
    -- The tooltip's own data first (auction house and addon tooltips don't always answer GetItem).
    local item = data and plain(data.id)
    if not item and tooltip.GetItem then
        local _, link, id = tooltip:GetItem()
        item = link or id
    end
    if not item then return end
    lastItem = item   -- whatever it is, so /mtrecipe can say what the hook saw
    local itemID, _, _, _, _, classID = C_Item.GetItemInfoInstant(item)
    if classID ~= RECIPE_CLASS then
        -- Any other item: disenchantable gear gets the odds and prices of what it breaks into.
        if itemID and pcall(addDisenchant, tooltip, itemID) then tooltip:Show() end
        return
    end
    local ok, r = pcall(analyse, item, data)
    if not ok or not r then return end
    tooltip:AddLine(" ")
    tooltip:AddDoubleLine("Craft cost", coins(r.cost) .. (r.complete and "" or " +?"), 1, 0.82, 0, 1, 1, 1)
    -- What a vendor pays for the crafted item (the pattern's own price is already in the tooltip).
    local vendor = r.resultID and select(11, C_Item.GetItemInfo(r.resultID))
    if plain(vendor) then
        tooltip:AddDoubleLine("Vendor sale", vendor > 0 and coins(vendor) or "none", 1, 0.82, 0,
            vendor > 0 and 1 or 0.7, vendor > 0 and 1 or 0.7, vendor > 0 and 1 or 0.7)
    end
    if r.sell then
        local listed = ahListed(r.resultID)
        tooltip:AddDoubleLine(listed and ("Sells for (AH) (%d currently listed)"):format(listed) or "Sells for (AH)",
            coins(r.sell), 1, 0.82, 0, 1, 1, 1)
        addDisenchant(tooltip, r.resultID)
        -- The cut is shown on its own line; neither it nor the profit below counts it in.
        tooltip:AddDoubleLine("AH cut (5%)", coins(r.sell * 0.05), 1, 0.82, 0, 0.7, 0.7, 0.7)
        local profit = r.sell - r.cost
        local g = profit >= 0
        tooltip:AddDoubleLine("Profit", (g and "" or "-") .. coins(math.abs(profit)),
            1, 0.82, 0, g and 0.25 or 1, g and 1 or 0.35, g and 0.35 or 0.35)
    else
        tooltip:AddDoubleLine("Sells for (AH)", "no price", 1, 0.82, 0, 0.7, 0.7, 0.7)
        addDisenchant(tooltip, r.resultID)
    end
    tooltip:Show()
end

function RecipeValue:OnInit()
    if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum.TooltipDataType then
        TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, onItemTooltip)
    else
        for _, tip in ipairs({ GameTooltip, ItemRefTooltip }) do
            tip:HookScript("OnTooltipSetItem", onItemTooltip)
        end
    end
end

-- /mtrecipe: what the game reports for the last recipe hovered (or the link typed after the command).
SLASH_MTRECIPE1 = "/mtrecipe"
SlashCmdList["MTRECIPE"] = function(input)
    local lines = {}
    local function P(m) lines[#lines + 1] = tostring(m) end
    local ok, err = pcall(function()
        local item = (input or ""):match("|c.-|r") or tonumber((input or ""):match("%d+")) or lastItem
        if not item then P("hover any item first, or /mtrecipe <item id or link>") return end
        local itemID, _, _, _, _, classID, subClassID = C_Item.GetItemInfoInstant(item)
        P(("item %s id=%s class=%s/%s"):format(tostring(item), tostring(itemID), tostring(classID), tostring(subClassID)))
        P("Auctionator API: " .. tostring(Auctionator and Auctionator.API and Auctionator.API.v1 and "present" or "missing"))
        local data = C_TooltipInfo and C_TooltipInfo.GetItemByID and C_TooltipInfo.GetItemByID(itemID)
        local resultID, spellID, reagentText = readTooltip(data)
        P(("from tooltip: result=%s recipeSpell=%s"):format(tostring(resultID), tostring(spellID)))
        P("reagent line: " .. tostring(reagentText))
        local fromSchem = schematicReagents(spellID)
        P("schematic reagents: " .. (fromSchem and #fromSchem or "none"))
        local reagents = fromSchem or textReagents(reagentText) or {}
        for _, r in ipairs(reagents) do
            P(("  reagent id=%s x%s name=%s price=%s"):format(tostring(r[1]), tostring(r[2]), tostring(r[3]), tostring(r[1] and ahPrice(r[1]))))
        end
        P("result AH price: " .. tostring(resultID and ahPrice(resultID)))
        if resultID and C_Item.GetItemInfo then
            local _, _, quality, ilvl, minLevel, _, _, _, equipLoc, _, _, classID = C_Item.GetItemInfo(resultID)
            P(("result item: quality=%s ilvl=%s requiredLevel=%s class=%s slot=%s"):format(
                tostring(quality), tostring(ilvl), tostring(minLevel), tostring(classID), tostring(equipLoc)))
            for _, r in ipairs(ns.DisenchantResults and ns.DisenchantResults(classID, quality, ilvl) or {}) do
                P(("  disenchant: %s%% %s x%d-%d"):format(r.pct, r.name, r.min, r.max))
            end
        end
        if C_TooltipInfo and C_TooltipInfo.GetItemByID then
            local data = C_TooltipInfo.GetItemByID(itemID)
            P("-- tooltip lines")
            for i, l in ipairs(data and data.lines or {}) do
                local t = plain(l.leftText)
                P(("%d: %s"):format(i, tostring(t)))
                for k, v in pairs(l) do
                    if k ~= "leftText" and k ~= "leftColor" and k ~= "rightColor" and k ~= "type" and k ~= "wrapText" then
                        P(("     .%s = %s"):format(k, tostring(plain(v))))
                    end
                end
            end
        end
    end)
    if not ok then P("error: " .. tostring(err)) end
    Multitool.ShowCopy(table.concat(lines, "\n"))
end

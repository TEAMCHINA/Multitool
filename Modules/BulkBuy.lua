-- BulkBuy: shift-click an item at a vendor to buy any amount, not just one stack.
-- Blizzard's split box is replaced by a quantity popup; the purchase is made in stack-sized
-- chunks (the most one purchase can be), a moment apart.
-- Items sold in bundles (e.g. 5 per purchase) are bought in whole bundles. Items costing currency
-- or other items are supported too (affordability is checked against what you hold).
local _, ns = ...
local Multitool = ns.Multitool

local BulkBuy = Multitool:RegisterModule("BulkBuy", {
    desc = "Shift-click a vendor item to buy any amount, across multiple stacks.",
})

local POPUP = "MULTITOOL_BULKBUY"

-- name, price, stackCount (items per purchase), hasExtendedCost. Newer clients moved this to
-- C_MerchantFrame.GetItemInfo, which returns a table.
local function itemInfo(index)
    if C_MerchantFrame and C_MerchantFrame.GetItemInfo then
        local info = C_MerchantFrame.GetItemInfo(index)
        if not info then return nil end
        return info.name, info.price, info.stackCount, info.hasExtendedCost
    end
    local name, _, price, stackCount, _, _, _, extendedCost = GetMerchantItemInfo(index)
    return name, price, stackCount, extendedCost
end
local INTERVAL = 0.25
local queue, ticker = {}, nil

local function stop()
    if ticker then ticker:Cancel() ticker = nil end
    wipe(queue)
end

local function buy(index, total, bundle)
    stop()
    bundle = bundle or 1
    local name = itemInfo(index)
    -- Most one purchase can be: a whole stack, in whole bundles.
    local chunk = math.max(bundle, math.floor(GetMerchantItemMaxStack(index) / bundle) * bundle)
    local left = total
    while left > 0 do
        local n = math.min(left, chunk)
        queue[#queue + 1] = n
        left = left - n
    end
    Multitool.Print(("buying %d x %s"):format(total, tostring(name)))
    ticker = C_Timer.NewTicker(INTERVAL, function()
        local n = table.remove(queue, 1)
        -- The vendor list can change under us (closed, or a different page); check it's the same item.
        if not n or not MerchantFrame:IsShown() or itemInfo(index) ~= name then
            stop()
            return
        end
        BuyMerchantItem(index, n)
        if #queue == 0 then stop() end
    end)
end

-- Copper as "1g 2s 3c" (with coin icons where the client can). Newer clients moved the coin
-- formatter into C_CurrencyInfo, so try each place.
local function coinText(copper)
    local f = (C_CurrencyInfo and C_CurrencyInfo.GetCoinTextureString) or GetCoinTextureString or GetMoneyString
    if f then return f(copper) end
    return ("%dg %ds %dc"):format(math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100)
end

-- What a purchase costs besides gold: currencies and items, as {value, link, name}.
local function costEntries(index)
    local list = {}
    if not GetMerchantItemCostInfo then return list end
    for i = 1, (GetMerchantItemCostInfo(index) or 0) do
        local _, value, link, name = GetMerchantItemCostItem(index, i)
        if value and value > 0 then list[#list + 1] = { value = value, link = link, name = name } end
    end
    return list
end

-- How many of a cost entry you hold (nil when unknown).
local function owned(c)
    if not c.link then return nil end
    if c.link:find("currency:", 1, true) then
        local info = C_CurrencyInfo and C_CurrencyInfo.GetCurrencyInfoFromLink
            and C_CurrencyInfo.GetCurrencyInfoFromLink(c.link)
        return info and info.quantity
    end
    local f = (C_Item and C_Item.GetItemCount) or GetItemCount
    return f(c.link, false, false, true)
end

-- Most purchases (bundles) you can afford right now.
local function affordableBundles(data)
    local n = math.huge
    if data.price > 0 then n = math.floor(GetMoney() / data.price) end
    for _, c in ipairs(data.costs) do
        local o = owned(c)
        if o then n = math.min(n, math.floor(o / c.value)) end
    end
    return n
end

local function costText(data, bundles)
    local parts = {}
    if data.price > 0 then parts[#parts + 1] = coinText(bundles * data.price) end
    for _, c in ipairs(data.costs) do
        parts[#parts + 1] = ("%d x %s"):format(bundles * c.value, c.link or c.name or "?")
    end
    return #parts > 0 and table.concat(parts, ", ") or "free"
end

-- Second half of the popup's text: price each, stack size, and what the amount typed will cost
-- (red when you can't afford it). The popup has the same number of lines whatever is typed, so it
-- never needs to resize.
-- Items sold in bundles ("5 per purchase") can only be bought in whole bundles. Rounds up, so you
-- always get at least what you asked for (7 of a 5-bundle item buys 10).
local function wholeBundles(data, qty)
    local b = data.bundle or 1
    qty = tonumber(qty) or 0
    if qty < 1 then return 0 end
    return math.ceil(qty / b) * b
end

local function detailText(data, qty)
    local count = wholeBundles(data, qty)
    local bundles = count / (data.bundle or 1)
    local cost = costText(data, bundles)
    if bundles > affordableBundles(data) then cost = "|cffff4040" .. cost .. " (can't afford)|r" end
    local b = data.bundle or 1
    local each = b > 1 and ("%s per %d"):format(costText(data, 1), b) or (costText(data, 1) .. " each")
    local stacks = data.maxStack > 1 and (", stacks of %d"):format(data.maxStack) or ""
    return ("(%s%s)\nBuying %d - Total: %s"):format(each, stacks, count, cost)
end

local function getEditBox(dialog)
    return dialog.editBox or dialog.EditBox or (dialog.GetEditBox and dialog:GetEditBox())
end

local function accept(data, text)
    local count = wholeBundles(data, text)
    if count < 1 then return end
    local bundle = data.bundle or 1
    local affordable = affordableBundles(data) * bundle
    if count > affordable then
        Multitool.Print(("can only afford %d"):format(affordable))
        count = affordable
    end
    if count > 0 then buy(data.index, count, bundle) end
end

StaticPopupDialogs[POPUP] = {
    text = "Buy how many %s?\n%s",
    button1 = PURCHASE or "Purchase",
    button2 = CANCEL,
    hasEditBox = true,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
    OnShow = function(self, data)
        local eb = getEditBox(self)
        if eb then
            eb.mtData = data
            if not eb.mtSnap then
                eb.mtSnap = true
                -- Leaving the box turns what's typed into what will really be bought.
                eb:HookScript("OnEditFocusLost", function(box)
                    local d = box.mtData
                    if not (d and box:IsVisible()) then return end
                    local n = wholeBundles(d, box:GetText())
                    if n > 0 then box:SetText(tostring(n)) end
                end)
            end
            eb:SetNumeric(true)
            eb:SetText(tostring(data.maxStack))
            eb:HighlightText()
            eb:SetFocus()
        end
    end,
    OnAccept = function(self, data)
        local eb = getEditBox(self)
        accept(data, eb and eb:GetText())
    end,
    -- Keep the total in step with what's typed.
    EditBoxOnTextChanged = function(self, data)
        local dialog = self:GetParent()
        local region = dialog and (dialog.text or dialog.Text)
        if not (region and data and data.link) then return end
        region:SetText(("Buy how many %s?\n%s"):format(data.link, detailText(data, self:GetText())))
    end,
    EditBoxOnEnterPressed = function(self, data)
        accept(data, self:GetText())
        StaticPopup_Hide(POPUP)
    end,
    EditBoxOnEscapePressed = function()
        StaticPopup_Hide(POPUP)
    end,
}

-- /mtbb turns on a trace of each shift-click; it collects in the copy window (Multitool.ShowCopy).
local tracing = false
local traceLines = {}
local traceTimer
local function dbg(msg)
    if not tracing then return end
    traceLines[#traceLines + 1] = ("%s %s"):format(date("%H:%M:%S"), tostring(msg))
    if traceTimer then traceTimer:Cancel() end
    -- One refresh once the click has finished, not one per line.
    traceTimer = C_Timer.NewTimer(0.3, function()
        traceTimer = nil
        Multitool.ShowCopy(table.concat(traceLines, "\n"))
    end)
end

-- Replace Blizzard's one-stack split window with ours for a merchant item button.
local function takeUnsafe(button, via)
    if not Multitool:IsEnabled("BulkBuy") then return end
    local index = button:GetID()
    local name, price, stackCount, extendedCost = itemInfo(index)
    local maxStack = (GetMerchantItemMaxStack and GetMerchantItemMaxStack(index)) or 1
    dbg(("%s: slot %s name=%s price=%s bundle=%s extended=%s maxStack=%s"):format(via, tostring(index),
        tostring(name), tostring(price), tostring(stackCount), tostring(extendedCost), tostring(maxStack)))
    local costs = costEntries(index)
    if not name or not price or (price <= 0 and #costs == 0) then
        dbg("left to Blizzard")
        return
    end
    if StackSplitFrame and StackSplitFrame:IsShown() then StackSplitFrame:Hide() end
    local link = GetMerchantItemLink(index) or name
    -- StaticPopup_Show(which, text_arg1, text_arg2, data): only two text arguments.
    local data = { index = index, maxStack = maxStack, bundle = math.max(stackCount or 1, 1),
        price = price, costs = costs, link = link }
    local dialog = StaticPopup_Show(POPUP, link, detailText(data, maxStack), data)
    dbg("popup shown: " .. tostring(dialog ~= nil))
end

local function take(button, via)
    local ok, err = pcall(takeUnsafe, button, via)
    if not ok then dbg("ERROR: " .. tostring(err)) end
end

local function isMerchantButton(frame)
    local name = frame and frame.GetName and frame:GetName()
    return name and name:match("^MerchantItem%d+ItemButton$") and true or false
end

-- Hooked on the split window opening for a merchant item button. (Hooking the buttons' own click
-- script isn't possible on this client: they have no OnModifiedClick script to hook.)
local hooked = 0
local function hookSplitWindow()
    if hooked == 0 and StackSplitFrame and StackSplitFrame.OpenStackSplitFrame then
        hooked = 1
        hooksecurefunc(StackSplitFrame, "OpenStackSplitFrame", function(_, _, parent)
            dbg("split window opened by " .. tostring(parent and parent.GetName and parent:GetName()))
            if isMerchantButton(parent) then take(parent, "split window") end
        end)
    end
end

-- Non-stackable items (max stack 1) never open the split window, so catch the shift-click itself.
local clickHooked = false
local function hookModifiedClick()
    if clickHooked then return end
    if not MerchantItemButton_OnModifiedClick then dbg("MerchantItemButton_OnModifiedClick missing") return end
    clickHooked = true
    hooksecurefunc("MerchantItemButton_OnModifiedClick", function(button)
        dbg(("modified click: %s merchant=%s splitmod=%s"):format(tostring(button and button.GetName and button:GetName()),
            tostring(isMerchantButton(button)), tostring(IsModifiedClick("SPLITSTACK"))))
        if not isMerchantButton(button) or not IsModifiedClick("SPLITSTACK") then return end
        local max = GetMerchantItemMaxStack and GetMerchantItemMaxStack(button:GetID()) or 1
        if max <= 1 then take(button, "shift-click") end
    end)
end

function BulkBuy:OnInit()
    hookSplitWindow()
    hookModifiedClick()
    local f = CreateFrame("Frame")
    f:RegisterEvent("MERCHANT_SHOW")
    f:RegisterEvent("MERCHANT_CLOSED")
    f:SetScript("OnEvent", function(_, event)
        if event == "MERCHANT_SHOW" then
            hookSplitWindow() -- in case it was made late
        else
            stop()
            StaticPopup_Hide(POPUP)
        end
    end)
end

function BulkBuy:OnEnable()
    if hooked == 0 then
        Multitool.Print("BulkBuy: StackSplitFrame.OpenStackSplitFrame not found on this client")
    end
end

-- /mtbb: toggle a chat trace of what happens on a shift-click at a vendor.
SLASH_MTBB1 = "/mtbb"
SlashCmdList["MTBB"] = function()
    tracing = not tracing
    wipe(traceLines)
    Multitool.Print("BulkBuy trace " .. (tracing and "on: shift-click a vendor item" or "off")
        .. (" (hooks: %d)"):format(hooked))
end

function BulkBuy:OnDisable()
    stop()
end

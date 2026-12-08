-- AHWatcher: while the auction house is open, searches it every so often for one item and sounds a
-- warning (big red text + klaxon) when it's listed at or below your price. The panel sits to the
-- right of the auction house on the Buy tab: item name, max price (gold, decimals allowed), how
-- often to search with a random +/- jitter (12.5 +/- 2.5 = every 10 to 15 seconds), and
-- Start/Stop. Watching carries on while the auction house is open, whichever tab is showing, and
-- stops for good when it closes: reopening it never starts a search by itself.
-- Note: the search uses the same browse query as the Buy tab, so each scan replaces what the Buy
-- tab's list is showing.
local _, ns = ...
local Multitool = ns.Multitool

local AHWatcher = Multitool:RegisterModule("AHWatcher", {
    desc = "Searches the auction house periodically and warns when an item is listed under a price.",
    defaults = { item = "", maxPrice = 0, interval = 60, jitter = 0, watching = false },
})

local MIN_INTERVAL = 10 -- seconds between searches, at the least; the auction house throttles anyway
local panel, timer
local ahOpen = false
local pending = false     -- our query is out; the next results are ours
local lastAlerted         -- lowest price already warned about, so the same listing doesn't repeat

local function S() return AHWatcher.settings end

local function money(copper)
    return GetMoneyString and GetMoneyString(copper, true) or (("%.2fg"):format(copper / 10000))
end

local function setStatus(text)
    if panel then panel.status:SetText(text) end
end

---------------------------------------------------------------------------
-- Scanning
---------------------------------------------------------------------------
local function resultName(r)
    local info = C_AuctionHouse.GetItemKeyInfo and C_AuctionHouse.GetItemKeyInfo(r.itemKey)
    if info and info.itemName then return info.itemName end
    local getInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    return getInfo and getInfo(r.itemKey.itemID)
end

local function processResults()
    pending = false
    local want = S().item:lower()
    local lowest
    for _, r in ipairs(C_AuctionHouse.GetBrowseResults() or {}) do
        local name = resultName(r)
        if name and name:lower() == want and r.minPrice and r.minPrice > 0 then
            if not lowest or r.minPrice < lowest then lowest = r.minPrice end
        end
    end
    local when = date("%H:%M:%S")
    if not lowest then
        setStatus(("%s: none listed"):format(when))
        return
    end
    setStatus(("%s: lowest %s"):format(when, money(lowest)))
    if lowest <= S().maxPrice and (not lastAlerted or lowest < lastAlerted) then
        lastAlerted = lowest
        Multitool.Warn(("%s: %s"):format(S().item:upper(), money(lowest)))
        Multitool.Print(("AHWatcher: %s listed at %s"):format(S().item, money(lowest)))
    end
end

local function scan()
    if not (ahOpen and S().watching and S().item ~= "") then return end
    if C_AuctionHouse.IsThrottledMessageSystemReady and not C_AuctionHouse.IsThrottledMessageSystemReady() then
        C_Timer.After(2, scan) -- busy (another search in flight): try again shortly
        return
    end
    pending = true
    C_AuctionHouse.SendBrowseQuery({
        searchString = S().item,
        sorts = { { sortOrder = Enum.AuctionHouseSortOrder.Price, reverseSort = false } },
        filters = {},
        itemClassFilters = {},
    })
end

local function stopTimer()
    if timer then timer:Cancel() timer = nil end
end

local function running()
    return ahOpen and S().watching and Multitool:IsEnabled("AHWatcher")
end

-- Each wait is the interval plus a random amount within +/- jitter, so searches aren't regular.
local scheduleNext
local function tick()
    timer = nil
    if not running() then return end
    scan()
    scheduleNext()
end
function scheduleNext()
    local s = S()
    local delay = s.interval + (math.random() * 2 - 1) * s.jitter
    timer = C_Timer.NewTimer(math.max(MIN_INTERVAL, delay), tick)
end

local function restartTimer()
    stopTimer()
    if running() then
        scan()
        scheduleNext()
    end
end

---------------------------------------------------------------------------
-- Panel
---------------------------------------------------------------------------
local function readInputs()
    local s = S()
    s.item = strtrim(panel.item:GetText() or "")
    s.maxPrice = math.floor((tonumber(panel.price:GetText()) or 0) * 10000 + 0.5)
    s.interval = math.max(MIN_INTERVAL, tonumber(panel.interval:GetText()) or s.interval)
    s.jitter = math.min(s.interval, math.max(0, tonumber(panel.jitter:GetText()) or s.jitter))
    panel.interval:SetText(tostring(s.interval))
    panel.jitter:SetText(tostring(s.jitter))
end

local function refreshButton()
    panel.toggle:SetText(S().watching and "Stop" or "Start")
end

local function label(parent, text, anchor, y)
    local fs = parent:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    fs:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, y)
    fs:SetText(text)
    return fs
end

local function input(parent, anchor, width, numeric)
    local eb = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
    eb:SetSize(width, 20)
    eb:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 6, -2)
    eb:SetAutoFocus(false)
    if numeric then eb:SetNumeric(true) end
    eb:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    eb:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    eb:SetScript("OnEditFocusLost", function(self)
        self:HighlightText(0, 0) -- an edit box keeps its selection drawn after losing focus
        readInputs()
    end)
    return eb
end

local function buildPanel()
    local f = CreateFrame("Frame", "MultitoolAHWatcher", AuctionHouseFrame, "BackdropTemplate")
    f:SetSize(220, 230)
    f:SetPoint("TOPLEFT", AuctionHouseFrame, "TOPRIGHT", 4, 0)
    f:SetBackdrop({ bgFile = "Interface/Buttons/WHITE8x8", edgeFile = "Interface/Tooltips/UI-Tooltip-Border",
        edgeSize = 12, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
    f:SetBackdropColor(0.05, 0.05, 0.05, 0.92)
    f:EnableMouse(true)

    local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOPLEFT", 12, -12)
    title:SetText("AH Watcher")

    local l1 = label(f, "Item name", title, -10)
    f.item = input(f, l1, 190)
    local l2 = label(f, "Alert at or below (gold)", f.item, -8)
    l2:SetPoint("TOPLEFT", f.item, "BOTTOMLEFT", -6, -8)
    f.price = input(f, l2, 90)
    local l3 = label(f, "Search every (seconds)", f.price, -8)
    l3:SetPoint("TOPLEFT", f.price, "BOTTOMLEFT", -6, -8)
    f.interval = input(f, l3, 60)
    -- Same line: [interval] +/- [jitter]
    local pm = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    pm:SetPoint("LEFT", f.interval, "RIGHT", 6, 0)
    pm:SetText("+/-")
    f.jitter = input(f, pm, 60)
    f.jitter:ClearAllPoints()
    f.jitter:SetPoint("LEFT", pm, "RIGHT", 10, 0)

    -- Tab / Shift-Tab move between the boxes, wrapping around.
    local order = { f.item, f.price, f.interval, f.jitter }
    for i, eb in ipairs(order) do
        eb:SetScript("OnTabPressed", function()
            local step = IsShiftKeyDown() and -1 or 1
            local nextBox = order[(i - 1 + step) % #order + 1]
            eb:ClearFocus()
            nextBox:SetFocus()
            nextBox:HighlightText()
        end)
    end

    f.toggle = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    f.toggle:SetSize(90, 22)
    f.toggle:SetPoint("TOPLEFT", f.interval, "BOTTOMLEFT", -6, -12)
    f.toggle:SetScript("OnClick", function()
        readInputs()
        local s = S()
        if not s.watching and (s.item == "" or s.maxPrice <= 0) then
            setStatus("Enter an item name and a price.")
            return
        end
        s.watching = not s.watching
        lastAlerted = nil
        refreshButton()
        setStatus(s.watching and "Watching..." or "Stopped.")
        restartTimer()
    end)

    f.status = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.status:SetPoint("TOPLEFT", f.toggle, "BOTTOMLEFT", 0, -8)
    f.status:SetPoint("RIGHT", f, "RIGHT", -12, 0)
    f.status:SetJustifyH("LEFT")
    f.status:SetText(S().watching and "Watching..." or "")

    local s = S()
    f.item:SetText(s.item)
    f.price:SetText(s.maxPrice > 0 and tostring(s.maxPrice / 10000) or "")
    f.interval:SetText(tostring(s.interval))
    f.jitter:SetText(tostring(s.jitter))
    panel = f
    refreshButton()
end

-- Shown on the Buy tab only (the browse list and its item/commodity pages).
local function updatePanel()
    if not panel then return end
    local show = Multitool:IsEnabled("AHWatcher") and AuctionHouseFrame:IsShown()
    if show then
        local mode = AuctionHouseFrame.GetDisplayMode and AuctionHouseFrame:GetDisplayMode()
        local M = AuctionHouseFrameDisplayMode
        if M and mode then
            show = mode == M.Buy or mode == M.ItemBuy or mode == M.CommoditiesBuy
        elseif PanelTemplates_GetSelectedTab then
            show = PanelTemplates_GetSelectedTab(AuctionHouseFrame) == 1
        end
    end
    panel:SetShown(show)
end

local function setup()
    if panel or not AuctionHouseFrame then return end
    buildPanel()
    if AuctionHouseFrame.SetDisplayMode then
        hooksecurefunc(AuctionHouseFrame, "SetDisplayMode", updatePanel)
    end
    AuctionHouseFrame:HookScript("OnShow", updatePanel)
    updatePanel()
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------
local events = CreateFrame("Frame")
events:SetScript("OnEvent", function(_, event)
    if event == "AUCTION_HOUSE_SHOW" then
        ahOpen = true
        -- Blizzard's auction house UI may only be loading in response to this same event.
        C_Timer.After(0, function()
            setup()
            updatePanel()
        end)
    elseif event == "AUCTION_HOUSE_CLOSED" then
        ahOpen = false
        pending = false
        stopTimer()
        if S().watching then
            S().watching = false
            if panel then
                refreshButton()
                setStatus("Stopped (auction house closed).")
            end
        end
    elseif event == "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED" then
        if pending then processResults() end
    elseif event == "AUCTION_HOUSE_BROWSE_FAILURE" then
        if pending then
            pending = false
            setStatus("Search failed; will retry.")
        end
    end
end)

function AHWatcher:OnInit()
    self.settings.watching = false -- never resume a search from a previous session
    Multitool:WhenLoaded("Blizzard_AuctionHouseUI", setup)
end

function AHWatcher:OnEnable()
    for _, e in ipairs({ "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED",
        "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED", "AUCTION_HOUSE_BROWSE_FAILURE" }) do
        events:RegisterEvent(e)
    end
    updatePanel()
end

function AHWatcher:OnDisable()
    events:UnregisterAllEvents()
    stopTimer()
    pending = false
    updatePanel()
end

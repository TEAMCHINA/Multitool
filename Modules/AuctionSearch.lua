-- AuctionSearch: type part of an item name ("flurry axe") and see what Auctionator has for it: lowest
-- price at the last scan, 3 and 7 day averages, how many were listed and how old the data is.
-- Open with /mtah [text] or the key binding (Key Bindings > AddOns > Multitool).
-- Auctionator's database holds no names, only item IDs and prices, so names are resolved through
-- the game's item cache (in slices over several frames, only once the window is first opened).
-- The database table is Auctionator internals, so everything touching it is guarded.
local _, ns = ...
local Multitool = ns.Multitool

local AuctionSearch = Multitool:RegisterModule("AuctionSearch", {
    desc = "Search Auctionator's price data by item name (/mtah or key binding).",
})

local MAX_RESULTS, ROW_H = 60, 22
local SLICE = 300           -- keys indexed per frame
local REQUEST_SLICE = 60    -- uncached item names requested per frame

local entries     -- { { key=, id=, suffix=, name=, lower= } ... } once built
local names = {}  -- itemID -> name (nil until the game knows it)
local pending = {} -- itemID -> true, waiting for the game to send the name
local frame

local function auctionDB()
    local a = Auctionator
    return a and a.Database and a.Database.db
end

local function today()
    local c = Auctionator and Auctionator.Constants and Auctionator.Constants.SCAN_DAY_0
    return c and math.floor((time() - c) / 86400)
end

local function coins(c)
    if not c then return "-" end
    if GetCoinTextureString then return GetCoinTextureString(math.floor(c + 0.5)) end
    return ("%dg %ds %dc"):format(c / 10000, (c / 100) % 100, c % 100)
end

local function nameOf(id)
    local n = names[id]
    if n then return n end
    n = C_Item.GetItemNameByID and C_Item.GetItemNameByID(id)
    if type(n) == "string" and n ~= "" then names[id] = n return n end
end

-- "gr:<id>:<suffixIndex>" (this client's gear key), "g:<id>:<ilvl>" and plain "<id>".
-- Pets ("p:") are skipped.
local function parseKey(key)
    local id = key:match("^(%d+)$")
    if id then return tonumber(id) end
    local gid, idx = key:match("^gr:(%d+):(%d+)$")
    if gid then
        local labels = Auctionator.Utilities and Auctionator.Utilities.SuffixLabels
        return tonumber(gid), labels and labels[tonumber(idx)]
    end
    local lid, ilvl = key:match("^g:(%d+):(%d+)$")
    if lid then return tonumber(lid), nil, tonumber(ilvl) end
end

local indexing, built = false, false
local onIndexProgress

local function buildIndex()
    if indexing or built then return end
    local db = auctionDB()
    if not db then return end
    indexing = true
    local keys = {}
    for key in pairs(db) do keys[#keys + 1] = key end   -- snapshot: Auctionator may add keys while we slice
    entries = {}
    local i, requested = 1, {}
    local worker = CreateFrame("Frame")
    worker:SetScript("OnUpdate", function(self)
        local stop = math.min(i + SLICE - 1, #keys)
        for n = i, stop do
            local key = keys[n]
            if type(key) == "string" then
                local id, suffix, ilvl = parseKey(key)
                if id then entries[#entries + 1] = { key = key, id = id, suffix = suffix, ilvl = ilvl } end
            end
        end
        i = stop + 1
        if i > #keys then
            self:SetScript("OnUpdate", nil)
            -- Second phase: names. Cached ones now, the rest requested a slice at a time.
            local todo, t = {}, 1
            for _, e in ipairs(entries) do
                if not nameOf(e.id) and not requested[e.id] then requested[e.id] = true todo[#todo + 1] = e.id end
            end
            local fetch = CreateFrame("Frame")
            fetch:SetScript("OnUpdate", function(f2)
                local last = math.min(t + REQUEST_SLICE - 1, #todo)
                for n = t, last do
                    pending[todo[n]] = true
                    if C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(todo[n]) end
                end
                t = last + 1
                if t > #todo then f2:SetScript("OnUpdate", nil) end
            end)
            built, indexing = true, false
        end
        if onIndexProgress then onIndexProgress() end
    end)
end

-- 3 and 7 day averages from Auctionator's per-day low (or, when it only kept one, high) prices.
local function average(rec, days, nowDay)
    if not (rec and rec.h and nowDay) then return nil end
    local total, count = 0, 0
    for d = nowDay - days + 1, nowDay do
        local k = tostring(d)
        local p = (rec.l and rec.l[k]) or rec.h[k]
        if p then total = total + p count = count + 1 end
    end
    if count > 0 then return math.floor(total / count) end
end

local function latestAvailable(rec)
    if not (rec and rec.a) then return nil end
    local bestDay, val
    for day, n in pairs(rec.a) do
        local d = tonumber(day)
        if d and (not bestDay or d > bestDay) then bestDay, val = d, n end
    end
    return val
end

local function ageDays(rec, nowDay)
    if not (rec and rec.h and nowDay) then return nil end
    local newest
    for day in pairs(rec.h) do
        local d = tonumber(day)
        if d and (not newest or d > newest) then newest = d end
    end
    return newest and (nowDay - newest)
end

local function search(text)
    local results = {}
    local db = auctionDB()
    if not (db and entries) then return results end
    local tokens = {}
    for w in (text or ""):lower():gmatch("%S+") do tokens[#tokens + 1] = w end
    if #tokens == 0 then return results end
    local nowDay = today()
    for _, e in ipairs(entries) do
        local base = nameOf(e.id)
        if base then
            local full = e.suffix and (base .. " " .. e.suffix) or base
            local lower = full:lower()
            local ok = true
            for _, w in ipairs(tokens) do
                if not lower:find(w, 1, true) then ok = false break end
            end
            if ok then
                local rec = db[e.key]
                results[#results + 1] = {
                    id = e.id, name = full, ilvl = e.ilvl,
                    price = rec and rec.m, avg3 = average(rec, 3, nowDay), avg7 = average(rec, 7, nowDay),
                    listed = latestAvailable(rec), age = ageDays(rec, nowDay),
                }
            end
        end
    end
    table.sort(results, function(a, b)
        if a.name ~= b.name then return a.name < b.name end
        return (a.price or 0) < (b.price or 0)
    end)
    return results
end

-- Quality can lag behind the name: the game may know an item's name before the rest of its data.
-- Try both sources; when neither has it, ask for the item and refresh when it arrives (white until then).
local qualities = {}
local function qualityOf(id)
    local q = qualities[id]
    if q then return q end
    q = C_Item.GetItemQualityByID and C_Item.GetItemQualityByID(id)
    if not q and C_Item.GetItemInfo then q = select(3, C_Item.GetItemInfo(id)) end
    if type(q) == "number" then qualities[id] = q return q end
    if C_Item.RequestLoadItemDataByID and not pending[id] then
        pending[id] = true
        C_Item.RequestLoadItemDataByID(id)
    end
end

local function qualityColor(id)
    local q = qualityOf(id)
    local c = q and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q]
    if c then return c.r, c.g, c.b end
    return 1, 1, 1
end

local function build()
    local f = CreateFrame("Frame", "MultitoolAuctionSearch", UIParent, "BasicFrameTemplateWithInset")
    f:SetSize(720, 440)
    f:SetPoint("CENTER")
    f:SetFrameStrata("DIALOG")
    f:SetMovable(true) f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    f.TitleText:SetText("Auction search")
    tinsert(UISpecialFrames, "MultitoolAuctionSearch")

    local box = CreateFrame("EditBox", nil, f, "InputBoxTemplate")
    box:SetSize(300, 22)
    box:SetPoint("TOPLEFT", f.InsetBg, "TOPLEFT", 14, -8)
    box:SetAutoFocus(false)
    box:SetScript("OnEscapePressed", function(s) s:ClearFocus() end)
    f.box = box

    f.status = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.status:SetPoint("LEFT", box, "RIGHT", 12, 0)
    f.status:SetTextColor(0.7, 0.7, 0.7)

    -- Column headers
    local COLS = { price = 300, avg3 = 395, avg7 = 490, listed = 585 }
    local head = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    head:SetPoint("TOPLEFT", f.InsetBg, "TOPLEFT", 10, -36)
    head:SetText("Item")
    for key, label in pairs({ price = "Last scan", avg3 = "3d avg", avg7 = "7d avg", listed = "Listed / age" }) do
        local h = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        h:SetPoint("TOPLEFT", f.InsetBg, "TOPLEFT", 10 + COLS[key], -36)
        h:SetText(label)
    end

    local scroll = CreateFrame("ScrollFrame", nil, f, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", f.InsetBg, "TOPLEFT", 6, -52)
    scroll:SetPoint("BOTTOMRIGHT", f.InsetBg, "BOTTOMRIGHT", -28, 6)
    local body = CreateFrame("Frame", nil, scroll)
    body:SetSize(670, 10)
    scroll:SetScrollChild(body)

    local rows = {}
    local function row(i)
        local b = rows[i]
        if b then return b end
        b = CreateFrame("Button", nil, body)
        b:SetSize(670, ROW_H)
        b:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
        b.icon = b:CreateTexture(nil, "ARTWORK")
        b.icon:SetSize(ROW_H - 2, ROW_H - 2)
        b.icon:SetPoint("LEFT", 2, 0)
        b.name = b:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        b.name:SetPoint("LEFT", b.icon, "RIGHT", 4, 0)
        b.name:SetWidth(260) b.name:SetJustifyH("LEFT") b.name:SetWordWrap(false)
        for key, x in pairs(COLS) do
            local fs = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            fs:SetPoint("LEFT", b, "LEFT", x - 4, 0)
            fs:SetJustifyH("LEFT") fs:SetWidth(90) fs:SetWordWrap(false)
            b[key] = fs
        end
        b:SetHighlightTexture("Interface/QuestFrame/UI-QuestTitleHighlight")
        b:SetScript("OnEnter", function(s)
            if not s.id then return end
            GameTooltip:SetOwner(s, "ANCHOR_RIGHT")
            GameTooltip:SetItemByID(s.id)
            GameTooltip:Show()
        end)
        b:SetScript("OnLeave", function() GameTooltip:Hide() end)
        b:SetScript("OnClick", function(s)
            if s.id and IsModifiedClick("CHATLINK") then
                local _, link = C_Item.GetItemInfo(s.id)
                if link then ChatEdit_InsertLink(link) end
            end
        end)
        rows[i] = b
        return b
    end

    function f.refresh()
        local text = box:GetText()
        local results = search(text)
        local shown = math.min(#results, MAX_RESULTS)
        for i = 1, shown do
            local r, b = results[i], row(i)
            b.id = r.id
            b.icon:SetTexture(C_Item.GetItemIconByID and C_Item.GetItemIconByID(r.id))
            b.name:SetText(r.ilvl and ("%s (ilvl %d)"):format(r.name, r.ilvl) or r.name)
            b.name:SetTextColor(qualityColor(r.id))
            b.price:SetText(coins(r.price))
            b.avg3:SetText(coins(r.avg3))
            b.avg7:SetText(coins(r.avg7))
            b.listed:SetText(("%s / %s"):format(r.listed and tostring(r.listed) or "?",
                r.age and (r.age == 0 and "today" or (r.age .. "d")) or "?"))
            b:Show()
        end
        for i = shown + 1, #rows do rows[i]:Hide() end
        body:SetHeight(math.max(shown * ROW_H, 10))
        scroll:SetVerticalScroll(0)
        if not auctionDB() then
            f.status:SetText("Auctionator data not available")
        elseif not built then
            f.status:SetText("indexing items...")
        elseif text == "" then
            f.status:SetText(("%d items known"):format(entries and #entries or 0))
        elseif #results > MAX_RESULTS then
            f.status:SetText(("showing %d of %d - narrow the search"):format(MAX_RESULTS, #results))
        else
            f.status:SetText(("%d match%s"):format(#results, #results == 1 and "" or "es"))
        end
    end

    -- Debounced: typing and names arriving from the server both just ask for a refresh.
    local token = 0
    function f.queueRefresh()
        token = token + 1
        local mine = token
        C_Timer.After(0.15, function() if mine == token and f:IsShown() then f.refresh() end end)
    end
    box:SetScript("OnTextChanged", function(_, user) f.queueRefresh() end)
    f:SetScript("OnShow", function()
        buildIndex()
        f.refresh()
        -- Focus a moment later: the chat box that ran /mtah is still closing on this frame.
        C_Timer.After(0.05, function() if f:IsShown() then box:SetFocus() end end)
    end)
    f:Hide()   -- new frames start shown, which made the first /mtah toggle it straight off
    return f
end

local function toggle(text)
    if not Multitool:IsEnabled("AuctionSearch") then
        Multitool.Print("AuctionSearch is disabled (/mtool on AuctionSearch).")
        return
    end
    if not auctionDB() then
        Multitool.Print("Auction search needs Auctionator with scan data.")
        return
    end
    if not frame then
        local ok, result = pcall(build)
        if not ok then
            Multitool.Print("Auction search failed to open: " .. tostring(result))
            return
        end
        frame = result
    end
    local wasShown = frame:IsShown()
    if text and text ~= "" then
        frame.box:SetText(text)
        if not wasShown then frame:Show() end
    elseif wasShown then
        frame:Hide()
    else
        frame:Show()
    end
    -- Don't rely on OnShow alone for starting the index.
    if frame:IsShown() then
        buildIndex()
        frame.queueRefresh()
    end
end
Multitool.ToggleAuctionSearch = toggle

function AuctionSearch:OnInit()
    BINDING_HEADER_MULTITOOL = "Multitool"
    BINDING_NAME_MULTITOOL_AUCTIONSEARCH = "Toggle auction search"
    onIndexProgress = function() if frame and frame:IsShown() then frame.queueRefresh() end end
    local ev = CreateFrame("Frame")
    ev:RegisterEvent("GET_ITEM_INFO_RECEIVED")
    ev:SetScript("OnEvent", function(_, _, id, success)
        if success and id and pending[id] then
            pending[id] = nil
            local n = C_Item.GetItemNameByID and C_Item.GetItemNameByID(id)
            if type(n) == "string" and n ~= "" then names[id] = n end
            if frame and frame:IsShown() then frame.queueRefresh() end
        end
    end)
end

SLASH_MTAH1 = "/mtah"
SlashCmdList["MTAH"] = function(input)
    input = strtrim(input or "")
    if input:lower() == "debug" then
        local lines, n = {}, 0
        local db = auctionDB()
        if db then for _ in pairs(db) do n = n + 1 end end
        lines[#lines + 1] = "module enabled: " .. tostring(Multitool:IsEnabled("AuctionSearch"))
        lines[#lines + 1] = "Auctionator: " .. tostring(Auctionator ~= nil)
        lines[#lines + 1] = "Auctionator.Database: " .. tostring(Auctionator and Auctionator.Database ~= nil)
        lines[#lines + 1] = "db table: " .. tostring(db ~= nil) .. "  keys: " .. n
        lines[#lines + 1] = "frame built: " .. tostring(frame ~= nil) .. "  shown: " .. tostring(frame and frame:IsShown())
        lines[#lines + 1] = "index built: " .. tostring(built) .. "  indexing: " .. tostring(indexing)
        lines[#lines + 1] = "entries: " .. tostring(entries and #entries)
        Multitool.ShowCopy(table.concat(lines, "\n"))
        return
    end
    toggle(input)
end

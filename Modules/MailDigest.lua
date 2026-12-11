-- MailDigest: a record of what "Open All" pulls out of your mailbox.
-- Blizzard's Open All button takes everything and deletes the mail, so nothing remembers who sent
-- what. Just before it runs, this reads the inbox and writes a digest:
--   * mail from other players, grouped by sender: the items and gold each one sent
--   * Auction House mail, summarized: gold from sales, bid refunds, items returned or won
-- The digest opens in its own window and the last few are kept; the arrows at the bottom step
-- through them. /mtmail opens the window, /mtmail clear forgets every saved digest.
local _, ns = ...
local Multitool = ns.Multitool

local MailDigest = Multitool:RegisterModule("MailDigest", {
    desc = "Open All mail digest: who sent you what, plus a summary of auction gold (/mtmail).",
    defaults = { history = {}, keep = 20 },   -- history: newest first, { time = "...", data = {...} }
})

local MAX_ATT = ATTACHMENTS_MAX_RECEIVE or 12

local function coins(copper)
    copper = math.floor((copper or 0) + 0.5)
    local g, s, c = math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100
    local parts = {}
    if g > 0 then parts[#parts + 1] = g .. "g" end
    if s > 0 then parts[#parts + 1] = s .. "s" end
    if c > 0 or #parts == 0 then parts[#parts + 1] = c .. "c" end
    return table.concat(parts, " ")
end

---------------------------------------------------------------------------
-- Reading the inbox
---------------------------------------------------------------------------

-- Turns a localized subject format like "Auction successful: %s" into a Lua pattern.
local function subjectPattern(globalName)
    local s = _G[globalName]
    if type(s) ~= "string" then return nil end
    s = s:gsub("[%^%$%(%)%.%[%]%*%+%-%?]", "%%%0")
    s = s:gsub("%%s", ".*"):gsub("%%%d%$s", ".*")
    return "^" .. s
end

local KINDS   -- built on first use (the globals exist by then)
local function auctionKind(sender, subject, invoiceType)
    if not KINDS then
        KINDS = {
            { "sold",    subjectPattern("AUCTION_SOLD_MAIL_SUBJECT") },
            { "won",     subjectPattern("AUCTION_WON_MAIL_SUBJECT") },
            { "outbid",  subjectPattern("AUCTION_OUTBID_MAIL_SUBJECT") },
            { "expired", subjectPattern("AUCTION_EXPIRED_MAIL_SUBJECT") },
            { "expired", subjectPattern("AUCTION_REMOVED_MAIL_SUBJECT") },   -- cancelled
        }
    end
    subject = subject or ""
    for _, k in ipairs(KINDS) do
        if k[2] and subject:find(k[2]) then return k[1] end
    end
    if invoiceType == "seller" or invoiceType == "seller_temp_invoice" then return "sold" end
    if invoiceType == "buyer" then return "won" end
    if sender and sender:find("Auction House", 1, true) then return "other" end
    return nil
end

-- Reads the whole inbox page as it is right now.
local function readInbox()
    local mails = {}
    for i = 1, (GetInboxNumItems()) do
        local _, _, sender, subject, money, cod = GetInboxHeaderInfo(i)
        local invoiceType = GetInboxInvoiceInfo and GetInboxInvoiceInfo(i) or nil
        local items = {}
        for j = 1, MAX_ATT do
            local name, _, _, count = GetInboxItem(i, j)
            if name then
                items[#items + 1] = { name = name, count = count or 1, link = GetInboxItemLink(i, j) }
            end
        end
        mails[#mails + 1] = {
            sender = sender, subject = subject, money = money or 0, cod = cod or 0,
            items = items, ah = auctionKind(sender, subject, invoiceType),
        }
    end
    return mails
end

-- Boils the inbox down to a saveable digest, or nil when it held nothing worth reporting.
--   data.players = { { who, items = { {name, count, link} }, money, cod }, ... } sorted by name
--   data.ah = { sold, soldGold, outbids, outbidGold, returned, won, wonItems, otherGold }
local function buildDigest(mails)
    local byWho, players = {}, {}
    local ah = { sold = 0, soldGold = 0, outbids = 0, outbidGold = 0, returned = 0,
                 won = 0, wonItems = 0, otherGold = 0 }
    local anything = false

    for _, m in ipairs(mails) do
        local itemCount = 0
        for _, it in ipairs(m.items) do itemCount = itemCount + it.count end
        if itemCount > 0 or m.money > 0 then
            anything = true
            if m.ah == "sold" then
                ah.sold, ah.soldGold = ah.sold + 1, ah.soldGold + m.money
            elseif m.ah == "outbid" then
                ah.outbids, ah.outbidGold = ah.outbids + 1, ah.outbidGold + m.money
            elseif m.ah == "expired" then
                ah.returned = ah.returned + itemCount
            elseif m.ah == "won" then
                ah.won, ah.wonItems = ah.won + 1, ah.wonItems + itemCount
            elseif m.ah == "other" then
                ah.otherGold = ah.otherGold + m.money
                ah.returned = ah.returned + itemCount
            else
                local who = m.sender or "(unknown sender)"
                local p = byWho[who]
                if not p then
                    p = { who = who, items = {}, money = 0, cod = 0 }
                    byWho[who] = p
                    players[#players + 1] = p
                end
                p.money, p.cod = p.money + m.money, p.cod + m.cod
                -- Same item from the same sender goes on one line: merge counts by name.
                for _, it in ipairs(m.items) do
                    local found
                    for _, have in ipairs(p.items) do
                        if have.name == it.name then found = have break end
                    end
                    if found then
                        found.count = found.count + it.count
                    else
                        p.items[#p.items + 1] = { name = it.name, count = it.count, link = it.link }
                    end
                end
            end
        end
    end
    if not anything then return nil end
    table.sort(players, function(a, b) return a.who < b.who end)
    return { players = players, ah = ah }
end

---------------------------------------------------------------------------
-- Saved digests
---------------------------------------------------------------------------

local function save(data)
    local h = MailDigest.settings.history
    table.insert(h, 1, { time = date("%Y-%m-%d  %H:%M"), data = data })
    while #h > (MailDigest.settings.keep or 20) do table.remove(h) end
end

---------------------------------------------------------------------------
-- The window
---------------------------------------------------------------------------

local HEAD, SENDER, GOLD, DIM = "|cffffd100", "|cff66ccff", "|cffffffff", "|cff808080"

local function itemString(it)
    local label = it.link or it.name
    return it.count > 1 and (label .. " x" .. it.count) or label
end

-- The digest as a list of lines for the window: { text = coloured string, link = item link or nil }.
-- Lines with a link show that item's tooltip on hover.
local function render(d)
    if d.text then   -- digest saved by an older version: plain text
        local plainLines = {}
        for line in (d.text .. "\n"):gmatch("(.-)\n") do plainLines[#plainLines + 1] = { text = line } end
        return plainLines
    end
    local data = d.data
    local lines = {}
    local function add(text, link) lines[#lines + 1] = { text = text, link = link } end
    add(HEAD .. "From players|r")
    if #data.players == 0 then
        add("  " .. DIM .. "nothing from players|r")
    end
    for _, p in ipairs(data.players) do
        add("")
        add(SENDER .. p.who .. "|r")
        for _, it in ipairs(p.items) do add("    " .. itemString(it), it.link) end
        if p.money > 0 then add("    " .. GOLD .. coins(p.money) .. "|r") end
        if p.cod > 0 then add("    " .. DIM .. "COD " .. coins(p.cod) .. "|r") end
    end
    local ah = data.ah
    add("")
    add("")
    add(HEAD .. "Auction House|r")
    local n = #lines
    if ah.sold > 0 then
        add(("  Sales:  %d %s,  %s%s|r received"):format(ah.sold, ah.sold == 1 and "sale" or "sales",
            GOLD, coins(ah.soldGold)))
    end
    if ah.outbids > 0 then
        add(("  Outbid refunds:  %d,  %s%s|r"):format(ah.outbids, GOLD, coins(ah.outbidGold)))
    end
    if ah.returned > 0 then
        add(("  Items returned (expired or cancelled):  %d"):format(ah.returned))
    end
    if ah.won > 0 then
        add(("  Auctions won:  %d  (%d %s)"):format(ah.won, ah.wonItems, ah.wonItems == 1 and "item" or "items"))
    end
    if ah.otherGold > 0 then
        add(("  Other auction mail gold:  %s%s|r"):format(GOLD, coins(ah.otherGold)))
    end
    if #lines == n then add("  " .. DIM .. "nothing from the auction house|r") end
    return lines
end

local frame, index = nil, 1

local function showIndex()
    local h = MailDigest.settings.history
    if #h == 0 then
        frame.when:SetText("No saved digests")
        frame.setLines({ { text = DIM .. "Click Open All at a mailbox and the digest appears here.|r" } })
        frame.count:SetText("0 / 0")
    else
        index = math.max(1, math.min(index, #h))
        frame.when:SetText(h[index].time)
        frame.setLines(render(h[index]))
        frame.count:SetText(("%d / %d"):format(index, #h))
    end
    frame.older:SetEnabled(index < #h)
    frame.newer:SetEnabled(index > 1)
    frame.delete:SetEnabled(#h > 0)
    frame.scroll:SetVerticalScroll(0)
end

local function build()
    local f = CreateFrame("Frame", "MultitoolMailDigest", UIParent, "BasicFrameTemplateWithInset")
    f:SetSize(440, 420)
    f:SetPoint("CENTER")
    f:SetFrameStrata("DIALOG")
    f:SetMovable(true) f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    f.TitleText:SetText("Mail digest")
    tinsert(UISpecialFrames, "MultitoolMailDigest")   -- Esc closes it

    -- Timestamp of the digest being shown.
    f.when = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    f.when:SetPoint("TOP", f.InsetBg, "TOP", 0, -8)
    f.when:SetTextColor(0.7, 0.7, 0.7)

    -- Scrolling body.
    local scroll = CreateFrame("ScrollFrame", nil, f, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", f.InsetBg, "TOPLEFT", 10, -30)
    scroll:SetPoint("BOTTOMRIGHT", f.InsetBg, "BOTTOMRIGHT", -28, 38)
    local body = CreateFrame("Frame", nil, scroll)
    body:SetSize(370, 10)
    scroll:SetScrollChild(body)
    f.scroll = scroll

    -- One button per line, so item lines can show that item's tooltip on hover.
    local LINE_H = 16
    local pool = {}
    local function line(i)
        local b = pool[i]
        if b then return b end
        b = CreateFrame("Button", nil, body)
        b:SetSize(370, LINE_H)
        b:SetPoint("TOPLEFT", 0, -(i - 1) * LINE_H)
        b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        b.text:SetAllPoints()
        b.text:SetJustifyH("LEFT")
        b.text:SetWordWrap(false)
        b:SetHighlightTexture("Interface/QuestFrame/UI-QuestTitleHighlight")
        b:SetScript("OnEnter", function(self)
            if not self.link then return end
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetHyperlink(self.link)
            GameTooltip:Show()
        end)
        b:SetScript("OnLeave", GameTooltip_Hide)
        pool[i] = b
        return b
    end
    function f.setLines(lines)
        for i, l in ipairs(lines) do
            local b = line(i)
            b.link = l.link
            b.text:SetText(l.text)
            b:EnableMouse(l.link ~= nil)   -- only item lines react to the mouse
            b:GetHighlightTexture():SetAlpha(l.link and 1 or 0)
            b:Show()
        end
        for i = #lines + 1, #pool do pool[i]:Hide() end
        body:SetHeight(math.max(10, #lines * LINE_H + 4))
    end

    -- Navigation: older / counter / newer, and delete on the far side.
    f.older = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    f.older:SetSize(28, 22)
    f.older:SetText("<")
    f.older:SetPoint("BOTTOMLEFT", f.InsetBg, "BOTTOMLEFT", 10, 8)
    f.older:SetScript("OnClick", function() index = index + 1 showIndex() end)
    f.older:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP") GameTooltip:SetText("Older digest") GameTooltip:Show()
    end)
    f.older:SetScript("OnLeave", GameTooltip_Hide)

    f.count = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    f.count:SetPoint("LEFT", f.older, "RIGHT", 4, 0)
    f.count:SetWidth(60)

    f.newer = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    f.newer:SetSize(28, 22)
    f.newer:SetText(">")
    f.newer:SetPoint("LEFT", f.count, "RIGHT", 4, 0)
    f.newer:SetScript("OnClick", function() index = index - 1 showIndex() end)
    f.newer:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP") GameTooltip:SetText("Newer digest") GameTooltip:Show()
    end)
    f.newer:SetScript("OnLeave", GameTooltip_Hide)

    f.delete = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    f.delete:SetSize(70, 22)
    f.delete:SetText("Delete")
    f.delete:SetPoint("BOTTOMRIGHT", f.InsetBg, "BOTTOMRIGHT", -10, 8)
    f.delete:SetScript("OnClick", function()
        table.remove(MailDigest.settings.history, index)
        showIndex()
    end)
    return f
end

local function openWindow(i)
    frame = frame or build()
    index = i or 1
    frame:Show()
    showIndex()
end

---------------------------------------------------------------------------
-- Hooking Open All
---------------------------------------------------------------------------

-- Runs just before Open All's own click handler, while the mail is still there.
local function onOpenAll()
    if not Multitool:IsEnabled("MailDigest") then return end
    local ok, data = pcall(function() return buildDigest(readInbox()) end)
    if not ok then
        Multitool.Print("MailDigest error: " .. tostring(data))
        return
    end
    if not data then return end
    save(data)
    openWindow(1)
end

local hooked
local function tryHook()
    if hooked or not _G.OpenAllMail then return end
    hooked = true
    OpenAllMail:HookScript("PreClick", onOpenAll)
end

local ev = CreateFrame("Frame")
ev:SetScript("OnEvent", tryHook)

function MailDigest:OnEnable()
    tryHook()
    ev:RegisterEvent("MAIL_SHOW")   -- in case the button isn't built yet
end
function MailDigest:OnDisable()
    ev:UnregisterAllEvents()
    if frame then frame:Hide() end
end

SLASH_MTMAIL1 = "/mtmail"
SlashCmdList["MTMAIL"] = function(arg)
    arg = (arg or ""):lower():match("^%s*(.-)%s*$")
    if not MailDigest.settings then Multitool.Print("MailDigest is off (/mtool on MailDigest)") return end
    if arg == "clear" then
        wipe(MailDigest.settings.history)
        Multitool.Print("mail digests cleared")
        if frame and frame:IsShown() then showIndex() end
    else
        openWindow(1)
    end
end

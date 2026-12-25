-- PoisonMaint: keep a set number of each poison on you. Crafting is one poison per key press (the
-- game only allows a craft to be started by a real key press or click, so it cannot loop on its own):
-- "Craft missing poison" crafts one unit of the first poison that is below its target.
-- /mtpoison opens the target window, /mtpoison craft crafts one missing poison (also bindable in
-- the key bindings, or put it in a macro and spam it). Recipes are learned from your Poisons window:
-- open it once and every poison you know appears in the list.
local _, ns = ...
local Multitool = ns.Multitool

local PoisonMaint = Multitool:RegisterModule("PoisonMaint", {
    desc = "Keep a set number of each poison on you; a key crafts one missing poison per press.",
    perCharacter = true,
    defaults = {
        recipes = {},   -- [recipeID] = { name =, item = }  (learned from the Poisons window)
        want = {},      -- [recipeID] = how many to keep on you (0 = ignore)
    },
})

local POISONS_PROFESSION_ID = 40
local ROWS, ROW_H = 12, 24

local frame, rows, scrollOffset, allBox
local lastAttempt

local function S() return PoisonMaint.settings end

local function haveCount(item)
    if not item then return 0 end
    return C_Item.GetItemCount(item, false) or 0
end

local function sortedRecipes()
    local list = {}
    for id, r in pairs(S().recipes) do list[#list + 1] = { id = id, name = r.name or "?", item = r.item } end
    table.sort(list, function(a, b) return a.name < b.name end)
    return list
end

-- Learn every poison recipe you know while the Poisons window is open.
local function learn()
    if not (C_TradeSkillUI and C_TradeSkillUI.GetAllRecipeIDs) then return end
    local ok, info = pcall(C_TradeSkillUI.GetBaseProfessionInfo)
    if not (ok and type(info) == "table") then return end
    if info.professionID ~= POISONS_PROFESSION_ID and info.professionName ~= "Poisons" then return end
    local added = 0
    for _, id in ipairs(C_TradeSkillUI.GetAllRecipeIDs() or {}) do
        local rok, r = pcall(C_TradeSkillUI.GetRecipeInfo, id)
        if rok and r and r.learned and r.name then
            local item
            local ook, out = pcall(C_TradeSkillUI.GetRecipeOutputItemData, id)
            if ook and type(out) == "table" then item = out.itemID end
            local saved = S().recipes[id]
            if not saved then added = added + 1 end
            S().recipes[id] = { name = r.name, item = item or (saved and saved.item) }
        end
    end
    if added > 0 and frame and frame:IsShown() then frame.refresh() end
end

-- The first poison (by name) that is below its target.
local function nextMissing()
    for _, r in ipairs(sortedRecipes()) do
        local want = S().want[r.id] or 0
        if want > 0 and r.item then
            local have = haveCount(r.item)
            if have < want then return r, have, want end
        end
    end
end

local function missingSummary()
    local n, units = 0, 0
    for _, r in ipairs(sortedRecipes()) do
        local want = S().want[r.id] or 0
        if want > 0 and r.item then
            local have = haveCount(r.item)
            if have < want then n = n + 1; units = units + (want - have) end
        end
    end
    return n, units
end

local function craftOne(id)
    if InCombatLockdown() then Multitool.Print("can't craft in combat"); return end
    if UnitCastingInfo("player") then return end   -- already crafting; the next press continues
    -- The game only crafts from an open profession, so open Poisons first (same key press, so the
    -- hardware event is still valid) unless it already is the open one.
    local opened
    local pok, pinfo = pcall(C_TradeSkillUI.GetBaseProfessionInfo)
    local isOpen = pok and type(pinfo) == "table"
        and (pinfo.professionID == POISONS_PROFESSION_ID or pinfo.professionName == "Poisons")
    if not isOpen and C_TradeSkillUI.OpenTradeSkill then
        local ook, oerr = pcall(C_TradeSkillUI.OpenTradeSkill, POISONS_PROFESSION_ID)
        opened = ook and "ok" or tostring(oerr)
    end
    local ok, err = pcall(C_TradeSkillUI.CraftRecipe, id, 1)
    lastAttempt = { id = id, time = GetTime(), ok = ok, err = not ok and tostring(err) or nil, opened = opened }
    if not ok then Multitool.Print("craft failed: " .. tostring(err)); return false end
    -- If no cast started shortly after, the game refused (usually: the Poisons window has never been opened).
    C_Timer.After(0.4, function()
        if not UnitCastingInfo("player") and lastAttempt and lastAttempt.id == id then
            lastAttempt.noCast = true
            Multitool.Print("the craft didn't start - open your Poisons window once, then try again (/mtpoison debug)")
        end
    end)
    return true
end

local function craftMissing()
    if not Multitool:IsEnabled("PoisonMaint") then Multitool.Print("poison maintenance is disabled (/mtool)"); return end
    if next(S().recipes) == nil then
        Multitool.Print("no poisons known yet - open your Poisons window once so they can be learned")
        return
    end
    local r, have, want = nextMissing()
    if not r then
        -- Stocked: close the Poisons window the craft key opened (only if Poisons is what's open).
        local pok, pinfo = pcall(C_TradeSkillUI.GetBaseProfessionInfo)
        if pok and type(pinfo) == "table"
            and (pinfo.professionID == POISONS_PROFESSION_ID or pinfo.professionName == "Poisons") then
            if ProfessionsFrame and ProfessionsFrame:IsShown() then
                HideUIPanel(ProfessionsFrame)
            elseif C_TradeSkillUI.CloseTradeSkill then
                pcall(C_TradeSkillUI.CloseTradeSkill)
            end
        end
        local any
        for _, w in pairs(S().want) do if w and w > 0 then any = true end end
        Multitool.Print(any and "all poisons are stocked" or "no poison targets set (/mtpoison)")
        return
    end
    if craftOne(r.id) then
        Multitool.Print(string.format("crafting %s (%d/%d)", r.name, have, want))
    end
end
Multitool.CraftMissingPoison = craftMissing

local function setWant(id, n)
    n = math.max(0, math.min(999, math.floor(tonumber(n) or 0)))
    S().want[id] = n > 0 and n or nil
end

local function build()
    frame = CreateFrame("Frame", "MultitoolPoisonMaint", UIParent, "BasicFrameTemplateWithInset")
    frame:SetSize(340, 90 + ROWS * ROW_H + 40)
    frame:SetPoint("CENTER", 0, 40)
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
    frame:SetFrameStrata("DIALOG")
    frame.TitleText:SetText("Poisons to keep on you")
    tinsert(UISpecialFrames, "MultitoolPoisonMaint")

    local hdr = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    hdr:SetPoint("TOPLEFT", 20, -32)
    hdr:SetText("Poison")
    local hdr2 = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    hdr2:SetPoint("TOPRIGHT", -112, -32)
    hdr2:SetText("Have")
    local hdr3 = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    hdr3:SetPoint("TOPRIGHT", -52, -32)
    hdr3:SetText("Keep")

    rows = {}
    for i = 1, ROWS do
        local row = CreateFrame("Frame", nil, frame)
        row:SetSize(300, ROW_H)
        row:SetPoint("TOPLEFT", 16, -48 - (i - 1) * ROW_H)
        row.icon = row:CreateTexture(nil, "ARTWORK")
        row.icon:SetSize(18, 18)
        row.icon:SetPoint("LEFT", 0, 0)
        row.name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        row.name:SetPoint("LEFT", row.icon, "RIGHT", 4, 0)
        row.name:SetWidth(170)
        row.name:SetJustifyH("LEFT")
        row.name:SetWordWrap(false)
        row.have = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        row.have:SetPoint("RIGHT", -60, 0)
        row.have:SetWidth(36)
        row.have:SetJustifyH("RIGHT")
        row.box = CreateFrame("EditBox", nil, row, "InputBoxTemplate")
        row.box:SetSize(36, 18)
        row.box:SetPoint("RIGHT", -8, 0)
        row.box:SetAutoFocus(false)
        row.box:SetNumeric(true)
        row.box:SetMaxLetters(3)
        row.box:SetJustifyH("CENTER")
        local function commit(self)
            if row.id then setWant(row.id, self:GetText()) end
            self:ClearFocus()
            frame.refresh()
        end
        row.box:SetScript("OnEnterPressed", commit)
        row.box:SetScript("OnEditFocusLost", function(self)
            if row.id then setWant(row.id, self:GetText()) end
            frame.refresh()
        end)
        row.box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
        rows[i] = row
    end

    allBox = CreateFrame("EditBox", nil, frame, "InputBoxTemplate")
    allBox:SetSize(36, 18)
    allBox:SetPoint("BOTTOMLEFT", 100, 46)
    allBox:SetAutoFocus(false)
    allBox:SetNumeric(true)
    allBox:SetMaxLetters(3)
    allBox:SetJustifyH("CENTER")
    allBox:SetText("20")
    allBox:SetScript("OnEscapePressed", allBox.ClearFocus)
    allBox:SetScript("OnEnterPressed", allBox.ClearFocus)
    local allLabel = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    allLabel:SetPoint("RIGHT", allBox, "LEFT", -6, 0)
    allLabel:SetText("Set every poison to")
    local allBtn = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    allBtn:SetSize(60, 20)
    allBtn:SetPoint("LEFT", allBox, "RIGHT", 6, 0)
    allBtn:SetText("Apply")
    allBtn:SetScript("OnClick", function()
        allBox:ClearFocus()
        for _, r in ipairs(sortedRecipes()) do setWant(r.id, allBox:GetText()) end
        frame.refresh()
    end)

    frame.status = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    frame.status:SetPoint("BOTTOMLEFT", 14, 28)
    frame.status:SetPoint("BOTTOMRIGHT", -14, 28)
    frame.status:SetJustifyH("LEFT")

    local craftBtn = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    craftBtn:SetSize(150, 22)
    craftBtn:SetPoint("BOTTOM", 0, 6)
    craftBtn:SetText("Craft missing poison")
    craftBtn:SetScript("OnClick", craftMissing)

    function frame.refresh()
        local list = sortedRecipes()
        scrollOffset = math.min(scrollOffset or 0, math.max(0, #list - ROWS))
        for i = 1, ROWS do
            local row, r = rows[i], list[(scrollOffset or 0) + i]
            if r then
                row.id = r.id
                row.name:SetText(r.name)
                row.icon:SetTexture(r.item and C_Item.GetItemIconByID(r.item) or 134400)
                local have, want = haveCount(r.item), S().want[r.id] or 0
                row.have:SetText(have)
                if want > 0 and have < want then row.have:SetTextColor(1, 0.3, 0.3)
                else row.have:SetTextColor(1, 1, 1) end
                if not row.box:HasFocus() then row.box:SetText(want > 0 and want or "") end
                row:Show()
            else
                row.id = nil
                row:Hide()
            end
        end
        local n, units = missingSummary()
        if #list == 0 then
            frame.status:SetText("No poisons known yet - open your Poisons window once.")
        elseif n == 0 then
            frame.status:SetText("Everything is stocked.")
        else
            frame.status:SetText(string.format("Missing %d poison type(s), %d to craft.", n, units))
        end
    end

    frame:EnableMouseWheel(true)
    frame:SetScript("OnMouseWheel", function(_, delta)
        scrollOffset = math.max(0, (scrollOffset or 0) - delta * 3)
        frame.refresh()
    end)
    frame:SetScript("OnShow", frame.refresh)
    frame:Hide()
end

local function toggle()
    if not Multitool:IsEnabled("PoisonMaint") then
        Multitool.Print("poison maintenance is disabled (/mtool)")
        return
    end
    if not frame then
        scrollOffset = 0
        local ok, err = pcall(build)
        if not ok then Multitool.Print("poison window failed to open: " .. tostring(err)); return end
    end
    if frame:IsShown() then frame:Hide() else frame:Show() end
end
Multitool.TogglePoisonMaint = toggle

local function debugDump()
    local o = {}
    local function add(s) o[#o + 1] = s end
    add("C_TradeSkillUI.CraftRecipe: " .. tostring(C_TradeSkillUI and C_TradeSkillUI.CraftRecipe ~= nil))
    local ok, info = pcall(C_TradeSkillUI.GetBaseProfessionInfo)
    add("open profession: " .. (ok and type(info) == "table" and ((info.professionName or "?") .. " id=" .. tostring(info.professionID)) or "none"))
    local n = 0
    for _ in pairs(S().recipes) do n = n + 1 end
    add("recipes learned: " .. n)
    for _, r in ipairs(sortedRecipes()) do
        add(string.format("  %s (recipe %d, item %s): have %d, keep %d", r.name, r.id, tostring(r.item),
            haveCount(r.item), S().want[r.id] or 0))
    end
    local m, units = missingSummary()
    add("missing types: " .. m .. ", units: " .. units)
    if lastAttempt then
        add(string.format("last attempt: recipe %s, open-window=%s, call ok=%s, error=%s, cast started=%s",
            tostring(lastAttempt.id), tostring(lastAttempt.opened), tostring(lastAttempt.ok), tostring(lastAttempt.err),
            tostring(not lastAttempt.noCast)))
    else
        add("last attempt: none")
    end
    Multitool.ShowCopy(table.concat(o, "\n"))
end

local events = CreateFrame("Frame")
events:SetScript("OnEvent", function(_, event)
    if not Multitool:IsEnabled("PoisonMaint") then return end
    if event == "TRADE_SKILL_LIST_UPDATE" or event == "TRADE_SKILL_SHOW" then
        pcall(learn)
    elseif frame and frame:IsShown() then
        frame.refresh()
    end
end)

function PoisonMaint:OnEnable()
    events:RegisterEvent("TRADE_SKILL_LIST_UPDATE")
    events:RegisterEvent("TRADE_SKILL_SHOW")
    events:RegisterEvent("BAG_UPDATE_DELAYED")
    BINDING_HEADER_MULTITOOL = "Multitool"
    BINDING_NAME_MULTITOOL_POISONCRAFT = "Craft missing poison"
    BINDING_NAME_MULTITOOL_POISONUI = "Toggle poison targets window"
end

function PoisonMaint:OnDisable()
    events:UnregisterAllEvents()
    if frame then frame:Hide() end
end

SLASH_MTPOISON1 = "/mtpoison"
SlashCmdList["MTPOISON"] = function(arg)
    arg = strtrim(arg or ""):lower()
    if arg == "" then toggle()
    elseif arg == "craft" then craftMissing()
    elseif arg == "debug" then debugDump()
    elseif arg == "status" then
        local n, units = missingSummary()
        Multitool.Print(n == 0 and "poisons: all stocked" or string.format("poisons: missing %d type(s), %d to craft", n, units))
    else
        local name, num = arg:match("^(.-)%s*(%d+)$")
        if name and name ~= "" then
            local hits = {}
            for _, r in ipairs(sortedRecipes()) do
                if r.name:lower():find(name, 1, true) then hits[#hits + 1] = r end
            end
            if #hits == 1 then
                setWant(hits[1].id, num)
                Multitool.Print(string.format("keeping %d %s", tonumber(num), hits[1].name))
                if frame and frame:IsShown() then frame.refresh() end
            else
                Multitool.Print(#hits == 0 and ("no known poison matches '" .. name .. "'")
                    or (#hits .. " poisons match '" .. name .. "' - be more specific"))
            end
        else
            Multitool.Print("/mtpoison [craft | status | debug | <poison name> <count>]")
        end
    end
end

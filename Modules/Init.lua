-- Init: save your settings as a named profile and apply it on a new character.
--   /mtinit save [profile]    snapshot this character's settings (default profile when no name)
--   /mtinit [profile]         apply a profile (the default when no name); /reload afterwards
--   /mtinit list | show [profile] | delete <profile>
--   /mtinit layout <name>     which Edit Mode layout the next save records (/mtinit layout alone shows layouts)
--   /mtinit cvar add|remove <name>   which game settings (console variables) a save records
--   /mtinit probe             diagnostic: what this client lets the module read and set
-- A profile holds: the listed game settings, the chat windows (names, message types, channels, colours,
-- position), the action bar toggles, the name of the Edit Mode layout
-- (selected by name, so a layout you built once, e.g. "Base", is shared by every character), and the
-- settings of every Multitool module (except per-character data such as learned recipes).
local _, ns = ...
local Multitool = ns.Multitool

local Init = Multitool:RegisterModule("Init", {
    desc = "Save your settings as named profiles and apply them on a new character (/mtinit).",
})

local DEFAULT_CVARS = {
    "autoLootDefault", "lootUnderMouse", "autoSelfCast", "nameplateShowFriends", "nameplateShowEnemies",
    "nameplateShowAll", "cameraDistanceMaxZoomFactor", "Sound_EnableMusic", "Sound_EnableAmbience",
    "countdownForCooldowns", "showTargetOfTarget", "floatingCombatTextCombatDamage",
    "rotateMinimap", "chatStyle", "whisperMode", "autoDismountFlying", "enableMouseSpeed", "Sound_MasterVolume",
}

-- Module settings that belong to one character/class and must not travel between profiles.
local SKIP = {
    MailDigest = { history = true },
    NextFlight = { known = true },
    PoisonMaint = { recipes = true, want = true },
    QuestZone = { autoTracked = true },
}

local RESERVED = { save = true, list = true, show = true, delete = true, layout = true, cvar = true,
    probe = true, apply = true, help = true }

local layoutChoice   -- layout name the next save records; nil = whatever is active now

local function db()
    MultitoolDB.init = MultitoolDB.init or { profiles = {}, cvars = nil }
    local d = MultitoolDB.init
    d.profiles = d.profiles or {}
    if not d.cvars then d.cvars = CopyTable(DEFAULT_CVARS) end
    return d
end

local function key(name)
    name = strtrim(name or ""):lower()
    return name == "" and "default" or name
end

local function getCVar(name)
    local ok, v = pcall(C_CVar and C_CVar.GetCVar or GetCVar, name)
    if ok then return v end
end

local function setCVar(name, value)
    local ok = pcall(C_CVar and C_CVar.SetCVar or SetCVar, name, value)
    return ok
end

-- ---------------------------------------------------------------- Edit Mode layouts
local function layoutList()
    -- Combined list (presets first, then saved layouts) with the active one, as the game's own
    -- Edit Mode uses it; the index is what SetActiveLayout takes.
    local mgr = EditModeManagerFrame
    local info = mgr and mgr.layoutInfo
    if info and info.layouts then return info.layouts, info.activeLayout end
    if C_EditMode and C_EditMode.GetLayouts then
        local ok, l = pcall(C_EditMode.GetLayouts)
        if ok and type(l) == "table" then return l.layouts, l.activeLayout end
    end
end

local function activeLayoutName()
    local layouts, active = layoutList()
    local l = layouts and active and layouts[active]
    return l and l.layoutName
end

local function applyLayout(name)
    if not (name and C_EditMode and C_EditMode.SetActiveLayout) then return false, "Edit Mode isn't available" end
    local layouts = layoutList()
    if not layouts then return false, "can't read the layout list" end
    for i, l in ipairs(layouts) do
        if l.layoutName == name then
            local ok, err = pcall(C_EditMode.SetActiveLayout, i)
            if ok then return true end
            return false, tostring(err)
        end
    end
    return false, "no layout named '" .. name .. "' (make it in Edit Mode first)"
end

-- ---------------------------------------------------------------- snapshot / apply
local function moduleSnapshot()
    local out = {}
    for name in pairs(MultitoolDB.modules or {}) do
        local mod = Multitool:GetModule(name)
        if mod and name ~= "Init" then
            local snap = { enabled = Multitool:IsEnabled(name), settings = {} }
            for k, v in pairs(Multitool:GetSettings(name) or {}) do
                if not (SKIP[name] and SKIP[name][k]) then
                    snap.settings[k] = type(v) == "table" and CopyTable(v) or v
                end
            end
            out[name] = snap
        end
    end
    return out
end

-- ---------------------------------------------------------------- chat windows
-- Uses the game's plain chat-window calls only (no Blizzard chat functions), so nothing here can taint
-- the chat frames. Changes take effect after /reload.
local function chatSnapshot()
    if not GetChatWindowInfo then return end
    local out = { windows = {}, colors = {} }
    for i = 1, NUM_CHAT_WINDOWS or 10 do
        local name, size, r, g, b, a, shown, locked, docked, uninteractable = GetChatWindowInfo(i)
        if name and (shown or (docked and docked > 0) or i <= 2) then
            local w = { name = name, size = size, r = r, g = g, b = b, a = a, shown = shown and true or false,
                locked = locked and true or false, docked = docked, uninteractable = uninteractable and true or false,
                messages = { GetChatWindowMessages(i) } }
            local ch = { GetChatWindowChannels(i) }
            w.channels = {}
            for j = 1, #ch, 2 do if type(ch[j]) == "string" then w.channels[#w.channels + 1] = ch[j] end end
            if GetChatWindowSavedPosition then
                local point, _, relPoint, x, y = GetChatWindowSavedPosition(i)
                w.pos = { point, relPoint, x, y }
            end
            if GetChatWindowSavedDimensions then
                local width, height = GetChatWindowSavedDimensions(i)
                w.dim = { width, height }
            end
            out.windows[i] = w
        end
    end
    for t, info in pairs(ChatTypeInfo or {}) do
        if type(info) == "table" and info.r then out.colors[t] = { info.r, info.g, info.b } end
    end
    return out
end

local function setOf(list)
    local s = {}
    for _, v in ipairs(list) do s[v] = true end
    return s
end

local function chatApply(c)
    if not (c and SetChatWindowName) then return "chat: not available" end
    local nwin = 0
    for i, w in pairs(c.windows or {}) do
        pcall(SetChatWindowName, i, w.name)
        if w.size then pcall(SetChatWindowSize, i, w.size) end
        if w.r then pcall(SetChatWindowColor, i, w.r, w.g, w.b) end
        if w.a then pcall(SetChatWindowAlpha, i, w.a) end
        pcall(SetChatWindowLocked, i, w.locked)
        pcall(SetChatWindowUninteractable, i, w.uninteractable)
        pcall(SetChatWindowShown, i, w.shown)
        if w.docked then pcall(SetChatWindowDocked, i, w.docked) end
        if w.pos and w.pos[1] then pcall(SetChatWindowSavedPosition, i, w.pos[1], w.pos[2], w.pos[3], w.pos[4]) end
        if w.dim and w.dim[1] then pcall(SetChatWindowSavedDimensions, i, w.dim[1], w.dim[2]) end
        -- message types: add the missing, remove the extra
        local have, want = setOf({ GetChatWindowMessages(i) }), setOf(w.messages or {})
        for g in pairs(want) do if not have[g] then pcall(AddChatWindowMessages, i, g) end end
        for g in pairs(have) do if not want[g] then pcall(RemoveChatWindowMessages, i, g) end end
        -- channels
        local cur = {}
        local ch = { GetChatWindowChannels(i) }
        for j = 1, #ch, 2 do if type(ch[j]) == "string" then cur[#cur + 1] = ch[j] end end
        local haveC, wantC = setOf(cur), setOf(w.channels or {})
        for g in pairs(wantC) do if not haveC[g] then pcall(AddChatWindowChannel, i, g) end end
        for g in pairs(haveC) do if not wantC[g] then pcall(RemoveChatWindowChannel, i, g) end end
        nwin = nwin + 1
    end
    if ChangeChatColor then
        for t, col in pairs(c.colors or {}) do
            if ChatTypeInfo and ChatTypeInfo[t] then pcall(ChangeChatColor, t, col[1], col[2], col[3]) end
        end
    end
    return nwin .. " chat windows set"
end

local function save(name)
    local d = db()
    local p = { cvars = {}, modules = moduleSnapshot(), chat = chatSnapshot(), saved = date("%Y-%m-%d %H:%M") }
    for _, cv in ipairs(d.cvars) do
        local v = getCVar(cv)
        if v ~= nil then p.cvars[cv] = v end
    end
    if GetActionBarToggles then
        -- this client returns 7 values; keep however many it gives
        local r = { pcall(GetActionBarToggles) }
        if r[1] then
            p.bars = {}
            for i = 2, #r do p.bars[i - 1] = r[i] and true or false end
        end
    end
    p.layout = layoutChoice or activeLayoutName()
    d.profiles[key(name)] = p
    local n = 0
    for _ in pairs(p.cvars) do n = n + 1 end
    Multitool.Print(string.format("saved profile '%s': %d game settings, %s, layout %s", key(name), n,
        p.bars and "action bars" or "no action bars", p.layout and ("'" .. p.layout .. "'") or "none"))
end

local function apply(name)
    if InCombatLockdown() then Multitool.Print("can't apply a profile in combat"); return end
    local d = db()
    local p = d.profiles[key(name)]
    if not p then
        Multitool.Print("no profile '" .. key(name) .. "' - save one first with /mtinit save " ..
            (key(name) == "default" and "" or key(name)))
        return
    end
    local lines = {}
    local nset, nfail = 0, 0
    for cv, v in pairs(p.cvars or {}) do
        if setCVar(cv, v) then nset = nset + 1 else nfail = nfail + 1 end
    end
    lines[#lines + 1] = string.format("%d game settings applied%s", nset, nfail > 0 and (", " .. nfail .. " refused") or "")

    if p.bars and SetActionBarToggles then
        local ok, err = pcall(SetActionBarToggles, unpack(p.bars, 1, #p.bars))
        lines[#lines + 1] = ok and "action bars set" or ("action bars: " .. tostring(err))
    end

    if p.chat then
        local ok, res = pcall(chatApply, p.chat)
        lines[#lines + 1] = ok and tostring(res) or ("chat: " .. tostring(res))
    end

    local mset = 0
    for modName, snap in pairs(p.modules or {}) do
        local mod = Multitool:GetModule(modName)
        if mod then
            local settings = Multitool:GetSettings(modName)
            for k, v in pairs(snap.settings or {}) do
                settings[k] = type(v) == "table" and CopyTable(v) or v
            end
            if snap.enabled ~= nil and Multitool:IsEnabled(modName) ~= snap.enabled then
                Multitool:SetEnabled(modName, snap.enabled)
            end
            mset = mset + 1
        end
    end
    lines[#lines + 1] = mset .. " module settings applied"

    if p.layout then
        local ok, err = applyLayout(p.layout)
        lines[#lines + 1] = ok and ("layout '" .. p.layout .. "' selected") or ("layout: " .. err)
    end
    Multitool.Print("profile '" .. key(name) .. "': " .. table.concat(lines, "; ") .. ". Type /reload to finish.")
end

local function show(name)
    local d = db()
    local p = d.profiles[key(name)]
    if not p then Multitool.Print("no profile '" .. key(name) .. "'"); return end
    local o = { "profile '" .. key(name) .. "' (saved " .. (p.saved or "?") .. ")",
        "layout: " .. tostring(p.layout), "chat windows: " .. (function()
            local t = {}
            for i, w in pairs(p.chat and p.chat.windows or {}) do t[#t + 1] = i .. "=" .. tostring(w.name) end
            table.sort(t)
            return #t > 0 and table.concat(t, ", ") or "none"
        end)(), "action bars: " .. (p.bars and table.concat((function()
            local t = {}; for i = 1, #p.bars do t[i] = tostring(p.bars[i]) end; return t end)(), ", ") or "none"),
        "", "game settings:" }
    local names = {}
    for cv in pairs(p.cvars or {}) do names[#names + 1] = cv end
    table.sort(names)
    for _, cv in ipairs(names) do o[#o + 1] = "  " .. cv .. " = " .. tostring(p.cvars[cv]) end
    o[#o + 1] = ""
    o[#o + 1] = "modules:"
    local mn = {}
    for m in pairs(p.modules or {}) do mn[#mn + 1] = m end
    table.sort(mn)
    for _, m in ipairs(mn) do o[#o + 1] = "  " .. m .. (p.modules[m].enabled and " (on)" or " (off)") end
    Multitool.ShowCopy(table.concat(o, "\n"))
end

local function probe()
    local o = {}
    local function add(s) o[#o + 1] = s end
    add("C_EditMode: " .. tostring(C_EditMode ~= nil) .. ", SetActiveLayout: "
        .. tostring(C_EditMode and C_EditMode.SetActiveLayout ~= nil))
    add("EditModeManagerFrame: " .. tostring(EditModeManagerFrame ~= nil))
    local layouts, active = layoutList()
    if layouts then
        add("layouts (active = " .. tostring(active) .. "):")
        for i, l in ipairs(layouts) do
            add(string.format("  %d  %s  (type %s)%s", i, tostring(l.layoutName), tostring(l.layoutType),
                i == active and "  <- active" or ""))
        end
    else
        add("layouts: unreadable")
    end
    add("GetActionBarToggles: " .. tostring(GetActionBarToggles ~= nil) .. ", SetActionBarToggles: "
        .. tostring(SetActionBarToggles ~= nil))
    if GetActionBarToggles then
        local t = { GetActionBarToggles() }
        for i = 1, #t do t[i] = tostring(t[i]) end
        add("  bars now: " .. table.concat(t, ", "))
    end
    add("")
    add("game settings recorded by a save (value here, nil = doesn't exist in this client):")
    for _, cv in ipairs(db().cvars) do add("  " .. cv .. " = " .. tostring(getCVar(cv))) end
    Multitool.ShowCopy(table.concat(o, "\n"))
end

SLASH_MTINIT1 = "/mtinit"
SlashCmdList["MTINIT"] = function(input)
    local cmd, rest = (input or ""):match("^%s*(%S*)%s*(.-)%s*$")
    local lc = cmd:lower()
    local d = db()
    if lc == "save" then
        if RESERVED[key(rest)] then Multitool.Print("'" .. key(rest) .. "' is a command word - pick another profile name"); return end
        save(rest)
    elseif lc == "list" then
        local n = {}
        for k in pairs(d.profiles) do n[#n + 1] = k end
        table.sort(n)
        Multitool.Print(#n == 0 and "no profiles saved (/mtinit save [name])" or ("profiles: " .. table.concat(n, ", ")))
    elseif lc == "show" then show(rest)
    elseif lc == "delete" then
        if rest == "" then Multitool.Print("/mtinit delete <profile>"); return end
        if d.profiles[key(rest)] then d.profiles[key(rest)] = nil; Multitool.Print("deleted profile '" .. key(rest) .. "'")
        else Multitool.Print("no profile '" .. key(rest) .. "'") end
    elseif lc == "layout" then
        if rest == "" then
            local layouts = layoutList()
            local names = {}
            for _, l in ipairs(layouts or {}) do names[#names + 1] = l.layoutName end
            Multitool.Print("layouts: " .. (#names > 0 and table.concat(names, ", ") or "unreadable") ..
                "; the next save records " .. (layoutChoice and ("'" .. layoutChoice .. "'") or "the active one"))
        elseif rest:lower() == "clear" then layoutChoice = nil; Multitool.Print("saves will record the active layout")
        else layoutChoice = rest; Multitool.Print("saves will record layout '" .. rest .. "' (until /reload)") end
    elseif lc == "cvar" then
        local sub, name = rest:match("^(%S*)%s*(.-)$")
        sub = sub:lower()
        if (sub == "add" or sub == "remove") and name ~= "" then
            for i = #d.cvars, 1, -1 do if d.cvars[i]:lower() == name:lower() then table.remove(d.cvars, i) end end
            if sub == "add" then
                if getCVar(name) == nil then Multitool.Print("'" .. name .. "' isn't a game setting in this client"); return end
                d.cvars[#d.cvars + 1] = name
            end
            Multitool.Print(sub == "add" and ("saves now record " .. name) or ("saves no longer record " .. name))
        else
            Multitool.Print("/mtinit cvar add|remove <name>   (recorded now: " .. #d.cvars .. ", see /mtinit probe)")
        end
    elseif lc == "probe" then probe()
    elseif lc == "help" then
        Multitool.Print("/mtinit save [profile] | /mtinit [profile] | list | show [profile] | delete <profile> | layout [name] | cvar add|remove <name> | probe")
    elseif lc == "apply" or lc == "" then apply(rest)
    else apply(input) end
end

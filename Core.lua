-- Multitool core: module registry, saved settings, slash commands.
local ADDON_NAME, ns = ...

local Multitool = {}
ns.Multitool = Multitool
_G.Multitool = Multitool

local modules = {}   -- name -> module table
local order = {}     -- registration order

local function print_(msg)
    print("|cff33ccffMultitool|r: " .. tostring(msg))
end
Multitool.Print = print_

-- Register a module. Fields (all optional except name):
--   desc      short description shown in /mt list
--   defaults  table merged into MultitoolDB.modules[name].settings
--   perCharacter  true = the settings are kept per character (MultitoolDB.characters) instead of
--             account-wide; a character's first login copies the account-wide values in
--   OnInit    called once at PLAYER_LOGIN, after settings are loaded
--   OnEnable  called when the module becomes active
--   OnDisable called when the module is turned off (undo hooks/frames here)
function Multitool:RegisterModule(name, mod)
    if modules[name] then
        error("Multitool: module '" .. name .. "' already registered", 2)
    end
    mod.name = name
    modules[name] = mod
    order[#order + 1] = name
    return mod
end

function Multitool:GetModule(name) return modules[name] end

local function modState(name)
    local db = MultitoolDB.modules
    db[name] = db[name] or { enabled = true, settings = {} }
    return db[name]
end

function Multitool:IsEnabled(name)
    return MultitoolDB and modState(name).enabled
end

-- Settings table for a module. Per-character modules keep theirs under the character's own entry;
-- the first time a character loads one it starts from a copy of the old account-wide settings.
local function settingsFor(name)
    local st = modState(name)
    local mod = modules[name]
    if not (mod and mod.perCharacter) then return st.settings end
    local key = UnitName("player") .. "-" .. GetRealmName()
    MultitoolDB.characters = MultitoolDB.characters or {}
    local char = MultitoolDB.characters[key] or {}
    MultitoolDB.characters[key] = char
    char[name] = char[name] or CopyTable(st.settings)
    return char[name]
end

function Multitool:GetSettings(name)
    return settingsFor(name)
end

function Multitool:SetEnabled(name, enabled)
    local mod = modules[name]
    if not mod then return false end
    local st = modState(name)
    if st.enabled == enabled then return true end
    st.enabled = enabled
    if enabled then
        if mod.OnEnable then mod:OnEnable() end
    else
        if mod.OnDisable then mod:OnDisable() end
    end
    return true
end

local function initModules()
    for _, name in ipairs(order) do
        local mod = modules[name]
        local st = modState(name)
        local settings = settingsFor(name)
        for k, v in pairs(mod.defaults or {}) do
            if settings[k] == nil then settings[k] = type(v) == "table" and CopyTable(v) or v end
        end
        mod.settings = settings
        -- Each step is isolated: a module that fails must not stop the ones after it from loading.
        if mod.OnInit then
            local ok, err = pcall(mod.OnInit, mod)
            if not ok then print_(("module %s failed in OnInit: %s"):format(name, tostring(err))) end
        end
        if st.enabled and mod.OnEnable then
            local ok, err = pcall(mod.OnEnable, mod)
            if not ok then print_(("module %s failed in OnEnable: %s"):format(name, tostring(err))) end
        end
    end
end

local frame = CreateFrame("Frame")
frame:RegisterEvent("PLAYER_LOGIN")
frame:SetScript("OnEvent", function()
    MultitoolDB = MultitoolDB or {}
    MultitoolDB.modules = MultitoolDB.modules or {}
    initModules()
end)

-- Slash commands: /mtool, /multitool
-- Not "/mt": Blizzard's built-in /mt (maintank) shadows it.
SLASH_MULTITOOL1 = "/mtool"
SLASH_MULTITOOL2 = "/multitool"
SlashCmdList["MULTITOOL"] = function(input)
    local cmd, arg = (input or ""):match("^%s*(%S*)%s*(.-)%s*$")
    cmd = cmd:lower()

    if cmd == "list" or cmd == "" then
        if #order == 0 then print_("no modules registered") end
        for _, name in ipairs(order) do
            local state = Multitool:IsEnabled(name) and "|cff00ff00on|r" or "|cffff4444off|r"
            print_(("%s [%s] %s"):format(name, state, modules[name].desc or ""))
        end
        print_("usage: /mtool list | on <module> | off <module> | toggle <module>")
    elseif cmd == "on" or cmd == "off" or cmd == "toggle" then
        local name
        for n in pairs(modules) do
            if n:lower() == arg:lower() then name = n break end
        end
        if not name then
            print_("unknown module '" .. arg .. "'")
            return
        end
        local want
        if cmd == "toggle" then want = not Multitool:IsEnabled(name) else want = (cmd == "on") end
        Multitool:SetEnabled(name, want)
        print_(name .. (want and " enabled" or " disabled"))
    else
        print_("unknown command '" .. cmd .. "' (try /mtool list)")
    end
end

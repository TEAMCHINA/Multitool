-- Fishing: one-button fishing. With a fishing pole in hand, the Interact key casts Fishing.
-- Once the line is out it's the plain Interact key again, which reels in the bobber (it's the
-- soft interact target). Done with an override binding that only exists while it should, so the
-- key is never anything but Interact with no pole, in combat, or when something else is there
-- to interact with.
-- Adapted from https://gist.github.com/joedrago/f6910b8c5aa9aa9f36ae420eb38caa56
local _, ns = ...
local Multitool = ns.Multitool

local Fishing = Multitool:RegisterModule("Fishing", {
    desc = "Interact key casts Fishing while a fishing pole is equipped.",
})

local FISHING_ID = 7620 -- Fishing (any rank: casting by name picks the highest)
local fishingName = "Fishing"

local button -- secure button the Interact key is bound to (created in OnInit)
local owner = CreateFrame("Frame")
local inCombat = false
local enabled = false

local function getItemInfoInstant(item)
    if C_Item and C_Item.GetItemInfoInstant then
        return C_Item.GetItemInfoInstant(item)
    end
    return GetItemInfoInstant(item)
end

local function holdingPole()
    local id = GetInventoryItemID("player", INVSLOT_MAINHAND or 16)
    if not id then
        return false
    end
    local _, _, _, _, _, classID, subclassID = getItemInfoInstant(id)
    -- Fall back to the raw ids (weapon = 2, fishing pole = 20) if the Enums are missing.
    local weapon = Enum and Enum.ItemClass and Enum.ItemClass.Weapon or 2
    local pole = Enum and Enum.ItemWeaponSubclass and Enum.ItemWeaponSubclass.Fishingpole or 20
    return classID == weapon and subclassID == pole
end

local function fishing()
    return UnitChannelInfo("player") == fishingName
end

local function update()
    if not enabled or inCombat or InCombatLockdown() then
        return -- bindings are locked; the key was handed back when combat started
    end
    ClearOverrideBindings(owner)
    -- A soft interact target means something's right there (the bobber, a mailbox, an NPC, loot),
    -- so the key does that instead.
    if not holdingPole() or fishing() or UnitExists("softinteract") then
        return
    end
    for _, key in ipairs({ GetBindingKey("INTERACTTARGET") }) do
        SetOverrideBindingClick(owner, true, key, "MultitoolFishButton")
    end
end

local function onEvent(_, event)
    if event == "PLAYER_REGEN_DISABLED" then
        -- Still allowed here: lockdown starts right after this event.
        inCombat = true
        ClearOverrideBindings(owner)
        return
    elseif event == "PLAYER_REGEN_ENABLED" then
        inCombat = false
    end
    update()
end

function Fishing:OnInit()
    fishingName = (C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(FISHING_ID))
        or (GetSpellInfo and GetSpellInfo(FISHING_ID))
        or "Fishing"
    button = CreateFrame("Button", "MultitoolFishButton", UIParent, "SecureActionButtonTemplate")
    button:SetSize(1, 1)
    button:SetPoint("CENTER")
    button:EnableMouse(false)
    -- Both edges, so the cast follows the ActionButtonUseKeyDown setting like any action button.
    button:RegisterForClicks("AnyUp", "AnyDown")
    button:SetAttribute("type", "spell")
    button:SetAttribute("spell", fishingName)
    owner:SetScript("OnEvent", onEvent)
end

function Fishing:OnEnable()
    enabled = true
    inCombat = InCombatLockdown() and true or false
    owner:RegisterEvent("PLAYER_ENTERING_WORLD")
    owner:RegisterEvent("PLAYER_EQUIPMENT_CHANGED")
    owner:RegisterEvent("UPDATE_BINDINGS")
    owner:RegisterEvent("PLAYER_REGEN_DISABLED")
    owner:RegisterEvent("PLAYER_REGEN_ENABLED")
    owner:RegisterUnitEvent("UNIT_SPELLCAST_CHANNEL_START", "player")
    owner:RegisterUnitEvent("UNIT_SPELLCAST_CHANNEL_STOP", "player")
    if not C_EventUtils or not C_EventUtils.IsEventValid
        or C_EventUtils.IsEventValid("PLAYER_SOFT_INTERACT_CHANGED") then
        owner:RegisterEvent("PLAYER_SOFT_INTERACT_CHANGED")
    end
    update()
end

function Fishing:OnDisable()
    enabled = false
    owner:UnregisterAllEvents()
    -- In combat the binding was already handed back at combat start, so nothing to clear.
    if not InCombatLockdown() then
        ClearOverrideBindings(owner)
    end
end

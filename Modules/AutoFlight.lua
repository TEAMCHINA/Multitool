-- AutoFlight: talking to a flight master opens the flight map straight away instead of stopping at
-- the "Show me where I can fly" line. Not when the flight master has quests for you (handed in or
-- offered), so those aren't skipped. Hold Shift while talking to them to get the normal window.
local _, ns = ...
local Multitool = ns.Multitool

local AutoFlight = Multitool:RegisterModule("AutoFlight", {
    desc = "Flight masters open the flight map directly (hold Shift to skip).",
})

local TAXI_ICON = 132057 -- Interface\GossipFrame\TaxiGossipIcon

local frame = CreateFrame("Frame")

local function hasQuests()
    local G = C_GossipInfo
    return (G.GetNumActiveQuests and G.GetNumActiveQuests() or 0) > 0
        or (G.GetNumAvailableQuests and G.GetNumAvailableQuests() or 0) > 0
end

local function onGossip()
    if not Multitool:IsEnabled("AutoFlight") or IsShiftKeyDown() then return end
    if not (C_GossipInfo and C_GossipInfo.GetOptions) or hasQuests() then return end
    for _, opt in ipairs(C_GossipInfo.GetOptions() or {}) do
        if opt.icon == TAXI_ICON or opt.type == "taxi" then
            C_GossipInfo.SelectOption(opt.gossipOptionID)
            return
        end
    end
end

frame:SetScript("OnEvent", onGossip)

function AutoFlight:OnEnable()
    frame:RegisterEvent("GOSSIP_SHOW")
end

function AutoFlight:OnDisable()
    frame:UnregisterAllEvents()
end

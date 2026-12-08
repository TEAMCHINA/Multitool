-- RestIndicator: "Resting..." in green at the top center of the screen while you're in a rest area
-- (an inn or a city). Gone as soon as you leave.
local _, ns = ...
local Multitool = ns.Multitool

local RestIndicator = Multitool:RegisterModule("RestIndicator", {
    desc = "Shows \"Resting...\" at the top of the screen while in a rest area.",
})

local frame = CreateFrame("Frame")
local KEY = "rest"

local function update()
    if Multitool:IsEnabled("RestIndicator") and IsResting() then
        Multitool.ShowText(KEY, "Resting...", { color = { 0.1, 1, 0.1 }, size = 24, y = -60 }) -- stays until hidden
    else
        Multitool.HideText(KEY)
    end
end

function RestIndicator:OnInit()
    frame:SetScript("OnEvent", update)
end

function RestIndicator:OnEnable()
    frame:RegisterEvent("PLAYER_UPDATE_RESTING")
    frame:RegisterEvent("PLAYER_ENTERING_WORLD")
    update()
end

function RestIndicator:OnDisable()
    frame:UnregisterAllEvents()
    update()
end

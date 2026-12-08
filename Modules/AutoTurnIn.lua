-- AutoTurnIn: hands in completed quests when there's no reward to choose. Picks the completed quest
-- from the NPC's list, clicks Continue, and Complete Quest (taking the reward when there's only
-- one). With a real choice of rewards it stops and leaves the choice to you.
-- Hold Shift while talking to the NPC to do it all by hand.
local _, ns = ...
local Multitool = ns.Multitool

local AutoTurnIn = Multitool:RegisterModule("AutoTurnIn", {
    desc = "Turns in completed quests with no reward choice (hold Shift to skip).",
})

local frame = CreateFrame("Frame")

local function skip()
    return IsShiftKeyDown()
end

-- Gossip NPCs (most of them): pick the first completed quest.
local function onGossip()
    if not (C_GossipInfo and C_GossipInfo.GetActiveQuests) then return false end
    for _, q in ipairs(C_GossipInfo.GetActiveQuests() or {}) do
        if q.isComplete then
            C_GossipInfo.SelectActiveQuest(q.questID)
            return true
        end
    end
    return false
end

-- Quest-greeting NPCs (the older list window).
local function onGreeting()
    for i = 1, GetNumActiveQuests() do
        local _, isComplete = GetActiveTitle(i)
        if isComplete then
            SelectActiveQuest(i)
            return
        end
    end
end

frame:SetScript("OnEvent", function(_, event)
    if not Multitool:IsEnabled("AutoTurnIn") or skip() then return end
    if event == "GOSSIP_SHOW" then
        onGossip()
    elseif event == "QUEST_GREETING" then
        onGreeting()
    elseif event == "QUEST_PROGRESS" then
        if IsQuestCompletable() then CompleteQuest() end
    elseif event == "QUEST_COMPLETE" then
        local choices = GetNumQuestChoices()
        if choices <= 1 then GetQuestReward(choices) end
    end
end)

function AutoTurnIn:OnEnable()
    for _, e in ipairs({ "GOSSIP_SHOW", "QUEST_GREETING", "QUEST_PROGRESS", "QUEST_COMPLETE" }) do
        frame:RegisterEvent(e)
    end
end

function AutoTurnIn:OnDisable()
    frame:UnregisterAllEvents()
end

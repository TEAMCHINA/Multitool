-- Disenchant results by item level, for RecipeValue's tooltip lines.
-- Sources (Wowhead has no such table): percentages and bands from the Warcraft Wiki's
-- "Disenchanting tables" (keyed on ITEM LEVEL, pre-BfA, Classic range 5-65 here), result item IDs
-- and names from wow-professions.com's WoW Forever disenchanting guide. That guide keys on REQUIRED
-- LEVEL instead, so the bands may sit a little differently in this client; /mtrecipe shows the item
-- level used so a result can be checked against a real disenchant.
-- Each band: { lowest ilvl, highest ilvl, { item, percent, min qty, max qty }, ... }
local _, ns = ...

local ITEM = {
    strange = { 10940, "Strange Dust" }, soul = { 11083, "Soul Dust" }, vision = { 11137, "Vision Dust" },
    dream = { 11176, "Dream Dust" }, illusion = { 16204, "Illusion Dust" },
    lMagic = { 10938, "Lesser Magic Essence" }, gMagic = { 10939, "Greater Magic Essence" },
    lAstral = { 10998, "Lesser Astral Essence" }, gAstral = { 11082, "Greater Astral Essence" },
    lMystic = { 11134, "Lesser Mystic Essence" }, gMystic = { 11135, "Greater Mystic Essence" },
    lNether = { 11174, "Lesser Nether Essence" }, gNether = { 11175, "Greater Nether Essence" },
    lEternal = { 16202, "Lesser Eternal Essence" }, gEternal = { 16203, "Greater Eternal Essence" },
    sGlimmer = { 10978, "Small Glimmering Shard" }, lGlimmer = { 11084, "Large Glimmering Shard" },
    sGlow = { 11138, "Small Glowing Shard" }, lGlow = { 11139, "Large Glowing Shard" },
    sRadiant = { 11177, "Small Radiant Shard" }, lRadiant = { 11178, "Large Radiant Shard" },
    sBrilliant = { 14343, "Small Brilliant Shard" }, lBrilliant = { 14344, "Large Brilliant Shard" },
    nexus = { 20725, "Nexus Crystal" },
}

local function band(lo, hi, ...)
    local results = {}
    for _, r in ipairs({ ... }) do
        local item = ITEM[r[1]]
        results[#results + 1] = { id = item[1], name = item[2], pct = r[2], min = r[3], max = r[4] or r[3] }
    end
    return { lo = lo, hi = hi, results = results }
end

local ARMOR = {  -- uncommon armor: mostly dust
    band(5, 15,  { "strange", 80, 1, 2 }, { "lMagic", 20, 1, 2 }),
    band(16, 20, { "strange", 75, 2, 3 }, { "gMagic", 20, 1, 2 }, { "sGlimmer", 5, 1 }),
    band(21, 25, { "strange", 75, 4, 6 }, { "lAstral", 15, 1, 2 }, { "sGlimmer", 10, 1 }),
    band(26, 30, { "soul", 75, 1, 2 }, { "gAstral", 20, 1, 2 }, { "lGlimmer", 5, 1 }),
    band(31, 35, { "soul", 75, 2, 5 }, { "lMystic", 20, 1, 2 }, { "sGlow", 5, 1 }),
    band(36, 40, { "vision", 75, 1, 2 }, { "gMystic", 20, 1, 2 }, { "lGlow", 5, 1 }),
    band(41, 45, { "vision", 75, 2, 5 }, { "lNether", 20, 1, 2 }, { "sRadiant", 5, 1 }),
    band(46, 50, { "dream", 75, 1, 2 }, { "gNether", 20, 1, 2 }, { "lRadiant", 5, 1 }),
    band(51, 55, { "dream", 75, 2, 5 }, { "lEternal", 20, 1, 2 }, { "sBrilliant", 5, 1 }),
    band(56, 60, { "illusion", 75, 1, 2 }, { "gEternal", 20, 1, 2 }, { "lBrilliant", 5, 1 }),
}

local WEAPON = {  -- uncommon weapons: mostly essence
    band(6, 15,  { "strange", 20, 1, 2 }, { "lMagic", 80, 1, 2 }),
    band(16, 20, { "strange", 20, 2, 3 }, { "gMagic", 75, 1, 2 }, { "sGlimmer", 5, 1 }),
    band(21, 25, { "strange", 15, 4, 6 }, { "lAstral", 75, 1, 2 }, { "sGlimmer", 10, 1 }),
    band(26, 30, { "soul", 20, 1, 2 }, { "gAstral", 75, 1, 2 }, { "lGlimmer", 5, 1 }),
    band(31, 35, { "soul", 20, 2, 5 }, { "lMystic", 75, 1, 2 }, { "sGlow", 5, 1 }),
    band(36, 40, { "vision", 20, 1, 2 }, { "gMystic", 75, 1, 2 }, { "lGlow", 5, 1 }),
    band(41, 45, { "vision", 20, 2, 5 }, { "lNether", 75, 1, 2 }, { "sRadiant", 5, 1 }),
    band(46, 50, { "dream", 20, 1, 2 }, { "gNether", 75, 1, 2 }, { "lRadiant", 5, 1 }),
    band(51, 55, { "dream", 22, 2, 5 }, { "lEternal", 75, 1, 2 }, { "sBrilliant", 3, 1 }),
    band(56, 60, { "illusion", 22, 1, 2 }, { "gEternal", 75, 1, 2 }, { "lBrilliant", 3, 1 }),
}

local RARE = {  -- armor and weapons alike
    band(1, 25,  { "sGlimmer", 100, 1 }),
    band(26, 30, { "lGlimmer", 100, 1 }),
    band(31, 35, { "sGlow", 100, 1 }),
    band(36, 40, { "lGlow", 100, 1 }),
    band(41, 45, { "sRadiant", 100, 1 }),
    band(46, 50, { "lRadiant", 100, 1 }),
    band(51, 55, { "sBrilliant", 100, 1 }),
    band(56, 65, { "lBrilliant", 99.5, 1 }, { "nexus", 0.5, 1 }),
}

local EPIC = {
    band(40, 45, { "sRadiant", 100, 2, 4 }),
    band(46, 50, { "lRadiant", 100, 2, 4 }),
    band(51, 55, { "sBrilliant", 100, 2, 4 }),
    band(56, 60, { "nexus", 100, 1 }),
    band(61, 65, { "nexus", 100, 1, 2 }),
}

local function find(bands, ilvl)
    for _, b in ipairs(bands) do
        if ilvl >= b.lo and ilvl <= b.hi then return b.results end
    end
end

-- Possible disenchant results (list of { id, name, pct, min, max }) for an item, or nil when it
-- can't be disenchanted or its level is outside the table. classID: 4 armor, 2 weapon.
function ns.DisenchantResults(classID, quality, ilvl)
    if type(ilvl) ~= "number" then return nil end
    if classID ~= 2 and classID ~= 4 then return nil end
    if quality == 2 then return find(classID == 4 and ARMOR or WEAPON, ilvl) end
    if quality == 3 then return find(RARE, ilvl) end
    if quality == 4 then return find(EPIC, ilvl) end
end

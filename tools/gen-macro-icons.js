// Builds MacroIconData.lua: searchable info for every icon the macro picker offers.
//
// usage: node gen-macro-icons.js <icons.csv> <db2 dir> <Multitool SavedVariables (MultitoolDB)> <out.lua>
//
//   icons.csv          wow-listfile lines filtered to interface/icons ("fileID;path")
//   db2 dir            wago.tools CSV exports for the client build: SpellName, SpellMisc,
//                      SkillLineAbility, SkillLine, ChrClasses, Item, ItemSparse,
//                      ItemClass, ItemSubClass
//   SavedVariables     WTF/.../SavedVariables/Multitool.lua after `/mticons dump`
const fs = require("fs");
const path = require("path");

const MAX_SPELLS = 8;
const MAX_ITEMS = 8;

const [iconsCsv, db2Dir, savedVars, outFile] = process.argv.slice(2);
if (!outFile) {
    console.error("usage: node gen-macro-icons.js <icons.csv> <db2 dir> <SavedVariables> <out.lua>");
    process.exit(1);
}

function parseCsv(file) {
    const text = fs.readFileSync(file, "utf8");
    const rows = [];
    let row = [], field = "", quoted = false;
    for (let i = 0; i < text.length; i++) {
        const c = text[i];
        if (quoted) {
            if (c === '"' && text[i + 1] === '"') { field += '"'; i++; }
            else if (c === '"') quoted = false;
            else field += c;
        } else if (c === '"') quoted = true;
        else if (c === ",") { row.push(field); field = ""; }
        else if (c === "\n") { row.push(field.replace(/\r$/, "")); rows.push(row); row = []; field = ""; }
        else field += c;
    }
    if (field || row.length) { row.push(field); rows.push(row); }
    const header = rows.shift();
    return rows.filter((r) => r.length > 1).map((r) => Object.fromEntries(header.map((h, i) => [h, r[i]])));
}

const db = (table) => parseCsv(path.join(db2Dir, table + ".csv"));
const clean = (s) => (s || "").replace(/[\t\r\n]+/g, " ").trim();

// Internal/test data that only adds noise to search results.
const JUNK = /\[DNT\]|\(DND\)|\bDEPRECATED\b|\(OLD\)|\bTEST\b|\[PH\]/i;
const useful = (s) => s && !JUNK.test(s);

// Demon skill lines carry no class mask.
const WARLOCK_PETS = /^Pet - (Imp|Voidwalker|Succubus|Felhunter|Felguard|Doomguard|Infernal)$/;

// --- client icon lists ---------------------------------------------------------

const svText = fs.readFileSync(savedVars, "utf8");
function clientList(key) {
    const m = svText.match(new RegExp(`\\["${key}"\\] = \\{([\\s\\S]*?)\\n\\s*\\}`));
    return m ? m[1].split(/[\s,]+/).map((s) => s.replace(/--.*$/, "")).filter((s) => /^\d+$/.test(s)) : [];
}
const kinds = new Map(); // fileID -> Set of "spell" | "item"
for (const [key, kind] of [["looseSpell", "spell"], ["spell", "spell"], ["looseItem", "item"], ["item", "item"]]) {
    for (const id of clientList(key)) {
        if (!kinds.has(id)) kinds.set(id, new Set());
        kinds.get(id).add(kind);
    }
}
if (kinds.size === 0) {
    console.error("no icon lists found in SavedVariables; run /mticons dump and /reload first");
    process.exit(1);
}

// --- file names ----------------------------------------------------------------

const fileNames = new Map();
for (const line of fs.readFileSync(iconsCsv, "utf8").split(/\r?\n/)) {
    const m = line.match(/^(\d+);interface\/icons\/(.+?)(\.blp)?$/i);
    if (m) fileNames.set(m[1], m[2]);
}

// --- spells --------------------------------------------------------------------

const classByBit = new Map(db("ChrClasses").map((c) => [1 << (Number(c.ID) - 1), c.Name_lang]));
const singleClass = (mask) => classByBit.get(Number(mask)) || null;

const skillLines = new Map(db("SkillLine").map((s) => [s.ID, s]));
const abilities = db("SkillLineAbility");

// Class skill lines rarely say which class they belong to, so take the class most of
// their abilities are restricted to.
const skillClass = new Map();
{
    const votes = new Map();
    for (const a of abilities) {
        const cls = singleClass(a.ClassMask);
        if (!cls) continue;
        const v = votes.get(a.SkillLine) || new Map();
        v.set(cls, (v.get(cls) || 0) + 1);
        votes.set(a.SkillLine, v);
    }
    for (const [line, v] of votes) {
        skillClass.set(line, [...v].sort((x, y) => y[1] - x[1])[0][0]);
    }
    for (const [id, line] of skillLines) {
        if (WARLOCK_PETS.test(line.DisplayName_lang)) skillClass.set(id, "Warlock");
    }
}

const spellContexts = new Map(); // spellID -> [context]
for (const a of abilities) {
    const line = skillLines.get(a.SkillLine);
    if (!line || !useful(line.DisplayName_lang)) continue;
    let context = clean(line.DisplayName_lang);
    if (line.CategoryID === "7") {
        const cls = singleClass(a.ClassMask) || skillClass.get(a.SkillLine);
        if (cls && cls !== context) context = cls + " " + context;
    }
    const list = spellContexts.get(a.Spell) || [];
    if (!list.includes(context)) list.push(context);
    spellContexts.set(a.Spell, list);
}

const spellNames = new Map(db("SpellName").map((r) => [r.ID, clean(r.Name_lang)]));
const iconSpells = new Map(); // fileID -> [{ name, context, ranked }]
for (const r of db("SpellMisc")) {
    const icon = r.SpellIconFileDataID;
    const name = spellNames.get(r.SpellID);
    if (!icon || icon === "0" || !useful(name)) continue;
    const contexts = spellContexts.get(r.SpellID);
    const list = iconSpells.get(icon) || [];
    list.push({ id: Number(r.SpellID), name, context: contexts ? contexts.join(", ") : "", ranked: !!contexts });
    iconSpells.set(icon, list);
}

// --- items ---------------------------------------------------------------------

const itemClasses = new Map(db("ItemClass").map((c) => [c.ClassID, clean(c.ClassName_lang)]));
const itemSubClasses = new Map(db("ItemSubClass").map((s) => [s.ClassID + ":" + s.SubClassID, clean(s.DisplayName_lang || s.VerboseName_lang)]));
const itemNames = new Map(db("ItemSparse").map((r) => [r.ID, clean(r.Display_lang)]));

const iconItems = new Map(); // fileID -> [{ name, context }]
for (const r of db("Item")) {
    const icon = r.IconFileDataID;
    const name = itemNames.get(r.ID);
    if (!icon || icon === "0" || !useful(name)) continue;
    const cls = itemClasses.get(r.ClassID);
    const sub = itemSubClasses.get(r.ClassID + ":" + r.SubclassID);
    const context = [cls, sub && sub !== cls ? sub : null].filter(Boolean).join(", ");
    const list = iconItems.get(icon) || [];
    list.push({ id: Number(r.ID), name, context });
    iconItems.set(icon, list);
}

// --- output --------------------------------------------------------------------

// Icons the picker adds from the spellbook may not be in the client lists.
for (const [icon, spells] of iconSpells) {
    if (!kinds.has(icon) && spells.some((s) => s.ranked)) kinds.set(icon, new Set(["spell"]));
}

// Entries arrive best-first, so a name keeps its first (most specific) context.
function describe(entries, label, max) {
    const seen = new Set();
    const lines = [];
    for (const e of entries) {
        if (seen.has(e.name)) continue;
        seen.add(e.name);
        lines.push(label + ": " + e.name + (e.context ? " (" + e.context + ")" : ""));
    }
    if (lines.length > max) {
        const extra = lines.length - max;
        return [...lines.slice(0, max), `+${extra} more ${label.toLowerCase()}${extra === 1 ? "" : "s"}`];
    }
    return lines;
}

const rows = [];
const stats = { icons: 0, withName: 0, withSpell: 0, withItem: 0 };
const ids = [...kinds.keys()].sort((a, b) => Number(a) - Number(b));
for (const id of ids) {
    const kind = [...kinds.get(id)].sort().join(" ");
    const file = fileNames.get(id) || "";
    const spells = (iconSpells.get(id) || []).sort((a, b) => (b.ranked - a.ranked) || (a.id - b.id));
    const items = (iconItems.get(id) || []).sort((a, b) => a.id - b.id);
    const lines = [...describe(spells, "Spell", MAX_SPELLS), ...describe(items, "Item", MAX_ITEMS)];
    stats.icons++;
    if (file) stats.withName++;
    if (spells.length) stats.withSpell++;
    if (items.length) stats.withItem++;
    rows.push([id, kind, file, ...lines].join("\t"));
}

const body = rows.join("\n");
if (body.includes("]==]")) {
    console.error("data contains the long-string terminator; pick a longer level");
    process.exit(1);
}

const lua = [
    "-- Generated by tools/gen-macro-icons.js; do not edit by hand.",
    "-- One icon per line: fileID, kind, file name, then descriptive lines, tab separated.",
    "local _, MT = ...",
    "MT.macroIconData = [==[",
    body,
    "]==]",
    "",
].join("\n");
fs.writeFileSync(outFile, lua);
console.log(JSON.stringify(stats), (Buffer.byteLength(lua) / 1024 / 1024).toFixed(2) + " MB");

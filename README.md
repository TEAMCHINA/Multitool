# Multitool

A grab-bag of small quality-of-life modules for WoW Forever (Interface 16001). Each module can be
turned on or off on its own.

## Install

1. Extract (or copy) this folder so it is named `Multitool`, directly inside the game's AddOns folder:

   `World of Warcraft\_forever_\Interface\AddOns\Multitool\Multitool.toc`

   (The `.toc` must sit one level below `AddOns\Multitool`, not in a nested folder such as
   `Multitool\Multitool-main`.)
2. Start the game, or `/reload` if it's already running. Check the AddOns list at character select
   that Multitool is enabled.

Optional addons that some modules use:

- **Auctionator** – needed for RecipeValue, WaylaidCrates and AuctionSearch, which do nothing without it.
- **ForeverDungeonJournal** – needed for DungeonJournalExtras.

## Managing modules

All modules start enabled. Settings are saved per account in `MultitoolDB`.

| Command | What it does |
| --- | --- |
| `/mtool list` | Lists every module and whether it is on or off |
| `/mtool on <module>` | Turns a module on |
| `/mtool off <module>` | Turns a module off |
| `/mtool toggle <module>` | Flips a module |

(`/multitool` works the same. `/mt` is not used because Blizzard's own `/mt` takes it.)

Key binding: **Key Bindings → AddOns → Multitool → Toggle auction search**.

## Modules

### Group finder and social

| Module | What it does |
| --- | --- |
| **GroupFinder** | Adds filters and sorting to the group finder: role buttons, a **Groups** show/hide button with a dropdown (hide groups containing chosen classes, require min/max tanks, healers and DPS), a **Classes** filter for individual listings, minimum level, a description text filter under the window, and the listing description shown next to the playstyle on each row. `/mtgf` is a debug probe. |
| **MailDigest** | After **Open All** on the mailbox, records who sent you what and summarises auction gold (sales, outbids, returns, purchases). `/mtmail` opens the digest window with navigation between saved digests; `/mtmail clear` deletes them. |

### Auction house and prices (the first three need Auctionator)

| Module | What it does |
| --- | --- |
| **AuctionSearch** | Search Auctionator's saved scan data by item name: last-scan price, 3 and 7 day averages, number listed and data age. Each gear suffix is its own row. `/mtah` (or the key binding) toggles the window; `/mtah flurry axe` opens it with a search. `/mtah debug` shows its state. |
| **RecipeValue** | Pattern tooltips show craft cost, the crafted item's vendor price, its auction price with the number currently listed, the AH cut and profit. Tooltips of disenchantable gear (uncommon and up) show the chance, quantity and Auctionator price of each material and the average disenchant value. `/mtrecipe` dumps the data the game reports for the last pattern hovered. |
| **WaylaidCrates** | Waylaid Crate tooltips list every item that can fill the crate with its auction price for the whole stack, cheapest in green. `/mtcrate` explains why a fill has no price. |
| **AHWatcher** | While the auction house is open, searches for one item every so often and sounds a warning when it appears at or below your price. Panel sits beside the Buy tab. |

### Items and inventory

| Module | What it does |
| --- | --- |
| **BulkBuy** | Shift-click a vendor item to buy any quantity, across multiple stacks. Items sold in bundles are bought in whole bundles; items costing currency or other items work too. |
| **QuestItemCleanup** | `/mtqi` lists quest items in your bags that no quest in your log needs. **[ignore]** moves an item to a grey section at the bottom; **[restore]** brings it back; **[delete]** asks before deleting. |
| **AppearanceTip** | Item tooltips say whether you have collected the item's appearance. |
| **PickLock** | Rogue: a Pick Lock button under the trade window for a lockbox in the no-trade slot. The Interact key does the same: the first press casts Pick Lock, the next accepts the trade. |

### Questing and travel

| Module | What it does |
| --- | --- |
| **QuestZone** | Objective tracker lists the current zone's quests first, tracking them if needed. |
| **AutoTurnIn** | Turns in completed quests that have no reward choice. Hold Shift to skip. |
| **AutoFlight** | Flight masters open the flight map directly. Hold Shift to skip. |
| **NextFlight** | Pick a flight destination ahead of time; it is taken the next time a flight map opens. |
| **StealthPing** | While stealthed, loops a sonar ping near mobs on your see-stealth list and lists them in a movable window. Off in parties unless you confirm. |
| **SwipeHistory** | Movable window of the last 10 units you mouse-overed. Click to target, right-click to skull; optional PvP-only mode (on by default in battlegrounds). |
| **PersonalSpace** | On-screen alert and sound when a friendly player is within a few yards (default 8), for dodging splash damage. Group members use exact distance; others use friendly nameplates. |
| **PoisonMaint** | Keep a set number of each poison on you; a key (or `/mtpoison craft`) crafts one missing poison per press. Poisons are learned by opening your Poisons window once. |
| **Init** | Save your settings (game settings, chat windows, action bars, Edit Mode layout, Multitool settings) as named profiles and apply one on a new character. |
| **Fishing** | With a fishing pole equipped, the Interact key casts Fishing, then reels in the bobber. |

### Alerts and tracking

| Module | What it does |
| --- | --- |
| **LootReminder** | Chime and on-screen reminder to loot each dungeon boss. `/mtlr test` previews it. |
| **SaltShaker** | Warns when the Salt Shaker is off cooldown and you are in a rest area. `/mtss` tests the warning. |
| **RestIndicator** | Shows "Resting..." at the top of the screen in a rest area. |
| **GoldTracker** | Gold gained, time and gold per hour since login. `/mtgt [show\|hide\|reset]`; with no argument it toggles the window. |
| **XPTracker** | Like the gold tracker, for experience: XP gained, time and XP per hour, plus the last 5 kills with mob level, name, XP given and how many such kills a level would take. Rested XP is tracked separately: kills with a bonus show in light blue, the rate tooltip splits it out, and time and kills to level count the bonus only while the rested pool lasts. Hidden by default at level 60. `/mtxp [show\|hide\|reset\|debug]`; with no argument it toggles the window. |
| **MobScanner** | Type a creature name into the strip under the world map (M) and press Scan. As you move, the units the game shows you are checked against it, and when a living one turns up you get the klaxon and a line at the top of the screen. A minimap button shows scanning (click to stop). |

### Interface helpers

| Module | What it does |
| --- | --- |
| **MacroIcons** | Search box and hover tooltips for the macro icon picker. `/mticons dump` is a developer command. |
| **DungeonJournalExtras** | Ctrl-click boss loot in ForeverDungeonJournal's tracker to preview it. |
| **Example** | Template module for writing new ones. Safe to delete. |

## Slash command reference

Diagnostic commands open Multitool's copy window (select all, copy, paste) instead of printing to chat.

| Command | Module | What it does |
| --- | --- | --- |
| `/mtool list` | core | Lists modules and their on/off state (`/multitool` is the same) |
| `/mtool on\|off\|toggle <module>` | core | Turns a module on or off |
| `/mtah [text]` | AuctionSearch | Toggles the auction search window; with text, opens it already searching for that |
| `/mtah debug` | AuctionSearch | Shows whether Auctionator's data is available and how far the index has got |
| `/mtbb` | BulkBuy | Toggles a chat trace of what happens on a shift-click at a vendor (for debugging) |
| `/mtcrate [item]` | WaylaidCrates | Debug: for a crate (default item 248713), shows each fill's item ID, name and Auctionator price |
| `/mtgf` | GroupFinder | Debug probe: lists the group finder API (`/mtgf api`) and what the game reports for listings |
| `/mtgf members` | GroupFinder | Debug: dumps each result's role summary and member data |
| `/mtgt [show\|hide\|reset]` | GoldTracker | Shows, hides or resets the gold tracker; with no argument toggles the window |
| `/mtxp [show\|hide\|reset\|debug]` | XPTracker | Shows, hides or resets the XP tracker; with no argument toggles the window; `debug` prints how the last kill message and rested pool were read |
| `/mticons dump` | MacroIcons | Developer: saves the client's icon lists for `tools/gen-macro-icons.js` (then `/reload`) |
| `/mtlr` | LootReminder | Plays the loot reminder as a test ("Test Boss") |
| `/mtmail` | MailDigest | Opens the mail digest window |
| `/mtmail clear` | MailDigest | Deletes all saved digests |
| `/mtnext [name\|clear]` | NextFlight | Toggles the next-flight picker; with a name picks that destination, `clear` cancels |
| `/mts add\|remove\|list\|range ...` | StealthPing | Manages the see-stealth list and settings (`/mts` alone shows every option) |
| `/mtswipe [clear\|pvp\|friendly]` | SwipeHistory | Toggles the mouseover history window; `clear` empties it, `pvp` flips PvP-only mode, `friendly` flips tracking friendly units |
| `/mtspace [radius N\|sound on\|off\|combat on\|off\|unlock\|test\|debug]` | PersonalSpace | Toggles the alert; the options set the radius, sound, combat-only, move the alert, test it, or show what the game hides |
| `/mtpoison [craft\|status\|debug\|<poison> <count>]` | PoisonMaint | Opens the poison target window; `craft` crafts one missing poison, `status` shows what is missing, `<poison> <count>` sets a target |
| `/mtinit save [profile]` / `/mtinit [profile]` | Init | Saves this character's settings as a profile / applies a profile (then `/reload`); also `list`, `show`, `delete`, `layout`, `cvar`, `probe` |
| `/mtpl` | PickLock | Toggles a trace of the trade and Pick Lock steps; the log opens afterwards |
| `/mtqi` | QuestItemCleanup | Opens the list of unused quest items |
| `/mtqi reset` | QuestItemCleanup | Clears the ignore list |
| `/mtqz` | QuestZone | Debug: dumps the tracker, zone quests and watch list |
| `/mtrecipe [item]` | RecipeValue | Debug: dumps what the game reports for the last pattern hovered (or the item ID or link given) |
| `/mtscan` | MobScanner | Debug: reports the state of the scan strip and map button |
| `/mtscan test` | MobScanner | Same, and forces the map button on (run it again to turn it off) |
| `/mtss` | SaltShaker | Shows the "SALT SHAKER READY" warning as a test |

Modules with no command: AHWatcher, AppearanceTip, AutoFlight, AutoTurnIn, DungeonJournalExtras,
Example, Fishing, RestIndicator. Their only controls are the on-screen panels, key presses and
on/off through `/mtool`.

## Adding a module

Copy `Modules/Example.lua`, rename it, register it with `Multitool:RegisterModule`, and add the file
to `Multitool.toc`. A module can provide `defaults`, `OnInit`, `OnEnable` and `OnDisable`.

## Layout

- `Core.lua` – module registry, saved settings, `/mtool`
- `Shared.lua` – shared helpers (for example the copyable debug window used by diagnostic commands)
- `Modules/` – one file per module
- `Bindings.xml` – key bindings
- `Media/`, `tools/` – the alert sound and the scripts that generate it and the icon data

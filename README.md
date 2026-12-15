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
| **RecipeValue** | Pattern tooltips show craft cost, the crafted item's vendor price, its auction price with the number currently listed, the AH cut and profit. `/mtrecipe` dumps the data the game reports for the last pattern hovered. |
| **WaylaidCrates** | Waylaid Crate tooltips list every item that can fill the crate with its auction price for the whole stack, cheapest in green. `/mtcrate` explains why a fill has no price. |
| **AHWatcher** | While the auction house is open, searches for one item every so often and sounds a warning when it appears at or below your price. Panel sits beside the Buy tab. |

### Items and inventory

| Module | What it does |
| --- | --- |
| **BulkBuy** | Shift-click a vendor item to buy any quantity, across multiple stacks. |
| **QuestItemCleanup** | `/mtqi` lists quest items in your bags that no quest in your log needs. **[ignore]** moves an item to a grey section at the bottom; **[restore]** brings it back; **[delete]** asks before deleting. |
| **AppearanceTip** | Item tooltips say whether you have collected the item's appearance. |
| **PickLock** | Rogue: a Pick Lock button for lockboxes sitting in the trade window's no-trade slot. |

### Questing and travel

| Module | What it does |
| --- | --- |
| **QuestZone** | Objective tracker lists the current zone's quests first, tracking them if needed. |
| **AutoTurnIn** | Turns in completed quests that have no reward choice. Hold Shift to skip. |
| **AutoFlight** | Flight masters open the flight map directly. Hold Shift to skip. |
| **Fishing** | With a fishing pole equipped, the Interact key casts Fishing, then reels in the bobber. |

### Alerts and tracking

| Module | What it does |
| --- | --- |
| **LootReminder** | Chime and on-screen reminder to loot each dungeon boss. `/mtlr test` previews it. |
| **SaltShaker** | Warns when the Salt Shaker is off cooldown and you are in a rest area. `/mtss` tests the warning. |
| **RestIndicator** | Shows "Resting..." at the top of the screen in a rest area. |
| **GoldTracker** | Gold gained, time and gold per hour since login. `/mtgt [show\|hide\|reset]`; with no argument it toggles the window. |
| **MobScanner** | Type a creature name into the strip under the world map and press Scan; you get an alert when a living one is in view. |

### Interface helpers

| Module | What it does |
| --- | --- |
| **MacroIcons** | Search box and hover tooltips for the macro icon picker. `/mticons dump` is a developer command. |
| **DungeonJournalExtras** | Ctrl-click boss loot in ForeverDungeonJournal's tracker to preview it. |
| **Example** | Template module for writing new ones. Safe to delete. |

## Adding a module

Copy `Modules/Example.lua`, rename it, register it with `Multitool:RegisterModule`, and add the file
to `Multitool.toc`. A module can provide `defaults`, `OnInit`, `OnEnable` and `OnDisable`.

## Layout

- `Core.lua` – module registry, saved settings, `/mtool`
- `Shared.lua` – shared helpers (for example the copyable debug window used by diagnostic commands)
- `Modules/` – one file per module
- `Bindings.xml` – key bindings
- `Media/`, `tools/` – the alert sound and the scripts that generate it and the icon data

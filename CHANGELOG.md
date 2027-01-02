# Changelog

## v2.0.4 (2027-01-02)

- Improved `Modules/BuffAssignments.lua` and `BuffAssignmentsUI.lua` with blessing-name indexing, per-unit range checks, and live class popout row refreshes.
- Updated `Modules/BuffTracker` (`Core.lua`, `Engine.lua`, `Display.lua`, `Options.lua`) and `Core.lua` for WoW Forever 1.60.1 stability and 3-theme polish.

## 2.0.1

### Added
- Darkspear Islands battleground (mapID 2997) support in BGStats.
- WoW Forever custom elixir and scroll aura IDs in BuffData.

### Fixed
- Replaced legacy GetTalentTabInfo inspection with Forever C_Traits Camelot tree inspection for spec-aware buff auto-assign.
- Per-unit Camp Benefits (1229741) tooltip scanning with Enchanted Lute (279976) false-positive filtering.


## 1.11.0

### Added
- Kill Streak is now built into Xius Tracker: ten-tier banners, optional counter plate, voice clips, PvE/PvP filters, and `/xkill`.
- Settings live on the Tracker page in Xius Core under the **Kill Streak** tab.
- Existing `XiusKillStreakDB` settings migrate into Tracker on first load.

### Changed
- Addon title is **Xius Tracker**.
- If the standalone `XiusKillStreak` addon is still enabled, Tracker leaves slash commands, sounds, and banners to that copy until it is uninstalled.

## 1.10.0

### Added
- Farm session tracking with safe gold, estimated loot value, Gold/Hr, and a compact GPH row on the expanding tracker.
- Hover breakdown for safe gold, estimated loot, session time, optional gold-goal ETA, and hourly instance count with drop-off countdown.
- Right-click farm menu plus `/xius` â†’ XP & Rep â†’ Farm / GPH controls for Start, Pause, Resume, New Session, and Reset.
- Session loot list with value/newest sort, item tooltips, and per-item Auto / Vendor Only / Custom Price modes.
- Rolling 5-instances-per-hour lockout, dungeon personal-best timer, last-30 session history, and typical-run medians after repeated clears.
- Optional merchant Sell Session helper that vendors this session's flagged loot and leaves higher-value items in bags.
- Active farm session state persists across reload, logout, and character swaps.

## 1.9.0

### Changed
- Removed legacy pre-1.7.2 SavedVariables migration code from `Config.lua`.
- Updated TOC metadata and documentation.

## 1.7.3
### Fixed
- XP/Rep bar tooltips no longer show literal `ANCHOR_LEFT` text â€” `XiusCore.UI.ShowTooltip` now receives `(owner, anchor, title, body)` in the correct order
- Options open is deferred safely through combat when needed

## 1.7.2
### Changed
- Renamed SavedVariables to `XiusXPRepTrackerDB` / `XiusXPRepTrackerCharDB`
- Stronger Forever secret-value guards, safer XP/Rep rate math, and multi-faction reputation session baselines
- HUD chrome uses Xius Core `ApplyHudBackdrop` when available; font shadows and tooltip polish

## 1.7.0
### Added
- **Lifetime battleground Win/Loss** â€” account-wide `XiusXPRepTrackerDB.bgStats` (`["Warsong Gulch"] = { wins = 0, losses = 0 }`, etc.), keyed by English map name (localized name for unknown maps)
- Match results detected from `GetBattlefieldWinner()` / `PVP_MATCH_COMPLETE` / `UPDATE_BATTLEFIELD_STATUS` against `UnitFactionGroup("player")`, counted once per match (`recordedThisMatch` guard, reload-safe)
- Inside a PvP battleground only (`IsInInstance()` â†’ `"pvp"`): `BG RECORD` / `BG WIN %` replace the REP / REP/HR stat slots, a `BG 14W - 6L (70.0%)` readout appears on the bar, and hover tooltips list the current map plus every tracked battleground
- **Reset BG Stats** button (XP & Reputation tab, with confirmation), `/xxp resetbg`, and `/xxp bg` to list records. Normal **Reset Session** never touches BG records

### Changed
- New file `BGStats.lua`; `XiusXPRepTrackerDB` added to `## SavedVariables`

## 1.6.0
Everything new since the GitHub **1.5.3** release (2026-11-16).

### Added
- **Instance run timer** â€” `INSTANCE TIME` tracks each dungeon/raid entry separately from session time, with soft-reset / new-instance detection (`resetInstanceTimerOnEnter`)
- **Max-level reputation fallback** â€” at cap, auto-picks the watched faction or the highest non-Exalted reputation (Friendship / Renown / Paragon aware)
- **Standing badge + faction picker** â€” click the standing badge for AUTO (highest non-Exalted) or a manual faction; scrollable list with mousewheel on rows
- **Career pace / Overall TTL** â€” per-character career XP stats (`XiusXPRepTrackerCharDB`) blend into a long-term time-to-level estimate
- **Card scale** slider and richer auto-track options (ignore Exalted, only switch out of combat)
- Dedicated **`XiusXPRepTracker_Forever.toc`** (Interface `16001`) plus modern interfaces `120100` / `120105` / `120107`
- Addon icon texture and Xius-styled TOC title

### Fixed / Hardened
- Max-level auto-rep no longer sticks on an Exalted watched faction when `SetWatchedFaction` is blocked (combat / API) â€” displays the scanned best faction directly
- Secret `IsInInstance` results no longer wipe a live instance timer on `/reload`
- Collapsed card â†” expanded drawer seam stays gap-free when card height changes
- Faction / standing / GUID / unit reads use Forever secret-value guards throughout
- Strict **XiusCore** dependency (no deprecated `XiusUI` fallback)

### Changed
- Settings page regrouped (Card, Lock & Expansion, Separate Stats Box, Bars & Colors, Auto Faction Tracking, Instance Run Timer, Session Stats)
- Saved-variables schema bumped to **dbVersion 14**

## 1.5.3
- Requires Xius Core. If Xius Core is not loaded, the addon stays quiet instead of erroring
- Unlock Frames in Xius Core highlights the XP card and stats box so they can be dragged. Locking saves the position and hides the handle
- Faster loot, junk selling, repair, Train All, and max-rank bars stay in Xius Core Quality of Life, so this addon no longer runs a second copy
- The XP card now follows Enable, bar style, card height, bar colors, and auto-track reputation from the Xius Core settings page
- The separate stats box moves beside the settings window instead of sitting underneath it
- The one-second stats tick no longer allocates a timer, and height animation no longer rebuilds the stats grid

## 1.5.2
- Fixed EditMode, `PlayerFrame`, `BuffFrame`, and `DamageMeter` taint by suppressing default Blizzard status bars via `SetAlpha(0)` / `EnableMouse(false)` instead of calling `Hide()` or writing custom keys onto Blizzard frames
- Replaced protected `OpenSettingsPanel` / `Settings.OpenToCategory` calls with a movable standalone Settings dialog (while preserving Blizzard AddOns canvas integration)
- Fixed Kills to Level (`KTL`) in WoW Forever & Modern WoW when combat XP messages contain secret enemy names (`issecretvalue`), and excluded quest XP from `KTL`
- Fixed collapsed XP/rep card ignoring clicks, right-clicks, and Shift-dragging on the left side when stats buttons were hidden underneath
- Fixed level-up session XP calculation under all `PLAYER_XP_UPDATE` / `PLAYER_LEVEL_UP` event orderings
- Fixed `Train All` stopping after the first pass when server latency exceeds 50ms before subsequent ranks unlock
- Fixed `MaxRank` spell variant handling (shapeshift/polymorph subtexts) and added single-pass spellbook lookup with full passive spell detection
- Suppressed `/played` chat output cleanly by temporarily unregistering `TIME_PLAYED_MSG` on chat frames instead of hooking `ChatFrameUtil`
- Batched vendor junk selling (12 items per pass) so large sales never hit server item-lock errors, and delayed auto-repair until junk sale gold lands
- Eliminated per-slot and per-tick table allocations across `Core.lua`, `LootVendor.lua`, and `MaxRank.lua`

## 1.5.1
- Combat updates keep running when the client hides a number from addons
- Faster loot follows the checkbox, and Shift still opens the loot window
- Reputation, paragon, and renown reads no longer stop the tracker if an API call fails
- Max-rank skips passive spells and only counts a bar change that actually sticks
- Action bar, loot, repair, and trainer reads skip values the client will not let addons compare

## 1.5.0
- Loads on modern and Forever only
- Train All buys each skill once, from the bottom of the list, including ranks that unlock after a purchase
- Action bars scan every slot and replace a lower spell rank with the highest rank you know
- Dragging the card or stats box stops when the mouse button is released
- Loot, repair, and gold checks ignore values the client will not let addons read

## 1.3.4
- Fixed separate stats box breaking after `/reload` (stats no longer pile onto the XP bar while the box stays empty)
- Separate box stays correctly attached across login and world loading

## 1.3.3
- Removed the awkward **Opt** header button
- Settings now uses a damage-meter style gear icon next to Reset Session (and on the separate box)
- Softened chrome to a more transparent meter-style panel
- Clearer move hint: **Shift + Left-drag to move**
- Resize grip made smaller and less noticeable

## 1.3.2
- Separate stats box is much smaller by default (~340px wide, compact 3-column layout)
- Added Settings control and move instructions on the separate box
- Saved panel size resets to the new compact default

## 1.3.1
- Added Settings access from the HUD (button + right-click the bar)

## 1.3.0
- Optional **separate stats box** â€” keep the XP/rep bar collapsed and show all metrics in a movable panel (`/xt panel` or options)
- Default remains hover-to-expand on the XP/rep card
- Added **Quests to Level** estimate (average of the last 5 quest turn-in XP rewards)
- Session rep and Exalted / max timers wired into the stats grid
- Independent lock and position for the separate box

## 1.2.0
- Previous public release baseline

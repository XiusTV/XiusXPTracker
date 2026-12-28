# Xius Tracker (XP, Rep, Kills, GPH)

> Movable XP, reputation, farm GPH, battleground record, session telemetry, and ten-tier kill streak HUD.

## Overview

**Xius Tracker** replaces the default experience/reputation bar with a clean HUD card and integrated kill streak announcer: live XP or watched-faction progress, session rates, time-to-level estimates, quest reward predictions, gold/hour, farm-session GPH, per-battleground win/loss history, and ten-tier escalating kill streak banners and voice callouts.

Settings live inside **Xius Core** under **Tracker**. Open them with `/xxp`, `/xkill`, or from the `/xius` workspace.

## Features

- **Live XP telemetry** — Current XP, rested XP, XP/hour, time-to-level, and kills remaining
- **Reputation mode** — Watched-faction progress, rep/hour, and time-to-exalted style estimates (auto at max level when configured)
- **Quest prediction fills** — Completed-quest and full-log reward overlays on XP and reputation bars
- **Battleground records** — Lifetime wins, losses, and win rate per battleground while inside a match
- **Session & gold stats** — Net gold, gold/hour, session timer, and instance duration (optional detachable stats box)
- **Farm / GPH** — Safe gold, estimated loot, session GPH, loot list with price modes, hourly instance count, and recent session history
- **Kill Streak announcer** — Ten escalating kill streak tiers (Double Kill through Toasty) with slam banner, optional movable streak counter, custom voice clips, PvE/PvP/gray filters, and chat/emote callouts
- **Layout presets** — Slim or Classic Thick bar styles with adjustable fill thickness and scale
- **Auto-track reputation** — Optionally switch watched faction when reputation goes up
- **Movable & lockable** — Drag the card, optional stats box, kill streak banner, and streak counter via unlock; lock when finished
- **Xius Core integration** — Display rules, layout, farm controls, kill streak settings, and BG reset controls in the shared **Tracker** page

## Slash Commands

Primary commands: `/xxp` (aliases: `/xt`, `/xiusxp`, `/xrep`, `/xxr`) and `/xkill` (aliases: `/xks`, `/xiuskillstreak`)

| Command | Action |
| :--- | :--- |
| `/xxp` | Open Tracker settings in Xius Core |
| `/xxp config` | Open Tracker settings in Xius Core |
| `/xxp panel` | Toggle the separate stats box |
| `/xxp lock` / `/xxp unlock` | Lock or unlock frames for moving |
| `/xxp reset` | Reset session XP, reputation, and gold counters |
| `/xxp farm` | Show the current farm session GPH and lockout count |
| `/xxp farm start` / `pause` / `resume` / `new` / `reset` | Control the farm session |
| `/xxp bg` | Show battleground stats |
| `/xxp resetbg` | Clear lifetime battleground win/loss records |
| `/xkill` | Open Tracker → Kill Streak settings in Xius Core |
| `/xkill test [1-10]` | Preview a kill streak banner and voice clip |
| `/xkill counter` | Toggle the Kill Streak counter plate |
| `/xkill reset` | Clear the active kill streak |
| `/xkill sound` / `on` / `off` | Toggle streak sounds or kill streak tracking |

## Dependencies

Requires **[Xius Core](https://github.com/XiusTV/XiusCore)** (`/xius`).

## Compatibility

Built for **WoW Forever**.

## More from Xius

- **[Xius Core](https://www.curseforge.com/wow/addons/xius-core):** Central configuration hub and QoL suite.
- **[Xius Tooltip](https://www.curseforge.com/wow/addons/xius-tooltip):** Classic unit and item tooltips with Gear Rating, class borders, and docked bars.
- **[Xius Threat Meter](https://www.curseforge.com/wow/addons/xius-threat-meter):** Lightweight aggro tracking.
- **[Xius Marks Bar](https://www.curseforge.com/wow/addons/xius-marks-bar):** Compact raid marking.
- **[Xius Max Graphics](https://www.curseforge.com/wow/addons/xius-max-graphics):** Engine optimization tool.
- **[Xius It's Dead](https://www.curseforge.com/wow/addons/xius-its-dead):** DoT lethality and TTK tracker.
- **[Xius Gear Set](https://www.curseforge.com/wow/addons/xius-gear-set):** Quick equipment set manager.
- **[Xius Spell Upgrade](https://www.curseforge.com/wow/addons/xius-spell-upgrade):** Action bar spell rank upgrade alerts.
- **[Xius Debug](https://www.curseforge.com/wow/addons/xius-debug):** Developer diagnostic utility.

## Author

**Xius** ([Twitch](https://www.twitch.tv/xiustv) | [GitHub](https://github.com/XiusTV))

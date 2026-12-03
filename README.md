# Xius XP/Rep Tracker (`XiusXPRepTracker`)

**Xius XP/Rep Tracker** is a sleek, movable experience, reputation, battleground record, and session telemetry HUD card for the **Xius Core** suite featuring live XP/Rep per hour rates, Time-to-Level (TTL) and Time-to-Exalted estimates, kills-to-level tracking, gold/hour rate telemetry, and per-battleground win/loss records.

---

## ✨ Key Features

- **Live Experience & Time-to-Level Telemetry:** Tracks current XP, rested XP, XP/hour rate, estimated Time-to-Level (TTL), and kills remaining to level up with classic level-up ding styling.
- **Automatic Reputation Mode at Max Level:** Automatically transitions to your currently watched faction bar at max level (or whenever configured), displaying standing progress, Rep/hour, and Time-to-Exalted estimates.
- **Per-Battleground Lifetime Win/Loss Tracking:** Automatically records lifetime wins, losses, and win percentages for each PvP battleground and displays the active battleground's record while inside a match.
- **Session, Instance & Gold/Hour Telemetry:** Tracks net session gold earned, gold/hour rate, active session elapsed time, and current dungeon/raid/battleground instance timers.
- **Single-Frame Dark-Mode HUD Card:** Clean, movable dark-mode telemetry bar with one-click session reset, hover breakdown tooltips, and frame lock toggle.
- **Integrated Xius Core Workspace:** Opens directly inside **Xius Core** (`/xxp` or `/xius`) with display mode rules, bar styling, scale sliders, and battleground stats reset controls.

---

## 💬 Slash Commands

Primary command: `/xxp` *(aliases: *`/xrep`*, *`/xiusxpreptracker`*)*

| Command | Action |
| :--- | :--- |
| `/xxp` | Open the **XP & Rep** settings page inside Xius Core |
| `/xxp reset` | Reset the current XP, reputation, and gold session counters |
| `/xxp resetbg` | Clear lifetime PvP battleground win/loss records |
| `/xxp lock` | Toggle frame lock on the XP/Rep Tracker HUD card |

---

## ⚙️ Settings & Defaults

All settings are managed under **Xius Core -> XP & Rep**:

| Setting | Default | Description |
| :--- | :---: | :--- |
| **Enable Xius XP/Rep Tracker** | **On** | Enables the XP, reputation, battleground, and session telemetry HUD card |
| **Auto-Switch to Watched Rep at Max Level** | **On** | Switches the main progress bar to watched faction reputation at max level |
| **Show Battleground Win/Loss in BGs** | **On** | Displays lifetime W/L record and win rate for the active PvP battleground |
| **Show Gold & Instance Timers** | **On** | Displays net gold, gold/hour, session timer, and instance duration |
| **Classic Ding Level-Up Highlight** | **On** | Highlights level-up milestones with classic visual/audio styling |
| **Lock Frame Position** | **Off** | Locks the HUD card against accidental dragging |

---

## 🧩 More From Xius

- **[Xius Core](https://www.curseforge.com/wow/addons/xius-core)** — Central dark-mode settings hub, Quality of Life automation, Flight Map upgrade, and Account Gold tracker
- **[Xius Debug](https://www.curseforge.com/wow/addons/xius-debug)** (`/xbug`) — Unified Lua error and taint capture viewer
- **[Xius Gear Set](https://www.curseforge.com/wow/addons/xius-gear-set)** (`/xgear`) — Equipment manager, slot flyouts, gear automation, and trinket queue
- **[Xius Instances](https://www.curseforge.com/wow/addons/xius-instances)** (`/xinst`) — Interactive dungeon maps, boss pins, loot viewer, and recommended routes
- **[Xius It's Dead](https://www.curseforge.com/wow/addons/xius-its-dead)** (`/xdead`) — DoT kill prediction overlays on unit frames and nameplates
- **[Xius Kill Streak](https://www.curseforge.com/wow/addons/xius-kill-streak)** (`/xkill`) — Ten-tier escalating PvE/PvP kill streak announcer
- **[Xius Layer Swap](https://www.curseforge.com/wow/addons/xius-layer-swap)** (`/xlayer`) — Open-world layer detection, swap requests, and automated hosting
- **[Xius Marks Bar](https://www.curseforge.com/wow/addons/xius-marks-bar)** (`/xmark`) — Compact raid marking bar, radial mark wheels, and pull timers
- **[Xius Max Graphics](https://www.curseforge.com/wow/addons/xius-max-graphics)** (`/xgfx`) — Tiered graphics presets, color tints, and gathering/quest sparkles
- **[Xius Spell Upgrade](https://www.curseforge.com/wow/addons/xius-spell-upgrade)** (`/xspell`) — Action-bar spell upgrade scanner and one-click upgrade workspace
- **[Xius Threat Meter](https://www.curseforge.com/wow/addons/xius-threat-meter)** (`/xthreat`) — Real-time group threat meter and out-of-combat Ability Threat Estimator
- **[Xius XP/Rep Tracker](https://www.curseforge.com/wow/addons/xius-xp-and-reputation-tracker)** (`/xxp`) — Movable XP, reputation, battleground record, and session telemetry HUD card

---

## 🔗 Community & Support

- **Author:** Xius ([Twitch](https://www.twitch.tv/xiustv) | [GitHub](https://github.com/XiusTV))
- **Community & PUG Hub (StaX):** [StaX Discord](https://discord.gg/staxforever)
- **Source Code & Bug Reports:** [GitHub Issues](https://github.com/XiusTV/XiusXPTracker/issues)

---

## 🤖 Development & AI Disclosure

Developed and maintained by **Xius** using AI-assisted development tools (Cursor / Grok Build and Google Antigravity) for Lua structuring and UI iteration, with all telemetry calculations, battleground tracking, and layout behaviors verified by the author.

local addonName, ns = ...
local FBT = ns

local XiusCore = _G.XiusCore or _G.XiusCoreSettingsLib
if not XiusCore and C_AddOns and C_AddOns.IsAddOnLoaded then
    local ok, loaded = pcall(C_AddOns.IsAddOnLoaded, "XiusCore")
    XiusCore = ok and loaded and true or false
end
if not XiusCore and IsAddOnLoaded then
    local ok, loaded = pcall(IsAddOnLoaded, "XiusCore")
    XiusCore = ok and loaded and true or false
end
if not XiusCore then
    return
end

local Lib = _G.XiusCoreSettingsLib
if not Lib or not Lib.RegisterModule then
    return
end

local SUB_TABS = {
    { id = "general", text = "General", width = 76 },
    { id = "xprep", text = "XP & Rep", width = 82 },
    { id = "farm", text = "Farm / GPH", width = 88 },
    { id = "instances", text = "Instances", width = 84 },
    { id = "killstreak", text = "Kill Streak", width = 84 },
    { id = "bufftracker", text = "Buff Tracker", width = 92 },
    { id = "spellupgrade", text = "Spell Upgrade", width = 98 },
}

local KS_SOUND_CHANNEL_ITEMS = {
    { value = "Master", text = "Master" },
    { value = "SFX", text = "SFX (Sound Effects)" },
    { value = "Dialog", text = "Dialog" },
    { value = "Ambience", text = "Ambience" },
    { value = "Music", text = "Music" },
}

local KS_ANNOUNCE_CHANNEL_ITEMS = {
    { value = "SELF", text = "Local Chat (Self Only)" },
    { value = "EMOTE", text = "Custom Emote (/e)" },
    { value = "SAY", text = "Say (/s)" },
    { value = "YELL", text = "Yell (/y)" },
    { value = "PARTY", text = "Party (/p)" },
    { value = "RAID", text = "Raid / Instance (/ra, /i)" },
}

local KS_EMOTE_ITEMS = {
    { value = "ROAR", text = "Roar (/roar)" },
    { value = "CHEER", text = "Cheer (/cheer)" },
    { value = "VICTORY", text = "Victory (/victory)" },
    { value = "FLEX", text = "Flex (/flex)" },
    { value = "CHARGE", text = "Charge (/charge)" },
    { value = "LAUGH", text = "Laugh (/laugh)" },
}

local BAR_LAYOUT_ITEMS = {
    { value = "slim", text = "Slim (Default)" },
    { value = "classic", text = "Classic Thick" },
}

local GROWTH_DIRECTION_ITEMS = {
    { value = "AUTO", text = "Auto (Screen Position)" },
    { value = "UP", text = "Always Expand Up" },
    { value = "DOWN", text = "Always Expand Down" },
}

local EXPAND_TRIGGER_ITEMS = {
    { value = "HOVER", text = "Hover" },
    { value = "CLICK", text = "Click" },
}

local FARM_SORT_ITEMS = {
    { value = "value", text = "Highest value first" },
    { value = "newest", text = "Newest first" },
}

local TRACKED_STATS = {
    { "showSessionTime", "Session duration" },
    { "showInstanceTime", "Instance run timer (per dungeon/raid entry)" },
    { "showTimeLevel", "Time played this level" },
    { "showTimePlayed", "Total time played on this character" },
    { "showXPHour", "XP / Hour" },
    { "showTTL", "Time to Level (TTL)" },
    { "showOverallTTL", "Overall TTL (lifetime XP /played average)" },
    { "showKTL", "Kills to Level (KTL)" },
    { "showQTL", "Quests to Level (QTL)" },
    { "showGoldSession", "Gold earned this session" },
    { "showGoldHour", "Gold / Hour" },
    { "showRested", "Rested XP / percent" },
    { "showRepSession", "Reputation earned this session" },
    { "showRepHour", "Reputation / Hour" },
    { "showRepNextRank", "Time until next rank" },
    { "showRepExalted", "Time until Exalted / Best Friend / Max" },
}

local function RefreshPage()
    if not Lib.ShowPage or Lib._building then
        return
    end
    local function Go()
        if Lib.frame and Lib.frame:IsShown() and Lib.page == "XPRep" then
            Lib:ShowPage("XPRep", true)
        end
    end
    if C_Timer and C_Timer.After then
        C_Timer.After(0, Go)
    else
        Go()
    end
end

local function CopyDefault(value)
    if type(value) ~= "table" then
        return value
    end
    local copy = {}
    for key, inner in pairs(value) do
        copy[key] = CopyDefault(inner)
    end
    return copy
end

local function BuildGeneralTab(api, db, Apply, Bool)
    api:AddSection("Card")
    Bool("enabled", "Enable XP and reputation card", "Shows or hides the XP/rep card and the separate stats box.")
    api:AddDropdown("Bar Layout", BAR_LAYOUT_ITEMS, function()
        return db.barLayout == "classic" and "classic" or "slim"
    end, function(value)
        local classic = value == "classic"
        db.barLayout = classic and "classic" or "slim"
        -- Match the style's default bar thickness on the Height slider.
        if classic then
            db.cardHeight = 20
        else
            db.cardHeight = 12
        end
        Apply("barLayout")
        RefreshPage()
    end, "Slim keeps the current compact bar. Classic Thick restores the original chunky proportions (taller fill, larger badge, more padding).")
    api:AddSlider("Bar Width", 500, 1200, 10, function()
        return db.width or 680
    end, function(value)
        db.width = math.floor((tonumber(value) or 680) + 0.5)
        Apply("width")
    end, "Live-updates the XP/rep card width. Drag the grip on the card to resize by hand.")
    api:AddSlider("Bar Height / Thickness", 6, 28, 1, function()
        return db.cardHeight or 12
    end, function(value)
        db.cardHeight = math.floor((tonumber(value) or 12) + 0.5)
        Apply("cardHeight")
    end, "StatusBar fill thickness in pixels (Slim default 12, Classic default 20). Range 6–28. At 16px+ the Experience text centers over the fill. Overrides the layout preset height live.")
    api:AddSlider("Bar Text Size", 8, 18, 1, function()
        return db.barTextSize or 11
    end, function(value)
        db.barTextSize = math.floor((tonumber(value) or 11) + 0.5)
        Apply("barTextSize")
    end, "Font size for the XP/rep header and the expanded drawer stats. Bar and drawer heights reflow so text never overlaps.")
    api:AddSlider("Scale", 0.75, 1.5, 0.05, function()
        return db.scale or 1
    end, function(value)
        local n = tonumber(value) or 1
        db.scale = math.floor((n * 100) + 0.5) / 100
        Apply("scale")
    end, "Scales the XP/rep card and the separate stats box immediately.")

    api:AddSection("Island Mode")
    Bool("islandMode", "Island Mode (Dynamic Island pill)", "When enabled, the bar collapses to a compact centered pill until you hover it. Expands to the full bar and stats drawer on mouseover. Not used with the separate stats box.")
    api:AddSlider("Island Collapsed Width", 180, 320, 10, function()
        return db.islandCollapsedWidth or 240
    end, function(value)
        db.islandCollapsedWidth = math.floor((tonumber(value) or 240) + 0.5)
        Apply("islandCollapsedWidth")
    end, "Width of the compact un-hovered pill.")
    api:AddSlider("Hover Collapse Delay", 0.2, 0.4, 0.05, function()
        return db.islandHoverDelay or 0.25
    end, function(value)
        local n = tonumber(value) or 0.25
        db.islandHoverDelay = math.floor((n * 100) + 0.5) / 100
        Apply("islandHoverDelay")
    end, "Grace period after the cursor leaves before the island collapses, so Reset / gear / faction menus stay usable.")

    api:AddSection("Flight & World Refresh")
    Bool("worldRefreshAlert", "World refresh countdown", "Shows a countdown when WoW Forever announces a world refresh. Stays hidden if this client has no refresh timer.")
    if FBT.MapsOwnsFlight() then
        api:AddButtonRow("Flight timer and landing flash", "Open Xius Maps", function()
            Lib:Open("Maps", "flight")
        end, "Xius Maps controls the in-flight timer and taskbar flash on its Flight Map tab.")
    else
        Bool("flightTimer", "Flight timer", "Shows the flight countdown.")
        Bool("flightFlash", "Flash taskbar before landing", "Flashes the game icon shortly before a flight lands.")
    end
    if FBT.TooltipOwnsKills() then
        api:AddButtonRow("Kills to level on mob tooltips", "Open Xius Tooltip", function()
            Lib:Open("Tooltip", "content")
        end, "Use the kills-to-level setting on the Tooltip Content tab in Xius Tooltip.")
    else
        Bool("killsToLevelTip", "Kills to level on mob tooltips", "Shows how many kills of this mob remain to the next level.")
    end

    api:AddSection("Lock & Expansion")
    Bool("isLocked", "Lock XP/rep card", "Prevents resizing. Unlock Frames in /xius still moves it.")
    Bool("panelLocked", "Lock separate stats box", "Prevents resizing on the detached stats box.")
    api:AddDropdown("Expansion direction", GROWTH_DIRECTION_ITEMS, function()
        if db.growthDirection == "UP" or db.growthDirection == "DOWN" then
            return db.growthDirection
        end
        return "AUTO"
    end, function(value)
        db.growthDirection = value
        Apply("growthDirection")
    end, "Auto chooses up or down based on the card's position on screen. Island Mode always expands downward.")

    api:AddSection("Separate Stats Box")
    api:AddCheckbox("Use separate always-visible stats box", function()
        return db.statsDisplayMode == "SEPARATE"
    end, function(value)
        db.statsDisplayMode = value and "SEPARATE" or "EMBEDDED"
        Apply("statsDisplayMode")
        RefreshPage()
    end, "Detaches session stats into a standalone movable box instead of expanding on the card.")
    api:AddDropdown("Embedded expand trigger", EXPAND_TRIGGER_ITEMS, function()
        return db.expandTrigger == "CLICK" and "CLICK" or "HOVER"
    end, function(value)
        db.expandTrigger = value == "CLICK" and "CLICK" or "HOVER"
        Apply("expandTrigger")
    end, "Used when stats expand on the main card rather than in the separate box.")
    api:AddSlider("Stats box width", 280, 520, 10, function()
        return db.panelWidth or 340
    end, function(value)
        db.panelWidth = math.floor((tonumber(value) or 340) + 0.5)
        if FBT.RestorePanelPosition then
            FBT:RestorePanelPosition()
        end
        Apply("panelWidth")
    end)

    api:AddButtonGroup({
        type = "buttonGroup",
        width = 130,
        spacing = 8,
        align = "RIGHT",
        buttons = {
            {
                text = "Reset Session",
                width = 130,
                onClick = function()
                    if FBT.ResetSession then
                        FBT:ResetSession()
                    end
                end,
            },
            {
                text = "Reset Position",
                width = 130,
                onClick = function()
                    local saved = FBT.db
                    local defaults = FBT.defaults
                    if not saved or not defaults then
                        return
                    end
                    saved.point = defaults.point
                    saved.relativePoint = defaults.relativePoint
                    saved.x = defaults.x
                    saved.y = defaults.y
                    saved.width = defaults.width
                    saved.panelPoint = defaults.panelPoint
                    saved.panelRelativePoint = defaults.panelRelativePoint
                    saved.panelX = defaults.panelX
                    saved.panelY = defaults.panelY
                    saved.panelWidth = defaults.panelWidth
                    Apply()
                    if FBT.Print then
                        FBT:Print("Card and stats box restored to default positions.")
                    end
                    RefreshPage()
                end,
            },
        },
    })
end

local function BuildXPRepTab(api, db, Apply, Bool)
    local function ColorRow(label, key, fallback, tip)
        api:AddColorPicker(label, function()
            local color = db[key]
            if type(color) ~= "table" then
                return fallback[1], fallback[2], fallback[3]
            end
            return color[1] or fallback[1], color[2] or fallback[2], color[3] or fallback[3]
        end, function(r, g, b)
            local color = db[key]
            if type(color) == "table" then
                color[1], color[2], color[3] = r, g, b
            else
                db[key] = { r, g, b }
            end
            Apply(key)
        end, tip)
    end

    api:AddSection("Bars & Colors")
    Bool("showXPBar", "Show XP bar", "Hides at max level when the reputation bar is shown.")
    Bool("showRepBar", "Show reputation bar", "Displays your watched faction; used as the main bar at max level.")
    ColorRow("Experience bar color", "xpColor", FBT.defaults.xpColor)
    ColorRow("Rested XP bar color", "restedColor", FBT.defaults.restedColor)
    ColorRow("Reputation bar color", "repColor", FBT.defaults.repColor)

    api:AddSection("Quest Log Predictions")
    Bool("showQuestXPFill", "Show completed quests XP fill", "Emerald segment after your current XP showing completed quest turn-in XP.")
    Bool("showQuestXPMark", "Show all log quests XP marker line", "Gold vertical marker at current XP plus every quest in your log.")
    Bool("showQuestRepFill", "Show completed quests reputation fill", "Cyan segment after your current reputation for completed quests that reward the watched faction.")
    Bool("showQuestRepMark", "Show all log quests reputation marker line", "Magenta vertical marker at current reputation plus all watched-faction quest rewards in your log.")

    api:AddSection("Automatic Faction Reputation Tracking")
    Bool("autoTrackRep", "Auto-track a faction when its reputation goes up", "Automatically switches your watched reputation bar to whichever faction just gained reputation.")
    Bool("autoTrackRepIgnoreExalted", "Ignore factions already at Exalted / Max", "Keeps your current watched bar instead of switching to an already-capped faction.")
    Bool("autoTrackRepOnlyOutOfCombat", "Only switch watched faction out of combat", "Waits until combat ends before auto-switching your watched reputation bar.")

    api:AddSection("Instance Run Timer")
    Bool("resetInstanceTimerOnEnter", "Restart instance timer on each new entry / reset", "Starts a fresh INSTANCE TIME clock whenever you enter a different dungeon, raid, or soft-reset instance.")

    api:AddSection("Session Stats Display")
    for i = 1, #TRACKED_STATS do
        Bool(TRACKED_STATS[i][1], TRACKED_STATS[i][2])
    end

    api:AddSection("Battleground Record")
    api:AddButtonGroup({
        type = "buttonGroup",
        width = 150,
        spacing = 8,
        align = "RIGHT",
        buttons = {
            {
                text = "Reset BG Stats",
                width = 150,
                onClick = function()
                    if FBT.PromptResetBGStats then
                        FBT:PromptResetBGStats()
                    end
                end,
            },
        },
    })

    api:AddSection("Overall TTL History")
    api:AddButtonGroup({
        type = "buttonGroup",
        width = 150,
        spacing = 8,
        align = "RIGHT",
        buttons = {
            {
                text = "Reset Session",
                width = 130,
                onClick = function()
                    if FBT.ResetSession then
                        FBT:ResetSession()
                    end
                end,
            },
            {
                text = "Reset Career History",
                width = 160,
                onClick = function()
                    if FBT.ResetCareerStats then
                        FBT:ResetCareerStats()
                    end
                end,
            },
        },
    })
    api:AddButtonGroup({
        type = "buttonGroup",
        width = 150,
        spacing = 8,
        align = "RIGHT",
        buttons = {
            {
                text = "Reset Account TTL",
                width = 150,
                onClick = function()
                    if FBT.ResetAccountLevelingHistory then
                        FBT:ResetAccountLevelingHistory()
                    end
                end,
            },
            {
                text = "Prune Empty Alts",
                width = 150,
                onClick = function()
                    if FBT.PruneAccountLevelingHistory then
                        FBT:PruneAccountLevelingHistory()
                    end
                end,
            },
        },
    })
end

local FARM_HISTORY_COLUMNS = {
    { x0 = 0.00, x1 = 0.17, align = "LEFT", color = { 0.68, 0.70, 0.74 } },
    { x0 = 0.17, x1 = 0.50, align = "LEFT", color = { 0.92, 0.92, 0.94 } },
    { x0 = 0.50, x1 = 0.64, align = "RIGHT", color = { 0.78, 0.80, 0.84 } },
    { x0 = 0.64, x1 = 0.81, align = "RIGHT", color = { 0.95, 0.92, 0.82 } },
    { x0 = 0.81, x1 = 1.00, align = "RIGHT", color = { 1.00, 0.84, 0.28 } },
}
local FARM_SESSION_TIP = "Track safe gold, unsold loot, and instance entries. Gold/Hr stays on the tracker. Hover GOLD/HR or the FARM line for the farm breakdown."

local function BuildFarmTab(api, db, Apply, Bool)
    local farm = ns.Farm
    api:AddSection("Farm Session", FARM_SESSION_TIP)
    local statusRow = api:AddButtonGroup({
        type = "buttonGroup",
        spacing = 4,
        height = 22,
        align = "RIGHT",
        buttons = {
            {
                text = "Start",
                width = 54,
                onClick = function()
                    if FBT.StartFarmSession then
                        FBT:StartFarmSession()
                    elseif FBT.Print then
                        FBT:Print("Farm tracking is not loaded. Reload the UI and try again.")
                    end
                    RefreshPage()
                end,
            },
            {
                text = "Pause",
                width = 56,
                onClick = function()
                    if FBT.PauseFarmSession then
                        FBT:PauseFarmSession()
                    elseif FBT.Print then
                        FBT:Print("Farm tracking is not loaded. Reload the UI and try again.")
                    end
                    RefreshPage()
                end,
            },
            {
                text = "Resume",
                width = 62,
                onClick = function()
                    if FBT.ResumeFarmSession then
                        FBT:ResumeFarmSession()
                    elseif FBT.Print then
                        FBT:Print("Farm tracking is not loaded. Reload the UI and try again.")
                    end
                    RefreshPage()
                end,
            },
            {
                text = "New Session",
                width = 86,
                onClick = function()
                    if FBT.NewFarmSession then
                        FBT:NewFarmSession()
                    elseif FBT.Print then
                        FBT:Print("Farm tracking is not loaded. Reload the UI and try again.")
                    end
                    RefreshPage()
                end,
            },
            {
                text = "Reset Farm",
                width = 80,
                onClick = function()
                    if FBT.ResetFarmSession then
                        FBT:ResetFarmSession()
                    elseif FBT.Print then
                        FBT:Print("Farm tracking is not loaded. Reload the UI and try again.")
                    end
                    RefreshPage()
                end,
            },
        },
    })
    if statusRow then
        local function GetStatusText()
            if farm and farm.StatusLine then
                return farm:StatusLine()
            end
            return "Farm session: idle. Press Start to begin tracking."
        end
        local statusFS = statusRow:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        local sFont, _, sFlags = statusFS:GetFont()
        if sFont then
            statusFS:SetFont(sFont, 11, sFlags or "")
        end
        statusFS:SetPoint("LEFT", statusRow, "LEFT", 14, 0)
        statusFS:SetPoint("RIGHT", statusRow, "RIGHT", -378, 0)
        statusFS:SetJustifyH("LEFT")
        statusFS:SetWordWrap(false)
        if statusFS.SetMaxLines then
            pcall(statusFS.SetMaxLines, statusFS, 1)
        end
        statusFS:SetTextColor(0.82, 0.84, 0.88)
        statusFS:SetText(GetStatusText())
        function statusRow:Refresh()
            statusFS:SetText(GetStatusText())
        end
        statusRow.searchText = (statusRow.searchText or "") .. " farm session status running paused idle"
        if statusRow.HookScript then
            statusRow:HookScript("OnEnter", function(self)
                if GameTooltip then
                    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                    GameTooltip:SetText("Farm Session", 1.0, 0.82, 0.0)
                    GameTooltip:AddLine(FARM_SESSION_TIP, 1, 1, 1, true)
                    GameTooltip:Show()
                end
            end)
            statusRow:HookScript("OnLeave", function()
                if GameTooltip then
                    GameTooltip:Hide()
                end
            end)
        end
    end

    api:AddSection("Tracker & Session")
    Bool("showFarmLoot", "Show session loot rows", "Lists looted items under the stats grid. Right-click a row to choose Auto, Vendor Only, or a custom price.")
    Bool("farmAutoStartDungeon", "Auto-start a fresh session on dungeon entry", "Starts a new farm session whenever you enter a dungeon or raid.")
    api:AddDropdown("Loot sort", FARM_SORT_ITEMS, function()
        return db.farmLootSort == "newest" and "newest" or "value"
    end, function(value)
        db.farmLootSort = value == "newest" and "newest" or "value"
        Apply("farmLootSort")
    end, "Highest value first is the default. Newest first follows loot time.", { width = "half" })
    api:AddEditBox("Gold goal", function()
        if farm and farm.FormatGoalInput then
            return farm:FormatGoalInput(db.farmGoldGoal or 0)
        end
        return ""
    end, function(text)
        local copper = 0
        if farm and farm.ParseMoney then
            copper = farm:ParseMoney(text or "")
        end
        db.farmGoldGoal = copper
        Apply("farmGoldGoal")
    end, "Optional goal such as 150g. Hover GOLD/HR to see estimated time remaining at the current farm rate.", { width = "half" })

    api:AddSection("Vendor Helper")
    Bool("farmVendorButton", "Show Sell Session button at merchants", "When a merchant is open, sell this session's vendor-priced loot. Older gear stays in your bags.")
    Bool("farmVendorGreys", "Also sell grey items", "Only runs when you manually click Sell Session at a merchant. Xius Core (Sell gray items) handles automatic grey-item selling when a merchant opens.")

    api:AddSection("Session History")
    local hist = farm and farm.CharDB and farm:CharDB().history or nil
    if type(hist) == "table" and #hist > 0 and api.AddCompactTable then
        local rowsData = {}
        local n = math.min(#hist, 8)
        for i = 1, n do
            local entry = hist[i]
            if type(entry) == "table" then
                local stamp = (date and entry.date) and date("%m/%d %H:%M", entry.date) or ""
                rowsData[#rowsData + 1] = {
                    stamp,
                    entry.zone or "Unknown",
                    farm.FormatClock(entry.duration or 0),
                    farm.FormatMoney(entry.estimatedTotal or 0),
                    "GPH " .. farm.FormatMoney(entry.gph or 0),
                }
            end
        end
        api:AddCompactTable(FARM_HISTORY_COLUMNS, rowsData, { lineHeight = 15, lineGap = 2 })
    elseif farm and farm.HistorySummary then
        api:AddNote(farm:HistorySummary())
    else
        api:AddNote("No farm sessions recorded yet.")
    end

    if farm and farm.SortedLootIDs and farm.session then
        local ids = farm:SortedLootIDs()
        if #ids > 0 then
            api:AddSection("Current Loot")
            local limit = math.min(#ids, 12)
            for i = 1, limit do
                local itemID = ids[i]
                local row = farm.session.loot[itemID]
                if row then
                    local unit = farm:UnitValue(itemID, row.link)
                    local stack = (unit or 0) * (row.count or 0)
                    local leftText = string.format("%s x%d", row.name or "Item", row.count or 0)
                    local rightText = farm.FormatMoney(stack)
                    if api.AddCompactPair then
                        local alt = (math.floor((i - 1) / 2) % 2) == 1
                        api:AddCompactPair(leftText, rightText, { height = 16, alt = alt })
                    else
                        api:AddNote(leftText .. "  " .. rightText)
                    end
                end
            end
        end
    end
end

local function BuildKillStreakTab(api)
    local ks = FBT.KillStreak
    if not ks then
        if FBT.KillStreakStandalone then
            api:AddNote("The standalone XiusKillStreak addon is still enabled. Disable or uninstall it, then reload, to use Kill Streak inside Tracker.")
        else
            api:AddNote("Kill Streak module is not loaded.")
        end
        return
    end
    local kdb = ks:GetDB()
    local function KFlag(key, defaultOn)
        local v = kdb[key]
        if v == nil then
            return defaultOn and true or false
        end
        return v and true or false
    end

    local previewItems = {}
    local tiers = ks.tiers or {}
    for i = 1, #tiers do
        local tier = tiers[i]
        previewItems[i] = {
            value = i,
            text = string.format("%d. %s (%d kills)", i, tier.title or "Tier", tier.streakCount or i),
        }
    end

    api:AddSection("Kill Streak")
    api:AddCheckbox("Enable kill streaks", function()
        return KFlag("enabled", true)
    end, function(value)
        ks:SetEnabled(value)
    end, "Count killing blows on mobs and enemy players. Turning this off clears the current streak.")
    api:AddCheckbox("Show streak counter display", function()
        return KFlag("showCounter", true)
    end, function(value)
        ks:SetShowCounter(value)
    end, "Shows or hides the movable Kill Streak counter plate independently of the banner and announcer sounds.")

    api:AddSection("PvP & PvE Mode Filters")
    api:AddCheckbox("Track PvE kills (mobs and NPCs)", function()
        return KFlag("trackPvE", true)
    end, function(value)
        kdb.trackPvE = value and true or false
    end, "Count killing blows on hostile creatures and NPCs.")
    api:AddCheckbox("Track PvP kills (enemy players)", function()
        return KFlag("trackPvP", true)
    end, function(value)
        kdb.trackPvP = value and true or false
    end, "Count killing blows and honorable kills on enemy players.")
    api:AddCheckbox("Ignore gray (trivial) mobs", function()
        return KFlag("ignoreGray", false)
    end, function(value)
        kdb.ignoreGray = value and true or false
    end, "Skip low-level gray mobs that award no experience. Green or higher mobs and enemy players still count.")

    api:AddSection("Streak Timer & Banner")
    api:AddSlider("Streak reset timer (seconds)", 5, 60, 1, function()
        return tonumber(kdb.resetTimer) or 25
    end, function(value)
        local sec = math.floor((tonumber(value) or 25) + 0.5)
        if sec < 5 then sec = 5 elseif sec > 60 then sec = 60 end
        kdb.resetTimer = sec
        ks:UpdateCounter()
    end, "Base window after your first kill before the streak expires. Higher tiers tighten proportionally.")
    api:AddSlider("Banner scale (%)", 50, 200, 5, function()
        return math.floor(((ks:GetBannerScale() or 1) * 100) + 0.5)
    end, function(value)
        local scale = (tonumber(value) or 100) / 100
        if scale < 0.5 then scale = 0.5 elseif scale > 2.0 then scale = 2.0 end
        kdb.bannerScale = scale
        kdb.fontScale = scale
        ks:ApplyBannerScale()
    end, "Scales the kill streak banner text and frame from 50% to 200%.")
    api:AddSlider("Banner horizontal offset (X)", -600, 600, 5, function()
        local x = ks:GetBannerOffset()
        return x
    end, function(value)
        ks:SetBannerOffset(math.floor((tonumber(value) or 0) + 0.5), nil)
    end, "Horizontal screen offset for the banner. Dragging while unlocked updates this automatically.")
    api:AddSlider("Banner vertical offset (Y)", -400, 400, 5, function()
        local _, y = ks:GetBannerOffset()
        return y
    end, function(value)
        ks:SetBannerOffset(nil, math.floor((tonumber(value) or 160) + 0.5))
    end, "Vertical screen offset for the banner. Dragging while unlocked updates this automatically.")

    api:AddSection("Test Preview & Actions")
    api:AddDropdown("Preview tier", previewItems, function()
        return tonumber(kdb.previewTier) or #tiers
    end, function(value)
        kdb.previewTier = tonumber(value) or #tiers
    end, "Choose which streak tier plays when you click Test Preview.")
    api:AddButtonGroup({
        height = 24,
        spacing = 8,
        buttons = {
            {
                text = "Test Preview",
                width = 112,
                onClick = function()
                    ks:Test(tonumber(kdb.previewTier) or #tiers)
                end,
            },
            {
                text = "Clear Streak",
                width = 104,
                onClick = function()
                    ks:ResetStreak()
                    ks:Print("Streak cleared.")
                end,
            },
            {
                text = "Reset Position",
                width = 118,
                onClick = function()
                    ks:ResetPositions()
                    ks:Print("Kill Streak banner and counter positions reset to default.")
                    RefreshPage()
                end,
            },
            {
                text = "Defaults",
                width = 96,
                onClick = function()
                    ks:ResetDefaults()
                    RefreshPage()
                end,
            },
        },
    })

    api:AddSection("Sound & Announcements")
    api:AddCheckbox("Play streak announcer sounds", function()
        return KFlag("sound", true)
    end, function(value)
        ks:SetSoundEnabled(value)
    end, "Play the announcer voice clip on each enabled tier. Test Preview always plays sound.")
    api:AddDropdown("Sound channel", KS_SOUND_CHANNEL_ITEMS, function()
        return kdb.soundChannel or "Master"
    end, function(value)
        kdb.soundChannel = value or "Master"
    end, "Audio channel used by PlaySoundFile for streak announcer calls.")
    api:AddSlider("Sound effects volume (%)", 0, 100, 5, function()
        local vol = tonumber(kdb.soundVolume)
        return vol == nil and 100 or vol
    end, function(value)
        ks:SetSoundVolume(value)
    end, "Adjusts announcer volume for streak calls only (0% mutes).")
    api:AddCheckbox("Announce streak tiers in chat", function()
        return KFlag("chatAnnounce", false)
    end, function(value)
        kdb.chatAnnounce = value and true or false
    end, "Post a callout message when you reach an enabled kill streak tier.")
    api:AddDropdown("Chat announcement channel", KS_ANNOUNCE_CHANNEL_ITEMS, function()
        return kdb.announceChannel or "SELF"
    end, function(value)
        kdb.announceChannel = value or "SELF"
    end, "Destination channel for chat announcements. Falls back to local chat if not in a group or restricted.")
    api:AddCheckbox("Perform voice emote on streak tier", function()
        return KFlag("emoteAnnounce", false)
    end, function(value)
        kdb.emoteAnnounce = value and true or false
    end, "Trigger a character emote when you reach an enabled kill streak tier.")
    api:AddDropdown("Voice emote", KS_EMOTE_ITEMS, function()
        return kdb.emoteToken or "ROAR"
    end, function(value)
        kdb.emoteToken = value or "ROAR"
    end, "Emote performed when voice emote announcements are enabled.")

    api:AddSection("Individual Streak Tiers")
    for i = 1, #tiers do
        local tier = tiers[i]
        local tierIndex = i
        local title = tier.title or string.format("Tier %d", i)
        local label = string.format("%d Kills - %s (%ds base timer)", tier.streakCount or i, title, tier.countdown or 25)
        local tip = string.format("Enable banner, announcer sound, and chat/emote callouts for %s.", title)
        api:AddCheckbox(label, function()
            return ks:IsTierEnabled(tierIndex)
        end, function(value)
            ks:SetTierEnabled(tierIndex, value)
        end, tip)
    end
end

if Lib.RegisterThemeCallback then
    Lib:RegisterThemeCallback("XPRep", function()
        if FBT and FBT.ApplyChrome then
            FBT:ApplyChrome()
        end
    end)
end

Lib:RegisterModule({
    id = "XPRep",
    title = "Xius Tracker",
    menuTitle = "Tracker",
    group = "HUD & Combat",
    order = 20,
    noCache = true,
    hidePageTitle = true,
    activeSubTab = "general",
    subTabs = SUB_TABS,
    slashCommands = { "/xxp", "/xt", "/xiusxp", "/xrep", "/xxr", "/xkill", "/xks", "/xiuskillstreak", "/xbt", "/xbuff", "/xpp", "/xpbuff", "/xspell", "/xsu", "/xspellranks" },
    defaults = FBT.defaults,
    getDB = function()
        return FBT.db
    end,
    onResetDefaults = function()
        local db = FBT.db
        local defaults = FBT.defaults
        if type(db) ~= "table" or type(defaults) ~= "table" then
            return
        end
        for key, value in pairs(defaults) do
            if key ~= "accountLeveling" then
                db[key] = CopyDefault(value)
            end
        end
        if FBT.KillStreak and FBT.KillStreak.ResetDefaults then
            FBT.KillStreak:ResetDefaults()
        end
        if FBT.NotifySettingsChanged then
            FBT:NotifySettingsChanged()
        end
        if FBT.Print then
            FBT:Print("Settings restored to defaults.")
        end
    end,
    onUnlock = function(unlocked)
        if FBT.SetFrameMovers then
            FBT:SetFrameMovers(unlocked and true or false)
        end
        if FBT.KillStreak and FBT.KillStreak.SetUnlocked then
            FBT.KillStreak:SetUnlocked(unlocked and true or false)
        end
    end,
    onUnlockFrames = function()
        if FBT.SetFrameMovers then
            FBT:SetFrameMovers(true)
        end
        if FBT.KillStreak and FBT.KillStreak.SetUnlocked then
            FBT.KillStreak:SetUnlocked(true)
        end
    end,
    buildContent = function(host, api, spec, tabId)
        local db = FBT.db
        if not db then
            api:AddNote("Tracker is still loading. Close this window and open it again.")
            return
        end

        local function Apply(key)
            if FBT.NotifySettingsChanged then
                FBT:NotifySettingsChanged(key)
            elseif FBT.ApplySettings then
                FBT:ApplySettings(key)
            end
        end

        local function Bool(key, label, tip)
            api:AddCheckbox(label, function()
                return db[key] and true or false
            end, function(value)
                db[key] = value and true or false
                Apply(key)
                if value and (key == "isLocked" or key == "panelLocked") then
                    if FBT.SetFrameMovers then
                        FBT:SetFrameMovers(false)
                    end
                    if Lib.NoteFramesLocked then
                        Lib:NoteFramesLocked()
                    end
                end
            end, tip)
        end

        local subTab = tabId or (spec and spec.activeSubTab) or "general"
        if subTab == "xprep" then
            BuildXPRepTab(api, db, Apply, Bool)
        elseif subTab == "farm" then
            BuildFarmTab(api, db, Apply, Bool)
        elseif subTab == "instances" then
            if FBT.InstanceTracker and FBT.InstanceTracker.UI and FBT.InstanceTracker.UI.BuildOptionsTab then
                FBT.InstanceTracker.UI.BuildOptionsTab(api)
            else
                api:AddNote("Instance Tracker module is not loaded.")
            end
        elseif subTab == "killstreak" then
            BuildKillStreakTab(api)
        elseif subTab == "bufftracker" then
            if FBT.BuffTracker and FBT.BuffTracker.Options and FBT.BuffTracker.Options.BuildTab then
                FBT.BuffTracker.Options.BuildTab(api)
            else
                api:AddNote("Buff Tracker module is not loaded.")
            end
        elseif subTab == "spellupgrade" then
            if FBT.SpellUpgrade and FBT.SpellUpgrade.BuildTab then
                FBT.SpellUpgrade.BuildTab(host, api)
            else
                api:AddNote("Spell Upgrade module is not loaded.")
            end
        else
            BuildGeneralTab(api, db, Apply, Bool)
        end
    end,
})

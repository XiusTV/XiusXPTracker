--[[
    Xius XP/Rep Tracker - Config.lua
    Saved variables and slash commands. The options window is XiusCoreSettingsLib.
]]

local addonName, ns = ...
local ADDON, FBT = addonName, ns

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

FBT.ADDON = ADDON
FBT.TITLE = "Xius Tracker"
FBT.DB_VERSION = 24
_G.XiusTracker = _G.XiusTracker or FBT
_G.XiusTracker.hasEmbeddedBuffTracker = true
_G.XiusTracker.hasEmbeddedSpellUpgrade = true

FBT.defaults = {
    dbVersion = 23,
    enabled = true,
    barStyle = "blizzard",
    -- Slim = current compact metrics; classic = original chunky proportions.
    barLayout = "slim",
    -- Account-wide per-level TTL telemetry (## SavedVariables: XiusXPRepTrackerDB).
    accountLeveling = {
        characters = {},
        levelAverages = {},
        levelMedians = {},
    },
    autoTrackRep = false,
    autoTrackRepIgnoreExalted = true,
    autoTrackRepOnlyOutOfCombat = false,
    repPickerMode = "AUTO",
    -- StatusBar fill thickness in pixels (outer collapsed height is derived).
    cardHeight = 12,
    -- Experience / reputation header label font size (collapsed height follows this).
    barTextSize = 11,
    -- Dynamic Island style: compact pill until hovered (EMBEDDED stats only).
    islandMode = false,
    islandCollapsedWidth = 240,
    islandHoverDelay = 0.25,
    scale = 1,
    xpColor = { 122 / 255, 50 / 255, 201 / 255 },
    restedColor = { 31 / 255, 139 / 255, 255 / 255 },
    repColor = { 0.36, 0.70, 0.92 },
    -- EMBEDDED = stats expand on the XP/rep card (hover/click).
    -- SEPARATE = always-on movable stats box; card stays collapsed.
    statsDisplayMode = "EMBEDDED",
    expandTrigger = "HOVER",
    showXPBar = true,
    showRepBar = true,
    -- Quest log prediction overlays on XP / Rep bars (completed fill + all-log marker).
    showQuestXPFill = true,
    showQuestXPMark = true,
    showQuestRepFill = true,
    showQuestRepMark = true,
    showSessionTime = true,
    showInstanceTime = true,
    showTimeLevel = true,
    showTimePlayed = true,
    showXPHour = true,
    showTTL = true,
    showOverallTTL = true,
    showKTL = true,
    killsToLevelTip = true,
    worldRefreshAlert = true,
    flightTimer = true,
    flightFlash = true,
    showQTL = true,
    showGoldSession = true,
    showGoldHour = true,
    showFarmGPH = true,
    showFarmLoot = false,
    farmAutoStartDungeon = false,
    farmVendorButton = true,
    farmVendorGreys = true,
    farmLootSort = "value",
    farmGoldGoal = 0,
    farmLootCap = 40,
    showRested = true,
    showRepSession = true,
    showRepHour = true,
    showRepNextRank = true,
    showRepExalted = true,
    -- When true, entering a new instance starts a fresh instance run timer
    -- (shown as INSTANCE TIME while inside). Session time still tracks login.
    resetInstanceTimerOnEnter = true,
    growthDirection = "AUTO",
    isLocked = false,
    point = "BOTTOM",
    relativePoint = "BOTTOM",
    x = 0,
    y = 0,
    width = 680,
    panelPoint = "CENTER",
    panelRelativePoint = "CENTER",
    panelX = 0,
    panelY = 80,
    panelWidth = 340,
    panelLocked = false,
    killStreak = {
        enabled = true,
        showCounter = true,
        unlocked = false,
        trackPvE = true,
        trackPvP = true,
        ignoreGray = false,
        resetTimer = 25,
        bannerScale = 1,
        fontScale = 1,
        previewTier = 10,
        sound = true,
        soundChannel = "Master",
        soundVolume = 100,
        chatAnnounce = false,
        announceChannel = "SELF",
        emoteAnnounce = false,
        emoteToken = "ROAR",
        tiers = { true, true, true, true, true, true, true, true, true, true },
    },
}

local function CopyDefaults(src, dst)
    if type(dst) ~= "table" then
        dst = {}
    end
    for k, v in pairs(src) do
        if type(v) == "table" then
            dst[k] = CopyDefaults(v, dst[k])
        elseif dst[k] == nil then
            dst[k] = v
        end
    end
    return dst
end

function FBT:GetDB()
    return self.db
end

local function MigrateLegacySavedVariables()
    if type(XiusXPRepTrackerDB) ~= "table" then
        XiusXPRepTrackerDB = {}
    end
    if type(XiusXPRepTrackerCharDB) ~= "table" then
        XiusXPRepTrackerCharDB = {}
    end
    -- One-time migration from standalone XiusKillStreakDB (or XiusUIDB.killstreak)
    -- into XiusXPRepTrackerDB.killStreak if not yet initialized.
    if not XiusXPRepTrackerDB.killStreakMigrated then
        local legacy = (type(_G.XiusKillStreakDB) == "table" and next(_G.XiusKillStreakDB) ~= nil and _G.XiusKillStreakDB)
            or (type(XiusUIDB) == "table" and type(XiusUIDB.killstreak) == "table" and next(XiusUIDB.killstreak) ~= nil and XiusUIDB.killstreak)
            or nil
        if legacy and (type(XiusXPRepTrackerDB.killStreak) ~= "table" or next(XiusXPRepTrackerDB.killStreak) == nil) then
            XiusXPRepTrackerDB.killStreak = CopyDefaults(legacy, {})
            XiusXPRepTrackerDB.killStreakMigrated = true
        elseif type(XiusXPRepTrackerDB.killStreak) == "table" and next(XiusXPRepTrackerDB.killStreak) ~= nil then
            XiusXPRepTrackerDB.killStreakMigrated = true
        end
    end
end

function FBT:InitDB()
    MigrateLegacySavedVariables()
    XiusXPRepTrackerDB = CopyDefaults(self.defaults, XiusXPRepTrackerDB)
    self.db = XiusXPRepTrackerDB
    local db = self.db
    if db.statsDisplayMode ~= "SEPARATE" then
        db.statsDisplayMode = "EMBEDDED"
    end
    if db.expandTrigger ~= "CLICK" then
        db.expandTrigger = "HOVER"
    end
    if db.growthDirection ~= "UP" and db.growthDirection ~= "DOWN" then
        db.growthDirection = "AUTO"
    end
    if type(db.width) ~= "number" then
        db.width = self.defaults.width
    end
    if type(db.panelWidth) ~= "number" then
        db.panelWidth = self.defaults.panelWidth
    end
    if type(db.panelX) ~= "number" then
        db.panelX = self.defaults.panelX
    end
    if type(db.panelY) ~= "number" then
        db.panelY = self.defaults.panelY
    end
    if db.panelPoint == nil then
        db.panelPoint = self.defaults.panelPoint
    end
    if db.panelRelativePoint == nil then
        db.panelRelativePoint = self.defaults.panelRelativePoint
    end
    if db.panelLocked == nil then
        db.panelLocked = false
    end
    if db.showQTL == nil then
        db.showQTL = true
    end
    if db.showTimeLevel == nil then
        db.showTimeLevel = true
    end
    if db.showTimePlayed == nil then
        db.showTimePlayed = true
    end

    local version = tonumber(db.dbVersion) or 1
    if version < 2 then
        if db.point == "BOTTOM" and db.relativePoint == "BOTTOM" and (db.x == 0 or db.x == nil) and db.y == 28 then
            db.y = 0
        end
    end
    if version < 4 then
        if (db.width or 0) < 600 then
            db.width = 720
        end
    end
    if version < 5 then
        db.statsDisplayMode = db.statsDisplayMode or "EMBEDDED"
        if db.showQTL == nil then
            db.showQTL = true
        end
        if (db.width or 0) < 660 then
            db.width = 720
        end
    end
    if version < 6 then
        db.panelWidth = 340
        db.panelY = db.panelY or 80
    end
    if version < 9 then
        if db.showTimeLevel == nil then
            db.showTimeLevel = true
        end
        if db.showTimePlayed == nil then
            db.showTimePlayed = true
        end
        db.dbVersion = 9
    end
    if version < 12 then
        if db.panelPoint == "TOPLEFT" and db.panelRelativePoint == "TOPLEFT" and db.panelX == 0 and db.panelY == 0 then
            db.panelPoint = self.defaults.panelPoint
            db.panelRelativePoint = self.defaults.panelRelativePoint
            db.panelX = self.defaults.panelX
            db.panelY = self.defaults.panelY
        end
        db.dbVersion = 12
    end
    -- Purge legacy QoL keys now owned by XiusCore
    db.fasterLoot = nil
    db.autoSellJunk = nil
    db.trainAllButton = nil
    db.maxRankActionBars = nil
    db.autoRepair = nil
    if version < 13 then
        if db.enabled == nil then
            db.enabled = true
        end
        if db.barStyle ~= "minimal" then
            db.barStyle = "blizzard"
        end
        if db.autoTrackRep == nil then
            db.autoTrackRep = false
        end
        if type(db.cardHeight) ~= "number" then
            db.cardHeight = 64
        end
        db.dbVersion = 13
    end
    -- Legacy pass kept for older profiles that never reached the razor-thin bar model.
    if version < 15 then
        if (db.cardHeight or 0) >= 50 then
            db.cardHeight = 8
        end
        db.dbVersion = 15
    end
    -- Wide strip + StatusBar thickness: restore full width, cardHeight = fill px.
    if version < 16 then
        if (db.width or 0) > 0 and (db.width or 0) < 600 then
            db.width = 680
        end
        if (db.cardHeight or 0) > 16 then
            db.cardHeight = 8
        elseif (db.cardHeight or 0) < 4 then
            db.cardHeight = 8
        end
        if type(db.panelWidth) ~= "number" or (db.panelWidth or 0) < 280 then
            db.panelWidth = 340
        end
        db.dbVersion = 16
    end
    -- Medium-slim fill: 12px default (6-20 range), migrate razor-thin 8px saves.
    if version < 17 then
        if (db.cardHeight or 0) <= 8 then
            db.cardHeight = 12
        elseif (db.cardHeight or 0) > 20 then
            db.cardHeight = 12
        end
        db.dbVersion = 17
    end
    if version < 18 then
        if type(db.barTextSize) ~= "number" then
            db.barTextSize = 11
        end
        db.dbVersion = 18
    end
    if version < 19 then
        if db.islandMode == nil then
            db.islandMode = false
        end
        if type(db.islandCollapsedWidth) ~= "number" then
            db.islandCollapsedWidth = 240
        end
        if type(db.islandHoverDelay) ~= "number" then
            db.islandHoverDelay = 0.25
        end
        db.dbVersion = 19
    end
    if version < 20 then
        if db.barLayout ~= "classic" then
            db.barLayout = "slim"
        end
        db.dbVersion = 20
    end
    if version < 21 then
        -- Lifetime TTL OVERALL fields on accountLeveling.characters (levelXPMax, playedTotal).
        db.dbVersion = 21
    end
    if version < 22 then
        if db.showQuestXPFill == nil then
            db.showQuestXPFill = true
        end
        if db.showQuestXPMark == nil then
            db.showQuestXPMark = true
        end
        if db.showQuestRepFill == nil then
            db.showQuestRepFill = true
        end
        if db.showQuestRepMark == nil then
            db.showQuestRepMark = true
        end
        db.dbVersion = 22
    end
    if version < 23 then
        if db.showFarmGPH == nil then
            db.showFarmGPH = true
        end
        if db.showFarmLoot == nil then
            db.showFarmLoot = false
        end
        if db.farmAutoStartDungeon == nil then
            db.farmAutoStartDungeon = false
        end
        if db.farmVendorButton == nil then
            db.farmVendorButton = true
        end
        if db.farmVendorGreys == nil then
            db.farmVendorGreys = true
        end
        if db.farmLootSort ~= "newest" then
            db.farmLootSort = "value"
        end
        if type(db.farmGoldGoal) ~= "number" then
            db.farmGoldGoal = 0
        end
        if type(db.farmLootCap) ~= "number" then
            db.farmLootCap = 40
        end
        db.dbVersion = 23
    end
    if version < 24 then
        if type(db.killStreak) ~= "table" then
            db.killStreak = CopyDefaults(self.defaults.killStreak, {})
        end
        if db.killStreak.showCounter == nil then
            db.killStreak.showCounter = true
        end
        db.dbVersion = 24
    end
    if db.enabled == nil then
        db.enabled = true
    end
    -- Chrome style is now centralized under Xius Core -> General (UI Style); migrate legacy values.
    db.barStyle = "blizzard"
    if db.barLayout ~= "classic" then
        db.barLayout = "slim"
    end
    if db.autoTrackRep == nil then
        db.autoTrackRep = false
    end
    if db.autoTrackRepIgnoreExalted == nil then
        db.autoTrackRepIgnoreExalted = true
    end
    if db.autoTrackRepOnlyOutOfCombat == nil then
        db.autoTrackRepOnlyOutOfCombat = false
    end
    if db.repPickerMode ~= "MANUAL" then
        db.repPickerMode = "AUTO"
    end
    if type(db.cardHeight) ~= "number" then
        db.cardHeight = self.defaults.cardHeight
    end
    if type(db.barTextSize) ~= "number" then
        db.barTextSize = self.defaults.barTextSize
    end
    if db.islandMode == nil then
        db.islandMode = false
    end
    if type(db.islandCollapsedWidth) ~= "number" then
        db.islandCollapsedWidth = self.defaults.islandCollapsedWidth
    end
    if type(db.islandHoverDelay) ~= "number" then
        db.islandHoverDelay = self.defaults.islandHoverDelay
    end
    if type(db.scale) ~= "number" then
        db.scale = self.defaults.scale
    end
    if type(XiusXPRepTrackerCharDB) ~= "table" then
        XiusXPRepTrackerCharDB = {}
    end
    if type(XiusXPRepTrackerCharDB.careerLevelStats) ~= "table" then
        XiusXPRepTrackerCharDB.careerLevelStats = {}
    end
    if type(XiusXPRepTrackerCharDB.farm) ~= "table" then
        XiusXPRepTrackerCharDB.farm = {}
    end
    self.charDB = XiusXPRepTrackerCharDB
    self.careerLevelStats = XiusXPRepTrackerCharDB.careerLevelStats

    -- Account-wide leveling telemetry lives on the ## SavedVariables table.
    if type(db.accountLeveling) ~= "table" then
        db.accountLeveling = {
            characters = {},
            levelAverages = {},
            levelMedians = {},
        }
    end
    if type(db.accountLeveling.characters) ~= "table" then
        db.accountLeveling.characters = {}
    end
    if type(db.accountLeveling.levelAverages) ~= "table" then
        db.accountLeveling.levelAverages = {}
    end
    if type(db.accountLeveling.levelMedians) ~= "table" then
        db.accountLeveling.levelMedians = {}
    end
    -- Ensure lifetime TTL fields exist on every FirstName-Surname character row.
    for _, char in pairs(db.accountLeveling.characters) do
        if type(char) == "table" then
            if type(char.levelXPMax) ~= "table" then
                char.levelXPMax = {}
            end
            if type(char.playedTotal) ~= "number" then
                char.playedTotal = 0
            end
            if type(char.playedLevel) ~= "number" then
                char.playedLevel = 0
            end
        end
    end
    self.accountLeveling = db.accountLeveling

    if db.showOverallTTL == nil then
        db.showOverallTTL = true
    end
    if db.showQuestXPFill == nil then
        db.showQuestXPFill = true
    end
    if db.showQuestXPMark == nil then
        db.showQuestXPMark = true
    end
    if db.showQuestRepFill == nil then
        db.showQuestRepFill = true
    end
    if db.showQuestRepMark == nil then
        db.showQuestRepMark = true
    end
    if db.showFarmGPH == nil then
        db.showFarmGPH = true
    end
    if db.showFarmLoot == nil then
        db.showFarmLoot = false
    end
    if db.farmAutoStartDungeon == nil then
        db.farmAutoStartDungeon = false
    end
    if db.farmVendorButton == nil then
        db.farmVendorButton = true
    end
    if db.farmVendorGreys == nil then
        db.farmVendorGreys = true
    end
    if db.farmLootSort ~= "newest" then
        db.farmLootSort = "value"
    end
    if type(db.farmGoldGoal) ~= "number" or db.farmGoldGoal < 0 then
        db.farmGoldGoal = 0
    end
    if type(db.farmLootCap) ~= "number" then
        db.farmLootCap = 40
    end
    db.farmLootCap = math.max(8, math.min(60, math.floor(db.farmLootCap)))
    db.width = math.max(500, math.min(1200, db.width))
    db.panelWidth = math.max(280, math.min(520, db.panelWidth))
    db.cardHeight = math.max(6, math.min(28, db.cardHeight))
    db.barTextSize = math.max(8, math.min(18, db.barTextSize))
    db.islandCollapsedWidth = math.max(180, math.min(320, db.islandCollapsedWidth))
    db.islandHoverDelay = math.max(0.2, math.min(0.4, db.islandHoverDelay))
    db.scale = math.max(0.75, math.min(1.5, db.scale))

    -- Join XiusCore profile table so /xius profile switches keep XP/Rep settings.
    if type(_G.XiusUIDB) ~= "table" then
        _G.XiusUIDB = {}
    end
    XiusUIDB = _G.XiusUIDB
    if type(XiusUIDB.xprep) ~= "table" then
        XiusUIDB.xprep = self.db
    elseif XiusUIDB.xprep ~= self.db then
        for key, value in pairs(XiusUIDB.xprep) do
            if self.db[key] == nil then
                self.db[key] = value
            end
        end
        XiusUIDB.xprep = self.db
    end
    XiusXPRepTrackerDB = self.db
end

-- Keep XiusXPRepTrackerDB, XiusUIDB.xprep, and FBT.db aliased after profile switches.
function FBT:SyncProfileDB()
    if type(XiusUIDB) == "table" and type(XiusUIDB.xprep) == "table" then
        if self.db ~= XiusUIDB.xprep then
            self.db = XiusUIDB.xprep
        end
        if XiusXPRepTrackerDB ~= XiusUIDB.xprep then
            XiusXPRepTrackerDB = XiusUIDB.xprep
        end
    elseif type(XiusXPRepTrackerDB) == "table" then
        self.db = XiusXPRepTrackerDB
        if type(XiusUIDB) == "table" then
            XiusUIDB.xprep = XiusXPRepTrackerDB
        end
    end
    if type(self.db) == "table" then
        CopyDefaults(self.defaults, self.db)
        local db = self.db
        local version = tonumber(db.dbVersion) or 1
        if version < 16 then
            if (db.width or 0) > 0 and (db.width or 0) < 600 then
                db.width = 680
            end
            if (db.cardHeight or 0) > 16 then
                db.cardHeight = 8
            elseif (db.cardHeight or 0) < 4 then
                db.cardHeight = 8
            end
            if type(db.panelWidth) ~= "number" or (db.panelWidth or 0) < 280 then
                db.panelWidth = 340
            end
            db.dbVersion = 16
        end
        if version < 17 then
            if (db.cardHeight or 0) <= 8 then
                db.cardHeight = 12
            elseif (db.cardHeight or 0) > 20 then
                db.cardHeight = 12
            end
            db.dbVersion = 17
        end
        if version < 18 then
            if type(db.barTextSize) ~= "number" then
                db.barTextSize = 11
            end
            db.dbVersion = 18
        end
        if version < 19 then
            if db.islandMode == nil then
                db.islandMode = false
            end
            if type(db.islandCollapsedWidth) ~= "number" then
                db.islandCollapsedWidth = 240
            end
            if type(db.islandHoverDelay) ~= "number" then
                db.islandHoverDelay = 0.25
            end
            db.dbVersion = 19
        end
        if version < 20 then
            if db.barLayout ~= "classic" then
                db.barLayout = "slim"
            end
            db.dbVersion = 20
        end
        if version < 21 then
            db.dbVersion = 21
        end
        if version < 22 then
            if db.showQuestXPFill == nil then
                db.showQuestXPFill = true
            end
            if db.showQuestXPMark == nil then
                db.showQuestXPMark = true
            end
            if db.showQuestRepFill == nil then
                db.showQuestRepFill = true
            end
            if db.showQuestRepMark == nil then
                db.showQuestRepMark = true
            end
            db.dbVersion = 22
        end
        if version < 23 then
            if db.showFarmGPH == nil then
                db.showFarmGPH = true
            end
            if db.showFarmLoot == nil then
                db.showFarmLoot = false
            end
            db.dbVersion = 23
        end
        if db.barLayout ~= "classic" then
            db.barLayout = "slim"
        end
        if type(db.accountLeveling) == "table" and type(db.accountLeveling.characters) == "table" then
            for _, char in pairs(db.accountLeveling.characters) do
                if type(char) == "table" then
                    if type(char.levelXPMax) ~= "table" then
                        char.levelXPMax = {}
                    end
                    if type(char.playedTotal) ~= "number" then
                        char.playedTotal = 0
                    end
                    if type(char.playedLevel) ~= "number" then
                        char.playedLevel = 0
                    end
                end
            end
        end
        db.width = math.max(500, math.min(1200, db.width or self.defaults.width))
        db.panelWidth = math.max(280, math.min(520, db.panelWidth or self.defaults.panelWidth))
        db.cardHeight = math.max(6, math.min(28, db.cardHeight or self.defaults.cardHeight))
        db.barTextSize = math.max(8, math.min(18, db.barTextSize or self.defaults.barTextSize))
        db.islandCollapsedWidth = math.max(180, math.min(320, db.islandCollapsedWidth or self.defaults.islandCollapsedWidth))
        db.islandHoverDelay = math.max(0.2, math.min(0.4, db.islandHoverDelay or self.defaults.islandHoverDelay))
        db.scale = math.max(0.75, math.min(1.5, db.scale or self.defaults.scale))
        if db.repPickerMode ~= "MANUAL" then
            db.repPickerMode = "AUTO"
        end
    end
end

function FBT:NotifySettingsChanged(key)
    if self.SyncProfileDB then
        self:SyncProfileDB()
    end
    if self.ApplySettings then
        self:ApplySettings(key)
    end
end

function FBT:ResetCareerStats()
    if type(XiusXPRepTrackerCharDB) ~= "table" then
        XiusXPRepTrackerCharDB = {}
    end
    XiusXPRepTrackerCharDB.careerLevelStats = {}
    self.charDB = XiusXPRepTrackerCharDB
    self.careerLevelStats = XiusXPRepTrackerCharDB.careerLevelStats
    if self.OnCareerStatsReset then
        self:OnCareerStatsReset()
    end
    self:Print("Career leveling history reset.")
end

function FBT:Print(msg)
    DEFAULT_CHAT_FRAME:AddMessage("|cffFFD100[Xius Tracker]|r " .. tostring(msg))
end

function FBT:OpenOptions(subTab)
    local function openNow()
        local Lib = _G.XiusCoreSettingsLib
        if not Lib then
            return
        end
        if Lib.OpenModule then
            Lib:OpenModule("XPRep", subTab)
            if C_Timer and C_Timer.After and self.NudgePanelClearOfOptions then
                C_Timer.After(0, function()
                    FBT:NudgePanelClearOfOptions()
                end)
            elseif self.NudgePanelClearOfOptions then
                self:NudgePanelClearOfOptions()
            end
            return
        end
        if Lib.Open then
            Lib:Open("XPRep")
        end
    end
    local locked = false
    if InCombatLockdown then
        local ok, value = pcall(InCombatLockdown)
        local secret = false
        if issecretvalue then
            local sok, flagged = pcall(issecretvalue, value)
            secret = (not sok) or flagged == true
        end
        locked = (not ok) or secret or (value == true)
    end
    if locked then
        self:Print("Options open after combat.")
        local core = _G.XiusCore
        local gate = core and core.UseService and core:UseService("CombatGate")
        if gate and gate.Defer then
            gate:Defer("xxp-open-options", openNow)
            return
        end
        if not self._openRegen then
            local regen = CreateFrame("Frame")
            regen:RegisterEvent("PLAYER_REGEN_ENABLED")
            regen:SetScript("OnEvent", function(selfFrame)
                if self._openPending then
                    self._openPending = nil
                    openNow()
                end
                selfFrame:UnregisterEvent("PLAYER_REGEN_ENABLED")
            end)
            self._openRegen = regen
        end
        self._openPending = true
        self._openRegen:RegisterEvent("PLAYER_REGEN_ENABLED")
        return
    end
    openNow()
end

function FBT:HandleSlash(msg)
    msg = (msg or ""):match("^%s*(.-)%s*$") or ""
    msg = string.lower(msg)
    if msg == "" or msg == "config" or msg == "opt" or msg == "options" or msg == "settings" then
        self:OpenOptions()
    elseif msg == "lock" then
        if self.ToggleLock then
            self:ToggleLock()
        end
    elseif msg == "panel" or msg == "box" or msg == "separate" then
        if self.db then
            if self.db.statsDisplayMode == "SEPARATE" then
                self.db.statsDisplayMode = "EMBEDDED"
                self:NotifySettingsChanged("statsDisplayMode")
                self:Print("Stats now expand on the XP/rep card.")
            else
                self.db.statsDisplayMode = "SEPARATE"
                self:NotifySettingsChanged("statsDisplayMode")
                self:Print("Stats moved to a separate box.")
            end
        end
    elseif msg == "reset" then
        if self.ResetSession then
            self:ResetSession()
        end
    elseif msg == "farm" or msg == "gph" then
        if self.PrintFarmStatus then
            self:PrintFarmStatus()
        end
    elseif msg == "farm start" or msg == "gph start" then
        if self.StartFarmSession then
            self:StartFarmSession()
        end
    elseif msg == "farm pause" or msg == "gph pause" then
        if self.PauseFarmSession then
            self:PauseFarmSession()
        end
    elseif msg == "farm resume" or msg == "gph resume" then
        if self.ResumeFarmSession then
            self:ResumeFarmSession()
        end
    elseif msg == "farm new" or msg == "gph new" then
        if self.NewFarmSession then
            self:NewFarmSession()
        end
    elseif msg == "farm reset" or msg == "gph reset" then
        if self.ResetFarmSession then
            self:ResetFarmSession()
        end
    elseif msg == "resetbg" or msg == "bg reset" or msg == "bgreset" then
        if self.ResetBGStats then
            self:ResetBGStats()
        end
    elseif msg == "bg" or msg == "bgstats" then
        if self.PrintBGStats then
            self:PrintBGStats()
        end
    elseif msg == "unlock" then
        if self.db then
            self.db.isLocked = false
            self.db.panelLocked = false
            self:NotifySettingsChanged("isLocked")
            self:NotifySettingsChanged("panelLocked")
            self:Print("Card and stats box unlocked. Use Unlock Frames in /xius to move.")
        end
    elseif msg == "killstreak" or msg == "streak" or msg == "ks" then
        self:OpenOptions("killstreak")
    elseif msg == "buff" or msg == "buffs" or msg == "bufftracker" then
        self:OpenOptions("bufftracker")
    elseif msg == "spell" or msg == "spells" or msg == "spellupgrade" or msg == "ranks" then
        self:OpenOptions("spellupgrade")
    else
        self:Print("Commands: /xxp config  |  /xxp lock  |  /xxp unlock  |  /xxp panel  |  /xxp reset  |  /xxp farm  |  /xxp bg  |  /xxp resetbg  |  /xxp killstreak  |  /xxp buffs  |  /xxp spells  |  /xkill  |  /xbt  |  /xspell")
    end
end

SLASH_XIUSXPTRACKER1 = "/xxp"
-- Legacy aliases stay bound silently so old macros keep working.
SLASH_XIUSXPTRACKER2 = "/xt"
SLASH_XIUSXPTRACKER3 = "/xiusxp"
SLASH_XIUSXPTRACKER4 = "/xrep"
SLASH_XIUSXPTRACKER5 = "/xxr"
SlashCmdList.XIUSXPTRACKER = function(msg)
    FBT:HandleSlash(msg)
end

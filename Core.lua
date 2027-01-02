--[[
    Xius XP/Rep Tracker - Core.lua
    Unified HUD card: header + expanding stats (or separate stats box),
    session engine, Blizzard bar replacement.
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


-- Compacted locals for Lua 5.1's 200-local main-chunk limit.
local C = {
    CARD_WIDTH = 680,
    HEIGHT_COLLAPSED = 45,
    PANEL_WIDTH = 340,
    PANEL_HEIGHT = 168,
    PANEL_MIN_WIDTH = 280,
    PANEL_MAX_WIDTH = 520,
    -- Outer inset from container border to text / StatusBar edges (Slim default).
    PAD = 8,
    CONTROL_ROW_H = 18,
    -- Content height before insets (label + inner gap + value at default text size).
    STAT_CELL_H = 22,
    -- Extra room so uppercase label glyphs (SESSION XP, RESTED, …) are not clipped.
    STAT_CELL_TOP_INSET = 3,
    STAT_CELL_BOTTOM_INSET = 1,
    STAT_PAIR_GAP = 3,
    -- Space between Reset / gear row and the first stat-grid row.
    DRAWER_CTRL_GAP = 4,
    DRAWER_BOTTOM_PAD = 5,
    LABEL_FONT = 11,
    MIN_BAR_TEXT = 8,
    MAX_BAR_TEXT = 18,
    -- Breathing room between Experience / % text and the StatusBar fill.
    LABEL_GAP = 6,
    BADGE_SIZE = 28,
    MIN_BAR_THICKNESS = 6,
    MAX_BAR_THICKNESS = 28,
    DEFAULT_BAR_THICKNESS = 12,
    -- Text stays above the fill until the slider reaches this thickness.
    OVERLAY_BAR_MIN = 16,
    ANIM_SPEED = 14,
    -- Dynamic Island morph durations (seconds).
    ISLAND_EXPAND_DUR = 0.24,
    ISLAND_COLLAPSE_DUR = 0.20,
    HOVER_HIDE_DELAY = 0.3,
    KILL_SAMPLE_SIZE = 5,
    QUEST_SAMPLE_SIZE = 5,
    MIN_WIDTH = 500,
    MAX_WIDTH = 1200,
    NUM_COLUMNS = 8,
    PANEL_COLUMNS = 3,
    LEFT_MARGIN = 6,
    RIGHT_MARGIN = 6,
    CAREER_IDLE_THRESHOLD = 120,
    -- Account-wide leveling: ignore idle stretches with no XP for this long (15 min).
    ACCOUNT_XP_IDLE = 900,
    MAX_LEVEL_SPLITS = 59,
}
C.STAT_CELL_FULL_H = C.STAT_CELL_H + C.STAT_CELL_TOP_INSET + C.STAT_CELL_BOTTOM_INSET
C.STATS_EXTRA = C.CONTROL_ROW_H + C.DRAWER_CTRL_GAP + (C.STAT_CELL_FULL_H * 2 + C.STAT_PAIR_GAP) + C.DRAWER_BOTTOM_PAD

-- Bar Layout presets (Slim vs Classic Thick). Kept on Const — no new file-scope locals.
C.LAYOUT_PRESETS = {
    slim = {
        barHeight = 12,
        pad = 8,
        labelGap = 6,
        badgeSize = 28,
        badgeFixed = false,
        dualBarCap = 8,
        statInnerGap = 6,
        statPairGap = 3,
        drawerCtrlGap = 4,
        collapsedMin = 42,
        collapsedMax = 72,
    },
    classic = {
        barHeight = 20,
        pad = 10,
        labelGap = 8,
        badgeSize = 34,
        badgeFixed = true,
        dualBarCap = 12,
        statInnerGap = 7,
        statPairGap = 5,
        drawerCtrlGap = 6,
        -- pad*2 + 34px badge must fit without clipping the standing/level badge.
        collapsedMin = 56,
        collapsedMax = 110,
    },
}

local S = {
    BADGE_SIZE = 28,
    HEADER_H = 28,
    XP_BAR_H = 12,
    REP_BAR_H = 10,
    drawerBodyHeight = 0,
    headerDual = false,
    hideToken = 0,
    factionScanReady = false,
    ticker = nil,
    watchedCache = nil,
    watchedCacheValid = false,
    watchedCacheTime = 0,
    refreshQueued = false,
    pendingLayout = false,
    refreshHeader = false,
    refreshStats = false,
    playedLastRequest = 0,
    careerLastTickAt = 0,
    careerLastActivityAt = 0,
    careerPaceDirty = true,
    cachedCareerRate = 0,
    cachedCareerLevels = 0,
    cachedMaxLevel = nil,
    factionScanCount = 0,
    blizzBarCacheAt = 0,
    -- Quest log XP/Rep prediction (debounced; no idle OnUpdate).
    questPredQueued = false,
    questPred = {
        completedXP = 0,
        allXP = 0,
        completedRep = 0,
        allRep = 0,
        watchedFactionID = 0,
        scanAt = 0,
    },
}
S.drawerBodyHeight = C.STATS_EXTRA

local Fn = {}
ns.Const = C
ns.State = S
ns.Fn = Fn
ns.Data = ns.Data or {}

-- Fallback drawer body height until LayoutStatsGrid measures real content.

-- cardHeight in SavedVariables is StatusBar thickness (6-28px), not outer frame height.
function Fn.ActiveLayoutPreset()
    local presets = C.LAYOUT_PRESETS
    if not presets then
        return nil
    end
    if FBT.db and FBT.db.barLayout == "classic" then
        return presets.classic or presets.slim
    end
    return presets.slim or presets.classic
end

function Fn.IsClassicBarLayout()
    return FBT.db and FBT.db.barLayout == "classic"
end

function Fn.LayoutPad()
    local preset = Fn.ActiveLayoutPreset()
    if preset and type(preset.pad) == "number" then
        return preset.pad
    end
    return C.PAD
end

function Fn.LabelGap()
    local preset = Fn.ActiveLayoutPreset()
    if preset and type(preset.labelGap) == "number" then
        return preset.labelGap
    end
    return C.LABEL_GAP
end

function Fn.StatPairGap()
    local preset = Fn.ActiveLayoutPreset()
    if preset and type(preset.statPairGap) == "number" then
        return preset.statPairGap
    end
    return C.STAT_PAIR_GAP
end

function Fn.DrawerCtrlGap()
    local preset = Fn.ActiveLayoutPreset()
    if preset and type(preset.drawerCtrlGap) == "number" then
        return preset.drawerCtrlGap
    end
    return C.DRAWER_CTRL_GAP
end

function Fn.StatusBarThickness()
    local h = C.DEFAULT_BAR_THICKNESS
    if FBT.db and type(FBT.db.cardHeight) == "number" then
        h = FBT.db.cardHeight
    end
    if h < C.MIN_BAR_THICKNESS then
        return C.MIN_BAR_THICKNESS
    end
    if h > C.MAX_BAR_THICKNESS then
        return C.MAX_BAR_THICKNESS
    end
    return h
end

function Fn.BarTextSize()
    local s = C.LABEL_FONT
    if FBT.db and type(FBT.db.barTextSize) == "number" then
        s = FBT.db.barTextSize
    end
    if s < C.MIN_BAR_TEXT then
        return C.MIN_BAR_TEXT
    end
    if s > C.MAX_BAR_TEXT then
        return C.MAX_BAR_TEXT
    end
    return s
end

function Fn.StatLabelSize()
    return math.max(7, math.floor(Fn.BarTextSize() * 0.72 + 0.5))
end

function Fn.StatValueSize()
    return math.max(8, math.floor(Fn.BarTextSize() * 0.88 + 0.5))
end

function Fn.StatInnerGap()
    local preset = Fn.ActiveLayoutPreset()
    if preset and type(preset.statInnerGap) == "number" then
        return preset.statInnerGap
    end
    return 6
end

function Fn.DrawerControlRowHeight()
    return math.max(C.CONTROL_ROW_H, Fn.StatValueSize() + 8)
end

function Fn.MeasureFontStringHeight(fs, fallback)
    if fs and fs.GetStringHeight then
        local h = fs:GetStringHeight()
        if not (Fn.ValueHidden and Fn.ValueHidden(h)) and type(h) == "number" and h > 0 then
            return math.max(fallback, h)
        end
    end
    return fallback
end

function Fn.StatCellTopInset()
    return C.STAT_CELL_TOP_INSET or 3
end

function Fn.StatCellBottomInset()
    return C.STAT_CELL_BOTTOM_INSET or 1
end

function Fn.MeasureStatCellHeight(stat)
    local labelH = Fn.StatLabelSize()
    local valueH = Fn.StatValueSize()
    if stat then
        labelH = Fn.MeasureFontStringHeight(stat.label, labelH)
        valueH = Fn.MeasureFontStringHeight(stat.value, valueH)
    end
    return Fn.StatCellTopInset() + labelH + Fn.StatInnerGap() + valueH + Fn.StatCellBottomInset()
end

function Fn.StatCellHeight()
    if type(S.statCellHeight) == "number" and S.statCellHeight > 0 then
        return S.statCellHeight
    end
    return Fn.StatCellTopInset() + Fn.StatLabelSize() + Fn.StatInnerGap() + Fn.StatValueSize() + Fn.StatCellBottomInset()
end

function Fn.MeasureHeaderTextHeight()
    local size = Fn.BarTextSize()
    local measured = 0
    local ui = ns.UI
    if ui and ui.leftLabel and ui.leftLabel.GetStringHeight then
        local h = ui.leftLabel:GetStringHeight()
        if not (Fn.ValueHidden and Fn.ValueHidden(h)) and type(h) == "number" and h > 0 then
            measured = h
        end
    end
    if measured <= 0 and ui and ui.rightPct and ui.rightPct.GetStringHeight then
        local h = ui.rightPct:GetStringHeight()
        if not (Fn.ValueHidden and Fn.ValueHidden(h)) and type(h) == "number" and h > 0 then
            measured = h
        end
    end
    if measured > 0 then
        return math.max(size, measured)
    end
    return size
end

function Fn.CardPad()
    if Fn.IsIslandPill() then
        return 2
    end
    return Fn.LayoutPad()
end

function Fn.CompactBarHeight(dual)
    local h = Fn.StatusBarThickness()
    if Fn.IsIslandPill() then
        return math.max(8, math.min(12, h))
    end
    if dual then
        -- Two fills + label must stay inside the collapsed strip.
        local preset = Fn.ActiveLayoutPreset()
        local cap = (preset and preset.dualBarCap) or 8
        return math.max(C.MIN_BAR_THICKNESS, math.min(h, cap))
    end
    return h
end

function Fn.UsesBarOverlay(dual)
    if dual then
        return false
    end
    if Fn.IsIslandPill() then
        return false
    end
    return Fn.StatusBarThickness() >= C.OVERLAY_BAR_MIN
end

-- Height = pad + textH + labelGap + barH + pad (badge sized to match).
function Fn.CardCollapsedHeight()
    if Fn.IsIslandPill() then
        return Fn.IslandPillHeight()
    end
    local preset = Fn.ActiveLayoutPreset()
    local pad = Fn.CardPad()
    local gap = Fn.LabelGap()
    local textH = Fn.MeasureHeaderTextHeight()
    local dual = S.headerDual
    local barH = Fn.CompactBarHeight(dual)
    local content
    if dual then
        content = textH + gap + barH + 1 + barH
    elseif Fn.UsesBarOverlay(false) then
        content = math.max(textH, barH)
    else
        content = textH + gap + barH
    end
    local h = pad * 2 + content
    local minH = (preset and preset.collapsedMin) or 42
    local maxH = (preset and preset.collapsedMax) or 72
    -- Never let a fixed badge sit taller than the header strip.
    if preset and preset.badgeFixed and type(preset.badgeSize) == "number" then
        local badgeNeed = pad * 2 + preset.badgeSize
        if minH < badgeNeed then
            minH = badgeNeed
        end
        if h < badgeNeed then
            h = badgeNeed
        end
    end
    if h < minH then
        return minH
    end
    if h > maxH then
        return maxH
    end
    return h
end

function Fn.CompactBadgeSize()
    local preset = Fn.ActiveLayoutPreset()
    local headerH = math.max(16, Fn.CardCollapsedHeight() - Fn.CardPad() * 2)
    if preset and preset.badgeFixed and type(preset.badgeSize) == "number" then
        -- Clamp fixed badge into the live header so Classic Thick never overflows.
        return math.max(22, math.min(preset.badgeSize, headerH))
    end
    local prefer = (preset and preset.badgeSize) or C.BADGE_SIZE
    if headerH < 22 then
        return 22
    end
    if headerH > 36 then
        return 36
    end
    if prefer and headerH >= prefer then
        return math.min(headerH, prefer + 4)
    end
    return headerH
end

function Fn.CardExpandedHeight()
    return Fn.CardCollapsedHeight() + (S.drawerBodyHeight or C.STATS_EXTRA)
end

function Fn.SavedColor(saved, fallback)
    if type(saved) ~= "table" then
        return fallback[1], fallback[2], fallback[3]
    end
    local r = tonumber(saved[1])
    local g = tonumber(saved[2])
    local b = tonumber(saved[3])
    if not r or not g or not b then
        return fallback[1], fallback[2], fallback[3]
    end
    return r, g, b
end

local COLOR = {
    bg = { 0.06, 0.06, 0.08, 0.92 },
    border = { 1.0, 0.82, 0.35, 1 },
    gold = { 1, 209 / 255, 0 },
    label = { 154 / 255, 161 / 255, 178 / 255 },
    value = { 1, 1, 1 },
    xp = { 122 / 255, 50 / 255, 201 / 255 },
    rest = { 31 / 255, 139 / 255, 255 },
    rep = { 0.36, 0.70, 0.92 },
    -- Quest prediction overlays (#33e680 XP fill, #ffd100 XP mark, #40d9ff Rep fill, #ff99ff Rep mark).
    questXPFill = { 0x33 / 255, 0xe6 / 255, 0x80 / 255, 0.55 },
    questXPMark = { 1, 0xd1 / 255, 0 },
    questRepFill = { 0x40 / 255, 0xd9 / 255, 1, 0.55 },
    questRepMark = { 1, 0x99 / 255, 1 },
    trough = { 9 / 255, 10 / 255, 12 / 255, 0.85 },
    trim = { 122 / 255, 99 / 255, 50 / 255, 1 },
    bad = { 0.90, 0.35, 0.32 },
    btn = { 24 / 255, 25 / 255, 29 / 255, 1 },
    btnHover = { 0.16, 0.14, 0.08, 1 },
}

local EXALTED_REMAINING_FROM_STANDING = {
    [1] = 36000 + 3000 + 3000 + 3000 + 6000 + 12000 + 21000,
    [2] = 3000 + 3000 + 3000 + 6000 + 12000 + 21000,
    [3] = 3000 + 3000 + 6000 + 12000 + 21000,
    [4] = 3000 + 6000 + 12000 + 21000,
    [5] = 6000 + 12000 + 21000,
    [6] = 12000 + 21000,
    [7] = 21000,
    [8] = 0,
}

-- Only the dedicated XP/rep tracking bars. Do not touch MainMenuBar overlay
-- frames or Edit Mode systems (PlayerFrame, Damage Meter) or taint spreads.
local BLIZZARD_BAR_NAMES = {
    "StatusTrackingBarManager",
    "MainStatusTrackingBarManager",
    "MainStatusTrackingBarContainer",
    "SecondaryStatusTrackingBarContainer",
    "MainStatusTrackingBar",
    "MainMenuExpBar",
    "ReputationWatchBar",
    "HonorWatchBar",
    "ArtifactWatchBar",
}

local ui = {}
ns.UI = ui
local session = {
    killXP = {},
    questXP = {},
    avgKillXP = 0,
    avgQuestXP = 0,
    xpEarned = 0,
    startingRep = 0,
    repBaselines = {},
    startMoney = 0,
    lastInstanceID = nil,
    instanceStartTime = nil,
    inInstance = false,
}
ns.Data.session = session
local factionStanding = {}
local watchedInfoTable = {}
local suppressedChatFrames = {}
ns.Data.factionStanding = factionStanding
ns.Data.watchedInfoTable = watchedInfoTable

---@secret-guard v is-secret
function Fn.InCombatLocked()
    if type(InCombatLockdown) ~= "function" then
        return false
    end
    local ok, locked = pcall(InCombatLockdown)
    if not ok or Fn.ValueHidden(locked) then
        return true
    end
    return locked and true or false
end

function Fn.ValueHidden(v)
    if type(v) == "nil" then
        return false
    end
    local sv = S.secrets
    if sv == nil then
        local core = _G.XiusCore
        if type(core) == "table" and type(core.UseService) == "function" then
            sv = core:UseService("SecretValue") or false
        else
            sv = false
        end
        S.secrets = sv
    end
    if sv then
        if type(v) == "table" then
            return sv:IsSecretTable(v)
        end
        return sv:IsSecret(v)
    end
    -- Forever can throw from secret APIs; treat failure as hidden so XP/rep
    -- math never operates on restricted combat numbers.
    if issecretvalue then
        local ok, secret = pcall(issecretvalue, v)
        if not ok or secret then
            return true
        end
    end
    if issecrettable then
        local ok, secret = pcall(issecrettable, v)
        if ok and secret then
            return true
        end
    end
    if canaccessvalue then
        local ok, allowed = pcall(canaccessvalue, v)
        if not ok or not allowed then
            return true
        end
    end
    return false
end

function Fn.PublicNumber(v, fallback)
    if Fn.ValueHidden(v) then
        if fallback == nil then
            return 0
        end
        return fallback
    end
    if type(v) ~= "number" then
        if fallback == nil then
            return 0
        end
        return fallback
    end
    return v
end

function Fn.PublicString(v, fallback)
    if Fn.ValueHidden(v) then
        return fallback
    end
    if type(v) ~= "string" then
        return fallback
    end
    return v
end

function Fn.Clamp(v, minV, maxV)
    v = Fn.PublicNumber(v, minV)
    if v < minV then
        return minV
    end
    if v > maxV then
        return maxV
    end
    return v
end

function Fn.Round(n)
    n = Fn.PublicNumber(n, 0)
    if n >= 0 then
        return math.floor(n + 0.5)
    end
    return math.ceil(n - 0.5)
end

function Fn.FormatNumber(n)
    n = Fn.Round(n)
    if n == 0 then
        return "0"
    end
    local sign = ""
    if n < 0 then
        sign = "-"
        n = -n
    end
    if n < 1000 then
        return sign .. tostring(n)
    end
    if n < 1000000 then
        return string.format("%s%d,%03d", sign, math.floor(n / 1000), n % 1000)
    end
    if n < 1000000000 then
        return string.format(
            "%s%d,%03d,%03d",
            sign,
            math.floor(n / 1000000),
            math.floor((n % 1000000) / 1000),
            n % 1000
        )
    end
    return sign .. tostring(n)
end

function Fn.FormatCompact(n)
    n = Fn.PublicNumber(n, 0)
    local sign = n < 0 and "-" or ""
    n = math.abs(n)
    if n >= 1000000 then
        return sign .. string.format("%.1fm", n / 1000000)
    end
    if n >= 1000 then
        return sign .. string.format("%.1fk", n / 1000)
    end
    return sign .. tostring(Fn.Round(n))
end

function Fn.FormatClock(seconds)
    if not seconds or seconds < 0 or seconds == math.huge then
        return "--"
    end
    seconds = Fn.Round(seconds)
    local h = math.floor(seconds / 3600)
    local m = math.floor((seconds % 3600) / 60)
    if h > 1 then
        return string.format("%d hrs %d Min", h, m)
    end
    if h == 1 then
        return string.format("1 hr %d Min", m)
    end
    if m > 0 then
        local s = seconds % 60
        if s > 0 and m < 3 then
            return string.format("%d Min %d sec", m, s)
        end
        return string.format("%d Min", m)
    end
    return string.format("%d sec", seconds % 60)
end

-- Short TTL for the stat cell / compact tooltips (e.g. 1m 26s, 14m, 1h 12m).
function Fn.FormatCompactTTL(seconds)
    if type(seconds) ~= "number" or seconds < 0 or seconds ~= seconds or seconds == math.huge then
        return "--"
    end
    seconds = Fn.Round(seconds)
    if seconds < 60 then
        return string.format("%ds", seconds)
    end
    local m = math.floor(seconds / 60)
    local s = seconds % 60
    if m < 60 then
        if s > 0 and m < 20 then
            return string.format("%dm %ds", m, s)
        end
        return string.format("%dm", m)
    end
    local h = math.floor(m / 60)
    m = m % 60
    if m > 0 then
        return string.format("%dh %dm", h, m)
    end
    return string.format("%dh", h)
end

function Fn.FormatPlayedClock(seconds)
    if not seconds or seconds < 0 or seconds == math.huge then
        return "--"
    end
    seconds = Fn.Round(seconds)
    local d = math.floor(seconds / 86400)
    local h = math.floor((seconds % 86400) / 3600)
    local m = math.floor((seconds % 3600) / 60)
    if d > 1 then
        return string.format("%dd %d hr", d, h)
    end
    if d == 1 then
        return string.format("1d %d hr", h)
    end
    return Fn.FormatClock(seconds)
end

function Fn.FormatPercent(current, maxValue)
    if not maxValue or maxValue <= 0 then
        return "0.0%"
    end
    return string.format("%.1f%%", (current / maxValue) * 100)
end

function Fn.CoinString(copper)
    copper = math.abs(Fn.Round(copper or 0))
    if C_CurrencyInfo and C_CurrencyInfo.GetCoinTextureString then
        return C_CurrencyInfo.GetCoinTextureString(copper, 12)
    end
    local legacyCoin = _G.GetCoinTextureString
    if type(legacyCoin) == "function" then
        return legacyCoin(copper, 12)
    end
    local g = math.floor(copper / 10000)
    local s = math.floor((copper % 10000) / 100)
    local c = copper % 100
    return string.format("%dg %ds %dc", g, s, c)
end

function Fn.FormatGoldValue(copper)
    local amount = Fn.Round(copper or 0)
    if amount > 0 then
        return "+" .. Fn.CoinString(amount)
    end
    if amount < 0 then
        return "-" .. Fn.CoinString(amount)
    end
    return Fn.CoinString(0)
end


function Fn.SafeUnitLevel(unit)
    if not UnitLevel or unit == nil then
        return nil
    end
    local ok, level = pcall(UnitLevel, unit)
    if not ok or Fn.ValueHidden(level) or type(level) ~= "number" then
        return nil
    end
    return level
end

function Fn.GetPlayerMaxLevel()
    if S.cachedMaxLevel then
        return S.cachedMaxLevel
    end
    -- Forever can expose retail expansion helpers that return 70/80 while
    -- MAX_PLAYER_LEVEL / GetMaxPlayerLevel stay at the real Forever cap (60).
    -- Prefer the smallest positive candidate so max-level rep fallback still runs.
    local fallback = Fn.PublicNumber(MAX_PLAYER_LEVEL, 60)
    local best = nil
    local function consider(raw)
        if Fn.ValueHidden(raw) or type(raw) ~= "number" then
            return
        end
        local n = Fn.PublicNumber(raw, 0)
        if n > 0 and (not best or n < best) then
            best = n
        end
    end
    if GetMaxPlayerLevel then
        local ok, value = pcall(GetMaxPlayerLevel)
        if ok then
            consider(value)
        end
    end
    consider(fallback)
    if GetMaxLevelForPlayerExpansion then
        local ok, value = pcall(GetMaxLevelForPlayerExpansion)
        if ok then
            consider(value)
        end
    end
    if GetMaxLevelForLatestExpansion then
        local ok, value = pcall(GetMaxLevelForLatestExpansion)
        if ok then
            consider(value)
        end
    end
    if best and best > 0 then
        -- Only cache once the player is already at the candidate, or when
        -- GetMaxPlayerLevel / MAX_PLAYER_LEVEL agreed on a Forever-scale cap.
        local playerLevel = Fn.PublicNumber(Fn.SafeUnitLevel("player"), 1)
        if best <= 70 or playerLevel >= best or best == fallback then
            S.cachedMaxLevel = best
        end
        return best
    end
    return fallback
end

function Fn.IsPlayerMaxLevel()
    return Fn.PublicNumber(Fn.SafeUnitLevel("player"), 1) >= Fn.GetPlayerMaxLevel()
end

function Fn.InvalidateMaxLevelCache()
    S.cachedMaxLevel = nil
end

function Fn.IsSeparateStatsMode()
    return FBT.db and FBT.db.statsDisplayMode == "SEPARATE"
end

function Fn.IsIslandMode()
    return FBT.db and FBT.db.islandMode and not Fn.IsSeparateStatsMode()
end

function Fn.IslandCollapsedWidth()
    local w = 240
    if FBT.db and type(FBT.db.islandCollapsedWidth) == "number" then
        w = FBT.db.islandCollapsedWidth
    end
    if w < 180 then
        return 180
    end
    if w > 320 then
        return 320
    end
    return w
end

function Fn.IslandHoverDelay()
    local d = 0.25
    if FBT.db and type(FBT.db.islandHoverDelay) == "number" then
        d = FBT.db.islandHoverDelay
    end
    if d < 0.2 then
        return 0.2
    end
    if d > 0.4 then
        return 0.4
    end
    return d
end

function Fn.IsIslandPill()
    if not Fn.IsIslandMode() then
        return false
    end
    if ui._forceNonPill then
        return false
    end
    -- Full chrome + alpha during the morph; pill chrome only at rest.
    if ui.islandAnimActive then
        return false
    end
    return (ui.islandMorph or 0) <= 0.02
end

function Fn.IslandPillHeight()
    local barH = Fn.StatusBarThickness()
    if barH < 8 then
        barH = 8
    end
    if barH > 12 then
        barH = 12
    end
    local h = barH + 4
    if h < 14 then
        return 14
    end
    if h > 18 then
        return 18
    end
    return h
end

function Fn.IslandFullWidth()
    if FBT.db then
        local w = FBT.db.width or C.CARD_WIDTH
        if w < C.MIN_WIDTH then
            return C.MIN_WIDTH
        end
        if w > C.MAX_WIDTH then
            return C.MAX_WIDTH
        end
        return w
    end
    return C.CARD_WIDTH
end

function Fn.IslandFullCollapsedHeight()
    ui._forceNonPill = true
    local h = Fn.CardCollapsedHeight()
    ui._forceNonPill = false
    return h
end

function Fn.IslandFullExpandedHeight()
    return Fn.IslandFullCollapsedHeight() + (S.drawerBodyHeight or C.STATS_EXTRA)
end

function Fn.CubicEaseOut(t)
    if t <= 0 then
        return 0
    end
    if t >= 1 then
        return 1
    end
    local u = 1 - t
    return 1 - (u * u * u)
end

function Fn.IslandContentAlphaForMorph(morph, expanding)
    morph = Fn.Clamp(morph or 0, 0, 1)
    if expanding then
        -- Fade in across 35% -> 100% of the expand morph.
        if morph <= 0.35 then
            return 0
        end
        return Fn.Clamp((morph - 0.35) / 0.65, 0, 1)
    end
    -- Fade out across the first 0% -> 55% of collapse (morph 1.0 -> 0.45).
    if morph >= 1 then
        return 1
    end
    if morph <= 0.45 then
        return 0
    end
    return Fn.Clamp((morph - 0.45) / 0.55, 0, 1)
end

function Fn.ApplyIslandContentAlpha(alpha)
    alpha = Fn.Clamp(alpha or 0, 0, 1)
    ui.islandContentAlpha = alpha
    if ui.badge then
        ui.badge:SetAlpha(alpha)
    end
    if ui.leftLabel then
        ui.leftLabel:SetAlpha(alpha)
    end
    if ui.rightPct then
        ui.rightPct:SetAlpha(alpha)
    end
    if ui.stats then
        ui.stats:SetAlpha(alpha)
    end
    -- Expanded ding check rides with header text alpha; pill ding stays fully opaque.
    if ui.dingCheck and ui.dingCheck:IsShown() then
        if Fn.IsIslandPill() then
            ui.dingCheck:SetAlpha(1)
        else
            ui.dingCheck:SetAlpha(alpha)
        end
    end
end

function Fn.DesiredCardWidth()
    if Fn.IsIslandMode() then
        local morph = ui.islandMorph
        if type(morph) == "number" then
            local pillW = Fn.IslandCollapsedWidth()
            local fullW = Fn.IslandFullWidth()
            return pillW + (fullW - pillW) * Fn.Clamp(morph, 0, 1)
        end
        if Fn.IsIslandPill() then
            return Fn.IslandCollapsedWidth()
        end
    end
    return Fn.IslandFullWidth()
end

function Fn.SnapIslandTopAnchor()
    local card = ui.card
    if not card then
        return
    end
    if Fn.InCombatLocked() then
        S.pendingLayout = true
        return
    end
    local left, right, top = card:GetLeft(), card:GetRight(), card:GetTop()
    if Fn.ValueHidden(left) or Fn.ValueHidden(right) or Fn.ValueHidden(top) then
        S.pendingLayout = true
        return
    end
    if not left or not right or not top then
        return
    end
    local centerX = (left + right) / 2
    card:ClearAllPoints()
    card:SetPoint("TOP", UIParent, "BOTTOMLEFT", centerX, top)
    ui.growUp = false
end

function Fn.SetIslandClips(active)
    local card = ui.card
    if not card or not card.SetClipsChildren then
        return
    end
    card:SetClipsChildren(active and true or false)
end

-- Pin header + drawer to the full expanded width so text never reflows mid-morph.
function Fn.PinIslandExpandedContent()
    local card, header, stats = ui.card, ui.header, ui.stats
    if not card or not header then
        return
    end
    local fullW = Fn.IslandFullWidth()
    local collapsedH = Fn.IslandFullCollapsedHeight()
    local drawerH = math.max(1, S.drawerBodyHeight or C.STATS_EXTRA)
    local pad = Fn.LayoutPad()
    local headerH = math.max(10, collapsedH - pad * 2)
    local innerW = math.max(40, fullW - (pad + 1) * 2)
    S.HEADER_H = headerH
    header:ClearAllPoints()
    header:SetSize(innerW, headerH)
    header:SetPoint("TOP", card, "TOP", 0, -pad)
    if stats and stats:GetParent() == card then
        stats:ClearAllPoints()
        stats:SetWidth(innerW)
        stats:SetHeight(drawerH)
        stats:SetPoint("TOP", header, "BOTTOM", 0, -2)
        if not stats:IsShown() then
            stats:Show()
        end
    end
    if ui.badge then
        ui.badge:ClearAllPoints()
        ui.badge:SetPoint("LEFT", header, "LEFT", 0, 0)
        if not ui.badge:IsShown() then
            ui.badge:Show()
        end
    end
    Fn.ApplyBadgeChromeLayout()
    if ui.badgeIsRep and ui.levelText and ui.levelText.GetText then
        Fn.FitBadgeStandingText(ui.levelText:GetText())
    end
    if ui.leftLabel and not ui.leftLabel:IsShown() then
        ui.leftLabel:Show()
    end
    if ui.rightPct and not ui.rightPct:IsShown() then
        ui.rightPct:Show()
    end
    if ui.grip then
        ui.grip:Hide()
    end
    ui.dingCheckMode = nil
    if Fn.UpdateDingCheck then
        Fn.UpdateDingCheck()
    end
end

function Fn.ApplyIslandMorphVisual(morph, expanding)
    morph = Fn.Clamp(morph or 0, 0, 1)
    ui.islandMorph = morph
    local card = ui.card
    if not card then
        return
    end
    local pillW = Fn.IslandCollapsedWidth()
    local pillH = Fn.IslandPillHeight()
    local fullW = Fn.IslandFullWidth()
    local fullH = Fn.IslandFullExpandedHeight()
    local w = pillW + (fullW - pillW) * morph
    local h = pillH + (fullH - pillH) * morph
    card:SetWidth(w)
    card:SetHeight(h)
    ui.currentWidth = w
    ui.currentHeight = h
    ui.targetWidth = w
    ui.targetHeight = h
    if morph <= 0.02 then
        Fn.ApplyIslandPillChrome(true)
        Fn.ApplyIslandContentAlpha(0)
        if ui.stats then
            ui.stats:Hide()
        end
        Fn.SetStatsInteractive(false)
    else
        Fn.PinIslandExpandedContent()
        local alpha = Fn.IslandContentAlphaForMorph(morph, expanding and true or false)
        Fn.ApplyIslandContentAlpha(alpha)
        if ui.stats then
            if alpha > 0.02 then
                if not ui.stats:IsShown() then
                    ui.stats:Show()
                end
            end
            Fn.SetStatsInteractive(alpha > 0.65 and expanding)
        end
    end
    ui.dingCheckMode = nil
    if Fn.UpdateDingCheck then
        Fn.UpdateDingCheck()
    end
end

function Fn.ApplyIslandPillChrome(pill)
    if not ui.header then
        return
    end
    if pill then
        if ui.badge then
            ui.badge:Hide()
            ui.badge:SetAlpha(1)
        end
        if ui.leftLabel then
            ui.leftLabel:Hide()
            ui.leftLabel:SetAlpha(1)
        end
        if ui.rightPct then
            ui.rightPct:Hide()
            ui.rightPct:SetAlpha(1)
        end
        if ui.barColumn then
            ui.barColumn:ClearAllPoints()
            ui.barColumn:SetPoint("TOPLEFT", ui.header, "TOPLEFT", 0, 0)
            ui.barColumn:SetPoint("BOTTOMRIGHT", ui.header, "BOTTOMRIGHT", 0, 0)
        end
        if ui.grip then
            ui.grip:Hide()
        end
    else
        if ui.badge then
            ui.badge:Show()
        end
        if ui.leftLabel then
            ui.leftLabel:Show()
        end
        if ui.rightPct then
            ui.rightPct:Show()
        end
        Fn.ApplyBadgeChromeLayout()
        if ui.grip and FBT.db and (ui.moversUnlocked or not FBT.db.isLocked) then
            ui.grip:Show()
        end
    end
    ui.headerBarMode = nil
    -- Pill <-> full chrome changes anchors; re-seat the ding checkmark.
    ui.dingCheckMode = nil
    if Fn.UpdateDingCheck then
        Fn.UpdateDingCheck()
    end
end

local STANDING_FALLBACK = {
    [1] = "Hated",
    [2] = "Hostile",
    [3] = "Unfriendly",
    [4] = "Neutral",
    [5] = "Friendly",
    [6] = "Honored",
    [7] = "Revered",
    [8] = "Exalted",
}

local STANDING_CODES = {
    [1] = "HAT",
    [2] = "HOS",
    [3] = "UNF",
    [4] = "NEU",
    [5] = "FRD",
    [6] = "HON",
    [7] = "REV",
    [8] = "EXA",
}

local STANDING_COLOR_FALLBACK = {
    [1] = { 0.80, 0.13, 0.13 },
    [2] = { 1.00, 0.00, 0.00 },
    [3] = { 0.93, 0.40, 0.13 },
    [4] = { 1.00, 1.00, 0.00 },
    [5] = { 0.00, 0.60, 0.00 },
    [6] = { 0.00, 0.60, 0.00 },
    [7] = { 0.00, 0.60, 0.00 },
    [8] = { 0.00, 0.60, 0.80 },
}

function Fn.StandingName(reaction)
    local idx = Fn.PublicNumber(reaction, 4)
    local label = Fn.PublicString(_G["FACTION_STANDING_LABEL" .. tostring(idx)], nil)
    return label or STANDING_FALLBACK[idx] or "Unknown"
end

function Fn.StandingCode(info)
    if not info then
        return "REP"
    end
    if info.isParagon then
        return "PAR"
    end
    if info.isMajorFaction and info.renownLevel then
        return "R" .. tostring(info.renownLevel)
    end
    local idx = Fn.Clamp(Fn.PublicNumber(info.reaction, 4), 1, 8)
    return STANDING_CODES[idx] or "NEU"
end

function Fn.StandingColor(reaction)
    local idx = Fn.Clamp(Fn.PublicNumber(reaction, 4), 1, 8)
    local colors = _G.FACTION_BAR_COLORS
    if type(colors) == "table" and type(colors[idx]) == "table" then
        local c = colors[idx]
        local r = Fn.PublicNumber(c.r, nil)
        local g = Fn.PublicNumber(c.g, nil)
        local b = Fn.PublicNumber(c.b, nil)
        if r and g and b then
            return r, g, b
        end
    end
    local fb = STANDING_COLOR_FALLBACK[idx] or STANDING_COLOR_FALLBACK[4]
    return fb[1], fb[2], fb[3]
end

function Fn.ApplyFriendship(info)
    if not info or not info.factionID or info.factionID <= 0 then
        return info
    end
    local friend
    local gossip = C_GossipInfo
    if gossip and gossip.GetFriendshipReputation then
        local ok, result = pcall(gossip.GetFriendshipReputation, info.factionID)
        if ok and not (Fn.ValueHidden(result)) and type(result) == "table" then
            friend = result
        end
    end
    if not friend then
        local rep = C_Reputation
        if rep and rep.GetFriendshipReputation then
            local ok, result = pcall(rep.GetFriendshipReputation, info.factionID)
            if ok and not (Fn.ValueHidden(result)) and type(result) == "table" then
                friend = result
            end
        end
    end
    if not friend then
        return info
    end
    if Fn.PublicNumber(friend.friendshipFactionID, 0) == 0 then
        return info
    end
    info.isFriendship = true
    local friendReaction = Fn.PublicString(friend.reaction, nil)
    if friendReaction and friendReaction ~= "" then
        info.rankName = friendReaction
    end
    info.maxRep = Fn.PublicNumber(friend.maxRep, info.maxRep or 0)
    local standing = Fn.PublicNumber(friend.standing, info.currentStanding)
    local thresh = Fn.PublicNumber(friend.reactionThreshold, 0)
    local nextT = Fn.PublicNumber(friend.nextThreshold, 0)
    info.currentStanding = standing
    if nextT == 0 then
        info.currentReactionThreshold = thresh
        info.nextReactionThreshold = math.max(standing, thresh)
        info.isMaxRank = true
    else
        info.currentReactionThreshold = thresh
        info.nextReactionThreshold = nextT
        info.isMaxRank = false
    end
    return info
end

function Fn.ApplyMajorFaction(info)
    if not info or not info.factionID or info.factionID <= 0 then
        return info
    end
    if C_Reputation and C_Reputation.IsMajorFaction then
        local okMajor, isMajor = pcall(C_Reputation.IsMajorFaction, info.factionID)
        if okMajor and not (Fn.ValueHidden(isMajor)) and not isMajor then
            return info
        end
    end
    local MF = C_MajorFactions
    if not (MF and MF.GetMajorFactionData) then
        return info
    end
    local okData, data = pcall(MF.GetMajorFactionData, info.factionID)
    if not okData or (Fn.ValueHidden(data)) or type(data) ~= "table" then
        return info
    end
    info.isMajorFaction = true
    info.renownLevel = Fn.PublicNumber(data.renownLevel, 0)
    info.maxRenownLevel = Fn.PublicNumber(data.maxRenownLevel, 0)
    if MF.GetCurrentRenownLevel and info.renownLevel == 0 then
        local okLevel, lvl = pcall(MF.GetCurrentRenownLevel, info.factionID)
        if okLevel then
            info.renownLevel = Fn.PublicNumber(lvl, info.renownLevel)
        end
    end
    local earned = Fn.PublicNumber(data.renownReputationEarned, 0)
    local thresh = Fn.PublicNumber(data.renownLevelThreshold, 1)
    if thresh <= 0 then
        thresh = 1
    end
    info.currentStanding = earned
    -- Renown earned resets each level. Keep a monotonic value for session delta.
    info.absoluteStanding = (info.renownLevel * thresh) + earned
    info.currentReactionThreshold = 0
    info.nextReactionThreshold = thresh
    info.rankName = "Renown " .. tostring(info.renownLevel)
    if MF.HasMaximumRenown then
        local okMax, maxed = pcall(MF.HasMaximumRenown, info.factionID)
        if okMax and not (Fn.ValueHidden(maxed)) then
            info.isMaxRank = maxed and true or false
        else
            info.isMaxRank = info.maxRenownLevel > 0 and info.renownLevel >= info.maxRenownLevel
        end
    else
        info.isMaxRank = info.maxRenownLevel > 0 and info.renownLevel >= info.maxRenownLevel
    end
    return info
end

function Fn.ApplyParagon(info)
    if not info or not info.factionID or info.factionID <= 0 then
        return info
    end
    local R = C_Reputation
    if not (R and R.IsFactionParagon and R.GetFactionParagonInfo) then
        return info
    end
    local okParagon, isParagon = pcall(R.IsFactionParagon, info.factionID)
    if not okParagon or (Fn.ValueHidden(isParagon)) or not isParagon then
        return info
    end
    local okInfo, currentValue, threshold = pcall(R.GetFactionParagonInfo, info.factionID)
    if not okInfo then
        return info
    end
    if Fn.ValueHidden(currentValue) or Fn.ValueHidden(threshold) then
        return info
    end
    if type(currentValue) ~= "number" or type(threshold) ~= "number" or threshold <= 0 then
        return info
    end
    info.isParagon = true
    info.rankName = "Paragon"
    info.absoluteStanding = currentValue
    info.currentStanding = currentValue % threshold
    info.currentReactionThreshold = 0
    info.nextReactionThreshold = threshold
    -- Paragon is post-Exalted: treat as max standing so AUTO can pick another faction.
    info.isMaxRank = true
    return info
end

function Fn.RepTrackMode(info)
    if not info then
        return nil
    end
    if info.isParagon then
        return "paragon"
    end
    if info.isMajorFaction then
        return "major"
    end
    if info.isFriendship then
        return "friend"
    end
    return "standard"
end

function Fn.RepTrackValue(info)
    if not info then
        return 0
    end
    return info.absoluteStanding or info.currentStanding or 0
end

function Fn.PopulateWatchedTable(name, factionID, reaction, standing, minThreshold, maxThreshold)
    local t = watchedInfoTable
    t.name = name
    t.factionID = factionID
    t.reaction = reaction
    t.currentStanding = standing
    t.currentReactionThreshold = minThreshold
    t.nextReactionThreshold = maxThreshold
    t.rankName = Fn.StandingName(reaction)
    t.isFriendship = false
    t.isMajorFaction = false
    t.isParagon = false
    t.isMaxRank = false
    t.maxRep = nil
    t.renownLevel = nil
    t.maxRenownLevel = nil
    t.absoluteStanding = nil
    return t
end

function FBT:GetWatchedFaction(force)
    local now = GetTime()
    if not force and S.watchedCacheValid and (now - S.watchedCacheTime) < 3.0 then
        return S.watchedCache
    end
    local info
    local R = C_Reputation
    if R and R.GetWatchedFactionData then
        local ok, data = pcall(R.GetWatchedFactionData)
        if ok and not (Fn.ValueHidden(data)) and type(data) == "table" then
            local name = Fn.PublicString(data.name, nil)
            local factionID = Fn.PublicNumber(data.factionID, 0)
            local maxT = Fn.PublicNumber(data.nextReactionThreshold, 0)
            if name and name ~= "" and (factionID > 0 or maxT > 0) then
                info = Fn.PopulateWatchedTable(
                    name,
                    factionID,
                    Fn.PublicNumber(data.reaction, 4),
                    Fn.PublicNumber(data.currentStanding, 0),
                    Fn.PublicNumber(data.currentReactionThreshold, 0),
                    maxT
                )
            end
        end
    end
    if not info and GetWatchedFactionInfo then
        local ok, name, reaction, minBar, maxBar, value, factionID = pcall(GetWatchedFactionInfo)
        if ok then
            name = Fn.PublicString(name, nil)
            if name and name ~= "" then
                info = Fn.PopulateWatchedTable(
                    name,
                    Fn.PublicNumber(factionID, 0),
                    Fn.PublicNumber(reaction, 4),
                    Fn.PublicNumber(value, 0),
                    Fn.PublicNumber(minBar, 0),
                    Fn.PublicNumber(maxBar, 0)
                )
            end
        end
    end
    if info then
        Fn.ApplyFriendship(info)
        Fn.ApplyMajorFaction(info)
        Fn.ApplyParagon(info)
        if info.nextReactionThreshold <= info.currentReactionThreshold then
            info.nextReactionThreshold = info.currentReactionThreshold + 1
            info.isMaxRank = true
        elseif not info.isParagon and not info.isFriendship and not info.isMajorFaction and (info.reaction or 4) >= 8 and info.currentStanding >= info.nextReactionThreshold then
            info.isMaxRank = true
        end
    end
    S.watchedCache = info
    S.watchedCacheValid = true
    S.watchedCacheTime = now
    return info
end

local factionScanPool = {}

function Fn.GetFactionCount()
    if C_Reputation and C_Reputation.GetNumFactions then
        local ok, count = pcall(C_Reputation.GetNumFactions)
        if ok and type(count) == "number" and not Fn.ValueHidden(count) then
            return count
        end
    end
    if GetNumFactions then
        local ok, count = pcall(GetNumFactions)
        if ok and type(count) == "number" and not Fn.ValueHidden(count) then
            return count
        end
    end
    return 0
end

function Fn.IsFactionRowInactive(index)
    if C_Reputation and C_Reputation.IsFactionInactive then
        local ok, inactive = pcall(C_Reputation.IsFactionInactive, index)
        if ok and not Fn.ValueHidden(inactive) and inactive then
            return true
        end
    elseif IsFactionInactive then
        local ok, inactive = pcall(IsFactionInactive, index)
        if ok and not Fn.ValueHidden(inactive) and inactive then
            return true
        end
    end
    return false
end

function Fn.SetWatchedFactionSafe(index, factionID)
    if factionID and factionID > 0 and C_Reputation and C_Reputation.SetWatchedFactionByID then
        if pcall(C_Reputation.SetWatchedFactionByID, factionID) then
            return true
        end
    end
    if SetWatchedFactionIndex and index then
        if pcall(SetWatchedFactionIndex, index) then
            return true
        end
    end
    return false
end

function Fn.ScanActiveFactions()
    S.factionScanCount = 0
    local count = Fn.GetFactionCount()
    local useModern = C_Reputation and C_Reputation.GetFactionDataByIndex
    for i = 1, count do
        local name, factionID, reaction, standing, minT, maxT, isHeader, hasRep, isWatched
        if useModern then
            local okRow, data = pcall(C_Reputation.GetFactionDataByIndex, i)
            if not okRow then
                data = nil
            end
            if type(data) == "table" and not Fn.ValueHidden(data) then
                name = Fn.PublicString(data.name, nil)
                factionID = Fn.PublicNumber(data.factionID, 0)
                reaction = Fn.PublicNumber(data.reaction, 4)
                standing = Fn.PublicNumber(data.currentStanding, 0)
                minT = Fn.PublicNumber(data.currentReactionThreshold, 0)
                maxT = Fn.PublicNumber(data.nextReactionThreshold, 0)
                isHeader = (not Fn.ValueHidden(data.isHeader)) and data.isHeader and true or false
                hasRep = (not Fn.ValueHidden(data.isHeaderWithRep)) and data.isHeaderWithRep and true or false
                isWatched = (not Fn.ValueHidden(data.isWatched)) and data.isWatched and true or false
            end
        elseif GetFactionInfo then
            local n, _, standingID, barMin, barMax, barValue, _, _, hdr, _, hRep, watched, _, fID = GetFactionInfo(i)
            name = Fn.PublicString(n, nil)
            factionID = Fn.PublicNumber(fID, 0)
            reaction = Fn.PublicNumber(standingID, 4)
            standing = Fn.PublicNumber(barValue, 0)
            minT = Fn.PublicNumber(barMin, 0)
            maxT = Fn.PublicNumber(barMax, 0)
            isHeader = (not Fn.ValueHidden(hdr)) and hdr and true or false
            hasRep = (not Fn.ValueHidden(hRep)) and hRep and true or false
            isWatched = (not Fn.ValueHidden(watched)) and watched and true or false
        end
        if name and name ~= "" and (not isHeader or hasRep) and not Fn.IsFactionRowInactive(i) then
            S.factionScanCount = S.factionScanCount + 1
            local entry = factionScanPool[S.factionScanCount]
            if not entry then
                entry = {}
                factionScanPool[S.factionScanCount] = entry
            end
            entry.index = i
            entry.name = name
            entry.factionID = factionID
            entry.reaction = reaction
            entry.currentStanding = standing
            entry.currentReactionThreshold = minT
            entry.nextReactionThreshold = maxT
            entry.isWatched = isWatched
            entry.isExalted = reaction >= 8
        end
    end
    for i = S.factionScanCount + 1, #factionScanPool do
        factionScanPool[i] = nil
    end
    return factionScanPool, S.factionScanCount
end

function Fn.FindBestNonExaltedFaction()
    local list, count = Fn.ScanActiveFactions()
    local bestNonExalted
    local bestAny
    for i = 1, count do
        local entry = list[i]
        if not bestAny or entry.reaction > bestAny.reaction or (entry.reaction == bestAny.reaction and entry.currentStanding > bestAny.currentStanding) then
            bestAny = entry
        end
        if not entry.isExalted then
            if not bestNonExalted or entry.reaction > bestNonExalted.reaction or (entry.reaction == bestNonExalted.reaction and entry.currentStanding > bestNonExalted.currentStanding) then
                bestNonExalted = entry
            end
        end
    end
    return bestNonExalted or bestAny
end

function FBT:EnsureMaxLevelReputation(forceScan)
    if not self.db then
        return nil
    end
    local atMax = Fn.IsPlayerMaxLevel()
    if not atMax and (self.db.showXPBar or not self.db.showRepBar) then
        return self:GetWatchedFaction(forceScan)
    end
    local watched = self:GetWatchedFaction(forceScan)
    local autoMode = self.db.repPickerMode ~= "MANUAL"
    local watchedExalted = watched and ((watched.reaction or 0) >= 8 or watched.isParagon)
    local needAutoPick = (watched == nil) or (autoMode and (watched.isMaxRank or watchedExalted))
    if not needAutoPick then
        return watched
    end
    local best = Fn.FindBestNonExaltedFaction()
    if not best then
        return watched
    end
    if watched and watched.factionID == best.factionID and watched.name == best.name then
        return watched
    end
    local setOk = Fn.SetWatchedFactionSafe(best.index, best.factionID)
    S.watchedCache = nil
    S.watchedCacheValid = false
    local updated = self:GetWatchedFaction(true)
    -- Only trust the watched API when the write succeeded AND the watched
    -- faction is the one we just picked (combat/API rejects leave the old Exalted watched).
    if setOk and updated and updated.factionID == best.factionID then
        return updated
    end
    -- Fallback if SetWatchedFaction was blocked or delayed: display scanned faction directly.
    local info = Fn.PopulateWatchedTable(
        best.name,
        best.factionID,
        best.reaction,
        best.currentStanding,
        best.currentReactionThreshold,
        best.nextReactionThreshold
    )
    Fn.ApplyFriendship(info)
    Fn.ApplyMajorFaction(info)
    Fn.ApplyParagon(info)
    if info.nextReactionThreshold <= info.currentReactionThreshold then
        info.nextReactionThreshold = info.currentReactionThreshold + 1
        info.isMaxRank = true
    elseif not info.isParagon and not info.isFriendship and not info.isMajorFaction
        and (info.reaction or 4) >= 8 and info.currentStanding >= info.nextReactionThreshold then
        info.isMaxRank = true
    end
    S.watchedCache = info
    S.watchedCacheValid = true
    S.watchedCacheTime = GetTime()
    return info
end

function Fn.RemainingToNextRank(info)
    if not info or info.isMaxRank then
        return 0
    end
    return math.max(0, (info.nextReactionThreshold or 0) - (info.currentStanding or 0))
end

function Fn.RemainingToMax(info)
    if not info then
        return 0, "Max"
    end
    if info.isFriendship then
        if info.maxRep and info.maxRep > 0 then
            return math.max(0, info.maxRep - (info.currentStanding or 0)), "Best Friend"
        end
        return Fn.RemainingToNextRank(info), "Best Friend"
    end
    if info.isMajorFaction then
        local level = info.renownLevel or 0
        local maxLevel = info.maxRenownLevel or 0
        local thresh = info.nextReactionThreshold or 0
        local earned = info.currentStanding or 0
        if info.isMaxRank or (maxLevel > 0 and level >= maxLevel) then
            return 0, "Max Renown"
        end
        local remain = math.max(0, thresh - earned)
        if maxLevel > level then
            remain = remain + math.max(0, maxLevel - level - 1) * thresh
        end
        return remain, "Max Renown"
    end
    if info.isParagon then
        return Fn.RemainingToNextRank(info), "Paragon"
    end
    if (info.reaction or 4) >= 8 then
        return 0, "Exalted"
    end
    return Fn.RemainingToNextRank(info) + (EXALTED_REMAINING_FROM_STANDING[(info.reaction or 4) + 1] or 0), "Exalted"
end

function Fn.RatePerHour(gained, elapsed)
    gained = Fn.PublicNumber(gained, 0)
    elapsed = Fn.PublicNumber(elapsed, 0)
    if gained ~= gained or elapsed ~= elapsed or elapsed <= 0 or gained == 0 then
        return 0
    end
    local dt = elapsed < 1 and 1 or elapsed
    local rate = (gained / dt) * 3600
    if rate ~= rate or rate == math.huge or rate == -math.huge then
        return 0
    end
    return rate
end

function Fn.TimeFromRate(remaining, perHour)
    remaining = Fn.PublicNumber(remaining, 0)
    perHour = Fn.PublicNumber(perHour, 0)
    if remaining ~= remaining or perHour ~= perHour or perHour <= 0 or remaining <= 0 then
        return nil
    end
    local secs = (remaining / perHour) * 3600
    if secs ~= secs or secs == math.huge or secs < 0 then
        return nil
    end
    return secs
end

function Fn.EnsureCareerTable()
    if type(XiusXPRepTrackerCharDB) ~= "table" then
        XiusXPRepTrackerCharDB = {}
    end
    if type(XiusXPRepTrackerCharDB.careerLevelStats) ~= "table" then
        XiusXPRepTrackerCharDB.careerLevelStats = {}
    end
    FBT.charDB = XiusXPRepTrackerCharDB
    FBT.careerLevelStats = XiusXPRepTrackerCharDB.careerLevelStats
    return XiusXPRepTrackerCharDB.careerLevelStats
end

function Fn.MarkCareerActivity()
    if session.active and not S.ticker and Fn.SettleHUDTime then Fn.SettleHUDTime() end
    S.careerLastActivityAt = GetTime()
end

function Fn.IsPlayerAFKOrIdle(now)
    if UnitIsAFK then
        local ok, afk = pcall(UnitIsAFK, "player")
        if ok and canaccessvalue(afk) then
            if afk then
                return true
            end
        end
    end
    if GetUnitSpeed then
        local ok, speed = pcall(GetUnitSpeed, "player")
        if ok and canaccessvalue(speed) then
            if type(speed) == "number" and speed > 0 then
                S.careerLastActivityAt = now
                return false
            end
        end
    end
    if IsPlayerMoving then
        local ok, moving = pcall(IsPlayerMoving)
        if ok and canaccessvalue(moving) and moving then
            S.careerLastActivityAt = now
            return false
        end
    end
    if S.careerLastActivityAt <= 0 then
        S.careerLastActivityAt = now
        return false
    end
    return (now - S.careerLastActivityAt) > C.CAREER_IDLE_THRESHOLD
end

function Fn.RecordCareerXP(level, xpAmount, xpRequired)
    if not level or level <= 0 or not xpAmount or xpAmount <= 0 then
        return
    end
    local stats = Fn.EnsureCareerTable()
    local entry = stats[level]
    if type(entry) ~= "table" then
        entry = { activeTime = 0, xpGained = 0, xpRequired = xpRequired or 1 }
        stats[level] = entry
    end
    entry.xpGained = (entry.xpGained or 0) + xpAmount
    if xpRequired and xpRequired > 0 then
        entry.xpRequired = xpRequired
    end
    S.careerPaceDirty = true
    Fn.MarkAccountXPActivity()
end

function Fn.TickCareerActiveTime()
    if not session.active or (FBT.db and FBT.db.enabled == false) or Fn.IsPlayerMaxLevel() then
        S.careerLastTickAt = GetTime()
        return
    end
    local now = GetTime()
    if S.careerLastTickAt <= 0 then
        S.careerLastTickAt = now
        if S.careerLastActivityAt <= 0 then
            S.careerLastActivityAt = now
        end
        return
    end
    local dt = now - S.careerLastTickAt
    S.careerLastTickAt = now
    if dt <= 0 then
        return
    end
    if Fn.IsPlayerAFKOrIdle(now) then
        if dt <= 5 then return end
        dt = math.min(dt, S.careerLastActivityAt + C.CAREER_IDLE_THRESHOLD - (now - dt))
        if dt <= 0 then return end
    end
    local level = Fn.PublicNumber(UnitLevel("player"), session.lastLevel or 1)
    if level <= 0 then
        return
    end
    local maxXP = Fn.PublicNumber(UnitXPMax("player"), session.lastXPMax or 1)
    if maxXP <= 0 then
        maxXP = 1
    end
    local stats = Fn.EnsureCareerTable()
    local entry = stats[level]
    if type(entry) ~= "table" then
        entry = { activeTime = 0, xpGained = 0, xpRequired = maxXP }
        stats[level] = entry
    end
    entry.activeTime = (entry.activeTime or 0) + dt
    entry.xpRequired = maxXP
    S.careerPaceDirty = true
end

function Fn.ComputeCareerPace()
    if not S.careerPaceDirty then
        return S.cachedCareerRate, S.cachedCareerLevels
    end
    local stats = Fn.EnsureCareerTable()
    local weightedRateSum = 0
    local weightSum = 0
    local levelsCount = 0
    for _, entry in pairs(stats) do
        if type(entry) == "table" and (entry.activeTime or 0) > 0 and (entry.xpGained or 0) > 0 and (entry.xpRequired or 0) > 0 then
            local levelRatePerHour = (entry.xpGained / entry.activeTime) * 3600
            local weight = entry.xpRequired
            weightedRateSum = weightedRateSum + (levelRatePerHour * weight)
            weightSum = weightSum + weight
            levelsCount = levelsCount + 1
        end
    end
    S.cachedCareerLevels = levelsCount
    S.cachedCareerRate = weightSum > 0 and (weightedRateSum / weightSum) or 0
    S.careerPaceDirty = false
    return S.cachedCareerRate, S.cachedCareerLevels
end

function Fn.EnsureFallbackXPCurve()
    if type(C.FALLBACK_LEVEL_XP) == "table" and C.FALLBACK_XP_SUM then
        return
    end
    -- Classic-inspired relative XP required to finish levels 1–59 (not absolute retail values).
    local t = {}
    local sum = 0
    for lvl = 1, (C.MAX_LEVEL_SPLITS or 59) do
        local xp
        if lvl < 10 then
            xp = 400 + (lvl - 1) * 700
        elseif lvl < 20 then
            xp = 7600 + (lvl - 10) * 1600
        elseif lvl < 30 then
            xp = 25000 + (lvl - 20) * 2800
        elseif lvl < 40 then
            xp = 55000 + (lvl - 30) * 4200
        elseif lvl < 50 then
            xp = 100000 + (lvl - 40) * 6000
        else
            xp = 170000 + (lvl - 50) * 9000
        end
        t[lvl] = xp
        sum = sum + xp
    end
    C.FALLBACK_LEVEL_XP = t
    C.FALLBACK_XP_SUM = sum
end

function Fn.EnsureAccountLeveling()
    if type(XiusXPRepTrackerDB) ~= "table" then
        XiusXPRepTrackerDB = {}
    end
    local root = XiusXPRepTrackerDB
    if type(root.accountLeveling) ~= "table" then
        root.accountLeveling = {
            characters = {},
            levelAverages = {},
            levelMedians = {},
        }
    end
    local acct = root.accountLeveling
    if type(acct.characters) ~= "table" then
        acct.characters = {}
    end
    if type(acct.levelAverages) ~= "table" then
        acct.levelAverages = {}
    end
    if type(acct.levelMedians) ~= "table" then
        acct.levelMedians = {}
    end
    FBT.accountLeveling = acct
    return acct
end

function Fn.GetPlayerIdentity()
    local first, second = nil, nil
    if UnitName then
        local ok, a, b = pcall(UnitName, "player")
        if ok and canaccessvalue(a) then
            if type(a) == "string" and a ~= "" then
                first = a
                if canaccessvalue(b) then
                    if type(b) == "string" and b ~= "" then
                        second = b
                    end
                end
            end
        end
    end
    if not first then
        return nil
    end
    local display = first
    if GetUnitName then
        local ok, full = pcall(GetUnitName, "player")
        if ok and canaccessvalue(full) and type(full) == "string" then
            if full ~= "" then
                display = full
            end
        end
    end
    local surname, realm
    -- Forever: UnitName second return is surname; GetUnitName is "First Surname".
    if second and display and (display == (first .. " " .. second) or display == (first .. "-" .. second)) then
        surname = second
        return first .. "-" .. second, display, first, surname, nil
    end
    realm = second
    if (not realm or realm == "") and GetNormalizedRealmName then
        local ok, r = pcall(GetNormalizedRealmName)
        if ok and not Fn.ValueHidden(r) and type(r) == "string" and r ~= "" then
            realm = r
        end
    end
    if (not realm or realm == "") and GetRealmName then
        local ok, r = pcall(GetRealmName)
        if ok and not Fn.ValueHidden(r) and type(r) == "string" and r ~= "" then
            realm = r
        end
    end
    realm = realm or "Unknown"
    return first .. "-" .. realm, display, first, nil, realm
end

function Fn.GetPlayerClassInfo()
    local classFile, className
    if UnitClass then
        local ok, localized, file = pcall(UnitClass, "player")
        if ok then
            if not Fn.ValueHidden(file) and type(file) == "string" then
                classFile = file
            end
            if not Fn.ValueHidden(localized) and type(localized) == "string" then
                className = localized
            end
        end
    end
    return classFile or "UNKNOWN", className or classFile or "Unknown"
end

function Fn.EnsureAccountCharacter()
    local acct = Fn.EnsureAccountLeveling()
    local legacy, display, first, surname, realm = Fn.GetPlayerIdentity()
    local core = _G.XiusCore
    local key = core and core.GetCharacterKey and core:GetCharacterKey(true)
    if not key then
        return nil, acct
    end
    local char = acct.characters[key]
    if type(char) ~= "table" and type(acct.characters[legacy]) == "table" then
        local function Copy(src)
            local dst = {}
            for k, v in pairs(src) do dst[k] = type(v) == "table" and Copy(v) or v end
            return dst
        end
        char = Copy(acct.characters[legacy])
        char.legacyKey = legacy
        acct.characters[key] = char
    end
    if type(char) ~= "table" then
        char = {
            key = key,
            firstName = first,
            surname = surname,
            realm = realm,
            displayName = display,
            levelSplits = {},
            levelXPMax = {},
            playedTotal = 0,
            playedLevel = 0,
            activeAccum = 0,
        }
        acct.characters[key] = char
    end
    char.key = key
    char.firstName = first or char.firstName
    char.surname = surname or char.surname
    char.realm = realm or char.realm
    char.displayName = display or char.displayName or key
    local classFile, className = Fn.GetPlayerClassInfo()
    char.class = classFile
    char.className = className
    if type(char.levelSplits) ~= "table" then
        char.levelSplits = {}
    end
    if type(char.levelXPMax) ~= "table" then
        char.levelXPMax = {}
    end
    if type(char.playedTotal) ~= "number" then
        char.playedTotal = 0
    end
    if type(char.playedLevel) ~= "number" then
        char.playedLevel = 0
    end
    char.level = Fn.PublicNumber(UnitLevel("player"), char.level or 1)
    return char, acct
end

-- Persist UnitXPMax for a completed/current level (lifetime XP sum). Never cleared by session reset.
function Fn.RecordLevelXPMax(level, xpMax)
    level = math.floor(tonumber(level) or 0)
    xpMax = math.floor(tonumber(xpMax) or 0)
    if level < 1 or level > (C.MAX_LEVEL_SPLITS or 59) + 1 or xpMax <= 0 then
        return
    end
    local char = Fn.EnsureAccountCharacter()
    if not char then
        return
    end
    if type(char.levelXPMax) ~= "table" then
        char.levelXPMax = {}
    end
    local prev = char.levelXPMax[level]
    if type(prev) ~= "number" or xpMax > prev then
        char.levelXPMax[level] = xpMax
    end
end

function Fn.XPMaxForCompletedLevel(level)
    level = math.floor(tonumber(level) or 0)
    if level < 1 then
        return 0
    end
    local char = Fn.EnsureAccountCharacter()
    if char and type(char.levelXPMax) == "table" then
        local stored = char.levelXPMax[level]
        if type(stored) == "number" and stored > 0 then
            return stored
        end
    end
    local stats = Fn.EnsureCareerTable()
    local entry = stats and stats[level]
    if type(entry) == "table" then
        local req = tonumber(entry.xpRequired)
        if req and req > 0 then
            return req
        end
    end
    Fn.EnsureFallbackXPCurve()
    return (C.FALLBACK_LEVEL_XP and C.FALLBACK_LEVEL_XP[level]) or 0
end

-- totalLifeXP = sum(UnitXPMax for levels 1..current-1) + current UnitXP.
function Fn.ComputeTotalLifeXP()
    local level = Fn.PublicNumber(UnitLevel("player"), session.lastLevel or 1)
    local currentXP = Fn.PublicNumber(UnitXP("player"), session.lastXP or 0)
    local maxXP = Fn.PublicNumber(UnitXPMax("player"), session.lastXPMax or 1)
    if maxXP > 0 then
        Fn.RecordLevelXPMax(level, maxXP)
    end
    local total = math.max(0, currentXP)
    local last = level - 1
    if last > (C.MAX_LEVEL_SPLITS or 59) then
        last = C.MAX_LEVEL_SPLITS or 59
    end
    for lvl = 1, last do
        total = total + Fn.XPMaxForCompletedLevel(lvl)
    end
    return total, level, currentXP, maxXP
end

-- Seed session /played from SavedVariables so TTL OVERALL works before TIME_PLAYED_MSG.
function Fn.SeedSessionPlayedFromSaved()
    local char = Fn.EnsureAccountCharacter()
    if not char then
        return
    end
    if session.playedStamp and type(session.playedTotal) == "number" and session.playedTotal > 0 then
        return
    end
    if type(char.playedTotal) == "number" and char.playedTotal > 0 then
        session.playedTotal = char.playedTotal
        session.playedLevel = (type(char.playedLevel) == "number" and char.playedLevel) or 0
        session.playedStamp = GetTime()
    end
end

function Fn.PersistPlayedToSaved()
    local char = Fn.EnsureAccountCharacter()
    if not char then
        return
    end
    local total = Fn.PlayedSinceSnapshot(session.playedTotal)
    local levelTime = Fn.PlayedSinceSnapshot(session.playedLevel)
    if type(total) == "number" and total > 0 then
        -- Never shrink a persisted lifetime /played on a transient nil/0 blip.
        if type(char.playedTotal) ~= "number" or total >= char.playedTotal then
            char.playedTotal = total
        end
    end
    if type(levelTime) == "number" then
        char.playedLevel = levelTime
    end
    char.updatedAt = time and time() or GetTime()
end

-- Lifetime /played seconds: live TIME_PLAYED_MSG snapshot + elapsed, else persisted SV.
function Fn.GetTotalTimePlayed(char)
    if session.playedStamp and type(session.playedTotal) == "number" then
        local live = Fn.PlayedSinceSnapshot(session.playedTotal)
        if type(live) == "number" and live > 0 then
            return live
        end
    end
    if char and type(char.playedTotal) == "number" and char.playedTotal > 0 then
        return char.playedTotal
    end
    return 0
end

function Fn.MedianOfList(values)
    local n = values and #values or 0
    if n <= 0 then
        return 0
    end
    table.sort(values)
    if (n % 2) == 1 then
        return values[math.floor(n / 2) + 1]
    end
    return (values[n / 2] + values[n / 2 + 1]) / 2
end

function Fn.RebuildAccountLevelAverages()
    local acct = Fn.EnsureAccountLeveling()
    local maxSplit = C.MAX_LEVEL_SPLITS or 59
    local averages = {}
    local medians = {}
    local sampleCounts, migrated = {}, {}
    for _, char in pairs(acct.characters) do
        if type(char) == "table" and char.legacyKey then migrated[char.legacyKey] = true end
    end
    for lvl = 1, maxSplit do
        local bucket = {}
        for key, char in pairs(acct.characters) do
            if not migrated[key] and type(char) == "table" and type(char.levelSplits) == "table" then
                local secs = char.levelSplits[lvl]
                if type(secs) == "number" and secs > 30 and secs < (48 * 3600) then
                    bucket[#bucket + 1] = secs
                end
            end
        end
        sampleCounts[lvl] = #bucket
        if #bucket > 0 then
            local sum = 0
            for i = 1, #bucket do
                sum = sum + bucket[i]
            end
            averages[lvl] = sum / #bucket
            medians[lvl] = Fn.MedianOfList(bucket)
        end
    end
    acct.levelAverages = averages
    acct.levelMedians = medians
    acct.levelSampleCounts = sampleCounts
    S.accountAvgDirty = false
    return averages, medians
end

function Fn.MarkAccountXPActivity()
    local now = GetTime()
    S.accountLastXPAt = now
    Fn.MarkCareerActivity()
    local char = Fn.EnsureAccountCharacter()
    if char then
        char.lastXPGainAt = now
    end
end

function Fn.IsAccountLevelIdle(now, char)
    now = now or GetTime()
    -- Prefer last XP gain; otherwise clock from level-enter so town-sitting without XP
    -- still stops after ACCOUNT_XP_IDLE (15 min) even if the player keeps fidgeting.
    local lastXP = (char and char.lastXPGainAt) or S.accountLastXPAt or 0
    if lastXP <= 0 then
        lastXP = (char and char.levelEnteredAt) or S.accountLevelEnteredAt or 0
    end
    if lastXP > 0 and (now - lastXP) > (C.ACCOUNT_XP_IDLE or 900) then
        return true
    end
    return Fn.IsPlayerAFKOrIdle(now)
end

function Fn.TickAccountLeveling()
    if not session.active or (FBT.db and FBT.db.enabled == false) or Fn.IsPlayerMaxLevel() then
        S.accountLastTickAt = GetTime()
        return
    end
    local now = GetTime()
    if (S.accountLastTickAt or 0) <= 0 then
        S.accountLastTickAt = now
        return
    end
    local dt = now - S.accountLastTickAt
    S.accountLastTickAt = now
    if dt <= 0 then
        return
    end
    local char = Fn.EnsureAccountCharacter()
    if not char then
        return
    end
    if not char.levelEnteredAt then
        char.levelEnteredAt = now
        S.accountLevelEnteredAt = now
    end
    if Fn.IsAccountLevelIdle(now, char) then
        if dt <= 5 then return end
        local lastXP = char.lastXPGainAt or S.accountLastXPAt or 0
        if lastXP <= 0 then lastXP = char.levelEnteredAt end
        local cutoff = math.min(S.careerLastActivityAt + C.CAREER_IDLE_THRESHOLD, lastXP + (C.ACCOUNT_XP_IDLE or 900))
        dt = math.min(dt, cutoff - (now - dt))
        if dt <= 0 then return end
    end
    local level = Fn.PublicNumber(UnitLevel("player"), char.level or 1)
    char.level = level
    char.activeLevel = level
    char.activeAccum = (char.activeAccum or 0) + dt
end

function Fn.AccountFinalizeLevelSplit(completedLevel)
    completedLevel = math.floor(tonumber(completedLevel) or 0)
    if completedLevel < 1 or completedLevel > (C.MAX_LEVEL_SPLITS or 59) then
        return
    end
    local char = Fn.EnsureAccountCharacter()
    if not char then
        return
    end
    local secs = char.activeAccum or 0
    -- Prefer AFK-filtered active time; fall back to /played-this-level snapshot.
    if secs < 30 then
        local playedLevel = Fn.PlayedSinceSnapshot(session.playedLevel)
        if type(playedLevel) == "number" and playedLevel > secs then
            secs = playedLevel
        end
    end
    if secs < 30 then
        secs = 30
    end
    if secs > (48 * 3600) then
        secs = 48 * 3600
    end
    local prev = char.levelSplits[completedLevel]
    -- Keep the better (non-outlier) sample if we already recorded this level on this alt.
    if type(prev) == "number" and prev > 30 then
        if math.abs(prev - secs) / math.max(prev, secs) < 0.35 then
            secs = (prev + secs) / 2
        elseif secs > prev * 3 then
            secs = prev
        end
    end
    char.levelSplits[completedLevel] = secs
    char.activeAccum = 0
    char.activeLevel = completedLevel + 1
    char.levelEnteredAt = GetTime()
    S.accountLevelEnteredAt = char.levelEnteredAt
    char.lastXPGainAt = nil
    S.accountAvgDirty = true
    Fn.RebuildAccountLevelAverages()
end

function Fn.AccountSyncPlayed(total, levelTime)
    local char = Fn.EnsureAccountCharacter()
    if not char then
        return
    end
    local t = Fn.PublicNumber(total, char.playedTotal or 0)
    local lt = Fn.PublicNumber(levelTime, char.playedLevel or 0)
    -- Authoritative /played from the server — always accept (may correct over-estimates).
    char.playedTotal = t
    char.playedLevel = lt
    char.level = Fn.PublicNumber(UnitLevel("player"), char.level or 1)
    char.updatedAt = time and time() or GetTime()
    session.playedTotal = t
    session.playedLevel = lt
    session.playedStamp = GetTime()
end

function Fn.AccountOnLogoutFlush()
    local char = Fn.EnsureAccountCharacter()
    if not char then
        return
    end
    char.level = Fn.PublicNumber(UnitLevel("player"), char.level or 1)
    local maxXP = Fn.PublicNumber(UnitXPMax("player"), session.lastXPMax or 0)
    if maxXP > 0 then
        Fn.RecordLevelXPMax(char.level, maxXP)
    end
    Fn.PersistPlayedToSaved()
    -- Keep in-progress activeAccum; do not commit partial level into splits.
    S.accountAvgDirty = true
end

function Fn.AccountSeedFromCareerStats()
    local char = Fn.EnsureAccountCharacter()
    if not char then
        return
    end
    if type(char.levelXPMax) ~= "table" then
        char.levelXPMax = {}
    end
    local stats = Fn.EnsureCareerTable()
    local seeded = false
    for lvl, entry in pairs(stats) do
        local level = tonumber(lvl)
        if level and level >= 1 and level <= (C.MAX_LEVEL_SPLITS or 59) and type(entry) == "table" then
            local required = tonumber(entry.xpRequired) or 0
            if required > 0 then
                local prev = char.levelXPMax[level]
                if type(prev) ~= "number" or required > prev then
                    char.levelXPMax[level] = required
                end
            end
            local active = entry.activeTime or 0
            if active >= 30 and not char.levelSplits[level] then
                -- Only seed completed-looking levels (enough XP toward required).
                local gained = entry.xpGained or 0
                if required > 0 and gained >= required * 0.85 then
                    char.levelSplits[level] = active
                    seeded = true
                end
            end
        end
    end
    if seeded then
        S.accountAvgDirty = true
        Fn.RebuildAccountLevelAverages()
    end
end

-- Lifetime TTL OVERALL: (xpLeft) / (totalLifeXP / totalTimePlayed).
-- Independent of session XP; survives Reset, /reload, and relog via SavedVariables.
function Fn.ComputeLifeOverallTTL(xpLeft)
    local maxLevel = Fn.GetPlayerMaxLevel()
    if maxLevel < 2 then
        maxLevel = 60
    end
    local totalLifeXP, currentLevel, currentXP, maxXP = Fn.ComputeTotalLifeXP()
    if maxXP <= 0 then
        maxXP = 1
    end
    xpLeft = math.max(0, tonumber(xpLeft) or (maxXP - currentXP))
    local char = Fn.EnsureAccountCharacter()
    local totalTimePlayed = Fn.GetTotalTimePlayed(char)

    if currentLevel >= maxLevel then
        return {
            remaining = nil,
            totalLifeXP = totalLifeXP,
            totalTimePlayed = totalTimePlayed,
            lifetimeXPRate = nil,
            lifetimeXPPerHour = nil,
            currentLevel = currentLevel,
            maxLevel = maxLevel,
            xpLeft = 0,
            atMax = true,
        }
    end

    local remaining = nil
    local rate = nil
    -- Zero-guard: never divide by zero played time; session XP 0 must not yield "0s".
    if totalTimePlayed > 0 and totalLifeXP > 0 then
        rate = totalLifeXP / totalTimePlayed
        if rate > 0 and xpLeft > 0 then
            remaining = xpLeft / rate
        elseif xpLeft <= 0 then
            remaining = 0
        end
    end
    if type(remaining) == "number" then
        if remaining < 0 or remaining ~= remaining or remaining == math.huge then
            remaining = nil
        end
    end

    return {
        remaining = remaining,
        totalLifeXP = totalLifeXP,
        totalTimePlayed = totalTimePlayed,
        lifetimeXPRate = rate,
        lifetimeXPPerHour = rate and (rate * 3600) or nil,
        currentLevel = currentLevel,
        maxLevel = maxLevel,
        xpLeft = xpLeft,
        atMax = false,
    }
end

-- Back-compat alias used by older call sites / account-history tooling.
function Fn.ComputeAccountOverallTTL(xpLeft, sessionXPPerHour, elapsed)
    return Fn.ComputeLifeOverallTTL(xpLeft)
end

function Fn.ComputeOverallTTL(xpLeft, sessionXPPerHour, elapsed)
    -- Lifetime rate only — skip ComputeCareerPace (was a full table walk every stats refresh).
    local info = Fn.ComputeLifeOverallTTL(xpLeft)
    local remaining = info.remaining
    if type(remaining) ~= "number" or remaining < 0 or remaining ~= remaining then
        remaining = nil
    end
    local blended = info.lifetimeXPPerHour or 0
    return remaining, 0, blended, 0, info
end

function Fn.BuildOverallTTLTooltip()
    local info = ui.overallTTLInfo
    if not info then
        return "TTL Overall", "No data."
    end
    local level = info.currentLevel or Fn.PublicNumber(UnitLevel("player"), 1)
    if info.atMax then
        return "TTL Overall", "Max level."
    end
    local lines = {}
    lines[#lines + 1] = "Est. Left: " .. (Fn.FormatCompactTTL(info.remaining) or "--")
    lines[#lines + 1] = "Lifetime XP: " .. (Fn.FormatCompact(info.totalLifeXP or 0) or "0")
    lines[#lines + 1] = "Played: " .. (Fn.FormatPlayedClock(info.totalTimePlayed) or "--")
    if info.lifetimeXPPerHour and info.lifetimeXPPerHour > 0 then
        lines[#lines + 1] = "Life XP/Hr: " .. (Fn.FormatCompact(info.lifetimeXPPerHour) or "--")
    else
        lines[#lines + 1] = "Life XP/Hr: --"
    end
    local char = Fn.EnsureAccountCharacter()
    local name = (char and char.displayName) or "This character"
    lines[#lines + 1] = ""
    lines[#lines + 1] = name
    lines[#lines + 1] = "Persists across Reset / reload / relog."
    return "TTL Overall (Lv" .. tostring(level) .. ")", table.concat(lines, "\n")
end

function FBT:OnCareerStatsReset()
    S.careerLastTickAt = GetTime()
    S.careerLastActivityAt = GetTime()
    S.careerPaceDirty = true
    S.cachedCareerRate = 0
    S.cachedCareerLevels = 0
    self:RefreshStats()
end

function FBT:ResetAccountLevelingHistory()
    local acct = Fn.EnsureAccountLeveling()
    acct.characters = {}
    acct.levelAverages = {}
    acct.levelMedians = {}
    acct.levelSampleCounts = {}
    S.accountAvgDirty = true
    S.accountLastTickAt = GetTime()
    S.accountLastXPAt = GetTime()
    ui.overallTTLInfo = nil
    Fn.EnsureAccountCharacter()
    self:RefreshStats()
    self:Print("Account leveling TTL history cleared.")
end

function FBT:PruneAccountLevelingHistory()
    local acct = Fn.EnsureAccountLeveling()
    local core = _G.XiusCore
    local myKey = core and core.GetCharacterKey and core:GetCharacterKey(true)
    local removed = 0
    for key, char in pairs(acct.characters) do
        if key ~= myKey then
            local splits = char.levelSplits
            local count = 0
            if type(splits) == "table" then
                for _ in pairs(splits) do
                    count = count + 1
                end
            end
            local level = Fn.PublicNumber(char.level, 1)
            if count == 0 and level <= 1 then
                acct.characters[key] = nil
                removed = removed + 1
            end
        end
    end
    S.accountAvgDirty = true
    Fn.RebuildAccountLevelAverages()
    self:RefreshStats()
    self:Print(string.format("Pruned %d empty character TTL entries.", removed))
end

function Fn.RecomputeSampleAverage(list)
    if not list or #list == 0 then
        return 0
    end
    local total = 0
    for i = 1, #list do
        total = total + list[i]
    end
    return total / #list
end

function Fn.AverageKillXP()
    return session.avgKillXP or 0
end

function Fn.AverageQuestXP()
    return session.avgQuestXP or 0
end

function Fn.AddKillXP(amount)
    if not amount or amount <= 0 then
        return
    end
    local list = session.killXP
    if not list then
        list = {}
        session.killXP = list
    end
    list[#list + 1] = amount
    if #list > C.KILL_SAMPLE_SIZE then
        table.remove(list, 1)
    end
    session.avgKillXP = Fn.RecomputeSampleAverage(list)
end

function Fn.AddQuestXP(amount)
    if not amount or amount <= 0 then
        return
    end
    local list = session.questXP
    if not list then
        list = {}
        session.questXP = list
    end
    list[#list + 1] = amount
    if #list > C.QUEST_SAMPLE_SIZE then
        table.remove(list, 1)
    end
    session.avgQuestXP = Fn.RecomputeSampleAverage(list)
end

function Fn.ParseCombatXP(msg)
    -- In WoW Forever and Modern WoW 12.x, combat XP lines from mob deaths embed the
    -- enemy's secret name, making the message a secret string. Quest XP has no mob name.
    if Fn.ValueHidden(msg) then
        return nil, true
    end
    if type(msg) ~= "string" or msg == "" then
        return nil, false
    end
    -- Skip quest/discovery XP lines ("You gain X experience.") so they never pollute KTL.
    if not string.find(msg, "dies", 1, true) and string.find(msg, "^You gain ") then
        return nil, false
    end
    local cleaned = string.find(msg, ",", 1, true) and msg:gsub(",", "") or msg
    -- Match the number preceding "experience" first so numbered mob names (e.g. "SI:7 Agent") are skipped.
    local n = cleaned:match("(%d+)%s+[Ee]xperience") or cleaned:match("(%d+)")
    return (n and tonumber(n) or nil), false
end

function Fn.SnapshotXP()
    session.lastXP = Fn.PublicNumber(UnitXP("player"), session.lastXP or 0)
    session.lastXPMax = Fn.PublicNumber(UnitXPMax("player"), session.lastXPMax or 1)
    session.lastLevel = Fn.PublicNumber(UnitLevel("player"), session.lastLevel or 1)
    if session.lastXPMax and session.lastXPMax > 0 and session.lastLevel then
        Fn.RecordLevelXPMax(session.lastLevel, session.lastXPMax)
    end
end

function Fn.CacheFactionBaseline(force)
    if force then
        if type(session.repBaselines) == "table" then
            for k in pairs(session.repBaselines) do
                session.repBaselines[k] = nil
            end
        else
            session.repBaselines = {}
        end
    elseif type(session.repBaselines) ~= "table" then
        session.repBaselines = {}
    end
    local info = FBT:GetWatchedFaction(true)
    -- A nil blip (loading, unwatch flicker) must not wipe the baseline.
    -- The next real read would otherwise treat current standing as the start
    -- and zero out session reputation.
    if not info then
        return
    end
    local mode = Fn.RepTrackMode(info)
    local key = tostring(info.factionID or info.name or 0) .. ":" .. tostring(mode)
    if force or session.factionID ~= info.factionID or session.repMode ~= mode then
        session.factionID = info.factionID
        session.repMode = mode
        local savedBase = (not force) and session.repBaselines[key] or nil
        if savedBase ~= nil then
            session.startingRep = savedBase
        else
            local curVal = Fn.RepTrackValue(info)
            session.startingRep = curVal
            session.repBaselines[key] = curVal
        end
    elseif session.repBaselines[key] == nil then
        session.repBaselines[key] = session.startingRep or Fn.RepTrackValue(info)
    end
end

function Fn.CurrentMoney()
    if not GetMoney then
        return nil
    end
    local ok, money = pcall(GetMoney)
    if not ok or (Fn.ValueHidden(money)) or type(money) ~= "number" then
        return nil
    end
    return money
end

function Fn.EnsureMoneyBaseline()
    if session.moneyReady then
        return
    end
    local money = Fn.CurrentMoney()
    if money == nil then
        return
    end
    session.startMoney = money
    session.moneyReady = true
end

function Fn.SessionElapsed()
    if not session.startTime then
        return 0
    end
    return math.max(0, GetTime() - session.startTime)
end

function Fn.InstanceElapsed()
    if not session.instanceStartTime then
        return 0
    end
    local start = session.instanceStartTime
    if Fn.ValueHidden(start) or type(start) ~= "number" then
        return 0
    end
    return math.max(0, GetTime() - start)
end

-- A creature GUID carries a zone UID in field five. Never use a player GUID
-- or a creature from another map as evidence that the current run changed.
function Fn.InstanceZoneUID(mapID)
    if not UnitGUID then return end
    local ok, raw = pcall(UnitGUID, "target")
    if not ok then return end
    local guid = Fn.PublicString(raw)
    if not guid then return end
    local map, uid = string.match(guid, "^Creature%-%d+%-%d+%-(%d+)%-(%d+)%-%d+%-")
    if tonumber(map) == mapID and uid and uid ~= "0" then
        return uid
    end
end

function Fn.PublishInstanceVisit(visit)
    local farm = FBT.Farm
    if farm and farm.initialized and farm.listening then
        farm:OnZoneUpdated(visit)
    end
    local tracker = FBT.InstanceTracker
    if tracker and tracker.state.enabled then
        tracker.ApplyVisit(visit)
    end
end

-- The Farm lockout history also needs successful resets when /xit is off.
function Fn.SyncInstanceListeners()
    if not S.trackFrame then return end
    local tracker = FBT.InstanceTracker
    if not FBT.db or FBT.db.enabled ~= false or (tracker and tracker.state.enabled) then
        Fn.SafeRegisterEvent(S.trackFrame, "CHAT_MSG_SYSTEM")
        Fn.SafeRegisterEvent(S.trackFrame, "ZONE_CHANGED_NEW_AREA")
        Fn.SafeRegisterEvent(S.trackFrame, "UPDATE_INSTANCE_INFO")
    else
        S.trackFrame:UnregisterEvent("CHAT_MSG_SYSTEM")
        S.trackFrame:UnregisterEvent("ZONE_CHANGED_NEW_AREA")
        S.trackFrame:UnregisterEvent("UPDATE_INSTANCE_INFO")
        S.trackFrame:UnregisterEvent("PLAYER_TARGET_CHANGED")
        session.targetListening = nil
        if session.outdoorTimer then
            session.outdoorTimer:Cancel()
            session.outdoorTimer = nil
        end
    end
end

function Fn.InstanceSystemMessage(raw)
    local msg = Fn.PublicString(raw)
    if not msg then return end
    local template = _G.INSTANCE_RESET_SUCCESS
    local name
    if template then
        local prefix, suffix = string.match(template, "^(.-)%%s(.*)$")
        if prefix and msg:sub(1, #prefix) == prefix and msg:sub(#msg - #suffix + 1) == suffix then
            name = msg:sub(#prefix + 1, #msg - #suffix)
        end
    end
    local char = XiusXPRepTrackerCharDB
    if name and char then
        local current, previous = char.instanceVisit, char.lastInstanceVisit
        if current and current.name == name then current.reset = true end
        if previous and previous.name == name then previous.reset = true end
    end
    local tracker = FBT.InstanceTracker
    if tracker and tracker.state.enabled then tracker.AnnounceReset(msg, name) end
end

function Fn.SyncInstanceRunTimer(confirm)
    if FBT.db and FBT.db.enabled == false and not (FBT.InstanceTracker and FBT.InstanceTracker.state.enabled) then
        return
    end
    local char = XiusXPRepTrackerCharDB
    if type(char) ~= "table" or not IsInInstance then return end
    local ok, inside, kind = pcall(IsInInstance)
    if not ok or Fn.ValueHidden(inside) or Fn.ValueHidden(kind)
        or type(inside) ~= "boolean" or type(kind) ~= "string" then
        return
    end
    local visit = char.instanceVisit
    if not inside then
        if kind ~= "none" then return end
        if (visit or session.inInstance or session.instanceStartTime) and C_Timer and C_Timer.NewTimer then
            if FBT.InstanceTracker and FBT.InstanceTracker.state.enabled then FBT.InstanceTracker.SuspendEvents() end
            if not confirm then
                if not session.outdoorTimer then
                    local timer
                    timer = C_Timer.NewTimer(1.25, function()
                        if session.outdoorTimer ~= timer then return end
                        Fn.SyncInstanceRunTimer(timer)
                        if session.outdoorTimer == timer then session.outdoorTimer = nil end
                        FBT:RequestRefresh(true)
                    end)
                    session.outdoorTimer = timer
                end
                return
            end
            if session.outdoorTimer ~= confirm then return end
        end
        if visit then
            visit.leftAt = time()
            char.lastInstanceVisit = visit
            char.instanceVisit = nil
        end
        session.inInstance = false
        session.lastInstanceID = nil
        session.instanceStartTime = nil
        if S.trackFrame then S.trackFrame:UnregisterEvent("PLAYER_TARGET_CHANGED") end
        session.targetListening = nil
        Fn.PublishInstanceVisit(nil)
        return
    end
    if session.outdoorTimer then
        session.outdoorTimer:Cancel()
        session.outdoorTimer = nil
    end
    if kind == "none" or not GetInstanceInfo then return end
    local valid, name, infoType, diff, _, _, _, _, map = pcall(GetInstanceInfo)
    if not valid or Fn.ValueHidden(name) or Fn.ValueHidden(infoType) or Fn.ValueHidden(diff)
        or Fn.ValueHidden(map) or kind ~= infoType or type(name) ~= "string" or name == ""
        or type(diff) ~= "number" or type(map) ~= "number" or map <= 0 then
        return
    end
    local base = kind .. ":" .. map .. ":" .. diff
    local uid = Fn.InstanceZoneUID(map)
    local now = time()
    if not visit or visit.reset or visit.base ~= base or (uid and visit.uid and uid ~= visit.uid) then
        local previous = char.lastInstanceVisit
        char.instanceSequence = (char.instanceSequence or 0) + 1
        local key = base .. ":" .. char.instanceSequence
        local lockout = key
        -- A quick return without a reset is another entry into the same lockout.
        if not visit and previous and previous.base == base and not previous.reset
            and now - previous.leftAt < 1800 and (not uid or not previous.uid or uid == previous.uid) then
            lockout = previous.lockout
            uid = uid or previous.uid
        end
        visit = { key = key, base = base, uid = uid, map = map, kind = kind,
            name = name, enteredAt = now, lockout = lockout }
        char.instanceVisit = visit
    elseif uid then
        visit.uid = uid
    end
    local restart = not FBT.db or FBT.db.resetInstanceTimerOnEnter ~= false
    if not session.instanceStartTime or (restart and session.lastInstanceID ~= visit.key) then
        session.instanceStartTime = GetTime() - math.max(0, now - visit.enteredAt)
    end
    session.lastInstanceID = visit.key
    session.inInstance = true
    if S.trackFrame and not session.targetListening then
        Fn.SafeRegisterEvent(S.trackFrame, "PLAYER_TARGET_CHANGED")
        session.targetListening = true
    end
    Fn.PublishInstanceVisit(visit)
end

function Fn.SuppressPlayedOnChatFrame(cf)
    if not cf or suppressedChatFrames[cf] or not cf.IsEventRegistered or not cf.UnregisterEvent then
        return
    end
    local ok, registered = pcall(cf.IsEventRegistered, cf, "TIME_PLAYED_MSG")
    if ok and not (Fn.ValueHidden(registered)) and registered then
        suppressedChatFrames[cf] = true
        pcall(cf.UnregisterEvent, cf, "TIME_PLAYED_MSG")
    end
end

Fn.RestorePlayedChatFrames = function()
    for cf in pairs(suppressedChatFrames) do
        suppressedChatFrames[cf] = nil
        if cf and cf.RegisterEvent then
            pcall(cf.RegisterEvent, cf, "TIME_PLAYED_MSG")
        end
    end
end

Fn.RequestPlayedTime = function(force)
    if not RequestTimePlayed then
        return
    end
    -- Only login and level-up should hit the server. Anything else ticks locally.
    if not force then
        return
    end
    local now = GetTime()
    if (now - S.playedLastRequest) < 2.0 then
        return
    end
    S.playedLastRequest = now
    -- Temporarily unregister TIME_PLAYED_MSG on chat frames rather than hooking
    -- ChatFrame_DisplayTimePlayed or modifying ChatFrameUtil (which taints SecureCmdUseItem).
    local maxWindows = Fn.PublicNumber(NUM_CHAT_WINDOWS, 10)
    for i = 1, maxWindows do
        Fn.SuppressPlayedOnChatFrame(_G["ChatFrame" .. i])
    end
    Fn.SuppressPlayedOnChatFrame(DEFAULT_CHAT_FRAME)
    if C_Timer and C_Timer.After then
        C_Timer.After(3.0, Fn.RestorePlayedChatFrames)
    end
    pcall(RequestTimePlayed)
end

function Fn.PlayedSinceSnapshot(base)
    if base == nil or not session.playedStamp then
        return nil
    end
    return base + math.max(0, GetTime() - session.playedStamp)
end

function Fn.ShouldShowXP(db)
    if not db.showXPBar then
        return false
    end
    if not Fn.IsPlayerMaxLevel() then
        return true
    end
    return not db.showRepBar
end

function Fn.FrameIsMouseOver(frame)
    if not frame then
        return false
    end
    if frame.IsVisible then
        local okVis, vis = pcall(frame.IsVisible, frame)
        if not okVis or (Fn.ValueHidden(vis)) or not vis then
            return false
        end
    end
    if frame.IsMouseOver then
        local okOver, over = pcall(frame.IsMouseOver, frame)
        if okOver and not (Fn.ValueHidden(over)) then
            return over and true or false
        end
    end
    local left, right, bottom, top = frame:GetLeft(), frame:GetRight(), frame:GetBottom(), frame:GetTop()
    if Fn.ValueHidden(left) or Fn.ValueHidden(right) or Fn.ValueHidden(bottom) or Fn.ValueHidden(top) or not left then
        return false
    end
    local scale = frame:GetEffectiveScale() or 1
    local x, y = GetCursorPosition()
    if Fn.ValueHidden(x) or Fn.ValueHidden(y) or Fn.ValueHidden(scale) or scale == 0 then
        return false
    end
    x, y = x / scale, y / scale
    return x >= left and x <= right and y >= bottom and y <= top
end

-- Make default XP/rep bars invisible and click-through using pure C++ region methods
-- (SetAlpha(0) and EnableMouse(false)). Never call frame:Hide() or frame:SetShown() on
-- StatusTrackingBarManager or EditMode containers, as their <OnHide> scripts invoke
-- UIParentBottomManagedFrameMixin:OnHide -> EditModeManagerFrame layout updates on our stack.
local blizzBarList = {}
local blizzBarSeen = {}
local suppressedFrames = {}

function Fn.RememberChildren(list, seen, selection, ok, ...)
    if not ok then
        return
    end
    local n = select("#", ...)
    for i = 1, n do
        local child = select(i, ...)
        if child and child ~= selection and not seen[child] then
            seen[child] = true
            list[#list + 1] = child
        end
    end
end

function Fn.RememberBar(list, seen, frame)
    if not frame or seen[frame] then
        return
    end
    seen[frame] = true
    list[#list + 1] = frame
    if type(frame.bars) == "table" then
        for _, bar in pairs(frame.bars) do
            if bar and not seen[bar] then
                seen[bar] = true
                list[#list + 1] = bar
            end
        end
    end
    if frame.GetChildren then
        Fn.RememberChildren(list, seen, frame.Selection, pcall(frame.GetChildren, frame))
    end
end

function Fn.GetBlizzardBars()
    local now = GetTime()
    if S.blizzBarCacheAt > 0 and (now - S.blizzBarCacheAt) < 30 then
        return blizzBarList
    end
    for i = #blizzBarList, 1, -1 do
        blizzBarSeen[blizzBarList[i]] = nil
        blizzBarList[i] = nil
    end
    for i = 1, #BLIZZARD_BAR_NAMES do
        Fn.RememberBar(blizzBarList, blizzBarSeen, _G[BLIZZARD_BAR_NAMES[i]])
    end
    S.blizzBarCacheAt = now
    return blizzBarList
end

function Fn.SuppressBlizzardFrame(frame)
    if not frame or not frame.SetAlpha then
        return
    end
    if frame.GetAlpha then
        local ok, alpha = pcall(frame.GetAlpha, frame)
        if not ok or (Fn.ValueHidden(alpha)) or alpha ~= 0 then
            pcall(frame.SetAlpha, frame, 0)
        end
    else
        pcall(frame.SetAlpha, frame, 0)
    end
    if not suppressedFrames[frame] and not (Fn.InCombatLocked()) then
        suppressedFrames[frame] = true
        if frame.EnableMouse then
            pcall(frame.EnableMouse, frame, false)
        end
        if frame.EnableMouseWheel then
            pcall(frame.EnableMouseWheel, frame, false)
        end
    end
end

function Fn.EditModeActive()
    local frame = EditModeManagerFrame
    if not frame then
        return false
    end
    if frame.IsEditModeActive then
        local ok, active = pcall(frame.IsEditModeActive, frame)
        if not ok or (Fn.ValueHidden(active)) then
            return false
        end
        return active and true or false
    end
    if not frame.IsShown then
        return false
    end
    local ok, shown = pcall(frame.IsShown, frame)
    if not ok or (Fn.ValueHidden(shown)) then
        return false
    end
    return shown and true or false
end

function Fn.RestoreBlizzardFrame(frame)
    if not frame then
        return
    end
    suppressedFrames[frame] = nil
    if frame.SetAlpha then
        pcall(frame.SetAlpha, frame, 1)
    end
    if Fn.InCombatLocked() then
        return
    end
    if frame.EnableMouse then
        pcall(frame.EnableMouse, frame, true)
    end
    if frame.EnableMouseWheel then
        pcall(frame.EnableMouseWheel, frame, true)
    end
end

function FBT:HideBlizzardTrackingBars(force)
    if self.db and self.db.enabled == false then
        return
    end
    if Fn.EditModeActive() then
        return
    end
    if force then
        S.blizzBarCacheAt = 0
    end
    local bars = Fn.GetBlizzardBars()
    for i = 1, #bars do
        Fn.SuppressBlizzardFrame(bars[i])
    end
end

function FBT:RestoreBlizzardTrackingBars()
    S.blizzBarCacheAt = 0
    local bars = Fn.GetBlizzardBars()
    for i = 1, #bars do
        Fn.RestoreBlizzardFrame(bars[i])
    end
end

function FBT:ApplyVisibility()
    if not ui.card or not self.db then
        return
    end
    if self.db.enabled == false then
        S.clockDisabled = true
        ui.card:Hide()
        if ui.panel then
            ui.panel:Hide()
        end
        if S.ticker then
            S.ticker:Cancel()
            S.ticker = nil
        end
        self:RestoreBlizzardTrackingBars()
        return
    end
    if not ui.card:IsShown() then
        ui.card:Show()
    end
    self:HideBlizzardTrackingBars(true)
    self:ApplyStatsDisplayMode()
    -- Re-enable path: restore the 1s ticker if the session was already live.
    if session.active and not S.ticker then
        self:StartSession()
    end
end

function Fn.ApplyCompactHeaderMetrics()
    if not ui.header or not ui.badge then
        return
    end
    local textSize = Fn.BarTextSize()
    -- Apply fonts before measuring so collapsed height tracks barTextSize.
    if ui.leftLabel then
        Fn.SetFont(ui.leftLabel, GameFontHighlightSmall, textSize)
    end
    if ui.rightPct then
        Fn.SetFont(ui.rightPct, GameFontNormalSmall, textSize, "OUTLINE")
    end
    local pad = Fn.CardPad()
    local dual = S.headerDual
    local barH = Fn.CompactBarHeight(dual)
    local collapsed = Fn.CardCollapsedHeight()
    local headerH = math.max(16, collapsed - pad * 2)
    local badge = Fn.CompactBadgeSize()
    S.HEADER_H = headerH
    S.BADGE_SIZE = badge
    S.XP_BAR_H = barH
    S.REP_BAR_H = dual and barH or math.max(C.MIN_BAR_THICKNESS, barH - 2)
    ui.header:SetHeight(headerH)
    Fn.ApplyBadgeChromeLayout()
    if ui.levelText then
        if ui.badgeIsRep and ui.levelText.GetText then
            Fn.FitBadgeStandingText(ui.levelText:GetText())
        else
            Fn.SetFont(ui.levelText, GameFontNormalLarge, math.max(11, math.min(16, badge - 12)), "OUTLINE")
        end
    end
    if ui.xpBar then
        ui.xpBar:SetHeight(S.XP_BAR_H)
    end
    if ui.repBar then
        ui.repBar:SetHeight(S.REP_BAR_H)
    end
    ui.headerBarMode = nil
end

function FBT:ApplyCardHeight()
    if not ui.card then
        return
    end
    if Fn.IsIslandMode() and ui.islandAnimActive then
        Fn.ApplyDrawerTextMetrics()
        return
    end
    Fn.ApplyCompactHeaderMetrics()
    -- Re-measure after fonts apply so GetStringHeight matches barTextSize.
    local collapsed = Fn.CardCollapsedHeight()
    local pad = Fn.CardPad()
    local headerH = math.max(16, collapsed - pad * 2)
    local badge = Fn.CompactBadgeSize()
    S.HEADER_H = headerH
    S.BADGE_SIZE = badge
    if ui.header then
        ui.header:SetHeight(headerH)
    end
    Fn.ApplyBadgeChromeLayout()
    if ui.levelText then
        if ui.badgeIsRep and ui.levelText.GetText then
            Fn.FitBadgeStandingText(ui.levelText:GetText())
        else
            Fn.SetFont(ui.levelText, GameFontNormalLarge, math.max(11, math.min(16, badge - 12)), "OUTLINE")
        end
    end
    Fn.ApplyDrawerTextMetrics()
    local expandedMax = collapsed + (S.drawerBodyHeight or C.STATS_EXTRA) + 40
    if ui.card.SetResizeBounds then
        ui.card:SetResizeBounds(C.MIN_WIDTH, collapsed, C.MAX_WIDTH, expandedMax)
    elseif ui.card.SetMinResize then
        ui.card:SetMinResize(C.MIN_WIDTH, collapsed)
    end
    self:UpdateFrameOrientation(ui.growUp, false)
    if Fn.IsIslandMode() then
        local morph = ui.islandMorph or (ui.islandHovered and 1 or 0)
        Fn.ApplyIslandMorphVisual(morph, morph >= 0.5)
        return
    end
    if Fn.IsSeparateStatsMode() or not ui.expanded then
        ui.currentHeight = collapsed
        ui.targetHeight = collapsed
        ui.card:SetHeight(collapsed)
        return
    end
    ui.targetHeight = Fn.CardExpandedHeight()
    ui.currentHeight = ui.targetHeight
    ui.card:SetHeight(ui.targetHeight)
    if Fn.EnsureAnim then
        Fn.EnsureAnim()
    end
end

function FBT:ApplyCardWidth()
    if not ui.card or not self.db then
        return
    end
    if Fn.InCombatLocked() then
        S.pendingLayout = true
        return
    end
    local width = Fn.Clamp(self.db.width or C.CARD_WIDTH, C.MIN_WIDTH, C.MAX_WIDTH)
    self.db.width = width
    if Fn.IsIslandMode() then
        if ui.islandAnimActive then
            Fn.PinIslandExpandedContent()
        else
            local morph = ui.islandMorph or (ui.islandHovered and 1 or 0)
            Fn.ApplyIslandMorphVisual(morph, morph >= 0.5)
        end
    else
        ui.card:SetWidth(width)
        ui.targetWidth = nil
        ui.currentWidth = nil
    end
    ui.gridLayoutWidth = nil
    Fn.LayoutStatsGrid()
    if (not Fn.IsIslandMode()) and ui.expanded and not Fn.IsSeparateStatsMode() then
        ui.targetHeight = Fn.CardExpandedHeight()
        ui.currentHeight = ui.targetHeight
        ui.card:SetHeight(ui.targetHeight)
    end
end

function FBT:ApplyScale()
    if not self.db then
        return
    end
    if Fn.InCombatLocked() then
        S.pendingLayout = true
        return
    end
    local scale = Fn.Clamp(self.db.scale or 1, 0.75, 1.5)
    if ui.card and ui.card.SetScale then
        ui.card:SetScale(scale)
    end
    if ui.panel and ui.panel.SetScale then
        ui.panel:SetScale(scale)
    end
end

local SHADOW_SPECS = {
    { "TOPLEFT", "TOPRIGHT", true, 4, -4 },
    { "BOTTOMLEFT", "BOTTOMRIGHT", true, 4, 4 },
    { "TOPLEFT", "BOTTOMLEFT", false, 4, -4 },
    { "TOPRIGHT", "BOTTOMRIGHT", false, -4, -4 },
}

local CARD_BACKDROP = {
    bgFile = "Interface\\Buttons\\WHITE8X8",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    edgeSize = 14,
    insets = { left = 4, right = 4, top = 4, bottom = 4 },
}

local MINIMAL_BACKDROP = {
    bgFile = "Interface\\Buttons\\WHITE8X8",
    edgeFile = "Interface\\Buttons\\WHITE8X8",
    edgeSize = 1,
    insets = { left = 1, right = 1, top = 1, bottom = 1 },
}

local TOOLTIP_BACKDROP = {
    bgFile = "Interface\\Buttons\\WHITE8X8",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    edgeSize = 12,
    insets = { left = 3, right = 3, top = 3, bottom = 3 },
}

local BADGE_BACKDROP = {
    bgFile = "Interface\\Buttons\\WHITE8X8",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    edgeSize = 10,
    insets = { left = 3, right = 3, top = 3, bottom = 3 },
}

function Fn.EnsureInnerShadow(frame)
    if not frame or frame.xiusShadow then
        return
    end
    local shadow = {}
    for i = 1, 4 do
        local spec = SHADOW_SPECS[i]
        local line = frame:CreateTexture(nil, "BORDER", nil, 1)
        line:SetColorTexture(0, 0, 0, 0.65)
        if spec[3] then
            line:SetPoint(spec[1], frame, spec[1], spec[4], spec[5])
            line:SetPoint(spec[2], frame, spec[2], -spec[4], spec[5])
            line:SetHeight(1)
        else
            line:SetPoint(spec[1], frame, spec[1], spec[4], spec[5])
            line:SetPoint(spec[2], frame, spec[2], spec[4], -spec[5])
            line:SetWidth(1)
        end
        shadow[i] = line
    end
    frame.xiusShadow = shadow
end

function Fn.ApplyCardBackdrop(frame)
    if not frame or not frame.SetBackdrop then
        return
    end
    Fn.EnsureInnerShadow(frame)
    local ui = _G.XiusCore and _G.XiusCore.UI
    if ui and ui.ApplyHudBackdrop then
        ui.ApplyHudBackdrop(frame, 12, 0.82)
        return
    end
    frame:SetBackdrop(CARD_BACKDROP)
    frame:SetBackdropColor(0.06, 0.06, 0.08, 0.82)
    frame:SetBackdropBorderColor(0.86, 0.72, 0.34, 0.95)
end

function FBT:ApplyBarColors()
    local xr, xg, xb = Fn.SavedColor(self.db and self.db.xpColor, COLOR.xp)
    local rsr, rsg, rsb = Fn.SavedColor(self.db and self.db.restedColor, COLOR.rest)
    local rr, rg, rb = Fn.SavedColor(self.db and self.db.repColor, COLOR.rep)
    if COLOR.xp[1] ~= xr or COLOR.xp[2] ~= xg or COLOR.xp[3] ~= xb then
        COLOR.xp[1], COLOR.xp[2], COLOR.xp[3] = xr, xg, xb
        if ui.xpBar and ui.xpBar.bar then
            ui.xpBar.bar._r = nil
        end
    end
    if COLOR.rest[1] ~= rsr or COLOR.rest[2] ~= rsg or COLOR.rest[3] ~= rsb then
        COLOR.rest[1], COLOR.rest[2], COLOR.rest[3] = rsr, rsg, rsb
    end
    if ui.xpBar and ui.xpBar.rest then
        ui.xpBar.rest:SetVertexColor(COLOR.rest[1], COLOR.rest[2], COLOR.rest[3], 0.45)
    end
    if COLOR.rep[1] ~= rr or COLOR.rep[2] ~= rg or COLOR.rep[3] ~= rb then
        COLOR.rep[1], COLOR.rep[2], COLOR.rep[3] = rr, rg, rb
        if ui.repBar and ui.repBar.bar then
            ui.repBar.bar._r = nil
        end
        if ui.xpBar and ui.xpBar.bar and ui.barKind == "rep" then
            ui.xpBar.bar._r = nil
        end
    end
end

function Fn.PaintFrameChrome(frame)
    if not frame or not frame.SetBackdrop then
        return
    end
    local lib = _G.XiusCoreSettingsLib or _G.XiusUISettingsLib
    if lib and lib.ApplyFrameTheme then
        lib:ApplyFrameTheme(frame, "compact")
    elseif lib and lib.ApplyTheme then
        lib:ApplyTheme(frame, "hud")
    else
        Fn.ApplyCardBackdrop(frame)
    end
end

function Fn.ShowFrameShadow(frame, shown)
    local shadow = frame and frame.xiusShadow
    if not shadow then
        return
    end
    for i = 1, #shadow do
        shadow[i]:SetShown(shown)
    end
end

function FBT:ApplyChrome()
    local lib = _G.XiusCoreSettingsLib or _G.XiusUISettingsLib
    local classic = lib and lib.IsClassicTheme and lib:IsClassicTheme() or false
    Fn.PaintFrameChrome(ui.card)
    Fn.PaintFrameChrome(ui.panel)
    Fn.ShowFrameShadow(ui.card, classic)
    Fn.ShowFrameShadow(ui.panel, classic)
    if lib and lib.ApplyStatusBarTheme then
        if ui.xpBar and ui.xpBar.bar then
            lib:ApplyStatusBarTheme(ui.xpBar.bar)
        end
        if ui.repBar and ui.repBar.bar then
            lib:ApplyStatusBarTheme(ui.repBar.bar)
        end
    end
    self:ApplyBarColors()
    if ui.xpBar and ui.xpBar.LayoutTicks then
        ui.xpBar:LayoutTicks()
    end
    if ui.repBar and ui.repBar.LayoutTicks then
        ui.repBar:LayoutTicks()
    end
end

function Fn.SetFont(fs, template, size, flags)
    local font = template:GetFont()
    if font then
        fs:SetFont(font, size, flags or "")
    end
    if fs.SetShadowColor then
        fs:SetShadowColor(0, 0, 0, 1)
    end
    if fs.SetShadowOffset then
        fs:SetShadowOffset(1, -1)
    end
end

function Fn.StyleMeterButton(btn, hover)
    if btn.SetBackdrop then
        local ui = _G.XiusCore and _G.XiusCore.UI
        if ui and ui.ApplyHudBackdrop then
            ui.ApplyHudBackdrop(btn, 10, 0.92)
        else
            btn:SetBackdrop(BADGE_BACKDROP)
            btn:SetBackdropColor(0.10, 0.09, 0.08, 0.94)
            btn:SetBackdropBorderColor(0.86, 0.72, 0.34, 0.95)
        end
    end
    btn:SetScript("OnEnter", function(self)
        if self.SetBackdropColor then
            self:SetBackdropColor(0.22, 0.16, 0.08, 1)
        end
        if self.SetBackdropBorderColor then
            self:SetBackdropBorderColor(1.0, 0.82, 0.0, 1)
        end
        if hover then
            hover(self, true)
        end
    end)
    btn:SetScript("OnLeave", function(self)
        if self.SetBackdropColor then
            self:SetBackdropColor(0.06, 0.06, 0.08, 0.92)
        end
        if self.SetBackdropBorderColor then
            local lib = _G.XiusCoreSettingsLib or _G.XiusUISettingsLib
            local classic = lib and lib.IsClassicTheme and lib:IsClassicTheme() or false
            if classic then
                self:SetBackdropBorderColor(0.86, 0.72, 0.34, 0.95)
            else
                self:SetBackdropBorderColor(0.29, 0.29, 0.31, 0.95)
            end
        end
        if hover then
            hover(self, false)
        end
    end)
end

function FBT:ShowTooltip(owner, titleText, bodyText, bodyWidth, beside)
    if not owner or not GameTooltip then
        return
    end
    -- Prefer left of the owner for bar tips; flip right only near the screen edge.
    local anchor = "ANCHOR_TOP"
    if beside then
        local ownerLeft = owner.GetLeft and owner:GetLeft()
        if type(ownerLeft) == "number" and not Fn.ValueHidden(ownerLeft) and ownerLeft < 240 then
            anchor = "ANCHOR_RIGHT"
        else
            anchor = "ANCHOR_LEFT"
        end
    end
    -- XiusCore.UI.ShowTooltip(owner, anchor, title, body) — anchor is 2nd, not last.
    local coreUI = _G.XiusCore and _G.XiusCore.UI
    if coreUI and coreUI.ShowTooltip then
        coreUI.ShowTooltip(owner, anchor, titleText or "", bodyText)
        return
    end
    GameTooltip:SetOwner(owner, anchor)
    GameTooltip:SetText(titleText or "", 1, 0.82, 0)
    if type(bodyText) == "string" and bodyText ~= "" then
        for line in bodyText:gmatch("[^\n]+") do
            GameTooltip:AddLine(line, 0.92, 0.92, 0.92, true)
        end
    end
    local core = _G.XiusCore
    if core and core.SafeTooltipShow then
        core:SafeTooltipShow(GameTooltip)
    else
        GameTooltip:Show()
    end
end

local factionMenu
local factionCatcher
local factionSortList = {}

function Fn.CloseFactionPicker()
    if factionCatcher then
        factionCatcher:Hide()
    end
    if factionMenu then
        factionMenu:Hide()
    end
end

-- Extra width for 3-letter standing codes (NEU / HON / EXA) so they keep a crisp inner margin.
function Fn.BadgeRepExtraWidth()
    return 8
end

function Fn.BadgeBarGap(isRep)
    if isRep then
        return 8
    end
    return 6
end

function Fn.BadgeFrameSize(isRep)
    local h = Fn.CompactBadgeSize()
    local w = h
    if isRep then
        w = h + Fn.BadgeRepExtraWidth()
    end
    return w, h
end

-- Size the badge and re-anchor the XP/rep column from badge:GetRight()-style LEFT gap.
function Fn.ApplyBadgeChromeLayout()
    if not ui.badge then
        return
    end
    local isRep = ui.badgeIsRep and true or false
    local w, h = Fn.BadgeFrameSize(isRep)
    S.BADGE_SIZE = h
    S.BADGE_W = w
    ui.badge:SetSize(w, h)
    if Fn.IsIslandPill() then
        return
    end
    if ui.barColumn then
        local gap = Fn.BadgeBarGap(isRep)
        ui.barColumn:ClearAllPoints()
        ui.barColumn:SetPoint("LEFT", ui.badge, "RIGHT", gap, 0)
        ui.barColumn:SetPoint("RIGHT", ui.header or ui.badge, "RIGHT", -2, 0)
        ui.barColumn:SetPoint("TOP", ui.header or ui.badge, "TOP", 0, 0)
        ui.barColumn:SetPoint("BOTTOM", ui.header or ui.badge, "BOTTOM", 0, 0)
    end
end

-- Step the standing FontString down until GetStringWidth() fits inside badgeWidth - 6.
function Fn.FitBadgeStandingText(code)
    local badge = ui.badge
    local fs = ui.levelText
    if not badge or not fs or not code then
        return
    end
    code = tostring(code)
    if code == "" then
        return
    end
    -- GetWidth() can be 0 before the first layout pass (0 is truthy in Lua).
    local badgeW = Fn.PublicNumber(badge:GetWidth(), 0)
    if type(badgeW) ~= "number" or badgeW < 10 then
        badgeW = select(1, Fn.BadgeFrameSize(true))
    end
    local maxW = math.max(8, badgeW - 6)
    local levelFont = math.max(11, math.min(16, Fn.CompactBadgeSize() - 12))
    -- Start near ~0.68x of the level digit size for 3-letter codes.
    local size = math.floor(levelFont * 0.68 + 0.5)
    if size > 12 then
        size = 12
    end
    if size < 7 then
        size = 7
    end
    for try = size, 7, -1 do
        Fn.SetFont(fs, GameFontNormal, try, "OUTLINE")
        fs:SetText(code)
        local sw = fs.GetStringWidth and fs:GetStringWidth() or 0
        if type(sw) == "number" and not Fn.ValueHidden(sw) and sw <= maxW then
            ui.badgeFontSize = try
            return try
        end
    end
    Fn.SetFont(fs, GameFontNormal, 7, "OUTLINE")
    fs:SetText(code)
    ui.badgeFontSize = 7
    return 7
end

function Fn.UpdateBadgeDisplay(isRepMode, info, level)
    if not ui.badge or not ui.levelText then
        return
    end
    local base = Fn.CompactBadgeSize()
    if isRepMode and info then
        local code = Fn.StandingCode(info)
        local r, g, b = Fn.StandingColor(info.reaction)
        local key = "rep:" .. tostring(code) .. ":" .. math.floor(r * 100) .. ":" .. math.floor(g * 100) .. ":" .. math.floor(b * 100) .. ":b" .. tostring(base)
        ui.badgeIsRep = true
        Fn.ApplyBadgeChromeLayout()
        if ui.badgeKey ~= key then
            ui.badgeKey = key
            ui.levelText:SetTextColor(r, g, b, 1)
            if ui.badge.SetBackdropBorderColor then
                ui.badge:SetBackdropBorderColor(r, g, b, 1)
            end
        end
        -- Always re-fit: live Slim/Classic / height changes alter badge width.
        Fn.FitBadgeStandingText(code)
    else
        local key = "lvl:" .. tostring(level or 0) .. ":b" .. tostring(base)
        ui.badgeIsRep = false
        Fn.ApplyBadgeChromeLayout()
        local fontSize = math.max(11, math.min(16, base - 12))
        if ui.badgeKey ~= key then
            ui.badgeKey = key
            Fn.SetFont(ui.levelText, GameFontNormalLarge, fontSize, "OUTLINE")
            ui.levelText:SetText(tostring(level or 0))
            ui.levelText:SetTextColor(1, 209 / 255, 0, 1)
            if ui.badge.SetBackdropBorderColor then
                ui.badge:SetBackdropBorderColor(212 / 255, 175 / 255, 55 / 255, 1)
            end
            ui.badgeFontSize = fontSize
        else
            Fn.SetFont(ui.levelText, GameFontNormalLarge, fontSize, "OUTLINE")
            ui.badgeFontSize = fontSize
        end
    end
end

function Fn.ShowBadgeTooltip(owner)
    if ui.barKind ~= "rep" then
        return
    end
    local info = FBT:GetWatchedFaction()
    if not info then
        return
    end
    local cur, maxV = Fn.FactionBarValues(info)
    local nextRem = Fn.RemainingToNextRank(info)
    local maxRem, maxLabel = Fn.RemainingToMax(info)
    local pred = S.questPred or {}
    local body = string.format(
        "%s  (%s / %s · %s)\nRemaining to next tier: %s\nRemaining to %s: %s\nCompleted Quests Rep: %s\nAll Log Quests Rep: %s\nClick to switch tracked faction",
        info.rankName or Fn.StandingName(info.reaction),
        Fn.FormatNumber(cur),
        Fn.FormatNumber(maxV),
        Fn.FormatPercent(cur, maxV),
        info.isMaxRank and "Max" or Fn.FormatNumber(nextRem),
        maxLabel or "Exalted",
        (info.isMaxRank or maxRem <= 0) and "Max" or Fn.FormatNumber(maxRem),
        Fn.FormatNumber(pred.completedRep or 0),
        Fn.FormatNumber(pred.allRep or 0)
    )
    FBT:ShowTooltip(owner, info.name or "Reputation", body, 260)
end

function Fn.SortFactionsDesc(a, b)
    if a.reaction ~= b.reaction then
        return a.reaction > b.reaction
    end
    if a.currentStanding ~= b.currentStanding then
        return a.currentStanding > b.currentStanding
    end
    return (a.name or "") < (b.name or "")
end

function Fn.EnsureFactionPicker()
    if factionMenu then
        return factionMenu
    end
    local menu = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
    menu:SetFrameStrata("TOOLTIP")
    menu:SetToplevel(true)
    menu:SetClampedToScreen(true)
    local ui = _G.XiusCore and _G.XiusCore.UI
    if ui and ui.ApplyDialogBackdrop then
        ui.ApplyDialogBackdrop(menu, false, 0.96)
    else
        menu:SetBackdrop(TOOLTIP_BACKDROP)
        menu:SetBackdropColor(0.06, 0.06, 0.08, 0.96)
        menu:SetBackdropBorderColor(0.86, 0.72, 0.34, 0.95)
    end
    menu:EnableMouse(true)
    menu:EnableMouseWheel(true)
    menu:Hide()

    local scroll = CreateFrame("ScrollFrame", nil, menu)
    scroll:SetPoint("TOPLEFT", menu, "TOPLEFT", 6, -6)
    scroll:SetPoint("BOTTOMRIGHT", menu, "BOTTOMRIGHT", -6, 6)
    local content = CreateFrame("Frame", nil, scroll)
    content:SetSize(256, 20)
    scroll:SetScrollChild(content)

    menu.scroll = scroll
    menu.content = content
    menu.rows = {}
    menu.scrollOffset = 0
    menu.maxScroll = 0

    menu:SetScript("OnMouseWheel", function(self, delta)
        if self.maxScroll <= 0 then
            return
        end
        local nextOffset = Fn.Clamp(self.scrollOffset - (delta * 22 * 2), 0, self.maxScroll)
        self.scrollOffset = nextOffset
        self.scroll:SetVerticalScroll(nextOffset)
    end)

    local catcher = CreateFrame("Button", nil, UIParent)
    catcher:SetAllPoints(UIParent)
    catcher:SetFrameStrata("TOOLTIP")
    catcher:EnableMouse(true)
    catcher:EnableMouseWheel(true)
    catcher:RegisterForClicks("AnyUp")
    catcher:SetScript("OnMouseDown", function()
        if factionMenu and factionMenu:IsShown() and factionMenu:IsMouseOver() then
            return
        end
        Fn.CloseFactionPicker()
    end)
    catcher:SetScript("OnMouseWheel", function()
        Fn.CloseFactionPicker()
    end)
    catcher:Hide()

    factionMenu = menu
    factionCatcher = catcher
    return menu
end

function Fn.GetPickerRow(menu, idx)
    local row = menu.rows[idx]
    if row then
        return row
    end
    row = CreateFrame("Button", nil, menu.content)
    row:SetSize(252, 20)
    local bg = row:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0.05, 0.05, 0.07, 0)
    row.bg = bg

    local tag = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    tag:SetPoint("LEFT", row, "LEFT", 4, 0)
    tag:SetWidth(30)
    tag:SetJustifyH("LEFT")
    Fn.SetFont(tag, GameFontNormalSmall, 10, "OUTLINE")
    row.tag = tag

    local right = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    right:SetPoint("RIGHT", row, "RIGHT", -4, 0)
    right:SetWidth(76)
    right:SetJustifyH("RIGHT")
    Fn.SetFont(right, GameFontHighlightSmall, 10)
    row.right = right

    local name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    name:SetPoint("LEFT", tag, "RIGHT", 4, 0)
    name:SetPoint("RIGHT", right, "LEFT", -4, 0)
    name:SetJustifyH("LEFT")
    name:SetWordWrap(false)
    Fn.SetFont(name, GameFontHighlightSmall, 11)
    row.name = name

    row:SetScript("OnEnter", function(self)
        self.bg:SetColorTexture(0.32, 0.24, 0.08, 0.9)
    end)
    row:SetScript("OnLeave", function(self)
        self.bg:SetColorTexture(0.05, 0.05, 0.07, 0)
    end)
    -- Rows cover the menu, so wheel must forward from each row to the menu scroll.
    row:EnableMouseWheel(true)
    row:SetScript("OnMouseWheel", function(_, delta)
        local handler = menu:GetScript("OnMouseWheel")
        if handler then
            handler(menu, delta)
        end
    end)

    menu.rows[idx] = row
    return row
end

function Fn.ToggleFactionPicker(owner)
    if not owner or ui.barKind ~= "rep" then
        return
    end
    if factionMenu and factionMenu:IsShown() then
        Fn.CloseFactionPicker()
        return
    end
    FBT:HideTooltip()
    local menu = Fn.EnsureFactionPicker()
    local list, count = Fn.ScanActiveFactions()
    for i = 1, count do
        factionSortList[i] = list[i]
    end
    for i = count + 1, #factionSortList do
        factionSortList[i] = nil
    end
    table.sort(factionSortList, Fn.SortFactionsDesc)

    local db = FBT.db
    local watched = FBT:GetWatchedFaction()
    local watchedID = watched and watched.factionID or 0
    local watchedName = watched and watched.name or ""
    local autoMode = not db or db.repPickerMode ~= "MANUAL"

    local totalRows = count + 1
    local rowH = 22
    local visibleRows = math.min(12, math.max(1, totalRows))
    local menuW = 268
    local menuH = (visibleRows * rowH) + 12
    local contentH = totalRows * rowH

    menu:SetSize(menuW, menuH)
    menu.content:SetSize(menuW - 12, contentH)
    menu.scrollOffset = 0
    menu.maxScroll = math.max(0, contentH - (visibleRows * rowH))
    menu.scroll:SetVerticalScroll(0)

    -- Row 1: Auto (Highest Non-Exalted)
    local autoRow = Fn.GetPickerRow(menu, 1)
    autoRow:ClearAllPoints()
    autoRow:SetPoint("TOPLEFT", menu.content, "TOPLEFT", 0, 0)
    autoRow:SetWidth(menuW - 12)
    autoRow.tag:SetText("AUTO")
    autoRow.tag:SetTextColor(COLOR.gold[1], COLOR.gold[2], COLOR.gold[3], 1)
    autoRow.name:SetText("Auto (Highest Non-Exalted)")
    if autoMode then
        autoRow.name:SetTextColor(COLOR.gold[1], COLOR.gold[2], COLOR.gold[3], 1)
        autoRow.right:SetText("Active")
        autoRow.right:SetTextColor(COLOR.gold[1], COLOR.gold[2], COLOR.gold[3], 1)
    else
        autoRow.name:SetTextColor(0.92, 0.92, 0.94, 1)
        autoRow.right:SetText("")
    end
    autoRow:SetScript("OnClick", function()
        if Fn.InCombatLocked() then
            FBT:Print("Faction watch changes after combat.")
            return
        end
        if FBT.db then
            FBT.db.repPickerMode = "AUTO"
        end
        Fn.CloseFactionPicker()
        local best = Fn.FindBestNonExaltedFaction()
        if best then
            Fn.SetWatchedFactionSafe(best.index, best.factionID)
        end
        S.watchedCache = nil
        S.watchedCacheValid = false
        Fn.CacheFactionBaseline(true)
        FBT:Refresh()
    end)
    autoRow:Show()

    for i = 1, count do
        local entry = factionSortList[i]
        local row = Fn.GetPickerRow(menu, i + 1)
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", menu.content, "TOPLEFT", 0, -i * rowH)
        row:SetWidth(menuW - 12)

        local r, g, b = Fn.StandingColor(entry.reaction)
        local code = STANDING_CODES[Fn.Clamp(entry.reaction or 4, 1, 8)] or "NEU"
        row.tag:SetText(code)
        row.tag:SetTextColor(r, g, b, 1)

        local isSelected = (not autoMode) and ((watchedID > 0 and entry.factionID == watchedID) or (entry.name == watchedName))
        row.name:SetText(entry.name or "")
        if isSelected then
            row.name:SetTextColor(COLOR.gold[1], COLOR.gold[2], COLOR.gold[3], 1)
        else
            row.name:SetTextColor(0.92, 0.92, 0.94, 1)
        end

        if entry.isExalted then
            row.right:SetText("Exalted")
            row.right:SetTextColor(r, g, b, 1)
        else
            local cur = math.max(0, (entry.currentStanding or 0) - (entry.currentReactionThreshold or 0))
            local maxV = math.max(1, (entry.nextReactionThreshold or 0) - (entry.currentReactionThreshold or 0))
            row.right:SetText(Fn.FormatPercent(cur, maxV))
            row.right:SetTextColor(0.76, 0.78, 0.84, 1)
        end

        local pickIndex = entry.index
        local pickID = entry.factionID
        row:SetScript("OnClick", function()
            if Fn.InCombatLocked() then
                FBT:Print("Faction watch changes after combat.")
                return
            end
            if FBT.db then
                FBT.db.repPickerMode = "MANUAL"
            end
            Fn.CloseFactionPicker()
            Fn.SetWatchedFactionSafe(pickIndex, pickID)
            S.watchedCache = nil
            S.watchedCacheValid = false
            Fn.CacheFactionBaseline(true)
            FBT:Refresh()
        end)
        row:Show()
    end

    for i = totalRows + 1, #menu.rows do
        menu.rows[i]:Hide()
    end

    menu:ClearAllPoints()
    if ui.growUp then
        menu:SetPoint("BOTTOMLEFT", owner, "TOPLEFT", 0, 6)
    else
        menu:SetPoint("TOPLEFT", owner, "BOTTOMLEFT", 0, -6)
    end
    local level = (owner:GetFrameLevel() or 80) + 60
    factionCatcher:SetFrameLevel(math.max(1, level - 1))
    menu:SetFrameLevel(level)
    factionCatcher:Show()
    menu:Show()
end

function FBT:HideTooltip()
    local coreUI = _G.XiusCore and _G.XiusCore.UI
    if coreUI and coreUI.HideTooltip then
        coreUI.HideTooltip()
        return
    end
    if GameTooltip then
        GameTooltip:Hide()
    end
end

function Fn.MakeGearButton(parent, size, keepExpanded)
    local btn = CreateFrame("Button", nil, parent, "BackdropTemplate")
    btn:SetSize(size, size)
    Fn.StyleMeterButton(btn, function(_, entering)
        if entering then
            local tipBody = "Open options. Right-click the bar also works."
            if FBT.InstanceTracker and FBT.InstanceTracker.GetLockoutSummaryLine then
                tipBody = tipBody .. "\nInstances: " .. FBT.InstanceTracker.GetLockoutSummaryLine() .. "\nMiddle-Click or /xit: Instance Tracker"
            end
            FBT:ShowTooltip(btn, "Settings", tipBody)
        else
            FBT:HideTooltip()
        end
        if keepExpanded then
            if entering and Fn.OnCardEnter then
                Fn.OnCardEnter()
            elseif (not entering) and Fn.OnCardLeave then
                Fn.OnCardLeave()
            end
        end
    end)
    btn:EnableMouse(true)
    btn:RegisterForClicks("LeftButtonUp", "MiddleButtonUp")
    local tex = btn:CreateTexture(nil, "ARTWORK")
    tex:SetSize(math.max(10, size - 6), math.max(10, size - 6))
    tex:SetPoint("CENTER", 0, 0)
    tex:SetTexture("Interface\\Buttons\\UI-OptionsButton")
    tex:SetVertexColor(COLOR.gold[1], COLOR.gold[2], COLOR.gold[3], 1)
    local fallback = btn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    fallback:SetPoint("CENTER", 0, 0)
    Fn.SetFont(fallback, GameFontNormalSmall, math.max(9, size - 8), "OUTLINE")
    fallback:SetTextColor(COLOR.gold[1], COLOR.gold[2], COLOR.gold[3], 1)
    fallback:SetText("S")
    -- Prefer the options icon when the client provides it.
    if tex.GetTexture and tex:GetTexture() then
        fallback:Hide()
    else
        tex:Hide()
    end
    btn:SetScript("OnClick", function(_, mouseBtn)
        if mouseBtn == "MiddleButton" then
            if FBT.InstanceTracker and FBT.InstanceTracker.UI and FBT.InstanceTracker.UI.Toggle then
                FBT.InstanceTracker.UI.Toggle()
            end
            return
        end
        if Fn.OpenSettingsFromUI then
            Fn.OpenSettingsFromUI()
        end
    end)
    return btn
end

function Fn.CreateThinBar(parent, height)
    local holder = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    holder:SetHeight(height)
    holder:SetBackdrop(MINIMAL_BACKDROP)
    holder:SetBackdropColor(COLOR.trough[1], COLOR.trough[2], COLOR.trough[3], COLOR.trough[4] or 0.85)
    holder:SetBackdropBorderColor(COLOR.trim[1], COLOR.trim[2], COLOR.trim[3], 1)

    local rest = holder:CreateTexture(nil, "ARTWORK", nil, 1)
    rest:SetTexture("Interface\\TargetingFrame\\UI-StatusBar")
    rest:SetVertexColor(COLOR.rest[1], COLOR.rest[2], COLOR.rest[3], 0.45)
    rest:Hide()

    -- Completed-quest prediction fill (sits after the main StatusBar value).
    local questFill = holder:CreateTexture(nil, "ARTWORK", nil, 3)
    questFill:SetTexture("Interface\\TargetingFrame\\UI-StatusBar")
    questFill:Hide()

    local bar = CreateFrame("StatusBar", nil, holder)
    bar:SetPoint("TOPLEFT", 1, -1)
    bar:SetPoint("BOTTOMRIGHT", -1, 1)
    bar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
    bar:SetMinMaxValues(0, 1)
    bar:SetValue(0)
    bar:SetFrameLevel(holder:GetFrameLevel() + 1)

    local gloss = bar:CreateTexture(nil, "OVERLAY", nil, 1)
    gloss:SetPoint("TOPLEFT", bar, "TOPLEFT", 0, 0)
    gloss:SetPoint("TOPRIGHT", bar, "TOPRIGHT", 0, 0)
    gloss:SetHeight(math.max(4, math.floor(height * 0.5)))
    gloss:SetColorTexture(1, 1, 1, 0.16)
    if gloss.SetGradientAlpha then
        pcall(gloss.SetGradientAlpha, gloss, "VERTICAL", 1, 1, 1, 0.02, 1, 1, 1, 0.30)
    elseif gloss.SetGradient and CreateColor then
        pcall(gloss.SetGradient, gloss, "VERTICAL", CreateColor(1, 1, 1, 0.02), CreateColor(1, 1, 1, 0.30))
    end

    local overlay = CreateFrame("Frame", nil, holder)
    overlay:SetAllPoints()
    overlay:SetFrameLevel(bar:GetFrameLevel() + 2)
    holder.labelLayer = overlay

    -- All-log quest threshold marker (2px line + dark outline). Pulse frame only when at ding cap.
    local markOutline = overlay:CreateTexture(nil, "OVERLAY", nil, 5)
    markOutline:SetColorTexture(0, 0, 0, 0.9)
    markOutline:SetWidth(4)
    markOutline:Hide()
    local markLine = overlay:CreateTexture(nil, "OVERLAY", nil, 6)
    markLine:SetColorTexture(1, 1, 1, 1)
    markLine:SetWidth(2)
    markLine:Hide()
    local pulse = CreateFrame("Frame", nil, holder)
    pulse:Hide()
    pulse:SetScript("OnUpdate", function(self, elapsed)
        if type(elapsed) ~= "number" or Fn.ValueHidden(elapsed) then
            return
        end
        local h = self._holder
        if not h or not h.questMarkLine or not h.questMarkLine:IsShown() then
            self:Hide()
            return
        end
        self._pulseAccum = (self._pulseAccum or 0) + elapsed
        if self._pulseAccum < 0.05 then
            return
        end
        h.questPulseT = (h.questPulseT or 0) + self._pulseAccum
        self._pulseAccum = 0
        local a = 0.55 + 0.45 * math.abs(math.sin((h.questPulseT or 0) * 4))
        h.questMarkLine:SetVertexColor(h.questMarkR or 1, h.questMarkG or 1, h.questMarkB or 1, a)
    end)

    local ticks = {}
    for i = 1, 19 do
        local tick = overlay:CreateTexture(nil, "OVERLAY")
        tick:SetColorTexture(0, 0, 0, 0.45)
        tick:SetWidth(1)
        tick:Hide()
        ticks[i] = tick
    end
    holder.ticks = ticks
    function holder:LayoutTicks()
        local width = Fn.PublicNumber(self:GetWidth(), 0)
        local minimal = FBT.db and FBT.db.barStyle == "minimal"
        local show = width > 40 and not minimal
        if minimal then
            self:SetBackdropBorderColor(0.2, 0.2, 0.22, 1)
        else
            self:SetBackdropBorderColor(COLOR.trim[1], COLOR.trim[2], COLOR.trim[3], 1)
        end
        for i = 1, #ticks do
            local tick = ticks[i]
            if show then
                local x = width * (i / 20)
                tick:ClearAllPoints()
                tick:SetPoint("TOP", self, "TOPLEFT", x, -1)
                tick:SetPoint("BOTTOM", self, "BOTTOMLEFT", x, 1)
                tick:Show()
            else
                tick:Hide()
            end
        end
    end
    holder:SetScript("OnSizeChanged", function(self)
        self:LayoutTicks()
        if self._questLayout and Fn.ApplyStoredQuestOverlay then
            Fn.ApplyStoredQuestOverlay(self)
        end
    end)
    holder:LayoutTicks()

    holder.bar = bar
    holder.rest = rest
    holder.questFill = questFill
    holder.questMarkOutline = markOutline
    holder.questMarkLine = markLine
    holder.questPulse = pulse
    pulse._holder = holder
    return holder
end

function Fn.HideRest(holder)
    if holder.rest:IsShown() then
        holder.rest:Hide()
    end
    holder.restKey = nil
end

function Fn.LayoutRest(holder, current, extra, maxV)
    local rest = holder.rest
    if not extra or extra <= 0 or not maxV or maxV <= 0 then
        Fn.HideRest(holder)
        return
    end
    local width = Fn.PublicNumber(holder:GetWidth(), 0) - 2
    if width <= 0 then
        Fn.HideRest(holder)
        return
    end
    local from = Fn.Clamp(current / maxV, 0, 1)
    local to = Fn.Clamp((current + extra) / maxV, 0, 1)
    local w = (to - from) * width
    if w < 1 then
        Fn.HideRest(holder)
        return
    end
    local key = math.floor(width + 0.5) * 1000000
        + math.floor(from * 1000 + 0.5) * 1000
        + math.floor(w + 0.5)
    if holder.restKey == key and rest:IsShown() then
        return
    end
    holder.restKey = key
    rest:ClearAllPoints()
    rest:SetPoint("TOPLEFT", holder, "TOPLEFT", 1 + from * width, -1)
    rest:SetPoint("BOTTOMLEFT", holder, "BOTTOMLEFT", 1 + from * width, 1)
    rest:SetWidth(w)
    if not rest:IsShown() then
        rest:Show()
    end
end

function Fn.HideQuestOverlays(holder)
    if not holder then
        return
    end
    holder._questLayout = nil
    if holder.questFill and holder.questFill:IsShown() then
        holder.questFill:Hide()
    end
    if holder.questMarkLine and holder.questMarkLine:IsShown() then
        holder.questMarkLine:Hide()
    end
    if holder.questMarkOutline and holder.questMarkOutline:IsShown() then
        holder.questMarkOutline:Hide()
    end
    if holder.questPulse and holder.questPulse:IsShown() then
        holder.questPulse:Hide()
    end
    holder.questFillKey = nil
    holder.questMarkKey = nil
end

function Fn.LayoutQuestFill(holder, current, extra, maxV, r, g, b, a)
    local fill = holder and holder.questFill
    if not fill then
        return
    end
    if not extra or extra <= 0 or not maxV or maxV <= 0 then
        if fill:IsShown() then
            fill:Hide()
        end
        holder.questFillKey = nil
        return
    end
    local width = Fn.PublicNumber(holder:GetWidth(), 0) - 2
    if width <= 0 then
        if fill:IsShown() then
            fill:Hide()
        end
        return
    end
    local from = Fn.Clamp(current / maxV, 0, 1)
    local to = Fn.Clamp((current + extra) / maxV, 0, 1)
    local w = (to - from) * width
    if w < 1 then
        if fill:IsShown() then
            fill:Hide()
        end
        holder.questFillKey = nil
        return
    end
    local key = math.floor(width + 0.5) * 1000000
        + math.floor(from * 1000 + 0.5) * 1000
        + math.floor(w + 0.5)
    fill:SetVertexColor(r or 1, g or 1, b or 1, a or 0.55)
    if holder.questFillKey == key and fill:IsShown() then
        return
    end
    holder.questFillKey = key
    fill:ClearAllPoints()
    fill:SetPoint("TOPLEFT", holder, "TOPLEFT", 1 + from * width, -1)
    fill:SetPoint("BOTTOMLEFT", holder, "BOTTOMLEFT", 1 + from * width, 1)
    fill:SetWidth(w)
    if not fill:IsShown() then
        fill:Show()
    end
end

function Fn.LayoutQuestMarker(holder, current, allExtra, maxV, r, g, b, pulseAtCap)
    local line = holder and holder.questMarkLine
    local outline = holder and holder.questMarkOutline
    if not line or not outline then
        return
    end
    if not allExtra or allExtra <= 0 or not maxV or maxV <= 0 then
        if line:IsShown() then
            line:Hide()
        end
        if outline:IsShown() then
            outline:Hide()
        end
        if holder.questPulse then
            holder.questPulse:Hide()
        end
        holder.questMarkKey = nil
        return
    end
    local width = Fn.PublicNumber(holder:GetWidth(), 0) - 2
    if width <= 0 then
        return
    end
    local ratio = Fn.Clamp((current + allExtra) / maxV, 0, 1)
    local atCap = ratio >= 0.999
    local x = 1 + ratio * width
    -- Keep the 2px line fully inside the trough.
    if x > width then
        x = width
    end
    if x < 2 then
        x = 2
    end
    local key = math.floor(width + 0.5) * 10000 + math.floor(x * 10 + 0.5) + (atCap and 1 or 0) * 100000000
    holder.questMarkR, holder.questMarkG, holder.questMarkB = r or 1, g or 1, b or 1
    line:SetVertexColor(holder.questMarkR, holder.questMarkG, holder.questMarkB, 1)
    if holder.questMarkKey == key and line:IsShown() then
        if pulseAtCap and atCap then
            if holder.questPulse and not holder.questPulse:IsShown() then
                holder.questPulseT = 0
                holder.questPulse:Show()
            end
        elseif holder.questPulse then
            holder.questPulse:Hide()
        end
        return
    end
    holder.questMarkKey = key
    outline:ClearAllPoints()
    outline:SetPoint("TOP", holder, "TOPLEFT", x, -1)
    outline:SetPoint("BOTTOM", holder, "BOTTOMLEFT", x, 1)
    outline:SetWidth(4)
    line:ClearAllPoints()
    line:SetPoint("TOP", holder, "TOPLEFT", x, -1)
    line:SetPoint("BOTTOM", holder, "BOTTOMLEFT", x, 1)
    line:SetWidth(2)
    if not outline:IsShown() then
        outline:Show()
    end
    if not line:IsShown() then
        line:Show()
    end
    if pulseAtCap and atCap then
        if holder.questPulse then
            holder.questPulseT = 0
            holder.questPulse:Show()
        end
    elseif holder.questPulse then
        holder.questPulse:Hide()
        line:SetVertexColor(holder.questMarkR, holder.questMarkG, holder.questMarkB, 1)
    end
end

function Fn.ApplyStoredQuestOverlay(holder)
    local L = holder and holder._questLayout
    if not L then
        return
    end
    if L.showFill then
        Fn.LayoutQuestFill(holder, L.current, L.completed, L.maxV, L.fr, L.fg, L.fb, L.fa)
    elseif holder.questFill and holder.questFill:IsShown() then
        holder.questFill:Hide()
        holder.questFillKey = nil
    end
    if L.showMark then
        Fn.LayoutQuestMarker(holder, L.current, L.all, L.maxV, L.mr, L.mg, L.mb, true)
    else
        if holder.questMarkLine and holder.questMarkLine:IsShown() then
            holder.questMarkLine:Hide()
        end
        if holder.questMarkOutline and holder.questMarkOutline:IsShown() then
            holder.questMarkOutline:Hide()
        end
        if holder.questPulse then
            holder.questPulse:Hide()
        end
        holder.questMarkKey = nil
    end
end

function Fn.SetQuestOverlayState(holder, current, completed, all, maxV, showFill, showMark, fillColor, markColor)
    if not holder then
        return
    end
    if not maxV or maxV <= 0 or (not showFill and not showMark) then
        Fn.HideQuestOverlays(holder)
        return
    end
    local fc = fillColor or COLOR.questXPFill
    local mc = markColor or COLOR.questXPMark
    holder._questLayout = {
        current = current or 0,
        completed = completed or 0,
        all = all or 0,
        maxV = maxV,
        showFill = showFill and true or false,
        showMark = showMark and true or false,
        fr = fc[1], fg = fc[2], fb = fc[3], fa = fc[4] or 0.55,
        mr = mc[1], mg = mc[2], mb = mc[3],
    }
    Fn.ApplyStoredQuestOverlay(holder)
end

function Fn.GetWatchedFactionIDForQuests()
    if C_Reputation and C_Reputation.GetWatchedFactionData then
        local ok, data = pcall(C_Reputation.GetWatchedFactionData)
        if ok and type(data) == "table" and not Fn.ValueHidden(data) then
            ---@type any
            local fd = data
            if not Fn.ValueHidden(fd.factionID) then
                local id = tonumber(fd.factionID)
                if id and id > 0 then
                    return id
                end
            end
        end
    end
    if GetWatchedFactionInfo then
        local ok, _, _, _, _, _, factionID = pcall(GetWatchedFactionInfo)
        if ok and not Fn.ValueHidden(factionID) then
            local id = tonumber(factionID)
            if id and id > 0 then
                return id
            end
        end
    end
    local info = FBT.GetWatchedFaction and FBT:GetWatchedFaction()
    if info and not Fn.ValueHidden(info.factionID) and type(info.factionID) == "number" and info.factionID > 0 then
        return info.factionID
    end
    return 0
end

function Fn.QuestRewardXP(questID)
    if not questID or questID <= 0 then
        return 0
    end
    if GetQuestLogRewardXP then
        local ok, xp = pcall(GetQuestLogRewardXP, questID)
        if ok and type(xp) == "number" and not Fn.ValueHidden(xp) and xp > 0 then
            return xp
        end
    end
    local QL = C_QuestLog
    if QL then
        if QL.GetRewardXP then
            local ok, xp = pcall(QL.GetRewardXP, questID)
            if ok and type(xp) == "number" and not Fn.ValueHidden(xp) and xp > 0 then
                return xp
            end
        end
        if QL.GetQuestRewardXP then
            local ok, xp = pcall(QL.GetQuestRewardXP, questID)
            if ok and type(xp) == "number" and not Fn.ValueHidden(xp) and xp > 0 then
                return xp
            end
        end
    end
    return 0
end

function Fn.QuestIsComplete(questID, info)
    if info and info.isComplete then
        return true
    end
    if questID and C_QuestLog and C_QuestLog.IsComplete then
        local ok, complete = pcall(C_QuestLog.IsComplete, questID)
        if ok and not Fn.ValueHidden(complete) and complete then
            return true
        end
    end
    return false
end

function Fn.AddRepIfWatched(total, factionID, amount, watchedID)
    if Fn.ValueHidden(factionID) or Fn.ValueHidden(amount) then
        return total
    end
    local fid = tonumber(factionID)
    local amt = tonumber(amount)
    if fid == watchedID and amt and amt > 0 then
        return total + amt
    end
    return total
end

-- Sum reputation for the watched faction from a single quest (safe multi-API fallback).
-- When S.questScanBatch is true, SelectQuestLogEntry is deferred — caller restores once.
function Fn.QuestRewardRepForFaction(questID, questLogIndex, watchedID)
    if not watchedID or watchedID <= 0 or not questID or questID <= 0 then
        return 0
    end
    local total = 0
    local QL = C_QuestLog
    if QL and QL.GetQuestLogMajorFactionReputationRewards then
        local ok, rewards = pcall(QL.GetQuestLogMajorFactionReputationRewards, questID)
        if ok and type(rewards) == "table" then
            for i = 1, #rewards do
                local row = rewards[i]
                if type(row) == "table" then
                    total = Fn.AddRepIfWatched(
                        total,
                        row.factionID or row.FactionID,
                        row.rewardAmount or row.amount or row.reputation,
                        watchedID
                    )
                end
            end
        end
    end
    if total > 0 then
        return total
    end
    -- Traditional faction rewards via selected quest log entry.
    if GetNumQuestLogRewardFactions and GetQuestLogRewardFactionInfo and questLogIndex and SelectQuestLogEntry then
        pcall(SelectQuestLogEntry, questLogIndex)
        if S.questScanBatch then
            S.questScanDidSelect = true
        end
        local okN, n = pcall(GetNumQuestLogRewardFactions)
        if okN and not Fn.ValueHidden(n) and type(n) == "number" and n > 0 then
            for i = 1, n do
                local ok, a, b, c, d, e, f = pcall(GetQuestLogRewardFactionInfo, i)
                if ok then
                    -- Retail commonly returns (factionID, amount). Older layouts vary.
                    if type(a) == "number" and type(b) == "number" then
                        total = Fn.AddRepIfWatched(total, a, b, watchedID)
                    elseif type(b) == "number" and type(f) == "number" then
                        total = Fn.AddRepIfWatched(total, b, f, watchedID)
                    elseif type(a) == "number" and type(f) == "number" then
                        total = Fn.AddRepIfWatched(total, a, f, watchedID)
                    elseif type(c) == "number" and type(d) == "number" then
                        total = Fn.AddRepIfWatched(total, c, d, watchedID)
                    end
                end
            end
        end
        if not S.questScanBatch and S.questScanPrevSel and SelectQuestLogEntry then
            pcall(SelectQuestLogEntry, S.questScanPrevSel)
        end
    end
    return total
end

function Fn.ScanQuestLogPredictions()
    local pred = S.questPred
    if type(pred) ~= "table" then
        pred = {
            completedXP = 0,
            allXP = 0,
            completedRep = 0,
            allRep = 0,
            watchedFactionID = 0,
            scanAt = 0,
        }
        S.questPred = pred
    end
    local completedXP, allXP, completedRep, allRep, completedCount = 0, 0, 0, 0, 0
    local watchedID = Fn.GetWatchedFactionIDForQuests()
    -- One selection snapshot for the whole scan (avoids N restore round-trips).
    S.questScanBatch = true
    S.questScanDidSelect = false
    S.questScanPrevSel = nil
    if watchedID > 0 and GetQuestLogSelection then
        local okSel, sel = pcall(GetQuestLogSelection)
        if okSel and type(sel) == "number" and not Fn.ValueHidden(sel) then
            S.questScanPrevSel = sel
        end
    end

    -- Prefer centralized XiusCore QuestCache (single coalesced scan across all Xius addons).
    local questSnap
    if _G.XiusCore and _G.XiusCore.UseService then
        local qc = S.questCache
        if qc == nil then
            qc = _G.XiusCore:UseService("QuestCache") or false
            S.questCache = qc
        end
        questSnap = qc and qc.Get and qc:Get() or nil
    end

    if questSnap and type(questSnap.entries) == "table" then
        local entries = questSnap.entries
        for k = 1, #entries do
            local row = entries[k]
            local questID = row and tonumber(row.questID) or 0
            if questID > 0 then
                local xp = Fn.QuestRewardXP(questID)
                local rep = 0
                if watchedID > 0 then
                    rep = Fn.QuestRewardRepForFaction(questID, row.index, watchedID)
                end
                allXP = allXP + xp
                allRep = allRep + rep
                if row.isComplete then
                    completedXP = completedXP + xp
                    completedRep = completedRep + rep
                    if xp > 0 then
                        completedCount = completedCount + 1
                    end
                end
            end
        end
    else
        local QL = C_QuestLog
        local num = 0
        if QL and QL.GetNumQuestLogEntries then
            local ok, n = pcall(QL.GetNumQuestLogEntries)
            if ok and type(n) == "number" and not Fn.ValueHidden(n) then
                num = n
            end
        end
        for i = 1, num do
            local info
            if QL and QL.GetInfo then
                local ok, row = pcall(QL.GetInfo, i)
                if ok and type(row) == "table" and not Fn.ValueHidden(row) then
                    info = row
                end
            end
            if info and not info.isHeader and not info.isHidden then
                local questID = tonumber(info.questID) or 0
                if questID > 0 then
                    local xp = Fn.QuestRewardXP(questID)
                    local rep = 0
                    if watchedID > 0 then
                        rep = Fn.QuestRewardRepForFaction(questID, i, watchedID)
                    end
                    allXP = allXP + xp
                    allRep = allRep + rep
                    if Fn.QuestIsComplete(questID, info) then
                        completedXP = completedXP + xp
                        completedRep = completedRep + rep
                        if xp > 0 then
                            completedCount = completedCount + 1
                        end
                    end
                end
            end
        end
    end
    if S.questScanDidSelect and S.questScanPrevSel and SelectQuestLogEntry then
        pcall(SelectQuestLogEntry, S.questScanPrevSel)
    end
    S.questScanBatch = false
    S.questScanDidSelect = false
    S.questScanPrevSel = nil
    pred.completedXP = completedXP
    pred.completedCount = completedCount
    pred.allXP = allXP
    pred.completedRep = completedRep
    pred.allRep = allRep
    pred.watchedFactionID = watchedID
    pred.scanAt = GetTime()
    return pred
end

function Fn.QueueQuestPredictionScan(forceImmediate)
    if forceImmediate then
        S.questPredQueued = false
        Fn.ScanQuestLogPredictions()
        if FBT.UpdateQuestPredictionOverlays then
            FBT:UpdateQuestPredictionOverlays()
        end
        return
    end
    if S.questPredQueued then
        return
    end
    S.questPredQueued = true
    if C_Timer and C_Timer.After then
        C_Timer.After(0.15, function()
            S.questPredQueued = false
            Fn.ScanQuestLogPredictions()
            if FBT.UpdateQuestPredictionOverlays then
                FBT:UpdateQuestPredictionOverlays()
            end
        end)
    else
        S.questPredQueued = false
        Fn.ScanQuestLogPredictions()
        if FBT.UpdateQuestPredictionOverlays then
            FBT:UpdateQuestPredictionOverlays()
        end
    end
end

function Fn.SetStatusBar(bar, minV, maxV, value, r, g, b)
    if bar._min ~= minV or bar._max ~= maxV then
        bar._min = minV
        bar._max = maxV
        bar:SetMinMaxValues(minV, maxV)
    end
    if bar._val ~= value then
        bar._val = value
        bar:SetValue(value)
    end
    if bar._r ~= r or bar._g ~= g or bar._b ~= b then
        bar._r, bar._g, bar._b = r, g, b
        bar:SetStatusBarColor(r, g, b, 1)
    end
end

function Fn.MakeStat(parent)
    local f = CreateFrame("Frame", nil, parent)
    -- Never clip label/value glyphs inside the cell; height includes top/bottom insets.
    if f.SetClipsChildren then
        f:SetClipsChildren(false)
    end
    local label = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    label:SetPoint("TOPLEFT", 0, -Fn.StatCellTopInset())
    label:SetJustifyH("LEFT")
    label:SetJustifyV("TOP")
    label:SetWordWrap(false)
    if label.SetNonSpaceWrap then
        label:SetNonSpaceWrap(false)
    end
    if label.SetMaxLines then
        label:SetMaxLines(1)
    end
    label:SetTextColor(COLOR.label[1], COLOR.label[2], COLOR.label[3], 1)
    Fn.SetFont(label, GameFontNormalSmall, Fn.StatLabelSize())
    local value = f:CreateFontString(nil, "OVERLAY")
    value:SetPoint("TOPLEFT", label, "BOTTOMLEFT", 0, -Fn.StatInnerGap())
    value:SetJustifyH("LEFT")
    value:SetJustifyV("TOP")
    value:SetWordWrap(false)
    if value.SetNonSpaceWrap then
        value:SetNonSpaceWrap(false)
    end
    if value.SetMaxLines then
        value:SetMaxLines(1)
    end
    Fn.SetFont(value, GameFontHighlightSmall, Fn.StatValueSize(), "OUTLINE")
    value:SetTextColor(COLOR.value[1], COLOR.value[2], COLOR.value[3], 1)
    f.label = label
    f.value = value
    f:SetHeight(Fn.StatCellHeight())
    return f
end

function Fn.ApplyDrawerTextMetrics()
    if not ui.stats then
        return
    end
    local labelSize = Fn.StatLabelSize()
    local valueSize = Fn.StatValueSize()
    local gap = Fn.StatInnerGap()
    local topInset = Fn.StatCellTopInset()
    local cellH = topInset + labelSize + gap + valueSize + Fn.StatCellBottomInset()
    local stats = Fn.CollectStatWidgets()
    for i = 1, #stats do
        local stat = stats[i]
        if stat and stat.label and stat.value then
            if stat.SetClipsChildren then
                stat:SetClipsChildren(false)
            end
            Fn.SetFont(stat.label, GameFontNormalSmall, labelSize)
            Fn.SetFont(stat.value, GameFontHighlightSmall, valueSize, "OUTLINE")
            stat.label:ClearAllPoints()
            stat.label:SetPoint("TOPLEFT", 0, -topInset)
            stat.value:ClearAllPoints()
            stat.value:SetPoint("TOPLEFT", stat.label, "BOTTOMLEFT", 0, -gap)
            local measured = Fn.MeasureStatCellHeight(stat)
            if measured > cellH then
                cellH = measured
            end
            stat:SetHeight(measured)
        end
    end
    S.statCellHeight = cellH
    local ctrlH = Fn.DrawerControlRowHeight()
    S.controlRowHeight = ctrlH
    if ui.resetBtn then
        ui.resetBtn:SetHeight(ctrlH)
        local resetText = ui.resetBtnText or ui.resetBtn.text
        if resetText then
            Fn.SetFont(resetText, GameFontNormalSmall, valueSize)
        end
    end
    if ui.settingsBtn then
        ui.settingsBtn:SetSize(ctrlH, ctrlH)
        ui.settingsBtn:ClearAllPoints()
        if ui.resetBtn then
            ui.settingsBtn:SetPoint("LEFT", ui.resetBtn, "RIGHT", 4, 0)
        end
    end
    if ui.grid and ui.resetBtn then
        ui.grid:ClearAllPoints()
        -- Breathing room so Row 1 uppercase headers are not flush under Reset / gear.
        ui.grid:SetPoint("TOPLEFT", ui.resetBtn, "BOTTOMLEFT", 0, -Fn.DrawerCtrlGap())
        ui.grid:SetPoint("BOTTOMRIGHT", ui.stats, "BOTTOMRIGHT", 0, C.DRAWER_BOTTOM_PAD)
    end
    if ui.statCols then
        local pairGap = Fn.StatPairGap()
        for i = 1, #ui.statCols do
            local col = ui.statCols[i]
            if col then
                if col.SetClipsChildren then
                    col:SetClipsChildren(false)
                end
                col:SetHeight(cellH * 2 + pairGap)
            end
        end
    end
    ui.gridLayoutWidth = nil
    Fn.LayoutStatsGrid()
end

function Fn.SetStat(stat, label, value, shown, color)
    local wantShown = shown and true or false
    if stat._shown ~= wantShown then
        stat._shown = wantShown
        ui.statsVisibilityDirty = true
    end
    if not wantShown then
        if stat:IsShown() then
            stat:Hide()
        end
        return
    end
    if stat._label ~= label then
        stat._label = label
        stat.label:SetText(label)
    end
    if stat._value ~= value then
        stat._value = value
        stat.value:SetText(value)
    end
    local r, g, b = COLOR.value[1], COLOR.value[2], COLOR.value[3]
    if color then
        r, g, b = color[1], color[2], color[3]
    end
    if stat._r ~= r or stat._g ~= g or stat._b ~= b then
        stat._r, stat._g, stat._b = r, g, b
        stat.value:SetTextColor(r, g, b, 1)
    end
    if not stat:IsShown() then
        stat:Show()
    end
end

function FBT:ResolveGrowthDirection(useLivePosition)
    local mode = self.db and self.db.growthDirection or "AUTO"
    if mode == "UP" or mode == "DOWN" then
        return mode
    end
    -- After a real drag, layout coords are valid. On restore/login they are
    -- not: CreateFrame defaults to CENTER, so GetCenter would pin AUTO to
    -- the middle of the screen until the lock checkbox reapplied saved points.
    if useLivePosition and ui.card then
        local _, centerY = ui.card:GetCenter()
        local screenH = GetScreenHeight()
        if not Fn.ValueHidden(centerY) and not Fn.ValueHidden(screenH) and type(centerY) == "number" and type(screenH) == "number" then
            if centerY < (screenH * 0.5) then
                return "UP"
            end
            return "DOWN"
        end
    end
    local point = self.db and self.db.point
    if type(point) == "string" then
        if string.find(point, "BOTTOM", 1, true) then
            return "UP"
        end
        if string.find(point, "TOP", 1, true) then
            return "DOWN"
        end
    end
    return "UP"
end

-- reanchorCard: true after a real drag (layout coords are valid).
-- false when restoring saved points so stale GetLeft/GetCenter cannot
-- overwrite the saved UIParent anchor (the /reload center-screen bug).
function FBT:UpdateFrameOrientation(resolvedDirection, reanchorCard)
    local card = ui.card
    local header = ui.header
    local stats = ui.stats
    if not card or not header or not stats then
        return
    end
    if Fn.IsIslandMode() then
        -- Island always drops the drawer downward from a TOP-centered pill.
        resolvedDirection = "DOWN"
        ui.growUp = false
        ui.resolvedDirection = "DOWN"
        if reanchorCard then
            Fn.SnapIslandTopAnchor()
        end
        -- While morphing / expanded, keep content pinned to fullWidth (no stretch reflow).
        if ui.islandAnimActive or (ui.islandMorph or 0) > 0.02 then
            Fn.PinIslandExpandedContent()
            if stats:GetParent() == card then
                Fn.LayoutStatsGrid()
            end
            return
        end
    else
        resolvedDirection = resolvedDirection or self:ResolveGrowthDirection(reanchorCard and true or false)
        if resolvedDirection == "AUTO" then
            resolvedDirection = self:ResolveGrowthDirection(reanchorCard and true or false)
        end
        ui.growUp = (resolvedDirection == "UP")
        ui.resolvedDirection = resolvedDirection
    end

    if reanchorCard then
        if Fn.InCombatLocked() then
            S.pendingLayout = true
        else
            local left, right, top, bottom = card:GetLeft(), card:GetRight(), card:GetTop(), card:GetBottom()
            if Fn.ValueHidden(left) or Fn.ValueHidden(right) or Fn.ValueHidden(top) or Fn.ValueHidden(bottom) then
                S.pendingLayout = true
            elseif left and right and top and bottom then
                local currentCenterX = (left + right) / 2
                card:ClearAllPoints()
                if ui.growUp then
                    card:SetPoint("BOTTOM", UIParent, "BOTTOMLEFT", currentCenterX, bottom)
                else
                    card:SetPoint("TOP", UIParent, "BOTTOMLEFT", currentCenterX, top)
                end
            end
        end
    end

    -- When stats live on the separate panel, never re-anchor them to the card.
    -- RestoreCardPosition / login /reload used to do that and piled every
    -- metric onto the collapsed XP bar while leaving the panel empty.
    local statsOnCard = (not Fn.IsSeparateStatsMode()) and stats:GetParent() == card
    local pad = Fn.CardPad()
    local headerH = math.max(10, Fn.CardCollapsedHeight() - pad * 2)
    S.HEADER_H = headerH
    if header then
        header:SetHeight(headerH)
    end

    header:ClearAllPoints()
    if statsOnCard then
        stats:ClearAllPoints()
        stats:SetHeight(S.drawerBodyHeight or C.STATS_EXTRA)
    end
    -- Header inset from the card border; drawer opens just past it.
    local drawerGap = 2
    if ui.growUp then
        header:SetPoint("BOTTOMLEFT", card, "BOTTOMLEFT", pad + 1, pad)
        header:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", -(pad + 1), pad)
        if statsOnCard then
            stats:SetPoint("BOTTOMLEFT", header, "TOPLEFT", 0, drawerGap)
            stats:SetPoint("BOTTOMRIGHT", header, "TOPRIGHT", 0, drawerGap)
        end
    else
        header:SetPoint("TOPLEFT", card, "TOPLEFT", pad + 1, -pad)
        header:SetPoint("TOPRIGHT", card, "TOPRIGHT", -(pad + 1), -pad)
        if statsOnCard then
            stats:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 0, -drawerGap)
            stats:SetPoint("TOPRIGHT", header, "BOTTOMRIGHT", 0, -drawerGap)
        end
    end

    if ui.badge then
        ui.badge:ClearAllPoints()
        ui.badge:SetPoint("LEFT", header, "LEFT", 0, 0)
        if Fn.IsIslandPill() then
            ui.badge:Hide()
        elseif ui.badgeIsRep then
            ui.badge:Show()
        end
    end
    if Fn.IsIslandPill() then
        if ui.barColumn then
            ui.barColumn:ClearAllPoints()
            ui.barColumn:SetPoint("TOPLEFT", header, "TOPLEFT", 0, 0)
            ui.barColumn:SetPoint("BOTTOMRIGHT", header, "BOTTOMRIGHT", 0, 0)
        end
    else
        Fn.ApplyBadgeChromeLayout()
        if ui.badgeIsRep and ui.levelText and ui.levelText.GetText then
            Fn.FitBadgeStandingText(ui.levelText:GetText())
        end
    end
    if ui.grip then
        ui.grip:ClearAllPoints()
        ui.grip:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", 0, 0)
    end
    if statsOnCard then
        Fn.LayoutStatsGrid()
    end
end

function Fn.EnsureSeparateStatsAnchored()
    if not Fn.IsSeparateStatsMode() then
        return
    end
    if ui.panel and ui.stats and ui.stats:GetParent() == ui.panel and ui.panel:IsShown() then
        return
    end
    if FBT.ApplyStatsDisplayMode then
        FBT:ApplyStatsDisplayMode()
    end
end

function Fn.SavePosition()
    local db, card = FBT.db, ui.card
    if not db or not card then
        return
    end
    local point, _, relativePoint, x, y = card:GetPoint(1)
    if Fn.ValueHidden(point) then
        point = nil
    end
    if Fn.ValueHidden(relativePoint) then
        relativePoint = nil
    end
    db.point = point or "BOTTOM"
    db.relativePoint = relativePoint or "BOTTOMLEFT"
    db.x = Fn.PublicNumber(x, db.x or 0)
    db.y = Fn.PublicNumber(y, db.y or 0)
    if card.SetDontSavePosition then
        pcall(card.SetDontSavePosition, card, true)
    end
    if card.SetUserPlaced then
        pcall(card.SetUserPlaced, card, false)
    end
    -- Never overwrite the configured full width with island pill / mid-morph sizes.
    if not Fn.IsIslandMode() then
        db.width = math.max(C.MIN_WIDTH, Fn.Round(Fn.PublicNumber(card:GetWidth(), db.width or C.MIN_WIDTH)))
    end
end

function Fn.SavePanelPosition()
    local db, panel = FBT.db, ui.panel
    if not db or not panel then
        return
    end
    local point, _, relativePoint, x, y = panel:GetPoint(1)
    if Fn.ValueHidden(point) then
        point = nil
    end
    if Fn.ValueHidden(relativePoint) then
        relativePoint = nil
    end
    db.panelPoint = point or "CENTER"
    db.panelRelativePoint = relativePoint or "CENTER"
    db.panelX = Fn.PublicNumber(x, db.panelX or 0)
    db.panelY = Fn.PublicNumber(y, db.panelY or 0)
    if panel.SetDontSavePosition then
        pcall(panel.SetDontSavePosition, panel, true)
    end
    if panel.SetUserPlaced then
        pcall(panel.SetUserPlaced, panel, false)
    end
    db.panelWidth = math.max(C.PANEL_MIN_WIDTH, Fn.Round(Fn.PublicNumber(panel:GetWidth(), db.panelWidth or C.PANEL_MIN_WIDTH)))
end

function FBT:NudgePanelClearOfOptions()
    if not Fn.IsSeparateStatsMode() or not ui.panel or not ui.panel:IsShown() or not self.db or self.db.panelLocked then
        return
    end
    -- XiusCore settings frame (legacy global name still used by XiusUISettingsLib).
    local window = _G.XiusCoreSettingsLibFrame or _G.XiusUISettingsLibFrame
    if not (window and window.IsShown and window:IsShown()) then
        window = _G.XiusUIOptionsFrame
    end
    if not (window and window.IsShown and window:IsShown()) then
        return
    end
    local pLeft, pRight = ui.panel:GetLeft(), ui.panel:GetRight()
    local pBottom, pTop = ui.panel:GetBottom(), ui.panel:GetTop()
    local wLeft, wRight = window:GetLeft(), window:GetRight()
    local wBottom, wTop = window:GetBottom(), window:GetTop()
    if not pLeft or not pRight or not wLeft or not wRight or Fn.ValueHidden(pLeft) or Fn.ValueHidden(pRight) or Fn.ValueHidden(wLeft) or Fn.ValueHidden(wRight) or Fn.ValueHidden(pTop) or Fn.ValueHidden(wTop) or Fn.ValueHidden(pBottom) or Fn.ValueHidden(wBottom) then
        return
    end
    local overlaps = pLeft < wRight and pRight > wLeft and pBottom < wTop and pTop > wBottom
    if not overlaps then
        return
    end
    local screenW = Fn.PublicNumber(GetScreenWidth(), 0)
    local width = Fn.PublicNumber(ui.panel:GetWidth(), C.PANEL_WIDTH)
    local x = wRight + 12
    if screenW > 0 and (x + width) > (screenW - 8) then
        x = wLeft - width - 12
    end
    ui.panel:ClearAllPoints()
    ui.panel:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x, wTop)
    Fn.SavePanelPosition()
end

local VALID_POINTS = {
    TOPLEFT = true, TOP = true, TOPRIGHT = true,
    LEFT = true, CENTER = true, RIGHT = true,
    BOTTOMLEFT = true, BOTTOM = true, BOTTOMRIGHT = true,
}

function FBT:RestoreCardPosition()
    if Fn.InCombatLocked() then
        S.pendingLayout = true
        return
    end
    local db = self.db or XiusXPRepTrackerDB
    local card = ui.card
    if not db or not card or not db.point then
        return
    end
    local point = db.point
    local relativePoint = db.relativePoint or point
    if not VALID_POINTS[point] or not VALID_POINTS[relativePoint] then
        point = self.defaults.point
        relativePoint = self.defaults.relativePoint
        db.point = point
        db.relativePoint = relativePoint
    end
    local x = type(db.x) == "number" and db.x or 0
    local y = type(db.y) == "number" and db.y or 0
    db.x = x
    db.y = y
    card:ClearAllPoints()
    card:SetPoint(point, UIParent, relativePoint, x, y)
    if Fn.IsIslandMode() then
        Fn.SnapIslandTopAnchor()
        local width = Fn.DesiredCardWidth()
        card:SetWidth(width)
        ui.currentWidth = width
        ui.targetWidth = width
    else
        card:SetWidth(math.max(C.MIN_WIDTH, Fn.Clamp(db.width or C.CARD_WIDTH, C.MIN_WIDTH, C.MAX_WIDTH)))
        ui.targetWidth = nil
        ui.currentWidth = nil
    end
    self:UpdateFrameOrientation(self:ResolveGrowthDirection(false), false)
end

function FBT:RestorePanelPosition()
    if Fn.InCombatLocked() then
        S.pendingLayout = true
        return
    end
    local db = self.db or XiusXPRepTrackerDB
    local panel = ui.panel
    if not db or not panel then
        return
    end
    local point = db.panelPoint or self.defaults.panelPoint
    local relativePoint = db.panelRelativePoint or point
    if not VALID_POINTS[point] or not VALID_POINTS[relativePoint] then
        point = self.defaults.panelPoint
        relativePoint = self.defaults.panelRelativePoint
        db.panelPoint = point
        db.panelRelativePoint = relativePoint
    end
    local x = type(db.panelX) == "number" and db.panelX or 0
    local y = type(db.panelY) == "number" and db.panelY or 0
    db.panelX = x
    db.panelY = y
    panel:ClearAllPoints()
    panel:SetPoint(point, UIParent, relativePoint, x, y)
    panel:SetWidth(Fn.Clamp(db.panelWidth or C.PANEL_WIDTH, C.PANEL_MIN_WIDTH, C.PANEL_MAX_WIDTH))
    panel:SetHeight(C.PANEL_HEIGHT)
    Fn.LayoutStatsGrid()
end

function Fn.CollectStatWidgets()
    if ui.allStats then
        return ui.allStats
    end
    ui.allStats = {
        ui.statSessionXP, ui.statSessionTime,
        ui.statRested, ui.statTTL,
        ui.statOverallTTL,
        ui.statXPHour, ui.statKTL,
        ui.statQTL, ui.statRepSess,
        ui.statGoldHour, ui.statGoldSess,
        ui.statRepHour, ui.statNextRank,
        ui.statTimeLevel, ui.statTimePlayed,
    }
    return ui.allStats
end

function Fn.LayoutStatsGrid()
    local host = ui.statsHost or ui.card
    local grid, cols = ui.grid, ui.statCols
    if not host or not grid or not cols then
        return
    end
    local availWidth = math.max(1, Fn.PublicNumber(host:GetWidth(), C.MIN_WIDTH) - (C.LEFT_MARGIN + C.RIGHT_MARGIN))
    local compact = (ui.panel and host == ui.panel) or Fn.IsSeparateStatsMode()
    local repMode = ui.repModeGrid and true or false
    local stats = Fn.CollectStatWidgets()
    local visibleBits = 0
    for i = 1, #stats do
        if stats[i] and stats[i]._shown ~= false then
            visibleBits = visibleBits + (2 ^ (i - 1))
        end
    end
    local cellH = Fn.StatCellHeight()
    local ctrlH = S.controlRowHeight or Fn.DrawerControlRowHeight()
    local layoutKey = availWidth + (compact and 100000 or 0) + (repMode and 200000 or 0) + visibleBits
        + (Fn.BarTextSize() * 1000000) + (cellH * 1000)
    if ui.gridLayoutWidth and math.abs(ui.gridLayoutWidth - layoutKey) < 0.25 then
        return
    end
    ui.gridLayoutWidth = layoutKey

    if compact then
        local visibleCount = 0
        for i = 1, #stats do
            if stats[i] and stats[i]._shown ~= false then
                visibleCount = visibleCount + 1
            end
        end
        -- Pack left-to-right with only as many columns as visible stats need.
        local colCount = math.max(1, math.min(C.PANEL_COLUMNS, math.max(1, visibleCount)))
        local colWidth = availWidth / colCount
        local textWidth = math.max(8, colWidth - 4)
        local rowHeight = cellH + 2
        for i = 1, #cols do
            if cols[i] then
                cols[i]:Hide()
            end
        end
        local visIdx = 0
        local maxRow = 0
        for i = 1, #stats do
            local stat = stats[i]
            if stat then
                stat:SetParent(grid)
                stat:ClearAllPoints()
                stat:SetWidth(textWidth)
                local thisH = Fn.MeasureStatCellHeight(stat)
                stat:SetHeight(thisH)
                stat.label:SetWidth(textWidth)
                stat.value:SetWidth(textWidth)
                if stat._shown ~= false then
                    local col = visIdx % colCount
                    local row = math.floor(visIdx / colCount)
                    local x = col * colWidth
                    local y = -row * rowHeight
                    stat:SetPoint("TOPLEFT", grid, "TOPLEFT", x, y)
                    if row > maxRow then
                        maxRow = row
                    end
                    visIdx = visIdx + 1
                else
                    stat:SetPoint("TOPLEFT", grid, "TOPLEFT", 0, 0)
                end
            end
        end
        local rowsUsed = (visibleCount > 0) and (maxRow + 1) or 1
        local gridH = rowsUsed * rowHeight
        local bodyH = ctrlH + Fn.DrawerCtrlGap() + gridH + C.DRAWER_BOTTOM_PAD
        S.drawerBodyHeight = bodyH
        if ui.panel then
            ui.panel:SetHeight(math.max(bodyH + 28, 96))
        end
        return
    end

    local activeCols
    if repMode then
        activeCols = 5
        cols[1].statTop, cols[1].statBottom = ui.statRepSess, ui.statRepHour
        cols[2].statTop, cols[2].statBottom = ui.statSessionXP, ui.statXPHour
        cols[3].statTop, cols[3].statBottom = ui.statQTL, ui.statNextRank
        cols[4].statTop, cols[4].statBottom = ui.statGoldSess, ui.statGoldHour
        cols[5].statTop, cols[5].statBottom = ui.statSessionTime, ui.statTimePlayed
        cols[6].statTop, cols[6].statBottom = nil, nil
        cols[7].statTop, cols[7].statBottom = nil, nil
        cols[8].statTop, cols[8].statBottom = nil, nil
    else
        cols[1].statTop, cols[1].statBottom = ui.statSessionXP, ui.statSessionTime
        cols[2].statTop, cols[2].statBottom = ui.statRested, ui.statTTL
        cols[3].statTop, cols[3].statBottom = ui.statXPHour, ui.statKTL
        cols[4].statTop, cols[4].statBottom = ui.statQTL, ui.statRepSess
        cols[5].statTop, cols[5].statBottom = ui.statGoldHour, ui.statGoldSess
        cols[6].statTop, cols[6].statBottom = ui.statRepHour, ui.statNextRank
        cols[7].statTop, cols[7].statBottom = ui.statTimeLevel, ui.statTimePlayed
        cols[8].statTop, cols[8].statBottom = ui.statOverallTTL, nil
        activeCols = C.NUM_COLUMNS
        if cols[8] and cols[8].statTop and cols[8].statTop._shown == false and not cols[8].statBottom then
            activeCols = C.NUM_COLUMNS - 1
        end
    end
    -- Pack only columns that still have at least one visible stat so toggling
    -- options never leaves empty gaps across the drawer.
    local packed = {}
    for i = 1, activeCols do
        local col = cols[i]
        if col then
            local topStat = col.statTop
            local bottomStat = col.statBottom
            local topShown = topStat and topStat._shown ~= false
            local bottomShown = bottomStat and bottomStat._shown ~= false
            if topShown or bottomShown then
                packed[#packed + 1] = col
            else
                col:Hide()
            end
        end
    end
    for i = activeCols + 1, C.NUM_COLUMNS do
        if cols[i] then
            cols[i]:Hide()
        end
    end
    local packedCount = math.max(1, #packed)
    local colWidth = availWidth / packedCount
    local textWidth = math.max(8, colWidth - 6)
    local tallest = cellH
    local layoutPad = Fn.LayoutPad()
    local pairGap = Fn.StatPairGap()
    for i = 1, #packed do
        local col = packed[i]
        col:Show()
        local x = (C.LEFT_MARGIN - layoutPad) + ((i - 1) * colWidth)
        local topStat = col.statTop
        local bottomStat = col.statBottom
        local topShown = topStat and topStat._shown ~= false
        local bottomShown = bottomStat and bottomStat._shown ~= false
        local topH = topShown and Fn.MeasureStatCellHeight(topStat) or 0
        local bottomH = bottomShown and Fn.MeasureStatCellHeight(bottomStat) or 0
        local colH = 0
        if topShown then
            topStat:SetHeight(topH)
            colH = colH + topH
        end
        if bottomShown then
            bottomStat:SetHeight(bottomH)
            if colH > 0 then
                colH = colH + pairGap
            end
            colH = colH + bottomH
        end
        if colH > tallest then
            tallest = colH
        end
        if col.SetClipsChildren then
            col:SetClipsChildren(false)
        end
        col:ClearAllPoints()
        col:SetPoint("TOPLEFT", grid, "TOPLEFT", x, 0)
        col:SetSize(textWidth, math.max(1, colH))
        if topStat then
            if topStat.SetClipsChildren then
                topStat:SetClipsChildren(false)
            end
            topStat:SetParent(col)
            topStat:ClearAllPoints()
            topStat:SetPoint("TOPLEFT", col, "TOPLEFT", 0, 0)
            topStat:SetPoint("RIGHT", col, "RIGHT", 0, 0)
            topStat:SetWidth(textWidth)
            topStat.label:SetWidth(textWidth)
            topStat.value:SetWidth(textWidth)
        end
        if bottomStat then
            if bottomStat.SetClipsChildren then
                bottomStat:SetClipsChildren(false)
            end
            bottomStat:SetParent(col)
            bottomStat:ClearAllPoints()
            if topShown then
                bottomStat:SetPoint("TOPLEFT", topStat, "BOTTOMLEFT", 0, -pairGap)
            else
                bottomStat:SetPoint("TOPLEFT", col, "TOPLEFT", 0, 0)
            end
            bottomStat:SetPoint("RIGHT", col, "RIGHT", 0, 0)
            bottomStat:SetWidth(textWidth)
            bottomStat.label:SetWidth(textWidth)
            bottomStat.value:SetWidth(textWidth)
        end
    end
    -- Size the expanded drawer to visible rows only — no empty black strip below.
    S.drawerBodyHeight = ctrlH + Fn.DrawerCtrlGap() + tallest + C.DRAWER_BOTTOM_PAD
    if ui.stats and ui.stats:GetParent() == ui.card then
        ui.stats:SetHeight(S.drawerBodyHeight)
        if Fn.IsIslandMode() then
            -- Island morph owns outer height; only refresh pinned content metrics.
            if ui.islandAnimActive or (ui.islandMorph or 0) > 0.02 then
                Fn.PinIslandExpandedContent()
            end
        elseif ui.expanded then
            local want = Fn.CardExpandedHeight()
            if math.abs((ui.currentHeight or 0) - want) > 0.5 then
                ui.targetHeight = want
                ui.currentHeight = want
                ui.card:SetHeight(want)
            end
        end
    end
end

function Fn.SetStatsInteractive(enabled)
    if ui.statsInteractive == enabled then
        return
    end
    ui.statsInteractive = enabled
    if ui.resetBtn then
        ui.resetBtn:EnableMouse(enabled)
    end
    if ui.settingsBtn then
        ui.settingsBtn:EnableMouse(enabled)
    end
    if ui.statOverallTTL then
        ui.statOverallTTL:EnableMouse(enabled)
    end
end

function Fn.IsOverStatsButton()
    if not ui.statsInteractive then
        return false
    end
    if ui.resetBtn and Fn.FrameIsMouseOver(ui.resetBtn) then
        return true
    end
    if ui.settingsBtn and Fn.FrameIsMouseOver(ui.settingsBtn) then
        return true
    end
    return false
end

function Fn.ShouldShowEmbeddedStats()
    if Fn.IsSeparateStatsMode() then
        return false
    end
    return ui.expanded or (ui.stats and ui.stats:IsShown() and (ui.stats:GetAlpha() or 0) > 0.02)
end

function Fn.AnimOnUpdate(self, elapsed)
    if Fn.ValueHidden(elapsed) or type(elapsed) ~= "number" then
        return
    end
    if ui.moving and IsMouseButtonDown and not IsMouseButtonDown("LeftButton") then
        Fn.OnCardDragStop()
    end

    if ui.sizing then
        if not IsMouseButtonDown("LeftButton") then
            ui.sizing = false
            Fn.SavePosition()
        else
            local x = GetCursorPosition()
            if Fn.ValueHidden(x) then
                return
            end
            local width = Fn.Clamp(ui.sizeStartW + ((x - ui.sizeStartX) / ui.sizeScale), C.MIN_WIDTH, C.MAX_WIDTH)
            self:SetWidth(width)
            FBT.db.width = math.max(C.MIN_WIDTH, Fn.Round(width))
            -- Anchors stretch the bars. Pixel-width overlays need a live re-layout.
            if FBT.UpdateRestedOverlay then
                FBT:UpdateRestedOverlay()
            end
            if FBT.UpdateQuestPredictionOverlays then
                FBT:UpdateQuestPredictionOverlays()
            end
        end
    end

    if Fn.IsSeparateStatsMode() then
        -- Stats live on the separate panel; only collapse the XP/rep card.
        ui.currentHeight = Fn.CardCollapsedHeight()
        ui.targetHeight = Fn.CardCollapsedHeight()
        self:SetHeight(Fn.CardCollapsedHeight())
        if not ui.sizing and not ui.moving then
            self:SetScript("OnUpdate", nil)
        end
        return
    end

    -- Dynamic Island: only run OnUpdate while morphing or dragging/resizing.
    if Fn.IsIslandMode() then
        if not ui.islandAnimActive then
            if not ui.sizing and not ui.moving then
                self:SetScript("OnUpdate", nil)
            end
            return
        end
        local duration = ui.islandAnimDuration or C.ISLAND_EXPAND_DUR
        if duration < 0.01 then
            duration = 0.01
        end
        ui.islandAnimElapsed = (ui.islandAnimElapsed or 0) + (elapsed or 0)
        local t = Fn.Clamp(ui.islandAnimElapsed / duration, 0, 1)
        local eased = Fn.CubicEaseOut(t)
        local from = ui.islandMorphFrom or 0
        local to = ui.islandMorphTarget or 0
        local morph = from + (to - from) * eased
        local expanding = to > from
        Fn.ApplyIslandMorphVisual(morph, expanding)
        if t >= 1 then
            ui.islandMorph = to
            ui.islandAnimActive = false
            ui.islandAnimElapsed = 0
            Fn.SetIslandClips(false)
            if to <= 0 then
                ui.expanded = false
                Fn.ApplyIslandMorphVisual(0, false)
                if FBT.UpdateFrameOrientation then
                    FBT:UpdateFrameOrientation(false, false)
                end
                if FBT.RefreshHeader then
                    FBT:RefreshHeader()
                end
            else
                ui.expanded = true
                Fn.ApplyIslandMorphVisual(1, true)
                Fn.SetStatsInteractive(true)
                if FBT.RefreshStats then
                    FBT:RefreshStats()
                end
            end
            if (not ui.sizing) and (not ui.moving) then
                self:SetScript("OnUpdate", nil)
            end
        end
        return
    end

    local factor = math.min(1, (elapsed or 0) * C.ANIM_SPEED)
    local current = ui.currentHeight
    local target = ui.targetHeight
    if type(current) ~= "number" then
        current = Fn.CardCollapsedHeight()
        ui.currentHeight = current
    end
    if type(target) ~= "number" then
        target = current
        ui.targetHeight = target
    end
    if math.abs(target - current) <= 0.35 then
        ui.currentHeight = target
        self:SetHeight(target)
    else
        ui.currentHeight = current + (target - current) * factor
        self:SetHeight(ui.currentHeight)
    end

    if ui.targetWidth then
        local cw = ui.currentWidth or Fn.PublicNumber(self:GetWidth(), ui.targetWidth)
        local tw = ui.targetWidth
        if math.abs(tw - cw) <= 0.5 then
            ui.currentWidth = tw
            self:SetWidth(tw)
        else
            ui.currentWidth = cw + (tw - cw) * factor
            self:SetWidth(ui.currentWidth)
        end
    end

    local drawerH = math.max(1, S.drawerBodyHeight or C.STATS_EXTRA)
    local progress = Fn.Clamp((ui.currentHeight - Fn.CardCollapsedHeight()) / drawerH, 0, 1)
    if ui.stats then
        ui.stats:SetAlpha(progress)
        if progress <= 0.02 then
            if ui.stats:IsShown() then
                ui.stats:Hide()
            end
            Fn.SetStatsInteractive(false)
        else
            if not ui.stats:IsShown() then
                ui.stats:Show()
            end
            Fn.SetStatsInteractive(progress > 0.65)
        end
    end

    local heightDone = math.abs(ui.currentHeight - ui.targetHeight) <= 0.35
    local widthDone = (not ui.targetWidth) or math.abs((ui.currentWidth or ui.targetWidth) - ui.targetWidth) <= 0.5
    if (not ui.sizing) and (not ui.moving) and heightDone and widthDone then
        ui.currentHeight = ui.targetHeight
        self:SetHeight(ui.targetHeight)
        if ui.targetWidth then
            ui.currentWidth = ui.targetWidth
            self:SetWidth(ui.targetWidth)
        end
        self:SetScript("OnUpdate", nil)
    end
end

function Fn.PanelOnUpdate(self, elapsed)
    if ui.panelMoving and IsMouseButtonDown and not IsMouseButtonDown("LeftButton") then
        Fn.OnPanelDragStop()
    end
    if not ui.panelSizing then
        if not ui.panelMoving then
            self:SetScript("OnUpdate", nil)
        end
        return
    end
    if not IsMouseButtonDown("LeftButton") then
        ui.panelSizing = false
        Fn.SavePanelPosition()
        self:SetScript("OnUpdate", nil)
        return
    end
    local x = GetCursorPosition()
    if Fn.ValueHidden(x) then
        return
    end
    local width = Fn.Clamp(ui.panelSizeStartW + ((x - ui.panelSizeStartX) / ui.panelSizeScale), C.PANEL_MIN_WIDTH, C.PANEL_MAX_WIDTH)
    self:SetWidth(width)
    if FBT.db then
        FBT.db.panelWidth = math.max(C.PANEL_MIN_WIDTH, Fn.Round(width))
    end
end

Fn.EnsureAnim = function()
    if not ui.card then
        return
    end
    -- Drag / resize always needs the tick; otherwise only attach while converging.
    if ui.sizing or ui.moving then
        ui.card:SetScript("OnUpdate", Fn.AnimOnUpdate)
        return
    end
    if Fn.IsIslandMode() then
        -- Settled Island Mode must not keep a perpetual OnUpdate (0.0ms idle).
        if not ui.islandAnimActive then
            ui.card:SetScript("OnUpdate", nil)
            return
        end
        ui.card:SetScript("OnUpdate", Fn.AnimOnUpdate)
        return
    end
    local ch = ui.currentHeight
    local th = ui.targetHeight
    if type(ch) == "number" and type(th) == "number" and math.abs(th - ch) <= 0.35 then
        local cw = ui.currentWidth
        local tw = ui.targetWidth
        if not tw or (type(cw) == "number" and math.abs(tw - cw) <= 0.5) then
            ui.card:SetScript("OnUpdate", nil)
            return
        end
    end
    ui.card:SetScript("OnUpdate", Fn.AnimOnUpdate)
end

function FBT:SetExpanded(expanded)
    if Fn.IsSeparateStatsMode() then
        ui.expanded = false
        ui.targetHeight = Fn.CardCollapsedHeight()
        ui.currentHeight = Fn.CardCollapsedHeight()
        if ui.card then
            ui.card:SetHeight(Fn.CardCollapsedHeight())
        end
        -- Keep panel stats visible; do not hide ui.stats.
        return
    end
    if Fn.IsIslandMode() then
        -- Island Mode is driven exclusively by SetIslandHovered morph animation.
        self:SetIslandHovered(expanded and true or false)
        return
    end
    ui.expanded = expanded and true or false
    ui.targetHeight = ui.expanded and Fn.CardExpandedHeight() or Fn.CardCollapsedHeight()
    if ui.expanded then
        ui.stats:Show()
        self:RefreshStats()
    end
    Fn.EnsureAnim()
end

function FBT:SetIslandHovered(hovered)
    if not Fn.IsIslandMode() then
        return
    end
    local want = hovered and true or false
    local target = want and 1 or 0
    local morph = ui.islandMorph
    if type(morph) ~= "number" then
        morph = want and 0 or 1
        if ui.card then
            local w = Fn.PublicNumber(ui.card:GetWidth(), Fn.IslandCollapsedWidth())
            local pillW = Fn.IslandCollapsedWidth()
            local fullW = Fn.IslandFullWidth()
            if fullW > pillW then
                morph = Fn.Clamp((w - pillW) / (fullW - pillW), 0, 1)
            else
                morph = target
            end
        end
        ui.islandMorph = morph
    end

    -- Already heading to (or resting at) this target — keep current flight.
    if ui._islandWant == want then
        if ui.islandAnimActive and ui.islandMorphTarget == target then
            return
        end
        if (not ui.islandAnimActive) and math.abs(morph - target) <= 0.01 then
            return
        end
    end
    ui._islandWant = want
    ui.islandHovered = want

    -- Reverse-safe: continue from the live interpolated morph, not 0/1.
    local from = morph
    if ui.islandAnimActive then
        from = ui.islandMorph or morph
    end
    local distance = math.abs(target - from)
    if distance <= 0.001 then
        ui.islandMorph = target
        ui.islandAnimActive = false
        ui.islandAnimElapsed = 0
        Fn.SetIslandClips(false)
        Fn.ApplyIslandMorphVisual(target, want)
        if ui.card then
            ui.card:SetScript("OnUpdate", nil)
        end
        if want then
            ui.expanded = true
            self:RefreshStats()
        else
            ui.expanded = false
            self:UpdateFrameOrientation(false, false)
            self:RefreshHeader()
        end
        return
    end

    local baseDur = want and (C.ISLAND_EXPAND_DUR or 0.24) or (C.ISLAND_COLLAPSE_DUR or 0.20)
    ui.islandMorphFrom = from
    ui.islandMorphTarget = target
    ui.islandAnimElapsed = 0
    ui.islandAnimDuration = baseDur * distance
    ui.islandAnimActive = true
    ui.expanded = true

    Fn.SnapIslandTopAnchor()
    Fn.SetIslandClips(true)

    -- Switch to full chrome immediately (alpha still 0) so layout never reflows mid-flight.
    ui.headerBarMode = nil
    Fn.ApplyIslandPillChrome(false)
    Fn.PinIslandExpandedContent()
    if want then
        if ui.stats then
            ui.stats:Show()
        end
        self:RefreshHeader()
        self:RefreshStats()
        Fn.ApplyIslandContentAlpha(Fn.IslandContentAlphaForMorph(from, true))
    else
        Fn.ApplyIslandContentAlpha(Fn.IslandContentAlphaForMorph(from, false))
    end

    -- Seed the first visual frame from the current morph so reverse feels seamless.
    Fn.ApplyIslandMorphVisual(from, want)
    Fn.EnsureAnim()
end

function FBT:ApplyIslandMode()
    if not ui.card or not self.db then
        return
    end
    if Fn.IsIslandMode() then
        Fn.SnapIslandTopAnchor()
        local hovered = self:IsHoverOverUI()
        ui.islandAnimActive = false
        ui.islandAnimElapsed = 0
        ui._islandWant = nil
        ui.islandHovered = nil
        ui.islandMorph = hovered and 1 or 0
        Fn.SetIslandClips(false)
        if hovered then
            self:SetIslandHovered(true)
        else
            ui._islandWant = false
            ui.islandHovered = false
            ui.expanded = false
            Fn.ApplyIslandMorphVisual(0, false)
            ui.card:SetScript("OnUpdate", nil)
            self:UpdateFrameOrientation(false, false)
            self:RefreshHeader()
        end
    else
        ui.islandHovered = false
        ui._islandWant = nil
        ui.islandAnimActive = false
        ui.islandMorph = nil
        ui.targetWidth = nil
        ui.currentWidth = nil
        Fn.SetIslandClips(true)
        Fn.ApplyIslandContentAlpha(1)
        Fn.ApplyIslandPillChrome(false)
        ui.headerBarMode = nil
        self:RestoreCardPosition()
        self:ApplyCardWidth()
        self:ApplyCardHeight()
        if self.db.expandTrigger == "HOVER" and not self:IsHoverOverUI() then
            self:SetExpanded(false)
        end
        -- Restore full-width chrome / header layout without requiring /reload.
        self:RefreshHeader()
    end
end

function FBT:ToggleExpanded()
    if Fn.IsSeparateStatsMode() then
        return
    end
    if Fn.IsIslandMode() then
        -- Island mode is hover-driven; click does not pin the drawer.
        return
    end
    self:SetExpanded(not ui.expanded)
end

function FBT:IsHoverOverUI()
    if ui.card and Fn.FrameIsMouseOver(ui.card) then
        return true
    end
    if ui.stats and ui.stats:IsShown() and Fn.FrameIsMouseOver(ui.stats) then
        return true
    end
    -- Explicitly keep the island open while using Reset / gear (children can miss parent hit tests).
    if ui.resetBtn and ui.resetBtn:IsShown() and Fn.FrameIsMouseOver(ui.resetBtn) then
        return true
    end
    if ui.settingsBtn and ui.settingsBtn:IsShown() and Fn.FrameIsMouseOver(ui.settingsBtn) then
        return true
    end
    -- Reputation dropdown (and its full-screen catcher) must not collapse the island mid-pick.
    if factionMenu and factionMenu:IsShown() then
        return true
    end
    if factionCatcher and factionCatcher:IsShown() then
        return true
    end
    return false
end

function FBT:ScheduleCollapse()
    S.hideToken = S.hideToken + 1
    local token = S.hideToken
    local delay = C.HOVER_HIDE_DELAY
    if Fn.IsIslandMode() then
        delay = Fn.IslandHoverDelay()
    end
    C_Timer.After(delay, function()
        if token ~= S.hideToken then
            return
        end
        if not self.db then
            return
        end
        if Fn.IsSeparateStatsMode() then
            return
        end
        if self:IsHoverOverUI() then
            return
        end
        if Fn.IsIslandMode() then
            self:SetIslandHovered(false)
            return
        end
        if self.db.expandTrigger ~= "HOVER" then
            return
        end
        self:SetExpanded(false)
    end)
end

Fn.FactionBarValues = function(info)
    local cur = (info.currentStanding or 0) - (info.currentReactionThreshold or 0)
    local maxV = (info.nextReactionThreshold or 0) - (info.currentReactionThreshold or 0)
    if maxV <= 0 then
        maxV = 1
        cur = 1
    end
    return Fn.Clamp(cur, 0, maxV), maxV
end

function Fn.SetCachedText(widget, cacheKey, text)
    if ui[cacheKey] == text then
        return
    end
    ui[cacheKey] = text
    widget:SetText(text)
end

function Fn.LayoutHeaderBars(mode)
    local dual = mode == "dual"
    local overlay = Fn.UsesBarOverlay(dual)
    local islandPill = Fn.IsIslandPill()
    local layoutStyle = (FBT.db and FBT.db.barLayout == "classic") and "c" or "s"
    local layoutKey = mode .. ":" .. tostring(Fn.StatusBarThickness()) .. ":" .. tostring(Fn.BarTextSize()) .. (overlay and ":o" or ":a") .. (islandPill and ":i" or "") .. ":" .. layoutStyle .. ":" .. tostring(Fn.LabelGap())
    if ui.headerBarMode == layoutKey then
        return
    end
    S.headerDual = dual and not islandPill
    ui.headerBarMode = layoutKey
    local barH = Fn.CompactBarHeight(dual and not islandPill)
    S.XP_BAR_H = barH
    S.REP_BAR_H = (dual and not islandPill) and barH or math.max(C.MIN_BAR_THICKNESS, barH - 2)
    if ui.xpBar then
        ui.xpBar:SetHeight(S.XP_BAR_H)
    end
    if ui.repBar then
        ui.repBar:SetHeight(S.REP_BAR_H)
    end

    if islandPill then
        if ui.repBar and ui.repBar:IsShown() then
            ui.repBar:Hide()
        end
        if ui.xpBar then
            ui.xpBar:ClearAllPoints()
            ui.xpBar:SetPoint("LEFT", ui.barColumn, "LEFT", 0, 0)
            ui.xpBar:SetPoint("RIGHT", ui.barColumn, "RIGHT", 0, 0)
            ui.xpBar:SetPoint("CENTER", ui.barColumn, "CENTER", 0, 0)
        end
    else
        local labelParent = ui.barColumn
        if overlay and ui.xpBar and ui.xpBar.labelLayer then
            labelParent = ui.xpBar.labelLayer
        end
        local textSize = Fn.BarTextSize()
        if ui.leftLabel then
            ui.leftLabel:SetParent(labelParent)
            Fn.SetFont(ui.leftLabel, GameFontHighlightSmall, textSize)
        end
        if ui.rightPct then
            ui.rightPct:SetParent(labelParent)
            Fn.SetFont(ui.rightPct, GameFontNormalSmall, textSize, "OUTLINE")
        end

        if dual then
            if not ui.repBar:IsShown() then
                ui.repBar:Show()
            end
            ui.leftLabel:ClearAllPoints()
            ui.rightPct:ClearAllPoints()
            ui.leftLabel:SetPoint("TOPLEFT", ui.barColumn, "TOPLEFT", 0, 0)
            ui.rightPct:SetPoint("TOPRIGHT", ui.barColumn, "TOPRIGHT", 0, 0)
            ui.leftLabel:SetPoint("RIGHT", ui.rightPct, "LEFT", -6, 0)
            ui.xpBar:ClearAllPoints()
            local labelGap = Fn.LabelGap()
            ui.xpBar:SetPoint("TOPLEFT", ui.leftLabel, "BOTTOMLEFT", 0, -labelGap)
            ui.xpBar:SetPoint("TOPRIGHT", ui.rightPct, "BOTTOMRIGHT", 0, -labelGap)
            ui.repBar:ClearAllPoints()
            ui.repBar:SetPoint("TOPLEFT", ui.xpBar, "BOTTOMLEFT", 0, -1)
            ui.repBar:SetPoint("TOPRIGHT", ui.xpBar, "BOTTOMRIGHT", 0, -1)
        else
            if ui.repBar:IsShown() then
                ui.repBar:Hide()
            end
            ui.xpBar:ClearAllPoints()
            ui.leftLabel:ClearAllPoints()
            ui.rightPct:ClearAllPoints()
            if overlay then
                ui.xpBar:SetPoint("LEFT", ui.barColumn, "LEFT", 0, 0)
                ui.xpBar:SetPoint("RIGHT", ui.barColumn, "RIGHT", 0, 0)
                ui.xpBar:SetPoint("BOTTOM", ui.barColumn, "BOTTOM", 0, 0)
                ui.rightPct:SetPoint("RIGHT", ui.xpBar, "RIGHT", -4, 0)
                ui.rightPct:SetPoint("TOP", ui.xpBar, "TOP", 0, 0)
                ui.rightPct:SetPoint("BOTTOM", ui.xpBar, "BOTTOM", 0, 0)
                ui.leftLabel:SetPoint("LEFT", ui.xpBar, "LEFT", 4, 0)
                ui.leftLabel:SetPoint("RIGHT", ui.rightPct, "LEFT", -6, 0)
                ui.leftLabel:SetPoint("TOP", ui.xpBar, "TOP", 0, 0)
                ui.leftLabel:SetPoint("BOTTOM", ui.xpBar, "BOTTOM", 0, 0)
            else
                local labelGap = Fn.LabelGap()
                ui.leftLabel:SetPoint("TOPLEFT", ui.barColumn, "TOPLEFT", 0, 0)
                ui.rightPct:SetPoint("TOPRIGHT", ui.barColumn, "TOPRIGHT", 0, 0)
                ui.leftLabel:SetPoint("RIGHT", ui.rightPct, "LEFT", -6, 0)
                ui.xpBar:SetPoint("TOPLEFT", ui.leftLabel, "BOTTOMLEFT", 0, -labelGap)
                ui.xpBar:SetPoint("TOPRIGHT", ui.rightPct, "BOTTOMRIGHT", 0, -labelGap)
            end
        end
    end

    -- Dual / thickness / island changes alter the outer strip height — refresh card size.
    -- Never fight the Dynamic Island cubic morph mid-flight.
    if Fn.IsIslandMode() and ui.islandAnimActive then
        if ui.header then
            local fullCollapsed = Fn.IslandFullCollapsedHeight()
            ui.header:SetHeight(math.max(10, fullCollapsed - Fn.LayoutPad() * 2))
        end
        Fn.PinIslandExpandedContent()
        return
    end
    local collapsed = Fn.CardCollapsedHeight()
    if ui.header then
        ui.header:SetHeight(math.max(10, collapsed - Fn.CardPad() * 2))
    end
    if Fn.IsIslandMode() then
        local morph = ui.islandMorph or (ui.islandHovered and 1 or 0)
        Fn.ApplyIslandMorphVisual(morph, morph >= 0.5)
        return
    end
    if ui.card and (Fn.IsSeparateStatsMode() or not ui.expanded) then
        if math.abs((ui.currentHeight or 0) - collapsed) > 0.5 then
            ui.currentHeight = collapsed
            ui.targetHeight = collapsed
            ui.card:SetHeight(collapsed)
        end
    elseif ui.card and ui.expanded then
        local want = Fn.CardExpandedHeight()
        ui.targetHeight = want
        if math.abs((ui.currentHeight or 0) - want) > 0.5 then
            ui.currentHeight = want
            ui.card:SetHeight(want)
        end
    end
end

function Fn.CurrentRestXP()
    if not GetXPExhaustion then
        return 0
    end
    return Fn.PublicNumber(GetXPExhaustion(), 0)
end

function FBT:UpdateRestedOverlay()
    local holder = ui.xpBar
    if not holder or not self.db then
        return
    end
    if not Fn.ShouldShowXP(self.db) or Fn.IsPlayerMaxLevel() then
        Fn.HideRest(holder)
        return
    end
    local current = Fn.PublicNumber(UnitXP("player"), 0)
    local maxXP = Fn.PublicNumber(UnitXPMax("player"), 1)
    if maxXP <= 0 then
        maxXP = 1
    end
    Fn.LayoutRest(holder, current, Fn.CurrentRestXP(), maxXP)
end

function Fn.CanDingFromCompletedQuests()
    if not FBT.db or FBT.db.showQuestXPFill == false then
        return false, 0, 0
    end
    if Fn.IsPlayerMaxLevel() then
        return false, 0, 0
    end
    -- Only while the XP bar is the active experience meter (not rep-only / max).
    if ui.barKind and ui.barKind ~= "xp" then
        return false, 0, 0
    end
    local pred = S.questPred
    local completed = (pred and tonumber(pred.completedXP)) or 0
    if completed <= 0 then
        return false, 0, 0
    end
    local current = Fn.PublicNumber(UnitXP("player"), ui.barXP or 0)
    local maxXP = Fn.PublicNumber(UnitXPMax("player"), ui.barMax or 1)
    if maxXP <= 0 then
        return false, 0, 0
    end
    return (current + completed) >= maxXP, completed, maxXP
end

function Fn.RestoreDingCheckLayout()
    if ui.leftLabel and ui.rightPct and not Fn.IsIslandPill() then
        ui.leftLabel:ClearAllPoints()
        ui.leftLabel:SetPoint("TOPLEFT", 0, 0)
        ui.leftLabel:SetPoint("RIGHT", ui.rightPct, "LEFT", -6, 0)
    end
    if Fn.IsIslandPill() and ui.barColumn and ui.header then
        ui.barColumn:ClearAllPoints()
        ui.barColumn:SetPoint("TOPLEFT", ui.header, "TOPLEFT", 0, 0)
        ui.barColumn:SetPoint("BOTTOMRIGHT", ui.header, "BOTTOMRIGHT", 0, 0)
    end
end

function Fn.EnsureDingCheck()
    if ui.dingCheck then
        return ui.dingCheck
    end
    local parent = ui.header or ui.card
    if not parent then
        return nil
    end
    local btn = CreateFrame("Button", nil, parent)
    btn:SetFrameLevel(parent:GetFrameLevel() + 10)
    btn:Hide()
    btn:EnableMouse(true)
    local tex = btn:CreateTexture(nil, "OVERLAY")
    tex:SetAllPoints()
    tex:SetTexture("Interface\\RaidFrame\\ReadyCheck-Ready")
    if tex.GetTexture and not tex:GetTexture() then
        tex:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
    end
    -- Bright emerald #33e680 to match completed-quest XP fill.
    tex:SetVertexColor(0x33 / 255, 0xe6 / 255, 0x80 / 255, 1)
    btn.icon = tex
    btn:SetScript("OnEnter", function(self)
        if Fn.OnCardEnter then
            Fn.OnCardEnter()
        end
        local canDing, completed = Fn.CanDingFromCompletedQuests()
        if not canDing then
            return
        end
        local level = Fn.PublicNumber(UnitLevel("player"), 1)
        FBT:ShowTooltip(
            self,
            "Ready to Ding!",
            string.format(
                "Turning in completed quests (+%s XP) will reach Level %d.",
                Fn.FormatNumber(completed),
                level + 1
            ),
            260
        )
    end)
    btn:SetScript("OnLeave", function()
        FBT:HideTooltip()
        if Fn.OnCardLeave then
            Fn.OnCardLeave()
        end
    end)
    ui.dingCheck = btn
    return btn
end

function Fn.UpdateDingCheck()
    local btn = Fn.EnsureDingCheck()
    if not btn then
        return
    end
    local canDing = Fn.CanDingFromCompletedQuests()
    if not canDing then
        if btn:IsShown() then
            FBT:HideTooltip()
            btn:Hide()
        end
        if ui.dingCheckMode then
            Fn.RestoreDingCheckLayout()
            ui.dingCheckMode = nil
        end
        return
    end

    local islandPill = Fn.IsIslandPill()
    local mode = islandPill and "pill" or "full"
    if ui.dingCheckMode ~= mode or not btn:IsShown() then
        btn:ClearAllPoints()
        if islandPill then
            -- Compact Island: 14x14 at the right edge; bar inset leaves ~4px gap past the XP bar.
            btn:SetSize(14, 14)
            btn:SetPoint("RIGHT", ui.header, "RIGHT", -2, 0)
            if ui.barColumn and ui.header then
                ui.barColumn:ClearAllPoints()
                ui.barColumn:SetPoint("TOPLEFT", ui.header, "TOPLEFT", 0, 0)
                ui.barColumn:SetPoint("BOTTOMRIGHT", ui.header, "BOTTOMRIGHT", -18, 0)
            end
        else
            -- Expanded main bar: 16x16 left of the percentage readout (no overlap).
            btn:SetSize(16, 16)
            if ui.rightPct then
                btn:SetPoint("RIGHT", ui.rightPct, "LEFT", -4, 0)
                btn:SetPoint("TOP", ui.rightPct, "TOP", 0, 1)
            elseif ui.xpBar then
                btn:SetPoint("LEFT", ui.xpBar, "RIGHT", 4, 0)
            end
            if ui.leftLabel and ui.rightPct then
                ui.leftLabel:ClearAllPoints()
                ui.leftLabel:SetPoint("TOPLEFT", 0, 0)
                ui.leftLabel:SetPoint("RIGHT", btn, "LEFT", -4, 0)
            end
        end
        ui.dingCheckMode = mode
    end
    if islandPill then
        btn:SetAlpha(1)
    else
        btn:SetAlpha(ui.islandContentAlpha or 1)
    end
    if not btn:IsShown() then
        btn:Show()
    end
end

function FBT:UpdateQuestPredictionOverlays()
    if not self.db then
        return
    end
    local db = self.db
    local pred = S.questPred
    if type(pred) ~= "table" or (pred.scanAt or 0) <= 0 then
        pred = Fn.ScanQuestLogPredictions()
    end
    local atMax = Fn.IsPlayerMaxLevel()
    local showXPFill = db.showQuestXPFill ~= false
    local showXPMark = db.showQuestXPMark ~= false
    local showRepFill = db.showQuestRepFill ~= false
    local showRepMark = db.showQuestRepMark ~= false

    -- Primary XP bar (or rep-on-xpBar at max / rep-only mode).
    if ui.xpBar then
        if ui.barKind == "xp" and not atMax then
            local current = Fn.PublicNumber(UnitXP("player"), ui.barXP or 0)
            local maxXP = Fn.PublicNumber(UnitXPMax("player"), ui.barMax or 1)
            if maxXP <= 0 then
                maxXP = 1
            end
            Fn.SetQuestOverlayState(
                ui.xpBar,
                current,
                pred.completedXP or 0,
                pred.allXP or 0,
                maxXP,
                showXPFill,
                showXPMark,
                COLOR.questXPFill,
                COLOR.questXPMark
            )
        elseif ui.barKind == "rep" then
            local info = self:GetWatchedFaction()
            if info then
                local cur, maxV = Fn.FactionBarValues(info)
                Fn.SetQuestOverlayState(
                    ui.xpBar,
                    cur,
                    pred.completedRep or 0,
                    pred.allRep or 0,
                    maxV,
                    showRepFill,
                    showRepMark,
                    COLOR.questRepFill,
                    COLOR.questRepMark
                )
            else
                Fn.HideQuestOverlays(ui.xpBar)
            end
        else
            Fn.HideQuestOverlays(ui.xpBar)
        end
    end

    -- Dual-mode reputation strip.
    if ui.repBar and ui.repBar:IsShown() and S.headerDual then
        local info = self:GetWatchedFaction()
        if info then
            local cur, maxV = Fn.FactionBarValues(info)
            Fn.SetQuestOverlayState(
                ui.repBar,
                cur,
                pred.completedRep or 0,
                pred.allRep or 0,
                maxV,
                showRepFill,
                showRepMark,
                COLOR.questRepFill,
                COLOR.questRepMark
            )
        else
            Fn.HideQuestOverlays(ui.repBar)
        end
    elseif ui.repBar then
        Fn.HideQuestOverlays(ui.repBar)
    end

    Fn.UpdateDingCheck()
end

function Fn.BuildXPBarTooltipBody()
    local current = Fn.PublicNumber(UnitXP("player"), 0)
    local maxXP = Fn.PublicNumber(UnitXPMax("player"), 1)
    if maxXP <= 0 then
        maxXP = 1
    end
    local pred = S.questPred or {}
    local atMax = Fn.IsPlayerMaxLevel()
    local ready = (not atMax and tonumber(pred.completedXP)) or 0
    local readyCount = (not atMax and tonumber(pred.completedCount)) or 0
    local all = (not atMax and tonumber(pred.allXP)) or 0
    local lines = {}
    lines[#lines + 1] = string.format("%s / %s (%s)", Fn.FormatNumber(current), Fn.FormatNumber(maxXP), Fn.FormatPercent(current, maxXP))
    if ready > 0 then
        local countTag = readyCount > 0 and string.format(" (%d)", readyCount) or ""
        if (current + ready) >= maxXP then
            lines[#lines + 1] = string.format("Completed Quests%s: +%s XP (Ding!)", countTag, Fn.FormatNumber(ready))
        else
            lines[#lines + 1] = string.format("Completed Quests%s: +%s XP", countTag, Fn.FormatNumber(ready))
        end
    end
    if all > 0 then
        if (current + all) >= maxXP then
            lines[#lines + 1] = string.format("All Log Quests: +%s XP (Ding!)", Fn.FormatNumber(all))
        else
            lines[#lines + 1] = string.format("All Log Quests: +%s XP", Fn.FormatNumber(all))
        end
    end
    return table.concat(lines, "\n")
end

function Fn.BuildRepBarTooltipBody(info)
    info = info or (FBT.GetWatchedFaction and FBT:GetWatchedFaction())
    if not info then
        return "No watched faction."
    end
    local cur, maxV = Fn.FactionBarValues(info)
    local pred = S.questPred or {}
    local ready = tonumber(pred.completedRep) or 0
    local all = tonumber(pred.allRep) or 0
    local lines = {}
    lines[#lines + 1] = string.format("%s / %s (%s)", Fn.FormatNumber(cur), Fn.FormatNumber(maxV), Fn.FormatPercent(cur, maxV))
    if ready > 0 then
        if (cur + ready) >= maxV then
            lines[#lines + 1] = string.format("Completed Quests: +%s Rep (Ding!)", Fn.FormatNumber(ready))
        else
            lines[#lines + 1] = string.format("Completed Quests: +%s Rep", Fn.FormatNumber(ready))
        end
    end
    if all > 0 then
        if (cur + all) >= maxV then
            lines[#lines + 1] = string.format("All Log Quests: +%s Rep (Ding!)", Fn.FormatNumber(all))
        else
            lines[#lines + 1] = string.format("All Log Quests: +%s Rep", Fn.FormatNumber(all))
        end
    end
    return table.concat(lines, "\n")
end

function Fn.ShowBarTooltip(owner, kind)
    -- Anchor to the outer card (mainFrame) so the tooltip sits fully left of the bar
    -- and never overlaps Reset / SESSION XP in the expanded drawer.
    local anchor = ui.card or owner
    if kind == "rep" or (kind == "auto" and ui.barKind == "rep") then
        local info = FBT:GetWatchedFaction()
        FBT:ShowTooltip(anchor, (info and info.name) or "Reputation", Fn.BuildRepBarTooltipBody(info), 220, true)
        return
    end
    if Fn.IsPlayerMaxLevel() and ui.barKind ~= "xp" then
        local info = FBT:GetWatchedFaction()
        FBT:ShowTooltip(anchor, (info and info.name) or "Reputation", Fn.BuildRepBarTooltipBody(info), 220, true)
        return
    end
    FBT:ShowTooltip(anchor, "Experience", Fn.BuildXPBarTooltipBody(), 220, true)
end

function FBT:RefreshHeader()
    if not ui.card or not self.db then
        return
    end
    local db = self.db
    local level = Fn.PublicNumber(UnitLevel("player"), 0)
    local atMax = Fn.IsPlayerMaxLevel()
    local info
    if atMax or (not db.showXPBar and db.showRepBar) then
        info = self:EnsureMaxLevelReputation(false)
    else
        info = self:GetWatchedFaction()
    end
    local showRep = (atMax or db.showRepBar) and info ~= nil
    local showXP = db.showXPBar and (not atMax or not showRep)

    if showXP then
        local current = Fn.PublicNumber(UnitXP("player"), 0)
        local maxXP = Fn.PublicNumber(UnitXPMax("player"), 1)
        if maxXP <= 0 then
            maxXP = 1
        end
        if not ui.xpBar:IsShown() then
            ui.xpBar:Show()
        end
        if atMax then
            if ui.barKind ~= "max" or ui.barMax ~= maxXP then
                ui.barKind = "max"
                ui.barMax = maxXP
                Fn.SetCachedText(ui.leftLabel, "leftCache", "Experience  Max Level")
                Fn.SetCachedText(ui.rightPct, "pctCache", "100%")
                Fn.SetStatusBar(ui.xpBar.bar, 0, maxXP, maxXP, COLOR.xp[1], COLOR.xp[2], COLOR.xp[3])
            end
            Fn.HideRest(ui.xpBar)
        else
            if ui.barKind ~= "xp" or ui.barXP ~= current or ui.barMax ~= maxXP then
                ui.barKind = "xp"
                ui.barXP = current
                ui.barMax = maxXP
                Fn.SetCachedText(ui.leftLabel, "leftCache", string.format("Experience  %s / %s", Fn.FormatNumber(current), Fn.FormatNumber(maxXP)))
                Fn.SetCachedText(ui.rightPct, "pctCache", Fn.FormatPercent(current, maxXP))
                Fn.SetStatusBar(ui.xpBar.bar, 0, maxXP, current, COLOR.xp[1], COLOR.xp[2], COLOR.xp[3])
            end
            Fn.LayoutRest(ui.xpBar, current, Fn.CurrentRestXP(), maxXP)
        end
    elseif showRep and info then
        local cur, maxV = Fn.FactionBarValues(info)
        if ui.barKind ~= "rep" or ui.barXP ~= cur or ui.barMax ~= maxV or ui.barName ~= info.name then
            ui.barKind = "rep"
            ui.barXP = cur
            ui.barMax = maxV
            ui.barName = info.name
            Fn.SetCachedText(ui.leftLabel, "leftCache", string.format("%s  %s / %s", info.name or "Reputation", Fn.FormatNumber(cur), Fn.FormatNumber(maxV)))
            Fn.SetCachedText(ui.rightPct, "pctCache", Fn.FormatPercent(cur, maxV))
            Fn.SetStatusBar(ui.xpBar.bar, 0, maxV, cur, COLOR.rep[1], COLOR.rep[2], COLOR.rep[3])
        end
        if not ui.xpBar:IsShown() then
            ui.xpBar:Show()
        end
        Fn.HideRest(ui.xpBar)
        showRep = false
    else
        local emptyLabel = (not db.showXPBar and db.showRepBar) and "No Watched Faction" or "Experience"
        if ui.barKind ~= "empty" or ui.barName ~= emptyLabel then
            ui.barKind = "empty"
            ui.barName = emptyLabel
            Fn.SetCachedText(ui.leftLabel, "leftCache", emptyLabel)
            Fn.SetCachedText(ui.rightPct, "pctCache", "--")
            Fn.SetStatusBar(ui.xpBar.bar, 0, 1, 0, COLOR.xp[1], COLOR.xp[2], COLOR.xp[3])
        end
        Fn.HideRest(ui.xpBar)
    end

    Fn.UpdateBadgeDisplay(ui.barKind == "rep", info, level)

    if showRep and info and showXP then
        local cur, maxV = Fn.FactionBarValues(info)
        if ui.repCur ~= cur or ui.repMax ~= maxV then
            ui.repCur = cur
            ui.repMax = maxV
            Fn.SetStatusBar(ui.repBar.bar, 0, maxV, cur, COLOR.rep[1], COLOR.rep[2], COLOR.rep[3])
        end
        Fn.LayoutHeaderBars("dual")
    else
        Fn.LayoutHeaderBars("single")
    end

    self:UpdateQuestPredictionOverlays()

    local wantRepGrid = atMax and ui.barKind == "rep"
    if ui.repModeGrid ~= wantRepGrid then
        ui.repModeGrid = wantRepGrid
        ui.gridLayoutWidth = nil
        if Fn.IsSeparateStatsMode() or Fn.ShouldShowEmbeddedStats() then
            self:RefreshStats()
        end
    end
end

function FBT:RefreshStats()
    if not ui.statSessionXP or not self.db then
        return
    end
    local db = self.db
    local elapsed = Fn.SessionElapsed()
    local xpPerHour = Fn.RatePerHour(session.xpEarned or 0, elapsed)
    Fn.EnsureMoneyBaseline()
    local money = Fn.CurrentMoney()
    local goldDelta = 0
    if money ~= nil and session.moneyReady then
        goldDelta = money - (session.startMoney or 0)
    end
    local goldPerHour = Fn.RatePerHour(goldDelta, elapsed)
    local currentXP = Fn.PublicNumber(UnitXP("player"), session.lastXP or 0)
    local maxXP = Fn.PublicNumber(UnitXPMax("player"), session.lastXPMax or 1)
    if maxXP <= 0 then
        maxXP = 1
    end
    local xpLeft = math.max(0, maxXP - currentXP)
    local atMax = Fn.IsPlayerMaxLevel()
    local repModeGrid = atMax and ui.barKind == "rep"
    if ui.repModeGrid ~= repModeGrid then
        ui.repModeGrid = repModeGrid
        ui.statsVisibilityDirty = true
    end

    if repModeGrid then
        -- Hide dead max-level XP cells and repurpose the 5 wide columns for active Reputation & Session stats.
        Fn.SetStat(ui.statRested, "RESTED", "--", false, COLOR.rest)
        Fn.SetStat(ui.statTTL, "TTL", "--", false, COLOR.gold)
        Fn.SetStat(ui.statOverallTTL, "TTL OVERALL", "--", false, COLOR.gold)
        Fn.SetStat(ui.statKTL, "KILLS LEFT", "--", false, COLOR.value)
        Fn.SetStat(ui.statTimeLevel, "LEVEL TIME", "--", false, COLOR.value)

        local goldColor = goldPerHour < 0 and COLOR.bad or COLOR.gold
        local sessGoldColor = goldDelta < 0 and COLOR.bad or COLOR.gold
        if db.showGoldHour then
            local goldHourRound = Fn.Round(goldPerHour)
            if ui.cachedGoldHourVal ~= goldHourRound then
                ui.cachedGoldHourVal = goldHourRound
                ui.cachedGoldHourText = Fn.FormatGoldValue(goldHourRound)
            end
        end
        if db.showGoldSession then
            if ui.cachedGoldDeltaVal ~= goldDelta then
                ui.cachedGoldDeltaVal = goldDelta
                ui.cachedGoldDeltaText = Fn.FormatGoldValue(goldDelta)
            end
        end
        Fn.SetStat(ui.statGoldSess, "GOLD", ui.cachedGoldDeltaText or "--", db.showGoldSession, sessGoldColor)
        Fn.SetStat(ui.statGoldHour, "GOLD/HR", ui.cachedGoldHourText or "--", db.showGoldHour, goldColor)
        local showInst = db.showInstanceTime ~= false and session.inInstance and session.instanceStartTime
        if showInst and not db.showSessionTime then
            Fn.SetStat(ui.statSessionTime, "INSTANCE", Fn.FormatClock(Fn.InstanceElapsed()), true, COLOR.value)
            Fn.SetStat(ui.statTimePlayed, "PLAYED", db.showTimePlayed and Fn.FormatPlayedClock(Fn.PlayedSinceSnapshot(session.playedTotal)) or "--", db.showTimePlayed, COLOR.gold)
        elseif showInst then
            -- Keep session visible; instance run uses the time-played slot while inside.
            Fn.SetStat(ui.statSessionTime, "SESSION", Fn.FormatClock(elapsed), true, COLOR.value)
            Fn.SetStat(ui.statTimePlayed, "INSTANCE", Fn.FormatClock(Fn.InstanceElapsed()), true, COLOR.gold)
        else
            Fn.SetStat(ui.statSessionTime, "SESSION", db.showSessionTime and Fn.FormatClock(elapsed) or "--", db.showSessionTime, COLOR.value)
            Fn.SetStat(ui.statTimePlayed, "PLAYED", db.showTimePlayed and Fn.FormatPlayedClock(Fn.PlayedSinceSnapshot(session.playedTotal)) or "--", db.showTimePlayed, COLOR.gold)
        end

        local info = self:GetWatchedFaction()
        if info then
            local sessionRep = Fn.RepTrackValue(info) - (session.startingRep or 0)
            local repPerHour = Fn.RatePerHour(sessionRep, elapsed)
            local nextRemain = Fn.RemainingToNextRank(info)
            local maxRemain, maxLabel = Fn.RemainingToMax(info)
            local maxName = string.upper(maxLabel or "EXALTED")
            if #maxName > 8 then
                maxName = string.sub(maxName, 1, 8)
            end

            local repToNextText = (info.isMaxRank or nextRemain <= 0) and "Max" or Fn.FormatNumber(nextRemain)
            local timeToNextText = (info.isMaxRank or nextRemain <= 0) and "Max" or Fn.FormatClock(Fn.TimeFromRate(nextRemain, repPerHour))
            local repToMaxText = (info.isMaxRank or maxRemain <= 0) and "Max" or Fn.FormatNumber(maxRemain)
            local timeToMaxText = (info.isMaxRank or maxRemain <= 0) and "Max" or Fn.FormatClock(Fn.TimeFromRate(maxRemain, repPerHour))

            Fn.SetStat(ui.statRepSess, "REP", sessionRep ~= 0 and Fn.FormatNumber(sessionRep) or "--", db.showRepSession, COLOR.rep)
            Fn.SetStat(ui.statRepHour, "REP/HR", sessionRep > 0 and Fn.FormatCompact(repPerHour) or "--", db.showRepHour, COLOR.rep)
            Fn.SetStat(ui.statSessionXP, "NEXT", repToNextText, db.showRepNextRank, COLOR.value)
            Fn.SetStat(ui.statXPHour, "NEXT TIME", timeToNextText, db.showRepNextRank, COLOR.gold)
            Fn.SetStat(ui.statQTL, "TO " .. maxName, repToMaxText, db.showRepExalted, COLOR.value)
            Fn.SetStat(ui.statNextRank, "TTL " .. maxName, timeToMaxText, db.showRepExalted, COLOR.gold)
        else
            Fn.SetStat(ui.statRepSess, "REP", "--", db.showRepSession, COLOR.rep)
            Fn.SetStat(ui.statRepHour, "REP/HR", "--", db.showRepHour, COLOR.rep)
            Fn.SetStat(ui.statSessionXP, "NEXT", "--", db.showRepNextRank, COLOR.value)
            Fn.SetStat(ui.statXPHour, "NEXT TIME", "--", db.showRepNextRank, COLOR.gold)
            Fn.SetStat(ui.statQTL, "NEXT / EXALTED", "--", db.showRepExalted, COLOR.value)
            Fn.SetStat(ui.statNextRank, "TTL EXALTED", "--", db.showRepExalted, COLOR.gold)
        end

        if ui.statsVisibilityDirty then
            ui.statsVisibilityDirty = false
            ui.gridLayoutWidth = nil
            Fn.LayoutStatsGrid()
        end
        return
    end

    local sessionXPText = string.format("%s / %s", Fn.FormatCompact(session.xpEarned or 0), Fn.FormatCompact(xpLeft))

    Fn.SetStat(ui.statSessionXP, "SESSION XP", sessionXPText, true, COLOR.value)
    local showInst = db.showInstanceTime ~= false and session.inInstance and session.instanceStartTime
    if showInst and not db.showSessionTime then
        Fn.SetStat(ui.statSessionTime, "INSTANCE", Fn.FormatClock(Fn.InstanceElapsed()), true, COLOR.value)
    else
        Fn.SetStat(ui.statSessionTime, "SESSION", db.showSessionTime and Fn.FormatClock(elapsed) or "--", db.showSessionTime, COLOR.value)
    end
    Fn.SetStat(ui.statTimeLevel, "LEVEL TIME", db.showTimeLevel and Fn.FormatPlayedClock(Fn.PlayedSinceSnapshot(session.playedLevel)) or "--", db.showTimeLevel, COLOR.value)
    if showInst and db.showSessionTime then
        Fn.SetStat(ui.statTimePlayed, "INSTANCE", Fn.FormatClock(Fn.InstanceElapsed()), true, COLOR.gold)
    else
        Fn.SetStat(ui.statTimePlayed, "PLAYED", db.showTimePlayed and Fn.FormatPlayedClock(Fn.PlayedSinceSnapshot(session.playedTotal)) or "--", db.showTimePlayed, COLOR.gold)
    end

    local restText = "0 (0%)"
    if db.showRested and not atMax then
        local restXP = Fn.CurrentRestXP()
        if restXP > 0 and maxXP > 0 then
            restText = string.format("%s (%s)", Fn.FormatCompact(restXP), Fn.FormatPercent(restXP, maxXP))
        end
    end
    Fn.SetStat(ui.statRested, "RESTED", atMax and "Max" or restText, db.showRested, COLOR.rest)
    Fn.SetStat(ui.statTTL, "TTL", atMax and "Max" or (db.showTTL and Fn.FormatClock(Fn.TimeFromRate(xpLeft, xpPerHour)) or "--"), db.showTTL, COLOR.gold)

    if db.showOverallTTL then
        -- Lifetime average (totalLifeXP / totalTimePlayed) — ignores session XP so
        -- SESSION XP: 0 after /reload never collapses TTL OVERALL to 0s.
        local overallTTL, careerRate, blendedRate, careerLevels, ttlInfo = Fn.ComputeOverallTTL(xpLeft, xpPerHour, elapsed)
        ui.careerPaceRate = careerRate
        ui.careerBlendedRate = blendedRate
        ui.careerSessionRate = xpPerHour
        ui.careerLevelsCount = careerLevels
        ui.overallTTLInfo = ttlInfo
        -- "--" at max level or when totalTimePlayed == 0 (FormatCompactTTL handles nil).
        Fn.SetStat(ui.statOverallTTL, "TTL OVERALL", Fn.FormatCompactTTL(overallTTL), true, COLOR.gold)
    else
        ui.overallTTLInfo = nil
        Fn.SetStat(ui.statOverallTTL, "TTL OVERALL", "--", false, COLOR.gold)
    end

    Fn.SetStat(ui.statXPHour, "XP/HR", (atMax or not db.showXPHour) and "--" or Fn.FormatCompact(xpPerHour), db.showXPHour, COLOR.value)

    local ktl = "--"
    if db.showKTL then
        local avgKill = Fn.AverageKillXP()
        if not atMax and avgKill > 0 and xpLeft > 0 then
            ktl = tostring(math.ceil(xpLeft / avgKill))
        elseif atMax then
            ktl = "Max"
        end
    end
    Fn.SetStat(ui.statKTL, "KILLS LEFT", ktl, db.showKTL, COLOR.value)

    local qtl = "--"
    if db.showQTL then
        local avgQuest = Fn.AverageQuestXP()
        if not atMax and avgQuest > 0 and xpLeft > 0 then
            qtl = tostring(math.ceil(xpLeft / avgQuest))
        elseif atMax then
            qtl = "Max"
        end
    end
    Fn.SetStat(ui.statQTL, "QUESTS LEFT", qtl, db.showQTL, COLOR.gold)

    local goldColor = goldPerHour < 0 and COLOR.bad or COLOR.gold
    local sessGoldColor = goldDelta < 0 and COLOR.bad or COLOR.gold
    if db.showGoldHour then
        local goldHourRound = Fn.Round(goldPerHour)
        if ui.cachedGoldHourVal ~= goldHourRound then
            ui.cachedGoldHourVal = goldHourRound
            ui.cachedGoldHourText = Fn.FormatGoldValue(goldHourRound)
        end
    end
    if db.showGoldSession then
        if ui.cachedGoldDeltaVal ~= goldDelta then
            ui.cachedGoldDeltaVal = goldDelta
            ui.cachedGoldDeltaText = Fn.FormatGoldValue(goldDelta)
        end
    end
    Fn.SetStat(ui.statGoldHour, "GOLD/HR", ui.cachedGoldHourText or "--", db.showGoldHour, goldColor)
    Fn.SetStat(ui.statGoldSess, "GOLD", ui.cachedGoldDeltaText or "--", db.showGoldSession, sessGoldColor)

    local info = self:GetWatchedFaction()
    if info then
        local sessionRep = Fn.RepTrackValue(info) - (session.startingRep or 0)
        local repPerHour = Fn.RatePerHour(sessionRep, elapsed)
        local nextRemain = Fn.RemainingToNextRank(info)
        local maxRemain, maxLabel = Fn.RemainingToMax(info)
        Fn.SetStat(ui.statRepHour, "REP/HR", sessionRep > 0 and Fn.FormatCompact(repPerHour) or "--", db.showRepHour, COLOR.rep)
        Fn.SetStat(ui.statRepSess, "REP", sessionRep ~= 0 and Fn.FormatCompact(sessionRep) or "--", db.showRepSession, COLOR.rep)
        local nextText = (info.isMaxRank or nextRemain <= 0) and "Max" or Fn.FormatClock(Fn.TimeFromRate(nextRemain, repPerHour))
        local maxText = (info.isMaxRank or maxRemain <= 0) and "Max" or Fn.FormatClock(Fn.TimeFromRate(maxRemain, repPerHour))
        local maxName = string.upper(maxLabel or "MAX")
        if #maxName > 8 then
            maxName = string.sub(maxName, 1, 8)
        end
        if db.showRepNextRank and db.showRepExalted then
            Fn.SetStat(ui.statNextRank, "NEXT / " .. maxName, nextText .. " / " .. maxText, true, COLOR.rep)
        elseif db.showRepNextRank then
            Fn.SetStat(ui.statNextRank, "NEXT", nextText, true, COLOR.rep)
        elseif db.showRepExalted then
            Fn.SetStat(ui.statNextRank, maxName, maxText, true, COLOR.rep)
        else
            Fn.SetStat(ui.statNextRank, "NEXT", "--", false, COLOR.rep)
        end
    else
        Fn.SetStat(ui.statRepHour, "REP/HR", "--", db.showRepHour, COLOR.rep)
        Fn.SetStat(ui.statRepSess, "REP", "--", db.showRepSession, COLOR.rep)
        if db.showRepNextRank and db.showRepExalted then
            Fn.SetStat(ui.statNextRank, "NEXT / EXALTED", "-- / --", true, COLOR.rep)
        elseif db.showRepNextRank then
            Fn.SetStat(ui.statNextRank, "NEXT", "--", true, COLOR.rep)
        elseif db.showRepExalted then
            Fn.SetStat(ui.statNextRank, "EXALTED", "--", true, COLOR.rep)
        else
            Fn.SetStat(ui.statNextRank, "NEXT", "--", false, COLOR.rep)
        end
    end

    if ui.statsVisibilityDirty then
        ui.statsVisibilityDirty = false
        ui.gridLayoutWidth = nil
        Fn.LayoutStatsGrid()
    end
end

function FBT:Refresh()
    self:RefreshHeader()
    if Fn.IsSeparateStatsMode() or Fn.ShouldShowEmbeddedStats() then
        self:RefreshStats()
    end
end

function FBT:RequestRefresh(statsOnly)
    if statsOnly then
        S.refreshStats = true
    else
        S.refreshHeader = true
        S.refreshStats = true
    end
    if S.refreshQueued then
        return
    end
    S.refreshQueued = true
    if not (C_Timer and C_Timer.After) then
        S.refreshQueued = false
        S.refreshHeader = false
        S.refreshStats = false
        self:Refresh()
        return
    end
    local delay = 0
    if _G.InCombatLockdown then
        local ok, locked = pcall(_G.InCombatLockdown)
        if ok and locked then
            delay = 0.35
        end
    end
    C_Timer.After(delay, function()
        S.refreshQueued = false
        local doHeader = S.refreshHeader
        local doStats = S.refreshStats
        S.refreshHeader = false
        S.refreshStats = false
        if not FBT.db or not ui.card then
            return
        end
        if doHeader then
            FBT:RefreshHeader()
        end
        if doStats and (Fn.IsSeparateStatsMode() or Fn.ShouldShowEmbeddedStats()) then
            FBT:RefreshStats()
        end
    end)
end

function Fn.ReparentStatsTo(parent, hostFrame)
    if not ui.stats or not parent then
        return
    end
    ui.stats:SetParent(parent)
    ui.statsHost = hostFrame or parent
    ui.gridLayoutWidth = nil
    if ui.panel and parent == ui.panel then
        ui.stats:ClearAllPoints()
        ui.stats:SetPoint("TOPLEFT", parent, "TOPLEFT", C.PAD, -28)
        ui.stats:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", -C.PAD, 20)
        Fn.LayoutStatsGrid()
    end
end

function FBT:ApplyStatsDisplayMode()
    if not ui.card or not self.db then
        return
    end
    local separate = Fn.IsSeparateStatsMode()
    if separate then
        if not ui.panel then
            self:CreateStatsPanel()
        end
        self:SetExpanded(false)
        Fn.ReparentStatsTo(ui.panel, ui.panel)
        ui.stats:SetAlpha(1)
        ui.stats:Show()
        Fn.SetStatsInteractive(true)
        ui.panel:Show()
        self:RestorePanelPosition()
        if ui.panelGrip then
            ui.panelGrip:SetShown(not self.db.panelLocked)
        end
    else
        if ui.panel then
            ui.panel:Hide()
        end
        Fn.ReparentStatsTo(ui.card, ui.card)
        self:UpdateFrameOrientation(self:ResolveGrowthDirection(false), false)
        if Fn.IsIslandMode() then
            self:ApplyIslandMode()
        elseif self.db.expandTrigger == "HOVER" and not self:IsHoverOverUI() then
            self:SetExpanded(false)
        elseif ui.expanded then
            ui.stats:Show()
            self:RefreshStats()
            Fn.EnsureAnim()
        else
            ui.stats:Hide()
            ui.stats:SetAlpha(0)
            Fn.SetStatsInteractive(false)
            ui.currentHeight = Fn.CardCollapsedHeight()
            ui.targetHeight = Fn.CardCollapsedHeight()
            ui.card:SetHeight(Fn.CardCollapsedHeight())
        end
    end
    self:RefreshStats()
    if ui.moversUnlocked and self.ShowMoverChrome then
        self:ShowMoverChrome()
    end
end

function FBT:ApplySettings(key)
    if self.SyncProfileDB then
        self:SyncProfileDB()
    end
    if key == nil and self.KillStreak and self.KillStreak.ApplySettings then
        self.KillStreak:ApplySettings()
    end
    if not ui.card or not self.db then
        return
    end
    if self.db.enabled == false and (key == nil or key == "enabled") then
        self:ApplyVisibility()
        return
    end
    if key == nil or key == "barStyle" or key == "xpColor" or key == "restedColor" or key == "repColor" then
        ui.barKind = nil
        self:ApplyChrome()
    end
    if key == nil or key == "cardHeight" or key == "barTextSize" or key == "barLayout" then
        ui.headerBarMode = nil
        self:ApplyCardHeight()
        if key == "barLayout" and Fn.IsIslandMode() then
            self:ApplyIslandMode()
        end
    end
    if key == nil or key == "width" then
        self:ApplyCardWidth()
    end
    if key == nil or key == "scale" then
        self:ApplyScale()
    end
    if key == "autoTrackRep" then
        S.factionScanReady = false
    end
    -- Visual toggles should not re-anchor the card. Position, lock, and
    -- growth still restore from saved points.
    if key == nil or key == "growthDirection" or key == "isLocked" then
        self:RestoreCardPosition()
    end
    if key == nil or key == "panelLocked" or key == "statsDisplayMode" then
        if ui.panel then
            self:RestorePanelPosition()
        end
    end
    if ui.grip and (key == nil or key == "isLocked") then
        ui.grip:SetShown((ui.moversUnlocked or not self.db.isLocked) and not Fn.IsIslandPill())
    end
    if ui.panelGrip and (key == nil or key == "panelLocked" or key == "statsDisplayMode") then
        ui.panelGrip:SetShown((ui.moversUnlocked or not self.db.panelLocked) and Fn.IsSeparateStatsMode())
    end
    if key == nil or key == "statsDisplayMode" then
        self:ApplyStatsDisplayMode()
    end
    if key == nil or key == "islandMode" or key == "islandCollapsedWidth" or key == "islandHoverDelay" then
        self:ApplyIslandMode()
    end
    if (key == nil or key == "expandTrigger") and not Fn.IsIslandMode() and self.db.expandTrigger == "HOVER" and not self:IsHoverOverUI() then
        if not Fn.IsSeparateStatsMode() then
            self:SetExpanded(false)
        end
    end
    if key == nil or key == "showXPBar" or key == "showRepBar" then
        ui.headerBarMode = nil
        S.headerDual = false
        ui.barKind = nil
        ui.repCur = nil
        ui.repMax = nil
    end
    if key == nil or key == "showQuestXPFill" or key == "showQuestXPMark" or key == "showQuestRepFill" or key == "showQuestRepMark" then
        self:UpdateQuestPredictionOverlays()
    end
    if key == nil or key == "enabled" then
        self:ApplyVisibility()
        self:SyncTrackingEvents()
    end
    self:Refresh()
end

function FBT:ToggleLock()
    local db = self.db
    if not db then
        return
    end
    local Lib = _G.XiusCoreSettingsLib
    if Fn.IsSeparateStatsMode() then
        db.panelLocked = not db.panelLocked
        self:ApplySettings("panelLocked")
        if db.panelLocked then
            self:SetFrameMovers(false)
            if Lib and Lib.NoteFramesLocked then
                Lib:NoteFramesLocked()
            end
            self:Print("Stats box locked.")
        else
            self:Print("Stats box unlocked.")
        end
        return
    end
    db.isLocked = not db.isLocked
    self:ApplySettings("isLocked")
    if db.isLocked then
        self:SetFrameMovers(false)
        if Lib and Lib.NoteFramesLocked then
            Lib:NoteFramesLocked()
        end
        self:Print("Card locked.")
    else
        self:Print("Card unlocked.")
    end
end

function FBT:ResetSession()
    -- Session-only reset. Lifetime TTL OVERALL inputs (levelXPMax, playedTotal)
    -- live on XiusXPRepTrackerDB.accountLeveling and are intentionally untouched.
    Fn.PersistPlayedToSaved()
    session.startTime = GetTime()
    session.xpEarned = 0
    session.killXP = {}
    session.questXP = {}
    session.avgKillXP = 0
    session.avgQuestXP = 0
    session.awaitNewLevelXP = nil
    session.preWrapXP = nil
    session.preWrapMax = nil
    session.preWrapAt = nil
    session.moneyReady = false
    session.startMoney = 0
    Fn.EnsureMoneyBaseline()
    Fn.SnapshotXP()
    Fn.CacheFactionBaseline(true)
    self:Print("Session timers, XP, gold, quests, and reputation baselines have been reset.")
    self:Refresh()
end

function Fn.SettleHUDTime()
    Fn.TickCareerActiveTime()
    Fn.TickAccountLeveling()
end

function Fn.EnsureSessionTicker()
    local function Visible(widget)
        if not widget then return false end
        local shown = widget:IsVisible()
        return not Fn.ValueHidden(shown) and shown
    end
    local visible = Visible(ui.card) or Visible(ui.panel)
    if not visible or not session.active or (FBT.db and FBT.db.enabled == false) then
        if S.ticker then
            S.ticker:Cancel()
            S.ticker = nil
            Fn.SettleHUDTime()
        end
        return
    end
    if S.ticker then
        return
    end
    if S.clockDisabled then
        S.careerLastTickAt, S.accountLastTickAt = GetTime(), GetTime()
        S.clockDisabled = nil
    end
    if not (C_Timer and C_Timer.NewTicker) then
        return
    end
    Fn.SettleHUDTime()
    local sweep = 0
    S.playedPersistTick = 0
    S.ticker = C_Timer.NewTicker(1.0, function()
        Fn.SettleHUDTime()
        local farm = FBT.Farm
        if farm and (farm:IsRunning() or farm.inFarmInstance) then farm:RefreshHUD() end
        S.playedPersistTick = (S.playedPersistTick or 0) + 1
        if S.playedPersistTick >= 30 then
            S.playedPersistTick = 0
            Fn.PersistPlayedToSaved()
        end
        local cardShown = ui.card and ui.card:IsShown()
        if not ui.card or Fn.ValueHidden(cardShown) or not cardShown then
            return
        end
        sweep = sweep + 1
        if sweep >= 5 then
            sweep = 0
            FBT:HideBlizzardTrackingBars()
        end
        local xpShown = ui.xpBar and ui.xpBar:IsShown()
        if ui.xpBar and not Fn.ValueHidden(xpShown) and xpShown then
            local restNow = Fn.CurrentRestXP()
            if ui.restSeen ~= restNow then
                ui.restSeen = restNow
                FBT:UpdateRestedOverlay()
            end
        end
        if Fn.IsSeparateStatsMode() or ui.expanded then
            FBT:RefreshStats()
        end
    end)
end

function FBT:StartSession()
    if self.db and self.db.enabled == false then
        self:RestoreBlizzardTrackingBars()
    else
        self:HideBlizzardTrackingBars(true)
    end
    if session.active then
        Fn.SeedSessionPlayedFromSaved()
        Fn.CacheFactionBaseline(false)
        Fn.EnsureMoneyBaseline()
        Fn.EnsureSessionTicker()
        if Fn.OnXPUpdate then
            Fn.OnXPUpdate()
        else
            Fn.SnapshotXP()
            self:Refresh()
        end
        return
    end
    session.startTime = GetTime()
    session.xpEarned = 0
    session.killXP = {}
    session.questXP = {}
    session.avgKillXP = 0
    session.avgQuestXP = 0
    session.awaitNewLevelXP = nil
    session.preWrapXP = nil
    session.preWrapMax = nil
    session.preWrapAt = nil
    session.moneyReady = false
    session.startMoney = 0
    Fn.EnsureMoneyBaseline()
    Fn.SnapshotXP()
    session.active = true
    Fn.CacheFactionBaseline(true)
    Fn.EnsureAccountLeveling()
    local acctChar = Fn.EnsureAccountCharacter()
    Fn.AccountSeedFromCareerStats()
    -- Restore lifetime /played from SV immediately so TTL OVERALL works before TIME_PLAYED_MSG.
    Fn.SeedSessionPlayedFromSaved()
    Fn.RequestPlayedTime(true)
    Fn.QueueQuestPredictionScan(true)
    local now = GetTime()
    S.accountLastTickAt = now
    S.accountLevelEnteredAt = now
    if acctChar and not acctChar.levelEnteredAt then
        acctChar.levelEnteredAt = now
    end
    -- Do not seed accountLastXPAt here — idle uses levelEnteredAt until real XP lands.
    S.accountAvgDirty = true
    if S.ticker then
        S.ticker:Cancel()
        S.ticker = nil
    end
    Fn.EnsureSessionTicker()
    self:Refresh()
end

Fn.OpenSettingsFromUI = function()
    if FBT.OpenOptions then
        FBT:OpenOptions()
    end
end

Fn.OnCardEnter = function()
    local db = FBT.db
    if not db or Fn.IsSeparateStatsMode() then
        return
    end
    S.hideToken = S.hideToken + 1
    if Fn.IsIslandMode() then
        FBT:SetIslandHovered(true)
        return
    end
    if db.expandTrigger ~= "HOVER" then
        return
    end
    FBT:SetExpanded(true)
end

Fn.OnCardLeave = function()
    local db = FBT.db
    if not db or Fn.IsSeparateStatsMode() then
        return
    end
    if Fn.IsIslandMode() then
        FBT:ScheduleCollapse()
        return
    end
    if db.expandTrigger ~= "HOVER" then
        return
    end
    FBT:ScheduleCollapse()
end

function Fn.OnCardMouseDown(_, button)
    local db = FBT.db
    if not db then
        return
    end
    if button == "RightButton" then
        if Fn.IsOverStatsButton() then
            return
        end
        Fn.OpenSettingsFromUI()
        return
    end
    if button ~= "LeftButton" then
        return
    end
    if Fn.IsOverStatsButton() then
        return
    end
    if ui.grip and ui.grip:IsShown() and Fn.FrameIsMouseOver(ui.grip) then
        return
    end
    if ui.moversUnlocked and not (Fn.InCombatLocked()) then
        ui.moving = true
        ui.card:StartMoving()
        Fn.EnsureAnim()
        return
    end
    if not Fn.IsSeparateStatsMode() and db.expandTrigger == "CLICK" then
        FBT:ToggleExpanded()
    end
end

Fn.OnCardDragStop = function()
    if not ui.moving then
        return
    end
    ui.moving = false
    ui.card:StopMovingOrSizing()
    FBT:UpdateFrameOrientation(FBT:ResolveGrowthDirection(true), true)
    Fn.SavePosition()
end

function Fn.OnCardMouseUp(_, button)
    if button == "LeftButton" then
        Fn.OnCardDragStop()
    end
end

function Fn.OnPanelMouseDown(_, button)
    local db = FBT.db
    if not db then
        return
    end
    if button == "RightButton" then
        if Fn.IsOverStatsButton() then
            return
        end
        Fn.OpenSettingsFromUI()
        return
    end
    if button ~= "LeftButton" then
        return
    end
    if Fn.IsOverStatsButton() then
        return
    end
    if ui.panelGrip and ui.panelGrip:IsShown() and Fn.FrameIsMouseOver(ui.panelGrip) then
        return
    end
    if ui.moversUnlocked and not (Fn.InCombatLocked()) then
        ui.panelMoving = true
        ui.panel:StartMoving()
        ui.panel:SetScript("OnUpdate", Fn.PanelOnUpdate)
    end
end

Fn.OnPanelDragStop = function()
    if not ui.panelMoving then
        return
    end
    ui.panelMoving = false
    ui.panel:StopMovingOrSizing()
    Fn.SavePanelPosition()
end

function Fn.OnPanelMouseUp(_, button)
    if button == "LeftButton" then
        Fn.OnPanelDragStop()
    end
end

function Fn.BuildStatsContent(parent)
    local stats = CreateFrame("Frame", nil, parent)
    if stats.SetClipsChildren then
        stats:SetClipsChildren(false)
    end
    stats:SetPoint("TOPLEFT", parent, "TOPLEFT", C.PAD, -C.PAD)
    stats:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", -C.PAD, C.PAD)
    stats:SetAlpha(0)
    stats:Hide()

    local function MakeActionButton(label, width)
        local btn
        local okBtn, created = pcall(CreateFrame, "Button", nil, stats, "UIPanelButtonTemplate")
        if okBtn and created then
            btn = created
            btn:SetSize(width, Fn.DrawerControlRowHeight())
            btn:SetText(label)
            local fs = btn.GetFontString and btn:GetFontString()
            if fs then
                Fn.SetFont(fs, GameFontNormalSmall, Fn.StatValueSize())
                btn.text = fs
            end
            btn:SetScript("OnEnter", function()
                Fn.OnCardEnter()
            end)
            btn:SetScript("OnLeave", function()
                Fn.OnCardLeave()
            end)
        else
            btn = CreateFrame("Button", nil, stats, "BackdropTemplate")
            btn:SetSize(width, Fn.DrawerControlRowHeight())
            Fn.StyleMeterButton(btn, function(_, entering)
                if entering then
                    Fn.OnCardEnter()
                else
                    Fn.OnCardLeave()
                end
            end)
            local text = btn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
            text:SetPoint("CENTER", 0, 0)
            Fn.SetFont(text, GameFontNormalSmall, Fn.StatValueSize())
            text:SetTextColor(COLOR.gold[1], COLOR.gold[2], COLOR.gold[3], 1)
            text:SetText(label)
            btn.text = text
        end
        btn:EnableMouse(false)
        return btn
    end

    -- Compact top control row: Reset + gear share one strip.
    local resetBtn = MakeActionButton("Reset", 56)
    resetBtn:SetPoint("TOPLEFT", 0, 0)
    resetBtn:RegisterForClicks("LeftButtonUp")
    resetBtn:SetScript("OnClick", function()
        FBT:ResetSession()
    end)

    local settingsBtn = Fn.MakeGearButton(stats, Fn.DrawerControlRowHeight(), true)
    settingsBtn:SetPoint("LEFT", resetBtn, "RIGHT", 4, 0)
    settingsBtn:EnableMouse(false)

    local grid = CreateFrame("Frame", nil, stats)
    if grid.SetClipsChildren then
        grid:SetClipsChildren(false)
    end
    -- Gap under Reset / gear so Row 1 label tops are never flush-clipped.
    grid:SetPoint("TOPLEFT", resetBtn, "BOTTOMLEFT", 0, -Fn.DrawerCtrlGap())
    grid:SetPoint("BOTTOMRIGHT", stats, "BOTTOMRIGHT", 0, C.DRAWER_BOTTOM_PAD)

    local cols = {}
    local colH = (C.STAT_CELL_FULL_H or (C.STAT_CELL_H + C.STAT_CELL_TOP_INSET + C.STAT_CELL_BOTTOM_INSET)) * 2 + Fn.StatPairGap()
    for i = 1, C.NUM_COLUMNS do
        cols[i] = CreateFrame("Frame", nil, grid)
        if cols[i].SetClipsChildren then
            cols[i]:SetClipsChildren(false)
        end
        cols[i]:SetHeight(colH)
    end
    ui.grid = grid
    ui.statCols = cols
    grid:SetScript("OnSizeChanged", function()
        Fn.LayoutStatsGrid()
    end)

    local function PlacePair(col, top, bottom)
        top:SetParent(col)
        bottom:SetParent(col)
        top:ClearAllPoints()
        bottom:ClearAllPoints()
        top:SetPoint("TOPLEFT", col, "TOPLEFT", 0, 0)
        top:SetPoint("RIGHT", col, "RIGHT", 0, 0)
        bottom:SetPoint("TOPLEFT", top, "BOTTOMLEFT", 0, -Fn.StatPairGap())
        bottom:SetPoint("RIGHT", col, "RIGHT", 0, 0)
        col.statTop = top
        col.statBottom = bottom
    end

    local statSessionXP = Fn.MakeStat(cols[1])
    local statSessionTime = Fn.MakeStat(cols[1])
    PlacePair(cols[1], statSessionXP, statSessionTime)

    local statRested = Fn.MakeStat(cols[2])
    local statTTL = Fn.MakeStat(cols[2])
    PlacePair(cols[2], statRested, statTTL)

    local statXPHour = Fn.MakeStat(cols[3])
    local statKTL = Fn.MakeStat(cols[3])
    PlacePair(cols[3], statXPHour, statKTL)

    local statQTL = Fn.MakeStat(cols[4])
    local statRepSess = Fn.MakeStat(cols[4])
    PlacePair(cols[4], statQTL, statRepSess)

    local statGoldHour = Fn.MakeStat(cols[5])
    local statGoldSess = Fn.MakeStat(cols[5])
    PlacePair(cols[5], statGoldHour, statGoldSess)

    local statRepHour = Fn.MakeStat(cols[6])
    local statNextRank = Fn.MakeStat(cols[6])
    PlacePair(cols[6], statRepHour, statNextRank)

    local statTimeLevel = Fn.MakeStat(cols[7])
    local statTimePlayed = Fn.MakeStat(cols[7])
    PlacePair(cols[7], statTimeLevel, statTimePlayed)

    local statOverallTTL = Fn.MakeStat(cols[8])
    statOverallTTL:SetParent(cols[8])
    statOverallTTL:ClearAllPoints()
    statOverallTTL:SetPoint("TOPLEFT", cols[8], "TOPLEFT", 0, 0)
    statOverallTTL:SetPoint("RIGHT", cols[8], "RIGHT", 0, 0)
    cols[8].statTop = statOverallTTL
    cols[8].statBottom = nil
    statOverallTTL:EnableMouse(false)
    statOverallTTL:SetScript("OnEnter", function(self)
        if Fn.OnCardEnter then
            Fn.OnCardEnter()
        end
        if not ui.statsInteractive then
            return
        end
        local title, body = Fn.BuildOverallTTLTooltip()
        FBT:ShowTooltip(self, title, body, 240)
    end)
    statOverallTTL:SetScript("OnLeave", function()
        FBT:HideTooltip()
        if Fn.OnCardLeave then
            Fn.OnCardLeave()
        end
    end)

    ui.stats = stats
    ui.resetBtn = resetBtn
    ui.resetBtnText = resetBtn.text
    ui.settingsBtn = settingsBtn
    ui.statSessionXP = statSessionXP
    ui.statSessionTime = statSessionTime
    ui.statRested = statRested
    ui.statTTL = statTTL
    ui.statOverallTTL = statOverallTTL
    ui.statXPHour = statXPHour
    ui.statKTL = statKTL
    ui.statQTL = statQTL
    ui.statGoldHour = statGoldHour
    ui.statGoldSess = statGoldSess
    ui.statRepHour = statRepHour
    ui.statNextRank = statNextRank
    ui.statRepSess = statRepSess
    ui.statTimeLevel = statTimeLevel
    ui.statTimePlayed = statTimePlayed
    ui.allStats = {
        statSessionXP, statSessionTime,
        statRested, statTTL,
        statOverallTTL,
        statXPHour, statKTL,
        statQTL, statRepSess,
        statGoldHour, statGoldSess,
        statRepHour, statNextRank,
        statTimeLevel, statTimePlayed,
    }
    return stats
end

function Fn.MoverColor()
    local core = _G.XiusCore
    local accent = core and core.Media and core.Media.accent
    if type(accent) == "table" then
        return accent[1] or 1, accent[2] or 0.82, accent[3] or 0
    end
    return 1, 0.82, 0
end

function Fn.BindMoverOverlay(host, kind)
    if not host then
        return nil
    end
    if host.xiusMover then
        return host.xiusMover
    end
    local overlay = CreateFrame("Frame", nil, host)
    overlay:SetAllPoints(host)
    overlay:SetFrameLevel((host:GetFrameLevel() or 0) + 40)
    overlay:EnableMouse(true)
    overlay.fill = overlay:CreateTexture(nil, "BACKGROUND")
    overlay.fill:SetAllPoints()
    overlay.fill:SetColorTexture(0.04, 0.03, 0.01, 0.28)
    overlay.edges = {}
    for _, side in ipairs({
        { "TOPLEFT", "TOPRIGHT", true },
        { "BOTTOMLEFT", "BOTTOMRIGHT", true },
        { "TOPLEFT", "BOTTOMLEFT", false },
        { "TOPRIGHT", "BOTTOMRIGHT", false },
    }) do
        local line = overlay:CreateTexture(nil, "BORDER")
        line:SetColorTexture(0.86, 0.72, 0.34, 0.9)
        line:SetPoint(side[1], overlay, side[1], 0, 0)
        line:SetPoint(side[2], overlay, side[2], 0, 0)
        if side[3] then
            line:SetHeight(2)
        else
            line:SetWidth(2)
        end
        overlay.edges[#overlay.edges + 1] = line
    end
    local text = overlay:CreateFontString(nil, "OVERLAY")
    text:SetPoint("CENTER", overlay, "CENTER", 0, 0)
    text:SetJustifyH("CENTER")
    text:SetJustifyV("MIDDLE")
    Fn.SetFont(text, GameFontHighlight, 12, "OUTLINE")
    overlay.label = text
    overlay:SetScript("OnMouseDown", function(_, button)
        if button ~= "LeftButton" or not ui.moversUnlocked then
            return
        end
        if Fn.InCombatLocked() then
            return
        end
        if kind == "card" then
            ui.moving = true
            host:StartMoving()
            Fn.EnsureAnim()
        else
            ui.panelMoving = true
            host:StartMoving()
            host:SetScript("OnUpdate", Fn.PanelOnUpdate)
        end
    end)
    overlay:SetScript("OnMouseUp", function(_, button)
        if button ~= "LeftButton" then
            return
        end
        if kind == "card" then
            Fn.OnCardDragStop()
        else
            Fn.OnPanelDragStop()
        end
    end)
    overlay:Hide()
    host.xiusMover = overlay
    return overlay
end

function FBT:RefreshMoverChrome()
    local r, g, b = Fn.MoverColor()
    local function Paint(host, caption, kind)
        local overlay = Fn.BindMoverOverlay(host, kind)
        if not overlay then
            return
        end
        overlay.label:SetText(caption)
        overlay.label:SetTextColor(r, g, b, 1)
        overlay:SetBackdropBorderColor(r, g, b, 1)
    end
    Paint(ui.card, "XP / Rep\nDrag to move", "card")
    Paint(ui.panel, "XP Stats\nDrag to move", "panel")
end

function FBT:ShowMoverChrome()
    self:RefreshMoverChrome()
    if ui.card and ui.card.xiusMover then
        if not ui.card:IsShown() then
            ui.card:Show()
        end
        ui.card.xiusMover:Show()
        if ui.grip then
            ui.grip:SetFrameLevel(ui.card.xiusMover:GetFrameLevel() + 2)
            ui.grip:Show()
        end
    end
    if ui.panel and ui.panel.xiusMover then
        if Fn.IsSeparateStatsMode() then
            if not ui.panel:IsShown() then
                ui.panel:Show()
            end
            ui.panel.xiusMover:Show()
            if ui.panelGrip then
                ui.panelGrip:SetFrameLevel(ui.panel.xiusMover:GetFrameLevel() + 2)
                ui.panelGrip:Show()
            end
        else
            ui.panel.xiusMover:Hide()
        end
    end
end

function FBT:HideMoverChrome()
    if ui.card and ui.card.xiusMover then
        ui.card.xiusMover:Hide()
    end
    if ui.panel and ui.panel.xiusMover then
        ui.panel.xiusMover:Hide()
    end
end

function FBT:SetFrameMovers(unlocked)
    unlocked = unlocked and true or false
    if not ui.card then
        self.pendingMovers = unlocked
        return
    end
    local was = ui.moversUnlocked and true or false
    if was == unlocked then
        if unlocked then
            self:ShowMoverChrome()
        end
        return
    end
    ui.moversUnlocked = unlocked
    if unlocked then
        self:ShowMoverChrome()
        return
    end
    if ui.moving then
        Fn.OnCardDragStop()
    end
    if ui.panelMoving then
        Fn.OnPanelDragStop()
    end
    Fn.SavePosition()
    if ui.panel then
        Fn.SavePanelPosition()
    end
    self:HideMoverChrome()
    if self.db and self.db.enabled == false then
        self:ApplyVisibility()
    end
    if ui.grip then
        ui.grip:SetShown(not (self.db and self.db.isLocked))
    end
    if ui.panelGrip then
        ui.panelGrip:SetShown((not (self.db and self.db.panelLocked)) and Fn.IsSeparateStatsMode())
    end
end

function FBT:RegisterFrameMovers()
    local core = _G.XiusCore or _G.XiusCoreSettingsLib
    if not core or not core.RegisterMover or not ui.card then
        return
    end
    core:RegisterMover("xp", ui.card, "XP / Rep", function(isUnlocked)
        FBT:SetFrameMovers(isUnlocked and true or false)
    end, function()
        local saved, defs = FBT.db, FBT.defaults
        if saved and defs then
            saved.point = defs.point
            saved.relativePoint = defs.relativePoint
            saved.x = defs.x
            saved.y = defs.y
            saved.width = defs.width
        end
        FBT:RestoreCardPosition()
    end, function()
        Fn.SavePosition()
    end)
    if ui.panel then
        core:RegisterMover("xpPanel", ui.panel, "XP Stats", function(isUnlocked)
            FBT:SetFrameMovers(isUnlocked and true or false)
        end, function()
            local saved, defs = FBT.db, FBT.defaults
            if saved and defs then
                saved.panelPoint = defs.panelPoint
                saved.panelRelativePoint = defs.panelRelativePoint
                saved.panelX = defs.panelX
                saved.panelY = defs.panelY
                saved.panelWidth = defs.panelWidth
            end
            FBT:RestorePanelPosition()
        end, function()
            Fn.SavePanelPosition()
        end)
    end
    if self.pendingMovers ~= nil then
        local pending = self.pendingMovers
        self.pendingMovers = nil
        self:SetFrameMovers(pending)
    end
end

function FBT:CreateStatsPanel()
    if ui.panel then
        return
    end

    local panel = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
    panel:SetSize(C.PANEL_WIDTH, C.PANEL_HEIGHT)
    panel:SetFrameStrata("MEDIUM")
    panel:SetFrameLevel(85)
    panel:SetClampedToScreen(true)
    panel:SetMovable(true)
    panel:SetResizable(true)
    if panel.SetResizeBounds then
        panel:SetResizeBounds(C.PANEL_MIN_WIDTH, C.PANEL_HEIGHT, C.PANEL_MAX_WIDTH, C.PANEL_HEIGHT + 20)
    else
        if panel.SetMinResize then
            panel:SetMinResize(C.PANEL_MIN_WIDTH, C.PANEL_HEIGHT)
        end
        if panel.SetMaxResize then
            panel:SetMaxResize(C.PANEL_MAX_WIDTH, C.PANEL_HEIGHT + 20)
        end
    end
    panel:EnableMouse(true)
    if panel.SetDontSavePosition then
        panel:SetDontSavePosition(true)
    end
    if panel.SetUserPlaced then
        pcall(panel.SetUserPlaced, panel, false)
    end
    Fn.ApplyCardBackdrop(panel)
    panel:SetPoint("CENTER", UIParent, "CENTER", 0, 80)
    panel:Hide()

    local title = panel:CreateFontString(nil, "OVERLAY")
    title:SetPoint("TOPLEFT", 10, -7)
    Fn.SetFont(title, GameFontNormal, 12)
    title:SetTextColor(COLOR.gold[1], COLOR.gold[2], COLOR.gold[3], 1)
    title:SetText("Session Stats")
    ui.panelTitle = title

    local grip = CreateFrame("Frame", nil, panel)
    grip:SetSize(6, 14)
    grip:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", 0, 0)
    grip:EnableMouse(true)
    grip:SetFrameLevel(panel:GetFrameLevel() + 5)
    local gripTex = grip:CreateTexture(nil, "OVERLAY")
    gripTex:SetColorTexture(1, 1, 1, 0.12)
    gripTex:SetAllPoints()
    grip:SetScript("OnMouseDown", function(_, button)
        if button ~= "LeftButton" or (FBT.db and FBT.db.panelLocked) then
            return
        end
        local startX = GetCursorPosition()
        local startW = panel:GetWidth()
        local startScale = panel:GetEffectiveScale()
        if Fn.ValueHidden(startX) or Fn.ValueHidden(startW) or Fn.ValueHidden(startScale) then
            return
        end
        ui.panelSizing = true
        ui.panelSizeStartX = startX
        ui.panelSizeStartW = startW
        ui.panelSizeScale = startScale
        panel:SetScript("OnUpdate", Fn.PanelOnUpdate)
    end)

    panel:SetScript("OnMouseDown", Fn.OnPanelMouseDown)
    panel:SetScript("OnMouseUp", Fn.OnPanelMouseUp)
    panel:SetScript("OnHide", function()
        if ui.panelMoving then
            Fn.OnPanelDragStop()
        end
        if ui.panelSizing then
            ui.panelSizing = false
            Fn.SavePanelPosition()
            panel:SetScript("OnUpdate", nil)
        end
    end)
    panel:SetScript("OnSizeChanged", function()
        ui.gridLayoutWidth = nil
        Fn.LayoutStatsGrid()
    end)

    ui.panel = panel
    panel:HookScript("OnShow", Fn.EnsureSessionTicker)
    panel:HookScript("OnHide", Fn.EnsureSessionTicker)
    ui.panelGrip = grip
end

function FBT:CreateUI()
    if ui.card then
        return
    end

    local card = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
    card:SetSize(self.db and self.db.width or C.CARD_WIDTH, Fn.CardCollapsedHeight())
    card:SetFrameStrata("MEDIUM")
    card:SetFrameLevel(80)
    card:SetClampedToScreen(true)
    card:SetMovable(true)
    card:SetResizable(true)
    if card.SetResizeBounds then
        card:SetResizeBounds(C.MIN_WIDTH, C.HEIGHT_COLLAPSED, C.MAX_WIDTH, 200)
    else
        if card.SetMinResize then
            card:SetMinResize(C.MIN_WIDTH, C.HEIGHT_COLLAPSED)
        end
        if card.SetMaxResize then
            card:SetMaxResize(C.MAX_WIDTH, 200)
        end
    end
    card:EnableMouse(true)
    if card.SetClipsChildren then
        card:SetClipsChildren(true)
    end
    if card.SetDontSavePosition then
        card:SetDontSavePosition(true)
    end
    if card.SetUserPlaced then
        pcall(card.SetUserPlaced, card, false)
    end
    Fn.ApplyCardBackdrop(card)
    -- Do not leave the card at CreateFrame's default CENTER of UIParent.
    -- RestoreCardPosition immediately overwrites this with SavedVariables.
    card:SetPoint("BOTTOM", UIParent, "BOTTOM", 0, 0)

    local createPad = Fn.CardPad()
    local createBadge = Fn.CompactBadgeSize()
    local createBarH = Fn.CompactBarHeight(false)
    local header = CreateFrame("Frame", nil, card)
    header:SetPoint("TOPLEFT", createPad, -createPad)
    header:SetPoint("TOPRIGHT", -createPad, -createPad)
    header:SetHeight(math.max(16, Fn.CardCollapsedHeight() - createPad * 2))

    local badge = CreateFrame("Button", nil, header, "BackdropTemplate")
    badge:SetSize(createBadge, createBadge)
    badge:SetPoint("LEFT", 0, 0)
    badge:SetBackdrop(BADGE_BACKDROP)
    badge:SetBackdropColor(0.08, 0.08, 0.10, 0.95)
    badge:SetBackdropBorderColor(212 / 255, 175 / 255, 55 / 255, 1)
    badge:EnableMouse(true)
    badge:RegisterForClicks("LeftButtonUp")
    badge:SetScript("OnEnter", function(self)
        if Fn.OnCardEnter then
            Fn.OnCardEnter()
        end
        Fn.ShowBadgeTooltip(self)
    end)
    badge:SetScript("OnLeave", function()
        FBT:HideTooltip()
        if Fn.OnCardLeave then
            Fn.OnCardLeave()
        end
    end)
    badge:SetScript("OnClick", function(self)
        if ui.barKind == "rep" then
            Fn.ToggleFactionPicker(self)
        elseif FBT.db and not Fn.IsSeparateStatsMode() and FBT.db.expandTrigger == "CLICK" then
            FBT:ToggleExpanded()
        end
    end)
    local gloss = badge:CreateTexture(nil, "ARTWORK")
    gloss:SetPoint("TOPLEFT", 2, -2)
    gloss:SetPoint("TOPRIGHT", -2, -2)
    gloss:SetHeight(1)
    gloss:SetColorTexture(1, 0.92, 0.7, 0.35)
    local levelText = badge:CreateFontString(nil, "OVERLAY")
    levelText:SetPoint("CENTER", 0, 0)
    Fn.SetFont(levelText, GameFontNormalLarge, 15, "OUTLINE")
    levelText:SetTextColor(1, 209 / 255, 0, 1)
    levelText:SetText("1")

    local barColumn = CreateFrame("Frame", nil, header)
    barColumn:SetPoint("LEFT", badge, "RIGHT", 6, 0)
    barColumn:SetPoint("RIGHT", header, "RIGHT", -2, 0)
    barColumn:SetPoint("TOP", header, "TOP", 0, 0)
    barColumn:SetPoint("BOTTOM", header, "BOTTOM", 0, 0)

    local leftLabel = barColumn:CreateFontString(nil, "OVERLAY")
    leftLabel:SetPoint("TOPLEFT", 0, 0)
    local createTextSize = Fn.BarTextSize()
    Fn.SetFont(leftLabel, GameFontHighlightSmall, createTextSize)
    leftLabel:SetTextColor(1, 1, 1, 1)
    leftLabel:SetJustifyH("LEFT")
    leftLabel:SetJustifyV("MIDDLE")
    leftLabel:SetText("Experience")

    local rightPct = barColumn:CreateFontString(nil, "OVERLAY")
    rightPct:SetPoint("TOPRIGHT", 0, 0)
    Fn.SetFont(rightPct, GameFontNormalSmall, createTextSize, "OUTLINE")
    rightPct:SetTextColor(COLOR.gold[1], COLOR.gold[2], COLOR.gold[3], 1)
    rightPct:SetJustifyH("RIGHT")
    rightPct:SetJustifyV("MIDDLE")
    rightPct:SetText("0.0%")
    leftLabel:SetPoint("RIGHT", rightPct, "LEFT", -6, 0)

    ui.header = header
    ui.barColumn = barColumn
    ui.rightPct = rightPct
    ui.leftLabel = leftLabel
    Fn.EnsureDingCheck()

    local xpBar = Fn.CreateThinBar(barColumn, createBarH)
    -- TOP of StatusBar sits 5px below the Experience / % text.
    xpBar:SetPoint("TOPLEFT", leftLabel, "BOTTOMLEFT", 0, -Fn.LabelGap())
    xpBar:SetPoint("TOPRIGHT", rightPct, "BOTTOMRIGHT", 0, -Fn.LabelGap())
    xpBar.bar:SetStatusBarColor(COLOR.xp[1], COLOR.xp[2], COLOR.xp[3], 1)
    xpBar:EnableMouse(true)
    xpBar:SetScript("OnEnter", function(self)
        if Fn.OnCardEnter then
            Fn.OnCardEnter()
        end
        Fn.ShowBarTooltip(self, "auto")
    end)
    xpBar:SetScript("OnLeave", function()
        FBT:HideTooltip()
        if Fn.OnCardLeave then
            Fn.OnCardLeave()
        end
    end)

    local repBar = Fn.CreateThinBar(barColumn, math.max(C.MIN_BAR_THICKNESS, createBarH - 2))
    repBar:SetPoint("TOPLEFT", xpBar, "BOTTOMLEFT", 0, -1)
    repBar:SetPoint("RIGHT", barColumn, "RIGHT", 0, 0)
    repBar.bar:SetStatusBarColor(COLOR.rep[1], COLOR.rep[2], COLOR.rep[3], 1)
    repBar:EnableMouse(true)
    repBar:SetScript("OnEnter", function(self)
        if Fn.OnCardEnter then
            Fn.OnCardEnter()
        end
        Fn.ShowBarTooltip(self, "rep")
    end)
    repBar:SetScript("OnLeave", function()
        FBT:HideTooltip()
        if Fn.OnCardLeave then
            Fn.OnCardLeave()
        end
    end)
    repBar:Hide()

    ui.card = card
    card:HookScript("OnShow", Fn.EnsureSessionTicker)
    card:HookScript("OnHide", Fn.EnsureSessionTicker)
    ui.header = header
    ui.badge = badge
    ui.levelText = levelText
    ui.barColumn = barColumn
    ui.leftLabel = leftLabel
    ui.rightPct = rightPct
    ui.xpBar = xpBar
    ui.repBar = repBar
    ui.expanded = false
    ui.currentHeight = Fn.CardCollapsedHeight()
    ui.targetHeight = Fn.CardCollapsedHeight()
    ui.growUp = true
    ui.statsHost = card

    Fn.BuildStatsContent(card)
    self:CreateStatsPanel()

    local grip = CreateFrame("Frame", nil, card)
    grip:SetSize(6, 14)
    grip:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", 0, 0)
    grip:EnableMouse(true)
    grip:SetFrameLevel(card:GetFrameLevel() + 5)
    local gripTex = grip:CreateTexture(nil, "OVERLAY")
    gripTex:SetColorTexture(1, 1, 1, 0.12)
    gripTex:SetAllPoints()
    grip:SetScript("OnMouseDown", function(_, button)
        if button ~= "LeftButton" or (FBT.db and FBT.db.isLocked) then
            return
        end
        local startX = GetCursorPosition()
        local startW = card:GetWidth()
        local startScale = card:GetEffectiveScale()
        if Fn.ValueHidden(startX) or Fn.ValueHidden(startW) or Fn.ValueHidden(startScale) then
            return
        end
        ui.sizing = true
        ui.sizeStartX = startX
        ui.sizeStartW = startW
        ui.sizeScale = startScale
        Fn.EnsureAnim()
    end)
    grip:SetScript("OnEnter", Fn.OnCardEnter)
    grip:SetScript("OnLeave", Fn.OnCardLeave)
    ui.grip = grip

    card:SetScript("OnEnter", Fn.OnCardEnter)
    card:SetScript("OnLeave", Fn.OnCardLeave)
    card:SetScript("OnMouseDown", Fn.OnCardMouseDown)
    card:SetScript("OnMouseUp", Fn.OnCardMouseUp)
    card:SetScript("OnHide", function(self)
        self:SetScript("OnUpdate", nil)
        Fn.CloseFactionPicker()
        if ui.moving then
            Fn.OnCardDragStop()
        end
        if ui.sizing then
            ui.sizing = false
            Fn.SavePosition()
        end
    end)
    ui.stats:SetScript("OnEnter", Fn.OnCardEnter)
    ui.stats:SetScript("OnLeave", Fn.OnCardLeave)

    self:RestoreCardPosition()
    Fn.LayoutStatsGrid()
    card:SetScript("OnSizeChanged", function(_, width)
        if Fn.ValueHidden(width) or type(width) ~= "number" or ui.cardLayoutWidth == width then
            return
        end
        ui.cardLayoutWidth = width
        Fn.LayoutStatsGrid()
    end)
    if ui.grip then
        ui.grip:SetShown(not (self.db and self.db.isLocked))
    end
    self:ApplyChrome()
    self:ApplyCardHeight()
    self:ApplyCardWidth()
    self:ApplyScale()
    if self.db and self.db.enabled == false then
        self:ApplyVisibility()
    else
        self:HideBlizzardTrackingBars()
        self:ApplyStatsDisplayMode()
        if Fn.IsIslandMode() then
            self:ApplyIslandMode()
        end
        self:Refresh()
    end
    self:RegisterFrameMovers()
    if C_Timer and C_Timer.After then
        C_Timer.After(0, function()
            FBT:RestoreCardPosition()
            if Fn.IsIslandMode() then
                FBT:ApplyIslandMode()
            end
            if Fn.IsSeparateStatsMode() then
                FBT:RestorePanelPosition()
                Fn.EnsureSeparateStatsAnchored()
            end
        end)
    end
end

function Fn.OnXPUpdate(overrideLevel)
    if not session.active then
        return
    end
    local xp = Fn.PublicNumber(UnitXP("player"), session.lastXP or 0)
    local level = Fn.PublicNumber(UnitLevel("player"), session.lastLevel or 1)
    overrideLevel = Fn.PublicNumber(overrideLevel, 0)
    if overrideLevel > level then
        level = overrideLevel
    end
    local maxXP = Fn.PublicNumber(UnitXPMax("player"), session.lastXPMax or 1)
    if maxXP <= 0 then
        maxXP = 1
    end
    local lastXP = session.lastXP or 0
    local lastLevel = session.lastLevel or level
    local lastMax = session.lastXPMax or maxXP

    -- If PLAYER_XP_UPDATE fires right as XP wraps around on level-up before UnitLevel increments,
    -- infer the level-up so lastXP/lastMax are not overwritten before PLAYER_LEVEL_UP arrives.
    if level == lastLevel and xp < lastXP and lastMax > 1 then
        if maxXP > lastMax then
            level = lastLevel + 1
        else
            -- UnitXP wrapped before UnitLevel / UnitXPMax updated; remember pre-wrap XP for PLAYER_LEVEL_UP.
            session.preWrapXP = lastXP
            session.preWrapMax = lastMax
            session.preWrapAt = GetTime()
        end
    end

    local deltaGained = 0
    if lastMax <= 1 or (level - lastLevel) > 1 then
        -- Uninitialized login snapshot or multi-level jump: resync without spiking session XP.
        session.awaitNewLevelXP = nil
        session.preWrapXP = nil
        session.preWrapMax = nil
        session.preWrapAt = nil
    elseif level > lastLevel then
        local baseXP = lastXP
        local baseMax = lastMax
        if session.preWrapXP and session.preWrapMax and session.preWrapAt and (GetTime() - session.preWrapAt) < 2.0 then
            baseXP = session.preWrapXP
            baseMax = session.preWrapMax
        end
        session.preWrapXP = nil
        session.preWrapMax = nil
        session.preWrapAt = nil
        local gained = math.max(0, baseMax - baseXP)
        -- Both XP and the bar max still match the pre-ding snapshot, so UnitXP
        -- has not moved to the new level yet. Count that XP on the next update.
        if xp == baseXP and maxXP == baseMax then
            session.awaitNewLevelXP = true
        else
            gained = gained + math.max(0, xp)
            session.awaitNewLevelXP = nil
        end
        deltaGained = gained
        session.xpEarned = (session.xpEarned or 0) + gained
        Fn.RecordCareerXP(lastLevel, math.max(0, baseMax - baseXP), baseMax)
        if not session.awaitNewLevelXP and xp > 0 then
            Fn.RecordCareerXP(level, xp, maxXP)
        end
    elseif level < lastLevel then
        session.awaitNewLevelXP = nil
        session.preWrapXP = nil
        session.preWrapMax = nil
        session.preWrapAt = nil
    elseif session.awaitNewLevelXP and (xp ~= lastXP or maxXP ~= lastMax) then
        deltaGained = math.max(0, xp)
        session.xpEarned = (session.xpEarned or 0) + deltaGained
        session.awaitNewLevelXP = nil
        Fn.RecordCareerXP(level, deltaGained, maxXP)
    elseif xp > lastXP then
        session.preWrapXP = nil
        session.preWrapMax = nil
        session.preWrapAt = nil
        deltaGained = xp - lastXP
        session.xpEarned = (session.xpEarned or 0) + deltaGained
        Fn.RecordCareerXP(level, deltaGained, maxXP)
    end

    if deltaGained > 0 then
        local now = GetTime()
        if session.pendingSecretKillAt and (now - session.pendingSecretKillAt) < 0.35 then
            session.pendingSecretKillAt = nil
            session.lastUnclaimedXPGain = nil
            Fn.AddKillXP(deltaGained)
        else
            session.lastUnclaimedXPGain = deltaGained
            session.lastUnclaimedXPAt = now
        end
    end

    if level > lastLevel and lastMax and lastMax > 0 then
        Fn.RecordLevelXPMax(lastLevel, lastMax)
    end
    session.lastXP = xp
    session.lastLevel = level
    session.lastXPMax = maxXP
    if maxXP > 0 then
        Fn.RecordLevelXPMax(level, maxXP)
    end
    if deltaGained > 0 then
        Fn.MarkAccountXPActivity()
    end
    FBT:RequestRefresh()
end

function Fn.FactionTotal()
    if C_Reputation and C_Reputation.GetNumFactions then
        local ok, count = pcall(C_Reputation.GetNumFactions)
        if ok and type(count) == "number" and not Fn.ValueHidden(count) then
            return count
        end
    end
    if GetNumFactions then
        local ok, count = pcall(GetNumFactions)
        if ok and type(count) == "number" and not Fn.ValueHidden(count) then
            return count
        end
    end
    return 0
end

function Fn.FactionRow(index)
    if C_Reputation and C_Reputation.GetFactionDataByIndex then
        local ok, data = pcall(C_Reputation.GetFactionDataByIndex, index)
        if not ok or type(data) ~= "table" or Fn.ValueHidden(data) then
            return nil
        end
        local id = data.factionID
        local standing = data.currentStanding
        if Fn.ValueHidden(id) or type(id) ~= "number" then
            id = 0
        end
        if Fn.ValueHidden(standing) or type(standing) ~= "number" then
            standing = nil
        end
        local header = (not Fn.ValueHidden(data.isHeader)) and data.isHeader and true or false
        local hasRep = (not Fn.ValueHidden(data.isHeaderWithRep)) and data.isHeaderWithRep and true or false
        local watched = (not Fn.ValueHidden(data.isWatched)) and data.isWatched and true or false
        local reaction = (not Fn.ValueHidden(data.reaction)) and type(data.reaction) == "number" and data.reaction or 0
        local nextThreshold = (not Fn.ValueHidden(data.nextReactionThreshold)) and type(data.nextReactionThreshold) == "number" and data.nextReactionThreshold or nil
        local isMaxed = reaction >= 8 and standing ~= nil and nextThreshold ~= nil and standing >= nextThreshold
        return id, standing, header and not hasRep, watched, isMaxed
    end
    if not GetFactionInfo then
        return nil
    end
    local ok, _, _, standingID, _, barMax, barValue, _, _, isHeader, _, hasRep, isWatched, _, factionID = pcall(GetFactionInfo, index)
    if not ok or Fn.ValueHidden(barValue) or Fn.ValueHidden(isHeader) or Fn.ValueHidden(factionID) then
        return nil
    end
    if type(factionID) ~= "number" then
        factionID = 0
    end
    if type(barValue) ~= "number" then
        barValue = nil
    end
    local reaction = (not Fn.ValueHidden(standingID)) and type(standingID) == "number" and standingID or 0
    local maxV = (not Fn.ValueHidden(barMax)) and type(barMax) == "number" and barMax or nil
    local isMaxed = reaction >= 8 and barValue ~= nil and maxV ~= nil and barValue >= maxV
    local headerOnly = (isHeader and true or false) and not ((not Fn.ValueHidden(hasRep)) and hasRep and true or false)
    return factionID, barValue, headerOnly, (not Fn.ValueHidden(isWatched)) and isWatched and true or false, isMaxed
end

function Fn.WatchFaction(index, factionID)
    if factionID and factionID > 0 and C_Reputation and C_Reputation.SetWatchedFactionByID then
        if pcall(C_Reputation.SetWatchedFactionByID, factionID) then
            return
        end
    end
    if SetWatchedFactionIndex and index then
        pcall(SetWatchedFactionIndex, index)
    end
end

function Fn.TrackReputationGain()
    if not FBT.db or not FBT.db.autoTrackRep then
        S.factionScanReady = false
        return
    end
    if FBT.db.autoTrackRepOnlyOutOfCombat and Fn.InCombatLocked() then
        return
    end
    local ignoreMaxed = FBT.db.autoTrackRepIgnoreExalted ~= false
    local bestIndex, bestID, bestDelta, bestPrev
    bestDelta = 0
    local count = Fn.FactionTotal()
    for i = 1, count do
        if not Fn.IsFactionRowInactive(i) then
            local id, standing, isHeader, isWatched, isMaxed = Fn.FactionRow(i)
            if id and id > 0 and not isHeader and type(standing) == "number" then
                local previous = factionStanding[id]
                factionStanding[id] = standing
                if S.factionScanReady and not (ignoreMaxed and isMaxed) then
                    local delta = 0
                    local prevBase = previous
                    if previous ~= nil and standing > previous then
                        delta = standing - previous
                    elseif previous == nil and standing > 0 then
                        delta = standing
                        prevBase = 0
                    end
                    if delta > 0 then
                        -- Preserve pre-gain standing in session baselines so auto-switching keeps the +delta earned.
                        if type(session.repBaselines) ~= "table" then
                            session.repBaselines = {}
                        end
                        local baseKey = tostring(id) .. ":standard"
                        if session.repBaselines[baseKey] == nil and prevBase ~= nil then
                            session.repBaselines[baseKey] = prevBase
                        end
                        if not isWatched and delta > bestDelta then
                            bestDelta = delta
                            bestIndex = i
                            bestID = id
                            bestPrev = prevBase
                        end
                    end
                end
            end
        end
    end
    S.factionScanReady = true
    if not bestID then
        return
    end
    if bestPrev ~= nil and type(session.repBaselines) == "table" then
        local baseKey = tostring(bestID) .. ":standard"
        if session.repBaselines[baseKey] == nil then
            session.repBaselines[baseKey] = bestPrev
        end
    end
    Fn.WatchFaction(bestIndex, bestID)
    S.watchedCache = nil
    S.watchedCacheValid = false
end

function Fn.SafeRegisterEvent(frame, eventName)
    if C_EventUtils and C_EventUtils.IsEventValid then
        if C_EventUtils.IsEventValid(eventName) then
            frame:RegisterEvent(eventName)
        end
    else
        pcall(frame.RegisterEvent, frame, eventName)
    end
end

function Fn.OnZoneUpdated()
    if FBT.db and FBT.db.enabled == false then
        return
    end
    Fn.SyncInstanceRunTimer()
    FBT:RequestRefresh(true)
end

function Fn.OnCombatEnter()
    if FBT.KillStreak and FBT.KillStreak.OnCombatEnter then
        FBT.KillStreak:OnCombatEnter()
    end
    if FBT.db and FBT.db.enabled == false then
        return
    end
    Fn.MarkCareerActivity()
end

function Fn.OnCombatLeave()
    if FBT.KillStreak and FBT.KillStreak.OnCombatLeave then
        FBT.KillStreak:OnCombatLeave()
    end
    if FBT.db and FBT.db.enabled == false then
        return
    end
    Fn.MarkCareerActivity()
    if S.pendingLayout then
        S.pendingLayout = false
        if FBT.ApplyScale then
            FBT:ApplyScale()
        end
        FBT:RestoreCardPosition()
        if Fn.IsSeparateStatsMode() then
            FBT:RestorePanelPosition()
        end
    end
    FBT:HideBlizzardTrackingBars(true)
end

function FBT:SyncTrackingEvents()
    local f = S.trackFrame
    if not f then
        return
    end
    Fn.SyncInstanceListeners()
    local xpOn = not (self.db and self.db.enabled == false)
    local streakOn = self.KillStreak and self.KillStreak.GetDB and self.KillStreak:GetDB()
    streakOn = streakOn and streakOn.enabled and true or false
    local live = {
        "PLAYER_XP_UPDATE",
        "PLAYER_LEVEL_UP",
        "UPDATE_FACTION",
        "PLAYER_MONEY",
        "PLAYER_UPDATE_RESTING",
    }
    for i = 1, #live do
        if xpOn then
            f:RegisterEvent(live[i])
        else
            f:UnregisterEvent(live[i])
        end
    end
    if xpOn or streakOn then
        f:RegisterEvent("CHAT_MSG_COMBAT_XP_GAIN")
        f:RegisterEvent("QUEST_TURNED_IN")
    else
        f:UnregisterEvent("CHAT_MSG_COMBAT_XP_GAIN")
        f:UnregisterEvent("QUEST_TURNED_IN")
    end
    local optional = {
        "UPDATE_EXHAUSTION",
        "MAJOR_FACTION_RENOWN_LEVEL_CHANGED",
        "EDIT_MODE_LAYOUT_UPDATED",
        "QUEST_LOG_UPDATE",
        "QUEST_ACCEPTED",
        "QUEST_REMOVED",
        "UNIT_QUEST_LOG_CHANGED",
        "PLAYER_REGEN_DISABLED",
        "PLAYER_REGEN_ENABLED",
    }
    for i = 1, #optional do
        if xpOn then
            Fn.SafeRegisterEvent(f, optional[i])
        else
            pcall(f.UnregisterEvent, f, optional[i])
        end
    end
    local core = _G.XiusCore
    if type(core) == "table" and type(core.RegisterCallback) == "function" then
        if xpOn or streakOn then
            core:RegisterCallback("XIUS_COMBAT_ENTER", S, Fn.OnCombatEnter)
            core:RegisterCallback("XIUS_COMBAT_LEAVE", S, Fn.OnCombatLeave)
            core:RegisterCallback("XIUS_ZONE_UPDATED", S, Fn.OnZoneUpdated)
        elseif type(core.UnregisterCallback) == "function" then
            core:UnregisterCallback("XIUS_COMBAT_ENTER", S)
            core:UnregisterCallback("XIUS_COMBAT_LEAVE", S)
            core:UnregisterCallback("XIUS_ZONE_UPDATED", S)
        end
        if xpOn then
            core:RegisterCallback("XIUS_QUESTLOG_UPDATED", S, S._onQuestLog or function()
                if FBT.db and FBT.db.enabled == false then
                    return
                end
                Fn.QueueQuestPredictionScan()
            end)
        elseif type(core.UnregisterCallback) == "function" then
            core:UnregisterCallback("XIUS_QUESTLOG_UPDATED", S)
        end
    end
end

function FBT:RegisterTracking()
    local f = CreateFrame("Frame")
    S.trackFrame = f
    f:RegisterEvent("PLAYER_XP_UPDATE")
    f:RegisterEvent("PLAYER_LEVEL_UP")
    f:RegisterEvent("UPDATE_FACTION")
    f:RegisterEvent("PLAYER_MONEY")
    f:RegisterEvent("CHAT_MSG_COMBAT_XP_GAIN")
    f:RegisterEvent("QUEST_TURNED_IN")
    f:RegisterEvent("PLAYER_ENTERING_WORLD")
    f:RegisterEvent("PLAYER_UPDATE_RESTING")
    f:RegisterEvent("TIME_PLAYED_MSG")
    f:RegisterEvent("PLAYER_LOGOUT")
    local core = _G.XiusCore
    local useCoreBus = type(core) == "table" and type(core.RegisterCallback) == "function"
    if useCoreBus then
        core:RegisterCallback("XIUS_COMBAT_ENTER", S, Fn.OnCombatEnter)
        core:RegisterCallback("XIUS_COMBAT_LEAVE", S, Fn.OnCombatLeave)
        core:RegisterCallback("XIUS_ZONE_UPDATED", S, Fn.OnZoneUpdated)
    else
        f:RegisterEvent("PLAYER_REGEN_DISABLED")
        f:RegisterEvent("PLAYER_REGEN_ENABLED")
        Fn.SafeRegisterEvent(f, "ZONE_CHANGED_NEW_AREA")
    end
    local useCoreQuest = useCoreBus and core.UseService and core:UseService("QuestCache")
    if useCoreQuest then
        S.questCache = useCoreQuest
        S._onQuestLog = function()
            if FBT.db and FBT.db.enabled == false then
                return
            end
            Fn.QueueQuestPredictionScan()
        end
        core:RegisterCallback("XIUS_QUESTLOG_UPDATED", S, S._onQuestLog)
    else
        Fn.SafeRegisterEvent(f, "QUEST_LOG_UPDATE")
        Fn.SafeRegisterEvent(f, "QUEST_ACCEPTED")
        Fn.SafeRegisterEvent(f, "QUEST_REMOVED")
        Fn.SafeRegisterEvent(f, "UNIT_QUEST_LOG_CHANGED")
    end
    Fn.SafeRegisterEvent(f, "UPDATE_EXHAUSTION")
    Fn.SafeRegisterEvent(f, "MAJOR_FACTION_RENOWN_LEVEL_CHANGED")
    Fn.SafeRegisterEvent(f, "EDIT_MODE_LAYOUT_UPDATED")
    Fn.SafeRegisterEvent(f, "UPDATE_INSTANCE_INFO")
    FBT:SyncTrackingEvents()
    f:SetScript("OnEvent", function(_, event, ...)
        -- Forward shared combat/XP/quest/world/level-up events to internal modules
        -- before XP card soft-disable so kill streaks & spell upgrade still work if the XP bar is hidden.
        if FBT.KillStreak then
            if event == "CHAT_MSG_COMBAT_XP_GAIN" then
                FBT.KillStreak:OnXPGain(...)
            elseif event == "QUEST_TURNED_IN" then
                FBT.KillStreak:OnQuestTurnedIn()
            elseif event == "PLAYER_ENTERING_WORLD" then
                FBT.KillStreak:OnEnteringWorld()
            end
        end
        if event == "PLAYER_LEVEL_UP" and FBT.SpellUpgrade and FBT.SpellUpgrade.OnLevelUp then
            FBT.SpellUpgrade.OnLevelUp()
        end
        if event == "CHAT_MSG_SYSTEM" then
            Fn.InstanceSystemMessage(...)
            return
        end
        if event == "PLAYER_TARGET_CHANGED" then
            if session.inInstance and not session.outdoorTimer then
                local visit = XiusXPRepTrackerCharDB.instanceVisit
                local uid = visit and Fn.InstanceZoneUID(visit.map)
                if uid and uid ~= visit.uid then Fn.SyncInstanceRunTimer() end
            end
            return
        end
        -- Soft-disable: keep PEW/LOGOUT/TIME_PLAYED for SV integrity; skip UI/session work.
        if FBT.db and FBT.db.enabled == false
            and event ~= "PLAYER_ENTERING_WORLD"
            and event ~= "PLAYER_LOGOUT"
            and event ~= "TIME_PLAYED_MSG"
            and event ~= "ADDON_LOADED" then
            if event == "ZONE_CHANGED_NEW_AREA" or event == "UPDATE_INSTANCE_INFO" then
                Fn.SyncInstanceRunTimer()
            end
            return
        end
        if event == "PLAYER_XP_UPDATE" then
            Fn.OnXPUpdate()
        elseif event == "QUEST_LOG_UPDATE" or event == "QUEST_ACCEPTED" or event == "QUEST_REMOVED" then
            Fn.QueueQuestPredictionScan()
        elseif event == "UNIT_QUEST_LOG_CHANGED" then
            local unit = ...
            if unit == nil or (not Fn.ValueHidden(unit) and unit == "player") then
                Fn.QueueQuestPredictionScan()
            end
        elseif event == "PLAYER_LEVEL_UP" then
            local newLevel = ...
            local oldLevel = session.lastLevel or (Fn.PublicNumber(newLevel, 1) - 1)
            Fn.InvalidateMaxLevelCache()
            -- Capture completed level's UnitXPMax before the bar rolls to the next tier.
            if session.lastXPMax and session.lastXPMax > 0 then
                Fn.RecordLevelXPMax(oldLevel, session.lastXPMax)
            end
            Fn.OnXPUpdate(newLevel)
            Fn.QueueQuestPredictionScan()
            Fn.AccountFinalizeLevelSplit(oldLevel)
            Fn.PersistPlayedToSaved()
            -- Level-/played resets; keep playedTotal + playedStamp so lifetime TTL stays continuous.
            session.playedLevel = 0
            Fn.RequestPlayedTime(true)
            FBT:EnsureMaxLevelReputation(true)
        elseif event == "TIME_PLAYED_MSG" then
            local total, levelTime = ...
            session.playedTotal = Fn.PublicNumber(total, 0)
            session.playedLevel = Fn.PublicNumber(levelTime, 0)
            session.playedStamp = GetTime()
            Fn.AccountSyncPlayed(session.playedTotal, session.playedLevel)
            Fn.RestorePlayedChatFrames()
            FBT:RequestRefresh(true)
        elseif event == "PLAYER_LOGOUT" then
        Fn.SettleHUDTime()
            Fn.AccountOnLogoutFlush()
        elseif event == "UPDATE_FACTION" or event == "MAJOR_FACTION_RENOWN_LEVEL_CHANGED" then
            Fn.QueueQuestPredictionScan()
            Fn.TrackReputationGain()
            S.watchedCache = nil
            S.watchedCacheValid = false
            FBT:EnsureMaxLevelReputation(true)
            Fn.CacheFactionBaseline(false)
            FBT:RequestRefresh()
        elseif event == "PLAYER_MONEY" then
            Fn.EnsureMoneyBaseline()
            if Fn.IsSeparateStatsMode() or ui.expanded then
                FBT:RequestRefresh(true)
            end
        elseif event == "CHAT_MSG_COMBAT_XP_GAIN" then
            local amount, isSecret = Fn.ParseCombatXP(...)
            if amount then
                session.pendingSecretKillAt = nil
                session.lastUnclaimedXPGain = nil
                Fn.AddKillXP(amount)
                if Fn.IsSeparateStatsMode() or ui.expanded then
                    FBT:RequestRefresh(true)
                end
            elseif isSecret then
                local now = GetTime()
                local recentQuest = session.lastQuestAt and (now - session.lastQuestAt) < 0.5
                if not recentQuest then
                    if session.lastUnclaimedXPGain and session.lastUnclaimedXPAt and (now - session.lastUnclaimedXPAt) < 0.35 then
                        Fn.AddKillXP(session.lastUnclaimedXPGain)
                        session.lastUnclaimedXPGain = nil
                        if Fn.IsSeparateStatsMode() or ui.expanded then
                            FBT:RequestRefresh(true)
                        end
                    else
                        session.pendingSecretKillAt = now
                    end
                end
            end
        elseif event == "QUEST_TURNED_IN" then
            Fn.QueueQuestPredictionScan()
            Fn.MarkAccountXPActivity()
            local _, xpReward = ...
            xpReward = Fn.PublicNumber(xpReward, 0)
            session.lastQuestAt = GetTime()
            session.pendingSecretKillAt = nil
            session.lastUnclaimedXPGain = nil
            if xpReward > 0 then
                Fn.AddQuestXP(xpReward)
                if Fn.IsSeparateStatsMode() or ui.expanded then
                    FBT:RequestRefresh(true)
                end
            end
        elseif event == "PLAYER_UPDATE_RESTING" or event == "UPDATE_EXHAUSTION" then
            FBT:RequestRefresh()
        elseif event == "PLAYER_ENTERING_WORLD" or event == "UPDATE_INSTANCE_INFO" or event == "ZONE_CHANGED_NEW_AREA" then
            if event ~= "ZONE_CHANGED_NEW_AREA" then
                S.watchedCache = nil
                S.watchedCacheValid = false
            end
            if event == "PLAYER_ENTERING_WORLD" then
                Fn.InvalidateMaxLevelCache()
                if FBT.SyncProfileDB then
                    FBT:SyncProfileDB()
                end
            end
            Fn.SyncInstanceRunTimer()
            if event == "UPDATE_INSTANCE_INFO" or event == "ZONE_CHANGED_NEW_AREA" then
                FBT:RequestRefresh(true)
                return
            end
            FBT:EnsureMaxLevelReputation(true)
            FBT:RestoreCardPosition()
            if Fn.IsSeparateStatsMode() then
                FBT:RestorePanelPosition()
                Fn.EnsureSeparateStatsAnchored()
            end
            FBT:StartSession()
        elseif event == "PLAYER_REGEN_DISABLED" then
            Fn.OnCombatEnter()
        elseif event == "PLAYER_REGEN_ENABLED" then
            Fn.OnCombatLeave()
        elseif event == "EDIT_MODE_LAYOUT_UPDATED" then
            FBT:HideBlizzardTrackingBars(true)
        end
    end)
    self.eventFrame = f
end

local loader = CreateFrame("Frame")
loader:RegisterEvent("ADDON_LOADED")
loader:RegisterEvent("PLAYER_LOGIN")
loader:SetScript("OnEvent", function(self, event, name)
    if event == "ADDON_LOADED" and name == ADDON then
        FBT:InitDB()
        FBT:CreateUI()
        if FBT.KillStreak and FBT.KillStreak.Init then
            FBT.KillStreak:Init()
        end
        FBT:RegisterTracking()
        FBT:HideBlizzardTrackingBars()
        FBT:RestoreCardPosition()
        if Fn.IsSeparateStatsMode() then
            Fn.EnsureSeparateStatsAnchored()
        end
        if IsLoggedIn and IsLoggedIn() then
            FBT:StartSession()
        end
        self:UnregisterEvent("ADDON_LOADED")
    elseif event == "PLAYER_LOGIN" then
        FBT:RestoreCardPosition()
        if Fn.IsSeparateStatsMode() then
            FBT:RestorePanelPosition()
            Fn.EnsureSeparateStatsAnchored()
        end
        self:UnregisterEvent("PLAYER_LOGIN")
    end
end)

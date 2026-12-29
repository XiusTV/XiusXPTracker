--[[
    Xius Tracker - KillStreak.lua
    Internal ten-tier escalating kill streak announcer, banner, counter plate,
    sounds, and /xkill slash commands.
    Shares combat, XP-chat, quest-turnin, and entering-world events from Core.lua
    to avoid duplicate listeners.
]]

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

-- If the old standalone addon is still enabled, leave slash commands, sounds,
-- and SavedVariables to that copy until the player uninstalls it.
local function AddOnIsLoaded(name)
    if C_AddOns and C_AddOns.IsAddOnLoaded then
        local ok, loaded = pcall(C_AddOns.IsAddOnLoaded, name)
        if ok then
            return loaded and true or false
        end
    end
    if IsAddOnLoaded then
        local ok, loaded = pcall(IsAddOnLoaded, name)
        if ok then
            return loaded and true or false
        end
    end
    return false
end

local function AddOnTitle(name)
    if C_AddOns and C_AddOns.GetAddOnMetadata then
        local ok, title = pcall(C_AddOns.GetAddOnMetadata, name, "Title")
        if ok and type(title) == "string" then
            return title
        end
    end
    if GetAddOnMetadata then
        local ok, title = pcall(GetAddOnMetadata, name, "Title")
        if ok and type(title) == "string" then
            return title
        end
    end
    return nil
end

if AddOnIsLoaded("XiusKillStreak") then
    local title = AddOnTitle("XiusKillStreak") or ""
    if not string.find(title, "Merged into XiusTracker", 1, true) then
        FBT.KillStreakStandalone = true
        return
    end
end

local KS = {}
FBT.KillStreak = KS
KS.Data = {}
KS.UI = {}

KS.TITLE_FONT = "Interface\\AddOns\\XiusXPRepTracker\\Font\\cfnightofthedamned\\CFNightOfTheDamned-Regular.ttf"
KS.SUB_FONT = "Interface\\AddOns\\XiusXPRepTracker\\Font\\bloodcrow\\bloodcrow.ttf"
KS.FALLBACK_FONT = "Fonts\\FRIZQT__.TTF"
KS.BASE_COUNTDOWN = 25

KS.DEFAULTS = {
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
}

KS.tiers = {
    { streakCount = 2, countdown = 22, title = "Double Kill", sound = "Interface\\AddOns\\XiusXPRepTracker\\Sounds\\double-kill.ogg" },
    { streakCount = 3, countdown = 18, title = "Triple Kill", sound = "Interface\\AddOns\\XiusXPRepTracker\\Sounds\\triple-kill.ogg" },
    { streakCount = 5, countdown = 15, title = "Multi Kill", sound = "Interface\\AddOns\\XiusXPRepTracker\\Sounds\\multi-kill.ogg" },
    { streakCount = 8, countdown = 12, title = "Mega Kill", sound = "Interface\\AddOns\\XiusXPRepTracker\\Sounds\\mega-kill.ogg" },
    { streakCount = 12, countdown = 10, title = "Ultra Kill", sound = "Interface\\AddOns\\XiusXPRepTracker\\Sounds\\ultra-kill.ogg" },
    { streakCount = 16, countdown = 8, title = "Monster Kill", sound = "Interface\\AddOns\\XiusXPRepTracker\\Sounds\\monster-kill.ogg" },
    { streakCount = 20, countdown = 6, title = "Godlike", sound = "Interface\\AddOns\\XiusXPRepTracker\\Sounds\\godlike.ogg" },
    { streakCount = 25, countdown = 5, title = "Holy Shit", sound = "Interface\\AddOns\\XiusXPRepTracker\\Sounds\\holy-shit.ogg" },
    { streakCount = 30, countdown = 4, title = "Finish Him", sound = "Interface\\AddOns\\XiusXPRepTracker\\Sounds\\finish-him.ogg" },
    { streakCount = 40, countdown = 3, title = "Toasty", sound = "Interface\\AddOns\\XiusXPRepTracker\\Sounds\\toasty.ogg" },
}

KS.streak = 0
KS.firedTier = 0
KS.lastKillAt = nil
KS.loaded = false
KS.recentKills = {}
KS.targetAliveAt = nil
KS.targetName = nil
KS.targetGUID = nil
KS.targetIsPlayer = nil
KS.targetIsTrivial = nil
KS.inPvPInstance = false
KS.inCombat = false
KS.lastCombatAt = 0
KS.lastQuestTurnin = 0
KS.soundHandle = nil

local pcall = pcall
local type = type
local tostring = tostring
local tonumber = tonumber
local print = print
local math_floor = math.floor
local math_max = math.max
local string_find = string.find
local string_format = string.format
local string_gsub = string.gsub
local string_len = string.len
local string_lower = string.lower
local string_match = string.match
local string_sub = string.sub
local string_upper = string.upper
local table_remove = table.remove
local CreateFrame = CreateFrame
local GetTime = GetTime

local TITLE_SIZE = 44
local SUB_SIZE = 20
local DEFAULT_COUNTER_W = 200
local DEFAULT_COUNTER_H = 84
local MIN_COUNTER_W = 180
local MIN_COUNTER_H = 72
local MAX_COUNTER_W = 420
local MAX_COUNTER_H = 180
local CORRELATE_WINDOW = 0.35
local GUID_WINDOW = 5.0
local MAX_RECENT_KILLS = 64
local RECORD_POOL_CAP = 64

local SOUND_CHANNELS = {
    Master = true,
    SFX = true,
    Dialog = true,
    Ambience = true,
    Music = true,
}
KS.Data.soundChannels = SOUND_CHANNELS

local VALID_ANNOUNCE_CHANNELS = {
    SELF = true,
    EMOTE = true,
    SAY = true,
    YELL = true,
    PARTY = true,
    RAID = true,
}

local VALID_EMOTE_TOKENS = {
    ROAR = true,
    CHEER = true,
    VICTORY = true,
    FLEX = true,
    CHARGE = true,
    LAUGH = true,
}

local SOURCE_KEYS = { "XP", "GENERIC", "KB", "HONOR", "SLAIN", "PARTYKILL", "TARGET" }
local COUNTER_BACKDROP = {
    bgFile = "Interface\\Buttons\\WHITE8X8",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    tile = false,
    edgeSize = 12,
    insets = { left = 3, right = 3, top = 3, bottom = 3 },
}

-- Kill-streak-only events (XP chat, quest turn-in, combat enter/leave, and PEW
-- are forwarded directly from XiusXPRepTracker Core.lua).
local KS_ONLY_EVENTS = {
    "PLAYER_DEAD",
    "PLAYER_ENTER_COMBAT",
    "COMBAT_TEXT_UPDATE",
    "QUEST_COMPLETE",
    "PLAYER_TARGET_CHANGED",
}

local FEED_FALLBACK_EVENTS = {
    "CHAT_MSG_COMBAT_HOSTILE_DEATH",
    "CHAT_MSG_COMBAT_HONOR_GAIN",
    "PARTY_KILL",
    "PLAYER_PVP_KILLS_CHANGED",
}

local recordPool = {}
local layoutQueued = false
local pendingTitle
local pendingSub
local xpPatterns
local honorPatterns
local slainPattern
local unnamedXPPrefix
local StartTicker

local eventFrame = CreateFrame("Frame")
KS.UI.eventFrame = eventFrame
eventFrame:SetSize(1, 1)
eventFrame:EnableMouse(false)
eventFrame.accum = 0
eventFrame.tickerActive = false

local function SecretSvc()
    if KS._secretSvc ~= nil then
        return KS._secretSvc or nil
    end
    local core = _G.XiusCore
    if core and core.UseService then
        KS._secretSvc = core:UseService("SecretValue") or false
        return KS._secretSvc or nil
    end
    return nil
end

local function CombatSvc()
    if KS._combatSvc ~= nil then
        return KS._combatSvc or nil
    end
    local core = _G.XiusCore
    if core and core.UseService then
        KS._combatSvc = core:UseService("CombatGate") or false
        return KS._combatSvc or nil
    end
    return nil
end

function KS.IsSecret(value)
    local svc = SecretSvc()
    if svc then
        return svc:IsSecret(value)
    end
    if value == nil then
        return false
    end
    local core = _G.XiusCore
    if core and core.Hidden then
        return core:Hidden(value) and true or false
    end
    if issecretvalue then
        local ok, secret = pcall(issecretvalue, value)
        if ok then
            if secret then
                return true
            end
        elseif type(secret) == "string" and string_find(secret, "secret", 1, true) then
            return true
        end
    end
    if issecrettable then
        local ok, secret = pcall(issecrettable, value)
        if ok and secret then
            return true
        end
    end
    if canaccessvalue then
        local ok, can = pcall(canaccessvalue, value)
        if ok and not can then
            return true
        end
        if not ok and type(can) == "string" and string_find(can, "secret", 1, true) then
            return true
        end
    end
    return false
end

function KS.PlainNumber(value)
    local svc = SecretSvc()
    if svc then
        if type(value) ~= "number" then
            return nil
        end
        return svc:ReadableNumber(value, nil)
    end
    if KS.IsSecret(value) or type(value) ~= "number" then
        return nil
    end
    return value
end

function KS.PlainString(value)
    local svc = SecretSvc()
    if svc then
        return svc:ReadableString(value, nil)
    end
    if KS.IsSecret(value) or type(value) ~= "string" or value == "" then
        return nil
    end
    return value
end

function KS.Now()
    if not GetTime then
        return nil
    end
    local ok, now = pcall(GetTime)
    if not ok then
        return nil
    end
    return KS.PlainNumber(now)
end

function KS.InLockdown()
    local gate = CombatSvc()
    if gate and gate.InCombat then
        return gate:InCombat() and true or false
    end
    if not InCombatLockdown then
        return false
    end
    local ok, locked = pcall(InCombatLockdown)
    if not ok or KS.IsSecret(locked) then
        return true
    end
    return locked == true
end

function KS.DeferCombat(key, fn)
    if type(fn) ~= "function" then
        return false
    end
    local gate = CombatSvc()
    if gate and gate.Defer then
        return gate:Defer(key, fn)
    end
    if not KS.InLockdown() then
        pcall(fn)
        return true
    end
    KS._deferFallback = KS._deferFallback or {}
    KS._deferFallback[key or "ks-deferred"] = fn
    KS._layoutNeedsRegenFlush = true
    return true
end

function KS:GetDB()
    local root = FBT.db
    if type(root) ~= "table" then
        if FBT.InitDB then
            FBT:InitDB()
            root = FBT.db
        end
    end
    if type(root) ~= "table" then
        KS._fallbackDB = KS._fallbackDB or {}
        return KS._fallbackDB
    end
    if type(root.killStreak) ~= "table" then
        root.killStreak = {}
    end
    return root.killStreak
end

function KS:SanitizeDB(db)
    if type(db) ~= "table" then
        db = self:GetDB()
    end
    local defaults = self.DEFAULTS
    if db.enabled == nil then
        db.enabled = defaults.enabled ~= false
    end
    if db.showCounter == nil then
        db.showCounter = defaults.showCounter ~= false
    end
    if db.unlocked == nil then
        db.unlocked = false
    end
    if db.trackPvE == nil then
        db.trackPvE = true
    end
    if db.trackPvP == nil then
        db.trackPvP = true
    end
    if db.ignoreGray == nil then
        db.ignoreGray = false
    end
    local timer = KS.PlainNumber(db.resetTimer) or defaults.resetTimer or 25
    if timer < 5 then
        timer = 5
    elseif timer > 60 then
        timer = 60
    end
    db.resetTimer = math_floor(timer + 0.5)

    local scale = KS.PlainNumber(db.bannerScale) or KS.PlainNumber(db.fontScale) or 1
    if scale < 0.5 then
        scale = 0.5
    elseif scale > 2.0 then
        scale = 2.0
    end
    db.bannerScale = scale
    db.fontScale = scale

    local preview = KS.PlainNumber(db.previewTier)
    if not preview or preview < 1 or preview > #self.tiers then
        preview = #self.tiers
    end
    db.previewTier = math_floor(preview + 0.5)

    if db.sound == nil then
        db.sound = true
    end
    if not SOUND_CHANNELS[db.soundChannel] then
        db.soundChannel = "Master"
    end
    local vol = KS.PlainNumber(db.soundVolume)
    if vol == nil then
        vol = 100
    end
    if vol < 0 then
        vol = 0
    elseif vol > 100 then
        vol = 100
    end
    db.soundVolume = math_floor(vol + 0.5)

    if db.chatAnnounce == nil then
        db.chatAnnounce = false
    end
    if not VALID_ANNOUNCE_CHANNELS[db.announceChannel] then
        db.announceChannel = "SELF"
    end
    if db.emoteAnnounce == nil then
        db.emoteAnnounce = false
    end
    if not VALID_EMOTE_TOKENS[db.emoteToken] then
        db.emoteToken = "ROAR"
    end
    if type(db.tiers) ~= "table" then
        db.tiers = {}
    end
    for i = 1, #self.tiers do
        if db.tiers[i] == nil then
            db.tiers[i] = true
        else
            db.tiers[i] = db.tiers[i] and true or false
        end
    end
    return db
end

function KS:Print(text)
    print("|cffFFD100[Xius Tracker]|r " .. tostring(text))
end

local function TrackingEnabled()
    local db = KS:GetDB()
    return db and db.enabled and true or false
end

local function PlainCall(func, ...)
    if type(func) ~= "function" then
        return nil
    end
    local ok, value = pcall(func, ...)
    if not ok or KS.IsSecret(value) then
        return nil
    end
    return value
end

local function PlainBool(func, ...)
    local value = PlainCall(func, ...)
    if type(value) ~= "boolean" then
        return nil
    end
    return value
end

local function PlainStringCall(func, ...)
    return KS.PlainString(PlainCall(func, ...))
end

local function Trim(text)
    if not text then
        return ""
    end
    text = string_gsub(text, "^%s+", "")
    text = string_gsub(text, "%s+$", "")
    return text
end

local function ShortName(name)
    name = KS.PlainString(name)
    if not name then
        return nil
    end
    local short = string_match(name, "^%s*([^%-]-)%s*$")
    if short and short ~= "" then
        return short
    end
    return nil
end

local function SafeText(value)
    local text = KS.PlainString(value)
    if not text then
        return nil
    end
    local ok = pcall(string_len, text)
    if not ok then
        return nil
    end
    return text
end

local function PatternFromFormat(fmt, anchorEnd)
    fmt = SafeText(fmt)
    if not fmt then
        return nil
    end
    fmt = string_gsub(fmt, "([%^%$%(%)%%%.%[%]%*%+%-%?])", "%%%1")
    fmt = string_gsub(fmt, "%%%%s", "(.-)", 1)
    fmt = string_gsub(fmt, "%%%%s", ".+")
    fmt = string_gsub(fmt, "%%%%d", "%%d+")
    if anchorEnd then
        return "^" .. fmt .. "$"
    end
    return "^" .. fmt
end

local function MatchPattern(text, pattern)
    text = SafeText(text)
    pattern = KS.PlainString(pattern)
    if not text or not pattern then
        return nil
    end
    local ok, name = pcall(string_match, text, pattern)
    if not ok then
        return nil
    end
    return ShortName(name)
end

local function EnsurePatterns()
    if xpPatterns then
        return
    end
    xpPatterns = {}
    local rawXP = {
        _G.COMBATLOG_XPGAIN_FIRSTPERSON,
        _G.COMBATLOG_XPGAIN_FIRSTPERSON_GROUP,
        _G.COMBATLOG_XPGAIN_FIRSTPERSON_RAID,
        _G.COMBATLOG_XPGAIN_EXHAUSTION1,
        _G.COMBATLOG_XPGAIN_EXHAUSTION1_GROUP,
        _G.COMBATLOG_XPGAIN_EXHAUSTION1_RAID,
        _G.COMBATLOG_XPGAIN_EXHAUSTION2,
        _G.COMBATLOG_XPGAIN_EXHAUSTION2_GROUP,
        _G.COMBATLOG_XPGAIN_EXHAUSTION2_RAID,
        _G.COMBATLOG_XPGAIN_EXHAUSTION4,
        _G.COMBATLOG_XPGAIN_EXHAUSTION5,
    }
    for i = 1, #rawXP do
        local pat = PatternFromFormat(rawXP[i], false)
        if pat then
            xpPatterns[#xpPatterns + 1] = pat
        end
    end

    honorPatterns = {}
    local rawHonor = {
        _G.COMBATLOG_HONORGAIN,
        _G.COMBATLOG_HONORGAIN_NO_RANK,
        _G.COMBATLOG_HONORGAIN_EXHAUSTION1,
    }
    for i = 1, #rawHonor do
        local pat = PatternFromFormat(rawHonor[i], false)
        if pat then
            honorPatterns[#honorPatterns + 1] = pat
        end
    end

    local slain = SafeText(_G.SELFKILLOTHER) or "You have slain %s!"
    slainPattern = PatternFromFormat(slain, true) or "^You have slain (.+)!$"

    local unnamed = SafeText(_G.COMBATLOG_XPGAIN_FIRSTPERSON_UNNAMED)
    if unnamed then
        local prefix = string_match(unnamed, "^(.-)%%")
        prefix = prefix and Trim(prefix) or nil
        if prefix and prefix ~= "" then
            unnamedXPPrefix = prefix
        end
    end
end

local function ClearSources(sources)
    for i = 1, #SOURCE_KEYS do
        sources[SOURCE_KEYS[i]] = nil
    end
end

local function AcquireRecord()
    local rec = recordPool[#recordPool]
    if rec then
        recordPool[#recordPool] = nil
        return rec
    end
    return { sources = {} }
end

local function ReleaseRecord(rec)
    if type(rec) ~= "table" then
        return
    end
    rec.at = nil
    rec.name = nil
    rec.guid = nil
    if type(rec.sources) ~= "table" then
        rec.sources = {}
    else
        ClearSources(rec.sources)
    end
    if #recordPool >= RECORD_POOL_CAP then
        return
    end
    recordPool[#recordPool + 1] = rec
end

local function WipeRecords(list)
    for i = #list, 1, -1 do
        ReleaseRecord(list[i])
        list[i] = nil
    end
end

-- ==========================================================================
-- Banner & Counter HUD Visuals
-- ==========================================================================

local function ScheduleFlush()
    layoutQueued = true
    local ok = KS.DeferCombat("killstreak-flush", function()
        KS:FlushLayout()
    end)
    if not ok then
        KS._layoutNeedsRegenFlush = true
    end
end

local function Defer(frame)
    if frame and frame._protected and KS.InLockdown() then
        ScheduleFlush()
        return true
    end
    return false
end

local function SetMouse(frame, enabled)
    if not frame then
        return
    end
    enabled = enabled and true or false
    if frame.mouseEnabled == enabled then
        return
    end
    if Defer(frame) then
        return
    end
    frame.mouseEnabled = enabled
    frame:EnableMouse(enabled)
end

local function SetShown(frame, shown)
    if not frame then
        return
    end
    local visible = frame:IsShown() and true or false
    if shown == visible then
        return
    end
    if Defer(frame) then
        return
    end
    if shown then
        frame:Show()
    else
        frame:Hide()
    end
end

local function TrySetFont(fontObject, path, size)
    if not fontObject or not fontObject.SetFont or not path or path == "" then
        return false
    end
    local ok, result = pcall(fontObject.SetFont, fontObject, path, size, "OUTLINE")
    if ok and result then
        return true
    end
    local forward = string_gsub(path, "\\", "/")
    if forward ~= path then
        ok, result = pcall(fontObject.SetFont, fontObject, forward, size, "OUTLINE")
        if ok and result then
            return true
        end
    end
    return false
end

function KS:ApplyFontObject(fontObject, size, primaryPath, secondaryPath)
    if TrySetFont(fontObject, primaryPath, size) then
        return
    end
    if TrySetFont(fontObject, secondaryPath, size) then
        return
    end
    local fallback = self.FALLBACK_FONT or "Fonts\\FRIZQT__.TTF"
    if not TrySetFont(fontObject, fallback, size) then
        pcall(fontObject.SetFont, fontObject, fallback, size, "")
    end
end

function KS:GetBannerScale()
    local db = self:GetDB()
    local scale = KS.PlainNumber(db and (db.bannerScale or db.fontScale)) or 1
    if scale < 0.5 then
        scale = 0.5
    elseif scale > 2.0 then
        scale = 2.0
    end
    return scale
end

function KS:StyleBannerText()
    local banner = self.banner
    if not banner then
        return
    end
    banner.title:SetTextColor(0.9, 0.08, 0.08, 1)
    banner.title:SetShadowColor(0, 0, 0, 1)
    banner.title:SetShadowOffset(3, -3)
    banner.sub:SetTextColor(0.9, 0.85, 0.75, 1)
    banner.sub:SetShadowColor(0, 0, 0, 1)
    banner.sub:SetShadowOffset(2, -2)
end

function KS:ApplyBannerScale()
    local banner = self.banner
    if not banner then
        return
    end
    local scale = self:GetBannerScale()
    local w = math_max(360, math_floor((720 * scale) + 0.5))
    local h = math_max(60, math_floor((120 * scale) + 0.5))
    if not Defer(banner) then
        banner:SetSize(w, h)
    end
    if banner.content then
        banner.content:SetSize(w, h)
    end
    local titleSize = math_max(18, math_floor((TITLE_SIZE * scale) + 0.5))
    local subSize = math_max(10, math_floor((SUB_SIZE * scale) + 0.5))
    if banner.title then
        self:ApplyFontObject(banner.title, titleSize, self.TITLE_FONT, self.SUB_FONT)
        banner.title:ClearAllPoints()
        banner.title:SetPoint("CENTER", banner.content, "CENTER", 0, math_floor((18 * scale) + 0.5))
    end
    if banner.sub and banner.title then
        self:ApplyFontObject(banner.sub, subSize, self.SUB_FONT, self.TITLE_FONT)
        banner.sub:ClearAllPoints()
        banner.sub:SetPoint("TOP", banner.title, "BOTTOM", 0, -math_max(2, math_floor((4 * scale) + 0.5)))
    end
    self:StyleBannerText()
end

local function SetBannerAlpha(banner, alpha)
    if alpha < 0 then
        alpha = 0
    elseif alpha > 1 then
        alpha = 1
    end
    if banner.currentAlpha ~= alpha then
        banner.currentAlpha = alpha
        banner:SetAlpha(alpha)
    end
end

local function BannerOnUpdate(frame, elapsed)
    local generation = frame.animGeneration
    if not frame.animating or frame.animGeneration ~= generation or Defer(frame) then
        if frame.animGeneration == generation then
            frame.driver = nil
            frame:SetScript("OnUpdate", nil)
        end
        return
    end
    elapsed = KS.PlainNumber(elapsed) or 0
    if elapsed < 0 then
        elapsed = 0
    elseif elapsed > 0.08 then
        elapsed = 0.08
    end
    local t = (frame.animElapsed or 0) + elapsed
    if frame.animGeneration ~= generation then
        return
    end
    frame.animElapsed = t
    local slam = frame.content
    if t < 0.15 then
        local p = t / 0.15
        if slam then
            slam:SetScale(1.6 - 0.6 * p)
        end
        SetBannerAlpha(frame, p)
    elseif t < 1.5 then
        if not frame.holdSet then
            frame.holdSet = true
            if slam then
                slam:SetScale(1)
            end
            SetBannerAlpha(frame, 1)
        end
    elseif t < 2.0 then
        local p = (t - 1.5) / 0.5
        SetBannerAlpha(frame, 1 - p)
    elseif frame.animGeneration == generation then
        KS:FinishBanner()
    end
end

function KS:SetBannerMouse(enabled)
    local banner = self.banner
    if not banner then
        return
    end
    SetMouse(banner, enabled)
    if banner.content then
        banner.content:EnableMouse(false)
    end
end

function KS:FinishBanner()
    local banner = self.banner
    if not banner then
        return
    end
    if banner.moving then
        banner.moving = false
        banner:StopMovingOrSizing()
    end
    banner.animGeneration = (banner.animGeneration or 0) + 1
    banner.animating = false
    banner.animElapsed = 0
    banner.holdSet = false
    banner.driver = nil
    banner:SetScript("OnUpdate", nil)
    if banner.content then
        banner.content:SetScale(1)
    end
    SetBannerAlpha(banner, 0)
    self:SetBannerMouse(false)
    SetShown(banner, false)
    local db = self:GetDB()
    if db and db.unlocked then
        self:ShowPlacementPreview()
    end
end

function KS:ShowPlacementPreview()
    local banner = self.banner
    if not banner then
        return
    end
    banner.animGeneration = (banner.animGeneration or 0) + 1
    banner.animating = false
    banner.animElapsed = 0
    banner.holdSet = false
    banner.driver = nil
    banner:SetScript("OnUpdate", nil)
    if banner.content then
        banner.content:SetScale(1)
    end
    banner.title:SetText("DOUBLE KILL")
    banner.sub:SetText("DRAG TO MOVE")
    SetBannerAlpha(banner, 1)
    self:SetBannerMouse(true)
    SetShown(banner, true)
end

function KS:CreateBanner()
    if self.banner then
        return
    end

    local banner = CreateFrame("Frame", nil, UIParent)
    banner._protected = false
    banner:SetSize(720, 120)
    banner:SetFrameStrata("HIGH")
    banner:SetFrameLevel(20)
    banner:SetClampedToScreen(true)
    if banner.SetDontSavePosition then
        pcall(banner.SetDontSavePosition, banner, true)
    end
    if banner.SetUserPlaced then
        pcall(banner.SetUserPlaced, banner, false)
    end
    banner:SetMovable(false)
    banner:EnableMouse(false)
    banner:RegisterForDrag("LeftButton")
    banner:Hide()
    banner:SetScale(1)
    banner.animating = false
    banner.animElapsed = 0
    banner.holdSet = false
    banner.moving = false
    banner.animGeneration = 0
    banner.driver = nil

    local content = CreateFrame("Frame", nil, banner)
    content:SetSize(720, 120)
    content:SetPoint("CENTER", banner, "CENTER", 0, 0)
    content:SetScale(1)
    content:SetAlpha(1)
    banner.content = content

    local title = content:CreateFontString(nil, "OVERLAY")
    self:ApplyFontObject(title, TITLE_SIZE, self.TITLE_FONT, self.SUB_FONT)
    title:SetPoint("CENTER", content, "CENTER", 0, 18)
    title:SetJustifyH("CENTER")
    title:SetJustifyV("MIDDLE")
    title:SetWordWrap(false)
    title:SetAlpha(1)
    banner.title = title

    local sub = content:CreateFontString(nil, "OVERLAY")
    self:ApplyFontObject(sub, SUB_SIZE, self.SUB_FONT, self.TITLE_FONT)
    sub:SetPoint("TOP", title, "BOTTOM", 0, -4)
    sub:SetJustifyH("CENTER")
    sub:SetJustifyV("TOP")
    sub:SetWordWrap(false)
    sub:SetAlpha(1)
    banner.sub = sub

    self.banner = banner
    KS.UI.banner = banner
    self:ApplyBannerScale()
    self:SetBannerMouse(false)
    SetBannerAlpha(banner, 0)

    banner:SetScript("OnDragStart", function(frame)
        local db = KS:GetDB()
        if not db or not db.unlocked or Defer(frame) then
            return
        end
        frame.animGeneration = (frame.animGeneration or 0) + 1
        frame.animating = false
        frame.holdSet = false
        frame.driver = nil
        frame:SetScript("OnUpdate", nil)
        if frame.content then
            frame.content:SetScale(1)
        end
        SetBannerAlpha(frame, 1)
        frame.moving = true
        frame:StartMoving()
    end)

    banner:SetScript("OnDragStop", function(frame)
        frame.moving = false
        frame:StopMovingOrSizing()
        KS:SaveBannerPosition()
    end)

    banner:SetScript("OnHide", function(frame)
        frame:SetScript("OnUpdate", nil)
        if frame.moving then
            frame.moving = false
            frame:StopMovingOrSizing()
        end
    end)
end

function KS:ShowBanner(titleText, subText)
    if not self.banner then
        self:CreateBanner()
    end
    local banner = self.banner
    if banner and banner._protected and KS.InLockdown() then
        local deferred = KS.DeferCombat("killstreak-banner", function()
            KS:ShowBanner(titleText, subText)
        end)
        if deferred then
            return
        end
        pendingTitle = titleText or ""
        pendingSub = subText or ""
        ScheduleFlush()
        return
    end
    banner.animGeneration = (banner.animGeneration or 0) + 1
    banner.title:SetText(titleText or "")
    banner.sub:SetText(subText or "")
    banner.animElapsed = 0
    banner.holdSet = false
    banner.animating = true
    if banner:GetScale() ~= 1 then
        banner:SetScale(1)
    end
    if banner.content then
        banner.content:SetScale(1.6)
    end
    SetBannerAlpha(banner, 0)
    local db = self:GetDB()
    self:SetBannerMouse(db and db.unlocked and true or false)
    if banner.driver ~= BannerOnUpdate then
        banner.driver = BannerOnUpdate
        banner:SetScript("OnUpdate", BannerOnUpdate)
    end
    SetShown(banner, true)
end

local function PlainAnchor(value, fallback)
    return KS.PlainString(value) or fallback
end

local function RestorePoint(frame, pos, point, x, y)
    if not frame or Defer(frame) then
        return
    end
    frame:ClearAllPoints()
    if type(pos) == "table" then
        local anchor = PlainAnchor(pos.point, nil)
        local relPoint = PlainAnchor(pos.relPoint, point)
        local posX = KS.PlainNumber(pos.x)
        local posY = KS.PlainNumber(pos.y)
        if anchor and posX and posY then
            local ok = pcall(frame.SetPoint, frame, anchor, UIParent, relPoint, posX, posY)
            if ok then
                return
            end
            frame:ClearAllPoints()
        end
    end
    frame:SetPoint(point, UIParent, point, x, y)
end

local function ReadPoint(frame)
    local ok, point, _, relPoint, x, y = pcall(frame.GetPoint, frame, 1)
    if not ok then
        return nil
    end
    point = PlainAnchor(point, nil)
    relPoint = KS.PlainString(relPoint)
    x = KS.PlainNumber(x)
    y = KS.PlainNumber(y)
    if not point or x == nil or y == nil then
        return nil
    end
    relPoint = relPoint or point
    return point, relPoint, x, y
end

function KS:GetBannerOffset()
    local db = self:GetDB()
    local pos = db and db.bannerPos
    if type(pos) == "table" then
        local x = KS.PlainNumber(pos.x)
        local y = KS.PlainNumber(pos.y)
        if x ~= nil and y ~= nil then
            return math_floor(x + 0.5), math_floor(y + 0.5)
        end
    end
    return 0, 160
end

function KS:SetBannerOffset(x, y)
    local db = self:GetDB()
    if type(db) ~= "table" then
        return
    end
    local curX, curY = self:GetBannerOffset()
    local nextX = KS.PlainNumber(x)
    local nextY = KS.PlainNumber(y)
    if nextX == nil then
        nextX = curX
    end
    if nextY == nil then
        nextY = curY
    end
    local existing = db.bannerPos
    local point = (type(existing) == "table" and PlainAnchor(existing.point, "CENTER")) or "CENTER"
    local relPoint = (type(existing) == "table" and PlainAnchor(existing.relPoint, point)) or point
    db.bannerPos = {
        point = point,
        relPoint = relPoint,
        x = nextX,
        y = nextY,
    }
    self:ApplyBannerPosition()
end

function KS:ApplyBannerPosition()
    local banner = self.banner
    if not banner then
        return
    end
    local db = self:GetDB()
    RestorePoint(banner, db and db.bannerPos, "CENTER", 0, 160)
end

function KS:SaveBannerPosition()
    local banner = self.banner
    local db = self:GetDB()
    if not banner or not db then
        return
    end
    local point, relPoint, x, y = ReadPoint(banner)
    if not point then
        return
    end
    db.bannerPos = {
        point = point,
        relPoint = relPoint,
        x = math_floor(x + 0.5),
        y = math_floor(y + 0.5),
    }
    local Lib = _G.XiusCoreSettingsLib
    if Lib and Lib.RefreshPage and Lib.frame and Lib.frame:IsShown() and Lib.page == "XPRep" then
        Lib:RefreshPage()
    end
end

local function AddInnerShadow(frame)
    local function Line(horizontal)
        local tex = frame:CreateTexture(nil, "BORDER", nil, 1)
        tex:SetColorTexture(0, 0, 0, 0.65)
        if horizontal then
            tex:SetHeight(1)
        else
            tex:SetWidth(1)
        end
        return tex
    end
    local top = Line(true)
    top:SetPoint("TOPLEFT", frame, "TOPLEFT", 5, -5)
    top:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -5, -5)
    local bottom = Line(true)
    bottom:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 5, 5)
    bottom:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -5, 5)
    local left = Line(false)
    left:SetPoint("TOPLEFT", frame, "TOPLEFT", 5, -5)
    left:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 5, 5)
    local right = Line(false)
    right:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -5, -5)
    right:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -5, 5)
end

function KS:CreateCounter()
    if self.counter then
        return
    end

    local counter
    if BackdropTemplateMixin then
        local ok, frame = pcall(CreateFrame, "Frame", nil, UIParent, "BackdropTemplate")
        if ok and frame then
            counter = frame
        end
    end
    if not counter then
        counter = CreateFrame("Frame", nil, UIParent)
    end
    counter._protected = false

    counter:SetSize(DEFAULT_COUNTER_W, DEFAULT_COUNTER_H)
    counter:SetFrameStrata("MEDIUM")
    counter:SetClampedToScreen(true)
    if counter.SetDontSavePosition then
        pcall(counter.SetDontSavePosition, counter, true)
    end
    if counter.SetUserPlaced then
        pcall(counter.SetUserPlaced, counter, false)
    end
    counter:SetMovable(false)
    counter:SetResizable(false)
    counter:EnableMouse(false)
    counter:RegisterForDrag("LeftButton")
    counter:Hide()
    counter.moving = false

    if counter.SetBackdrop then
        local ui = _G.XiusCore and _G.XiusCore.UI
        if ui and ui.ApplyHudBackdrop then
            ui.ApplyHudBackdrop(counter, 12, 0.82)
        else
            pcall(counter.SetBackdrop, counter, COUNTER_BACKDROP)
            local setBg = counter["SetBackdropColor"]
            local setBorder = counter["SetBackdropBorderColor"]
            if setBg then
                pcall(setBg, counter, 0.06, 0.06, 0.08, 0.82)
            end
            if setBorder then
                pcall(setBorder, counter, 0.86, 0.72, 0.34, 0.95)
            end
        end
        pcall(AddInnerShadow, counter)
    end

    if counter.SetResizeBounds then
        pcall(counter.SetResizeBounds, counter, MIN_COUNTER_W, MIN_COUNTER_H, MAX_COUNTER_W, MAX_COUNTER_H)
    elseif counter.SetMinResize and counter.SetMaxResize then
        pcall(counter.SetMinResize, counter, MIN_COUNTER_W, MIN_COUNTER_H)
        pcall(counter.SetMaxResize, counter, MAX_COUNTER_W, MAX_COUNTER_H)
    end

    local heading = counter:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    heading:SetPoint("TOP", counter, "TOP", 0, -14)
    heading:SetText("Kill Streak")
    heading:SetTextColor(1, 0.82, 0, 1)
    heading:SetShadowColor(0, 0, 0, 1)
    heading:SetShadowOffset(1, -1)
    counter.heading = heading

    local text = counter:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    text:SetPoint("TOP", heading, "BOTTOM", 0, -4)
    text:SetTextColor(0.93, 0.93, 0.91, 1)
    text:SetShadowColor(0, 0, 0, 1)
    text:SetShadowOffset(1, -1)
    text:SetWidth(160)
    text:SetJustifyH("CENTER")
    text:SetText("Streak: 0")
    counter.text = text

    local grip = CreateFrame("Button", nil, counter)
    grip:SetSize(16, 16)
    grip:SetPoint("BOTTOMRIGHT", counter, "BOTTOMRIGHT", -6, 6)
    grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
    grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
    grip:Hide()
    counter.grip = grip

    grip:SetScript("OnMouseDown", function(_, button)
        local db = KS:GetDB()
        if button ~= "LeftButton" or not db or not db.unlocked or Defer(counter) then
            return
        end
        KS.sizing = true
        counter:StartSizing("BOTTOMRIGHT")
    end)

    grip:SetScript("OnMouseUp", function()
        if KS.sizing then
            KS.sizing = false
            counter:StopMovingOrSizing()
            KS:SaveCounterSize()
            KS:SaveCounterPosition()
        end
    end)

    counter:SetScript("OnDragStart", function(frame)
        local db = KS:GetDB()
        if not db or not db.unlocked or Defer(frame) then
            return
        end
        frame.moving = true
        frame:StartMoving()
    end)

    counter:SetScript("OnDragStop", function(frame)
        frame.moving = false
        frame:StopMovingOrSizing()
        KS:SaveCounterPosition()
    end)

    counter:SetScript("OnHide", function(frame)
        if frame.moving or KS.sizing then
            frame.moving = false
            KS.sizing = false
            frame:StopMovingOrSizing()
        end
    end)

    counter:SetScript("OnSizeChanged", function(frame, width, height)
        if frame.OnBackdropSizeChanged then
            pcall(frame.OnBackdropSizeChanged, frame)
        end
        width = KS.PlainNumber(width)
        height = KS.PlainNumber(height)
        if not width or not height then
            return
        end
        local db = KS:GetDB()
        if KS.sizing and db then
            db.counterWidth = width
            db.counterHeight = height
        end
        if frame.text then
            frame.text:SetWidth(math_max(80, width - 40))
        end
    end)

    self.counter = counter
    KS.UI.counter = counter
end

function KS:ApplyCounterPosition()
    local counter = self.counter
    if not counter or Defer(counter) then
        return
    end
    local db = self:GetDB()
    local width = KS.PlainNumber(db and db.counterWidth) or DEFAULT_COUNTER_W
    local height = KS.PlainNumber(db and db.counterHeight) or DEFAULT_COUNTER_H
    if width < MIN_COUNTER_W then
        width = MIN_COUNTER_W
    elseif width > MAX_COUNTER_W then
        width = MAX_COUNTER_W
    end
    if height < MIN_COUNTER_H then
        height = MIN_COUNTER_H
    elseif height > MAX_COUNTER_H then
        height = MAX_COUNTER_H
    end
    counter:SetSize(width, height)
    RestorePoint(counter, db and db.counterPos, "TOP", 0, -24)
end

function KS:SaveCounterPosition()
    local counter = self.counter
    local db = self:GetDB()
    if not counter or not db then
        return
    end
    local point, relPoint, x, y = ReadPoint(counter)
    if not point then
        return
    end
    db.counterPos = {
        point = point,
        relPoint = relPoint,
        x = x,
        y = y,
    }
end

function KS:SaveCounterSize()
    local counter = self.counter
    local db = self:GetDB()
    if not counter or not db then
        return
    end
    local okW, rawW = pcall(counter.GetWidth, counter)
    local okH, rawH = pcall(counter.GetHeight, counter)
    local width = okW and KS.PlainNumber(rawW) or nil
    local height = okH and KS.PlainNumber(rawH) or nil
    if width then
        db.counterWidth = width
    end
    if height then
        db.counterHeight = height
    end
end

function KS:RegisterMovers()
    if self.moversRegistered then
        return
    end
    local core = _G.XiusCore
    if not core or type(core.RegisterMover) ~= "function" then
        return
    end
    if self.banner then
        core:RegisterMover("killstreakBanner", self.banner, "Kill Streak Banner", function(unlocked)
            KS:SetUnlocked(unlocked and true or false)
        end, function()
            KS:ResetPositions()
        end, function()
            KS:SaveBannerPosition()
        end)
    end
    if self.counter then
        core:RegisterMover("killstreakCounter", self.counter, "Kill Streak Counter", function(unlocked)
            KS:SetUnlocked(unlocked and true or false)
        end, function()
            KS:ResetPositions()
        end, function()
            KS:SaveCounterPosition()
        end)
    end
    self.moversRegistered = true
end

function KS:ResetPositions()
    local db = self:GetDB()
    if db then
        db.bannerPos = nil
        db.counterPos = nil
        db.counterWidth = nil
        db.counterHeight = nil
    end
    self:ApplyBannerPosition()
    self:ApplyCounterPosition()
    local Lib = _G.XiusCoreSettingsLib
    if Lib and Lib.RefreshPage and Lib.frame and Lib.frame:IsShown() and Lib.page == "XPRep" then
        Lib:RefreshPage()
    end
end

function KS:UpdateLock()
    local db = self:GetDB()
    local unlocked = db and db.unlocked and true or false
    local banner = self.banner
    local counter = self.counter
    if KS.InLockdown() and ((banner and banner._protected) or (counter and counter._protected)) then
        ScheduleFlush()
        return
    end

    if banner then
        if not unlocked and banner.moving then
            banner.moving = false
            banner:StopMovingOrSizing()
        end
        banner:SetMovable(unlocked)
        if not banner.animating then
            if unlocked then
                self:ShowPlacementPreview()
            else
                self:FinishBanner()
            end
        else
            self:SetBannerMouse(unlocked)
        end
    end

    if counter then
        if not unlocked and (counter.moving or self.sizing) then
            counter.moving = false
            self.sizing = false
            counter:StopMovingOrSizing()
        end
        counter:SetMovable(unlocked)
        counter:SetResizable(unlocked)
        if counter.grip then
            SetMouse(counter.grip, unlocked)
            SetShown(counter.grip, unlocked)
        end
    end

    self:UpdateCounter()
end

function KS:UpdateCounter()
    local counter = self.counter
    if not counter or Defer(counter) then
        return
    end

    local db = self:GetDB()
    local unlocked = db and db.unlocked and true or false
    local enabled = db and db.enabled and true or false
    local showCounter = (not db) or (db.showCounter ~= false)

    if (not enabled or not showCounter) and not unlocked then
        SetMouse(counter, false)
        SetShown(counter, false)
        counter.lastMode = nil
        counter.lastStreak = nil
        counter.lastSec = nil
        return
    end

    local now = KS.Now()
    local lastKill = KS.PlainNumber(self.lastKillAt)
    if enabled and showCounter and self.streak and self.streak > 0 and lastKill and now then
        local remain = self:CurrentWindow() - (now - lastKill)
        if remain < 0 then
            remain = 0
        end
        local sec = math_floor(remain + 0.5)
        if counter.lastMode ~= 1 or counter.lastStreak ~= self.streak or counter.lastSec ~= sec then
            counter.lastMode = 1
            counter.lastStreak = self.streak
            counter.lastSec = sec
            if counter.text.SetFormattedText then
                counter.text:SetFormattedText("Streak: %d\nNext kill: %ds", self.streak, sec)
            else
                counter.text:SetText(string_format("Streak: %d\nNext kill: %ds", self.streak, sec))
            end
        end
        SetMouse(counter, unlocked)
        SetShown(counter, true)
    elseif unlocked and showCounter then
        if counter.lastMode ~= 2 then
            counter.lastMode = 2
            counter.lastStreak = 0
            counter.lastSec = nil
            counter.text:SetText("Streak: 0\nDrag to move")
        end
        SetMouse(counter, true)
        SetShown(counter, true)
    else
        SetMouse(counter, false)
        SetShown(counter, false)
        counter.lastMode = nil
        counter.lastStreak = nil
        counter.lastSec = nil
    end
end

function KS:FlushLayout()
    if KS.InLockdown() then
        ScheduleFlush()
        return
    end
    local pending = self._deferFallback
    if type(pending) == "table" then
        self._deferFallback = {}
        for _, fn in pairs(pending) do
            pcall(fn)
        end
    end
    if not layoutQueued and pendingTitle == nil then
        self._layoutNeedsRegenFlush = nil
        return
    end
    layoutQueued = false
    self._layoutNeedsRegenFlush = nil
    self:ApplyBannerScale()
    self:ApplyBannerPosition()
    self:ApplyCounterPosition()
    self:UpdateLock()
    local banner = self.banner
    if banner and banner.animating then
        banner.driver = BannerOnUpdate
        banner:SetScript("OnUpdate", BannerOnUpdate)
    end
    if pendingTitle ~= nil then
        local title = pendingTitle
        local sub = pendingSub
        pendingTitle = nil
        pendingSub = nil
        self:ShowBanner(title, sub)
    end
end

-- ==========================================================================
-- Settings Mutators & Reset
-- ==========================================================================

function KS:SetEnabled(value)
    local db = self:GetDB()
    db.enabled = value and true or false
    self:SetTrackingActive(db.enabled)
    if not db.enabled then
        self:StopSound()
        self:ResetStreak()
        if not db.unlocked then
            self:FinishBanner()
        end
    end
    self:UpdateCounter()
    if FBT and FBT.SyncTrackingEvents then
        FBT:SyncTrackingEvents()
    end
end

function KS:SetShowCounter(value)
    local db = self:GetDB()
    db.showCounter = value and true or false
    self:UpdateCounter()
end

function KS:SetSoundEnabled(value)
    local db = self:GetDB()
    db.sound = value and true or false
    if not db.sound then
        self:StopSound()
    end
end

function KS:SetUnlocked(value)
    local db = self:GetDB()
    local nextState = value and true or false
    if db.unlocked == nextState then
        return
    end
    db.unlocked = nextState
    self:UpdateLock()
end

function KS:IsTierEnabled(index)
    local db = self:GetDB()
    if not db or type(db.tiers) ~= "table" then
        return true
    end
    return db.tiers[index] ~= false
end

function KS:SetTierEnabled(index, value)
    local db = self:GetDB()
    if type(db.tiers) ~= "table" then
        db.tiers = {}
    end
    db.tiers[index] = value and true or false
end

function KS:SetSoundVolume(percent)
    local db = self:GetDB()
    local vol = KS.PlainNumber(percent) or 100
    if vol < 0 then
        vol = 0
    elseif vol > 100 then
        vol = 100
    end
    db.soundVolume = math_floor(vol + 0.5)
end

function KS:ResetDefaults()
    local db = self:GetDB()
    local d = self.DEFAULTS
    db.enabled = true
    db.showCounter = true
    db.unlocked = false
    db.trackPvE = true
    db.trackPvP = true
    db.ignoreGray = false
    db.resetTimer = d.resetTimer
    db.bannerScale = 1
    db.fontScale = 1
    db.previewTier = #self.tiers
    db.sound = true
    db.soundChannel = "Master"
    db.soundVolume = 100
    db.chatAnnounce = false
    db.announceChannel = "SELF"
    db.emoteAnnounce = false
    db.emoteToken = "ROAR"
    db.tiers = {}
    for i = 1, #self.tiers do
        db.tiers[i] = true
    end
    self:ApplySettings()
end

function KS:ApplySettings()
    local db = self:SanitizeDB(self:GetDB())
    self:SetTrackingActive(db.enabled and true or false)
    if not db.enabled then
        self:StopSound()
        self:ResetStreak()
        if not db.unlocked then
            self:FinishBanner()
        end
    end
    self:ApplyBannerScale()
    self:ApplyBannerPosition()
    self:ApplyCounterPosition()
    self:UpdateLock()
    self:UpdateCounter()
    if FBT and FBT.SyncTrackingEvents then
        FBT:SyncTrackingEvents()
    end
end

-- ==========================================================================
-- Telemetry, Kill Detection, Sounds & Announcements
-- ==========================================================================

function KS:UpdateInstanceState()
    self.inPvPInstance = false
    if type(IsInInstance) == "function" then
        local ok, inInstance, instanceType = pcall(IsInInstance)
        if ok and not KS.IsSecret(inInstance) and not KS.IsSecret(instanceType) and inInstance == true then
            if instanceType == "pvp" or instanceType == "arena" then
                self.inPvPInstance = true
            end
        end
    end
end

function KS:CurrentWindow()
    local db = self:GetDB()
    local base = KS.PlainNumber(db and db.resetTimer) or self.BASE_COUNTDOWN or 25
    if base < 5 then
        base = 5
    elseif base > 60 then
        base = 60
    end
    local config = self.tiers
    local index = self.firedTier
    if index and index > 0 and config[index] and config[index].countdown then
        if base == 25 then
            return config[index].countdown
        end
        return math_max(2, math_floor((config[index].countdown * (base / 25)) + 0.5))
    end
    return base
end

function KS:ResetStreak()
    self.streak = 0
    self.firedTier = 0
    self.lastKillAt = nil
    WipeRecords(self.recentKills)
    self.targetAliveAt = nil
    self.targetName = nil
    self.targetGUID = nil
    self.targetIsPlayer = nil
    self.targetIsTrivial = nil
    self:UpdateCounter()
end

function KS:StopSound()
    if self.soundHandle and type(self.soundHandle) == "number" and StopSound then
        pcall(StopSound, self.soundHandle, 0)
    end
    self.soundHandle = nil
end

function KS:NameIsSelf(name)
    name = ShortName(name)
    if not name then
        return false
    end
    local mine = self.playerName or ShortName(PlainStringCall(UnitName, "player"))
    if mine then
        self.playerName = mine
    end
    return mine ~= nil and name == mine
end

function KS:GuidIsSelf(guid)
    guid = KS.PlainString(guid)
    if not guid then
        return false
    end
    local myGuid = self.playerGUID or PlainStringCall(UnitGUID, "player")
    if myGuid then
        self.playerGUID = myGuid
    end
    return myGuid ~= nil and guid == myGuid
end

function KS:IsCombatActive(now)
    now = KS.PlainNumber(now)
    if not now then
        return self.inCombat and true or false
    end
    if self.inCombat then
        return true
    end
    if PlainBool(UnitAffectingCombat, "player") == true or PlainBool(UnitAffectingCombat, "pet") == true then
        self.inCombat = true
        self.lastCombatAt = now
        return true
    end
    local last = KS.PlainNumber(self.lastCombatAt)
    if last and (now - last) <= 2.5 then
        return true
    end
    return false
end

function KS:PruneRecent(now)
    now = KS.PlainNumber(now)
    if not now then
        return
    end
    local recent = self.recentKills
    for i = #recent, 1, -1 do
        local rec = recent[i]
        local at = type(rec) == "table" and KS.PlainNumber(rec.at) or nil
        if not at or (now - at) > GUID_WINDOW then
            ReleaseRecord(rec)
            table_remove(recent, i)
        end
    end
end

local function IsKillPvP(self, guid, source, isPlayerHint)
    if source == "HONOR" then
        return true
    end
    if source == "XP" then
        return false
    end
    if guid then
        if string_find(guid, "^Player%-") then
            return true
        end
        if string_find(guid, "^Creature%-") or string_find(guid, "^Pet%-") or string_find(guid, "^Vehicle%-") then
            return false
        end
    end
    if isPlayerHint ~= nil then
        return isPlayerHint == true
    end
    if self.inPvPInstance then
        return true
    end
    return false
end

function KS:CreditKill(name, guid, source, happened, isPlayerHint, isTrivialHint)
    local db = self:GetDB()
    if not db or not db.enabled then
        return
    end
    if PlainBool(UnitIsDeadOrGhost, "player") == true then
        return
    end

    local now = KS.Now()
    if not now then
        return
    end
    if KS.PlainNumber(happened) == nil or happened > now or (now - happened) > 3 then
        happened = now
    end
    local previousKill = KS.PlainNumber(self.lastKillAt)
    if previousKill and happened < previousKill then
        happened = now
    end

    if source == true or source == "XP" then
        source = "XP"
    elseif type(source) ~= "string" or source == "" then
        source = "GENERIC"
    end

    name = ShortName(name)
    guid = KS.PlainString(guid)
    if (name and self:NameIsSelf(name)) or (guid and self:GuidIsSelf(guid)) then
        return
    end

    local isPvP = IsKillPvP(self, guid, source, isPlayerHint)
    if isPvP then
        if db.trackPvP == false then
            return
        end
    else
        if db.trackPvE == false then
            return
        end
        if db.ignoreGray and source ~= "XP" then
            local watched = source == "TARGET"
                or (guid and self.targetGUID and guid == self.targetGUID)
                or (name and self.targetName and name == self.targetName)
                or (not name and not guid and self.targetAliveAt ~= nil)
            if isTrivialHint == true or (watched and isTrivialHint == nil and (self.targetIsTrivial == true or PlainBool(UnitIsTrivial, "target") == true)) then
                return
            end
        end
    end

    self:PruneRecent(now)
    local recent = self.recentKills

    if guid then
        for i = 1, #recent do
            local rec = recent[i]
            local seenAt = KS.PlainNumber(rec.at)
            if rec.guid == guid and seenAt and (now - seenAt) < GUID_WINDOW then
                if name and not rec.name then
                    rec.name = name
                end
                if rec.sources then
                    rec.sources[source] = true
                end
                return
            end
        end
    end

    if source ~= "GENERIC" then
        for i = 1, #recent do
            local rec = recent[i]
            local seenAt = KS.PlainNumber(rec.at)
            if seenAt and (now - seenAt) <= CORRELATE_WINDOW and rec.sources and not rec.sources[source] then
                local nameMatch = (not rec.name) or (not name) or (rec.name == name)
                local guidMatch = (not rec.guid) or (not guid) or (rec.guid == guid)
                if nameMatch and guidMatch then
                    if name and not rec.name then
                        rec.name = name
                    end
                    if guid and not rec.guid then
                        rec.guid = guid
                    end
                    rec.sources[source] = true
                    return
                end
            end
        end
    end

    while #recent >= MAX_RECENT_KILLS do
        ReleaseRecord(table_remove(recent, 1))
    end

    local rec = AcquireRecord()
    rec.at = now
    rec.name = name
    rec.guid = guid
    rec.sources[source] = true
    recent[#recent + 1] = rec

    local window = self:CurrentWindow()
    if self.streak > 0 and previousKill and (happened - previousKill) <= window then
        self.streak = self.streak + 1
    else
        self.streak = 1
        self.firedTier = 0
    end
    self.lastKillAt = happened
    self:AnnounceIfNeeded()
    self:UpdateCounter()
    if StartTicker then
        StartTicker()
    end
end

local function TryPlaySoundFile(self, file, channel)
    local ok, first, second = pcall(PlaySoundFile, file, channel)
    if not ok then
        return false
    end
    if KS.IsSecret(first) or KS.IsSecret(second) then
        return true
    end
    if first == true then
        if type(second) == "number" and second > 0 then
            self.soundHandle = second
        end
        return true
    end
    if type(first) == "number" and first > 0 then
        self.soundHandle = first
        return true
    end
    if first == nil and second == nil then
        return true
    end
    return false
end

function KS:PrepareTiers()
    if self.tiersReady then
        return
    end
    for i = 1, #self.tiers do
        local tier = self.tiers[i]
        local title = tier.title or ""
        tier.upperTitle = string_upper(title)
        tier.testSub = string_format("%d KILL STREAK!", tier.streakCount or i)
        local sound = tier.sound
        if type(sound) == "string" then
            local forward = string_gsub(sound, "\\", "/")
            if forward ~= sound then
                tier.soundForward = forward
            end
        end
    end
    self.tiersReady = true
end

function KS:PlaySound(path, force, forwardPath)
    if not path or path == "" or not PlaySoundFile then
        return
    end
    local db = self:GetDB()
    if not force then
        if not (db and db.sound) then
            return
        end
        local volume = KS.PlainNumber(db.soundVolume)
        if volume ~= nil and volume <= 0 then
            return
        end
    end

    self:StopSound()
    local channel = db and db.soundChannel or "Master"
    if not SOUND_CHANNELS[channel] then
        channel = "Master"
    end
    if TryPlaySoundFile(self, path, channel) then
        return
    end
    if type(forwardPath) == "string" and forwardPath ~= "" and forwardPath ~= path then
        if TryPlaySoundFile(self, forwardPath, channel) then
            return
        end
    end
    if force then
        self:Print("The sound did not play. Turn up the selected sound channel volume, then try again.")
    end
end

function KS:SendTierAnnouncement(tier, streakCount)
    local db = self:GetDB()
    if not db or not tier then
        return
    end
    local count = streakCount or tier.streakCount or 0
    local title = tier.title or "Kill Streak"

    if db.chatAnnounce then
        local msg = string_format("%s! (%d Kill Streak)", title, count)
        local channel = db.announceChannel or "SELF"
        local sendChat = (C_ChatInfo and C_ChatInfo.SendChatMessage) or SendChatMessage
        if channel == "SELF" or type(sendChat) ~= "function" then
            self:Print(msg)
        elseif channel == "PARTY" or channel == "RAID" then
            if self.rosterBus == nil then
                self.rosterBus = ((_G.XiusCore and _G.XiusCore.UseService) and _G.XiusCore:UseService("RosterBus")) or false
            end
            local rb = self.rosterBus or nil
            local targetChat
            if LE_PARTY_CATEGORY_INSTANCE and PlainBool(IsInGroup, LE_PARTY_CATEGORY_INSTANCE) == true then
                targetChat = "INSTANCE_CHAT"
            elseif channel == "RAID" and ((rb and rb.IsInRaid and rb:IsInRaid()) or PlainBool(IsInRaid) == true) then
                targetChat = "RAID"
            elseif (rb and rb.IsInGroup and rb:IsInGroup()) or PlainBool(IsInGroup) == true then
                targetChat = "PARTY"
            end
            if targetChat then
                local ok, sent = pcall(sendChat, msg, targetChat)
                if not ok or sent == false then
                    self:Print(msg)
                end
            else
                self:Print(msg)
            end
        elseif channel == "EMOTE" or channel == "SAY" or channel == "YELL" then
            local ok, sent = pcall(sendChat, msg, channel)
            if not ok or sent == false then
                self:Print(msg)
            end
        else
            self:Print(msg)
        end
    end

    if db.emoteAnnounce and type(DoEmote) == "function" then
        local token = db.emoteToken
        if not VALID_EMOTE_TOKENS[token] then
            token = "ROAR"
        end
        pcall(DoEmote, token, "none")
    end
end

function KS:AnnounceTier(tier, streakCount)
    if not tier then
        return
    end
    local count = streakCount or tier.streakCount or 0
    local title = tier.upperTitle or string_upper(tier.title or "")
    local sub = (count == tier.streakCount and tier.testSub) or string_format("%d KILL STREAK!", count)
    self:ShowBanner(title, sub)
    self:PlaySound(tier.sound, false, tier.soundForward)
    self:SendTierAnnouncement(tier, count)
end

function KS:AnnounceIfNeeded()
    local config = self.tiers
    local reached = self.firedTier or 0
    local index = reached
    local i = reached + 1
    while config[i] do
        if self.streak >= config[i].streakCount then
            index = i
        else
            break
        end
        i = i + 1
    end
    if index > reached then
        self.firedTier = index
        for t = index, reached + 1, -1 do
            if self:IsTierEnabled(t) then
                self:AnnounceTier(config[t], self.streak)
                break
            end
        end
    end
end

function KS:CheckExpiry()
    local last = KS.PlainNumber(self.lastKillAt)
    if not self.streak or self.streak <= 0 or not last then
        return
    end
    local now = KS.Now()
    if now and (now - last) > self:CurrentWindow() then
        self:ResetStreak()
    end
end

local function UnitIdentity(unit)
    if C_Secrets and C_Secrets.ShouldUnitIdentityBeSecret then
        if PlainBool(C_Secrets.ShouldUnitIdentityBeSecret, unit) == true then
            return nil, nil
        end
    end
    return ShortName(PlainStringCall(UnitName, unit)), PlainStringCall(UnitGUID, unit)
end

function KS:OnCombatText(eventType, name)
    if not self.loaded then
        return
    end
    local token = SafeText(eventType)
    if not token then
        return
    end
    token = string_upper(token)
    local source
    if token == "KILLINGBLOW" or token == "KILLING_BLOW" then
        source = "KB"
    elseif token == "PARTY_KILL" or token == "PARTYKILL" then
        source = "PARTYKILL"
    else
        return
    end
    self:CreditKill(ShortName(name), nil, source)
end

local function NameFromXP(text)
    local name = MatchPattern(text, "^(.+) dies,")
    if name then
        return name
    end
    name = MatchPattern(text, "^(.+) dies%.")
    if name then
        return name
    end
    EnsurePatterns()
    for i = 1, #xpPatterns do
        name = MatchPattern(text, xpPatterns[i])
        if name then
            return name
        end
    end
    return nil
end

local function IsQuestXP(text)
    text = SafeText(text)
    if not text then
        return true
    end
    if string_find(text, "dies", 1, true) then
        return false
    end
    EnsurePatterns()
    if unnamedXPPrefix and string_sub(text, 1, string_len(unnamedXPPrefix)) == unnamedXPPrefix then
        return true
    end
    return string_find(text, "^You gain ") and true or false
end

function KS:OnXPGain(message)
    if not self.loaded or not TrackingEnabled() then
        return
    end
    local now = KS.Now()
    if not now then
        return
    end
    local turnin = KS.PlainNumber(self.lastQuestTurnin)
    local recentQuest = turnin and (now - turnin) < 1.5

    if KS.IsSecret(message) then
        if not recentQuest then
            self:CreditKill(nil, nil, "XP")
        end
        return
    end

    local text = SafeText(message)
    if not text then
        return
    end
    local name = NameFromXP(text)
    if recentQuest and not name and IsQuestXP(text) then
        return
    end
    if name then
        self:CreditKill(name, nil, "XP")
        return
    end
    if IsQuestXP(text) then
        return
    end
    if string_find(text, "dies", 1, true) then
        self:CreditKill(nil, nil, "XP")
    end
end

function KS:OnQuestTurnedIn()
    local now = KS.Now()
    if now then
        self.lastQuestTurnin = now
    end
end

function KS:OnHonorGain(message)
    if not self.loaded or not TrackingEnabled() then
        return
    end
    if KS.IsSecret(message) then
        self:CreditKill(nil, nil, "HONOR")
        return
    end
    local text = SafeText(message)
    if not text then
        return
    end
    local name = MatchPattern(text, "^(.+) dies,")
    if not name then
        EnsurePatterns()
        for i = 1, #honorPatterns do
            name = MatchPattern(text, honorPatterns[i])
            if name then
                break
            end
        end
    end
    if name or string_find(text, "dies", 1, true) then
        self:CreditKill(name, nil, "HONOR")
    end
end

function KS:OnHostileDeathChat(message)
    if not self.loaded or not TrackingEnabled() then
        return
    end
    local text = SafeText(message)
    if not text then
        return
    end
    EnsurePatterns()
    local name = MatchPattern(text, slainPattern) or MatchPattern(text, "^You have slain (.+)!$")
    if name then
        self:CreditKill(name, nil, "SLAIN")
    end
end

function KS:OnPartyKill(attackerGUID, targetGUID)
    if not self.loaded or not TrackingEnabled() then
        return
    end
    local victimGUID = KS.PlainString(targetGUID)
    if KS.IsSecret(attackerGUID) then
        if PlainBool(IsInGroup) ~= true then
            self:CreditKill(nil, victimGUID, "PARTYKILL")
        end
        return
    end
    local killerGUID = KS.PlainString(attackerGUID)
    if not killerGUID then
        return
    end
    local playerGUID = self.playerGUID or PlainStringCall(UnitGUID, "player")
    if playerGUID then
        self.playerGUID = playerGUID
    end
    local petGUID = PlainStringCall(UnitGUID, "pet")
    local vehicleGUID = PlainStringCall(UnitGUID, "vehicle")
    if (playerGUID and killerGUID == playerGUID) or (petGUID and killerGUID == petGUID) or (vehicleGUID and killerGUID == vehicleGUID) then
        if petGUID then
            self.petGUID = petGUID
        end
        if vehicleGUID then
            self.vehicleGUID = vehicleGUID
        end
        self:CreditKill(nil, victimGUID, "PARTYKILL")
    end
end

local function ReadPvpKills()
    if GetPVPSessionStats then
        local ok, kills = pcall(GetPVPSessionStats)
        if ok then
            kills = KS.PlainNumber(kills)
            if kills and kills >= 0 then
                return kills
            end
        end
    end
    if GetPVPLifetimeStats then
        local ok, kills = pcall(GetPVPLifetimeStats)
        if ok then
            kills = KS.PlainNumber(kills)
            if kills and kills >= 0 then
                return kills
            end
        end
    end
    return nil
end

function KS:SnapshotPvpKills()
    self.pvpKills = ReadPvpKills()
end

function KS:OnPvpKillsChanged()
    if not self.loaded or not TrackingEnabled() then
        return
    end
    local current = ReadPvpKills()
    local previous = KS.PlainNumber(self.pvpKills)
    if not current then
        return
    end
    self.pvpKills = current
    if not previous then
        return
    end
    local delta = current - previous
    if delta <= 0 or delta > 5 then
        return
    end
    for _ = 1, delta do
        self:CreditKill(nil, nil, "HONOR", nil, true, false)
    end
end

local function ClearTargetState(self)
    self.targetAliveAt = nil
    self.targetName = nil
    self.targetGUID = nil
    self.targetIsPlayer = nil
    self.targetIsTrivial = nil
end

function KS:WatchTarget(fromTargetChange)
    if not TrackingEnabled() then
        return
    end
    if PlainBool(UnitExists, "target") ~= true then
        ClearTargetState(self)
        return
    end
    local isDead = PlainBool(UnitIsDeadOrGhost, "target")
    if isDead == nil then
        return
    end
    if not isDead and not fromTargetChange and self.targetAliveAt then
        return
    end
    if PlainBool(UnitIsUnit, "target", "player") ~= false then
        ClearTargetState(self)
        return
    end
    if UnitIsFeignDeath and PlainBool(UnitIsFeignDeath, "target") == true then
        return
    end
    local now = KS.Now()
    if not now then
        return
    end
    if not isDead then
        if PlainBool(UnitCanAttack, "player", "target") ~= true then
            ClearTargetState(self)
            return
        end
        if UnitIsTapDenied and PlainBool(UnitIsTapDenied, "target") == true then
            ClearTargetState(self)
            return
        end
        local name, guid = UnitIdentity("target")
        self.targetAliveAt = now
        self.targetName = name
        self.targetGUID = guid
        self.targetIsPlayer = PlainBool(UnitIsPlayer, "target")
        self.targetIsTrivial = UnitIsTrivial and PlainBool(UnitIsTrivial, "target") or nil
        if StartTicker then
            StartTicker()
        end
        return
    end
    if fromTargetChange then
        ClearTargetState(self)
        return
    end
    self:CreditWatchedTarget()
end

function KS:CreditWatchedTarget()
    local now = KS.Now()
    if not now then
        return
    end
    if UnitIsFeignDeath and PlainBool(UnitIsFeignDeath, "target") == true then
        return
    end
    if UnitIsTapDenied and PlainBool(UnitIsTapDenied, "target") == true then
        ClearTargetState(self)
        return
    end
    local seen = self.targetAliveAt
    local savedName = self.targetName
    local savedGUID = self.targetGUID
    local savedIsPlayer = self.targetIsPlayer
    local savedIsTrivial = self.targetIsTrivial
    ClearTargetState(self)
    if not KS.PlainNumber(seen) then
        return
    end
    local name, guid = UnitIdentity("target")
    if savedGUID and guid and savedGUID ~= guid then
        return
    end
    if self:IsCombatActive(now) then
        self:CreditKill(name or savedName, guid or savedGUID, "TARGET", nil, savedIsPlayer, savedIsTrivial)
    end
end

function KS:OnUnitDied(unit)
    if not self.loaded or not TrackingEnabled() then
        return
    end
    unit = KS.PlainString(unit)
    if unit and unit ~= "target" then
        return
    end
    if PlainBool(UnitExists, "target") ~= true then
        ClearTargetState(self)
        return
    end
    local isDead = PlainBool(UnitIsDeadOrGhost, "target")
    if isDead == false then
        return
    end
    self:CreditWatchedTarget()
end

-- Forwarded from XiusXPRepTracker Core.lua shared event handlers
function KS:OnCombatEnter()
    if not self.loaded or not self.trackingEventsRegistered then
        return
    end
    self.inCombat = true
    local now = KS.Now()
    if now then
        self.lastCombatAt = now
    end
    StartTicker()
    self:WatchTarget(false)
end

function KS:OnCombatLeave()
    if not self.loaded or not self.trackingEventsRegistered then
        return
    end
    self.inCombat = false
    local now = KS.Now()
    if now then
        self.lastCombatAt = now
    end
    if self._layoutNeedsRegenFlush then
        self:FlushLayout()
    end
    StartTicker()
    self:WatchTarget(false)
end

function KS:OnEnteringWorld()
    if not self.loaded then
        return
    end
    ClearTargetState(self)
    self.playerName = ShortName(PlainStringCall(UnitName, "player")) or self.playerName
    self.playerGUID = PlainStringCall(UnitGUID, "player") or self.playerGUID
    self.petGUID = PlainStringCall(UnitGUID, "pet") or self.petGUID
    self.vehicleGUID = PlainStringCall(UnitGUID, "vehicle") or self.vehicleGUID
    self:SnapshotPvpKills()
    self:UpdateInstanceState()
end

local function EventAllowed(eventName)
    if type(eventName) ~= "string" or string_find(eventName, "COMBAT_LOG", 1, true) then
        return false
    end
    if C_EventUtils and C_EventUtils.IsEventValid then
        local ok, valid = pcall(C_EventUtils.IsEventValid, eventName)
        if ok and valid == false then
            return false
        end
    end
    return true
end

local function RegisterSafe(frame, eventName)
    if not EventAllowed(eventName) then
        return false
    end
    return pcall(frame.RegisterEvent, frame, eventName)
end

local function RegisterUnitSafe(frame, eventName, unit)
    if not EventAllowed(eventName) then
        return false
    end
    if frame.RegisterUnitEvent then
        local ok = pcall(frame.RegisterUnitEvent, frame, eventName, unit)
        if ok then
            return true
        end
    end
    return pcall(frame.RegisterEvent, frame, eventName)
end

local function RegisterUnitOnly(frame, eventName, unit)
    if not EventAllowed(eventName) or not frame.RegisterUnitEvent then
        return false
    end
    return pcall(frame.RegisterUnitEvent, frame, eventName, unit)
end

function KS:RegisterTrackingEvents()
    if self.trackingEventsRegistered then
        return
    end
    self.trackingEventsRegistered = true
    local core = _G.XiusCore
    local feedBound = false
    if type(core) == "table" and type(core.RegisterCallback) == "function" and core.UseService and core:UseService("CombatFeed") then
        feedBound = true
        if not self.combatFeedBound then
            self.combatFeedBound = true
            core:RegisterCallback("XIUS_COMBAT_FEED", KS, function(_, event, arg1, arg2)
                if event == "CHAT_MSG_COMBAT_HOSTILE_DEATH" then
                    KS:OnHostileDeathChat(arg1)
                elseif event == "CHAT_MSG_COMBAT_HONOR_GAIN" then
                    KS:OnHonorGain(arg1)
                elseif event == "PARTY_KILL" then
                    KS:OnPartyKill(arg1, arg2)
                elseif event == "PLAYER_PVP_KILLS_CHANGED" then
                    KS:OnPvpKillsChanged()
                elseif event == "UNIT_DIED" then
                    KS:OnUnitDied(arg1 or "target")
                end
            end)
        end
    end
    for i = 1, #KS_ONLY_EVENTS do
        RegisterSafe(eventFrame, KS_ONLY_EVENTS[i])
    end
    if not feedBound then
        for i = 1, #FEED_FALLBACK_EVENTS do
            RegisterSafe(eventFrame, FEED_FALLBACK_EVENTS[i])
        end
        RegisterUnitOnly(eventFrame, "UNIT_DIED", "target")
    end
    RegisterUnitSafe(eventFrame, "UNIT_HEALTH", "target")
end

function KS:UnregisterTrackingEvents()
    self.trackingEventsRegistered = false
    for i = 1, #KS_ONLY_EVENTS do
        pcall(eventFrame.UnregisterEvent, eventFrame, KS_ONLY_EVENTS[i])
    end
    for i = 1, #FEED_FALLBACK_EVENTS do
        pcall(eventFrame.UnregisterEvent, eventFrame, FEED_FALLBACK_EVENTS[i])
    end
    pcall(eventFrame.UnregisterEvent, eventFrame, "UNIT_HEALTH")
    pcall(eventFrame.UnregisterEvent, eventFrame, "UNIT_DIED")
    if eventFrame.tickerActive then
        eventFrame.tickerActive = false
        eventFrame:SetScript("OnUpdate", nil)
    end
end

function KS:SetTrackingActive(active)
    if active then
        local wasOff = not self.trackingEventsRegistered
        self:RegisterTrackingEvents()
        if not wasOff then
            return
        end
        self:UpdateInstanceState()
        self:SnapshotPvpKills()
        if self.inCombat or (self.streak and self.streak > 0) or self.targetAliveAt then
            StartTicker()
        end
        return
    end
    self:UnregisterTrackingEvents()
end

local function TickerOnUpdate(self, elapsed)
    if not KS.loaded or not TrackingEnabled() then
        self.tickerActive = false
        self:SetScript("OnUpdate", nil)
        return
    end
    elapsed = KS.PlainNumber(elapsed)
    if not elapsed or elapsed < 0 then
        return
    end
    if elapsed > 1 then
        elapsed = 1
    end
    self.accum = self.accum + elapsed
    if self.accum < 0.1 then
        return
    end
    self.accum = 0

    local now = KS.Now()
    if not now then
        return
    end
    local hasStreak = KS.streak and KS.streak > 0
    local hasRecent = #KS.recentKills > 0
    local combatActive = KS:IsCombatActive(now)

    if hasStreak then
        if PlainBool(UnitIsDeadOrGhost, "player") == true then
            KS:ResetStreak()
            hasStreak = false
        else
            KS:CheckExpiry()
            hasStreak = KS.streak and KS.streak > 0
        end
    end
    if hasRecent then
        KS:PruneRecent(now)
        hasRecent = #KS.recentKills > 0
    end
    if KS.targetAliveAt then
        KS:WatchTarget(false)
    end
    local db = KS:GetDB()
    if hasStreak or (db and db.unlocked) then
        KS:UpdateCounter()
    end

    if not hasStreak and not hasRecent and not combatActive then
        self.tickerActive = false
        self:SetScript("OnUpdate", nil)
    end
end

StartTicker = function()
    if not TrackingEnabled() then
        if eventFrame.tickerActive then
            eventFrame.tickerActive = false
            eventFrame:SetScript("OnUpdate", nil)
        end
        return
    end
    if not eventFrame.tickerActive then
        eventFrame.tickerActive = true
        eventFrame.accum = 0
        eventFrame:SetScript("OnUpdate", TickerOnUpdate)
    end
end

eventFrame:SetScript("OnEvent", function(_, event, arg1, arg2)
    if not KS.loaded then
        return
    end
    if event == "PLAYER_DEAD" then
        KS:ResetStreak()
    elseif event == "COMBAT_TEXT_UPDATE" then
        KS:OnCombatText(arg1, arg2)
    elseif event == "CHAT_MSG_COMBAT_HOSTILE_DEATH" then
        KS:OnHostileDeathChat(arg1)
    elseif event == "CHAT_MSG_COMBAT_HONOR_GAIN" then
        KS:OnHonorGain(arg1)
    elseif event == "PARTY_KILL" then
        KS:OnPartyKill(arg1, arg2)
    elseif event == "PLAYER_PVP_KILLS_CHANGED" then
        KS:OnPvpKillsChanged()
    elseif event == "QUEST_COMPLETE" then
        KS:OnQuestTurnedIn()
    elseif event == "PLAYER_TARGET_CHANGED" then
        ClearTargetState(KS)
        KS:WatchTarget(true)
    elseif event == "PLAYER_ENTER_COMBAT" then
        local now = KS.Now()
        if now then
            KS.lastCombatAt = now
        end
        StartTicker()
        KS:WatchTarget(false)
    elseif event == "UNIT_HEALTH" or event == "UNIT_DIED" then
        local unit = KS.PlainString(arg1)
        if arg1 ~= nil and unit ~= "target" then
            return
        end
        if event == "UNIT_DIED" then
            KS:OnUnitDied(unit or "target")
            return
        end
        if not KS.targetAliveAt then
            return
        end
        local now = KS.Now()
        local seen = eventFrame.healthAt
        if now and seen and (now - seen) < 0.1 then
            return
        end
        eventFrame.healthAt = now
        KS:WatchTarget(false)
    end
end)

function KS:Init()
    if self.loaded then
        return
    end
    SecretSvc()
    CombatSvc()
    self:SanitizeDB(self:GetDB())
    self:PrepareTiers()
    EnsurePatterns()
    self.streak = 0
    self.firedTier = 0
    self.lastKillAt = nil
    WipeRecords(self.recentKills)
    ClearTargetState(self)
    local gate = CombatSvc()
    if gate and gate.InCombat then
        self.inCombat = gate:InCombat() and true or false
    else
        self.inCombat = PlainBool(UnitAffectingCombat, "player") == true
    end
    self.lastCombatAt = self.inCombat and (KS.Now() or 0) or 0
    self.lastQuestTurnin = 0
    self.playerName = ShortName(PlainStringCall(UnitName, "player"))
    self.playerGUID = PlainStringCall(UnitGUID, "player")
    self:UpdateInstanceState()
    self:CreateBanner()
    self:CreateCounter()
    self:RegisterMovers()
    self:ApplyBannerScale()
    self:ApplyBannerPosition()
    self:ApplyCounterPosition()
    self.loaded = true
    self:SetTrackingActive(TrackingEnabled())
    self:UpdateLock()
end

function KS:Test(index)
    if not self.banner then
        self:Print("Still loading. Try again in a moment.")
        return
    end
    local tier = self.tiers[index]
    if not tier then
        self:Print("Use /xkill test for Toasty, or /xkill test 1 through 10.")
        return
    end
    local title = tier.upperTitle or string_upper(tier.title or "")
    local sub = tier.testSub or string_format("%d KILL STREAK!", tier.streakCount or index)
    self:ShowBanner(title, sub)
    self:PlaySound(tier.sound, true, tier.soundForward)
end

function KS:OpenOptions()
    if FBT.OpenOptions then
        FBT:OpenOptions("killstreak")
        return
    end
    local Lib = _G.XiusCoreSettingsLib
    if Lib and Lib.OpenModule then
        Lib:OpenModule("XPRep", "killstreak")
    end
end

function KS:HandleSlash(message)
    local text = string_lower(Trim(SafeText(message) or ""))
    if text == "" or text == "options" or text == "config" then
        self:OpenOptions()
        return
    end
    if text == "test" then
        self:Test(10)
        return
    end
    if text == "reset" or text == "clear" then
        self:ResetStreak()
        self:Print("Streak cleared.")
        return
    end
    if text == "resetpos" or text == "default" then
        self:ResetPositions()
        self:Print("Kill Streak banner and counter positions reset to default.")
        return
    end
    if text == "unlock" then
        self:SetUnlocked(true)
        self:Print("Kill Streak banner and counter unlocked. Drag to move.")
        return
    end
    if text == "lock" then
        self:SetUnlocked(false)
        self:Print("Kill Streak banner and counter locked.")
        return
    end
    if text == "counter" then
        local nextState = not (self:GetDB().showCounter ~= false)
        self:SetShowCounter(nextState)
        self:Print("Kill Streak counter " .. (nextState and "shown." or "hidden."))
        return
    end
    if text == "sound" then
        local nextState = not self:GetDB().sound
        self:SetSoundEnabled(nextState)
        self:Print("Streak sounds " .. (nextState and "enabled." or "disabled."))
        return
    end
    if text == "on" or text == "enable" then
        self:SetEnabled(true)
        self:Print("Kill streaks enabled.")
        return
    end
    if text == "off" or text == "disable" then
        self:SetEnabled(false)
        self:Print("Kill streaks disabled.")
        return
    end

    local tierText = string_match(text, "^test%s+(%d+)$")
    if tierText then
        local tier = tonumber(tierText)
        if tier and tier >= 1 and tier <= #self.tiers then
            self:Test(tier)
        else
            self:Print("Pick a tier from 1 to " .. tostring(#self.tiers) .. ".")
        end
        return
    end

    self:Print("Commands: /xkill (options), /xkill test [1-10], /xkill reset, /xkill counter, /xkill unlock, /xkill lock, /xkill resetpos, /xkill sound, /xkill on, /xkill off.")
end

SLASH_XIUSKILLSTREAK1 = "/xkill"
SLASH_XIUSKILLSTREAK2 = "/xks"
SLASH_XIUSKILLSTREAK3 = "/xiuskillstreak"
SlashCmdList.XIUSKILLSTREAK = function(message)
    KS:HandleSlash(message)
end

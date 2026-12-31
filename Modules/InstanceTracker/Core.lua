--[[
    Xius Tracker — Instance Tracker Core
    Lightweight, Nova Instance Tracker-inspired module for WoW Forever 1.60.1.
    Tracks 10/hr & 30/24h lockouts (from exit time), per-run stats, gold trades,
    daily Tarnished Undermine Real bosses, profession cooldowns, and alt snapshots.

    Architecture:
      - Per-character alt data keyed strictly by UnitGUID("player").
      - Reuses XiusCore's AccountGold database (no duplicate gold store).
      - Heavy in-instance events are registered ONLY while IsInInstance() is true.
      - Zero perpetual OnUpdate loops; full InCombatLockdown() & secret-value guards.
]]

local addonName, FBT = ...
FBT.InstanceTracker = FBT.InstanceTracker or {}
local IT = FBT.InstanceTracker

local type = type
local pairs = pairs
local ipairs = ipairs
local pcall = pcall
local tostring = tostring
local tonumber = tonumber
local select = select
local floor = math.floor
local max = math.max
local format = string.format
local match = string.match
local gsub = string.gsub
local find = string.find
local insert = table.insert
local remove = table.remove
local sort = table.sort

local CreateFrame = CreateFrame
local GetTime = GetTime
local GetServerTime = GetServerTime
local InCombatLockdown = InCombatLockdown
local C_Timer = C_Timer
local C_Spell = C_Spell
local C_Container = C_Container
local C_CurrencyInfo = C_CurrencyInfo
local C_DateAndTime = C_DateAndTime
local C_ChatInfo = C_ChatInfo

IT.HOURLY_LIMIT = 10
IT.DAILY_LIMIT = 30
IT.HOUR_SEC = 3600
IT.DAY_SEC = 86400
IT.MAX_INSTANCES = 100
IT.MAX_TRADES = 100
IT.REAL_CURRENCY_ID = 3469
IT.REAL_ITEM_ID = 226404
IT.REAL_CAP = 165

local PROF_CD_SPELLS = {
    11479, 11480, 17187, 17559, 17560, 17561,
    17562, 17563, 17564, 17565, 17566, 25146,
    18560, -- Mooncloth
}
local SALT_SHAKER_ITEM = 15846

local IN_INSTANCE_EVENTS = {
    "ENCOUNTER_END",
    "BOSS_KILL",
    "UPDATE_INSTANCE_INFO",
    "CHAT_MSG_COMBAT_XP_GAIN",
    "CHAT_MSG_MONEY",
    "CHAT_MSG_COMBAT_FACTION_CHANGE",
    "CHAT_MSG_CURRENCY",
    "CHAT_MSG_LOOT",
}

local DEFAULTS = {
    enabled = true,
    printSummary = false,
    summaryToGroup = false,
    announceReset = false,
    trackPvP = true,
    maxInstances = 100,
    maxTrades = 100,
    windowPos = nil,
}

local state = {
    inInstance = false,
    instanceEventsActive = false,
    activeRun = nil,
    enabled = false,
    tradeWho = nil,
    tradeClass = nil,
    tradePlayerMoney = 0,
    tradeTargetMoney = 0,
    snapshotPending = false,
    lastBossName = nil,
    lastBossAt = 0,
}
IT.state = state

---------------------------------------------------------------------------
-- Secret-Value & Combat Helpers
---------------------------------------------------------------------------

local function IsSecret(v)
    if type(v) == "nil" then return false end
    local core = _G.XiusCore
    if type(core) == "table" and core.Hidden then
        return core:Hidden(v)
    end
    if type(_G.issecretvalue) == "function" then
        local ok, sec = pcall(_G.issecretvalue, v)
        if ok and sec then
            return true
        end
    end
    if type(_G.issecrettable) == "function" then
        local ok, sec = pcall(_G.issecrettable, v)
        if ok and sec then
            return true
        end
    end
    if type(_G.canaccessvalue) == "function" then
        local ok, can = pcall(_G.canaccessvalue, v)
        if ok and not can then
            return true
        end
    end
    return false
end

local function SafeStr(v, fallback)
    if type(v) == "nil" or IsSecret(v) then
        return fallback
    end
    local ok, k = pcall(type, v)
    if not ok or k ~= "string" or v == "" then
        return fallback
    end
    return v
end

local function SafeNum(v, fallback)
    if v == nil or IsSecret(v) then
        return fallback
    end
    local ok, k = pcall(type, v)
    if not ok then
        return fallback
    end
    if k == "number" then
        return v
    end
    if k == "string" then
        local n = tonumber(v)
        if n then
            return n
        end
    end
    return fallback
end

local function SafeCall(fn, ...)
    if type(fn) ~= "function" then
        return nil
    end
    local ok, r1, r2, r3, r4, r5 = pcall(fn, ...)
    if not ok then
        return nil
    end
    return r1, r2, r3, r4, r5
end

function IT.InCombat()
    if not InCombatLockdown then
        return false
    end
    local ok, locked = pcall(InCombatLockdown)
    return (not ok) or IsSecret(locked) or (locked == true)
end

function IT.Now()
    if GetServerTime then
        local n = SafeNum(SafeCall(GetServerTime), nil)
        if n and n > 0 then
            return n
        end
    end
    return time and time() or floor(GetTime())
end

function IT.PlayerGUID()
    return SafeStr(SafeCall(_G.UnitGUID, "player"), nil)
end

function IT.PlayerDisplayName()
    local first, second = SafeCall(_G.UnitName, "player")
    first = SafeStr(first, "Player")
    second = SafeStr(second, nil)
    if second and second ~= "" then
        return first .. " " .. second
    end
    return first
end

function IT.FormatDuration(sec)
    local s = max(0, floor(SafeNum(sec, 0) or 0))
    local h = floor(s / 3600)
    local m = floor((s % 3600) / 60)
    local r = s % 60
    if h > 0 then
        return format("%dh %02dm", h, m)
    elseif m > 0 then
        return format("%dm %02ds", m, r)
    end
    return format("%ds", r)
end

function IT.FormatMoney(copper)
    local c = floor(SafeNum(copper, 0) or 0)
    local sign = ""
    if c < 0 then
        sign = "-"
        c = -c
    end
    local core = _G.XiusCore
    if type(core) == "table" and core.FormatMoney then
        return sign .. core:FormatMoney(c)
    end
    local g = floor(c / 10000)
    local s = floor((c % 10000) / 100)
    local b = c % 100
    if g > 0 then
        return format("%s%dg %ds %dc", sign, g, s, b)
    elseif s > 0 then
        return format("%s%ds %dc", sign, s, b)
    end
    return format("%s%dc", sign, b)
end

function IT.GetAltGoldFromCore(altRecord)
    if type(altRecord) ~= "table" then
        return nil
    end
    local guid = SafeStr(altRecord.guid, nil)
    if guid and guid == IT.PlayerGUID() and _G.GetMoney then
        local live = SafeNum(SafeCall(_G.GetMoney), nil)
        if live then
            return live
        end
    end
    local uidb = _G.XiusUIDB
    local chars = uidb and uidb.accountGold and uidb.accountGold.characters
    if type(chars) ~= "table" then
        return nil
    end
    local exact = guid and chars[guid]
    if type(exact) == "table" then return SafeNum(exact.copper or exact.money or exact.gold) end
    if type(exact) == "number" then return SafeNum(exact) end
    local wantName = SafeStr(altRecord.name, nil)
    if not wantName then
        return nil
    end
    for key, rec in pairs(chars) do
        if type(rec) == "table" then
            local rn = SafeStr(rec.name, nil)
            if rn == wantName or find(tostring(key), wantName, 1, true) then
                local amt = SafeNum(rec.copper or rec.money or rec.gold, nil)
                if amt then
                    return amt
                end
            end
        elseif type(rec) == "number" and find(tostring(key), wantName, 1, true) then
            return rec
        end
    end
    return nil
end

function IT.Log(msg)
    print("|cffFFD100Xius Instances:|r " .. tostring(msg or ""))
end

---------------------------------------------------------------------------
-- SavedVariables Schema (XiusXPRepTrackerDB.instanceTracker)
---------------------------------------------------------------------------

function IT.EnsureDB()
    if type(_G.XiusXPRepTrackerDB) ~= "table" then
        _G.XiusXPRepTrackerDB = {}
    end
    local root = _G.XiusXPRepTrackerDB
    if type(root.instanceTracker) ~= "table" then
        root.instanceTracker = {}
    end
    local db = root.instanceTracker
    if type(db.settings) ~= "table" then
        db.settings = {}
    end
    for k, v in pairs(DEFAULTS) do
        if db.settings[k] == nil then
            db.settings[k] = v
        end
    end
    if type(db.instances) ~= "table" then
        db.instances = {}
    end
    if type(db.trades) ~= "table" then
        db.trades = {}
    end
    if type(db.alts) ~= "table" then
        db.alts = {}
    end
    return db
end

function IT.GetSettings()
    return IT.EnsureDB().settings
end

local function TrimHistory(db)
    local s = db.settings
    local maxI = SafeNum(s.maxInstances, IT.MAX_INSTANCES) or IT.MAX_INSTANCES
    local maxT = SafeNum(s.maxTrades, IT.MAX_TRADES) or IT.MAX_TRADES
    while #db.instances > maxI do
        remove(db.instances)
    end
    while #db.trades > maxT do
        remove(db.trades)
    end
end

---------------------------------------------------------------------------
-- Lockout Math (10/hr & 30/24h from Exit Time)
---------------------------------------------------------------------------

function IT.CountsTowardLockout(run)
    if type(run) ~= "table" then
        return false
    end
    if run.isPvp or run.instanceType == "pvp" or run.instanceType == "arena" then
        return false
    end
    if run.instanceType == "raid" and run.hasRaidLockout then
        return false
    end
    return true
end

function IT.GetLockoutCounts()
    local db = IT.EnsureDB()
    local now = IT.Now()
    local hourCount, dayCount = 0, 0
    local oldestHourExit, oldestDayExit = nil, nil

    for i = 1, #db.instances do
        local r = db.instances[i]
        if IT.CountsTowardLockout(r) then
            local ref = SafeNum(r.leftTime, nil) or SafeNum(r.enteredTime, 0) or 0
            if ref > 0 then
                local age = now - ref
                if age < IT.HOUR_SEC then
                    hourCount = hourCount + 1
                    if not oldestHourExit or ref < oldestHourExit then
                        oldestHourExit = ref
                    end
                end
                if age < IT.DAY_SEC then
                    dayCount = dayCount + 1
                    if not oldestDayExit or ref < oldestDayExit then
                        oldestDayExit = ref
                    end
                end
            end
        end
    end

    local nextHourWait = (hourCount >= IT.HOURLY_LIMIT and oldestHourExit) and max(0, IT.HOUR_SEC - (now - oldestHourExit)) or 0
    local nextDayWait = (dayCount >= IT.DAILY_LIMIT and oldestDayExit) and max(0, IT.DAY_SEC - (now - oldestDayExit)) or 0
    local oldestHourRem = oldestHourExit and max(0, IT.HOUR_SEC - (now - oldestHourExit)) or 0
    local oldestDayRem = oldestDayExit and max(0, IT.DAY_SEC - (now - oldestDayExit)) or 0

    return {
        hourCount = hourCount,
        dayCount = dayCount,
        nextHourWait = nextHourWait,
        nextDayWait = nextDayWait,
        oldestHourRem = oldestHourRem,
        oldestDayRem = oldestDayRem,
    }
end

function IT.GetLockoutSummaryLine()
    local c = IT.GetLockoutCounts()
    local hStr = format("%d/%d (1h)", c.hourCount, IT.HOURLY_LIMIT)
    if c.oldestHourRem > 0 then
        hStr = hStr .. " [" .. IT.FormatDuration(c.oldestHourRem) .. "]"
    end
    local dStr = format("%d/%d (24h)", c.dayCount, IT.DAILY_LIMIT)
    if c.nextDayWait > 0 then
        dStr = dStr .. " [" .. IT.FormatDuration(c.nextDayWait) .. "]"
    end
    return hStr .. "  |  " .. dStr
end

function IT.DeleteInstance(index)
    local db = IT.EnsureDB()
    local idx = SafeNum(index, nil)
    if idx and idx >= 1 and idx <= #db.instances then
        if db.instances[idx] == state.activeRun then
            state.activeRun = nil
        end
        remove(db.instances, idx)
        if IT.UI and IT.UI.Refresh then
            IT.UI.Refresh()
        end
        return true
    end
    return false
end

---------------------------------------------------------------------------
-- Per-Alt Snapshot (Keyed by UnitGUID("player"))
---------------------------------------------------------------------------

local function GetNextDailyReset()
    local now = IT.Now()
    if C_DateAndTime and C_DateAndTime.GetSecondsUntilDailyReset then
        local sec = SafeNum(SafeCall(C_DateAndTime.GetSecondsUntilDailyReset), nil)
        if sec and sec > 0 then
            return now + sec
        end
    end
    return now + IT.DAY_SEC
end

local function ScanProfessionCooldowns(alt)
    if type(alt.cooldowns) ~= "table" then
        alt.cooldowns = {}
    end
    local now = IT.Now()
    for name, endAt in pairs(alt.cooldowns) do
        if type(endAt) ~= "number" or endAt <= now then
            alt.cooldowns[name] = nil
        end
    end
    if C_Spell and C_Spell.GetSpellCooldown then
        for i = 1, #PROF_CD_SPELLS do
            local sid = PROF_CD_SPELLS[i]
            local cd = SafeCall(C_Spell.GetSpellCooldown, sid)
            if type(cd) == "table" and not IsSecret(cd) then
                local rem = SafeNum(cd.timeUntilEndOfStartRecovery, nil)
                if not rem then
                    local st = SafeNum(cd.startTime, 0) or 0
                    local dur = SafeNum(cd.duration, 0) or 0
                    if st > 0 and dur > 60 then
                        rem = (st + dur) - GetTime()
                    end
                end
                if rem and rem > 60 then
                    local sName = C_Spell.GetSpellName and SafeStr(SafeCall(C_Spell.GetSpellName, sid), nil)
                    if sName then
                        alt.cooldowns[sName] = floor(now + rem)
                    end
                end
            end
        end
    end
    if C_Container and C_Container.GetContainerNumSlots and C_Container.GetContainerItemID and C_Container.GetContainerItemCooldown then
        local maxBag = _G.NUM_BAG_SLOTS or 4
        for bag = 0, maxBag do
            local slots = SafeNum(SafeCall(C_Container.GetContainerNumSlots, bag), 0) or 0
            for slot = 1, slots do
                local iid = SafeNum(SafeCall(C_Container.GetContainerItemID, bag, slot), nil)
                if iid == SALT_SHAKER_ITEM then
                    local st, dur, enabled = SafeCall(C_Container.GetContainerItemCooldown, bag, slot)
                    st = SafeNum(st, 0) or 0
                    dur = SafeNum(dur, 0) or 0
                    enabled = SafeNum(enabled, 0) or 0
                    if enabled == 1 and st > 0 and dur > 60 then
                        local rem = (st + dur) - GetTime()
                        if rem > 60 then
                            alt.cooldowns["Salt Shaker"] = floor(now + rem)
                        end
                    end
                end
            end
        end
    end
end

local function ScanRaidLockouts(alt)
    local out = {}
    if type(_G.GetNumSavedInstances) == "function" and type(_G.GetSavedInstanceInfo) == "function" then
        local n = SafeNum(SafeCall(_G.GetNumSavedInstances), 0) or 0
        local now = IT.Now()
        for i = 1, n do
            local okI, name, _, reset, _, locked, extended, _, isRaid, _, _, maxEnc, encProg = pcall(_G.GetSavedInstanceInfo, i)
            if okI then
                name = SafeStr(name, nil)
                reset = SafeNum(reset, 0) or 0
                if name and (locked or extended) and reset > 0 then
                    out[#out + 1] = {
                        name = name,
                        expiresAt = now + reset,
                        isRaid = isRaid and true or false,
                        progress = SafeNum(encProg, 0) or 0,
                        maxBosses = SafeNum(maxEnc, 0) or 0,
                    }
                end
            end
        end
    end
    alt.raidLockouts = out
end

function IT.UpdateAltSnapshot()
    if not state.enabled or not IT.GetSettings().enabled then return end
    local guid = IT.PlayerGUID()
    if not guid then
        return
    end
    local db = IT.EnsureDB()
    local alt = db.alts[guid]
    if type(alt) ~= "table" then
        alt = { guid = guid }
        db.alts[guid] = alt
    end

    local now = IT.Now()
    alt.guid = guid
    alt.name = IT.PlayerDisplayName()
    local _, cls = SafeCall(_G.UnitClass, "player")
    alt.class = SafeStr(cls, alt.class or "WARRIOR")
    alt.level = SafeNum(SafeCall(_G.UnitLevel, "player"), alt.level or 1) or 1

    local xpMax = SafeNum(SafeCall(_G.UnitXPMax, "player"), 0) or 0
    local rested = SafeNum(SafeCall(_G.GetXPExhaustion), 0) or 0
    alt.xpMax = xpMax
    alt.restedXP = rested
    alt.restedPct = (xpMax > 0 and alt.level < 60) and floor((rested / xpMax) * 100 + 0.5) or 0

    -- Bag slots
    local freeSlots, totalSlots = 0, 0
    if C_Container and C_Container.GetContainerNumFreeSlots and C_Container.GetContainerNumSlots then
        local maxBag = _G.NUM_BAG_SLOTS or 4
        for bag = 0, maxBag do
            local n = SafeNum(SafeCall(C_Container.GetContainerNumSlots, bag), 0) or 0
            local f, fam = SafeCall(C_Container.GetContainerNumFreeSlots, bag)
            if (SafeNum(fam, 0) or 0) == 0 then
                totalSlots = totalSlots + n
                freeSlots = freeSlots + (SafeNum(f, 0) or 0)
            end
        end
    end
    alt.freeBags = freeSlots
    alt.totalBags = totalSlots

    -- Durability
    local curDur, maxDur = 0, 0
    if type(_G.GetInventoryItemDurability) == "function" then
        for slot = 1, 18 do
            local c, m = SafeCall(_G.GetInventoryItemDurability, slot)
            c = SafeNum(c, nil)
            m = SafeNum(m, nil)
            if c and m and m > 0 then
                curDur = curDur + c
                maxDur = maxDur + m
            end
        end
    end
    alt.durabilityPct = (maxDur > 0) and floor((curDur / maxDur) * 100 + 0.5) or 100

    -- Tarnished Undermine Reals (Forever currency 3469) + daily boss reset
    if type(alt.realsDailyBosses) ~= "table" or (SafeNum(alt.realsResetAt, 0) or 0) <= now then
        alt.realsDailyBosses = {}
        alt.realsResetAt = GetNextDailyReset()
    end
    if C_CurrencyInfo and C_CurrencyInfo.GetCurrencyInfo then
        local cInfo = SafeCall(C_CurrencyInfo.GetCurrencyInfo, IT.REAL_CURRENCY_ID)
        if type(cInfo) == "table" and not IsSecret(cInfo) then
            alt.realsCount = SafeNum(cInfo.quantity, alt.realsCount or 0) or 0
        end
    end

    ScanProfessionCooldowns(alt)
    ScanRaidLockouts(alt)
    alt.updatedAt = now

    if IT.UI and IT.UI.Refresh then
        IT.UI.Refresh()
    end
end

local function QueueAltSnapshot()
    if not state.enabled or state.snapshotPending then return end
    if not (C_Timer and C_Timer.NewTimer) then
        IT.UpdateAltSnapshot()
        return
    end
    local timer
    timer = C_Timer.NewTimer(1, function()
        if state.snapshotPending ~= timer then return end
        state.snapshotPending = nil
        IT.UpdateAltSnapshot()
    end)
    state.snapshotPending = timer
end

---------------------------------------------------------------------------
-- Group Roster, Run Summary & Reset Announcements
---------------------------------------------------------------------------

local function SnapshotGroupRoster()
    local roster = {}
    local function AddUnit(unit)
        if not SafeCall(_G.UnitExists, unit) then
            return
        end
        local uName, uLast = SafeCall(_G.UnitName, unit)
        uName = SafeStr(uName, nil)
        if not uName then
            return
        end
        uLast = SafeStr(uLast, nil)
        local full = (uLast and uLast ~= "") and (uName .. " " .. uLast) or uName
        local _, cls = SafeCall(_G.UnitClass, unit)
        local lvl = SafeNum(SafeCall(_G.UnitLevel, unit), 0) or 0
        roster[#roster + 1] = {
            name = full,
            class = SafeStr(cls, "WARRIOR"),
            level = lvl,
        }
    end
    AddUnit("player")
    if SafeCall(_G.IsInRaid) == true then
        for i = 1, 40 do
            local u = "raid" .. i
            if SafeCall(_G.UnitExists, u) and SafeCall(_G.UnitIsUnit, u, "player") ~= true then
                AddUnit(u)
            end
        end
    elseif SafeCall(_G.IsInGroup) == true then
        for i = 1, 4 do
            AddUnit("party" .. i)
        end
    end
    return roster
end

local function CanSendGroupChat()
    if IT.InCombat() then
        return false
    end
    if C_ChatInfo and C_ChatInfo.InChatMessagingLockdown then
        local locked = SafeCall(C_ChatInfo.InChatMessagingLockdown)
        if locked == true or IsSecret(locked) then
            return false
        end
    end
    return true
end

local function SendGroupMessage(text)
    if not CanSendGroupChat() then
        return
    end
    local sendFn = (C_ChatInfo and C_ChatInfo.SendChatMessage) or _G.SendChatMessage
    if type(sendFn) ~= "function" then
        return
    end
    local chan = nil
    if SafeCall(_G.IsInGroup, _G.LE_PARTY_CATEGORY_INSTANCE) == true then
        chan = "INSTANCE_CHAT"
    elseif SafeCall(_G.IsInRaid) == true then
        chan = "RAID"
    elseif SafeCall(_G.IsInGroup) == true then
        chan = "PARTY"
    end
    if chan then
        pcall(sendFn, text, chan)
    end
end

local function PrintRunSummary(run)
    local s = IT.GetSettings()
    if not s.printSummary or type(run) ~= "table" then
        return
    end
    local dur = max(0, (SafeNum(run.leftTime, IT.Now()) or IT.Now()) - (SafeNum(run.enteredTime, 0) or 0))
    local xpStr = (run.xpGained and run.xpGained > 0) and format(" | %d XP (%d/mob)", run.xpGained, (run.mobCount and run.mobCount > 0) and floor(run.xpGained / run.mobCount) or 0) or ""
    local goldStr = (run.rawMoney and run.rawMoney > 0) and (" | " .. IT.FormatMoney(run.rawMoney)) or ""
    local msg = format(
        "%s (%s): %d mobs%s%s",
        tostring(run.instanceName or "Instance"),
        IT.FormatDuration(dur),
        run.mobCount or 0,
        xpStr,
        goldStr
    )
    if s.summaryToGroup then
        SendGroupMessage("[XiusTracker] " .. msg)
    else
        IT.Log(msg)
    end
end

---------------------------------------------------------------------------
-- Instance Lifecycle & Instance-Gated Event Registration
---------------------------------------------------------------------------

local evFrame = CreateFrame("Frame")

local function SetInstanceEventsActive(enable)
    if enable == state.instanceEventsActive then
        return
    end
    state.instanceEventsActive = enable
    for i = 1, #IN_INSTANCE_EVENTS do
        if enable then
            pcall(evFrame.RegisterEvent, evFrame, IN_INSTANCE_EVENTS[i])
        else
            pcall(evFrame.UnregisterEvent, evFrame, IN_INSTANCE_EVENTS[i])
        end
    end
end

function IT.SuspendEvents()
    SetInstanceEventsActive(false)
end

local function OnEnterInstance(visit)
    local db = IT.EnsureDB()
    local name, instType, instID = visit.name, visit.kind, visit.map

    local isPvp = (instType == "pvp" or instType == "arena")
    local now = IT.Now()
    local guid = IT.PlayerGUID()
    if not guid then return end
    local prev
    for i = 1, #db.instances do
        local candidate = db.instances[i]
        if candidate.charGUID == guid and candidate.lockout == visit.lockout then
            prev = candidate
            break
        end
    end
    if prev then
        prev.leftTime = nil
        prev.visitKey = visit.key
        prev.group = SnapshotGroupRoster()
        state.activeRun = prev
    else
        local lvl = SafeNum(SafeCall(_G.UnitLevel, "player"), 1) or 1
        local run = {
            instanceName = name,
            visitKey = visit.key,
            lockout = visit.lockout,
            instanceID = instID,
            instanceType = instType,
            isPvp = isPvp,
            charGUID = guid,
            charName = IT.PlayerDisplayName(),
            charClass = SafeStr(select(2, SafeCall(_G.UnitClass, "player")), "WARRIOR"),
            enteredTime = now,
            leftTime = nil,
            levelEntered = lvl,
            levelLeft = lvl,
            mobCount = 0,
            xpGained = 0,
            rawMoney = 0,
            rep = {},
            bosses = {},
            realsGained = 0,
            group = SnapshotGroupRoster(),
        }
        insert(db.instances, 1, run)
        TrimHistory(db)
        state.activeRun = run
    end

    state.inInstance = true
    SetInstanceEventsActive(true)
    if IT.UI and IT.UI.Refresh then
        IT.UI.Refresh()
    end
end

local function OnLeaveInstance()
    if state.activeRun then
        local run = state.activeRun
        run.leftTime = IT.Now()
        run.levelLeft = SafeNum(SafeCall(_G.UnitLevel, "player"), run.levelLeft or 1) or 1
        PrintRunSummary(run)
        state.activeRun = nil
    end
    state.inInstance = false
    SetInstanceEventsActive(false)
    QueueAltSnapshot()
    if IT.UI and IT.UI.Refresh then
        IT.UI.Refresh()
    end
end

function IT.ApplyVisit(visit)
    if not state.enabled then return end
    if visit and (visit.kind == "pvp" or visit.kind == "arena") and not IT.GetSettings().trackPvP then
        visit = nil
    end
    if state.activeRun and (not visit or state.activeRun.visitKey ~= visit.key) then
        OnLeaveInstance()
    end
    if visit and not state.activeRun then
        OnEnterInstance(visit)
    else
        SetInstanceEventsActive(visit ~= nil)
    end
end

---------------------------------------------------------------------------
-- In-Instance Stat Parsers (XP, Money, Rep, Bosses, Daily Reals)
---------------------------------------------------------------------------

function IT.AnnounceReset(clean, inst)
    if not state.enabled or not IT.GetSettings().announceReset then return end
    if inst then
        SendGroupMessage(format("[XiusTracker] %s has been reset.", inst))
        return
    end
    local failPats = {
        _G.INSTANCE_RESET_FAILED,
        _G.INSTANCE_RESET_FAILED_ZONING,
        _G.INSTANCE_RESET_FAILED_OFFLINE,
    }
    for i = 1, #failPats do
        local p = failPats[i]
        if p then
            local pat = gsub(p, "%%s", "(.+)")
            if match(clean, pat) then
                SendGroupMessage("[XiusTracker] " .. clean)
                return
            end
        end
    end
end

local function RecordDailyRealBoss(bossName)
    local guid = IT.PlayerGUID()
    if not guid then
        return
    end
    local db = IT.EnsureDB()
    local alt = db.alts[guid]
    if not alt then
        IT.UpdateAltSnapshot()
        alt = db.alts[guid]
    end
    if not alt then
        return
    end
    local now = IT.Now()
    if type(alt.realsDailyBosses) ~= "table" or (SafeNum(alt.realsResetAt, 0) or 0) <= now then
        alt.realsDailyBosses = {}
        alt.realsResetAt = GetNextDailyReset()
    end
    local label = SafeStr(bossName, nil) or (state.activeRun and state.activeRun.instanceName) or "Boss"
    alt.realsDailyBosses[label] = now
    if state.activeRun then
        state.activeRun.realsGained = (state.activeRun.realsGained or 0) + 1
    end
    QueueAltSnapshot()
end

---------------------------------------------------------------------------
-- Trade Logging
---------------------------------------------------------------------------

local function ResetTradeTemp()
    state.tradeWho = nil
    state.tradeClass = nil
    state.tradePlayerMoney = 0
    state.tradeTargetMoney = 0
end

local function CommitTrade()
    if not state.enabled or not IT.GetSettings().enabled or not state.tradeWho then return end
    local pM = SafeNum(state.tradePlayerMoney, 0) or 0
    local tM = SafeNum(state.tradeTargetMoney, 0) or 0
    if pM <= 0 and tM <= 0 then
        ResetTradeTemp()
        return
    end
    local db = IT.EnsureDB()
    local where = SafeStr(SafeCall(_G.GetZoneText), "") or ""
    if state.inInstance and state.activeRun and state.activeRun.instanceName then
        where = state.activeRun.instanceName
    end
    insert(db.trades, 1, {
        time = IT.Now(),
        playerMoney = pM,
        targetMoney = tM,
        who = state.tradeWho or "Unknown",
        whoClass = state.tradeClass or "WARRIOR",
        where = where,
        charGUID = IT.PlayerGUID(),
        charName = IT.PlayerDisplayName(),
    })
    TrimHistory(db)
    ResetTradeTemp()
    if IT.UI and IT.UI.Refresh then
        IT.UI.Refresh()
    end
end

---------------------------------------------------------------------------
-- Event Driver
---------------------------------------------------------------------------

local ALWAYS_EVENTS = {
    "TRADE_SHOW",
    "TRADE_ACCEPT_UPDATE",
    "UI_INFO_MESSAGE",
    "PLAYER_LOGOUT",
    "PLAYER_LEVEL_UP",
}

function IT.SetEnabled(enabled)
    local settings = IT.GetSettings()
    settings.enabled = enabled and true or false
    state.enabled = settings.enabled
    FBT.Fn.SyncInstanceListeners()
    if not state.enabled then
        evFrame:UnregisterAllEvents()
        state.instanceEventsActive = false
        if state.snapshotPending then state.snapshotPending:Cancel() end
        state.snapshotPending = nil
        if state.activeRun then state.activeRun.leftTime = IT.Now() end
        state.activeRun = nil
        state.inInstance = false
        state.lastBossName, state.lastBossAt = nil, 0
        ResetTradeTemp()
    else
        for i = 1, #ALWAYS_EVENTS do
            pcall(evFrame.RegisterEvent, evFrame, ALWAYS_EVENTS[i])
        end
        FBT.Fn.SyncInstanceRunTimer()
        QueueAltSnapshot()
    end
    if IT.UI then IT.UI.SyncTicker() end
end

evFrame:RegisterEvent("PLAYER_LOGIN")
evFrame:SetScript("OnEvent", function(_, event, arg1, arg2, arg3, arg4, arg5)
    if event == "PLAYER_LOGIN" then
        evFrame:UnregisterEvent(event)
        IT.SetEnabled(IT.GetSettings().enabled)
        return
    end
    if not state.enabled then return end
    if event == "PLAYER_LOGOUT" then
        IT.UpdateAltSnapshot()
    elseif event == "PLAYER_LEVEL_UP" then
        QueueAltSnapshot()
    elseif event == "TRADE_SHOW" then
        ResetTradeTemp()
        local w1, w2 = SafeCall(_G.UnitName, "npc")
        w1 = SafeStr(w1, nil)
        w2 = SafeStr(w2, nil)
        state.tradeWho = w1 and ((w2 and w2 ~= "") and (w1 .. " " .. w2) or w1) or "Unknown"
        local _, cls = SafeCall(_G.UnitClass, "npc")
        state.tradeClass = SafeStr(cls, "WARRIOR")
    elseif event == "TRADE_ACCEPT_UPDATE" then
        state.tradePlayerMoney = SafeNum(SafeCall(_G.GetPlayerTradeMoney), 0) or 0
        state.tradeTargetMoney = SafeNum(SafeCall(_G.GetTargetTradeMoney), 0) or 0
    elseif event == "UI_INFO_MESSAGE" then
        local msg = SafeStr(arg2, nil) or SafeStr(arg1, nil)
        if msg and _G.ERR_TRADE_COMPLETE and msg == _G.ERR_TRADE_COMPLETE then
            CommitTrade()
        end
    elseif event == "CHAT_MSG_COMBAT_XP_GAIN" then
        local run = state.activeRun
        local txt = SafeStr(arg1, nil)
        if run and txt and not run.isPvp then
            local xp = tonumber(match(txt, "%d+"))
            if xp and xp > 0 then
                run.xpGained = (run.xpGained or 0) + xp
                run.mobCount = (run.mobCount or 0) + 1
            end
        end
    elseif event == "CHAT_MSG_MONEY" then
        local run = state.activeRun
        local txt = SafeStr(arg1, nil)
        if run and txt and not run.isPvp then
            local g = _G.GOLD_AMOUNT and tonumber(match(txt, gsub(_G.GOLD_AMOUNT, "%%d", "(%%d+)"))) or 0
            local s = _G.SILVER_AMOUNT and tonumber(match(txt, gsub(_G.SILVER_AMOUNT, "%%d", "(%%d+)"))) or 0
            local c = _G.COPPER_AMOUNT and tonumber(match(txt, gsub(_G.COPPER_AMOUNT, "%%d", "(%%d+)"))) or 0
            local total = (g * 10000) + (s * 100) + c
            if total > 0 then
                run.rawMoney = (run.rawMoney or 0) + total
            end
        end
    elseif event == "CHAT_MSG_COMBAT_FACTION_CHANGE" then
        local run = state.activeRun
        local txt = SafeStr(arg1, nil)
        if run and txt and _G.FACTION_STANDING_INCREASED then
            local pat = gsub(gsub(_G.FACTION_STANDING_INCREASED, "%%s", "(.+)"), "%%d", "(%%d+)")
            local fac, amt = match(txt, pat)
            amt = tonumber(amt)
            if fac and amt and amt > 0 then
                run.rep = run.rep or {}
                run.rep[fac] = (run.rep[fac] or 0) + amt
            end
        end
    elseif event == "ENCOUNTER_END" then
        local encName = SafeStr(arg2, nil)
        local success = SafeNum(arg5, 0)
        if encName and success == 1 then
            state.lastBossName = encName
            state.lastBossAt = IT.Now()
            if state.activeRun then
                state.activeRun.bosses = state.activeRun.bosses or {}
                state.activeRun.bosses[#state.activeRun.bosses + 1] = encName
            end
        end
    elseif event == "BOSS_KILL" then
        local bossName = SafeStr(arg2, nil)
        if bossName then
            state.lastBossName = bossName
            state.lastBossAt = IT.Now()
        end
    elseif event == "CHAT_MSG_CURRENCY" or event == "CHAT_MSG_LOOT" then
        local txt = SafeStr(arg1, nil)
        if txt and (find(txt, "Tarnished Undermine Real", 1, true)
            or find(txt, "currency:3469", 1, true)
            or find(txt, "item:226404", 1, true)) then
            local boss = (state.lastBossName and (IT.Now() - state.lastBossAt) <= 120) and state.lastBossName or nil
            RecordDailyRealBoss(boss)
        end
    elseif event == "UPDATE_INSTANCE_INFO" then
        QueueAltSnapshot()
    end
end)

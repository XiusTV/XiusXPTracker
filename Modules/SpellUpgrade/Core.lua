--[[
    Xius Spell Ranks
    Upgrades approved placements, chat/whisper warnings, and event wiring.
    Scanner.lua owns the spellbook database and action-bar scan.
]]

local addonName, FBT = ...
FBT.SpellUpgrade = FBT.SpellUpgrade or {}
local NS = FBT.SpellUpgrade

if NS.disabled then
    return
end

local pairs = pairs
local type = type
local tostring = tostring
local tonumber = tonumber
local pcall = pcall
local select = select
local next = next
local unpack = unpack
local sort = table.sort
local find = string.find
local format = string.format
local len = string.len
local lower = string.lower
local match = string.match
local wipe = wipe or function(t)
    for k in pairs(t) do
        t[k] = nil
    end
    return t
end

local GetActionInfo = GetActionInfo
local GetTime = GetTime
local UnitExists = UnitExists
local UnitIsUnit = UnitIsUnit
local UnitIsPlayer = UnitIsPlayer
local UnitGUID = UnitGUID
local UnitClass = UnitClass
local UnitLevel = UnitLevel
local UnitName = UnitName
local GetUnitName = GetUnitName
local IsInRaid = IsInRaid
local GetNumGroupMembers = GetNumGroupMembers
local GetNumSubgroupMembers = GetNumSubgroupMembers

local IsSecret = NS.IsSecret
local PlainNumber = NS.PlainNumber
local PlainString = NS.PlainString

local U = NS.Up or {}
NS.Up = U

U.protectedList = U.protectedList or {}
U.protectedPool = U.protectedPool or {}
U.higherResult = U.higherResult or {}
U.selectedRowsBuf = U.selectedRowsBuf or {}
U.castUnitList = U.castUnitList or {}
U.pendingUpgradeList = U.pendingUpgradeList or {}
U.pendingUpgradePool = U.pendingUpgradePool or {}
U.nextUpgradeList = U.nextUpgradeList or {}
U.nextUpgradePool = U.nextUpgradePool or {}
U.attemptedBuf = U.attemptedBuf or {}
U.attemptPool = U.attemptPool or {}
U.protectSeen = U.protectSeen or {}
U.RAID_UNITS = U.RAID_UNITS or {}
U.PARTY_UNITS = U.PARTY_UNITS or { "party1", "party2", "party3", "party4" }
U.cast = U.cast or { unit = nil, spellID = nil, at = 0 }
U.barEventsActive = false
U.rosterEventActive = false
U.specWatch = false
U.spellWatch = false
U.promptedMaxBySpell = U.promptedMaxBySpell or {}
U.autoPromptPending = false
U.forceTrainerPrompt = false
U.initialSeedDone = false

do
    local raid = U.RAID_UNITS
    if not raid[1] then
        for i = 1, 40 do
            raid[i] = "raid" .. i
        end
    end
end

NS.selfSeen = NS.selfSeen or {}
NS.pendingWhispers = NS.pendingWhispers or {}
NS.pendingUpgrade = nil

local function EnsureServices()
    local core = _G.XiusCore
    if not core or not core.UseService then
        return
    end
    if NS.secrets == nil then
        NS.secrets = core:UseService("SecretValue") or false
    end
    if NS.combat == nil then
        NS.combat = core:UseService("CombatGate") or false
    end
    if NS.spellCache == nil then
        NS.spellCache = core:UseService("SpellCache") or false
        if NS.spellCache and core.RegisterCallback and not U.spellWatch then
            U.spellWatch = true
            core:RegisterCallback("XIUS_SPELLS_UPDATED", NS, function()
                if NS.db and NS.db.enabled == false then
                    return
                end
                NS.highestDirty = true
                NS.barsDirty = true
                if U.initialSeedDone then
                    U.autoPromptPending = true
                end
                NS.QueueScan(0.25)
            end)
        end
    end
    if NS.spec == nil then
        NS.spec = core:UseService("SpecTracker") or false
        if NS.spec and core.RegisterCallback and not U.specWatch then
            U.specWatch = true
            core:RegisterCallback("XIUS_SPEC_UPDATED", NS, function()
                NS.highestDirty = true
                NS.barsDirty = true
                NS.QueueScan(0.1)
            end)
        end
    end
end

local function InFight()
    EnsureServices()
    local gate = NS.combat
    if gate and gate.InCombat then
        return gate:InCombat()
    end
    if InCombatLockdown then
        local ok, locked = pcall(InCombatLockdown)
        if not ok or IsSecret(locked) then
            return true
        end
        return locked and true or false
    end
    return false
end

local function DeferCombat(key, fn)
    EnsureServices()
    local gate = NS.combat
    if gate and gate.Defer then
        return gate:Defer(key, fn)
    end
    if not InFight() then
        pcall(fn)
        return true
    end
    return false
end

local function Stored(bucket, spellID)
    if type(bucket) ~= "table" or not spellID then
        return nil
    end
    return bucket[spellID] or bucket[tostring(spellID)]
end

function NS.IsProtected(spellID)
    local db = NS.db
    return db and Stored(db.protected, spellID) ~= nil
end

function NS.ProtectedCount()
    local db = NS.db
    if not db or type(db.protected) ~= "table" then
        return 0
    end
    local count = 0
    for _ in pairs(db.protected) do
        count = count + 1
    end
    return count
end

function NS.IsAllyIgnored(spellID)
    local db = NS.db
    return db and Stored(db.ignoredAlly, spellID) == true
end

function NS.SetAllyIgnored(spellID, ignored)
    spellID = tonumber(spellID)
    if not spellID or not NS.db then
        return false
    end
    if ignored then
        NS.db.ignoredAlly[spellID] = true
    else
        NS.db.ignoredAlly[spellID] = nil
        NS.db.ignoredAlly[tostring(spellID)] = nil
    end
    return true
end

function NS.IsPageVisible()
    local Lib = _G.XiusCoreSettingsLib or _G.XiusUISettingsLib
    return Lib and Lib.frame and Lib.frame:IsShown()
        and (Lib.page == "XPRep" and Lib.modules and Lib.modules.XPRep and Lib.modules.XPRep.activeSubTab == "spellupgrade")
        and true or false
end

local function CursorHasSpell()
    if not GetCursorInfo then
        return true
    end
    local ok, cursorType = pcall(GetCursorInfo)
    return ok and PlainString(cursorType) == "spell"
end

local function SlotSpellID(slot)
    local ok, rawType, rawID = pcall(GetActionInfo, slot)
    local actionType = ok and PlainString(rawType) or nil
    local actionID = ok and PlainNumber(rawID) or nil
    if actionType == "spell" and actionID then
        return actionID
    end
    if C_ActionBar and C_ActionBar.GetSpell then
        local okSpell, spellID = pcall(C_ActionBar.GetSpell, slot)
        spellID = okSpell and PlainNumber(spellID) or nil
        if spellID then
            return spellID
        end
    end
    return nil
end

local function SlotIsDesired(slot, row, baseID)
    local actionID = SlotSpellID(slot)
    if not actionID then
        return false
    end
    return actionID == row.maxID
        or (baseID and actionID == baseID)
        or (row.maxActionID and actionID == row.maxActionID)
end

local function PickupRank(spellID, hintIndex)
    spellID = PlainNumber(spellID)
    if not spellID then
        return false, "that rank is not in your spellbook", nil
    end
    if ClearCursor then
        pcall(ClearCursor)
    end
    local index, baseID = NS.FindBookIndex(spellID)
    index = index or hintIndex
    baseID = baseID or spellID
    local bank = (NS.Scan and NS.Scan.PLAYER_BANK) or 0
    local tried = false
    -- Prefer exact spell-ID pickup so we never grab the wrong book rank.
    if C_Spell and C_Spell.PickupSpell then
        tried = true
        pcall(C_Spell.PickupSpell, spellID)
    end
    if not CursorHasSpell() and PickupSpell then
        tried = true
        pcall(PickupSpell, spellID)
    end
    if not CursorHasSpell() and index and C_SpellBook and C_SpellBook.PickupSpellBookItem then
        tried = true
        pcall(C_SpellBook.PickupSpellBookItem, index, bank)
    end
    if not tried then
        return false, "this client cannot pick spells up from the spellbook", nil
    end
    if not CursorHasSpell() then
        if ClearCursor then
            pcall(ClearCursor)
        end
        if not index then
            return false, "that rank is not in your spellbook", nil
        end
        return false, "the spell did not land on the cursor", nil
    end
    return true, nil, baseID
end

local function CursorSummary()
    if not GetCursorInfo then
        return "no GetCursorInfo"
    end
    local cType, cId = GetCursorInfo()
    local t = PlainString(cType) or "nil"
    local id = PlainNumber(cId) or PlainString(cId) or "nil"
    return t .. ":" .. tostring(id)
end

local function PlaceOnSlot(slot)
    -- Call ONLY ONE placement API: calling both PutActionInSlot and PlaceAction
    -- swaps the new rank in and immediately swaps the old rank right back.
    if PlaceAction then
        pcall(PlaceAction, slot)
    elseif C_ActionBar and C_ActionBar.PutActionInSlot then
        pcall(C_ActionBar.PutActionInSlot, slot)
    end
    if ClearCursor then
        pcall(ClearCursor)
    end
end

local function UpgradeOneSlot(row)
    local slot = row.slot
    local current = SlotSpellID(slot)
    if current and (current == row.maxID or current == row.maxActionID) then
        return "done", nil, row.maxID, "already"
    end
    if current and current ~= row.currentID then
        row.currentID = current
    end
    local picked, why, baseID = PickupRank(row.maxID, row.maxIndex)
    local cursorAfter = CursorSummary()
    if not picked then
        if why and find(why, "spellbook", 1, true) then
            return "missing", why, baseID, cursorAfter
        end
        return "failed", why, baseID, cursorAfter
    end
    PlaceOnSlot(slot)
    if SlotIsDesired(slot, row, baseID) then
        return "done", nil, baseID, cursorAfter
    end
    return "pending", why, baseID, cursorAfter
end

local function ReleaseSnapList(list, pool)
    for i = 1, #list do
        pool[#pool + 1] = list[i]
        list[i] = nil
    end
end

local function ClearPendingUpgradeSnapshots()
    ReleaseSnapList(U.pendingUpgradeList, U.pendingUpgradePool)
    NS.pendingUpgrade = nil
end

local function CopyRowsToSnapList(list, dest, pool)
    ReleaseSnapList(dest, pool)
    if not list then
        return dest
    end
    for i = 1, #list do
        local row = list[i]
        if row and row.maxID and row.slot then
            local snap = pool[#pool]
            if snap then
                pool[#pool] = nil
            else
                snap = {}
            end
            snap.slot = row.slot
            snap.currentID = row.currentID
            snap.maxID = row.maxID
            snap.maxIndex = row.maxIndex
            snap.maxActionID = row.maxActionID
            snap.name = row.name
            dest[#dest + 1] = snap
        end
    end
    return dest
end

local function SnapshotUpgradeList(list)
    if list == U.pendingUpgradeList then
        NS.pendingUpgrade = U.pendingUpgradeList
        return U.pendingUpgradeList
    end
    CopyRowsToSnapList(list, U.pendingUpgradeList, U.pendingUpgradePool)
    NS.pendingUpgrade = U.pendingUpgradeList
    return U.pendingUpgradeList
end

-- While a run is in progress, stash extra clicks here so we never wipe the active work list.
local function QueueNextUpgrade(list)
    if not list or #list == 0 then
        return
    end
    if list == U.pendingUpgradeList or list == U.nextUpgradeList then
        return
    end
    local dest = U.nextUpgradeList
    local pool = U.nextUpgradePool
    for i = 1, #list do
        local row = list[i]
        if row and row.maxID and row.slot then
            local exists = false
            for j = 1, #dest do
                if dest[j].slot == row.slot then
                    exists = true
                    break
                end
            end
            if not exists then
                local snap = pool[#pool]
                if snap then
                    pool[#pool] = nil
                else
                    snap = {}
                end
                snap.slot = row.slot
                snap.currentID = row.currentID
                snap.maxID = row.maxID
                snap.maxIndex = row.maxIndex
                snap.maxActionID = row.maxActionID
                snap.name = row.name
                dest[#dest + 1] = snap
            end
        end
    end
end

function NS.UpgradeRows(list)
    if not NS.db or NS.db.enabled == false then
        NS.Print("Spell Ranks is off. Turn it on in Xius Core settings.")
        return
    end
    if not list or #list == 0 then
        NS.Print("No placements are selected.")
        return
    end
    if U.upgrading then
        QueueNextUpgrade(list)
        return
    end
    if InFight() then
        SnapshotUpgradeList(list)
        NS.pendingScan = true
        NS.Print("Upgrade queued. It will run automatically when combat ends.")
        DeferCombat("xsu-upgrade", function()
            local queued = NS.pendingUpgrade
            if queued and #queued > 0 then
                NS.UpgradeRows(queued)
            end
        end)
        DeferCombat("xsu-pending-scan", function()
            if NS.pendingScan then
                NS.pendingScan = false
                NS.QueueScan(0.1, true)
            end
        end)
        return
    end

    -- Always copy targets first so ScanBars row recycling cannot corrupt this run.
    local work = SnapshotUpgradeList(list)
    if not work or #work == 0 then
        ClearPendingUpgradeSnapshots()
        NS.Print("No placements are selected.")
        return
    end

    U.upgrading = true
    NS.pendingUpgrade = nil
    local upgraded, missing, failed, unchanged = 0, 0, 0, 0
    local missingWhy, failedWhy
    local pendingVerify = {}

    local function finish()
        for j = 1, #pendingVerify do
            local p = pendingVerify[j]
            if SlotIsDesired(p.slot, p.row, p.baseID) then
                upgraded = upgraded + 1
            else
                unchanged = unchanged + 1
                local actual = SlotSpellID(p.slot)
                NS.Print(
                    "Unconfirmed: " .. tostring(p.row.name or "Spell")
                    .. " (slot " .. tostring(p.slot)
                    .. ", want " .. tostring(p.row.maxID)
                    .. ", cursor " .. tostring(p.cursor)
                    .. ", got " .. tostring(actual or "empty") .. ")"
                )
            end
        end
        if ClearCursor then
            pcall(ClearCursor)
        end
        ClearPendingUpgradeSnapshots()
        local followUp = U.nextUpgradeList
        local followUpCopy = nil
        if #followUp > 0 then
            followUpCopy = {}
            for i = 1, #followUp do
                followUpCopy[i] = followUp[i]
                followUp[i] = nil
            end
        end
        U.upgrading = false
        if upgraded > 0 then
            NS.Print("Updated " .. upgraded .. (upgraded == 1 and " placement." or " placements."))
        end
        if missing > 0 then
            NS.Print(missing .. " placement(s) skipped: " .. (missingWhy or "rank missing from the spellbook") .. ".")
        end
        if failed > 0 then
            NS.Print("Could not pick up " .. failed .. " rank(s). " .. (failedWhy or ""))
        end
        if unchanged > 0 then
            NS.Print(unchanged .. " placement(s) were not confirmed. Drag the rank from your spellbook if the client blocked it.")
        end
        NS.highestDirty = true
        NS.barsDirty = true
        NS.pendingScan = false
        if InFight() then
            NS.pendingScan = true
            DeferCombat("xsu-pending-scan", function()
                if NS.pendingScan then
                    NS.pendingScan = false
                    NS.QueueScan(0.05, true)
                end
            end)
        else
            NS.ScanBars(false)
        end
        if followUpCopy and #followUpCopy > 0 and not InFight() then
            if C_Timer and C_Timer.After then
                C_Timer.After(0.05, function()
                    NS.UpgradeRows(followUpCopy)
                end)
            else
                NS.UpgradeRows(followUpCopy)
            end
        end
    end

    local idx = 1
    local function stepNext()
        if InFight() then
            NS.Print("Upgrade paused: entered combat.")
            finish()
            return
        end
        while idx <= #work do
            local row = work[idx]
            idx = idx + 1
            if row and row.maxID and row.slot then
                local status, why, baseID, cursorAfter = UpgradeOneSlot(row)
                if status == "done" then
                    upgraded = upgraded + 1
                elseif status == "missing" then
                    missing = missing + 1
                    missingWhy = missingWhy or why
                elseif status == "failed" then
                    failed = failed + 1
                    failedWhy = failedWhy or why
                    NS.Print(
                        "Pickup failed: " .. tostring(row.name or "Spell")
                        .. " (slot " .. tostring(row.slot)
                        .. ", spell " .. tostring(row.maxID)
                        .. ", cursor " .. tostring(cursorAfter) .. ")"
                    )
                else
                    pendingVerify[#pendingVerify + 1] = {
                        row = row,
                        slot = row.slot,
                        baseID = baseID,
                        cursor = cursorAfter,
                    }
                end
                if idx <= #work and C_Timer and C_Timer.After then
                    C_Timer.After(0.06, stepNext)
                    return
                end
            end
        end
        -- Short settle so ACTIONBAR_SLOT_CHANGED lands before delayed confirmation & rescan.
        if C_Timer and C_Timer.After then
            C_Timer.After(0.15, finish)
        else
            finish()
        end
    end

    stepNext()
end

function NS.SelectedRows()
    local buf = U.selectedRowsBuf
    for i = 1, #buf do
        buf[i] = nil
    end
    local rows = NS.rows or {}
    for i = 1, #rows do
        local row = rows[i]
        if NS.picked[row.slot] then
            buf[#buf + 1] = row
        end
    end
    return buf
end

function NS.UpgradeSelected()
    NS.UpgradeRows(NS.SelectedRows())
end

function NS.ProtectRow(row)
    if not row or not row.currentID or not NS.db then
        return
    end
    NS.db.protected[row.currentID] = {
        name = row.name,
        rank = row.currentRank,
    }
    NS.picked[row.slot] = nil
    local label = row.name or "Spell"
    if row.currentRank and row.currentRank ~= "" then
        label = label .. " (" .. row.currentRank .. ")"
    end
    NS.Print(label .. " will be kept. It will not be upgraded or mentioned in your chat.")
    NS.ScanBars(true)
end

function NS.ProtectSelected()
    wipe(U.protectSeen)
    local count = 0
    local rows = NS.SelectedRows()
    for i = 1, #rows do
        local row = rows[i]
        if row.currentID and not U.protectSeen[row.currentID] then
            U.protectSeen[row.currentID] = true
            NS.db.protected[row.currentID] = {
                name = row.name,
                rank = row.currentRank,
            }
            count = count + 1
        end
    end
    if count > 0 then
        NS.Print("Keeping " .. count .. (count == 1 and " rank." or " ranks."))
        NS.ScanBars(false)
    else
        NS.Print("No placements are selected.")
    end
end

function NS.ReleaseRank(spellID)
    spellID = tonumber(spellID) or spellID
    if not NS.db or not NS.db.protected then
        return
    end
    NS.db.protected[spellID] = nil
    NS.db.protected[tostring(spellID)] = nil
    NS.ScanBars(true)
end

function NS.ClearProtected()
    if NS.db then
        wipe(NS.db.protected)
    end
    NS.Print("Kept ranks cleared.")
    NS.ScanBars(false)
end

function NS.ToggleSlot(slot, selected)
    if selected then
        NS.picked[slot] = true
    else
        NS.picked[slot] = nil
    end
    if NS.RefreshFooter then
        NS.RefreshFooter()
    end
end

function NS.SelectAll(value)
    wipe(NS.picked)
    if value then
        local rows = NS.rows or {}
        for i = 1, #rows do
            NS.picked[rows[i].slot] = true
        end
    end
    if NS.SyncChecks then
        NS.SyncChecks()
    elseif NS.RefreshWindow then
        NS.RefreshWindow()
    end
end

local function SortProtected(a, b)
    if a.name == b.name then
        return (tonumber(a.spellID) or 0) < (tonumber(b.spellID) or 0)
    end
    return a.name < b.name
end

function NS.ProtectedList()
    local list = U.protectedList
    local pool = U.protectedPool
    for i = 1, #list do
        pool[#pool + 1] = list[i]
        list[i] = nil
    end
    local db = NS.db
    if not db or type(db.protected) ~= "table" then
        return list
    end
    for key, data in pairs(db.protected) do
        local spellID = tonumber(key) or key
        local name, _, rank = NS.SpellInfo(spellID)
        local entry = pool[#pool]
        if entry then
            pool[#pool] = nil
        else
            entry = {}
        end
        local isTable = type(data) == "table"
        entry.spellID = spellID
        entry.name = (isTable and data.name) or name or ("Spell " .. tostring(spellID))
        entry.icon = NS.IconFor(spellID)
        entry.rank = (isTable and data.rank) or rank or ""
        list[#list + 1] = entry
    end
    sort(list, SortProtected)
    return list
end

local function RankLabel(spellID, fallbackText)
    local _, _, rank = NS.SpellInfo(spellID)
    if rank and rank ~= "" then
        return rank
    end
    return fallbackText or "current rank"
end

function NS.HigherForUnit(unit, spellID, entry)
    if not entry then
        if not NS.rankIndex then
            NS.BuildRankIndex()
        end
        entry = NS.rankIndex and NS.rankIndex[spellID]
        if not entry then
            return nil
        end
    end
    local okClass, _, rawClass = pcall(UnitClass, unit)
    local classToken = okClass and PlainString(rawClass) or nil
    if classToken ~= entry.classToken then
        return nil
    end
    local okLevel, rawLevel = pcall(UnitLevel, unit)
    local unitLevel = okLevel and PlainNumber(rawLevel) or nil
    if not unitLevel or unitLevel <= 0 then
        return nil
    end
    local currentName = NS.SpellInfo(spellID)
    if not currentName then
        return nil
    end
    local bestID, bestPos
    local ids = entry.ids
    for i = entry.position + 1, #ids do
        local candidate = ids[i]
        local needed = NS.LearnedLevel(candidate)
        if needed and needed <= unitLevel then
            local candidateName = NS.SpellInfo(candidate)
            if candidateName and candidateName == currentName then
                bestID = candidate
                bestPos = i
            end
        end
    end
    if not bestID then
        return nil
    end
    local higherResult = U.higherResult
    higherResult.currentID = spellID
    higherResult.currentRank = RankLabel(spellID, entry.fallbackRank)
    higherResult.higherID = bestID
    higherResult.higherRank = RankLabel(bestID, "Rank " .. bestPos)
    higherResult.unitLevel = unitLevel
    higherResult.chainKey = entry.chainKey
    higherResult.name = currentName
    return higherResult
end

local function SendWhisper(target, message, chainKey, guid, now)
    local sendFn = (C_ChatInfo and C_ChatInfo.SendChatMessage) or SendChatMessage
    if type(sendFn) ~= "function" then
        return false
    end
    local ok = pcall(sendFn, message, "WHISPER", nil, target)
    if ok and NS.db then
        NS.db.allyChainAt[chainKey] = now
        NS.db.allyPlayerAt[guid] = now
    end
    return ok
end

local function FlushPendingWhispers()
    local queue = NS.pendingWhispers
    if not queue or #queue == 0 then
        return
    end
    if InFight() then
        DeferCombat("xsu-whispers", FlushPendingWhispers)
        return
    end
    local now = NS.Now()
    local db = NS.db
    for i = 1, #queue do
        local item = queue[i]
        queue[i] = nil
        if db and db.enabled ~= false and db.whisperGroup then
            if now - (db.allyChainAt[item.chainKey] or 0) >= 1200
                and now - (db.allyPlayerAt[item.guid] or 0) >= 60 then
                SendWhisper(item.target, item.message, item.chainKey, item.guid, now)
            end
        end
    end
end

function NS.WarnSelf(spellID)
    spellID = PlainNumber(spellID)
    if not spellID then
        return
    end
    local db = NS.db
    if not db or db.enabled == false or not db.warnSelf then
        return
    end
    if NS.IsProtected(spellID) then
        return
    end
    if NS.highestDirty or not NS.highest or next(NS.highest) == nil then
        NS.BuildHighest()
    end
    local name, _, rank, currentNum = NS.SpellInfo(spellID)
    if not name or NS.IsProfession(name) then
        return
    end
    local best = NS.highest and NS.highest[name]
    if not best or best.spellID == spellID or best.actionID == spellID then
        return
    end
    local bestNum = best.rankNum or (NS.Scan and NS.Scan.RankNumber and NS.Scan.RankNumber(best.rank))
    if currentNum and bestNum and currentNum >= bestNum then
        return
    end
    local now = NS.Now()
    local previous = NS.selfSeen[name] or 0
    if now - previous < 45 then
        return
    end
    NS.selfSeen[name] = now
    local shownRank = (rank and rank ~= "") and rank or "an older rank"
    local betterRank = (best.rank and best.rank ~= "") and (" (" .. best.rank .. ")") or ""
    NS.Print(format(
        "You cast %s (%s). %s%s is already in your spellbook.",
        NS.SpellLink(spellID),
        shownRank,
        NS.SpellLink(best.spellID),
        betterRank
    ))
end

function NS.WarnAlly(unit, spellID)
    unit = PlainString(unit)
    spellID = PlainNumber(spellID)
    local db = NS.db
    if not db or db.enabled == false or not db.whisperGroup or not unit or not spellID then
        return
    end
    if NS.IsAllyIgnored(spellID) then
        return
    end
    if not NS.rankIndex then
        NS.BuildRankIndex()
    end
    local entry = NS.rankIndex and NS.rankIndex[spellID]
    if not entry then
        return
    end
    local okExists, exists = pcall(UnitExists, unit)
    if not okExists or IsSecret(exists) or not exists then
        return
    end
    local okSelf, isSelf = pcall(UnitIsUnit, unit, "player")
    if okSelf and (not canaccessvalue(isSelf) or isSelf) then
        return
    end
    if UnitIsPlayer then
        local okPlayer, isPlayer = pcall(UnitIsPlayer, unit)
        if not okPlayer or IsSecret(isPlayer) or not isPlayer then
            return
        end
    end
    local okGuid, rawGuid = pcall(UnitGUID, unit)
    local guid = okGuid and PlainString(rawGuid) or nil
    if not guid or guid == "" then
        return
    end
    local now = NS.Now()
    if now - (db.allyPlayerAt[guid] or 0) < 60 then
        return
    end
    local chainKey = guid .. "|" .. entry.chainKey
    if now - (db.allyChainAt[chainKey] or 0) < 1200 then
        return
    end
    local info = NS.HigherForUnit(unit, spellID, entry)
    if not info then
        return
    end
    local target
    if GetUnitName then
        local okName, rawName = pcall(GetUnitName, unit, true)
        target = okName and PlainString(rawName) or nil
    end
    if (not target or target == "") and UnitName then
        local okName, rawName = pcall(UnitName, unit)
        target = okName and PlainString(rawName) or nil
    end
    if not target or target == "" then
        return
    end
    local message = format(
        "Xius Spell Ranks: %s (%s) is behind a rank you can use at level %d. Look at %s in your spellbook or at a trainer.",
        NS.SpellLink(info.currentID),
        info.currentRank,
        info.unitLevel,
        NS.SpellLink(info.higherID)
    )
    if len(message) > 250 then
        message = format(
            "Xius Spell Ranks: %s is outdated for your level. A higher rank is available in your spellbook or at a trainer.",
            info.name
        )
    end
    if InFight() then
        local pending = NS.pendingWhispers
        local dup = false
        for i = 1, #pending do
            local row = pending[i]
            if row.chainKey == chainKey and row.guid == guid then
                row.message = message
                dup = true
                break
            end
        end
        if not dup and #pending < 32 then
            pending[#pending + 1] = {
                target = target,
                message = message,
                chainKey = chainKey,
                guid = guid,
            }
        end
        DeferCombat("xsu-whispers", FlushPendingWhispers)
        return
    end
    SendWhisper(target, message, chainKey, guid, now)
end

local function AcceptCast(unit, spellID)
    local cast = U.cast
    local now = (GetTime and GetTime()) or 0
    if unit == cast.unit and spellID == cast.spellID and (now - cast.at) < 0.4 then
        return false
    end
    cast.unit = unit
    cast.spellID = spellID
    cast.at = now
    return true
end

function NS.HandleUnitCast(unit, spellID)
    unit = PlainString(unit)
    spellID = PlainNumber(spellID) or (not IsSecret(spellID) and tonumber(spellID)) or nil
    if not unit or not spellID or spellID <= 0 then
        return
    end
    if not AcceptCast(unit, spellID) then
        return
    end
    if unit == "player" then
        NS.WarnSelf(spellID)
        return
    end
    if UnitIsUnit then
        local okSelf, isSelf = pcall(UnitIsUnit, unit, "player")
        if okSelf and canaccessvalue(isSelf) and isSelf then
            NS.WarnSelf(spellID)
            return
        end
    end
    NS.WarnAlly(unit, spellID)
end

-- Never register COMBAT_LOG_EVENT_UNFILTERED on modern / Forever clients.
local events = CreateFrame("Frame")
NS.events = events

local function WatchGroupCasts()
    events:UnregisterEvent("UNIT_SPELLCAST_SUCCEEDED")
    local db = NS.db
    if not db or db.enabled == false then
        return
    end
    local wantSelf = db.warnSelf and true or false
    local wantAlly = db.whisperGroup and true or false
    if not wantSelf and not wantAlly then
        return
    end
    if not events.RegisterUnitEvent then
        if wantSelf or wantAlly then
            events:RegisterEvent("UNIT_SPELLCAST_SUCCEEDED")
        end
        return
    end
    local units = { "player" }
    if wantAlly then
        for i = 1, 4 do
            units[#units + 1] = "party" .. i
        end
        for i = 1, 40 do
            units[#units + 1] = "raid" .. i
        end
    end
    local batch = 8
    local index = 1
    while index <= #units do
        local chunk = {}
        for n = index, math.min(index + batch - 1, #units) do
            chunk[#chunk + 1] = units[n]
        end
        local ok = pcall(events.RegisterUnitEvent, events, "UNIT_SPELLCAST_SUCCEEDED", unpack(chunk))
        if not ok then
            for n = 1, #chunk do
                pcall(events.RegisterUnitEvent, events, "UNIT_SPELLCAST_SUCCEEDED", chunk[n])
            end
        end
        index = index + batch
    end
end

local function SafeRegister(frame, event)
    pcall(frame.RegisterEvent, frame, event)
end

local function SafeUnregister(frame, event)
    pcall(frame.UnregisterEvent, frame, event)
end

function NS.OnScanComplete(rows)
    if not rows then
        return
    end
    if not U.initialSeedDone then
        U.initialSeedDone = true
        for i = 1, #rows do
            local r = rows[i]
            if r and r.name and r.maxID then
                U.promptedMaxBySpell[r.name] = r.maxID
            end
        end
        U.autoPromptPending = false
        U.forceTrainerPrompt = false
        return
    end
    if not (U.autoPromptPending or U.forceTrainerPrompt) then
        return
    end
    -- If the trainer frame is still open, wait until TRAINER_CLOSED so we don't interrupt buying multiple ranks.
    local trainer = _G.ClassTrainerFrame
    if not U.forceTrainerPrompt and trainer and trainer.IsShown and trainer:IsShown() then
        return
    end
    local forced = U.forceTrainerPrompt
    U.autoPromptPending = false
    U.forceTrainerPrompt = false

    local db = NS.db
    if not db or db.enabled == false or db.openAfterTrainer == false then
        return
    end
    if #rows == 0 or not NS.ShowWindow then
        return
    end

    local hasNewRank = false
    for i = 1, #rows do
        local r = rows[i]
        if r and r.name and r.maxID and U.promptedMaxBySpell[r.name] ~= r.maxID then
            hasNewRank = true
            break
        end
    end
    if not hasNewRank and not forced then
        return
    end
    for i = 1, #rows do
        local r = rows[i]
        if r and r.name and r.maxID then
            U.promptedMaxBySpell[r.name] = r.maxID
        end
    end
    if NS.IsPageVisible() then
        return
    end
    if InFight() then
        DeferCombat("xsu-auto-prompt", function()
            if NS.db and NS.db.enabled ~= false and NS.db.openAfterTrainer ~= false
                and NS.rows and #NS.rows > 0 and NS.ShowWindow and not NS.IsPageVisible() then
                NS.ShowWindow("upgrades")
            end
        end)
        return
    end
    NS.ShowWindow("upgrades")
end

function NS.SyncEvents()
    EnsureServices()
    local db = NS.db
    local enabled = not db or db.enabled ~= false
    if enabled ~= U.barEventsActive then
        U.barEventsActive = enabled
        local useCoreSpells = NS.spellCache and U.spellWatch and true or false
        if enabled then
            if not useCoreSpells then
                SafeRegister(events, "SPELLS_CHANGED")
            end
            SafeRegister(events, "LEARNED_SPELL_IN_TAB")
            -- PLAYER_LEVEL_UP forwarded from XiusXPRepTracker Core.lua
            SafeRegister(events, "TRAINER_CLOSED")
            SafeRegister(events, "ACTIONBAR_SLOT_CHANGED")
            SafeRegister(events, "ACTIONBAR_PAGE_CHANGED")
            SafeRegister(events, "UPDATE_BINDINGS")
            SafeRegister(events, "UPDATE_SHAPESHIFT_FORM")
            SafeRegister(events, "UPDATE_BONUS_ACTIONBAR")
        else
            SafeUnregister(events, "SPELLS_CHANGED")
            SafeUnregister(events, "LEARNED_SPELL_IN_TAB")
            -- PLAYER_LEVEL_UP owned by XiusXPRepTracker Core.lua
            SafeUnregister(events, "TRAINER_CLOSED")
            SafeUnregister(events, "ACTIONBAR_SLOT_CHANGED")
            SafeUnregister(events, "ACTIONBAR_PAGE_CHANGED")
            SafeUnregister(events, "UPDATE_BINDINGS")
            SafeUnregister(events, "UPDATE_SHAPESHIFT_FORM")
            SafeUnregister(events, "UPDATE_BONUS_ACTIONBAR")
            NS.ClearOverlays()
        end
    end
    local wantRoster = enabled and db and db.whisperGroup and true or false
    if wantRoster ~= U.rosterEventActive then
        U.rosterEventActive = wantRoster
        local core = _G.XiusCore
        if wantRoster and not U.rosterBusBound and type(core) == "table" and type(core.RegisterCallback) == "function" then
            U.rosterBusBound = true
            core:RegisterCallback("XIUS_ROSTER_UPDATED", NS, function()
                if U.rosterEventActive then
                    WatchGroupCasts()
                end
            end)
        end
        if not U.rosterBusBound then
            if wantRoster then
                SafeRegister(events, "GROUP_ROSTER_UPDATE")
            else
                SafeUnregister(events, "GROUP_ROSTER_UPDATE")
            end
        end
    end
    WatchGroupCasts()
end

local function CastSpellID(...)
    local count = select("#", ...)
    if count >= 5 then
        local v5 = PlainNumber(select(5, ...))
        if v5 then
            return v5
        end
    end
    if count >= 3 then
        local v3 = PlainNumber(select(3, ...))
        if v3 then
            return v3
        end
    end
    return nil
end

function NS.OnLevelUp()
    if NS.db and NS.db.enabled == false then
        return
    end
    NS.highestDirty = true
    NS.barsDirty = true
    if U.initialSeedDone then
        U.autoPromptPending = true
    end
    NS.QueueScan(0.25)
end

events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_LOGIN")

events:SetScript("OnEvent", function(self, event, arg1, ...)
    if event == "ADDON_LOADED" then
        if PlainString(arg1) ~= NS.ADDON then
            return
        end
        NS.InitDB()
        EnsureServices()
        NS.SyncEvents()
        self:UnregisterEvent("ADDON_LOADED")
        return
    end
    if event == "GROUP_ROSTER_UPDATE" then
        WatchGroupCasts()
        return
    end
    if event == "PLAYER_LOGIN" then
        NS.InitDB()
        EnsureServices()
        NS.SyncEvents()
        NS.highestDirty = true
        NS.barsDirty = true
        -- Two-stage login check for WoW Forever 1.60.1: wait 8s for initial
        -- bar/spell rank hydration, then confirm 12s later before flagging
        -- any low-rank spells (eliminates login Rank-1 false positives).
        local function RunLoginScan()
            if NS.db and NS.db.enabled == false then
                return
            end
            if InFight() then
                DeferCombat("xsu-login-scan", RunLoginScan)
                return
            end
            local firstRows = NS.ScanBars(true, true)
            if not firstRows or #firstRows == 0 then
            if NS.RefreshWindow then NS.RefreshWindow() end
            if NS.OnScanComplete then NS.OnScanComplete(firstRows or NS.rows) end
                return
            end
            local firstPairs = {}
            for i = 1, #firstRows do
                local r = firstRows[i]
                if r and r.currentID and r.maxID then
                    firstPairs[tostring(r.currentID) .. ">" .. tostring(r.maxID)] = true
                end
            end
            local function ConfirmLoginScan()
                if NS.db and NS.db.enabled == false then
                    return
                end
                if InFight() then
                    DeferCombat("xsu-login-confirm", ConfirmLoginScan)
                    return
                end
                NS.highestDirty = true
                NS.barsDirty = true
                local confirmed = NS.ScanBars(true, true)
                if confirmed and #confirmed > 0 then
                    local keep = 0
                    for i = 1, #confirmed do
                        local r = confirmed[i]
                        local k = r and r.currentID and r.maxID and (tostring(r.currentID) .. ">" .. tostring(r.maxID)) or nil
                        if k and firstPairs[k] then
                            keep = keep + 1
                            if keep ~= i then
                                confirmed[keep] = r
                                confirmed[i] = nil
                            end
                        else
                            confirmed[i] = nil
                        end
                    end
                    for i = keep + 1, #confirmed do
                        confirmed[i] = nil
                    end
                end
                if NS.RefreshOverlays then
                    NS.RefreshOverlays()
                end
                if NS.RefreshWindow then
                    NS.RefreshWindow()
                end
                if NS.OnScanComplete then
                    NS.OnScanComplete(NS.rows)
                end
            end
            if C_Timer and C_Timer.After then
                C_Timer.After(12, ConfirmLoginScan)
            else
                ConfirmLoginScan()
            end
        end
        if C_Timer and C_Timer.After then
            C_Timer.After(8, RunLoginScan)
        else
            NS.QueueScan(0.4, true)
        end
        self:UnregisterEvent("PLAYER_LOGIN")
        return
    end
    if event == "TRAINER_CLOSED" then
        NS.highestDirty = true
        NS.barsDirty = true
        local shouldAutoOpen = NS.db and NS.db.enabled ~= false and NS.db.openAfterTrainer ~= false
        if shouldAutoOpen then
            U.autoPromptPending = true
            U.forceTrainerPrompt = true
        end
        NS.QueueScan(0.25, shouldAutoOpen or NS.IsPageVisible())
        return
    end
    if event == "SPELLS_CHANGED" or event == "LEARNED_SPELL_IN_TAB" or event == "PLAYER_LEVEL_UP" then
        NS.highestDirty = true
        NS.barsDirty = true
        if U.initialSeedDone then
            U.autoPromptPending = true
        end
        NS.QueueScan(0.25)
        return
    end
    if event == "ACTIONBAR_SLOT_CHANGED" or event == "ACTIONBAR_PAGE_CHANGED"
        or event == "UPDATE_BINDINGS" or event == "UPDATE_SHAPESHIFT_FORM"
        or event == "UPDATE_BONUS_ACTIONBAR" then
        NS.barsDirty = true
        NS.QueueScan(0.1)
        return
    end
    if event == "UNIT_SPELLCAST_SUCCEEDED" then
        NS.HandleUnitCast(arg1, CastSpellID(arg1, ...))
        return
    end
end)

EnsureServices()
NS.SyncEvents()

SLASH_XIUSSPELLRANKS1 = "/xspell"
-- Legacy aliases stay bound silently so old macros keep working.
SLASH_XIUSSPELLRANKS2 = "/xsu"
SLASH_XIUSSPELLRANKS3 = "/xspellranks"
SlashCmdList.XIUSSPELLRANKS = function(message)
    message = lower(match(message or "", "^%s*(.-)%s*$") or "")
    if message == "" or message == "show" or message == "toggle" or message == "upgrades" then
        if NS.ToggleWindow then
            NS.ToggleWindow("upgrades")
        end
    elseif message == "kept" or message == "protected" then
        if NS.ShowWindow then
            NS.ShowWindow("kept")
        end
    elseif message == "settings" or message == "config" or message == "options" then
        NS.OpenSettings()
    elseif message == "scan" then
        NS.ScanBars(true)
        NS.Print("Action bars rescanned.")
    elseif match(message, "^ignore%s+%d+$") then
        local spellID = tonumber(match(message, "(%d+)$"))
        if NS.SetAllyIgnored(spellID, true) then
            local name = NS.SpellInfo(spellID)
            NS.Print("Group whispers will skip " .. (name or ("spell " .. spellID)) .. ".")
        end
    elseif match(message, "^allow%s+%d+$") then
        local spellID = tonumber(match(message, "(%d+)$"))
        if NS.SetAllyIgnored(spellID, false) then
            NS.Print("Group whispers can mention spell " .. spellID .. " again.")
        end
    elseif message == "clearignore" then
        if NS.db then
            wipe(NS.db.ignoredAlly)
        end
        NS.Print("Group whisper ignore list cleared.")
    elseif message == "help" then
        NS.Print("/xspell opens the review window. /xspell settings opens Xius Core.")
        NS.Print("/xspell scan rescans your bars. /xspell ignore <spellID> and /xspell allow <spellID> change group whispers.")
    else
        NS.Print("Try /xspell, /xspell settings, or /xspell help.")
    end
end

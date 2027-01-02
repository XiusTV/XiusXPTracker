--[[
    Xius Buff Tracker — Evaluation Engine
    Consumes shared XiusCore services (AuraCache, InventoryCache, SpellCache,
    RosterBus, CombatGate, ZoneBus) so zero scans are duplicated across addons.
]]

local _, FBT = ...
local ns = FBT.BuffTracker

local Engine = ns.Engine
local Data = ns.Data
local Fn = ns.Fn
local State = ns.State

local type = type
local pairs = pairs
local ipairs = ipairs
local pcall = pcall
local floor = math.floor
local min = math.min
local format = string.format
local CreateFrame = CreateFrame
local GetTime = GetTime
local InCombatLockdown = InCombatLockdown

local activeList = {}
local snoozed = {}
local readyCheckActive = false
local refreshPending = false
local extraFrame
local lastAlertCount = 0

local foodClassifyCache, statFoodCache, pendingFood = {}, {}, {}
local xpFoodAuraCache = {}
local foodScanTip = nil
local foodRevision, foodLevel, foodCounts = nil, nil, {}
local cachedFoodID = nil
local cachedFoodCount = 0
local knownFoodAuraSet = nil

local REAGENT_FREE_LEGACY_SPELL = 1225503

local function KnownSpell(spellID)
    spellID = Fn.Num(spellID)
    if not spellID then
        return false
    end
    local sc = Fn.Service("SpellCache")
    if sc and sc.GetSpell and sc:GetSpell(spellID) then
        return true
    end
    if C_SpellBook and C_SpellBook.IsSpellKnown then
        local ok, known = pcall(C_SpellBook.IsSpellKnown, spellID)
        if ok and Fn.Readable(known, "boolean") == true then
            return true
        end
    end
    if _G.IsPlayerSpell then
        local ok, known = pcall(_G.IsPlayerSpell, spellID)
        if ok and Fn.Readable(known, "boolean") == true then
            return true
        end
    end
    if _G.IsSpellKnown then
        local ok, known = pcall(_G.IsSpellKnown, spellID)
        if ok and Fn.Readable(known, "boolean") == true then
            return true
        end
    end
    return false
end

local function NeedsReagents()
    return not KnownSpell(REAGENT_FREE_LEGACY_SPELL)
end

local function FirstKnownSpell(list)
    if type(list) ~= "table" then
        return nil
    end
    for i = 1, #list do
        if KnownSpell(list[i]) then
            return list[i]
        end
    end
    return nil
end

local function BagCount(itemID)
    local inv = Fn.Service("InventoryCache")
    if inv and inv.GetBagCount then
        return inv:GetBagCount(itemID) or 0
    end
    if C_Item and C_Item.GetItemCount then
        return Fn.Num(Fn.SafeCall(C_Item.GetItemCount, itemID, false, false)) or 0
    end
    return 0
end

local function FirstOwnedItem(list)
    if type(list) ~= "table" then
        return nil, 0
    end
    for i = 1, #list do
        local id = list[i]
        local count = BagCount(id)
        if count > 0 then
            return id, count
        end
    end
    return nil, 0
end

local function BuildKnownFoodAuraSet()
    if knownFoodAuraSet then
        return knownFoodAuraSet
    end
    knownFoodAuraSet = {}
    local auras = Data.CONSUMABLES and Data.CONSUMABLES.food and Data.CONSUMABLES.food.auras
    if type(auras) == "table" then
        for i = 1, #auras do
            knownFoodAuraSet[auras[i]] = true
        end
    end
    return knownFoodAuraSet
end

local function LineGrantsXPFoodBuff(text)
    if not text or text == "" then
        return false
    end
    local low = string.lower(text)
    if not string.find(low, "5%", 1, true) then
        return false
    end
    return (string.find(low, "experience", 1, true) ~= nil)
        or (string.find(low, " xp", 1, true) ~= nil)
        or (string.find(low, "xp ", 1, true) ~= nil)
end

local function LineGrantsStatFoodBuff(text)
    local low = string.lower(text)
    return low:find("well fed", 1, true) and (
        low:find("stamina", 1, true) or low:find("spirit", 1, true)
        or low:find("agility", 1, true) or low:find("strength", 1, true)
        or low:find("intellect", 1, true) or low:find("power", 1, true)
        or low:find("rating", 1, true) or low:find("mana per", 1, true))
end

local function ClassifyFoodItemByTooltip(itemID, matches)
    if C_TooltipInfo and C_TooltipInfo.GetItemByID then
        local ok, info = pcall(C_TooltipInfo.GetItemByID, itemID)
        if ok and type(info) == "table" and not Fn.Hidden(info) and not Fn.Hidden(info.lines) and type(info.lines) == "table" and #info.lines > 0 then
            for i = 1, #info.lines do
                local line = info.lines[i]
                if type(line) == "table" and not Fn.Hidden(line) then
                    local txt = Fn.Text(line.leftText)
                    if txt and matches(txt) then
                        return true, true
                    end
                end
            end
            return false, true
        end
    end
    if not foodScanTip then
        foodScanTip = CreateFrame("GameTooltip", "XiusBTFoodScanTip", nil, "GameTooltipTemplate")
        if foodScanTip and foodScanTip.SetOwner and _G.WorldFrame then
            foodScanTip:SetOwner(_G.WorldFrame, "ANCHOR_NONE")
        end
    end
    if foodScanTip and foodScanTip.SetItemByID then
        foodScanTip:ClearLines()
        local okSet = pcall(foodScanTip.SetItemByID, foodScanTip, itemID)
        if okSet then
            local n = Fn.Num(Fn.SafeCall(foodScanTip.NumLines, foodScanTip)) or 0
            if n > 0 then
                for i = 1, n do
                    local fs = _G["XiusBTFoodScanTipTextLeft" .. i]
                    if fs and fs.GetText then
                        local txt = Fn.Text(Fn.SafeCall(fs.GetText, fs))
                        if txt and matches(txt) then
                            return true, true
                        end
                    end
                end
                return false, true
            end
        end
    end
    return false, false
end

local function IsXPFoodItem(itemID, statOnly)
    local cache = statOnly and statFoodCache or foodClassifyCache
    local cached = cache[itemID]
    if cached ~= nil then
        return cached
    end
    if C_Item and C_Item.GetItemInfoInstant then
        local ok, _, _, _, _, _, classID, subClassID = pcall(C_Item.GetItemInfoInstant, itemID)
        if not ok then
            return false
        end
        local cID = Fn.Num(classID)
        local sID = Fn.Num(subClassID)
        if cID ~= 0 or (sID ~= 5 and sID ~= 0) then
            cache[itemID] = false
            return false
        end
    else
        return false
    end
    local matches = statOnly and LineGrantsStatFoodBuff or LineGrantsXPFoodBuff
    local eligible, resolved = ClassifyFoodItemByTooltip(itemID, matches)
    if statOnly and Fn.ItemName(itemID) == "Savory Turtle Stew" then
        eligible, resolved = true, true
    end
    if resolved then
        cache[itemID] = eligible
    else
        pendingFood[itemID] = true
    end
    return eligible
end

local function FindBestOwnedXPFood(pLevel)
    if not pLevel then return nil, 0 end
    local inv = Fn.Service("InventoryCache")
    local snap = inv and inv.GetSnapshot and inv:GetSnapshot()
    local revision = snap and snap.bags and snap.bagRevision
    if revision ~= nil and foodRevision == revision and foodLevel == pLevel then
        return cachedFoodID, cachedFoodCount
    end
    foodLevel = pLevel
    cachedFoodID = nil
    cachedFoodCount = 0

    local counts = foodCounts
    if revision == nil or revision ~= foodRevision then
        foodRevision = revision
        for id in pairs(counts) do counts[id] = nil end
        local maxBag = _G.NUM_BAG_SLOTS or 4
        if snap and snap.bags then
            for i = 1, #snap.bags do
                local row = snap.bags[i]
                local id = row.itemID
                if id then counts[id] = (counts[id] or 0) + (row.count or 1) end
            end
        elseif C_Container and C_Container.GetContainerNumSlots and C_Container.GetContainerItemID then
            for bag = 0, maxBag do
                local numSlots = Fn.Num(Fn.SafeCall(C_Container.GetContainerNumSlots, bag)) or 0
                for slot = 1, numSlots do
                    local itemID = Fn.Num(Fn.SafeCall(C_Container.GetContainerItemID, bag, slot))
                    if itemID and itemID > 0 then
                        local stack = 1
                        if C_Container.GetContainerItemInfo then
                            local info = Fn.SafeCall(C_Container.GetContainerItemInfo, bag, slot)
                            if type(info) == "table" and not Fn.Hidden(info) then
                                stack = Fn.Num(info.stackCount) or 1
                            end
                        end
                        counts[itemID] = (counts[itemID] or 0) + stack
                    end
                end
            end
        end
    end

    local bestID = nil
    local bestCount = 0
    local bestMinLvl = -1
    local bestILvl = -1

    for itemID, cnt in pairs(counts) do
        if cnt > 0 and IsXPFoodItem(itemID, pLevel >= 60) then
            local minLvl = 0
            local iLvl = 0
            if C_Item and C_Item.GetItemInfo then
                local ok, _, _, _, ilvlRaw, minLvlRaw = pcall(C_Item.GetItemInfo, itemID)
                if ok then
                    iLvl = Fn.Num(ilvlRaw) or 0
                    minLvl = Fn.Num(minLvlRaw) or 0
                end
            end
            if minLvl <= pLevel and minLvl < 60 then
                if (minLvl > bestMinLvl)
                    or (minLvl == bestMinLvl and iLvl > bestILvl)
                    or (minLvl == bestMinLvl and iLvl == bestILvl and cnt > bestCount) then
                    bestID = itemID
                    bestCount = cnt
                    bestMinLvl = minLvl
                    bestILvl = iLvl
                end
            end
        end
    end

    cachedFoodID = bestID
    cachedFoodCount = bestCount
    return bestID, bestCount
end

local function AuraIsXPFoodBuff(index, spellID, icon)
    if spellID and xpFoodAuraCache[spellID] ~= nil then
        return xpFoodAuraCache[spellID]
    end
    if icon ~= Data.CONSUMABLES.food.iconFallback then
        return false
    end
    if C_TooltipInfo and C_TooltipInfo.GetUnitBuff and index then
        local ok, info = pcall(C_TooltipInfo.GetUnitBuff, "player", index)
        if ok and not Fn.Hidden(info) and type(info) == "table" and not Fn.Hidden(info.lines)
            and type(info.lines) == "table" and #info.lines > 0 then
            for i = 1, #info.lines do
                local line = info.lines[i]
                if type(line) == "table" and not Fn.Hidden(line) then
                    local txt = Fn.Text(line.leftText)
                    if txt and LineGrantsXPFoodBuff(txt) then
                        if spellID then xpFoodAuraCache[spellID] = true end
                        return true
                    end
                end
            end
            if spellID then xpFoodAuraCache[spellID] = false end
            return false
        end
    end
    if spellID and C_Spell and C_Spell.GetSpellDescription then
        local desc = Fn.Text(Fn.SafeCall(C_Spell.GetSpellDescription, spellID))
        if desc and desc ~= "" then
            local okXP = LineGrantsXPFoodBuff(desc)
            xpFoodAuraCache[spellID] = okXP
            return okXP
        end
    end
    return false
end

local function FindActiveFoodAura(statOnly)
    if C_Secrets and C_Secrets.ShouldAurasBeSecret then
        local okS, sec = pcall(C_Secrets.ShouldAurasBeSecret)
        if okS and (Fn.Hidden(sec) or sec == true) then
            return nil, true
        end
    end
    local xpAura
    if C_UnitAuras and C_UnitAuras.GetAuraDataByIndex then
        local knownAuras = BuildKnownFoodAuraSet()
        local localized = Fn.SpellName(19705)
        local localizedLower = localized and string.lower(localized)
        local i = 1
        while true do
            local ok, aura = pcall(C_UnitAuras.GetAuraDataByIndex, "player", i, "HELPFUL")
            if not ok or Fn.Hidden(aura) then return nil, true end
            if not aura then
                break
            end
            if type(aura) == "table" then
                local sid = Fn.Num(aura.spellId)
                local nm = Fn.Text(aura.name)
                local lower = nm and string.lower(nm)
                if lower == "well fed" or (lower and lower == localizedLower)
                    or (sid and knownAuras[sid]) then
                    return nil, true
                end
                local ico = Fn.Num(aura.icon)
                if not statOnly and not xpAura and AuraIsXPFoodBuff(i, sid, ico) then
                    xpAura = {
                        spellId = sid,
                        name = nm,
                        icon = ico,
                        duration = Fn.Num(aura.duration) or 0,
                        expirationTime = Fn.Num(aura.expirationTime) or 0,
                    }
                end
            end
            i = i + 1
        end
    end
    return xpAura
end

local function WeaponInSlot(slotID)
    local inv = Fn.Service("InventoryCache")
    if inv and inv.HasWeaponInSlot then
        return inv:HasWeaponInSlot(slotID)
    end
    return false, nil
end

local function IsAuraListTrackable(auraIDs)
    local ac = Fn.Service("AuraCache")
    if not (ac and ac.AreAurasRestricted and ac:AreAurasRestricted()) then
        return true
    end
    if type(auraIDs) ~= "table" or #auraIDs == 0 then
        return false
    end
    if not (ac.IsSpellTrackable) then
        return false
    end
    for i = 1, #auraIDs do
        if not ac:IsSpellTrackable(auraIDs[i]) then
            return false
        end
    end
    return true
end

local function FindPlayerAura(auraIDs, iconFallback)
    local ac = Fn.Service("AuraCache")
    if not ac then
        return nil
    end
    if type(auraIDs) == "table" then
        if ac.GetUnitAuraBySpellID then
            for i = 1, #auraIDs do
                local direct = ac:GetUnitAuraBySpellID("player", auraIDs[i])
                if direct then
                    return direct
                end
            end
        end
        for i = 1, #auraIDs do
            local info = ac:GetPlayerAuraInfo(auraIDs[i])
            if info then
                return info
            end
        end
        local baseName = auraIDs[1] and Fn.SpellName(auraIDs[1])
        if baseName then
            local byName = ac:GetPlayerAuraInfo(nil, baseName)
            if byName then
                return byName
            end
        end
    end
    if iconFallback and ac.GetPlayerAuraByIcon then
        return ac:GetPlayerAuraByIcon(iconFallback)
    end
    return nil
end

local function FindUnitAura(unit, auraIDs, groupCastList)
    local ac = Fn.Service("AuraCache")
    if not ac or type(auraIDs) ~= "table" then
        return nil
    end
    if ac.GetUnitAuraBySpellID then
        for i = 1, #auraIDs do
            local direct = ac:GetUnitAuraBySpellID(unit, auraIDs[i])
            if direct then
                return direct
            end
        end
    end
    for i = 1, #auraIDs do
        local info = ac:GetUnitAuraInfo(unit, auraIDs[i])
        if info then
            return info
        end
    end
    local baseName = auraIDs[1] and Fn.SpellName(auraIDs[1])
    if baseName then
        local byName = ac:GetUnitAuraInfo(unit, nil, baseName)
        if byName then
            return byName
        end
    end
    if type(groupCastList) == "table" and groupCastList[1] and groupCastList[1].spellID then
        local groupName = Fn.SpellName(groupCastList[1].spellID)
        if groupName and groupName ~= baseName then
            local byGroup = ac:GetUnitAuraInfo(unit, nil, groupName)
            if byGroup then
                return byGroup
            end
        end
    end
    return nil
end

local function RemainingSec(auraInfo)
    if not auraInfo then
        return nil
    end
    local exp = Fn.Num(auraInfo.expirationTime) or 0
    if exp <= 0 then
        return nil
    end
    local rem = exp - (GetTime and GetTime() or 0)
    return rem > 0 and rem or 0
end

local function ExpiryThresholdFor(def, auraInfo, db)
    local base = (Fn.Num(db.expiryMinutes) or 1) * 60
    if base <= 0 then
        return 0
    end
    local shortSec = Fn.Num(db.shortBuffExpirySeconds) or 10
    local dur = auraInfo and Fn.Num(auraInfo.duration) or 0
    if (def and def.shortBuff) or (dur > 0 and dur <= 180) then
        return min(base, shortSec)
    end
    if dur > 0 then
        return min(base, floor(dur * 0.25))
    end
    return base
end

local function ContentVisible(db, showInCombat)
    if not db.enabled then
        return false
    end
    if _G.UnitIsDeadOrGhost and Fn.Readable(Fn.SafeCall(_G.UnitIsDeadOrGhost, "player"), "boolean") == true then
        return false
    end
    if db.hideInCombat and not showInCombat then
        local inCombat = false
        if InCombatLockdown then
            local ok, locked = pcall(InCombatLockdown)
            inCombat = (not ok) or Fn.Hidden(locked) or locked == true
        end
        if not inCombat then
            inCombat = _G.UnitAffectingCombat and Fn.Readable(Fn.SafeCall(_G.UnitAffectingCombat, "player"), "boolean") == true
        end
        if inCombat then
            return false
        end
    end
    if db.readyCheckOnly and not readyCheckActive then
        return false
    end
    if not db.showInRested and _G.IsResting and Fn.Readable(Fn.SafeCall(_G.IsResting), "boolean") == true then
        return false
    end
    local inInst, instType
    if _G.IsInInstance then
        local ok, a, b = pcall(_G.IsInInstance)
        if ok then
            inInst = Fn.Readable(a, "boolean") == true
            instType = Fn.Text(b)
        end
    end
    if inInst then
        if instType == "party" then
            return db.showInDungeon ~= false
        elseif instType == "raid" then
            return db.showInRaid ~= false
        elseif instType == "pvp" or instType == "arena" then
            return db.showInPvP ~= false
        end
    end
    return db.showInOpenWorld ~= false
end

local function IsInCastRange(unit, spellID)
    if unit == "player" then
        return true
    end
    if spellID and C_Spell and C_Spell.IsSpellInRange then
        local ok, inRange = pcall(C_Spell.IsSpellInRange, spellID, unit)
        if ok then
            local r = Fn.Readable(inRange, "boolean")
            if r ~= nil then
                return r
            end
        end
    end
    if _G.UnitInRange then
        local ok, inRange, checked = pcall(_G.UnitInRange, unit)
        if ok then
            if Fn.Readable(inRange, "boolean") == true then
                return true
            end
            if Fn.Readable(checked, "boolean") == true then
                return false
            end
        end
    end
    return true
end

local function ValidGroupUnits()
    local units = { "player" }
    local rb = Fn.Service("RosterBus")
    local snap = rb and rb.Get and rb:Get()
    if snap and type(snap.members) == "table" then
        for i = 1, #snap.members do
            local row = snap.members[i]
            local u = row and row.unit
            if u and _G.UnitExists and _G.UnitExists(u) then
                local isSelf = _G.UnitIsUnit and Fn.Readable(Fn.SafeCall(_G.UnitIsUnit, u, "player"), "boolean") == true
                local isPlayer = not _G.UnitIsPlayer or Fn.Readable(Fn.SafeCall(_G.UnitIsPlayer, u), "boolean") == true
                local dead = _G.UnitIsDeadOrGhost and Fn.Readable(Fn.SafeCall(_G.UnitIsDeadOrGhost, u), "boolean") == true
                local online = not _G.UnitIsConnected or Fn.Readable(Fn.SafeCall(_G.UnitIsConnected, u), "boolean") ~= false
                local canAssist = not _G.UnitCanAssist or Fn.Readable(Fn.SafeCall(_G.UnitCanAssist, "player", u), "boolean") ~= false
                local visible = not _G.UnitIsVisible or Fn.Readable(Fn.SafeCall(_G.UnitIsVisible, u), "boolean") == true
                local phased = _G.UnitPhaseReason and Fn.Readable(Fn.SafeCall(_G.UnitPhaseReason, u)) ~= nil
                if not isSelf and isPlayer and not dead and online and canAssist and visible and not phased then
                    units[#units + 1] = u
                end
            end
        end
    end
    return units
end

local function PickGroupCast(groupCastList, missingCount, minCount)
    if type(groupCastList) ~= "table" or missingCount < (minCount or 3) then
        return nil
    end
    local needsReagent = NeedsReagents()
    for i = 1, #groupCastList do
        local gc = groupCastList[i]
        if gc and KnownSpell(gc.spellID) then
            if not needsReagent or not gc.reagent or BagCount(gc.reagent) > 0 then
                return gc.spellID
            end
        end
    end
    return nil
end

local function EvaluateGroupBuff(def, castRanks, auraIDs, groupCastList, db)
    if not IsAuraListTrackable(auraIDs) then
        return nil
    end
    local singleID = FirstKnownSpell(castRanks)
    local groupID = nil
    if type(groupCastList) == "table" then
        for i = 1, #groupCastList do
            if KnownSpell(groupCastList[i].spellID) then
                groupID = groupCastList[i].spellID
                break
            end
        end
    end
    if not singleID and not groupID then
        return nil
    end

    local units = ValidGroupUnits()
    local total = 0
    local missingUnits = {}
    local missingNames = {}
    local expiringUnit, soonestRem, soonestExp
    local rangeSpell = singleID or groupID

    for i = 1, #units do
        local u = units[i]
        local aura = FindUnitAura(u, auraIDs, groupCastList)
        if not aura then
            if IsInCastRange(u, rangeSpell) then
                total = total + 1
                missingUnits[#missingUnits + 1] = u
                local nm = _G.UnitName and Fn.Text(Fn.SafeCall(_G.UnitName, u))
                if nm then
                    missingNames[#missingNames + 1] = nm
                end
            end
        else
            total = total + 1
            if not def.noExpiry then
                local threshold = ExpiryThresholdFor(def, aura, db)
                local rem = threshold > 0 and RemainingSec(aura) or nil
                if rem and rem <= threshold and (not soonestRem or rem < soonestRem) then
                    soonestRem = rem
                    soonestExp = aura.expirationTime
                    expiringUnit = u
                end
            end
        end
    end

    local missingCount = #missingUnits
    if missingCount == 0 and not expiringUnit then
        return nil
    end

    local needCount = missingCount > 0 and missingCount or 1
    local useGroup = PickGroupCast(groupCastList, needCount, db.groupCastMin or 3)
    local castSpellID = useGroup or singleID or groupID
    local targetUnit = missingUnits[1] or expiringUnit or "player"
    local countText = total > 1 and format("%d/%d", total - missingCount, total) or nil

    return {
        key = def.key,
        category = def.category,
        name = def.name,
        label = def.label,
        icon = Fn.SpellIcon(castSpellID) or def.icon,
        state = missingCount > 0 and "missing" or "expiring",
        countText = countText,
        expiresAt = missingCount == 0 and soonestExp or nil,
        missingCount = missingCount,
        missingNames = missingNames,
        totalUnits = total,
        action = {
            kind = "spell",
            spellID = castSpellID,
            unit = targetUnit,
            label = Fn.SpellName(castSpellID) or def.name,
        },
    }
end

local function EvaluateSelfBuff(def, castRanks, auraIDs, db)
    if not IsAuraListTrackable(auraIDs) then
        return nil
    end
    local castID = FirstKnownSpell(castRanks)
    if not castID then
        return nil
    end
    local aura = FindPlayerAura(auraIDs)
    if aura then
        local threshold = ExpiryThresholdFor(def, aura, db)
        if def.noExpiry or threshold <= 0 then
            return nil
        end
        local rem = RemainingSec(aura)
        if not rem or rem > threshold then
            return nil
        end
        return {
            key = def.key,
            category = def.category,
            name = def.name,
            label = def.label,
            icon = Fn.SpellIcon(castID) or def.icon,
            state = "expiring",
            expiresAt = aura.expirationTime,
            action = {
                kind = "spell",
                spellID = castID,
                unit = "player",
                label = Fn.SpellName(castID) or def.name,
            },
        }
    end
    return {
        key = def.key,
        category = def.category,
        name = def.name,
        label = def.label,
        icon = Fn.SpellIcon(castID) or def.icon,
        state = "missing",
        action = {
            kind = "spell",
            spellID = castID,
            unit = "player",
            label = Fn.SpellName(castID) or def.name,
        },
    }
end

local function ShortElixirLabel(itemName)
    if type(itemName) ~= "string" or itemName == "" then
        return "ELIXIR"
    end
    local word = itemName:match("[Ee]lixir of [Tt]he (%S+)")
        or itemName:match("[Ee]lixir of (%S+)")
        or itemName:match("[Gg]ift of (%S+)")
        or itemName:match("[Jj]uju (%S+)")
        or itemName:match("(%S+)$")
    if word and #word > 0 then
        return string.upper(word:sub(1, 7))
    end
    return "ELIXIR"
end

local function EvaluateElixirs(def, db, out)
    local items = Data.CONSUMABLES.elixir and Data.CONSUMABLES.elixir.items
    if type(items) ~= "table" then
        return
    end
    local threshold = (Fn.Num(db.expiryMinutes) or 1) * 60
    local ac = Fn.Service("AuraCache")
    local restricted = ac and ac.AreAurasRestricted and ac:AreAurasRestricted()
    local seenSpell = {}
    for i = 1, #items do
        local itemID = items[i]
        local cnt = BagCount(itemID)
        if cnt > 0 then
            local entryKey = "elixir_" .. itemID
            if not snoozed[entryKey] then
                local spellID
                if C_Item and C_Item.GetItemSpell then
                    local _, sid = Fn.SafeCall(C_Item.GetItemSpell, itemID)
                    spellID = Fn.Num(sid)
                end
                if not spellID or not seenSpell[spellID] then
                    if spellID then
                        seenSpell[spellID] = true
                    end
                    local trackable = (not restricted) or (spellID and ac.IsSpellTrackable and ac:IsSpellTrackable(spellID))
                    if trackable then
                        local itemName = Fn.ItemName(itemID) or def.name
                        local aura = spellID and FindPlayerAura({ spellID })
                        if not aura and itemName and ac and ac.GetPlayerAuraInfo then
                            aura = ac:GetPlayerAuraInfo(nil, itemName)
                        end
                        if aura then
                            local rem = RemainingSec(aura)
                            if rem and threshold > 0 and rem <= threshold then
                                out[#out + 1] = {
                                    key = entryKey,
                                    category = def.category,
                                    name = itemName,
                                    label = ShortElixirLabel(itemName),
                                    icon = Fn.ItemIcon(itemID) or def.icon,
                                    state = "expiring",
                                    expiresAt = aura.expirationTime,
                                    stackCount = cnt,
                                    action = { kind = "item", itemID = itemID, label = itemName },
                                }
                            end
                        else
                            out[#out + 1] = {
                                key = entryKey,
                                category = def.category,
                                name = itemName,
                                label = ShortElixirLabel(itemName),
                                icon = Fn.ItemIcon(itemID) or def.icon,
                                state = "missing",
                                stackCount = cnt,
                                action = { kind = "item", itemID = itemID, label = itemName },
                            }
                        end
                    end
                end
            end
        end
    end
end
local function EvaluateSpecial(def, db, char)
    local kind = def.kind
    local threshold = (Fn.Num(db.expiryMinutes) or 1) * 60

    if kind == "blessing" then
        local pref = Data.PALADIN_BLESSINGS[char.preferredBlessing or "might"] or Data.PALADIN_BLESSINGS.might
        local ranks = pref.ranks
        local groupCast = pref.groupCast
        if not FirstKnownSpell(ranks) then
            for _, alt in pairs(Data.PALADIN_BLESSINGS) do
                if FirstKnownSpell(alt.ranks) then
                    ranks, groupCast = alt.ranks, alt.groupCast
                    break
                end
            end
        end
        return EvaluateGroupBuff(def, ranks, Data.ALL_BLESSING_AURAS, groupCast, db)

    elseif kind == "paladinAura" then
        if not IsAuraListTrackable(Data.ALL_PALADIN_AURA_IDS) then return nil end
        local pref = Data.PALADIN_AURAS[char.preferredPaladinAura or "devotion"] or Data.PALADIN_AURAS.devotion
        local castID = FirstKnownSpell(pref.ranks)
        if not castID then
            for _, alt in pairs(Data.PALADIN_AURAS) do
                castID = FirstKnownSpell(alt.ranks)
                if castID then break end
            end
        end
        if not castID or FindPlayerAura(Data.ALL_PALADIN_AURA_IDS) then
            return nil
        end
        return {
            key = def.key, category = def.category, name = def.name, label = def.label,
            icon = Fn.SpellIcon(castID) or def.icon, state = "missing",
            action = { kind = "spell", spellID = castID, unit = "player", label = Fn.SpellName(castID) or def.name },
        }

    elseif kind == "mageArmor" then
        local pref = Data.MAGE_ARMORS[char.preferredMageArmor or "ice"] or Data.MAGE_ARMORS.ice
        local castID = FirstKnownSpell(pref.ranks) or FirstKnownSpell(Data.ALL_MAGE_ARMOR_IDS)
        if not castID then return nil end
        return EvaluateSelfBuff(def, { castID }, Data.ALL_MAGE_ARMOR_IDS, db)

    elseif kind == "shamanImbue" then
        local hasMH = WeaponInSlot(16)
        if not hasMH then return nil end
        local pref = Data.SHAMAN_IMBUES[char.preferredShamanImbue or "windfury"] or Data.SHAMAN_IMBUES.windfury
        local castID = FirstKnownSpell(pref.ranks)
        if not castID then
            for _, alt in pairs(Data.SHAMAN_IMBUES) do
                castID = FirstKnownSpell(alt.ranks)
                if castID then break end
            end
        end
        if not castID then return nil end
        local ac = Fn.Service("AuraCache")
        local hasEnc, mhExpMs, _, mhID
        if ac and ac.GetWeaponEnchants then
            hasEnc, mhExpMs, _, mhID = ac:GetWeaponEnchants()
        end
        local remSec = (mhExpMs or 0) / 1000
        if hasEnc and mhID and Data.SHAMAN_IMBUE_ENCHANTS[mhID] then
            if threshold <= 0 or remSec > threshold then
                return nil
            end
            return {
                key = def.key, category = def.category, name = def.name, label = def.label,
                icon = Fn.SpellIcon(castID) or def.icon, state = "expiring",
                expiresAt = (GetTime and GetTime() or 0) + remSec,
                action = { kind = "spell", spellID = castID, unit = "player", label = Fn.SpellName(castID) or def.name },
            }
        end
        return {
            key = def.key, category = def.category, name = def.name, label = def.label,
            icon = Fn.SpellIcon(castID) or def.icon, state = "missing",
            action = { kind = "spell", spellID = castID, unit = "player", label = Fn.SpellName(castID) or def.name },
        }

    elseif kind == "roguePoisons" then
        local ac = Fn.Service("AuraCache")
        local hasMH, mhExpMs, _, _, hasOH, ohExpMs
        if ac and ac.GetWeaponEnchants then
            hasMH, mhExpMs, _, _, hasOH, ohExpMs = ac:GetWeaponEnchants()
        end
        local hands = {
            { slot = 16, has = hasMH, exp = (mhExpMs or 0) / 1000, pref = char.preferredMainPoison or 8679, tag = "MH" },
            { slot = 17, has = hasOH, exp = (ohExpMs or 0) / 1000, pref = char.preferredOffPoison or 2823, tag = "OH" },
        }
        for i = 1, 2 do
            local h = hands[i]
            if WeaponInSlot(h.slot) then
                local needs = (not h.has) or (threshold > 0 and h.exp <= threshold)
                if needs then
                    local p = Data.ROGUE_POISONS[h.pref] or Data.ROGUE_POISONS[8679]
                    local itemID, cnt = FirstOwnedItem(p.items)
                    if not itemID then
                        for _, alt in pairs(Data.ROGUE_POISONS) do
                            itemID, cnt = FirstOwnedItem(alt.items)
                            if itemID then break end
                        end
                    end
                    if itemID then
                        return {
                            key = def.key, category = def.category, name = def.name .. " (" .. h.tag .. ")",
                            label = h.tag, icon = Fn.ItemIcon(itemID) or def.icon,
                            state = h.has and "expiring" or "missing",
                            expiresAt = h.has and ((GetTime and GetTime() or 0) + h.exp) or nil,
                            stackCount = cnt,
                            action = {
                                kind = "macro",
                                macrotext = format("/use item:%d\n/use %d", itemID, h.slot),
                                label = (Fn.ItemName(itemID) or "Poison") .. " -> " .. h.tag,
                            },
                        }
                    end
                end
            end
        end
        return nil

    elseif kind == "soulstone" then
        if not IsAuraListTrackable(def.auraIDs) then return nil end
        local createID = FirstKnownSpell(def.createRanks)
        if not createID then return nil end
        local units = ValidGroupUnits()
        for i = 1, #units do
            if FindUnitAura(units[i], def.auraIDs) then
                return nil
            end
        end
        local itemID, cnt = FirstOwnedItem(def.items)
        if itemID then
            return {
                key = def.key, category = def.category, name = def.name, label = def.label,
                icon = Fn.ItemIcon(itemID) or def.icon, state = "missing", stackCount = cnt,
                action = { kind = "item", itemID = itemID, unit = "player", label = Fn.ItemName(itemID) or def.name },
            }
        end
        return {
            key = def.key, category = def.category, name = def.name, label = def.label,
            icon = Fn.SpellIcon(createID) or def.icon, state = "missing",
            action = { kind = "spell", spellID = createID, unit = "player", label = Fn.SpellName(createID) or def.name },
        }

    elseif kind == "hunterPet" then
        if not KnownSpell(883) or KnownSpell(415370) then return nil end
        local exists = _G.UnitExists and _G.UnitExists("pet")
        local dead = exists and _G.UnitIsDead and Fn.Readable(Fn.SafeCall(_G.UnitIsDead, "pet"), "boolean") == true
        if exists and not dead then return nil end
        local spellID = dead and KnownSpell(982) and 982 or 883
        return {
            key = def.key, category = def.category, name = dead and "Revive Pet" or def.name,
            label = dead and "DEAD" or def.label, icon = Fn.SpellIcon(spellID) or def.icon, state = "missing",
            action = { kind = "spell", spellID = spellID, label = Fn.SpellName(spellID) or def.name },
        }

    elseif kind == "warlockPet" then
        local pref = Fn.Num(char.preferredDemon)
        local summonID = (pref and KnownSpell(pref)) and pref or FirstKnownSpell(Data.WARLOCK_DEMONS)
        if not summonID then return nil end
        if _G.UnitExists and _G.UnitExists("pet") then return nil end
        if FindPlayerAura({ 18789, 18790, 18791, 18792 }) then return nil end -- Demonic Sacrifice active
        return {
            key = def.key, category = def.category, name = def.name, label = def.label,
            icon = Fn.SpellIcon(summonID) or def.icon, state = "missing",
            action = { kind = "spell", spellID = summonID, label = Fn.SpellName(summonID) or def.name },
        }

    elseif kind == "petPassive" then
        if not (_G.UnitExists and _G.UnitExists("pet")) then return nil end
        if _G.UnitIsDead and Fn.Readable(Fn.SafeCall(_G.UnitIsDead, "pet"), "boolean") == true then return nil end
        if _G.GetPetActionInfo then
            for i = 1, 10 do
                local ok, name, _, isToken, isActive = pcall(_G.GetPetActionInfo, i)
                if ok and isToken and Fn.Text(name) == "PET_MODE_PASSIVE" and Fn.Readable(isActive, "boolean") == true then
                    return {
                        key = def.key, category = def.category, name = def.name, label = def.label,
                        icon = def.icon, state = "missing",
                    }
                end
            end
        end
        return nil

    elseif kind == "consumable" then
        local c = Data.CONSUMABLES[def.consumableKey]
        if not c or (def.consumableKey ~= "food" and not IsAuraListTrackable(c.auras)) then return nil end
        local itemID, cnt
        local aura
        if def.consumableKey == "food" then
            local pLevel = Fn.Num(Fn.SafeCall(_G.UnitLevel, "player"))
            if not pLevel then
                return nil
            end
            local suppress
            aura, suppress = FindActiveFoodAura(pLevel >= 60)
            if suppress then return nil end
            itemID, cnt = FindBestOwnedXPFood(pLevel)
            if not itemID then return nil end
        else
            itemID, cnt = FirstOwnedItem(c.items)
            if not itemID then return nil end
            aura = FindPlayerAura(c.auras, c.iconFallback)
            if not aura and c.auraName then
                local ac = Fn.Service("AuraCache")
                if ac and ac.GetPlayerAuraInfo then
                    aura = ac:GetPlayerAuraInfo(nil, c.auraName)
                end
            end
        end
        if aura then
            local rem = RemainingSec(aura)
            if not rem or threshold <= 0 or rem > threshold then
                return nil
            end
            return {
                key = def.key, category = def.category, name = def.name, label = def.label,
                icon = Fn.ItemIcon(itemID) or def.icon, state = "expiring",
                expiresAt = aura.expirationTime, stackCount = cnt,
                action = { kind = "item", itemID = itemID, label = Fn.ItemName(itemID) or def.name },
            }
        end
        return {
            key = def.key, category = def.category, name = def.name, label = def.label,
            icon = Fn.ItemIcon(itemID) or def.icon, state = "missing", stackCount = cnt,
            action = { kind = "item", itemID = itemID, label = Fn.ItemName(itemID) or def.name },
        }

    elseif kind == "elixir" then
        return nil

    elseif kind == "weaponBuff" then
        local hasWep, subClass = WeaponInSlot(def.slot)
        if not hasWep then return nil end
        local w = Data.CONSUMABLES.weapon
        local itemID, cnt = FirstOwnedItem(w.any)
        if not itemID and subClass and Data.EDGED_SUBCLASSES[subClass] then
            itemID, cnt = FirstOwnedItem(w.edged)
        end
        if not itemID and subClass and Data.BLUNT_SUBCLASSES[subClass] then
            itemID, cnt = FirstOwnedItem(w.blunt)
        end
        if not itemID then return nil end
        local ac = Fn.Service("AuraCache")
        local hasMH, mhExp, _, _, hasOH, ohExp
        if ac and ac.GetWeaponEnchants then
            hasMH, mhExp, _, _, hasOH, ohExp = ac:GetWeaponEnchants()
        end
        local hasEnc = (def.slot == 16) and hasMH or hasOH
        local remSec = ((def.slot == 16) and (mhExp or 0) or (ohExp or 0)) / 1000
        if hasEnc then
            if threshold <= 0 or remSec <= 0 or remSec > threshold then
                return nil
            end
            return {
                key = def.key, category = def.category, name = def.name, label = def.label,
                icon = Fn.ItemIcon(itemID) or def.icon, state = "expiring",
                expiresAt = (GetTime and GetTime() or 0) + remSec, stackCount = cnt,
                action = { kind = "macro", macrotext = format("/use item:%d\n/use %d", itemID, def.slot), label = Fn.ItemName(itemID) or def.name },
            }
        end
        return {
            key = def.key, category = def.category, name = def.name, label = def.label,
            icon = Fn.ItemIcon(itemID) or def.icon, state = "missing", stackCount = cnt,
            action = { kind = "macro", macrotext = format("/use item:%d\n/use %d", itemID, def.slot), label = Fn.ItemName(itemID) or def.name },
        }

    elseif kind == "conjureItem" then
        local createID = FirstKnownSpell(def.createRanks)
        if not createID then return nil end
        local owned = FirstOwnedItem(def.items)
        if owned then return nil end
        return {
            key = def.key, category = def.category, name = def.name, label = def.label,
            icon = Fn.SpellIcon(createID) or def.icon, state = "missing",
            action = { kind = "spell", spellID = createID, label = Fn.SpellName(createID) or def.name },
        }

    elseif kind == "lowReagents" then
        if not NeedsReagents() then
            return nil
        end
        if db.reagentRestedOnly ~= false then
            local resting = _G.IsResting and Fn.Readable(Fn.SafeCall(_G.IsResting), "boolean") == true
            if not resting then
                return nil
            end
        end
        local pClass = Fn.PlayerClass()
        for i = 1, #Data.REAGENTS do
            local r = Data.REAGENTS[i]
            if r.class == pClass and r.warnBelow > 0 then
                for j = 1, #r.ranks do
                    local rk = r.ranks[j]
                    if FirstKnownSpell(rk.spells) then
                        local cnt = BagCount(rk.item)
                        if cnt < r.warnBelow then
                            local itemName = Fn.ItemName(rk.item) or def.name
                            return {
                                key = def.key,
                                category = def.category,
                                name = format("Low Reagent: %s (%d/%d)", itemName, cnt, r.warnBelow),
                                label = "REAGENT",
                                countText = format("LOW\n%d", cnt),
                                icon = rk.icon,
                                state = "missing",
                                stackCount = cnt,
                            }
                        end
                        break
                    end
                end
            end
        end
        return nil

    elseif kind == "repairGear" then
        local lowest = 1
        if _G.GetInventoryItemDurability then
            for slot = 1, 18 do
                local ok, cur, mx = pcall(_G.GetInventoryItemDurability, slot)
                cur = ok and Fn.Num(cur) or nil
                mx = ok and Fn.Num(mx) or nil
                if cur and mx and mx > 0 then
                    lowest = min(lowest, cur / mx)
                end
            end
        end
        local pct = floor(lowest * 100)
        if pct < (Fn.Num(db.repairThreshold) or 20) then
            return {
                key = def.key, category = def.category, name = format("Repair Gear (%d%%)", pct),
                label = pct .. "%", icon = def.icon, state = "missing",
            }
        end
        return nil

    elseif kind == "tracking" then
        local spellID = FirstKnownSpell(Data.TRACKING_SPELLS)
        if not spellID then return nil end
        local trackingSet = {}
        local trackingNames = {}
        for j = 1, #Data.TRACKING_SPELLS do
            local sid = Data.TRACKING_SPELLS[j]
            trackingSet[sid] = true
            local sname = Fn.SpellName(sid)
            if sname and sname ~= "" then
                trackingNames[sname] = true
            end
        end
        if C_Minimap and C_Minimap.GetNumTrackingTypes and C_Minimap.GetTrackingInfo then
            local n = Fn.Num(Fn.SafeCall(C_Minimap.GetNumTrackingTypes)) or 0
            for i = 1, n do
                local ok, info = pcall(C_Minimap.GetTrackingInfo, i)
                if ok and type(info) == "table" and Fn.Readable(info.active, "boolean") == true then
                    local tType = Fn.Text(info.type)
                    local tSpell = Fn.Num(info.spellID)
                    local tName = Fn.Text(info.name)
                    if tType == "spell" or (tSpell and trackingSet[tSpell]) or (tName and trackingNames[tName]) then
                        return nil
                    end
                end
            end
        elseif type(_G.GetTrackingTexture) == "function" then
            local tex = Fn.SafeCall(_G.GetTrackingTexture)
            if not Fn.Hidden(tex) and tex then
                return nil
            end
        end
        return {
            key = def.key, category = def.category, name = Fn.SpellName(spellID) or def.name, label = def.label,
            icon = Fn.SpellIcon(spellID) or def.icon, state = "missing",
            action = { kind = "spell", spellID = spellID, label = Fn.SpellName(spellID) or def.name },
        }
    end

    return nil
end

local function BuildPreviewList()
    local now = GetTime and GetTime() or 0
    return {
        { key = "preview_int", category = "raid", name = "Arcane Intellect", label = "INT", icon = 135932, state = "missing", countText = "3/5" },
        { key = "preview_food", category = "consumable", name = "Well Fed", label = "FOOD", icon = 133943, state = "missing", stackCount = 12 },
        { key = "preview_flask", category = "consumable", name = "Flask", label = "FLASK", icon = 134821, state = "expiring", expiresAt = now + 245, stackCount = 3 },
        { key = "preview_mh", category = "consumable", name = "Weapon Buff (MH)", label = "MH", icon = 134727, state = "missing", stackCount = 5 },
    }
end

function Engine.Snooze(key)
    if type(key) ~= "string" then
        return
    end
    snoozed[key] = true
    Engine.Refresh(true)
end

function Engine.ClearSnoozes()
    for k in pairs(snoozed) do
        snoozed[k] = nil
    end
    Engine.Refresh(true)
end

function Engine.GetActive()
    return activeList
end

function Engine.PrintDebug()
    local units = ValidGroupUnits()
    Fn.Print(format("Debug: %d valid group unit(s), %d active reminder(s)", #units, #activeList))
    for i = 1, #units do
        local u = units[i]
        local nm = _G.UnitName and Fn.Text(Fn.SafeCall(_G.UnitName, u)) or u
        local vis = not _G.UnitIsVisible or Fn.Readable(Fn.SafeCall(_G.UnitIsVisible, u), "boolean") == true
        local inR = IsInCastRange(u, nil)
        Fn.Print(format("  [%s] %s (visible=%s, inRange=%s)", u, nm, tostring(vis), tostring(inR)))
    end
    for i = 1, #activeList do
        local ent = activeList[i]
        local who = (type(ent.missingNames) == "table" and #ent.missingNames > 0)
            and (" -> " .. table.concat(ent.missingNames, ", ")) or ""
        Fn.Print(format("  Active: %s (%s %s)%s", ent.name or ent.key, ent.state or "", ent.countText or "", who))
    end
end

local computeOut = {}
local emptyDisplay = {}
local spellUpgradeState = { count = 0, onClick = nil }
local SOUND_KIT_KEYS = {
    raidWarning = "RAID_WARNING",
    readyCheck  = "READY_CHECK",
    tell        = "TELL_MESSAGE",
    ping        = "MAP_PING",
}

function Engine.SetSpellUpgradeStatus(count, onClickFn)
    local n = Fn.Num(count) or 0
    if n < 0 then
        n = 0
    end
    spellUpgradeState.count = n
    if type(onClickFn) == "function" then
        spellUpgradeState.onClick = onClickFn
    elseif n == 0 then
        spellUpgradeState.onClick = nil
    end
    Engine.Refresh(false)
end

local expiryTimer = nil

local function CancelExpiryTimer()
    if expiryTimer and expiryTimer.Cancel then
        pcall(expiryTimer.Cancel, expiryTimer)
    end
    expiryTimer = nil
end

local function AurasCurrentlySecret()
    if C_Secrets and type(C_Secrets.ShouldAurasBeSecret) == "function" then
        local ok, sec = pcall(C_Secrets.ShouldAurasBeSecret)
        if ok and (Fn.Hidden(sec) or sec == true) then
            return true
        end
    end
    return false
end

-- nil means the client did not expose enough aura data to decide safely.
local sealNames = {
    ["Seal of Fury"] = true, ["Seal of Righteousness"] = true,
    ["Seal of Wisdom"] = true, ["Seal of Light"] = true,
    ["Seal of Command"] = true, ["Seal of the Crusader"] = true,
    ["Seal of Justice"] = true,
}
local sealSpellIDs = { 21084, 20166, 20165, 20375, 21082, 20164 }
local sealCastIDs = {
    [21084] = true, [20287] = true, [20288] = true, [20289] = true,
    [20290] = true, [20291] = true, [20292] = true, [20293] = true,
    [21082] = true, [20162] = true, [20305] = true, [20306] = true,
    [20307] = true, [20166] = true, [20165] = true, [20375] = true, [20164] = true,
}
local sealFallback = { active = false, expires = 0, durations = {}, debug = false, lastCast = "none observed" }

local function SealNow()
    return GetTime and Fn.Num(Fn.SafeCall(GetTime)) or 0
end

local function SealOnUpdate()
    if SealNow() >= sealFallback.expires then
        sealFallback.active = false
        extraFrame:SetScript("OnUpdate", nil)
        Engine.Refresh(true)
    end
end

local function SetSealFallback(active, expires)
    local changed = active ~= sealFallback.active
    sealFallback.active = active
    sealFallback.expires = active and expires or 0
    if changed and extraFrame then
        extraFrame:SetScript("OnUpdate", active and SealOnUpdate or nil)
    end
end

local function MissingSeal()
    if not (C_UnitAuras and C_UnitAuras.GetAuraDataByIndex) then return nil end
    for j = 1, #sealSpellIDs do
        local name = Fn.SpellName(sealSpellIDs[j])
        if name then sealNames[name] = true end
    end
    local uncertain = false
    for i = 1, 255 do
        local ok, aura = pcall(C_UnitAuras.GetAuraDataByIndex, "player", i, "HELPFUL")
        if not ok or Fn.Hidden(aura) then return nil end
        if aura == nil then return not uncertain end
        if type(aura) ~= "table" then return nil end
        local name = Fn.Text(aura.name)
        if not name then
            local spellID = Fn.Num(aura.spellId)
            name = spellID and Fn.SpellName(spellID) or nil
        end
        if name and (sealNames[name] or name:find("^Seal of ")) then
            return false, Fn.Num(aura.expirationTime), Fn.Num(aura.duration), name
        end
        if not name then uncertain = true end
    end
    return nil
end

local function DescribeSealValue(value)
    if Fn.Hidden(value) then return "secret=true type=unavailable" end
    local kind = type(value)
    if kind == "string" or kind == "number" or kind == "boolean" then
        return "secret=false type=" .. kind .. " value=" .. tostring(value)
    end
    return "secret=false type=" .. kind
end

function Engine.SealDebug()
    sealFallback.debug = not sealFallback.debug
    Fn.Print("Seal debug cast logging " .. (sealFallback.debug and "enabled" or "disabled") .. "; last cast: " .. sealFallback.lastCast)
    if not (C_UnitAuras and C_UnitAuras.GetAuraDataByIndex) then
        Fn.Print("Player aura API unavailable.")
        return
    end
    for i = 1, 255 do
        local ok, aura = pcall(C_UnitAuras.GetAuraDataByIndex, "player", i, "HELPFUL")
        if not ok then Fn.Print("Aura " .. i .. ": read failed"); break end
        if Fn.Hidden(aura) then Fn.Print("Aura " .. i .. ": secret table"); break end
        if aura == nil then break end
        if type(aura) ~= "table" then Fn.Print("Aura " .. i .. ": unexpected type " .. type(aura)); break end
        Fn.Print("Aura " .. i .. " name: " .. DescribeSealValue(aura.name) .. "; spellId: " .. DescribeSealValue(aura.spellId))
        Fn.Print("Aura " .. i .. " icon: " .. DescribeSealValue(aura.icon) .. "; expirationTime: " .. DescribeSealValue(aura.expirationTime))
    end
end

-- Schedule a SINGLE C_Timer targeting the soonest active buff or MH/OH weapon
-- enchant expiration threshold (zero perpetual 1s polling tickers).
local function ScheduleNextExpiryTimer(db)
    CancelExpiryTimer()
    if not (C_Timer and C_Timer.NewTimer) or AurasCurrentlySecret() then
        return
    end
    local now = (GetTime and GetTime()) or 0
    if now <= 0 then
        return
    end
    local warnSec = (db and Fn.Num(db.expiringThreshold)) or 300
    local soonestDelay = nil

    local function consider(expTime)
        if not expTime or expTime <= now then
            return
        end
        local rem = expTime - now
        local delay = rem
        if rem > warnSec + 1 then
            delay = rem - warnSec
        end
        if delay >= 0.5 and (not soonestDelay or delay < soonestDelay) then
            soonestDelay = delay
        end
    end

    if C_UnitAuras and type(C_UnitAuras.GetAuraDataByIndex) == "function" then
        for i = 1, 40 do
            local ok, aura = pcall(C_UnitAuras.GetAuraDataByIndex, "player", i, "HELPFUL")
            if not ok or type(aura) ~= "table" then
                break
            end
            local exp = Fn.Num(aura.expirationTime)
            if exp and exp > now then
                consider(exp)
            end
        end
    end

    if type(_G.GetWeaponEnchantInfo) == "function" then
        local okW, hasMH, mhMs, _, _, hasOH, ohMs = pcall(_G.GetWeaponEnchantInfo)
        if okW then
            if not Fn.Hidden(hasMH) and hasMH then
                local ms = Fn.Num(mhMs)
                if ms and ms > 0 then
                    consider(now + (ms / 1000))
                end
            end
            if not Fn.Hidden(hasOH) and hasOH then
                local ms = Fn.Num(ohMs)
                if ms and ms > 0 then
                    consider(now + (ms / 1000))
                end
            end
        end
    end

    if soonestDelay then
        expiryTimer = C_Timer.NewTimer(soonestDelay + 0.25, function()
            expiryTimer = nil
            Engine.Refresh(false)
        end)
    end
end

function Engine.Compute()
    local sealVisible = Fn.PlayerClass() == "PALADIN" and Fn.DB().trackMissingSeal ~= false
        and ContentVisible(Fn.DB(), true)
    if ns.Display.RenderSeal then
        if sealVisible then
            local missing, expires, duration, name = MissingSeal()
            if missing ~= nil then
                if missing then
                    SetSealFallback(false)
                else
                    local now = SealNow()
                    if duration and duration > 0 then sealFallback.durations[name] = duration end
                    if expires and expires > now then
                        SetSealFallback(true, expires)
                    elseif not sealFallback.active then
                        SetSealFallback(true, now + (sealFallback.durations[name] or 30))
                    end
                end
                ns.Display.RenderSeal(missing)
            else
                local locked = InCombatLockdown and Fn.Readable(Fn.SafeCall(InCombatLockdown), "boolean")
                if locked then ns.Display.RenderSeal(not sealFallback.active) end
            end
        else
            ns.Display.RenderSeal(false)
        end
    end
    if State.testMode then
        CancelExpiryTimer()
        activeList = BuildPreviewList()
        if ns.Display.Render then
            ns.Display.Render(activeList)
        end
        return activeList
    end

    -- Preserve last known buff state when combat aura values are secret so
    -- active reminders never flicker into false "missing buff" alerts mid-fight.
    if AurasCurrentlySecret() and activeList then
        if not ContentVisible(Fn.DB()) and ns.Display.Render then
            ns.Display.Render(emptyDisplay)
        end
        return activeList
    end

    local db = Fn.DB()
    local char = Fn.CharDB()
    local out = computeOut
    wipe(out)

    if ContentVisible(db) then
        local pClass = Fn.PlayerClass()
        local ba = FBT.BuffAssignments
        local baManaged = (ba and ba.IsManagingBuffKey) or nil
        for i = 1, #Data.BUFFS do
            local def = Data.BUFFS[i]
            if db.categories[def.category] ~= false
                and Fn.IsBuffEnabled(def.key, def.defaultEnabled)
                and not Fn.IsBuffIgnored(def.key)
                and not snoozed[def.key]
                and not (baManaged and baManaged(def.key))
                and (not def.class or def.class == pClass) then
                local entry
                if def.kind == "elixir" then
                    local before = #out
                    EvaluateElixirs(def, db, out)
                    for k = #out, before + 1, -1 do
                        local e = out[k]
                        if e and e.key and (Fn.IsBuffIgnored(e.key) or snoozed[e.key]) then
                            table.remove(out, k)
                        end
                    end
                elseif def.kind then
                    entry = EvaluateSpecial(def, db, char)
                elseif def.groupBuff then
                    entry = EvaluateGroupBuff(def, def.castRanks, def.auraIDs, def.groupCast, db)
                else
                    entry = EvaluateSelfBuff(def, def.castRanks, def.auraIDs, db)
                end
                if entry and not Fn.IsBuffIgnored(entry.key) and not snoozed[entry.key] then
                    out[#out + 1] = entry
                end
            end
        end

        if db.showSpellUpgrade ~= false
            and spellUpgradeState.count > 0
            and not snoozed["spell_upgrade"]
            and not Fn.IsBuffIgnored("spell_upgrade") then
            out[#out + 1] = {
                key = "spell_upgrade",
                category = "utility",
                name = "Spell Upgrades Available",
                label = "RANK",
                icon = "Interface\\AddOns\\XiusXPRepTracker\\Media\\RankUp",
                state = "upgrade",
                stackCount = spellUpgradeState.count,
                upgradeCount = spellUpgradeState.count,
                action = {
                    kind = "callback",
                    onClick = spellUpgradeState.onClick,
                    label = "Open Spell Upgrade",
                },
            }
        end
    end

    if db.soundAlert and #out > lastAlertCount and _G.PlaySound and _G.SOUNDKIT then
        local kitKey = SOUND_KIT_KEYS[db.alertSound or "raidWarning"] or "RAID_WARNING"
        local soundID = _G.SOUNDKIT[kitKey] or _G.SOUNDKIT.RAID_WARNING
        if soundID then
            pcall(_G.PlaySound, soundID, "Master")
        end
    end
    lastAlertCount = #out
    activeList = out

    ScheduleNextExpiryTimer(db)

    if ns.Display.Render then
        ns.Display.Render(activeList)
    end
    return activeList
end

local EXTRA_EVENTS = {
    "GET_ITEM_INFO_RECEIVED",
    "PLAYER_ENTERING_WORLD",
    "PLAYER_REGEN_DISABLED",
    "PLAYER_REGEN_ENABLED",
    "PLAYER_DEAD",
    "PLAYER_ALIVE",
    "PLAYER_UNGHOST",
    "BAG_UPDATE_DELAYED",
    "PLAYER_LEVEL_UP",
    "UNIT_PET",
    "PET_BAR_UPDATE",
    "READY_CHECK",
    "READY_CHECK_FINISHED",
    "UPDATE_SHAPESHIFT_FORM",
    "PLAYER_UPDATE_RESTING",
    "UPDATE_INVENTORY_DURABILITY",
    "MINIMAP_UPDATE_TRACKING",
}

local function OnCoreBus()
    Engine.Refresh(false)
end

local function OnCoreCombatLeave()
    if ns.Display.OnLeaveCombat then
        ns.Display.OnLeaveCombat()
    end
    Engine.Refresh(true)
end

function Engine.SyncRuntimeEvents()
    local db = Fn.DB()
    local on = db and db.enabled ~= false
    local core = Fn.Core()
    if Engine.boundEnabled == on and Engine.boundCore == core and Engine.boundFrame == extraFrame then return end
    Engine.boundEnabled, Engine.boundCore, Engine.boundFrame = on, core, extraFrame
    if core and type(core.RegisterCallback) == "function" then
        if on then
            local cb = core.Callback or {}
            core:RegisterCallback(cb.PlayerAura or "XIUS_PLAYER_AURA_UPDATED", Engine, OnCoreBus)
            core:RegisterCallback(cb.GroupAura or "XIUS_GROUP_AURA_UPDATED", Engine, OnCoreBus)
            core:RegisterCallback(cb.Inventory or "XIUS_INVENTORY_UPDATED", Engine, OnCoreBus)
            core:RegisterCallback(cb.Gear or "XIUS_GEAR_UPDATED", Engine, OnCoreBus)
            core:RegisterCallback(cb.Spells or "XIUS_SPELLS_UPDATED", Engine, OnCoreBus)
            core:RegisterCallback(cb.Roster or "XIUS_ROSTER_UPDATED", Engine, OnCoreBus)
            core:RegisterCallback(cb.Zone or "XIUS_ZONE_UPDATED", Engine, OnCoreBus)
            core:RegisterCallback(cb.CombatEnter or "XIUS_COMBAT_ENTER", Engine, OnCoreBus)
            core:RegisterCallback(cb.CombatLeave or "XIUS_COMBAT_LEAVE", Engine, OnCoreCombatLeave)
        elseif type(core.UnregisterCallback) == "function" then
            local cb = core.Callback or {}
            core:UnregisterCallback(cb.PlayerAura or "XIUS_PLAYER_AURA_UPDATED", Engine)
            core:UnregisterCallback(cb.GroupAura or "XIUS_GROUP_AURA_UPDATED", Engine)
            core:UnregisterCallback(cb.Inventory or "XIUS_INVENTORY_UPDATED", Engine)
            core:UnregisterCallback(cb.Gear or "XIUS_GEAR_UPDATED", Engine)
            core:UnregisterCallback(cb.Spells or "XIUS_SPELLS_UPDATED", Engine)
            core:UnregisterCallback(cb.Roster or "XIUS_ROSTER_UPDATED", Engine)
            core:UnregisterCallback(cb.Zone or "XIUS_ZONE_UPDATED", Engine)
            core:UnregisterCallback(cb.CombatEnter or "XIUS_COMBAT_ENTER", Engine)
            core:UnregisterCallback(cb.CombatLeave or "XIUS_COMBAT_LEAVE", Engine)
        end
    end
    if extraFrame then
        if on then
            for i = 1, #EXTRA_EVENTS do
                local event = EXTRA_EVENTS[i]
                if event ~= "BAG_UPDATE_DELAYED" or not (core and core.RegisterCallback and Fn.Service("InventoryCache")) then
                    pcall(extraFrame.RegisterEvent, extraFrame, event)
                end
            end
            if extraFrame.RegisterUnitEvent then
                pcall(extraFrame.RegisterUnitEvent, extraFrame, "UNIT_SPELLCAST_SUCCEEDED", "player")
                if Fn.PlayerClass() == "PALADIN" or not (core and core.RegisterCallback and Fn.Service("AuraCache")) then
                    pcall(extraFrame.RegisterUnitEvent, extraFrame, "UNIT_AURA", "player")
                end
            else
                pcall(extraFrame.RegisterEvent, extraFrame, "UNIT_SPELLCAST_SUCCEEDED")
                if Fn.PlayerClass() == "PALADIN" or not (core and core.RegisterCallback and Fn.Service("AuraCache")) then
                    pcall(extraFrame.RegisterEvent, extraFrame, "UNIT_AURA")
                end
            end
        elseif extraFrame.UnregisterAllEvents then
            extraFrame:UnregisterAllEvents()
        end
    end
    if ns.Display and ns.Display.SyncCooldownEvents then
        ns.Display.SyncCooldownEvents(on)
    end
end

function Engine.Refresh(immediate)
    Engine.SyncRuntimeEvents()
    if immediate then
        refreshPending = false
        Engine.Compute()
        return
    end
    if refreshPending then
        return
    end
    refreshPending = true
    if C_Timer and C_Timer.After then
        local delay = 0.1
        if InCombatLockdown then
            local ok, locked = pcall(InCombatLockdown)
            if ok and locked then
                delay = 0.35
            end
        end
        C_Timer.After(delay, function()
            refreshPending = false
            Engine.Compute()
        end)
    else
        refreshPending = false
        Engine.Compute()
    end
end

function Engine.OnLoaded()
    if not extraFrame then
        extraFrame = CreateFrame("Frame")
        extraFrame:SetScript("OnEvent", function(_, event, unit, castGUID, rawSpellID)
            if event == "UNIT_AURA" then
                if Fn.Text(unit) ~= "player" then return end
            elseif event == "UNIT_SPELLCAST_SUCCEEDED" and unit ~= nil then
                local u = Fn.Text(unit)
                if u ~= "player" then
                    return
                end
            end
            if event == "UNIT_SPELLCAST_SUCCEEDED" then
                local spellID = Fn.Num(rawSpellID)
                local locked = InCombatLockdown and Fn.Readable(Fn.SafeCall(InCombatLockdown), "boolean")
                sealFallback.lastCast = "combat=" .. tostring(locked == true) .. " spellId: " .. DescribeSealValue(rawSpellID)
                if sealFallback.debug then Fn.Print("Player cast " .. sealFallback.lastCast) end
                if Fn.PlayerClass() == "PALADIN" and spellID then
                    local name = Fn.SpellName(spellID)
                    if sealCastIDs[spellID] or (name and (sealNames[name] or name:find("^Seal of "))) then
                        SetSealFallback(true, SealNow() + (name and sealFallback.durations[name] or 30))
                        if ns.Display.RenderSeal and Fn.DB().trackMissingSeal ~= false and ContentVisible(Fn.DB(), true) then
                            ns.Display.RenderSeal(false)
                        end
                    end
                end
                return
            end
            if event == "GET_ITEM_INFO_RECEIVED" then
                local id = Fn.Num(unit)
                if not id or not pendingFood[id] then return end
                pendingFood[id] = nil
                foodLevel = nil
            elseif event == "PLAYER_ENTERING_WORLD" then
                for k in pairs(snoozed) do
                    snoozed[k] = nil
                end
                Engine.Refresh(true)
                return
            elseif event == "UNIT_AURA" or event == "PLAYER_REGEN_DISABLED" or event == "PLAYER_REGEN_ENABLED" then
                if event == "PLAYER_REGEN_ENABLED" and ns.Display.OnLeaveCombat then
                    ns.Display.OnLeaveCombat()
                end
                Engine.Refresh(true)
                return
            elseif event == "PLAYER_DEAD" or event == "PLAYER_ALIVE" or event == "PLAYER_UNGHOST" then
                if event ~= "PLAYER_ALIVE" then SetSealFallback(false) end
                Engine.Refresh(true)
                return
            elseif event == "READY_CHECK" then
                readyCheckActive = true
            elseif event == "READY_CHECK_FINISHED" then
                readyCheckActive = false
            end
            Engine.Refresh(false)
        end)
    end
    if sealFallback.active then extraFrame:SetScript("OnUpdate", SealOnUpdate) end
    Engine.SyncRuntimeEvents()
end

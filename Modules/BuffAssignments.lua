--[[
    Xius Tracker — Buff Assignments Engine (PP Forever-style)
    Spec-aware Paladin blessing management (Kings, Might, Wisdom, Sanctuary),
    Priest/Druid/Mage raid buff assignments, throttled out-of-combat inspection,
    Camp Benefits & multi-Paladin conflict avoidance, and PLPWR / PPF addon sync.
]]

local addonName, FBT = ...
FBT.BuffAssignments = FBT.BuffAssignments or {}
local BA = FBT.BuffAssignments

local type = type
local pairs = pairs
local ipairs = ipairs
local next = next
local pcall = pcall
local tostring = tostring
local tonumber = tonumber
local floor = math.floor
local max = math.max
local min = math.min
local format = string.format
local lower = string.lower
local match = string.match
local gmatch = string.gmatch
local gsub = string.gsub
local find = string.find
local concat = table.concat
local sort = table.sort
local CreateFrame = CreateFrame
local GetTime = GetTime
local InCombatLockdown = InCombatLockdown

local BT = FBT.BuffTracker
local BTFn = BT and BT.Fn

---------------------------------------------------------------------------
-- Constants & Spell Catalog (WoW: Forever)
---------------------------------------------------------------------------

BA.CLASS_ORDER = {
    "WARRIOR", "ROGUE", "PRIEST", "DRUID", "PALADIN",
    "HUNTER", "MAGE", "WARLOCK", "SHAMAN",
}

BA.CLASS_META = {
    WARRIOR = { name = "Warrior", hex = "C69B6D", r = 0.78, g = 0.61, b = 0.43, ppIdx = 1, icon = 626008 },
    ROGUE   = { name = "Rogue",   hex = "FFF468", r = 1.00, g = 0.96, b = 0.41, ppIdx = 2, icon = 626005 },
    PRIEST  = { name = "Priest",  hex = "FFFFFF", r = 1.00, g = 1.00, b = 1.00, ppIdx = 3, icon = 626004 },
    DRUID   = { name = "Druid",   hex = "FF7C0A", r = 1.00, g = 0.49, b = 0.04, ppIdx = 4, icon = 625999 },
    PALADIN = { name = "Paladin", hex = "F48CBA", r = 0.96, g = 0.55, b = 0.73, ppIdx = 5, icon = 626003 },
    HUNTER  = { name = "Hunter",  hex = "AAD372", r = 0.67, g = 0.83, b = 0.45, ppIdx = 6, icon = 626000 },
    MAGE    = { name = "Mage",    hex = "3FC7EB", r = 0.25, g = 0.78, b = 0.92, ppIdx = 7, icon = 626001 },
    WARLOCK = { name = "Warlock", hex = "8788EE", r = 0.53, g = 0.53, b = 0.93, ppIdx = 8, icon = 626007 },
    SHAMAN  = { name = "Shaman",  hex = "0070DD", r = 0.00, g = 0.44, b = 0.87, ppIdx = 9, icon = 626006 },
}

BA.PP_CLASS_BY_IDX = {}
for cls, meta in pairs(BA.CLASS_META) do
    BA.PP_CLASS_BY_IDX[meta.ppIdx] = cls
end

-- Ranks ordered highest -> lowest with { spellID, reqLevel } for automatic downranking
BA.BLESSINGS = {
    might = {
        key = "might", label = "Blessing of Might", short = "Might", ppIdx = 2, icon = 135906,
        single = { { 25291, 60 }, { 19838, 52 }, { 19837, 42 }, { 19836, 32 }, { 19835, 22 }, { 19834, 12 }, { 19740, 4 } },
        greater = { { 25916, 60, 21177 }, { 25782, 52, 21177 } },
        auras = { [25291]=true,[19838]=true,[19837]=true,[19836]=true,[19835]=true,[19834]=true,[19740]=true,[25916]=true,[25782]=true },
    },
    wisdom = {
        key = "wisdom", label = "Blessing of Wisdom", short = "Wisdom", ppIdx = 1, icon = 135970,
        single = { { 25290, 60 }, { 19854, 54 }, { 19853, 44 }, { 19852, 34 }, { 19850, 24 }, { 19742, 14 } },
        greater = { { 25918, 60, 21177 }, { 25894, 54, 21177 } },
        auras = { [25290]=true,[19854]=true,[19853]=true,[19852]=true,[19850]=true,[19742]=true,[25918]=true,[25894]=true },
    },
    kings = {
        key = "kings", label = "Blessing of Kings", short = "Kings", ppIdx = 5, icon = 135995,
        single = { { 20217, 20 } },
        greater = { { 25898, 60, 21177 } },
        auras = { [20217]=true,[25898]=true },
    },
    sanctuary = {
        key = "sanctuary", label = "Blessing of Sanctuary", short = "Sanc", ppIdx = 6, icon = 136051,
        single = { { 20914, 60 }, { 20913, 50 }, { 20912, 40 }, { 20911, 30 } },
        greater = { { 25899, 60, 21177 } },
        auras = { [20914]=true,[20913]=true,[20912]=true,[20911]=true,[25899]=true },
    },
}

BA.BLESSING_ORDER = { "none", "kings", "might", "wisdom", "sanctuary" }
BA.PP_BLESSING_BY_IDX = { [0] = "none", [1] = "wisdom", [2] = "might", [5] = "kings", [6] = "sanctuary" }

BA.ALL_BLESSING_FAMILY = {}
BA.BLESSING_FAMILY_BY_NAME = {}
for bKey, bDef in pairs(BA.BLESSINGS) do
    for spellID in pairs(bDef.auras) do
        BA.ALL_BLESSING_FAMILY[spellID] = bKey
    end
    if bDef.label then
        BA.BLESSING_FAMILY_BY_NAME[bDef.label] = bKey
        BA.BLESSING_FAMILY_BY_NAME["Greater " .. bDef.label] = bKey
    end
end

BA.PALADIN_AURAS = {
    devotion      = { key = "devotion",      label = "Devotion Aura",          ppIdx = 1, icon = 135893, ranks = { 10293, 10292, 1032, 10291, 643, 10290, 465 } },
    retribution   = { key = "retribution",   label = "Retribution Aura",       ppIdx = 2, icon = 135873, ranks = { 10301, 10300, 10299, 10298, 7294 } },
    concentration = { key = "concentration", label = "Concentration Aura",     ppIdx = 3, icon = 135933, ranks = { 19746 } },
    shadow        = { key = "shadow",        label = "Shadow Resistance Aura", ppIdx = 4, icon = 136192, ranks = { 19896, 19895, 19876 } },
    frost         = { key = "frost",         label = "Frost Resistance Aura",  ppIdx = 5, icon = 135865, ranks = { 19898, 19897, 19888 } },
    fire          = { key = "fire",          label = "Fire Resistance Aura",   ppIdx = 6, icon = 135824, ranks = { 19900, 19899, 19891 } },
    sanctity      = { key = "sanctity",      label = "Sanctity Aura",          ppIdx = 7, icon = 135934, ranks = { 20218 } },
}
BA.PP_AURA_BY_IDX = { [0] = "none", [1] = "devotion", [2] = "retribution", [3] = "concentration", [4] = "shadow", [5] = "frost", [6] = "fire", [7] = "sanctity" }
BA.RIGHTEOUS_FURY_SPELL = 25780

BA.CLASS_BUFFS = {
    PRIEST = {
        fortitude = {
            key = "fortitude", label = "Power Word: Fortitude", short = "Fort", icon = 135987,
            single = { { 10938, 60 }, { 10937, 48 }, { 2791, 36 }, { 1245, 24 }, { 1244, 12 }, { 1243, 1 } },
            greater = { { 21564, 60, 17029 }, { 21562, 48, 17028 } },
            auras = { [10938]=true,[10937]=true,[2791]=true,[1245]=true,[1244]=true,[1243]=true,[21564]=true,[21562]=true },
        },
        spirit = {
            key = "spirit", label = "Divine Spirit", short = "Spirit", icon = 135898,
            single = { { 27841, 60 }, { 14819, 50 }, { 14818, 40 }, { 14752, 30 } },
            greater = { { 27681, 60, 17029 } },
            auras = { [27841]=true,[14819]=true,[14818]=true,[14752]=true,[27681]=true },
        },
        shadowProtection = {
            key = "shadowProtection", label = "Shadow Protection", short = "Shadow", icon = 136121,
            single = { { 10958, 56 }, { 10957, 42 }, { 976, 30 } },
            greater = { { 27683, 56, 17029 } },
            auras = { [10958]=true,[10957]=true,[976]=true,[27683]=true },
        },
    },
    DRUID = {
        motw = {
            key = "motw", label = "Mark of the Wild", short = "MotW", icon = 136078,
            single = { { 9885, 60 }, { 9884, 50 }, { 8907, 40 }, { 5234, 30 }, { 6756, 20 }, { 5232, 10 }, { 1126, 1 } },
            greater = { { 21850, 60, 17026 }, { 21849, 50, 17021 } },
            auras = { [9885]=true,[9884]=true,[8907]=true,[5234]=true,[6756]=true,[5232]=true,[1126]=true,[21850]=true,[21849]=true },
        },
        thorns = {
            key = "thorns", label = "Thorns", short = "Thorns", icon = 136104,
            single = { { 9910, 54 }, { 9756, 44 }, { 8914, 34 }, { 1075, 24 }, { 782, 14 }, { 467, 6 } },
            greater = {},
            auras = { [9910]=true,[9756]=true,[8914]=true,[1075]=true,[782]=true,[467]=true },
            tanksDefault = true,
        },
    },
    MAGE = {
        intellect = {
            key = "intellect", label = "Arcane Intellect", short = "Int", icon = 135932,
            single = { { 10157, 56 }, { 10156, 42 }, { 1461, 28 }, { 1460, 14 }, { 1459, 1 } },
            greater = { { 23028, 56, 17020 } },
            auras = { [10157]=true,[10156]=true,[1461]=true,[1460]=true,[1459]=true,[23028]=true },
        },
    },
}

-- Dominant talent tree index -> role ("TANK" | "HEALER" | "MELEE" | "CASTER")
local TREE_ROLES = {
    WARRIOR = { [1] = "MELEE",  [2] = "MELEE",  [3] = "TANK"   },
    PALADIN = { [1] = "HEALER", [2] = "TANK",   [3] = "MELEE"  },
    DRUID   = { [1] = "CASTER", [2] = "TANK",   [3] = "HEALER" },
    PRIEST  = { [1] = "HEALER", [2] = "HEALER", [3] = "CASTER" },
    SHAMAN  = { [1] = "CASTER", [2] = "MELEE",  [3] = "HEALER" },
    ROGUE   = { [1] = "MELEE",  [2] = "MELEE",  [3] = "MELEE"  },
    HUNTER  = { [1] = "MELEE",  [2] = "MELEE",  [3] = "MELEE"  },
    MAGE    = { [1] = "CASTER", [2] = "CASTER", [3] = "CASTER" },
    WARLOCK = { [1] = "CASTER", [2] = "CASTER", [3] = "CASTER" },
}

local DEFAULT_CLASS_ROLE = {
    WARRIOR = "TANK",
    ROGUE   = "MELEE",
    HUNTER  = "MELEE",
    PALADIN = "HEALER",
    PRIEST  = "HEALER",
    DRUID   = "HEALER",
    SHAMAN  = "HEALER",
    MAGE    = "CASTER",
    WARLOCK = "CASTER",
}

-- Spec-aware blessing priority orders
BA.DEFAULT_PRIORITIES = {
    TANK   = { "kings", "sanctuary", "might", "wisdom" },
    MELEE  = { "might", "kings", "wisdom", "sanctuary" },
    HEALER = { "wisdom", "kings", "sanctuary", "might" },
    CASTER = { "wisdom", "kings", "sanctuary", "might" },
}

BA.DEFAULTS = {
    enabled = true,
    showBuffBar = true,
    paladinOnly = true,
    hideEmptyClasses = true,
    lockBar = false,
    barOrientation = "VERTICAL",
    barScale = 1.0,
    gridScale = 1.0,
    freeAssignment = true,
    selfFirst = true,
    autoRighteousFury = false,
    forceOverwrite = false,
    refreshThreshold = 60, -- seconds (5..300)
    greaterMinTargets = 2,
    campBenefitsAware = true,
    socialBuffing = false,
    socialSkipPvP = true,
    socialSkipMounted = true,
    socialOnlyOpenWorld = true,
    barPos = { "CENTER", "CENTER", -220, 120 },
    gridPos = { "CENTER", "CENTER", 0, 40 },
}

local MANAGED_TRACKER_KEYS = {
    PALADIN = { paladinBlessing = true, paladinAura = true },
    DRUID   = { motw = true, thorns = true },
    PRIEST  = { fortitude = true, spirit = true, shadowProtection = true },
    MAGE    = { intellect = true },
}

BA.CHAR_DEFAULTS = {
    classAssignments = {},  -- [casterName][classToken] = buffKey
    playerOverrides = {},   -- [casterName][playerName] = buffKey
    auraAssignments = {},   -- [casterName] = auraKey
    thornsTargets = {},     -- [playerName] = true
    tanks = {},             -- [playerName] = true
}

BA.State = {
    roster = {},            -- array of unit entries
    byName = {},            -- [shortName] = entry
    byClass = {},           -- [classToken] = array of entries
    casters = {},           -- [shortName] = { name, class, unit }
    specs = {},             -- [guid] = { role, treeName, inspectedAt }
    inspectQueue = {},      -- array of unit tokens waiting for NotifyInspect
    inspectingGUID = nil,
    inspectRequestedAt = 0,
    campSkip = {},          -- { kings = bool, might = bool, wisdom = bool }
    nextAction = nil,       -- { spellID, spellName, unit, label, reason, icon }
    summary = {},           -- [classToken] = { assigned, missing, total, minRem, state, castSpellName, castUnit, icon }
    selfAura = nil,         -- { key, icon, label, active, spellName }
    selfRFRem = nil,
    selfBlessRem = nil,
    syncReady = false,
    loaded = false,
}

local State = BA.State
local PREFIX_PP = "PLPWR"
local PREFIX_PPF = "PPF"

---------------------------------------------------------------------------
-- Secret-Safe Helpers & SavedVariables
---------------------------------------------------------------------------

local function IsHidden(val)
    if BTFn and BTFn.Hidden then
        return BTFn.Hidden(val)
    end
    if issecretvalue then
        local ok, s = pcall(issecretvalue, val)
        if ok and s then return true end
    end
    return false
end

local function SafeNum(val)
    if IsHidden(val) or type(val) ~= "number" then
        return nil
    end
    return val
end

local function SafeStr(val)
    if IsHidden(val) or type(val) ~= "string" or val == "" then
        return nil
    end
    return val
end

local function SafeCall(fn, ...)
    if type(fn) ~= "function" then
        return nil
    end
    local ok, a, b, c, d = pcall(fn, ...)
    if not ok then
        return nil
    end
    return a, b, c, d
end

function BA.InLockdown()
    if not InCombatLockdown then
        return false
    end
    local ok, locked = pcall(InCombatLockdown)
    if not ok or IsHidden(locked) then
        return true
    end
    return locked == true
end

function BA.ShortName(name)
    name = SafeStr(name)
    if not name then
        return nil
    end
    return match(name, "^([^%-]+)") or name
end

function BA.PlayerName()
    local n = SafeCall(_G.UnitName, "player")
    return (n and BA.ShortName(n)) or "Player"
end

function BA.PlayerClass()
    local _, cls = SafeCall(_G.UnitClass, "player")
    return SafeStr(cls) or ""
end

function BA.IsActiveForPlayer()
    local db = BA.DB()
    if db.enabled == false or db.showBuffBar == false then
        return false
    end
    local cls = BA.PlayerClass()
    if cls == "PALADIN" then
        return true
    end
    if db.paladinOnly ~= false then
        return false
    end
    return BA.CLASS_BUFFS[cls] ~= nil
end

function BA.CanOpenGrid()
    if BA.PlayerClass() == "PALADIN" then
        return true
    end
    local inRaid = _G.IsInRaid and SafeCall(_G.IsInRaid) == true
    if inRaid then
        if _G.UnitIsGroupLeader and SafeCall(_G.UnitIsGroupLeader, "player") == true then
            return true
        end
        if _G.UnitIsGroupAssistant and SafeCall(_G.UnitIsGroupAssistant, "player") == true then
            return true
        end
    end
    return false
end

function BA.IsManagingBuffKey(buffKey)
    if type(buffKey) ~= "string" or not BA.IsActiveForPlayer() then
        return false
    end
    local cls = BA.PlayerClass()
    local map = MANAGED_TRACKER_KEYS[cls]
    if map and map[buffKey] then
        return true
    end
    if cls == "PALADIN" and buffKey == "righteousFury" and BA.DB().autoRighteousFury == true then
        return true
    end
    return false
end

function BA.Print(msg)
    if DEFAULT_CHAT_FRAME and DEFAULT_CHAT_FRAME.AddMessage then
        DEFAULT_CHAT_FRAME:AddMessage("|cffFFD100[Xius Buff Assignments]|r " .. tostring(msg or ""))
    end
end

local function CopyDefaults(src, dst)
    if type(src) ~= "table" then
        return dst
    end
    dst = type(dst) == "table" and dst or {}
    for k, v in pairs(src) do
        if type(v) == "table" then
            dst[k] = CopyDefaults(v, dst[k])
        elseif dst[k] == nil then
            dst[k] = v
        end
    end
    return dst
end

function BA.DB()
    if type(_G.XiusXPRepTrackerDB) ~= "table" then
        _G.XiusXPRepTrackerDB = {}
    end
    if type(_G.XiusXPRepTrackerDB.buffAssignments) ~= "table" then
        _G.XiusXPRepTrackerDB.buffAssignments = {}
    end
    local db = _G.XiusXPRepTrackerDB.buffAssignments
    -- Migrate legacy single uiScale into barScale / gridScale once
    if type(db.uiScale) == "number" then
        if db.barScale == nil then db.barScale = db.uiScale end
        if db.gridScale == nil then db.gridScale = db.uiScale end
        db.uiScale = nil
    end
    CopyDefaults(BA.DEFAULTS, db)
    if not db.paladinOnlyDefaulted then
        db.paladinOnly = true
        db.paladinOnlyDefaulted = true
    end
    if db.barOrientation ~= "VERTICAL" and db.barOrientation ~= "HORIZONTAL" then
        db.barOrientation = "VERTICAL"
    end
    -- Clean stale removed-spell keys silently
    db.salvationEnabled = nil
    return db
end

function BA.CharDB()
    if type(_G.XiusXPRepTrackerCharDB) ~= "table" then
        _G.XiusXPRepTrackerCharDB = {}
    end
    if type(_G.XiusXPRepTrackerCharDB.buffAssignments) ~= "table" then
        _G.XiusXPRepTrackerCharDB.buffAssignments = {}
    end
    local cdb = _G.XiusXPRepTrackerCharDB.buffAssignments
    CopyDefaults(BA.CHAR_DEFAULTS, cdb)
    cdb.salvationActive = nil
    if type(cdb.classAssignments) == "table" then
        for _, cmap in pairs(cdb.classAssignments) do
            if type(cmap) == "table" then
                for cls, bKey in pairs(cmap) do
                    if bKey ~= "none" and not BA.BLESSINGS[bKey] then
                        cmap[cls] = "none"
                    end
                end
            end
        end
    end
    if type(cdb.playerOverrides) == "table" then
        for _, pmap in pairs(cdb.playerOverrides) do
            if type(pmap) == "table" then
                for pName, bKey in pairs(pmap) do
                    if not BA.BLESSINGS[bKey] then
                        pmap[pName] = nil
                    end
                end
            end
        end
    end
    return cdb
end

---------------------------------------------------------------------------
-- Spell & Item Helpers (with automatic level-based downranking)
---------------------------------------------------------------------------

function BA.SpellName(spellID)
    spellID = SafeNum(spellID)
    if not spellID then
        return nil
    end
    if C_Spell and C_Spell.GetSpellName then
        return SafeStr(SafeCall(C_Spell.GetSpellName, spellID))
    end
    if C_Spell and C_Spell.GetSpellInfo then
        local info = SafeCall(C_Spell.GetSpellInfo, spellID)
        if type(info) == "table" and not IsHidden(info) then
            return SafeStr(info.name)
        end
    end
    return nil
end

function BA.SpellKnown(spellID)
    spellID = SafeNum(spellID)
    if not spellID then
        return false
    end
    if BTFn and BTFn.Service then
        local sc = BTFn.Service("SpellCache")
        if sc and sc.GetSpell and sc:GetSpell(spellID) then
            return true
        end
    end
    if C_SpellBook and C_SpellBook.IsSpellKnown then
        local ok, known = pcall(C_SpellBook.IsSpellKnown, spellID)
        if ok and not IsHidden(known) and known == true then
            return true
        end
    end
    if _G.IsPlayerSpell then
        local ok, known = pcall(_G.IsPlayerSpell, spellID)
        if ok and not IsHidden(known) and known == true then
            return true
        end
    end
    return false
end

function BA.ItemCount(itemID)
    itemID = SafeNum(itemID)
    if not itemID then
        return 0
    end
    if C_Item and C_Item.GetItemCount then
        local c = SafeNum(SafeCall(C_Item.GetItemCount, itemID))
        if c then return c end
    end
    return 0
end

function BA.PickRankForLevel(ranks, targetLevel)
    if type(ranks) ~= "table" then
        return nil
    end
    local tLvl = SafeNum(targetLevel) or 60
    local fallback = nil
    for i = 1, #ranks do
        local entry = ranks[i]
        local sid = type(entry) == "table" and entry[1] or entry
        local req = type(entry) == "table" and (entry[2] or 1) or 1
        if BA.SpellKnown(sid) then
            fallback = sid
            -- Classic 10-level downrank rule
            if tLvl >= (req - 10) then
                return sid
            end
        end
    end
    return fallback
end

function BA.PickGreaterSpell(greaterRanks)
    if type(greaterRanks) ~= "table" then
        return nil
    end
    for i = 1, #greaterRanks do
        local entry = greaterRanks[i]
        local sid = entry[1]
        local reagent = entry[3]
        if BA.SpellKnown(sid) then
            if not reagent or BA.ItemCount(reagent) > 0 then
                return sid
            end
        end
    end
    return nil
end

function BA.KnownBlessings()
    local list = {}
    for _, key in ipairs(BA.BLESSING_ORDER) do
        if key ~= "none" then
            local def = BA.BLESSINGS[key]
            if def and BA.PickRankForLevel(def.single, 60) then
                list[#list + 1] = key
            end
        end
    end
    return list
end

local AURA_CYCLE_ORDER = { "devotion", "retribution", "concentration", "shadow", "frost", "fire", "sanctity" }

function BA.KnownAuras()
    local list = {}
    for _, key in ipairs(AURA_CYCLE_ORDER) do
        local def = BA.PALADIN_AURAS[key]
        if def and BA.PickRankForLevel(def.ranks, 60) then
            list[#list + 1] = key
        end
    end
    return list
end

---------------------------------------------------------------------------
-- Camp Benefits Conflict Detection (Per-Unit, C_TooltipInfo + Scan Token)
---------------------------------------------------------------------------

local CAMP_BENEFIT_SPELL = 1229741
local CAMP_ITEMS = {
    { family = "kings",  id = 279967, name = "Fish Bowl" },
    { family = "kings",  id = 279965, name = "Fishing Rack" },
    { family = "kings",  id = 279966, name = "Fishing Hut" },
    { family = "might",  id = 279960, name = "Lodestone" },
    { family = "might",  id = 279948, name = "Rock Garden" },
    { family = "might",  id = 279952, name = "Molten Foundry" },
    { family = "wisdom", id = 279956, name = "Mana Well" },
    { family = "wisdom", id = 279970, name = "Fermenter" },
    { family = "wisdom", id = 279990, name = "Alchemy Laboratory" },
    -- Non-blessing camp buffs: recognized to confirm readability without triggering blessing skips
    { family = false,    id = 279976, name = "Enchanted Lute" },
    { family = false,    id = 279944, name = "Sharpening Wheel" },
    { family = false,    id = 279962, name = "Incense Candle" },
    { family = false,    id = 279978, name = "Camp Tent" },
    { family = false,    id = 279979, name = "Camp Chair" },
    { family = false,    id = 279972, name = "Faction Banner" },
    { family = false,    id = 279973, name = "Faction Banner" },
    { family = false,    id = 279968, name = "First Aid Kit" },
}
local CAMP_EMPTY = { kings = false, might = false, wisdom = false }
local campScanToken = 0
local campCacheToken = 0
local campUnitCache = {}

local function ResolveCampItemNames()
    for i = 1, #CAMP_ITEMS do
        local item = CAMP_ITEMS[i]
        if not item.localized then
            local nm = (C_Item and C_Item.GetItemNameByID and SafeStr(SafeCall(C_Item.GetItemNameByID, item.id)))
                or (_G.GetItemInfo and SafeStr(SafeCall(_G.GetItemInfo, item.id)))
            if nm then
                item.localized = nm
            end
        end
    end
end

local function ParseCampTooltipLines(data)
    if type(data) ~= "table" or IsHidden(data) then
        return nil
    end
    local lines = data.lines
    if type(lines) ~= "table" or IsHidden(lines) then
        return nil
    end
    local skip = { kings = false, might = false, wisdom = false }
    local readable = false
    for i = 1, #lines do
        local line = lines[i]
        if type(line) ~= "table" or IsHidden(line) then
            return nil
        end
        for f = 1, 2 do
            local raw = (f == 1) and line.leftText or line.rightText
            if IsHidden(raw) then
                return nil
            end
            if type(raw) == "string" and raw ~= "" then
                local clean = gsub(gsub(gsub(raw, "|c%x%x%x%x%x%x%x%x", ""), "|r", ""), "|H.-|h(.-)|h", "%1")
                for part in gmatch(clean, "[^\n]+") do
                    local label = match(part, "^%s*(.-)%s*:")
                    if label and label ~= "" then
                        for k = 1, #CAMP_ITEMS do
                            local item = CAMP_ITEMS[k]
                            if label == item.name or (item.localized and label == item.localized) then
                                readable = true
                                if item.family then
                                    skip[item.family] = true
                                end
                                break
                            end
                        end
                    end
                end
            end
        end
    end
    if readable then
        return skip
    end
    return nil
end

local function GetUnitCampSkip(unit)
    if not unit or not BA.DB().campBenefitsAware then
        return CAMP_EMPTY
    end
    if InCombatLockdown and InCombatLockdown() then
        return CAMP_EMPTY
    end
    if campCacheToken ~= campScanToken then
        for k in pairs(campUnitCache) do
            campUnitCache[k] = nil
        end
        campCacheToken = campScanToken
    end
    local cached = campUnitCache[unit]
    if cached ~= nil then
        return cached
    end
    if not (C_UnitAuras and C_UnitAuras.GetAuraDataByIndex) then
        campUnitCache[unit] = CAMP_EMPTY
        return CAMP_EMPTY
    end
    local foundIndex, foundInstanceID
    for i = 1, 40 do
        local aura = SafeCall(C_UnitAuras.GetAuraDataByIndex, unit, i, "HELPFUL")
        if not aura then
            break
        end
        if type(aura) == "table" and not IsHidden(aura) then
            local sid = SafeNum(aura.spellId)
            local nm = SafeStr(aura.name)
            if sid == CAMP_BENEFIT_SPELL or nm == "Camp Benefits" then
                foundIndex = i
                foundInstanceID = SafeNum(aura.auraInstanceID)
                break
            end
        end
    end
    if not foundIndex then
        campUnitCache[unit] = CAMP_EMPTY
        return CAMP_EMPTY
    end
    ResolveCampItemNames()
    local data
    if C_TooltipInfo and C_TooltipInfo.GetUnitBuff then
        data = SafeCall(C_TooltipInfo.GetUnitBuff, unit, foundIndex)
    elseif foundInstanceID and C_TooltipInfo and C_TooltipInfo.GetUnitBuffByAuraInstanceID then
        data = SafeCall(C_TooltipInfo.GetUnitBuffByAuraInstanceID, unit, foundInstanceID)
    end
    local parsed = ParseCampTooltipLines(data)
    local result = parsed or CAMP_EMPTY
    campUnitCache[unit] = result
    return result
end

local function ReadCampBenefitsTooltip()
    campScanToken = campScanToken + 1
    local playerSkip = GetUnitCampSkip("player")
    local skip = State.campSkip
    skip.kings = playerSkip.kings and true or false
    skip.might = playerSkip.might and true or false
    skip.wisdom = playerSkip.wisdom and true or false
    return skip
end

---------------------------------------------------------------------------
-- Unit Aura Scanning (Other-Paladin & Duration Aware)
---------------------------------------------------------------------------

local function EnsureBlessingNameIndex()
    for bKey, bDef in pairs(BA.BLESSINGS) do
        if bDef.label then
            BA.BLESSING_FAMILY_BY_NAME[bDef.label] = bKey
            BA.BLESSING_FAMILY_BY_NAME["Greater " .. bDef.label] = bKey
        end
        for spellID in pairs(bDef.auras) do
            local nm = BA.SpellName(spellID)
            if nm and nm ~= "" then
                BA.BLESSING_FAMILY_BY_NAME[nm] = bKey
            end
        end
    end
end

local evaluated, evaluation = {}, 0
local function InvalidateUnitEval(unit)
    if unit then
        evaluated[unit] = nil
    else
        for k in pairs(evaluated) do
            evaluated[k] = nil
        end
    end
end

local function ScanUnitBuffs(unit)
    local result = evaluated[unit]
    if result and result.evaluation == evaluation then return result end
    local hasDirectAPI = (C_UnitAuras and type(C_UnitAuras.GetAuraDataByIndex) == "function")
    local list = nil
    if not hasDirectAPI and State.auraCache and State.auraCache.GetUnitSnapshot then
        local snap = State.auraCache:GetUnitSnapshot(unit)
        list = (snap and type(snap.auras) == "table" and #snap.auras > 0) and snap.auras or nil
    end
    if not result then
        result = { bySpell = {}, byName = {}, blessings = {}, pool = {}, restricted = false }
        evaluated[unit] = result
    end
    result.evaluation = evaluation
    result.restricted = false
    for id in pairs(result.bySpell) do result.bySpell[id] = nil end
    for nm in pairs(result.byName) do result.byName[nm] = nil end
    for key in pairs(result.blessings) do result.blessings[key] = nil end

    if C_Secrets and type(C_Secrets.ShouldAurasBeSecret) == "function" then
        local okS, sec = pcall(C_Secrets.ShouldAurasBeSecret)
        if okS and sec == true then
            result.restricted = true
        end
    end

    if not list and not hasDirectAPI then
        return result
    end
    local now = GetTime and GetTime() or 0
    local limit = list and #list or 40
    for i = 1, limit do
        local aura = list and list[i] or SafeCall(C_UnitAuras.GetAuraDataByIndex, unit, i, "HELPFUL")
        if aura == nil then
            break
        end
        if IsHidden(aura) then
            result.restricted = true
        elseif type(aura) == "table" then
            local rawSid = aura.spellId
            local rawName = aura.name
            if IsHidden(rawSid) or IsHidden(rawName) then
                result.restricted = true
            end
            local sid = SafeNum(rawSid)
            local aName = SafeStr(rawName)
            local exp = SafeNum(aura.expirationTime) or 0
            local rem = (exp > 0) and max(0, exp - now) or 3600
            local src = SafeStr(aura.sourceUnit)
            local isMine = (src == "player")
            local isOther = (src ~= nil and src ~= "" and src ~= "player")
            if sid then
                result.bySpell[sid] = rem
            end
            if aName then
                local prevRem = result.byName[aName]
                if not prevRem or rem > prevRem then
                    result.byName[aName] = rem
                end
            end
            local fam = (sid and BA.ALL_BLESSING_FAMILY[sid]) or (aName and BA.BLESSING_FAMILY_BY_NAME[aName]) or nil
            if fam then
                local prev = result.blessings[fam]
                if not prev or rem >= (prev.rem or 0) then
                    local entry = result.pool[fam] or {}
                    entry.rem, entry.sourceUnit, entry.isMine, entry.isOther, entry.spellID = rem, src, isMine, isOther, sid
                    result.pool[fam], result.blessings[fam] = entry, entry
                end
            end
        end
    end
    return result
end

---------------------------------------------------------------------------
-- Roster, Tank Detection & Throttled Out-of-Combat Spec Inspection
---------------------------------------------------------------------------

function BA.IsTankUnit(unit, shortName)
    local cdb = BA.CharDB()
    if shortName and cdb.tanks[shortName] ~= nil then
        return cdb.tanks[shortName] == true
    end
    if _G.GetPartyAssignment then
        local mt = SafeCall(_G.GetPartyAssignment, "MAINTANK", unit)
        if mt == true then
            return true
        end
    end
    if _G.UnitGroupRolesAssigned then
        local role = SafeStr(SafeCall(_G.UnitGroupRolesAssigned, unit))
        if role == "TANK" then
            return true
        end
    end
    local guid = SafeStr(SafeCall(_G.UnitGUID, unit))
    local sp = guid and State.specs[guid]
    if sp and sp.role == "TANK" then
        return true
    end
    return false
end

function BA.GetUnitRole(unit, classToken, guid, shortName)
    if BA.IsTankUnit(unit, shortName) then
        return "TANK"
    end
    if guid and State.specs[guid] and State.specs[guid].role then
        return State.specs[guid].role
    end
    if _G.UnitGroupRolesAssigned then
        local role = SafeStr(SafeCall(_G.UnitGroupRolesAssigned, unit))
        if role == "HEALER" then
            return "HEALER"
        elseif role == "DAMAGER" then
            if classToken == "WARRIOR" or classToken == "ROGUE" or classToken == "HUNTER" or classToken == "PALADIN" then
                return "MELEE"
            end
            return "CASTER"
        end
    end
    return DEFAULT_CLASS_ROLE[classToken] or "CASTER"
end

function BA.CanEditAssignments(targetCaster)
    local db = BA.DB()
    if db.freeAssignment ~= false then
        return true
    end
    if targetCaster and targetCaster == BA.PlayerName() then
        return true
    end
    local inInst = SafeCall(_G.IsInInstance)
    if not inInst then
        return true
    end
    if _G.UnitIsGroupLeader and SafeCall(_G.UnitIsGroupLeader, "player") == true then
        return true
    end
    if _G.UnitIsGroupAssistant and SafeCall(_G.UnitIsGroupAssistant, "player") == true then
        return true
    end
    return false
end

function BA.RefreshRoster()
    local roster = {}
    local byName = {}
    local byClass = {}
    local casters = {}
    local queue = {}
    local now = GetTime and GetTime() or 0

    local function AddUnit(unit)
        if not SafeCall(_G.UnitExists, unit) then
            return
        end
        local rawName = SafeCall(_G.UnitName, unit)
        local name = rawName and BA.ShortName(rawName) or nil
        if not name or byName[name] then
            return
        end
        local _, cls = SafeCall(_G.UnitClass, unit)
        cls = SafeStr(cls) or "WARRIOR"
        local guid = SafeStr(SafeCall(_G.UnitGUID, unit))
        local lvl = SafeNum(SafeCall(_G.UnitLevel, unit)) or 60
        local online = SafeCall(_G.UnitIsConnected, unit) ~= false
        local dead = SafeCall(_G.UnitIsDeadOrGhost, unit) == true
        local isTank = BA.IsTankUnit(unit, name)
        local role = BA.GetUnitRole(unit, cls, guid, name)

        local entry = {
            unit = unit,
            name = name,
            class = cls,
            guid = guid,
            level = lvl,
            online = online,
            dead = dead,
            isTank = isTank,
            role = role,
        }
        roster[#roster + 1] = entry
        byName[name] = entry
        byClass[cls] = byClass[cls] or {}
        byClass[cls][#byClass[cls] + 1] = entry

        if cls == "PALADIN" then
            casters[name] = entry
        end

        if guid and unit ~= "player" and online and not dead then
            local sp = State.specs[guid]
            if not sp or (now - (sp.inspectedAt or 0)) > 600 then
                queue[#queue + 1] = unit
            end
        end
    end

    AddUnit("player")
    local inRaid = _G.IsInRaid and SafeCall(_G.IsInRaid) == true
    if inRaid then
        local n = SafeNum(SafeCall(_G.GetNumGroupMembers)) or 0
        for i = 1, n do
            AddUnit("raid" .. i)
        end
    else
        local n = SafeNum(SafeCall(_G.GetNumSubgroupMembers)) or 0
        for i = 1, n do
            AddUnit("party" .. i)
        end
    end

    State.roster = roster
    State.byName = byName
    State.byClass = byClass
    State.casters = casters
    State.inspectQueue = queue
end

local function ProcessInspectQueue()
    if BA.InLockdown() or not _G.NotifyInspect then
        return
    end
    -- Yield to manual inspection frame so we never steal inspect focus
    if _G.InspectFrame and _G.InspectFrame:IsShown() then
        return
    end
    local now = GetTime and GetTime() or 0
    if State.inspectingGUID and (now - State.inspectRequestedAt) < 2.0 then
        return
    end
    State.inspectingGUID = nil
    while #State.inspectQueue > 0 do
        local unit = table.remove(State.inspectQueue, 1)
        if SafeCall(_G.UnitExists, unit) and SafeCall(_G.CanInspect, unit) == true then
            local guid = SafeStr(SafeCall(_G.UnitGUID, unit))
            if guid then
                State.inspectingGUID = guid
                State.inspectRequestedAt = now
                pcall(_G.NotifyInspect, unit)
                return
            end
        end
    end
end

-- Language-independent Forever Camelot skillLineID -> role map
local CAMELOT_SKILL_LINE_ROLES = {
    WARRIOR = { [26] = "PHYSICAL", [256] = "PHYSICAL", [257] = "TANK" },
    PALADIN = { [594] = "CASTER", [267] = "TANK", [184] = "PHYSICAL" },
    HUNTER  = { [50] = "PHYSICAL", [163] = "PHYSICAL", [51] = "PHYSICAL" },
    ROGUE   = { [253] = "PHYSICAL", [38] = "PHYSICAL", [39] = "PHYSICAL" },
    PRIEST  = { [613] = "CASTER", [56] = "CASTER", [78] = "CASTER" },
    SHAMAN  = { [375] = "CASTER", [373] = "PHYSICAL", [374] = "CASTER" },
    MAGE    = { [237] = "CASTER", [8] = "CASTER", [6] = "CASTER" },
    WARLOCK = { [355] = "CASTER", [354] = "CASTER", [593] = "CASTER" },
    DRUID   = { [574] = "CASTER", [134] = "PHYSICAL", [573] = "CASTER" },
}

local function ReadCamelotTraits(configID, classToken)
    local api = _G.C_Traits
    if not (api and type(configID) == "number" and classToken) then
        return nil
    end
    local classMap = CAMELOT_SKILL_LINE_ROLES[classToken]
    if not classMap then
        return nil
    end
    local config = SafeCall(api.GetConfigInfo, configID)
    if type(config) ~= "table" or IsHidden(config) then
        return nil
    end
    local treeIDs = config.treeIDs
    if type(treeIDs) ~= "table" then
        return nil
    end
    for _, treeID in ipairs(treeIDs) do
        local groups = SafeCall(api.GetGroupDisplayInfoByTreeID, treeID)
        if type(groups) == "table" and not IsHidden(groups) and #groups == 3 then
            local ids = {}
            local valid = true
            for i = 1, 3 do
                local g = groups[i]
                local gid = type(g) == "table" and SafeNum(g.groupID) or nil
                local slID = type(g) == "table" and SafeNum(g.skillLineID) or nil
                if not (gid and slID and classMap[slID]) then
                    valid = false
                    break
                end
                ids[i] = gid
            end
            if valid then
                local currencies = SafeCall(api.GetGroupCurrencyInfo, configID, ids)
                if type(currencies) ~= "table" or IsHidden(currencies) then
                    return nil
                end
                local bestIdx, bestGroup, highest, tied = nil, nil, 0, false
                for i = 1, 3 do
                    local g = groups[i]
                    local gid = SafeNum(g.groupID)
                    local points = 0
                    for j = 1, #currencies do
                        local info = currencies[j]
                        if type(info) == "table" and not IsHidden(info) and SafeNum(info.traitNodeGroupID) == gid then
                            local cInfo = type(info.currencyInfos) == "table" and info.currencyInfos[1]
                            local spent = type(cInfo) == "table" and (SafeNum(cInfo.spent) or SafeNum(cInfo.spentInTree)) or nil
                            if spent == nil or spent < 0 then
                                return nil
                            end
                            points = spent
                            break
                        end
                    end
                    if points > highest then
                        bestIdx = i
                        bestGroup = g
                        highest = points
                        tied = false
                    elseif points == highest then
                        tied = true
                    end
                end
                if bestGroup and highest > 0 and not tied then
                    local slID = SafeNum(bestGroup.skillLineID)
                    local role = slID and classMap[slID] or DEFAULT_CLASS_ROLE[classToken] or "CASTER"
                    local treeName = SafeStr(bestGroup.displayName) or ("Tree " .. tostring(bestIdx))
                    return role, bestIdx, treeName
                end
                return nil
            end
        end
    end
    return nil
end

local function OnInspectReady(inspectGUID)
    inspectGUID = SafeStr(inspectGUID)
    if not inspectGUID or inspectGUID ~= State.inspectingGUID then
        return
    end
    State.inspectingGUID = nil
    local talentFrame = _G.PlayerSpellsFrame and _G.PlayerSpellsFrame.TalentsFrame
    if (_G.InspectFrame and _G.InspectFrame:IsShown())
        or (talentFrame and talentFrame:IsShown() and SafeCall(talentFrame.IsInspecting, talentFrame) == true) then
        return
    end
    local entry
    for i = 1, #State.roster do
        if State.roster[i].guid == inspectGUID then
            entry = State.roster[i]
            break
        end
    end
    if not entry then
        return
    end
    local role, bestTree, bestName
    local inspectConfigID = _G.Constants and _G.Constants.TraitConsts and _G.Constants.TraitConsts.INSPECT_TRAIT_CONFIG_ID
    if _G.C_Traits and type(inspectConfigID) == "number" then
        local ok, r, idx, nm = pcall(ReadCamelotTraits, inspectConfigID, entry.class)
        if ok and r then
            role, bestTree, bestName = r, idx, nm
        end
    elseif _G.GetTalentTabInfo then
        local bestPts = -1
        for tab = 1, 3 do
            local name, _, pts = SafeCall(_G.GetTalentTabInfo, tab, true)
            pts = SafeNum(pts) or 0
            if pts > bestPts then
                bestPts = pts
                bestTree = tab
                bestName = SafeStr(name)
            end
        end
        if bestTree and bestPts > 0 then
            local map = TREE_ROLES[entry.class]
            role = map and map[bestTree] or DEFAULT_CLASS_ROLE[entry.class] or "CASTER"
        end
    end
    if role and bestTree then
        State.specs[inspectGUID] = {
            role = role,
            treeIndex = bestTree,
            treeName = bestName or ("Tree " .. tostring(bestTree)),
            inspectedAt = GetTime and GetTime() or 0,
        }
        entry.role = role
        if role == "TANK" then
            entry.isTank = true
        end
        BA.Evaluate()
    end
    if _G.ClearInspectPlayer then
        pcall(_G.ClearInspectPlayer)
    end
end

---------------------------------------------------------------------------
-- Assignment Getters / Setters & Auto-Assign
---------------------------------------------------------------------------

function BA.GetClassAssignment(caster, classToken)
    local cdb = BA.CharDB()
    local map = cdb.classAssignments[caster]
    return (type(map) == "table" and map[classToken]) or "none"
end

function BA.SetClassAssignment(caster, classToken, buffKey, fromSync)
    if buffKey and buffKey ~= "none" and not BA.BLESSINGS[buffKey] then
        return false
    end
    if not fromSync and not BA.CanEditAssignments(caster) then
        BA.Print("Free Assignment is off; only raid lead/assist or the caster may edit.")
        return false
    end
    local cdb = BA.CharDB()
    cdb.classAssignments[caster] = cdb.classAssignments[caster] or {}
    cdb.classAssignments[caster][classToken] = buffKey or "none"
    if not fromSync then
        BA.BroadcastClassAssignment(caster, classToken, buffKey or "none")
    end
    BA.Evaluate()
    return true
end

function BA.GetPlayerOverride(caster, playerName)
    local cdb = BA.CharDB()
    local map = cdb.playerOverrides[caster]
    return (type(map) == "table" and map[playerName]) or nil
end

function BA.SetPlayerOverride(caster, playerName, buffKey, fromSync)
    if buffKey and buffKey ~= "none" and not BA.BLESSINGS[buffKey] then
        return false
    end
    if not fromSync and not BA.CanEditAssignments(caster) then
        BA.Print("Free Assignment is off; only raid lead/assist or the caster may edit.")
        return false
    end
    local cdb = BA.CharDB()
    cdb.playerOverrides[caster] = cdb.playerOverrides[caster] or {}
    cdb.playerOverrides[caster][playerName] = (buffKey and buffKey ~= "none") and buffKey or nil
    if not fromSync then
        BA.BroadcastPlayerOverride(caster, playerName, buffKey or "none")
    end
    BA.Evaluate()
    return true
end

function BA.GetAuraAssignment(caster)
    local cdb = BA.CharDB()
    return cdb.auraAssignments[caster] or "none"
end

function BA.SetAuraAssignment(caster, auraKey, fromSync)
    if not fromSync and not BA.CanEditAssignments(caster) then
        return false
    end
    local cdb = BA.CharDB()
    cdb.auraAssignments[caster] = auraKey or "none"
    if not fromSync then
        BA.BroadcastAuraAssignment(caster, auraKey or "none")
    end
    BA.Evaluate()
    return true
end

function BA.ToggleManualTank(playerName, fromSync)
    if not playerName then
        return
    end
    local cdb = BA.CharDB()
    local nextVal = not (cdb.tanks[playerName] == true)
    cdb.tanks[playerName] = nextVal
    if not fromSync then
        BA.SendPPF("TANK:" .. playerName .. ":" .. (nextVal and "1" or "0"))
    end
    BA.RefreshRoster()
    BA.Evaluate()
end

function BA.ToggleThornsTarget(playerName)
    if not playerName then
        return
    end
    local cdb = BA.CharDB()
    cdb.thornsTargets[playerName] = not (cdb.thornsTargets[playerName] == true)
    BA.Evaluate()
end

function BA.AutoAssign()
    BA.RefreshRoster()
    local paladins = {}
    for name, entry in pairs(State.casters) do
        if entry.class == "PALADIN" then
            paladins[#paladins + 1] = name
        end
    end
    sort(paladins)
    local myName = BA.PlayerName()
    local known = BA.KnownBlessings()
    local knownSet = {}
    for i = 1, #known do
        knownSet[known[i]] = true
    end

    -- Distribute blessings across all Paladins without duplicating families per class
    for _, cls in ipairs(BA.CLASS_ORDER) do
        local members = State.byClass[cls]
        local domRole = DEFAULT_CLASS_ROLE[cls] or "CASTER"
        if members and #members > 0 then
            domRole = members[1].role or domRole
        end
        local prio = BA.DEFAULT_PRIORITIES[domRole] or BA.DEFAULT_PRIORITIES.CASTER
        local used = {}
        for _, palName in ipairs(paladins) do
            local chosen = "none"
            for _, bKey in ipairs(prio) do
                if not used[bKey] then
                    if palName ~= myName or knownSet[bKey] then
                        chosen = bKey
                        used[bKey] = true
                        break
                    end
                end
            end
            BA.SetClassAssignment(palName, cls, chosen, false)
        end
    end
    BA.Print("Auto-assigned Paladin blessings across " .. tostring(#paladins) .. " Paladin(s).")
end

---------------------------------------------------------------------------
-- Smart Greater vs. Single & Priority Evaluation Engine
---------------------------------------------------------------------------

local function EffectiveBlessingForMember(caster, member, campSkip, activeBlessings)
    local db = BA.DB()
    local override = BA.GetPlayerOverride(caster, member.name)
    if override and override ~= "none" then
        return override, true
    end
    local clsAssign = BA.GetClassAssignment(caster, member.class)
    if clsAssign and clsAssign ~= "none" then
        if not (campSkip[clsAssign]) then
            local existing = activeBlessings and activeBlessings[clsAssign]
            if not existing or not existing.isOther or db.forceOverwrite then
                return clsAssign, false
            end
        end
    end
    -- Fallback to next highest-priority blessing the player knows (conflict-aware)
    local prio = BA.DEFAULT_PRIORITIES[member.role] or BA.DEFAULT_PRIORITIES.CASTER
    for i = 1, #prio do
        local bKey = prio[i]
        if not campSkip[bKey] then
            local bDef = BA.BLESSINGS[bKey]
            if bDef and BA.PickRankForLevel(bDef.single, member.level) then
                local existing = activeBlessings and activeBlessings[bKey]
                if not existing or not existing.isOther or db.forceOverwrite then
                    return bKey, false
                end
            end
        end
    end
    return clsAssign, false
end

local function ShouldUseSingleForClass(caster, members, desiredKey)
    if not members or #members < (BA.DB().greaterMinTargets or 2) then
        return true
    end
    for i = 1, #members do
        local m = members[i]
        if m.online and not m.dead then
            local memberCampSkip = GetUnitCampSkip(m.unit)
            local eff, isOverride = EffectiveBlessingForMember(caster, m, memberCampSkip, nil)
            if isOverride and eff ~= desiredKey then
                return true
            end
            if eff and eff ~= "none" and eff ~= desiredKey then
                return true
            end
        end
    end
    return false
end

local function PickPaladinSelfAction(db, myBuffs)
    local myName = BA.PlayerName()
    local auraKey = BA.GetAuraAssignment(myName)
    local aKey = auraKey
    if aKey and aKey ~= "none" then
        local aDef = BA.PALADIN_AURAS[aKey]
        if aDef then
            local hasAura = false
            for i = 1, #aDef.ranks do
                if myBuffs.bySpell[aDef.ranks[i]] then
                    hasAura = true
                    break
                end
            end
            if not hasAura then
                local sid = BA.PickRankForLevel(aDef.ranks, 60)
                if sid then
                    return {
                        spellID = sid,
                        spellName = BA.SpellName(sid) or aDef.label,
                        unit = "player",
                        label = aDef.label,
                        reason = "Missing Aura",
                        icon = aDef.icon,
                    }
                end
            end
        end
    end
    if (db.autoRighteousFury or State.sawSelfRF) and BA.SpellKnown(BA.RIGHTEOUS_FURY_SPELL) then
        local rfName = BA.SpellName(BA.RIGHTEOUS_FURY_SPELL) or "Righteous Fury"
        local rem = myBuffs.bySpell[BA.RIGHTEOUS_FURY_SPELL] or myBuffs.byName[rfName]
        if not rem or rem < (db.refreshThreshold or 60) then
            return {
                spellID = BA.RIGHTEOUS_FURY_SPELL,
                spellName = rfName,
                unit = "player",
                label = "Righteous Fury",
                reason = rem and "Expiring Self" or "Missing Self",
                icon = 135962,
            }
        end
    end
    return nil
end

local function PickSocialTargetAction(db, myClass)
    if not db.socialBuffing then
        return nil
    end
    if db.socialOnlyOpenWorld and SafeCall(_G.IsInInstance) == true then
        return nil
    end
    if db.socialSkipMounted and _G.IsMounted and SafeCall(_G.IsMounted) == true then
        return nil
    end
    if not SafeCall(_G.UnitExists, "target") or SafeCall(_G.UnitIsPlayer, "target") ~= true then
        return nil
    end
    if SafeCall(_G.UnitIsFriend, "player", "target") ~= true or SafeCall(_G.UnitIsDeadOrGhost, "target") == true then
        return nil
    end
    if SafeCall(_G.UnitInParty, "target") == true or SafeCall(_G.UnitInRaid, "target") == true then
        return nil
    end
    if db.socialSkipPvP and _G.UnitIsPVP and SafeCall(_G.UnitIsPVP, "target") == true and SafeCall(_G.UnitIsPVP, "player") ~= true then
        return nil
    end
    local _, tCls = SafeCall(_G.UnitClass, "target")
    tCls = SafeStr(tCls) or "WARRIOR"
    local tLvl = SafeNum(SafeCall(_G.UnitLevel, "target")) or 60
    local tBuffs = ScanUnitBuffs("target")
    if myClass == "PALADIN" then
        local role = DEFAULT_CLASS_ROLE[tCls] or "CASTER"
        local prio = BA.DEFAULT_PRIORITIES[role] or BA.DEFAULT_PRIORITIES.CASTER
        for i = 1, #prio do
            local bKey = prio[i]
            local bDef = BA.BLESSINGS[bKey]
            if bDef and not tBuffs.blessings[bKey] then
                local sid = BA.PickRankForLevel(bDef.single, tLvl)
                if sid then
                    return {
                        spellID = sid,
                        spellName = BA.SpellName(sid) or bDef.label,
                        unit = "target",
                        label = bDef.short .. " (Social)",
                        reason = "Social Buff",
                        icon = bDef.icon,
                    }
                end
            end
        end
    elseif BA.CLASS_BUFFS[myClass] then
        for _, def in pairs(BA.CLASS_BUFFS[myClass]) do
            if not def.tanksDefault then
                local has = false
                for sid in pairs(def.auras) do
                    if tBuffs.bySpell[sid] then has = true; break end
                end
                if not has then
                    local sid = BA.PickRankForLevel(def.single, tLvl)
                    if sid then
                        return {
                            spellID = sid,
                            spellName = BA.SpellName(sid) or def.label,
                            unit = "target",
                            label = def.short .. " (Social)",
                            reason = "Social Buff",
                            icon = def.icon,
                        }
                    end
                end
            end
        end
    end
    return nil
end

local function PickRefreshFallbackAction(db, myClass, myBuffs, summary)
    local myName = BA.PlayerName()
    if myClass == "PALADIN" then
        local rfKnown = BA.SpellKnown(BA.RIGHTEOUS_FURY_SPELL)
        local rfRem = myBuffs and myBuffs.bySpell and myBuffs.bySpell[BA.RIGHTEOUS_FURY_SPELL] or nil
        local palSummary = summary and summary["PALADIN"] or nil
        local blessRem = State.selfBlessRem

        local rfCand = nil
        if rfKnown and (db.autoRighteousFury or rfRem) then
            rfCand = {
                spellID = BA.RIGHTEOUS_FURY_SPELL,
                spellName = BA.SpellName(BA.RIGHTEOUS_FURY_SPELL) or "Righteous Fury",
                unit = "player",
                label = "Righteous Fury",
                reason = "Refresh Self",
                icon = 135962,
            }
        end

        local selfBlessCand = nil
        if palSummary and palSummary.castSpellName and palSummary.castUnit then
            selfBlessCand = {
                spellName = palSummary.castSpellName,
                unit = "player",
                label = palSummary.label or palSummary.castSpellName,
                reason = "Refresh Self",
                icon = palSummary.icon or 135962,
            }
        else
            local assignedSelf = BA.GetClassAssignment(myName, "PALADIN")
            local bDef = (assignedSelf and assignedSelf ~= "none") and BA.BLESSINGS[assignedSelf] or nil
            if bDef then
                local sid = BA.PickRankForLevel(bDef.single, 60)
                if sid then
                    selfBlessCand = {
                        spellID = sid,
                        spellName = BA.SpellName(sid) or bDef.label,
                        unit = "player",
                        label = bDef.short .. " -> " .. myName,
                        reason = "Refresh Self",
                        icon = bDef.icon,
                    }
                end
            end
        end

        if rfCand and selfBlessCand then
            if rfRem and blessRem then
                return (rfRem <= blessRem) and rfCand or selfBlessCand
            end
            return rfCand
        elseif rfCand then
            return rfCand
        elseif selfBlessCand then
            return selfBlessCand
        end

        if summary then
            local bestRem = nil
            local bestCand = nil
            for _, cls in ipairs(BA.CLASS_ORDER) do
                local s = summary[cls]
                if s and s.castSpellName and s.castUnit then
                    local r = s.minRem or 999999
                    if not bestCand or r < bestRem then
                        bestRem = r
                        bestCand = {
                            spellName = s.castSpellName,
                            unit = s.castUnit,
                            label = (s.label or s.castSpellName),
                            reason = "Refresh",
                            icon = s.icon or 135962,
                        }
                    end
                end
            end
            if bestCand then
                return bestCand
            end
        end

        if State.selfAura and State.selfAura.spellName then
            return {
                spellName = State.selfAura.spellName,
                unit = "player",
                label = State.selfAura.label or State.selfAura.spellName,
                reason = "Refresh Aura",
                icon = State.selfAura.icon or 135893,
            }
        end
    elseif summary then
        local bestRem = nil
        local bestCand = nil
        for _, s in pairs(summary) do
            if s and s.castSpellName and s.castUnit then
                local r = s.minRem or 999999
                if not bestCand or r < bestRem then
                    bestRem = r
                    bestCand = {
                        spellName = s.castSpellName,
                        unit = s.castUnit,
                        label = s.fullLabel or s.label or s.castSpellName,
                        reason = "Refresh",
                        icon = s.icon or 135932,
                    }
                end
            end
        end
        return bestCand
    end
    return nil
end

local evaluationRows = {}
local function EvalLists(key)
    local row = evaluationRows[key]
    if not row then
        row = { missing = {}, expiring = {}, missingPool = {}, expiringPool = {} }
        evaluationRows[key] = row
    end
    for i = #row.missing, 1, -1 do row.missing[i] = nil end
    for i = #row.expiring, 1, -1 do row.expiring[i] = nil end
    return row
end

local function AddBuffResult(list, pool, member, remaining)
    local index = #list + 1
    local row = pool[index] or {}
    row.name, row.class, row.rem = member.name, member.class, remaining
    list[index], pool[index] = row, row
end

local candidates = { target = {}, missing = {}, expiring = {} }
local function SetCandidate(role, id, name, member, short, icon, reason)
    local row = candidates[role]
    if not row then return end
    row.spellID, row.spellName, row.unit = id, name, member.unit
    row.label, row.icon, row.reason = short .. " -> " .. member.name, icon, reason
    return row
end

function BA.IsUnitInRange(unit, spellID)
    if not unit or unit == "player" then
        return true
    end
    if SafeCall(_G.UnitExists, unit) ~= true then
        return false
    end
    if SafeCall(_G.UnitIsConnected, unit) == false then
        return false
    end
    if SafeCall(_G.UnitIsDeadOrGhost, unit) == true then
        return false
    end
    local visible = nil
    if type(_G.UnitIsVisible) == "function" then
        local okV, vis = pcall(_G.UnitIsVisible, unit)
        if okV and not IsHidden(vis) and type(vis) == "boolean" then
            visible = vis
            if vis == false then
                return false
            end
        end
    end
    if spellID then
        if C_Spell and type(C_Spell.IsSpellInRange) == "function" then
            local okR, inR = pcall(C_Spell.IsSpellInRange, spellID, unit)
            if okR and not IsHidden(inR) then
                if inR == true or inR == 1 then
                    return true
                elseif inR == false or inR == 0 then
                    return false
                end
            end
        end
        if type(_G.IsSpellInRange) == "function" then
            local sName = BA.SpellName(spellID)
            if sName then
                local okR, inR = pcall(_G.IsSpellInRange, sName, unit)
                if okR and not IsHidden(inR) then
                    if inR == 1 or inR == true then
                        return true
                    elseif inR == 0 or inR == false then
                        return false
                    end
                end
            end
        end
    end
    if type(_G.UnitInRange) == "function" then
        local okU, inR, checked = pcall(_G.UnitInRange, unit)
        if okU and canaccessvalue(inR) and canaccessvalue(checked) and not IsHidden(inR) and not IsHidden(checked) then
            if checked == true or checked == nil then
                return inR == true
            end
            if checked == false then
                return visible == true
            end
        end
    end
    return visible ~= false
end

function BA.CheckRangeChanges()
    local roster = State.roster
    if type(roster) ~= "table" or #roster <= 1 then
        return false
    end
    local changed = false
    for i = 1, #roster do
        local m = roster[i]
        if m and m.unit and m.unit ~= "player" and m.online and not m.dead then
            local nowInRange = BA.IsUnitInRange(m.unit, m.castSpellID)
            if m.inRange ~= nowInRange then
                m.inRange = nowInRange
                changed = true
            end
        end
    end
    if changed then
        BA.Evaluate()
    end
    return changed
end

function BA.Evaluate()
    local db = BA.DB()
    evaluation = evaluation + 1
    if not db.enabled then
        if State.auraCache then
            State.auraCache:DisableGroupAuras(BA)
            State.auraCache = nil
        end
        State.nextAction = nil
        if BA.UI and BA.UI.Refresh then
            BA.UI.Refresh()
        end
        return
    end

    if not State.auraCache then
        local core = _G.XiusCore
        local ac = core and core.UseService and core:UseService("AuraCache")
        if ac and ac.GetUnitSnapshot then
            State.auraCache = ac
            ac:EnableGroupAuras(BA)
        end
    end
    ReadCampBenefitsTooltip()
    local myName = BA.PlayerName()
    local myClass = BA.PlayerClass()
    local threshold = max(5, min(300, tonumber(db.refreshThreshold) or 60))

    local summary = State.summary
    for key in pairs(summary) do summary[key] = nil end
    local missingCand = nil
    local expiringCand = nil
    local targetCand = nil
    local hasOutOfRangeNeed = false
    local myBuffs = ScanUnitBuffs("player")

    local friendlyTargetName
    if SafeCall(_G.UnitExists, "target") and SafeCall(_G.UnitIsFriend, "player", "target") == true then
        local rawT = SafeCall(_G.UnitName, "target")
        friendlyTargetName = rawT and BA.ShortName(rawT) or nil
    end

    if myClass == "PALADIN" then
        -- Capture player's Aura, Righteous Fury, and Self-Blessing timers for top utility buttons
        local myAuraKey = BA.GetAuraAssignment(myName)
        local myAuraDef = (myAuraKey and myAuraKey ~= "none") and BA.PALADIN_AURAS[myAuraKey] or nil
        if myAuraDef then
            local activeAura = false
            for i = 1, #myAuraDef.ranks do
                if myBuffs.bySpell[myAuraDef.ranks[i]] then
                    activeAura = true
                    break
                end
            end
            local aSid = BA.PickRankForLevel(myAuraDef.ranks, 60)
            State.selfAura = {
                key = myAuraKey,
                icon = myAuraDef.icon,
                label = myAuraDef.label,
                active = activeAura,
                spellName = aSid and (BA.SpellName(aSid) or myAuraDef.label) or nil,
            }
        else
            State.selfAura = nil
        end
        local rfKnown = BA.SpellKnown(BA.RIGHTEOUS_FURY_SPELL)
        local rfName = BA.SpellName(BA.RIGHTEOUS_FURY_SPELL) or "Righteous Fury"
        State.selfRFKnown = rfKnown and true or false
        State.selfRFSpellName = rfKnown and rfName or nil
        State.selfRFRem = myBuffs.bySpell[BA.RIGHTEOUS_FURY_SPELL] or myBuffs.byName[rfName]
        if State.selfRFRem then
            State.sawSelfRF = true
        end
        State.selfBlessRem = nil
        for _, bInfo in pairs(myBuffs.blessings) do
            if bInfo and bInfo.rem and (not State.selfBlessRem or bInfo.rem < State.selfBlessRem) then
                State.selfBlessRem = bInfo.rem
            end
        end

        for _, cls in ipairs(BA.CLASS_ORDER) do
            local members = State.byClass[cls]
            local assigned = BA.GetClassAssignment(myName, cls)
            local aDef = (assigned and assigned ~= "none") and BA.BLESSINGS[assigned] or nil
            if members and #members > 0 then
                local missingCount = 0
                local unknownCount = 0
                local total = 0
                local inRangeTotal = 0
                local needCount = 0
                local inRangeNeedCount = 0
                local minRem = nil
                local state = (aDef and "ok") or "none"
                local classCastSpell = nil
                local classCastUnit = nil
                local bestOkRem = nil
                local bestOkSpell = nil
                local bestOkUnit = nil
                local firstInRangeUnit = nil
                local firstInRangeLevel = 60
                local lists = EvalLists(cls)
                local missingList, expiringList = lists.missing, lists.expiring

                for i = 1, #members do
                    local m = members[i]
                    m.effKey = nil
                    m.effIcon = nil
                    m.effRem = nil
                    m.effState = "none"
                    m.singleSpellName = nil
                    m.castSpellID = nil
                    if m.online and not m.dead then
                        total = total + 1
                        local buffs = (m.unit == "player") and myBuffs or ScanUnitBuffs(m.unit)
                        local memberCampSkip = GetUnitCampSkip(m.unit)

                        local wantKey = EffectiveBlessingForMember(myName, m, memberCampSkip, buffs.blessings)
                        local bDef = (wantKey and wantKey ~= "none") and BA.BLESSINGS[wantKey] or nil
                        local singleSid = bDef and BA.PickRankForLevel(bDef.single, m.level) or nil
                        local useSingle = bDef and ShouldUseSingleForClass(myName, members, wantKey) or true
                        local castSid = (bDef and not useSingle and BA.PickGreaterSpell(bDef.greater)) or singleSid
                        local inRange = BA.IsUnitInRange(m.unit, castSid or singleSid)
                        m.inRange = inRange
                        m.castSpellID = castSid or singleSid
                        if inRange then
                            inRangeTotal = inRangeTotal + 1
                            if not firstInRangeUnit then
                                firstInRangeUnit = m.unit
                                firstInRangeLevel = m.level or 60
                            end
                        end

                        if wantKey and bDef then
                            m.effKey = wantKey
                            m.effIcon = bDef.icon
                            m.singleSpellName = singleSid and (BA.SpellName(singleSid) or bDef.label) or nil

                            local active = buffs.blessings[wantKey]
                            local castName = castSid and (BA.SpellName(castSid) or bDef.label) or nil

                            if not active then
                                if buffs.restricted then
                                    unknownCount = unknownCount + 1
                                    m.effState = "unknown"
                                    if state == "ok" then
                                        state = "unknown"
                                    end
                                    if inRange and castName and not bestOkSpell then
                                        bestOkSpell = castName
                                        bestOkUnit = m.unit
                                    end
                                else
                                    missingCount = missingCount + 1
                                    needCount = needCount + 1
                                    AddBuffResult(missingList, lists.missingPool, m)
                                    state = "missing"
                                    m.effState = "missing"
                                    if inRange then
                                        inRangeNeedCount = inRangeNeedCount + 1
                                        if castName and not classCastSpell then
                                            classCastSpell = castName
                                            classCastUnit = m.unit
                                        end
                                        if castSid then
                                            if friendlyTargetName and m.name == friendlyTargetName and not targetCand then
                                                targetCand = SetCandidate("target", castSid, castName, m, bDef.short, bDef.icon, "Missing")
                                            elseif not missingCand then
                                                missingCand = SetCandidate("missing", castSid, castName, m, bDef.short, bDef.icon, "Missing")
                                            end
                                        end
                                    else
                                        hasOutOfRangeNeed = true
                                    end
                                end
                            else
                                m.effRem = active.rem
                                if not minRem or active.rem < minRem then
                                    minRem = active.rem
                                end
                                if active.rem < threshold then
                                    needCount = needCount + 1
                                    AddBuffResult(expiringList, lists.expiringPool, m, active.rem)
                                    m.effState = "expiring"
                                    if state ~= "missing" then
                                        state = "expiring"
                                    end
                                    if inRange then
                                        inRangeNeedCount = inRangeNeedCount + 1
                                        if castName and not classCastSpell then
                                            classCastSpell = castName
                                            classCastUnit = m.unit
                                        end
                                        if castSid and not expiringCand then
                                            expiringCand = SetCandidate("expiring", castSid, castName, m, bDef.short, bDef.icon, "Expiring")
                                        end
                                    else
                                        hasOutOfRangeNeed = true
                                    end
                                else
                                    m.effState = "ok"
                                    if inRange and castName and (not bestOkSpell or (active.rem and (not bestOkRem or active.rem < bestOkRem))) then
                                        bestOkRem = active.rem
                                        bestOkSpell = castName
                                        bestOkUnit = m.unit
                                    end
                                end
                            end
                        end
                    end
                end

                local outOfRange = (needCount > 0 and inRangeNeedCount == 0) or (total > 0 and inRangeTotal == 0)
                if not classCastSpell and not outOfRange then
                    if bestOkSpell and bestOkUnit then
                        classCastSpell = bestOkSpell
                        classCastUnit = bestOkUnit
                    elseif aDef and firstInRangeUnit then
                        local useSingle = ShouldUseSingleForClass(myName, members, assigned)
                        local fallbackSid = (not useSingle and BA.PickGreaterSpell(aDef.greater))
                            or BA.PickRankForLevel(aDef.single, firstInRangeLevel)
                        if fallbackSid then
                            classCastSpell = BA.SpellName(fallbackSid) or aDef.label
                            classCastUnit = firstInRangeUnit
                        end
                    end
                end

                sort(missingList, function(a, b) return a.name < b.name end)
                sort(expiringList, function(a, b)
                    if a.rem ~= b.rem then return a.rem < b.rem end
                    return a.name < b.name
                end)

                summary[cls] = {
                    assigned = assigned,
                    label = aDef and aDef.label or nil,
                    icon = aDef and aDef.icon or nil,
                    missing = missingCount,
                    unknown = unknownCount,
                    total = total,
                    inRangeTotal = inRangeTotal,
                    inRangeNeed = inRangeNeedCount,
                    outOfRange = outOfRange,
                    minRem = minRem,
                    state = state,
                    castSpellName = classCastSpell,
                    castUnit = classCastUnit,
                    missingList = missingList,
                    expiringList = expiringList,
                }
            else
                summary[cls] = {
                    assigned = assigned,
                    icon = aDef and aDef.icon or nil,
                    missing = 0,
                    total = 0,
                    minRem = nil,
                    state = "none",
                }
            end
        end
    elseif BA.CLASS_BUFFS[myClass] then
        local cdb = BA.CharDB()
        for buffKey, def in pairs(BA.CLASS_BUFFS[myClass]) do
            local missingCount = 0
            local unknownCount = 0
            local total = 0
            local inRangeTotal = 0
            local needCount = 0
            local inRangeNeedCount = 0
            local minRem = nil
            local state = "ok"
            local lists = EvalLists(buffKey)
            local missingList, expiringList = lists.missing, lists.expiring
            local castSpell = nil
            local castUnit = nil
            local bestOkRem = nil
            local bestOkSpell = nil
            local bestOkUnit = nil
            for i = 1, #State.roster do
                local m = State.roster[i]
                local eligible = m.online and not m.dead
                if eligible and def.tanksDefault then
                    eligible = m.isTank or (cdb.thornsTargets[m.name] == true)
                end
                if eligible then
                    total = total + 1
                    local checkSid = BA.PickRankForLevel(def.single, m.level)
                    local inRange = BA.IsUnitInRange(m.unit, checkSid)
                    m.inRange = inRange
                    m.castSpellID = checkSid
                    if inRange then
                        inRangeTotal = inRangeTotal + 1
                    end
                    local buffs = (m.unit == "player") and myBuffs or ScanUnitBuffs(m.unit)
                    local foundRem = nil
                    for sid in pairs(def.auras) do
                        local r = buffs.bySpell[sid]
                        if r and (not foundRem or r > foundRem) then
                            foundRem = r
                        end
                    end
                    if not foundRem and def.label and buffs.byName then
                        foundRem = buffs.byName[def.label]
                    end
                    if not foundRem then
                        if buffs.restricted then
                            unknownCount = unknownCount + 1
                            if state == "ok" then
                                state = "unknown"
                            end
                            if inRange and checkSid and not bestOkSpell then
                                bestOkSpell = BA.SpellName(checkSid) or def.label
                                bestOkUnit = m.unit
                            end
                        else
                            missingCount = missingCount + 1
                            needCount = needCount + 1
                            AddBuffResult(missingList, lists.missingPool, m)
                            state = "missing"
                            if inRange then
                                inRangeNeedCount = inRangeNeedCount + 1
                                local sid = (missingCount >= (db.greaterMinTargets or 2) and BA.PickGreaterSpell(def.greater))
                                    or checkSid
                                if sid then
                                    local sname = BA.SpellName(sid) or def.label
                                    if not castSpell then
                                        castSpell = sname
                                        castUnit = m.unit
                                    end
                                    if friendlyTargetName and m.name == friendlyTargetName and not targetCand then
                                        targetCand = SetCandidate("target", sid, sname, m, def.short, def.icon, "Missing")
                                    elseif not missingCand then
                                        missingCand = SetCandidate("missing", sid, sname, m, def.short, def.icon, "Missing")
                                    end
                                end
                            else
                                hasOutOfRangeNeed = true
                            end
                        end
                    else
                        if not minRem or foundRem < minRem then
                            minRem = foundRem
                        end
                        if foundRem < threshold then
                            needCount = needCount + 1
                            AddBuffResult(expiringList, lists.expiringPool, m, foundRem)
                            if state ~= "missing" then
                                state = "expiring"
                            end
                            if inRange then
                                inRangeNeedCount = inRangeNeedCount + 1
                                if checkSid then
                                    local sname = BA.SpellName(checkSid) or def.label
                                    if not castSpell then
                                        castSpell = sname
                                        castUnit = m.unit
                                    end
                                    if not expiringCand then
                                        expiringCand = SetCandidate("expiring", checkSid, sname, m, def.short, def.icon, "Expiring")
                                    end
                                end
                            else
                                hasOutOfRangeNeed = true
                            end
                        else
                            local sid = (total >= (db.greaterMinTargets or 2) and BA.PickGreaterSpell(def.greater))
                                or checkSid
                            if inRange and sid and (not bestOkSpell or foundRem < bestOkRem) then
                                bestOkRem = foundRem
                                bestOkSpell = BA.SpellName(sid) or def.label
                                bestOkUnit = m.unit
                            end
                        end
                    end
                end
            end
            local outOfRange = (needCount > 0 and inRangeNeedCount == 0) or (total > 0 and inRangeTotal == 0)
            if not castSpell and not outOfRange and bestOkSpell and bestOkUnit then
                castSpell = bestOkSpell
                castUnit = bestOkUnit
            end
            sort(missingList, function(a, b) return a.name < b.name end)
            sort(expiringList, function(a, b)
                if a.rem ~= b.rem then return a.rem < b.rem end
                return a.name < b.name
            end)
            summary[buffKey] = {
                assigned = buffKey,
                missing = missingCount,
                unknown = unknownCount,
                total = total,
                inRangeTotal = inRangeTotal,
                inRangeNeed = inRangeNeedCount,
                outOfRange = outOfRange,
                minRem = minRem,
                state = state,
                icon = def.icon,
                label = def.short,
                fullLabel = def.label,
                castSpellName = castSpell,
                castUnit = castUnit,
                missingList = missingList,
                expiringList = expiringList,
            }
        end
    end

    -- Priority order: Optional Self-First -> Friendly Target -> Missing -> Expiring -> Social
    -- Never fall back to rebuffing "player" when other unbuffed group members are out of range.
    local selfCand = (db.selfFirst ~= false and myClass == "PALADIN") and PickPaladinSelfAction(db, myBuffs) or nil
    State.summary = summary
    State.hasOutOfRangeNeed = hasOutOfRangeNeed
    State.nextAction = selfCand
        or targetCand
        or missingCand
        or expiringCand
        or PickSocialTargetAction(db, myClass)
    State.smartClickAction = State.nextAction

    if BA.UI and BA.UI.Refresh then
        BA.UI.Refresh()
    end
end

---------------------------------------------------------------------------
-- PallyPower (PLPWR) & PP Forever (PPF) Addon Sync
---------------------------------------------------------------------------

local function SyncChannel()
    if _G.IsInRaid and SafeCall(_G.IsInRaid) == true then
        return "RAID"
    end
    if _G.IsInGroup and SafeCall(_G.IsInGroup) == true then
        return "PARTY"
    end
    return nil
end

local function SendAddon(prefix, msg)
    local chan = SyncChannel()
    if not chan then
        return
    end
    if C_ChatInfo and C_ChatInfo.SendAddonMessage then
        pcall(C_ChatInfo.SendAddonMessage, prefix, msg, chan)
    elseif _G.SendAddonMessage then
        pcall(_G.SendAddonMessage, prefix, msg, chan)
    end
end

function BA.SendPPF(payload)
    SendAddon(PREFIX_PPF, "PPF:" .. payload)
end

function BA.BroadcastClassAssignment(caster, classToken, buffKey)
    BA.SendPPF(format("A:%s:%s:%s", caster, classToken, buffKey or "none"))
    local cMeta = BA.CLASS_META[classToken]
    local bDef = BA.BLESSINGS[buffKey]
    if cMeta then
        local bIdx = (bDef and bDef.ppIdx) or 0
        SendAddon(PREFIX_PP, format("ASSIGN %s %d %d", caster, cMeta.ppIdx, bIdx))
    end
end

function BA.BroadcastPlayerOverride(caster, playerName, buffKey)
    BA.SendPPF(format("P:%s:%s:%s", caster, playerName, buffKey or "none"))
    local bDef = BA.BLESSINGS[buffKey]
    local bIdx = (bDef and bDef.ppIdx) or 0
    SendAddon(PREFIX_PP, format("MASSIGN %s 0 %s %d", caster, playerName, bIdx))
end

function BA.BroadcastAuraAssignment(caster, auraKey)
    BA.SendPPF(format("AURA:%s:%s", caster, auraKey or "none"))
    local aDef = BA.PALADIN_AURAS[auraKey]
    local aIdx = (aDef and aDef.ppIdx) or 0
    SendAddon(PREFIX_PP, format("AURA %s %d", caster, aIdx))
end

function BA.RequestSync()
    SendAddon(PREFIX_PP, "REQ")
    BA.SendPPF("REQ")
end

local function BroadcastAllMine()
    if BA.PlayerClass() ~= "PALADIN" then
        return
    end
    local myName = BA.PlayerName()
    local cdb = BA.CharDB()
    local clsMap = cdb.classAssignments[myName]
    if type(clsMap) == "table" then
        for cls, bKey in pairs(clsMap) do
            BA.BroadcastClassAssignment(myName, cls, bKey)
        end
    end
    local ovMap = cdb.playerOverrides[myName]
    if type(ovMap) == "table" then
        for pName, bKey in pairs(ovMap) do
            BA.BroadcastPlayerOverride(myName, pName, bKey)
        end
    end
    local aura = cdb.auraAssignments[myName]
    if aura and aura ~= "none" then
        BA.BroadcastAuraAssignment(myName, aura)
    end
end

local function IsKnownNonPaladin(name)
    local entry = name and State.byName[name]
    return entry ~= nil and entry.class ~= "PALADIN"
end

local function OnAddonMessage(prefix, msg, _, sender)
    prefix = SafeStr(prefix)
    msg = SafeStr(msg)
    sender = BA.ShortName(sender)
    if not prefix or not msg or sender == BA.PlayerName() then
        return
    end
    if prefix == PREFIX_PP then
        if msg == "REQ" then
            BroadcastAllMine()
            return
        end
        local caster, cIdx, bIdx = match(msg, "^ASSIGN%s+(%S+)%s+(%d+)%s+(%d+)")
        if caster then
            local cShort = BA.ShortName(caster)
            local cls = BA.PP_CLASS_BY_IDX[tonumber(cIdx)]
            local bKey = BA.PP_BLESSING_BY_IDX[tonumber(bIdx)]
            if cShort and not IsKnownNonPaladin(cShort) and cls and bKey then
                BA.SetClassAssignment(cShort, cls, bKey, true)
            end
            return
        end
        local aCaster, aIdx = match(msg, "^AURA%s+(%S+)%s+(%d+)")
        if aCaster then
            local cShort = BA.ShortName(aCaster)
            local aKey = BA.PP_AURA_BY_IDX[tonumber(aIdx)] or "none"
            if cShort and not IsKnownNonPaladin(cShort) then
                BA.SetAuraAssignment(cShort, aKey, true)
            end
            return
        end
        local mCaster, _, pName, mbIdx = match(msg, "^MASSIGN%s+(%S+)%s+(%d+)%s+(%S+)%s+(%d+)")
        if mCaster and pName then
            local cShort = BA.ShortName(mCaster)
            local bKey = BA.PP_BLESSING_BY_IDX[tonumber(mbIdx)]
            if cShort and not IsKnownNonPaladin(cShort) and bKey then
                BA.SetPlayerOverride(cShort, BA.ShortName(pName), bKey, true)
            end
            return
        end
    elseif prefix == PREFIX_PPF then
        if msg == "PPF:REQ" then
            BroadcastAllMine()
            return
        end
        local c1, cls, bKey = match(msg, "^PPF:A:([^:]+):([^:]+):([^:]+)$")
        if c1 and cls and bKey then
            local cShort = BA.ShortName(c1)
            if cShort and not IsKnownNonPaladin(cShort) then
                BA.SetClassAssignment(cShort, cls, bKey, true)
            end
            return
        end
        local c2, pName, pbKey = match(msg, "^PPF:P:([^:]+):([^:]+):([^:]+)$")
        if c2 and pName and pbKey then
            local cShort = BA.ShortName(c2)
            if cShort and not IsKnownNonPaladin(cShort) then
                BA.SetPlayerOverride(cShort, BA.ShortName(pName), pbKey, true)
            end
            return
        end
        local c3, aKey = match(msg, "^PPF:AURA:([^:]+):([^:]+)$")
        if c3 and aKey then
            local cShort = BA.ShortName(c3)
            if cShort and not IsKnownNonPaladin(cShort) then
                BA.SetAuraAssignment(cShort, aKey, true)
            end
            return
        end
        local tName, tFlag = match(msg, "^PPF:TANK:([^:]+):([01])$")
        if tName then
            BA.CharDB().tanks[BA.ShortName(tName)] = (tFlag == "1")
            BA.RefreshRoster()
            BA.Evaluate()
        end
    end
end

local function RegisterSyncPrefixes()
    if State.syncReady then
        return
    end
    if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then
        pcall(C_ChatInfo.RegisterAddonMessagePrefix, PREFIX_PP)
        pcall(C_ChatInfo.RegisterAddonMessagePrefix, PREFIX_PPF)
    elseif _G.RegisterAddonMessagePrefix then
        pcall(_G.RegisterAddonMessagePrefix, PREFIX_PP)
        pcall(_G.RegisterAddonMessagePrefix, PREFIX_PPF)
    end
    State.syncReady = true
end

---------------------------------------------------------------------------
-- Diagnostics & Slash Commands (/xpbuff, /xpp)
---------------------------------------------------------------------------

function BA.PrintSpecDiagnostics()
    BA.RefreshRoster()
    BA.Print("Spec & Role Diagnostics (" .. tostring(#State.roster) .. " members):")
    for i = 1, #State.roster do
        local m = State.roster[i]
        local sp = m.guid and State.specs[m.guid]
        local src = sp and (sp.treeName or "Inspected") or "Fallback"
        local tankTag = m.isTank and " [TANK]" or ""
        BA.Print(format("  %s (%s): %s (%s)%s", m.name, m.class, m.role or "?", src, tankTag))
    end
    local cs = State.campSkip
    BA.Print(format("Camp Benefits skip: Kings=%s, Might=%s, Wisdom=%s", tostring(cs.kings), tostring(cs.might), tostring(cs.wisdom)))
end

local function HandleSlash(msg)
    msg = lower(gsub(tostring(msg or ""), "^%s+", ""))
    if msg == "options" or msg == "config" then
        if FBT.OpenOptions then
            FBT:OpenOptions("bufftracker")
        end
        return
    end
    if msg == "grid" or msg == "assign" or msg == "assignments" or msg == "" then
        if not BA.CanOpenGrid() then
            BA.Print("Buff Assignments are Paladin-only (or Raid Leader / Assistant in a raid).")
            return
        end
        if BA.UI and BA.UI.ToggleGrid then
            BA.UI.ToggleGrid()
        end
        return
    end
    if msg == "bar" or msg == "toggle" then
        if BA.PlayerClass() ~= "PALADIN" and BA.DB().paladinOnly ~= false then
            BA.Print("Buff Assignments Bar is Paladin-only. Disable 'Paladin Only' in Tracker -> Buff Tracker to use on other classes.")
            return
        end
        local db = BA.DB()
        db.showBuffBar = not (db.showBuffBar ~= false)
        BA.Print("Buff Bar " .. (db.showBuffBar and "shown." or "hidden."))
        if BA.UI and BA.UI.Refresh then
            BA.UI.Refresh()
        end
        return
    end
    if msg == "auto" or msg == "autoassign" then
        if not BA.CanOpenGrid() then
            BA.Print("Auto-Assign is Paladin-only (or Raid Leader / Assistant in a raid).")
            return
        end
        BA.AutoAssign()
        return
    end
    if msg == "spec" or msg == "specs" or msg == "diag" then
        BA.PrintSpecDiagnostics()
        return
    end
    if msg == "sync" then
        if not BA.CanOpenGrid() then
            BA.Print("Assignment sync is Paladin-only (or Raid Leader / Assistant in a raid).")
            return
        end
        BA.RequestSync()
        BA.Print("Requested assignment sync (PLPWR / PPF).")
        return
    end
    if msg == "lock" or msg == "unlock" then
        local db = BA.DB()
        db.lockBar = (msg == "lock")
        BA.Print("Buff Bar " .. (db.lockBar and "locked." or "unlocked."))
        if BA.UI and BA.UI.Refresh then
            BA.UI.Refresh()
        end
        return
    end
    BA.Print("Commands: /xpp (grid), /xpp bar, /xpp auto, /xpp spec, /xpp sync, /xpp lock|unlock, /xpp config")
end

SLASH_XIUSBUFFASSIGN1 = "/xpp"
SLASH_XIUSBUFFASSIGN2 = "/xpbuff"
SlashCmdList.XIUSBUFFASSIGN = HandleSlash

---------------------------------------------------------------------------
-- Event Driver (Zero Perpetual Idle Churn)
---------------------------------------------------------------------------

local evFrame = CreateFrame("Frame")
local evalPending = false
local inspectAcc = 0

local function QueueEvaluate(fast)
    if evalPending then
        return
    end
    evalPending = true
    if C_Timer and C_Timer.After then
        C_Timer.After(fast and 0.05 or 0.15, function()
            evalPending = false
            BA.Evaluate()
        end)
    else
        evalPending = false
        BA.Evaluate()
    end
end

evFrame:RegisterEvent("ADDON_LOADED")
evFrame:RegisterEvent("PLAYER_LOGIN")
evFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
evFrame:RegisterEvent("ZONE_CHANGED_NEW_AREA")
evFrame:RegisterEvent("GROUP_ROSTER_UPDATE")
evFrame:RegisterEvent("PLAYER_TARGET_CHANGED")
evFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
evFrame:RegisterEvent("UNIT_AURA")
evFrame:RegisterEvent("UNIT_SPELLCAST_SUCCEEDED")
evFrame:RegisterEvent("INSPECT_READY")
evFrame:RegisterEvent("CHAT_MSG_ADDON")

evFrame:SetScript("OnEvent", function(self, event, arg1, arg2, arg3, arg4)
    if event == "ADDON_LOADED" then
        if arg1 == addonName then
            BA.DB()
            BA.CharDB()
            RegisterSyncPrefixes()
            State.loaded = true
            self:UnregisterEvent("ADDON_LOADED")
        end
    elseif event == "PLAYER_LOGIN" then
        RegisterSyncPrefixes()
        EnsureBlessingNameIndex()
        BA.RefreshRoster()
        if BA.UI and BA.UI.Init then
            BA.UI.Init()
        end
        BA.Evaluate()
        BA.RequestSync()
        self:UnregisterEvent("PLAYER_LOGIN")
    elseif event == "PLAYER_ENTERING_WORLD" or event == "ZONE_CHANGED_NEW_AREA" then
        BA.RefreshRoster()
        QueueEvaluate(true)
        if C_Timer and C_Timer.After then
            C_Timer.After(1.0, function()
                BA.RefreshRoster()
                BA.Evaluate()
            end)
        end
    elseif event == "GROUP_ROSTER_UPDATE" then
        BA.RefreshRoster()
        QueueEvaluate()
        if #State.inspectQueue > 0 then
            self:SetScript("OnUpdate", function(f, elapsed)
                inspectAcc = inspectAcc + (elapsed or 0)
                if inspectAcc >= 1.5 then
                    inspectAcc = 0
                    if #State.inspectQueue == 0 then
                        f:SetScript("OnUpdate", nil)
                        return
                    end
                    ProcessInspectQueue()
                end
            end)
        end
    elseif event == "INSPECT_READY" then
        OnInspectReady(arg1)
    elseif event == "CHAT_MSG_ADDON" then
        OnAddonMessage(arg1, arg2, arg3, arg4)
    elseif event == "UNIT_AURA" then
        local u = SafeStr(arg1)
        if u and (u == "player" or u == "target" or find(u, "^party") or find(u, "^raid")) then
            InvalidateUnitEval(u)
            BA.Evaluate()
        end
    elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
        local u = SafeStr(arg1)
        if u == "player" then
            InvalidateUnitEval(nil)
            BA.Evaluate()
            QueueEvaluate(true)
        end
    elseif event == "PLAYER_TARGET_CHANGED" then
        QueueEvaluate()
    elseif event == "PLAYER_REGEN_ENABLED" then
        if BA.UI and BA.UI.FlushPending then
            BA.UI.FlushPending()
        end
        InvalidateUnitEval(nil)
        BA.Evaluate()
    end
end)

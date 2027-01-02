--[[
    Xius Tracker — Embedded Buff Tracker Core
    Namespace, XiusCore shared-service wrappers, SavedVariables migration,
    /xbt & /xbuff slash commands, and XiusSpellUpgrade bridge.
]]

local addonName, FBT = ...

local type = type
local pairs = pairs
local next = next
local pcall = pcall
local tostring = tostring
local lower = string.lower
local gsub = string.gsub
local match = string.match
local CreateFrame = CreateFrame

FBT.BuffTracker = FBT.BuffTracker or {}
local ns = FBT.BuffTracker

_G.XiusTracker = _G.XiusTracker or FBT
_G.XiusTracker.hasEmbeddedBuffTracker = true

ns.Const = ns.Const or {}
ns.State = ns.State or {}
ns.Fn = ns.Fn or {}
ns.Data = ns.Data or {}
ns.Engine = ns.Engine or {}
ns.Display = ns.Display or {}
ns.Options = ns.Options or {}
ns.Campfire = ns.Campfire or {}

local Const = ns.Const
local State = ns.State
local Fn = ns.Fn

Const.ADDON = addonName
Const.TITLE = "Xius Tracker — Buff Tracker"
Const.PREFIX = "|cffFFD100Xius Buff Tracker:|r "

Const.DEFAULTS = {
    enabled = true,
    clickable = true,
    rightClickSnooze = true,
    showSpellUpgrade = true,
    hideInCombat = false,
    trackMissingSeal = true,
    showInRested = true,
    showInOpenWorld = true,
    showInDungeon = true,
    showInRaid = true,
    showInPvP = true,
    readyCheckOnly = false,
    reagentRestedOnly = true,
    expiryMinutes = 1,
    shortBuffExpirySeconds = 10,
    battleShoutNoRage = "combat",
    repairThreshold = 20,
    groupCastMin = 3,
    iconStyle = "blizzard",
    iconSize = 42,
    iconAlpha = 100,
    spacing = 6,
    maxPerRow = 8,
    layout = "CENTER",
    showLabels = true,
    showTimers = true,
    showStackCount = true,
    showTooltips = true,
    glowMissing = true,
    glowExpiring = true,
    missingGlowColor = "gold",
    expiringGlowColor = "amber",
    soundAlert = false,
    alertSound = "raidWarning",
    categories = {
        raid = true,
        presence = true,
        self = true,
        pet = true,
        consumable = true,
        utility = true,
    },
    disabledBuffs = {},
    ignoredBuffs = {},
    pos = { "CENTER", "CENTER", 0, 170 },
    campfireHelper = true,
    campfirePos = { "TOP", "TOP", 0, -140 },
}

Const.CHAR_DEFAULTS = {
    showAllClasses = false,
    preferredBlessing = "might",
    preferredPaladinAura = "devotion",
    righteousFuryMode = "always",
    preferredShamanImbue = "windfury",
    preferredMageArmor = "ice",
    preferredMainPoison = 8679,
    preferredOffPoison = 2823,
    preferredDemon = 697,
    disabledBuffs = {},
}

State.db = nil
State.char = nil
State.loaded = false
State.testMode = false
State.playerClass = nil

---------------------------------------------------------------------------
-- XiusCore service accessors (zero duplicated scans)
---------------------------------------------------------------------------

local services = {}

function Fn.Core()
    return _G.XiusCore or _G.XiusUI
end

function Fn.Service(name)
    if services[name] ~= nil then
        return services[name] or nil
    end
    local core = Fn.Core()
    if type(core) == "table" and type(core.UseService) == "function" then
        local svc = core:UseService(name)
        services[name] = svc or false
        return svc
    end
    return nil
end

function Fn.Hidden(value)
    local svc = Fn.Service("SecretValue")
    if svc and svc.IsSecretTable then
        return svc:IsSecretTable(value)
    end
    if issecretvalue then
        local ok, s = pcall(issecretvalue, value)
        if ok and s then
            return true
        end
    end
    return false
end

function Fn.Readable(value, expectedType)
    if Fn.Hidden(value) then
        return nil
    end
    if expectedType and type(value) ~= expectedType then
        return nil
    end
    return value
end

function Fn.Num(value)
    value = Fn.Readable(value, "number")
    if not value or value ~= value or value >= math.huge or value <= -math.huge then
        return nil
    end
    return value
end

function Fn.Text(value)
    value = Fn.Readable(value, "string")
    if not value or not match(value, "%S") then
        return nil
    end
    return value
end

function Fn.SafeCall(fn, ...)
    if type(fn) ~= "function" then
        return nil
    end
    local ok, a, b, c, d = pcall(fn, ...)
    if not ok then
        return nil
    end
    return Fn.Readable(a), Fn.Readable(b), Fn.Readable(c), Fn.Readable(d)
end

function Fn.Print(msg)
    if type(DEFAULT_CHAT_FRAME) == "table" and DEFAULT_CHAT_FRAME.AddMessage then
        DEFAULT_CHAT_FRAME:AddMessage(Const.PREFIX .. tostring(msg or ""))
    end
end

function Fn.PlayerClass()
    if not State.playerClass and _G.UnitClass then
        local _, classFile = Fn.SafeCall(_G.UnitClass, "player")
        State.playerClass = Fn.Text(classFile)
    end
    return State.playerClass or ""
end

function Fn.SpellName(spellID)
    spellID = Fn.Num(spellID)
    if not spellID then
        return nil
    end
    if C_Spell and C_Spell.GetSpellName then
        return Fn.Text(Fn.SafeCall(C_Spell.GetSpellName, spellID))
    end
    if C_Spell and C_Spell.GetSpellInfo then
        local info = Fn.Readable(Fn.SafeCall(C_Spell.GetSpellInfo, spellID), "table")
        return info and Fn.Text(info.name) or nil
    end
    return nil
end

function Fn.SpellIcon(spellID)
    spellID = Fn.Num(spellID)
    if not spellID then
        return nil
    end
    if C_Spell and C_Spell.GetSpellTexture then
        return Fn.Num(Fn.SafeCall(C_Spell.GetSpellTexture, spellID))
    end
    if C_Spell and C_Spell.GetSpellInfo then
        local info = Fn.Readable(Fn.SafeCall(C_Spell.GetSpellInfo, spellID), "table")
        return info and Fn.Num(info.iconID) or nil
    end
    return nil
end

function Fn.ItemIcon(itemID)
    itemID = Fn.Num(itemID)
    if not itemID then
        return nil
    end
    if C_Item and C_Item.GetItemIconByID then
        return Fn.Num(Fn.SafeCall(C_Item.GetItemIconByID, itemID))
    end
    return nil
end

function Fn.ItemName(itemID)
    itemID = Fn.Num(itemID)
    if not itemID then
        return nil
    end
    if C_Item and C_Item.GetItemNameByID then
        return Fn.Text(Fn.SafeCall(C_Item.GetItemNameByID, itemID))
    end
    return nil
end

---------------------------------------------------------------------------
-- SavedVariables (stored under XiusXPRepTrackerDB.buffTracker &
-- XiusXPRepTrackerCharDB.buffTracker with one-time non-destructive migration)
---------------------------------------------------------------------------

local function CopyDefaults(src, dest)
    if type(src) ~= "table" then
        return dest
    end
    dest = dest or {}
    for k, v in pairs(src) do
        if type(v) == "table" then
            if type(dest[k]) ~= "table" then
                dest[k] = {}
            end
            CopyDefaults(v, dest[k])
        elseif dest[k] == nil then
            dest[k] = v
        end
    end
    return dest
end

function Fn.MigrateLegacyDB()
    if type(_G.XiusXPRepTrackerDB) ~= "table" then
        _G.XiusXPRepTrackerDB = {}
    end
    local root = _G.XiusXPRepTrackerDB
    if type(root.buffTracker) ~= "table" then
        root.buffTracker = {}
    end
    if not root.buffTrackerMigrated then
        local legacy = _G.XiusBuffTrackerDB
        if type(legacy) == "table" and next(legacy) ~= nil then
            -- Non-destructive copy: preserves any newer keys already in buffTracker
            CopyDefaults(legacy, root.buffTracker)
            root.buffTrackerMigrated = true
        elseif next(root.buffTracker) ~= nil then
            root.buffTrackerMigrated = true
        end
    end
    if root.buffTracker.campfireHelper == nil and type(root.campfireHelper) == "boolean" then
        root.buffTracker.campfireHelper = root.campfireHelper
    end

    if type(_G.XiusXPRepTrackerCharDB) ~= "table" then
        _G.XiusXPRepTrackerCharDB = {}
    end
    local charRoot = _G.XiusXPRepTrackerCharDB
    if type(charRoot.buffTracker) ~= "table" then
        charRoot.buffTracker = {}
    end
    if not charRoot.buffTrackerMigrated then
        local legacyChar = _G.XiusBuffTrackerCharDB
        if type(legacyChar) == "table" and next(legacyChar) ~= nil then
            CopyDefaults(legacyChar, charRoot.buffTracker)
            charRoot.buffTrackerMigrated = true
        elseif next(charRoot.buffTracker) ~= nil then
            charRoot.buffTrackerMigrated = true
        end
    end
end

function Fn.DB()
    Fn.MigrateLegacyDB()
    local bt = _G.XiusXPRepTrackerDB.buffTracker
    CopyDefaults(Const.DEFAULTS, bt)
    State.db = bt
    return State.db
end

function Fn.CharDB()
    Fn.MigrateLegacyDB()
    local cbt = _G.XiusXPRepTrackerCharDB.buffTracker
    CopyDefaults(Const.CHAR_DEFAULTS, cbt)
    State.char = cbt
    return State.char
end

function Fn.IsBuffEnabled(key, defaultEnabled)
    local db = Fn.DB()
    local char = Fn.CharDB()
    if char.disabledBuffs[key] ~= nil then
        return not char.disabledBuffs[key]
    end
    if db.disabledBuffs[key] ~= nil then
        return not db.disabledBuffs[key]
    end
    return defaultEnabled ~= false
end

function Fn.SetBuffEnabled(key, enabled)
    local db = Fn.DB()
    local char = Fn.CharDB()
    char.disabledBuffs[key] = nil
    db.disabledBuffs[key] = (not enabled) and true or false
    Fn.Refresh()
end

function Fn.IsBuffIgnored(key)
    if type(key) ~= "string" then
        return false
    end
    local db = Fn.DB()
    return type(db.ignoredBuffs) == "table" and db.ignoredBuffs[key] ~= nil
end

function Fn.IgnoreBuff(entry)
    if type(entry) ~= "table" or type(entry.key) ~= "string" then
        return
    end
    local db = Fn.DB()
    if type(db.ignoredBuffs) ~= "table" then
        db.ignoredBuffs = {}
    end
    local displayName = (entry.action and entry.action.label) or entry.name or entry.key
    db.ignoredBuffs[entry.key] = {
        name = displayName,
        icon = entry.icon,
        label = entry.label,
    }
    Fn.Print("Ignored " .. tostring(displayName) .. ". Re-enable in /xbt -> Ignored Buffs.")
    Fn.Refresh()
end

function Fn.UnignoreBuff(key)
    if type(key) ~= "string" then
        return
    end
    local db = Fn.DB()
    if type(db.ignoredBuffs) == "table" then
        db.ignoredBuffs[key] = nil
    end
    Fn.Refresh()
end

function Fn.RestoreAllIgnored()
    local db = Fn.DB()
    db.ignoredBuffs = {}
    Fn.Refresh()
end

function Fn.ResetDefaults()
    if type(_G.XiusXPRepTrackerDB) ~= "table" then
        _G.XiusXPRepTrackerDB = {}
    end
    if type(_G.XiusXPRepTrackerCharDB) ~= "table" then
        _G.XiusXPRepTrackerCharDB = {}
    end
    _G.XiusXPRepTrackerDB.buffTracker = {}
    _G.XiusXPRepTrackerDB.buffTrackerMigrated = true
    _G.XiusXPRepTrackerCharDB.buffTracker = {}
    _G.XiusXPRepTrackerCharDB.buffTrackerMigrated = true
    Fn.DB()
    Fn.CharDB()
    if ns.Display.ResetPosition then
        ns.Display.ResetPosition()
    end
    if ns.Campfire.ResetPosition then
        ns.Campfire.ResetPosition()
    end
    if ns.Campfire.ApplyEnabled then
        ns.Campfire.ApplyEnabled()
    end
    Fn.Refresh()
end

function Fn.Refresh()
    if ns.Engine.Refresh then
        ns.Engine.Refresh(true)
    end
end

---------------------------------------------------------------------------
-- Slash commands (/xbt, /xbuff)
---------------------------------------------------------------------------

local function SlashHandler(msg)
    msg = lower(gsub(tostring(msg or ""), "^%s+", ""))
    if msg == "test" or msg == "preview" then
        State.testMode = not State.testMode
        Fn.Print(State.testMode and "Preview mode enabled." or "Preview mode disabled.")
        Fn.Refresh()
        return
    end
    if msg == "clear" or msg == "unsnooze" then
        if ns.Engine.ClearSnoozes then
            ns.Engine.ClearSnoozes()
        end
        Fn.Print("Cleared all snoozed reminders.")
        return
    end
    if msg == "debug" then
        if ns.Engine.PrintDebug then
            ns.Engine.PrintDebug()
        end
        return
    end
    if msg == "reset" then
        if ns.Display.ResetPosition then
            ns.Display.ResetPosition()
        end
        Fn.Print("Position reset.")
        return
    end
    if ns.Options.Open then
        ns.Options.Open()
    end
end

SLASH_XIUSBUFFTRACKER1 = "/xbt"
SLASH_XIUSBUFFTRACKER2 = "/xbuff"
SlashCmdList.XIUSBUFFTRACKER = SlashHandler

SLASH_XIUSBTSEALDEBUG1 = "/xbtsealdebug"
SlashCmdList.XIUSBTSEALDEBUG = function()
    if ns.Engine.SealDebug then ns.Engine.SealDebug() end
end

---------------------------------------------------------------------------
-- Lifecycle
---------------------------------------------------------------------------

local boot = CreateFrame("Frame")
boot:RegisterEvent("ADDON_LOADED")
boot:RegisterEvent("PLAYER_LOGIN")
boot:SetScript("OnEvent", function(self, event, name)
    if event == "ADDON_LOADED" then
        if name == addonName then
            Fn.DB()
            Fn.CharDB()
            Fn.PlayerClass()
            State.loaded = true
            if ns.Display.OnLoaded then
                ns.Display.OnLoaded()
            end
            if ns.Engine.OnLoaded then
                ns.Engine.OnLoaded()
            end
            if ns.Campfire.OnLoaded then
                ns.Campfire.OnLoaded()
            end
            _G.XiusBuffTracker = _G.XiusBuffTracker or {}
            _G.XiusBuffTracker.SetSpellUpgradeStatus = function(count, onClickFn)
                if ns.Engine.SetSpellUpgradeStatus then
                    ns.Engine.SetSpellUpgradeStatus(count, onClickFn)
                end
            end
            _G.XiusBuffTracker_SetSpellUpgradeStatus = _G.XiusBuffTracker.SetSpellUpgradeStatus
            self:UnregisterEvent("ADDON_LOADED")
        end
    elseif event == "PLAYER_LOGIN" then
        Fn.MigrateLegacyDB()
        if ns.Display.RegisterMover then
            ns.Display.RegisterMover()
        end
        if ns.Campfire.RegisterMover then
            ns.Campfire.RegisterMover()
        end
        if ns.Campfire.ApplyEnabled then
            ns.Campfire.ApplyEnabled()
        end
        Fn.Refresh()
        self:UnregisterEvent("PLAYER_LOGIN")
    end
end)

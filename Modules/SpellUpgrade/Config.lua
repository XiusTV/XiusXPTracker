--[[
    Xius Tracker — Embedded Spell Upgrade Config & SavedVariables Migration
    Per-character settings stored under XiusXPRepTrackerCharDB.spellUpgrade
    with one-time non-destructive migration from legacy XiusSpellUpgradeDB.
]]

local addonName, FBT = ...
FBT.SpellUpgrade = FBT.SpellUpgrade or {}
local NS = FBT.SpellUpgrade

_G.XiusTracker = _G.XiusTracker or FBT
_G.XiusTracker.hasEmbeddedSpellUpgrade = true

local pairs = pairs
local next = next
local type = type
local tostring = tostring
local pcall = pcall
local GetServerTime = GetServerTime
local time = time
local GetTime = GetTime
local InCombatLockdown = InCombatLockdown

NS.ADDON = addonName or "XiusXPRepTracker"
NS.TITLE = "Xius Spell Upgrade"
NS.ICON = "Interface\\Icons\\INV_Misc_Book_09"

local function Secrets()
    if NS.secrets then
        return NS.secrets
    end
    local core = _G.XiusCore
    if core and core.UseService then
        NS.secrets = core:UseService("SecretValue") or false
        if NS.secrets then
            return NS.secrets
        end
    end
end

---@secret-guard value is-secret
function NS.IsSecret(value)
    if value == nil then
        return false
    end
    local svc = Secrets()
    if svc and svc.IsSecret then
        return svc:IsSecret(value)
    end
    local ui = _G.XiusCore
    if ui and ui.Hidden then
        return ui:Hidden(value) and true or false
    end
    if issecretvalue then
        local ok, secret = pcall(issecretvalue, value)
        if ok then
            if secret then
                return true
            end
        elseif type(secret) == "string" and string.find(secret, "secret", 1, true) then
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
        if not ok and type(can) == "string" and string.find(can, "secret", 1, true) then
            return true
        end
    end
    return false
end

function NS.PlainNumber(value)
    local svc = Secrets()
    if svc and svc.ReadableNumber then
        return svc:ReadableNumber(value)
    end
    if value == nil or NS.IsSecret(value) or type(value) ~= "number" then
        return nil
    end
    return value
end

function NS.PlainString(value)
    local svc = Secrets()
    if svc and svc.ReadableString then
        return svc:ReadableString(value)
    end
    if value == nil or NS.IsSecret(value) or type(value) ~= "string" then
        return nil
    end
    return value
end

NS.DEFAULTS = {
    enabled = true,
    openAfterTrainer = true,
    warnSelf = false,
    whisperGroup = false,
    protected = {},
    ignoredAlly = {},
    allyChainAt = {},
    allyPlayerAt = {},
}

function NS.Print(message)
    if DEFAULT_CHAT_FRAME then
        DEFAULT_CHAT_FRAME:AddMessage("|cffFFD100[Xius Spell Upgrade]|r " .. tostring(message))
    end
end

function NS.Now()
    if GetServerTime then
        local ok, value = pcall(GetServerTime)
        if ok and type(value) == "number" and value > 0 then
            return value
        end
    end
    if time then
        local ok, value = pcall(time)
        if ok and type(value) == "number" and value > 0 then
            return value
        end
    end
    return GetTime and GetTime() or 0
end

local function CopyNonDestructive(src, dest)
    if type(src) ~= "table" then
        return dest
    end
    dest = dest or {}
    for key, value in pairs(src) do
        if type(value) == "table" then
            if type(dest[key]) ~= "table" then
                dest[key] = {}
            end
            CopyNonDestructive(value, dest[key])
        elseif dest[key] == nil then
            dest[key] = value
        end
    end
    return dest
end

local function FillDefaults(db)
    local defaults = NS.DEFAULTS or {}
    for key, value in pairs(defaults) do
        if db[key] == nil then
            if type(value) == "table" then
                db[key] = {}
            else
                db[key] = value
            end
        elseif type(value) == "table" and type(db[key]) ~= "table" then
            db[key] = {}
        end
    end
    if type(db.protected) ~= "table" then
        db.protected = {}
    end
    if type(db.ignoredAlly) ~= "table" then
        db.ignoredAlly = {}
    end
    if type(db.allyChainAt) ~= "table" then
        db.allyChainAt = {}
    end
    if type(db.allyPlayerAt) ~= "table" then
        db.allyPlayerAt = {}
    end
    db.locked = nil
    db.point = nil
    db.width = nil
    db.height = nil
end

local function PruneStamps(bucket, maxAge)
    if type(bucket) ~= "table" then
        return
    end
    local now = NS.Now()
    for key, stamp in pairs(bucket) do
        if type(stamp) ~= "number" or (now - stamp) >= maxAge then
            bucket[key] = nil
        end
    end
end

function NS.InitDB()
    if type(_G.XiusXPRepTrackerCharDB) ~= "table" then
        _G.XiusXPRepTrackerCharDB = {}
    end
    local charRoot = _G.XiusXPRepTrackerCharDB
    if type(charRoot.spellUpgrade) ~= "table" then
        charRoot.spellUpgrade = {}
    end
    -- One-time non-destructive migration from legacy XiusSpellUpgradeDB
    if not charRoot.spellUpgradeMigrated then
        local legacy = _G.XiusSpellUpgradeDB
        if type(legacy) == "table" and next(legacy) ~= nil then
            CopyNonDestructive(legacy, charRoot.spellUpgrade)
            charRoot.spellUpgradeMigrated = true
        elseif next(charRoot.spellUpgrade) ~= nil then
            charRoot.spellUpgradeMigrated = true
        end
    end
    local db = charRoot.spellUpgrade
    FillDefaults(db)
    PruneStamps(db.allyChainAt, 1200)
    PruneStamps(db.allyPlayerAt, 60)
    NS.db = db
    return NS.db
end

function NS.Notify(key)
    if NS.SyncEvents then
        NS.SyncEvents()
    end
    if key == "warnSelf" and NS.db then
        if NS.db.warnSelf then
            NS.Print("Your own outdated casts will be mentioned in chat.")
        else
            NS.Print("Your own outdated-cast chat lines are off.")
        end
    elseif key == "whisperGroup" and NS.db then
        if NS.db.whisperGroup then
            NS.Print("Group and raid outdated-rank whispers are on.")
        else
            NS.Print("Group and raid outdated-rank whispers are off.")
        end
    elseif key == "enabled" and NS.db then
        if NS.db.enabled == false then
            NS.Print("Spell Upgrade is paused. Turn it back on in Xius Core -> Tracker -> Spell Upgrade.")
            if NS.ClearOverlays then
                NS.ClearOverlays()
            end
        elseif NS.ScanBars then
            NS.ScanBars(true)
        end
    end
end

function NS.OpenSettings()
    local core = _G.XiusCore
    if NS.combat == nil and core and core.UseService then
        NS.combat = core:UseService("CombatGate") or false
    end
    local gate = NS.combat
    local locked = false
    if gate and gate.InCombat then
        locked = gate:InCombat()
    elseif InCombatLockdown then
        local ok, value = pcall(InCombatLockdown)
        if not ok or NS.IsSecret(value) then
            locked = true
        else
            locked = value and true or false
        end
    end
    if locked then
        NS.Print("Settings open after combat.")
        if gate and gate.Defer then
            gate:Defer("xsu-open-settings", function()
                NS.OpenSettings()
            end)
        end
        return
    end
    if FBT.OpenOptions then
        FBT:OpenOptions("spellupgrade")
        return
    end
    local Lib = _G.XiusCoreSettingsLib
    if Lib and Lib.OpenModule then
        Lib:OpenModule("XPRep", "spellupgrade")
    end
end

NS.InitDB()

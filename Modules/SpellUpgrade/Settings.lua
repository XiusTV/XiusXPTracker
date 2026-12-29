--[[
    Xius Tracker — Embedded Spell Upgrade Options Tab
    Renders Spell Upgrade settings, pending bar upgrades, and kept ranks
    inside the Xius Core -> Tracker -> Spell Upgrade tab.
]]

local _, FBT = ...
FBT.SpellUpgrade = FBT.SpellUpgrade or {}
local NS = FBT.SpellUpgrade

local pairs = pairs
local type = type
local wipe = wipe or function(t)
    for k in pairs(t) do
        t[k] = nil
    end
    return t
end

local function SettingsLib()
    return _G.XiusCoreSettingsLib or _G.XiusUISettingsLib
end

local function DB()
    if not NS.db then
        NS.InitDB()
    end
    return NS.db
end

local function Flag(key)
    local db = DB()
    if not db or db[key] == nil then
        local defaults = NS.DEFAULTS or {}
        return defaults[key] and true or false
    end
    return db[key] and true or false
end

local function SetFlag(key, value)
    local db = DB()
    if not db then
        return
    end
    db[key] = value and true or false
    if NS.Notify then
        NS.Notify(key)
    end
end

local function ResetSpellDefaults()
    local db = DB()
    if not db or not NS.DEFAULTS then
        return
    end
    db.enabled = true
    db.openAfterTrainer = true
    db.warnSelf = false
    db.whisperGroup = false
    if NS.SyncEvents then
        NS.SyncEvents()
    end
    NS.Print("Spell Upgrade switches restored. Kept ranks were left as they are.")
    local Lib = SettingsLib()
    if Lib and Lib.RefreshPage then
        Lib:RefreshPage()
    end
end

NS.label = "Spell Upgrade"
NS.ResetDefaults = ResetSpellDefaults
NS.ApplySettings = function()
    if NS.SyncEvents then
        NS.SyncEvents()
    end
    if NS.RefreshWindow then
        NS.RefreshWindow()
    end
end

function NS.BuildTab(host, api)
    api:AddSection("Spell Upgrade")
    api:AddCheckbox("Enable Spell Upgrade", function()
        return Flag("enabled")
    end, function(value)
        SetFlag("enabled", value)
    end, "Turns scanning, upgrading, and both reminders on or off.")
    api:AddCheckbox("Open after a trainer when upgrades are waiting", function()
        return Flag("openAfterTrainer")
    end, function(value)
        SetFlag("openAfterTrainer", value)
    end, "After you close a class trainer, opens Xius Core to Tracker -> Spell Upgrade if a bar still holds an older rank.")

    api:AddSection("Reminders")
    api:AddCheckbox("Tell me in chat when I cast an outdated rank", function()
        return Flag("warnSelf")
    end, function(value)
        SetFlag("warnSelf", value)
    end, "Prints one chat line when you cast a rank lower than the one in your spellbook. Ranks you marked Keep stay quiet.")
    api:AddCheckbox("Whisper group or raid members about outdated ranks", function()
        return Flag("whisperGroup")
    end, function(value)
        SetFlag("whisperGroup", value)
    end, "Whispers party/raid members about outdated ranks. /xspell ignore <spellID> skips one; /xspell allow puts it back.")

    api:AddButtonGroup({
        {
            text = "Scan Bars Now",
            width = 120,
            onClick = function()
                if NS.ScanBars then
                    NS.ScanBars(true)
                end
            end,
        },
        {
            text = "Clear whisper ignore list",
            width = 165,
            onClick = function()
                local db = DB()
                if db and type(db.ignoredAlly) == "table" then
                    wipe(db.ignoredAlly)
                end
                NS.Print("Group whisper ignore list cleared.")
            end,
        },
        {
            text = "Defaults",
            width = 100,
            onClick = ResetSpellDefaults,
        },
    })

    if NS.BuildUpgradesTab then
        api:AddSection("Outdated Action-Bar Spells")
        NS.BuildUpgradesTab(host, api)
    end

    if NS.BuildKeptTab then
        api:AddSection("Kept Ranks (Protected)")
        NS.BuildKeptTab(host, api)
    end
end

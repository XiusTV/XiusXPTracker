--[[
    Xius Tracker — Embedded Buff Tracker Options Tab
    Renders all Buff Tracker settings inside the Xius Core -> Tracker -> Buff Tracker tab.
]]

local _, FBT = ...
local ns = FBT.BuffTracker

local Options = ns.Options
local Data = ns.Data
local Fn = ns.Fn
local State = ns.State

local ICON_STYLE_ITEMS = {
    { value = "blizzard", text = "Blizzard Action Button" },
    { value = "clean",    text = "Clean Border" },
}

local LAYOUT_ITEMS = {
    { value = "CENTER",   text = "Centered" },
    { value = "LEFT",     text = "Left to Right" },
    { value = "VERTICAL", text = "Vertical" },
}

local GLOW_COLOR_ITEMS = {
    { value = "gold",    text = "Gold" },
    { value = "amber",   text = "Amber" },
    { value = "crimson", text = "Crimson" },
    { value = "cyan",    text = "Cyan" },
    { value = "green",   text = "Green" },
    { value = "white",   text = "White" },
}

local SOUND_ITEMS = {
    { value = "raidWarning", text = "Raid Warning" },
    { value = "readyCheck",  text = "Ready Check" },
    { value = "tell",        text = "Whisper Chime" },
    { value = "ping",        text = "Map Ping" },
}

local BLESSING_ITEMS = {
    { value = "might",  text = "Blessing of Might" },
    { value = "wisdom", text = "Blessing of Wisdom" },
    { value = "kings",  text = "Blessing of Kings" },
}

local AURA_ITEMS = {
    { value = "devotion",      text = "Devotion Aura" },
    { value = "retribution",   text = "Retribution Aura" },
    { value = "concentration", text = "Concentration Aura" },
    { value = "sanctity",      text = "Sanctity Aura" },
    { value = "shadow",        text = "Shadow Resistance Aura" },
    { value = "frost",         text = "Frost Resistance Aura" },
    { value = "fire",          text = "Fire Resistance Aura" },
}

local IMBUE_ITEMS = {
    { value = "windfury",    text = "Windfury Weapon" },
    { value = "flametongue", text = "Flametongue Weapon" },
    { value = "rockbiter",   text = "Rockbiter Weapon" },
    { value = "frostbrand",  text = "Frostbrand Weapon" },
}

local MAGE_ARMOR_ITEMS = {
    { value = "ice",  text = "Ice / Frost Armor" },
    { value = "mage", text = "Mage Armor" },
}

local POISON_ITEMS = {
    { value = 8679,  text = "Instant Poison" },
    { value = 2823,  text = "Deadly Poison" },
    { value = 13219, text = "Wound Poison" },
    { value = 3408,  text = "Crippling Poison" },
    { value = 5761,  text = "Mind-numbing Poison" },
}

local DEMON_ITEMS = {
    { value = 697, text = "Voidwalker" },
    { value = 691, text = "Felhunter" },
    { value = 688, text = "Imp" },
    { value = 712, text = "Succubus" },
    { value = 713, text = "Incubus" },
}

local CLASS_ORDER = {
    "DRUID", "HUNTER", "MAGE", "PALADIN", "PRIEST", "ROGUE", "SHAMAN", "WARLOCK", "WARRIOR",
}

local CLASS_META = {
    DRUID   = { name = "Druid",   hex = "FF7C0A" },
    HUNTER  = { name = "Hunter",  hex = "AAD372" },
    MAGE    = { name = "Mage",    hex = "3FC7EB" },
    PALADIN = { name = "Paladin", hex = "F48CBA" },
    PRIEST  = { name = "Priest",  hex = "FFFFFF" },
    ROGUE   = { name = "Rogue",   hex = "FFF468" },
    SHAMAN  = { name = "Shaman",  hex = "0070DD" },
    WARLOCK = { name = "Warlock", hex = "8788EE" },
    WARRIOR = { name = "Warrior", hex = "C69B6D" },
}

local function SettingsLib()
    return _G.XiusCoreSettingsLib or _G.XiusUISettingsLib
end

local function RefreshTrackerPage()
    local Lib = SettingsLib()
    if not (Lib and Lib.ShowPage and Lib.page == "XPRep" and Lib.frame and Lib.frame:IsShown()) then
        return
    end
    Lib:ShowPage("XPRep", true)
end

local function IconPrefix(iconID)
    if not iconID then
        return ""
    end
    return "|T" .. tostring(iconID) .. ":16:16:0:0:64:64:4:60:4:60|t  "
end

local function ClassHeaderText(classToken)
    local meta = CLASS_META[classToken]
    if not meta then
        return tostring(classToken or "")
    end
    return "|cff" .. meta.hex .. meta.name .. "|r"
end

local function AddBuffCheckbox(api, def)
    local key = def.key
    local defOn = def.defaultEnabled
    local icon = (def.castRanks and def.castRanks[1] and Fn.SpellIcon(def.castRanks[1])) or def.icon
    local label = IconPrefix(icon) .. (def.name or key)
    api:AddCheckbox(label, function()
        return Fn.IsBuffEnabled(key, defOn)
    end, function(v)
        Fn.SetBuffEnabled(key, v)
    end)
end

local function AddClassPreferences(api, classToken, char)
    if classToken == "PALADIN" then
        api:AddCheckbox("Track Missing Seal in Combat", function() return Fn.DB().trackMissingSeal ~= false end, function(v) Fn.DB().trackMissingSeal = v and true or false; Fn.Refresh() end)
        api:AddDropdown("Preferred Blessing", BLESSING_ITEMS, function() return char.preferredBlessing or "might" end, function(v) char.preferredBlessing = v; Fn.Refresh() end)
        api:AddDropdown("Preferred Aura", AURA_ITEMS, function() return char.preferredPaladinAura or "devotion" end, function(v) char.preferredPaladinAura = v; Fn.Refresh() end)
    elseif classToken == "SHAMAN" then
        api:AddDropdown("Preferred Weapon Imbue", IMBUE_ITEMS, function() return char.preferredShamanImbue or "windfury" end, function(v) char.preferredShamanImbue = v; Fn.Refresh() end)
    elseif classToken == "MAGE" then
        api:AddDropdown("Preferred Armor", MAGE_ARMOR_ITEMS, function() return char.preferredMageArmor or "ice" end, function(v) char.preferredMageArmor = v; Fn.Refresh() end)
    elseif classToken == "ROGUE" then
        api:AddDropdown("Main-Hand Poison", POISON_ITEMS, function() return char.preferredMainPoison or 8679 end, function(v) char.preferredMainPoison = v; Fn.Refresh() end)
        api:AddDropdown("Off-Hand Poison", POISON_ITEMS, function() return char.preferredOffPoison or 2823 end, function(v) char.preferredOffPoison = v; Fn.Refresh() end)
    elseif classToken == "WARLOCK" then
        api:AddDropdown("Preferred Demon", DEMON_ITEMS, function() return char.preferredDemon or 697 end, function(v) char.preferredDemon = v; Fn.Refresh() end)
    end
end

local function BuildGeneralSection(api, db)
    api:AddSection("Buff Tracker")
    api:AddCheckbox("Enable Buff Tracker", function()
        return db.enabled ~= false
    end, function(v)
        db.enabled = v and true or false
        Fn.Refresh()
    end)
    api:AddCheckbox("Click icon to cast buff / use item", function()
        return db.clickable ~= false
    end, function(v)
        db.clickable = v and true or false
        Fn.Refresh()
    end)
    api:AddCheckbox("Right-click icon to snooze for session", function()
        return db.rightClickSnooze ~= false
    end, function(v)
        db.rightClickSnooze = v and true or false
        Fn.Refresh()
    end)
    api:AddCheckbox("Show hover tooltips", function()
        return db.showTooltips ~= false
    end, function(v)
        db.showTooltips = v and true or false
    end)
    api:AddCheckbox("Show Spell Upgrade reminder", function()
        return db.showSpellUpgrade ~= false
    end, function(v)
        db.showSpellUpgrade = v and true or false
        Fn.Refresh()
    end, "Show a green up-arrow slot on the tracker bar when Xius Spell Upgrade detects outdated ranks on your action bars.")

    api:AddSection("Visibility & Ready Check")
    api:AddCheckbox("Open World", function() return db.showInOpenWorld ~= false end, function(v) db.showInOpenWorld = v and true or false; Fn.Refresh() end)
    api:AddCheckbox("Dungeons", function() return db.showInDungeon ~= false end, function(v) db.showInDungeon = v and true or false; Fn.Refresh() end)
    api:AddCheckbox("Raids", function() return db.showInRaid ~= false end, function(v) db.showInRaid = v and true or false; Fn.Refresh() end)
    api:AddCheckbox("PvP / Battlegrounds", function() return db.showInPvP ~= false end, function(v) db.showInPvP = v and true or false; Fn.Refresh() end)
    api:AddCheckbox("Show in rested areas", function() return db.showInRested ~= false end, function(v) db.showInRested = v and true or false; Fn.Refresh() end)
    api:AddCheckbox("Hide in combat", function() return db.hideInCombat == true end, function(v) db.hideInCombat = v and true or false; Fn.Refresh() end)
    api:AddCheckbox("Only during Ready Check", function() return db.readyCheckOnly == true end, function(v) db.readyCheckOnly = v and true or false; Fn.Refresh() end)
    api:AddCheckbox("Low reagent warning only in rested areas", function() return db.reagentRestedOnly ~= false end, function(v) db.reagentRestedOnly = v and true or false; Fn.Refresh() end)

    api:AddSection("Thresholds & Campfire")
    api:AddSlider("Expiry warning (minutes)", 0, 15, 1, function() return db.expiryMinutes or 1 end, function(v) db.expiryMinutes = v; Fn.Refresh() end)
    api:AddSlider("Short buff expiry (seconds)", 5, 45, 5, function() return db.shortBuffExpirySeconds or 10 end, function(v) db.shortBuffExpirySeconds = v; Fn.Refresh() end)
    api:AddSlider("Group buff minimum missing", 2, 5, 1, function() return db.groupCastMin or 3 end, function(v) db.groupCastMin = v; Fn.Refresh() end)
    api:AddSlider("Repair durability threshold (%)", 5, 50, 5, function() return db.repairThreshold or 20 end, function(v) db.repairThreshold = v; Fn.Refresh() end)
    api:AddCheckbox("Campfire helper", function()
        return db.campfireHelper ~= false
    end, function(v)
        db.campfireHelper = v and true or false
        if ns.Campfire and ns.Campfire.ApplyEnabled then
            ns.Campfire.ApplyEnabled()
        end
    end, "Shows the nearby campfire sit countdown and camp buff time. Unlock Frames in /xius to move it.")

    api:AddSection("Actions")
    api:AddButtonGroup({
        gap = 6,
        buttons = {
            {
                text = State.testMode and "Stop Preview" or "Preview Icons",
                width = 116,
                onClick = function()
                    State.testMode = not State.testMode
                    Fn.Refresh()
                    RefreshTrackerPage()
                end,
            },
            {
                text = "Clear Snoozes",
                width = 110,
                onClick = function()
                    if ns.Engine.ClearSnoozes then
                        ns.Engine.ClearSnoozes()
                    end
                end,
            },
            {
                text = "Reset Position",
                width = 110,
                onClick = function()
                    if ns.Display.ResetPosition then
                        ns.Display.ResetPosition()
                    end
                    if ns.Campfire.ResetPosition then
                        ns.Campfire.ResetPosition()
                    end
                end,
            },
            {
                text = "Defaults",
                width = 92,
                onClick = function()
                    Fn.ResetDefaults()
                    RefreshTrackerPage()
                end,
            },
        },
    })
end

local function BuildAppearanceAndAlertsSection(api, db)
    api:AddSection("Appearance & Layout")
    api:AddDropdown("Icon style", ICON_STYLE_ITEMS, function() return db.iconStyle or "blizzard" end, function(v) db.iconStyle = v; Fn.Refresh() end)
    api:AddDropdown("Growth direction", LAYOUT_ITEMS, function() return db.layout or "CENTER" end, function(v) db.layout = v; Fn.Refresh() end)
    api:AddSlider("Icon size", 28, 64, 2, function() return db.iconSize or 42 end, function(v) db.iconSize = v; Fn.Refresh() end)
    api:AddSlider("Icon opacity (%)", 30, 100, 5, function() return db.iconAlpha or 100 end, function(v) db.iconAlpha = v; Fn.Refresh() end)
    api:AddSlider("Icon spacing", 2, 16, 1, function() return db.spacing or 6 end, function(v) db.spacing = v; Fn.Refresh() end)
    api:AddSlider("Max icons per row", 2, 12, 1, function() return db.maxPerRow or 8 end, function(v) db.maxPerRow = v; Fn.Refresh() end)
    api:AddCheckbox("Show labels under icons", function() return db.showLabels ~= false end, function(v) db.showLabels = v and true or false; Fn.Refresh() end)
    api:AddCheckbox("Show timer / missing count on icon", function() return db.showTimers ~= false end, function(v) db.showTimers = v and true or false; Fn.Refresh() end)
    api:AddCheckbox("Show bag stack count", function() return db.showStackCount ~= false end, function(v) db.showStackCount = v and true or false; Fn.Refresh() end)

    api:AddSection("Alerts & Glow")
    api:AddCheckbox("Pulse glow on missing buffs", function() return db.glowMissing ~= false end, function(v) db.glowMissing = v and true or false; Fn.Refresh() end)
    api:AddDropdown("Missing glow color", GLOW_COLOR_ITEMS, function() return db.missingGlowColor or "gold" end, function(v) db.missingGlowColor = v; Fn.Refresh() end)
    api:AddCheckbox("Pulse glow on expiring buffs", function() return db.glowExpiring ~= false end, function(v) db.glowExpiring = v and true or false; Fn.Refresh() end)
    api:AddDropdown("Expiring glow color", GLOW_COLOR_ITEMS, function() return db.expiringGlowColor or "amber" end, function(v) db.expiringGlowColor = v; Fn.Refresh() end)
    api:AddCheckbox("Play sound on missing buff", function() return db.soundAlert == true end, function(v) db.soundAlert = v and true or false; Fn.Refresh() end)
    api:AddDropdown("Alert sound", SOUND_ITEMS, function() return db.alertSound or "raidWarning" end, function(v) db.alertSound = v; Fn.Refresh() end)
end

local function BuildBuffsSection(api, db)
    local char = Fn.CharDB()
    local pClass = Fn.PlayerClass()

    api:AddSection("Tracked Categories")
    for i = 1, #Data.CATEGORIES do
        local cat = Data.CATEGORIES[i]
        api:AddCheckbox(cat.label, function()
            return db.categories[cat.key] ~= false
        end, function(v)
            db.categories[cat.key] = v and true or false
            Fn.Refresh()
        end)
    end

    local byClass = {}
    local sharedConsumables = {}
    local sharedUtility = {}
    for i = 1, #Data.BUFFS do
        local def = Data.BUFFS[i]
        if def.class then
            byClass[def.class] = byClass[def.class] or {}
            byClass[def.class][#byClass[def.class] + 1] = def
        elseif def.category == "consumable" then
            sharedConsumables[#sharedConsumables + 1] = def
        else
            sharedUtility[#sharedUtility + 1] = def
        end
    end

    if pClass ~= "" and byClass[pClass] then
        api:AddSection(ClassHeaderText(pClass) .. " Buffs")
        AddClassPreferences(api, pClass, char)
        for i = 1, #byClass[pClass] do
            AddBuffCheckbox(api, byClass[pClass][i])
        end
    end

    if #sharedConsumables > 0 then
        api:AddSection("Consumables & Weapons")
        for i = 1, #sharedConsumables do
            AddBuffCheckbox(api, sharedConsumables[i])
        end
    end

    if #sharedUtility > 0 then
        api:AddSection("Pets & Utility")
        for i = 1, #sharedUtility do
            AddBuffCheckbox(api, sharedUtility[i])
        end
    end

    api:AddSection("Ignored Buffs")
    local ignoredList = {}
    if type(db.ignoredBuffs) == "table" then
        for k, info in pairs(db.ignoredBuffs) do
            ignoredList[#ignoredList + 1] = {
                key = k,
                name = (type(info) == "table" and info.name) or tostring(k),
                icon = type(info) == "table" and info.icon or nil,
            }
        end
    end
    table.sort(ignoredList, function(a, b)
        return tostring(a.name) < tostring(b.name)
    end)
    if #ignoredList == 0 then
        api:AddNote("No permanently ignored buffs. Ctrl+Right-Click any tracker icon to ignore it.")
    else
        for i = 1, #ignoredList do
            local item = ignoredList[i]
            local k = item.key
            api:AddButtonRow(IconPrefix(item.icon) .. item.name, "Re-enable", function()
                Fn.UnignoreBuff(k)
                RefreshTrackerPage()
            end)
        end
        if #ignoredList > 1 then
            api:AddButtonRow("Restore all permanently ignored buffs", "Restore All", function()
                Fn.RestoreAllIgnored()
                RefreshTrackerPage()
            end)
        end
    end

    api:AddSection("Other Classes")
    api:AddCheckbox("Show other classes", function()
        return char.showAllClasses == true
    end, function(v)
        char.showAllClasses = v and true or false
        RefreshTrackerPage()
    end)

    if char.showAllClasses then
        for i = 1, #CLASS_ORDER do
            local cls = CLASS_ORDER[i]
            if cls ~= pClass and byClass[cls] and #byClass[cls] > 0 then
                api:AddSection(ClassHeaderText(cls))
                for j = 1, #byClass[cls] do
                    AddBuffCheckbox(api, byClass[cls][j])
                end
            end
        end
    end
end

function Options.BuildTab(api)
    local db = Fn.DB()
    if FBT.BuffAssignments and FBT.BuffAssignments.UI and FBT.BuffAssignments.UI.BuildSettingsSection then
        FBT.BuffAssignments.UI.BuildSettingsSection(api)
    end
    BuildGeneralSection(api, db)
    BuildAppearanceAndAlertsSection(api, db)
    BuildBuffsSection(api, db)
end

function Options.Open()
    if FBT.OpenOptions then
        FBT:OpenOptions("bufftracker")
        return
    end
    local Lib = SettingsLib()
    if Lib and Lib.OpenModule then
        Lib:OpenModule("XPRep", "bufftracker")
    end
end

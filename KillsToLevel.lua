--[[
    Xius Tracker — Kills to Level samples
    Remembers recent XP from kills of each mob name.
    Xius Tooltip draws the mob tooltip line when that addon is loaded.
    Otherwise this file adds the line itself.
]]

local _, FBT = ...

local type = type
local pcall = pcall
local tonumber = tonumber
local floor = math.floor
local ceil = math.ceil
local max = math.max
local CreateFrame = CreateFrame

local samples = {}
_G.XiusTrackerKillXP = samples

local function DB()
    return FBT and FBT.db
end

local function Enabled()
    local db = DB()
    return not db or db.killsToLevelTip ~= false
end

local function TooltipLoaded()
    if C_AddOns and C_AddOns.IsAddOnLoaded then
        local ok, loaded = pcall(C_AddOns.IsAddOnLoaded, "XiusTooltip")
        if ok and loaded then
            return true
        end
    end
    return false
end

local function Record(message)
    if type(message) ~= "string" then
        return
    end
    if type(canaccessvalue) == "function" and not canaccessvalue(message) then
        return
    end
    local name, xp = message:match("^(.-) dies, you gain (%d+) experience")
    xp = tonumber(xp)
    if type(name) ~= "string" or not xp or xp <= 0 then
        return
    end
    if type(canaccessvalue) == "function" and not canaccessvalue(name) then
        return
    end
    samples[name] = xp
end

local function IsTrivialColor(mobLevel)
    if type(GetQuestDifficultyColor) ~= "function" then
        return false
    end
    local ok, color = pcall(GetQuestDifficultyColor, mobLevel)
    if not ok or type(color) ~= "table" then
        return false
    end
    if color.font == "QuestDifficulty_Trivial" then
        return true
    end
    local trivial = type(QuestDifficultyColors) == "table" and QuestDifficultyColors["trivial"] or nil
    local tr = (type(trivial) == "table" and type(trivial.r) == "number") and trivial.r or 0.5
    local tg = (type(trivial) == "table" and type(trivial.g) == "number") and trivial.g or 0.5
    local tb = (type(trivial) == "table" and type(trivial.b) == "number") and trivial.b or 0.5
    if type(color.r) == "number" and type(color.g) == "number" and type(color.b) == "number" then
        return math.abs(color.r - tr) < 0.01 and math.abs(color.g - tg) < 0.01 and math.abs(color.b - tb) < 0.01
    end
    return false
end

local function EstimateXP(unit, level, mob)
    if type(level) ~= "number" or type(mob) ~= "number" or mob <= 0 then
        return nil
    end
    local base = level * 5 + 45
    if mob >= level then
        base = base * (1 + 0.05 * math.min(mob - level, 4))
    else
        base = base * math.max(0.1, 1 - (level - mob) * 0.1)
    end
    local class = UnitClassification and UnitClassification(unit)
    if class == "elite" or class == "rareelite" or class == "worldboss" then
        base = base * 2
    end
    return max(1, floor(base + 0.5))
end

function FBT.KillsToLevelLine(unit)
    if not Enabled() or not unit then
        return nil
    end
    if UnitIsPlayer and UnitIsPlayer(unit) then
        return nil
    end
    if UnitCanAttack and not UnitCanAttack("player", unit) then
        return nil
    end
    local playerLevel = UnitLevel and UnitLevel("player") or 0
    local maxLevel = (type(GetMaxPlayerLevel) == "function" and GetMaxPlayerLevel()) or 60
    if type(playerLevel) ~= "number" or type(maxLevel) ~= "number" or playerLevel <= 0 or playerLevel >= maxLevel then
        return nil
    end
    local xpNow = UnitXP and UnitXP("player") or 0
    local xpMax = UnitXPMax and UnitXPMax("player") or 0
    if type(xpNow) ~= "number" or type(xpMax) ~= "number" or xpMax <= 0 or xpMax <= xpNow then
        return nil
    end
    local mobLevel = UnitLevel and UnitLevel(unit) or 0
    if type(mobLevel) ~= "number" or mobLevel <= 0 then
        return nil
    end
    if type(UnitIsTrivial) == "function" then
        local okT, trivial = pcall(UnitIsTrivial, unit)
        if okT and trivial == true then
            return nil
        end
    end
    if IsTrivialColor(mobLevel) then
        return nil
    end
    local name = UnitName and UnitName(unit)
    if type(canaccessvalue) == "function" and name ~= nil and not canaccessvalue(name) then
        name = nil
    end
    local per = (type(name) == "string" and samples[name]) or EstimateXP(unit, playerLevel, mobLevel)
    if type(per) ~= "number" or per <= 0 then
        return nil
    end
    local left = xpMax - xpNow
    local rested = GetXPExhaustion and GetXPExhaustion() or 0
    if type(rested) ~= "number" then
        rested = 0
    end
    local kills
    if rested > 0 then
        local doubled = per * 2
        if rested >= left / 2 then
            kills = ceil(left / doubled)
        else
            local covered = rested * 2
            kills = ceil(rested / per) + ceil((left - covered) / per)
        end
    else
        kills = ceil(left / per)
    end
    return kills
end

local function AddTooltipLine(tooltip)
    if TooltipLoaded() or not Enabled() then
        return
    end
    local _, unit = tooltip:GetUnit()
    if not unit then
        return
    end
    local kills = FBT.KillsToLevelLine(unit)
    if kills then
        tooltip:AddLine("Kills to level: ~" .. kills, 0.85, 0.85, 0.85)
    end
end

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("CHAT_MSG_COMBAT_XP_GAIN")
events:SetScript("OnEvent", function(_, event, message)
    if event == "CHAT_MSG_COMBAT_XP_GAIN" then
        Record(message)
        return
    end
    if event == "PLAYER_LOGIN" and GameTooltip and not TooltipLoaded() then
        GameTooltip:HookScript("OnTooltipSetUnit", AddTooltipLine)
    end
end)

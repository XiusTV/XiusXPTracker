--[[
    Xius Buff Tracker — Campfire Helper
    WoW Forever camping: nearby sit countdown and camp-buff remaining time.
    Events and the 1s ticker run only while the helper is enabled.
]]

local _, FBT = ...
local ns = FBT.BuffTracker

local Campfire = ns.Campfire
local Fn = ns.Fn

local type = type
local pcall = pcall
local floor = math.floor
local max = math.max
local CreateFrame = CreateFrame
local UIParent = UIParent
local GetTime = GetTime
local InCombatLockdown = InCombatLockdown

local CAMP_BENEFITS = 1229741
local NEARBY = 1283391
local WELCOMING = { 1229739, 1289723 }
local WARN_SECONDS = 300
local DEFAULT_POS = { "TOP", "TOP", 0, -140 }

local frame
local moverPlate
local events
local blinkOn = true
local moverUnlocked = false
local moverRegistered = false
local runtimeOn = false
local tickAcc = 0

local function InLockdown()
    if not InCombatLockdown then
        return false
    end
    local ok, locked = pcall(InCombatLockdown)
    if not ok or Fn.Hidden(locked) then
        return true
    end
    return locked and true or false
end

local function Enabled()
    local db = Fn.DB()
    return db and db.campfireHelper ~= false
end

local function AuraCache()
    return Fn.Service("AuraCache")
end

local function AurasBlocked()
    local ac = AuraCache()
    if ac and ac.ArePlayerAurasSecret and ac:ArePlayerAurasSecret() then
        return true
    end
    if ac and ac.AreAurasRestricted and ac:AreAurasRestricted() then
        return true
    end
    return false
end

local function ReadAura(aura)
    if type(aura) ~= "table" or Fn.Hidden(aura) then
        return nil
    end
    local exp = Fn.Num(aura.expirationTime)
    local name = Fn.Text(aura.name)
    local spellID = Fn.Num(aura.spellId)
    return {
        name = name,
        expirationTime = exp,
        spellId = spellID,
    }
end

local function AuraByID(spellID)
    if AurasBlocked() then
        return nil
    end
    local ac = AuraCache()
    if ac then
        if ac.GetUnitAuraBySpellID then
            local direct = ReadAura(ac:GetUnitAuraBySpellID("player", spellID))
            if direct then
                return direct
            end
        end
        if ac.GetPlayerAuraInfo then
            local info = ReadAura(ac:GetPlayerAuraInfo(spellID))
            if info then
                return info
            end
        end
    end
    return nil
end

local function FindNamedAura(want)
    if AurasBlocked() or type(want) ~= "string" then
        return nil
    end
    local ac = AuraCache()
    if ac and ac.GetPlayerAuraInfo then
        return ReadAura(ac:GetPlayerAuraInfo(nil, want))
    end
    return nil
end

local function CampState()
    local welcoming
    for i = 1, #WELCOMING do
        welcoming = AuraByID(WELCOMING[i]) or welcoming
    end
    welcoming = welcoming or FindNamedAura("Welcoming Campfire")
    local benefits = AuraByID(CAMP_BENEFITS) or FindNamedAura("Camp Benefits")
    local nearby = AuraByID(NEARBY) or FindNamedAura("Campfire Nearby")
    return welcoming, benefits, nearby
end

local function AuraRemaining(aura)
    if type(aura) ~= "table" then
        return nil
    end
    local exp = Fn.Num(aura.expirationTime)
    if not exp or exp <= 0 then
        return nil
    end
    return max(0, exp - GetTime())
end

local function FormatLeft(seconds)
    seconds = max(0, floor((seconds or 0) + 0.5))
    if seconds >= 60 then
        return floor(seconds / 60) .. "m " .. (seconds % 60) .. "s"
    end
    return seconds .. "s"
end

local function ApplyPosition()
    if not frame or InLockdown() then
        return
    end
    local db = Fn.DB()
    local pos = type(db.campfirePos) == "table" and db.campfirePos or DEFAULT_POS
    local point = type(pos[1]) == "string" and pos[1] or "TOP"
    local relPoint = type(pos[2]) == "string" and pos[2] or "TOP"
    local offsetX = type(pos[3]) == "number" and pos[3] or 0
    local offsetY = type(pos[4]) == "number" and pos[4] or -140
    frame:ClearAllPoints()
    frame:SetPoint(point, UIParent, relPoint, offsetX, offsetY)
    if frame.SetUserPlaced then
        frame:SetUserPlaced(false)
    end
end

local function SavePosition(pt, relPt, x, y)
    if not frame then
        return
    end
    if not (pt and x and y) then
        local p, _, rp, px, py = frame:GetPoint(1)
        pt, relPt, x, y = p, rp, px, py
    end
    if pt and x and y then
        Fn.DB().campfirePos = { pt, relPt or pt, floor(x + 0.5), floor(y + 0.5) }
    end
    if frame.SetUserPlaced then
        frame:SetUserPlaced(false)
    end
end

local function StopTicker()
    tickAcc = 0
    if events then
        events:SetScript("OnUpdate", nil)
    end
end

local function StartTicker()
    if not events then
        return
    end
    events:SetScript("OnUpdate", function(_, elapsed)
        tickAcc = tickAcc + (elapsed or 0)
        if tickAcc >= 1.0 then
            tickAcc = 0
            Campfire.Refresh()
        end
    end)
end

local function EnsureFrame()
    if frame then
        return frame
    end
    frame = CreateFrame("Frame", "XiusBuffTrackerCampfire", UIParent)
    frame:SetSize(220, 36)
    frame:SetFrameStrata("MEDIUM")
    frame:SetClampedToScreen(true)
    frame:SetMovable(true)
    frame:EnableMouse(false)
    frame:RegisterForDrag("LeftButton")

    local fill = frame:CreateTexture(nil, "BACKGROUND")
    fill:SetAllPoints()
    fill:SetColorTexture(0.06, 0.05, 0.04, 0.82)
    frame.fill = fill

    local top = frame:CreateTexture(nil, "BORDER")
    top:SetPoint("TOPLEFT")
    top:SetPoint("TOPRIGHT")
    top:SetHeight(1)
    top:SetColorTexture(0.95, 0.78, 0.28, 0.95)
    local bot = frame:CreateTexture(nil, "BORDER")
    bot:SetPoint("BOTTOMLEFT")
    bot:SetPoint("BOTTOMRIGHT")
    bot:SetHeight(1)
    bot:SetColorTexture(0.95, 0.78, 0.28, 0.95)
    local left = frame:CreateTexture(nil, "BORDER")
    left:SetPoint("TOPLEFT")
    left:SetPoint("BOTTOMLEFT")
    left:SetWidth(1)
    left:SetColorTexture(0.95, 0.78, 0.28, 0.95)
    local right = frame:CreateTexture(nil, "BORDER")
    right:SetPoint("TOPRIGHT")
    right:SetPoint("BOTTOMRIGHT")
    right:SetWidth(1)
    right:SetColorTexture(0.95, 0.78, 0.28, 0.95)

    local text = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    text:SetPoint("CENTER")
    text:SetTextColor(1, 0.82, 0)
    frame.text = text

    frame:SetScript("OnDragStart", function(self)
        if not moverUnlocked or InLockdown() then
            return
        end
        self:StartMoving()
    end)
    frame:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        SavePosition()
    end)

    moverPlate = CreateFrame("Frame", nil, frame)
    moverPlate:SetPoint("TOPLEFT", frame, "TOPLEFT", -6, 18)
    moverPlate:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 6, -6)
    moverPlate:SetFrameLevel(frame:GetFrameLevel() + 10)
    moverPlate:EnableMouse(true)
    moverPlate:RegisterForDrag("LeftButton")
    moverPlate:SetScript("OnDragStart", function()
        if not moverUnlocked or InLockdown() then
            return
        end
        frame:StartMoving()
    end)
    moverPlate:SetScript("OnDragStop", function()
        frame:StopMovingOrSizing()
        SavePosition()
    end)

    local mbg = moverPlate:CreateTexture(nil, "BACKGROUND")
    mbg:SetAllPoints()
    mbg:SetColorTexture(0.06, 0.05, 0.04, 0.72)
    local mbTop = moverPlate:CreateTexture(nil, "BORDER")
    mbTop:SetPoint("TOPLEFT")
    mbTop:SetPoint("TOPRIGHT")
    mbTop:SetHeight(1)
    mbTop:SetColorTexture(0.95, 0.78, 0.28, 0.95)
    local mbBot = moverPlate:CreateTexture(nil, "BORDER")
    mbBot:SetPoint("BOTTOMLEFT")
    mbBot:SetPoint("BOTTOMRIGHT")
    mbBot:SetHeight(1)
    mbBot:SetColorTexture(0.95, 0.78, 0.28, 0.95)
    local mbL = moverPlate:CreateTexture(nil, "BORDER")
    mbL:SetPoint("TOPLEFT")
    mbL:SetPoint("BOTTOMLEFT")
    mbL:SetWidth(1)
    mbL:SetColorTexture(0.95, 0.78, 0.28, 0.95)
    local mbR = moverPlate:CreateTexture(nil, "BORDER")
    mbR:SetPoint("TOPRIGHT")
    mbR:SetPoint("BOTTOMRIGHT")
    mbR:SetWidth(1)
    mbR:SetColorTexture(0.95, 0.78, 0.28, 0.95)
    local mTitle = moverPlate:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    mTitle:SetPoint("TOP", moverPlate, "TOP", 0, -3)
    mTitle:SetText("Campfire Helper — Drag to Move")
    mTitle:SetShadowOffset(1, -1)
    moverPlate:Hide()

    ApplyPosition()
    frame:Hide()
    return frame
end

local function SetMoverUnlocked(unlocked)
    moverUnlocked = unlocked and true or false
    EnsureFrame()
    if not frame then
        return
    end
    frame:EnableMouse(moverUnlocked)
    if moverUnlocked then
        frame:SetMovable(true)
        if frame.RegisterForDrag then
            frame:RegisterForDrag("LeftButton")
        end
        frame:SetFrameStrata("DIALOG")
        if moverPlate then
            moverPlate:Show()
        end
        if not Enabled() then
            frame.text:SetText("Campfire helper")
            frame.text:SetTextColor(1, 0.82, 0)
            frame:SetAlpha(1)
            frame:Show()
        else
            Campfire.Refresh()
        end
    else
        frame:SetFrameStrata("MEDIUM")
        if moverPlate then
            moverPlate:Hide()
        end
        Campfire.Refresh()
    end
end

function Campfire.RegisterMover()
    if moverRegistered then
        return moverRegistered
    end
    EnsureFrame()
    local core = Fn.Core()
    if not core or type(core.RegisterMover) ~= "function" then
        return false
    end
    local ok = pcall(
        core.RegisterMover,
        core,
        "XiusBuffTrackerCampfire",
        frame,
        "Campfire Helper",
        function(u)
            SetMoverUnlocked(u)
        end,
        function()
            Campfire.ResetPosition()
        end,
        function(_, pt, relPt, x, y)
            SavePosition(pt, relPt, x, y)
        end
    )
    if ok then
        moverRegistered = true
        if core.framesUnlocked then
            SetMoverUnlocked(true)
        end
    end
    return ok
end

function Campfire.ResetPosition()
    Fn.DB().campfirePos = { "TOP", "TOP", 0, -140 }
    ApplyPosition()
end

function Campfire.Refresh()
    if not Enabled() then
        if frame and not moverUnlocked then
            frame:Hide()
        end
        StopTicker()
        return
    end
    if AurasBlocked() then
        if frame and not moverUnlocked then
            frame:Hide()
        end
        StopTicker()
        return
    end
    local welcoming, benefits, nearby = CampState()
    local sitLeft = AuraRemaining(welcoming)
    local buffLeft = AuraRemaining(benefits)
    if not sitLeft and not buffLeft and not welcoming and not benefits and not nearby then
        if moverUnlocked then
            local hud = EnsureFrame()
            hud.text:SetText("Campfire helper")
            hud.text:SetTextColor(1, 0.82, 0)
            hud:SetAlpha(1)
            hud:Show()
        elseif frame then
            frame:Hide()
        end
        StopTicker()
        return
    end
    local hud = EnsureFrame()
    if sitLeft then
        hud.text:SetText("Camp sit: " .. FormatLeft(sitLeft))
        hud.text:SetTextColor(1, 0.82, 0)
        hud:SetAlpha(1)
    elseif buffLeft then
        hud.text:SetText("Camp buff: " .. FormatLeft(buffLeft))
        if buffLeft <= WARN_SECONDS then
            blinkOn = not blinkOn
            hud:SetAlpha(blinkOn and 1 or 0.35)
            hud.text:SetTextColor(1, 0.35, 0.25)
        else
            hud:SetAlpha(1)
            hud.text:SetTextColor(1, 0.72, 0.28)
        end
    else
        hud.text:SetText("Campfire nearby")
        hud:SetAlpha(1)
        hud.text:SetTextColor(1, 0.82, 0)
    end
    hud:Show()
    StartTicker()
end

local function OnAuraBus()
    Campfire.Refresh()
end

local function SyncRuntime()
    local on = Enabled()
    local core = Fn.Core()
    if core and type(core.RegisterCallback) == "function" then
        local cb = core.Callback or {}
        if on then
            core:RegisterCallback(cb.PlayerAura or "XIUS_PLAYER_AURA_UPDATED", Campfire, OnAuraBus)
        elseif type(core.UnregisterCallback) == "function" then
            core:UnregisterCallback(cb.PlayerAura or "XIUS_PLAYER_AURA_UPDATED", Campfire)
        end
    end
    if not events then
        events = CreateFrame("Frame")
        events:SetScript("OnEvent", function()
            Campfire.Refresh()
        end)
    end
    if on then
        pcall(events.RegisterEvent, events, "PLAYER_ENTERING_WORLD")
        runtimeOn = true
        Campfire.Refresh()
    else
        if events.UnregisterAllEvents then
            events:UnregisterAllEvents()
        end
        runtimeOn = false
        StopTicker()
        if frame and not moverUnlocked then
            frame:Hide()
        end
    end
end

function Campfire.ApplyEnabled()
    SyncRuntime()
end

function Campfire.OnLoaded()
    local db = Fn.DB()
    if type(db.campfirePos) ~= "table" then
        db.campfirePos = { "TOP", "TOP", 0, -140 }
    end
    EnsureFrame()
    SyncRuntime()
end

function Campfire.IsRuntimeOn()
    return runtimeOn
end

--[[
    Xius Tracker — Flight timer bridge
    Xius Maps owns the in-flight HUD when it is loaded.
    If Maps is absent, this shows route, countdown, and Land at next stop.
    OnUpdate runs only while UnitOnTaxi("player") is true.
]]

local _, FBT = ...

local type = type
local pcall = pcall
local floor = math.floor
local max = math.max
local CreateFrame = CreateFrame
local UIParent = UIParent
local GetTime = GetTime

local hud
local button
local driver
local startedAt
local duration
local flashed = false

function FBT.MapsOwnsFlight()
    if C_AddOns and C_AddOns.IsAddOnLoaded then
        local ok, loaded = pcall(C_AddOns.IsAddOnLoaded, "XiusMaps")
        if ok and loaded then
            return true
        end
    end
    return _G.XiusMapsFlightTimer ~= nil
end

local function DB()
    return FBT and FBT.db
end

local function Enabled()
    local db = DB()
    return db and db.flightTimer ~= false and not FBT.MapsOwnsFlight()
end

local function OnTaxi()
    if type(UnitOnTaxi) ~= "function" then
        return false
    end
    local ok, on = pcall(UnitOnTaxi, "player")
    return ok and not FBT.Fn.ValueHidden(on) and on == true
end

local function FormatLeft(seconds)
    seconds = max(0, floor((seconds or 0) + 0.5))
    local m = floor(seconds / 60)
    local s = seconds % 60
    if m > 0 then
        return string.format("%dm %02ds", m, s)
    end
    return s .. "s"
end

local function RequestLanding()
    if type(TaxiRequestEarlyLanding) == "function" then
        pcall(TaxiRequestEarlyLanding)
        return
    end
    local early = _G.RequestEarlyLanding
    if type(early) == "function" then
        pcall(early)
    end
end

local function EnsureHud()
    if hud then
        return hud
    end
    hud = CreateFrame("Frame", "XiusTrackerFlightTimer", UIParent)
    hud:SetSize(280, 48)
    hud:SetFrameStrata("HIGH")
    hud:SetClampedToScreen(true)
    hud:SetMovable(true)
    hud:EnableMouse(true)
    hud:RegisterForDrag("LeftButton")
    local fill = hud:CreateTexture(nil, "BACKGROUND")
    fill:SetAllPoints()
    fill:SetColorTexture(0.06, 0.06, 0.08, 0.9)
    hud.route = hud:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    hud.route:SetPoint("TOPLEFT", hud, "TOPLEFT", 8, -6)
    hud.time = hud:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    hud.time:SetPoint("TOPRIGHT", hud, "TOPRIGHT", -8, -6)
    hud.stops = hud:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    hud.stops:SetPoint("BOTTOMLEFT", hud, "BOTTOMLEFT", 8, 6)
    local mover = _G.XiusCore.Mover
    mover:BindHUD("TrackerFlight", hud, {
        label = "Tracker Flight Timer", defaultPoint = "BOTTOM", defaultX = 0, defaultY = 180,
    })
    hud:Hide()

    button = CreateFrame("Button", "XiusTrackerLandNext", UIParent, "UIPanelButtonTemplate")
    button:SetSize(132, 22)
    button:SetPoint("TOP", hud, "BOTTOM", 0, -4)
    button:SetText("Land at next stop")
    button:SetScript("OnClick", RequestLanding)
    button:Hide()
    return hud
end

local function StopWatch()
    if driver then
        driver:SetScript("OnUpdate", nil)
        driver:Hide()
    end
    if hud then
        hud:Hide()
    end
    if button then
        button:Hide()
    end
    startedAt = nil
    flashed = false
end

local function Tick()
    if not Enabled() or not OnTaxi() then
        StopWatch()
        return
    end
    local box = EnsureHud()
    local elapsed = GetTime() - (startedAt or GetTime())
    local left = max(0, (duration or 60) - elapsed)
    box.route:SetText("In flight")
    box.time:SetText("~" .. FormatLeft(left))
    box.stops:SetText("Countdown uses a distance estimate until this route is timed.")
    box:Show()
    button:Show()
    local db = DB()
    if not flashed and left > 0 and left <= 8 and (not db or db.flightFlash ~= false) then
        flashed = true
        if type(FlashClientIcon) == "function" then
            pcall(FlashClientIcon)
        end
    end
end

local function StartWatch()
    if not Enabled() or not OnTaxi() then
        StopWatch()
        return
    end
    if not startedAt then
        startedAt = GetTime()
        duration = 90
        flashed = false
    end
    if not driver then
        driver = CreateFrame("Frame")
        driver:Hide()
    end
    local accumulated = 0
    driver:SetScript("OnUpdate", function(self, elapsed)
        if not self:IsVisible() then return end
        accumulated = accumulated + elapsed
        if accumulated < 0.25 then return end
        accumulated = accumulated % 0.25
        Tick()
    end)
    driver:Show()
    Tick()
end

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:RegisterEvent("PLAYER_CONTROL_LOST")
events:RegisterEvent("PLAYER_CONTROL_GAINED")
events:SetScript("OnEvent", function()
    if OnTaxi() then
        StartWatch()
    else
        StopWatch()
    end
end)

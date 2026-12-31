--[[
    Xius Tracker — World Refresh countdown
    Uses Forever shard-transfer events and GetEvictionTimeRemaining when present.
    If the client has neither, this module stays inactive.
]]

local _, FBT = ...

local type = type
local pcall = pcall
local floor = math.floor
local max = math.max
local CreateFrame = CreateFrame
local UIParent = UIParent

local frame
local ticker
local endsAt

local function DB()
    return FBT and FBT.db
end

local function Enabled()
    local db = DB()
    return db and db.worldRefreshAlert ~= false
end

local function GameWait()
    if type(GetEvictionTimeRemaining) ~= "function" then
        return nil
    end
    local ok, seconds = pcall(GetEvictionTimeRemaining)
    if not ok or type(seconds) ~= "number" or seconds <= 0 or seconds > 7200 then
        return nil
    end
    return seconds
end

local function EnsureFrame()
    if frame then
        return frame
    end
    frame = CreateFrame("Frame", "XiusTrackerWorldRefresh", UIParent)
    frame:SetSize(220, 28)
    frame:SetFrameStrata("HIGH")
    frame:SetClampedToScreen(true)
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    local fill = frame:CreateTexture(nil, "BACKGROUND")
    fill:SetAllPoints()
    fill:SetColorTexture(0.05, 0.06, 0.09, 0.88)
    local bar = CreateFrame("StatusBar", nil, frame)
    bar:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 4, 4)
    bar:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -4, 4)
    bar:SetHeight(8)
    bar:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
    bar:SetStatusBarColor(0.35, 0.7, 1, 1)
    bar:SetMinMaxValues(0, 1)
    frame.bar = bar
    local text = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    text:SetPoint("TOP", frame, "TOP", 0, -3)
    frame.text = text
    local mover = _G.XiusCore.Mover
    mover:BindHUD("TrackerWorldRefresh", frame, {
        label = "World Refresh", defaultPoint = "TOP", defaultX = 0, defaultY = -180,
    })
    frame:Hide()
    return frame
end

local function StopTicker()
    if ticker then
        ticker:Cancel()
        ticker = nil
    end
end

local function HideBar()
    endsAt = nil
    StopTicker()
    if frame then
        frame:Hide()
    end
end

local function Refresh()
    if not Enabled() or not endsAt then
        HideBar()
        return
    end
    local left = max(0, endsAt - GetTime())
    if left <= 0 then
        HideBar()
        return
    end
    local hud = EnsureFrame()
    local mins = floor(left / 60)
    local secs = floor(left % 60)
    hud.text:SetText(string.format("World refresh  %d:%02d", mins, secs))
    hud.bar:SetValue(math.min(1, left / 300))
    if left <= 60 then
        hud.bar:SetStatusBarColor(1, 0.3, 0.2, 1)
    else
        hud.bar:SetStatusBarColor(0.35, 0.7, 1, 1)
    end
    hud:Show()
end

local function StartWait(seconds)
    if not Enabled() then
        return
    end
    seconds = seconds or GameWait()
    if not seconds then
        return
    end
    endsAt = GetTime() + seconds
    Refresh()
    if not ticker and C_Timer and C_Timer.NewTicker then
        ticker = C_Timer.NewTicker(1, Refresh)
    end
end

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_LOGIN")
pcall(events.RegisterEvent, events, "SHARD_TRANSFER_IMMINENT")
pcall(events.RegisterEvent, events, "SHARD_TRANSFER")
pcall(events.RegisterEvent, events, "SHARD_TRANSFER_CANCELLED")
pcall(events.RegisterEvent, events, "PLAYER_ENTERING_WORLD")
events:SetScript("OnEvent", function(_, event)
    if event == "SHARD_TRANSFER" or event == "SHARD_TRANSFER_CANCELLED" then
        HideBar()
        return
    end
    if event == "SHARD_TRANSFER_IMMINENT" or event == "PLAYER_ENTERING_WORLD" or event == "PLAYER_LOGIN" then
        local wait = GameWait()
        if wait then
            StartWait(wait)
        elseif event ~= "PLAYER_ENTERING_WORLD" and event ~= "PLAYER_LOGIN" then
            StartWait(60)
        end
    end
end)

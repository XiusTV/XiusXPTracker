--[[
    Xius XP/Rep Tracker - BGStats.lua
    Lifetime per-battleground Win/Loss record (account-wide).

    * Saved in the account-wide SavedVariable XiusXPRepTrackerDB.bgStats
      (stored in XiusXPRepTrackerDB.bgStats so profile switches and the normal
      session "Reset" button never touch it).
    * Only shown while you are inside an active PvP battleground
      (IsInInstance() -> instanceType == "pvp").
    * Reset with the "Reset BG Stats" button (XP & Reputation tab) or /xxp resetbg.

    Everything lives on the ns.BG table so this file keeps almost no
    file-scope locals (Lua 5.1 / WoW limit-friendly).
]]

local addonName, ns = ...
local FBT = ns

-- Core.lua stays silent when Xius Core is missing, so do the same here.
if not ns.Fn or not ns.UI or not ns.State then
    return
end

local BG = {}
ns.BG = BG

-- English names for known battleground instance map IDs, so lifetime records stay
-- under the same key on every client language. Anything not listed here (new maps,
-- brawls) is keyed by the localized name returned by GetInstanceInfo().
BG.MAP_NAMES = {
    [30] = "Alterac Valley",
    [489] = "Warsong Gulch",
    [2106] = "Warsong Gulch",
    [529] = "Arathi Basin",
    [2107] = "Arathi Basin",
    [1681] = "Arathi Basin",
    [566] = "Eye of the Storm",
    [968] = "Eye of the Storm",
    [607] = "Strand of the Ancients",
    [628] = "Isle of Conquest",
    [726] = "Twin Peaks",
    [761] = "The Battle for Gilneas",
    [727] = "Silvershard Mines",
    [998] = "Temple of Kotmogu",
    [1105] = "Deepwind Gorge",
    [1803] = "Seething Shore",
    [1191] = "Ashran",
    [1537] = "Korrak's Revenge",
    [2345] = "Deephaul Ravine",
    [2997] = "Darkspear Islands",
}

-- Pre-seeded so every common map shows up as { wins = 0, losses = 0 } in the SavedVariable.
BG.SEED_NAMES = {
    "Alterac Valley",
    "Warsong Gulch",
    "Arathi Basin",
    "Darkspear Islands",
    "Eye of the Storm",
    "Strand of the Ancients",
    "Isle of Conquest",
    "Twin Peaks",
    "The Battle for Gilneas",
    "Silvershard Mines",
    "Temple of Kotmogu",
    "Deepwind Gorge",
    "Seething Shore",
    "Deephaul Ravine",
    "Ashran",
}

BG.UNKNOWN_NAME = "Unknown Battleground"

-- Runtime state (not saved).
BG.active = false        -- true while inside a PvP battleground instance
BG.key = nil             -- stats key for the battleground we are in
BG.recorded = false      -- recordedThisMatch: this match already counted
BG.enteredAt = 0         -- GetTime() of the last PLAYER_ENTERING_WORLD
BG.orig = {}             -- original Core functions we wrap

BG.COLOR_WIN = { 0.30, 0.86, 0.43 }
BG.COLOR_LOSS = { 0.91, 0.36, 0.36 }
BG.COLOR_GOLD = { 1.00, 0.82, 0.30 }

local Fn = ns.Fn
local ui = ns.UI

------------------------------------------------------------------------
-- Saved variables
------------------------------------------------------------------------

local function NormalizeName(name)
    if type(name) ~= "string" then
        return nil
    end
    name = name:gsub("^%s+", ""):gsub("%s+$", ""):gsub("%s+", " ")
    if name == "" then
        return nil
    end
    return name
end
BG.NormalizeName = NormalizeName

local function EnsureEntry(stats, key)
    local entry = stats[key]
    if type(entry) ~= "table" then
        entry = {}
        stats[key] = entry
    end
    if type(entry.wins) ~= "number" or entry.wins < 0 then
        entry.wins = 0
    end
    if type(entry.losses) ~= "number" or entry.losses < 0 then
        entry.losses = 0
    end
    return entry
end

function BG:InitDB()
    if type(XiusXPRepTrackerDB) ~= "table" then
        XiusXPRepTrackerDB = {}
    end
    local db = XiusXPRepTrackerDB
    if type(db.bgStats) ~= "table" then
        db.bgStats = {}
    end
    for key, value in pairs(db.bgStats) do
        if type(key) ~= "string" and type(key) ~= "number" then
            db.bgStats[key] = nil
        elseif type(value) ~= "table" then
            db.bgStats[key] = nil
        end
    end
    for i = 1, #self.SEED_NAMES do
        EnsureEntry(db.bgStats, self.SEED_NAMES[i])
    end
    for key in pairs(db.bgStats) do
        EnsureEntry(db.bgStats, key)
    end
    self.stats = db.bgStats
end

function BG:GetStats()
    if type(XiusXPRepTrackerDB) ~= "table" or type(XiusXPRepTrackerDB.bgStats) ~= "table" then
        self:InitDB()
    end
    self.stats = XiusXPRepTrackerDB.bgStats
    return self.stats
end

------------------------------------------------------------------------
-- Formatting helpers
------------------------------------------------------------------------

function BG.WinPercentText(wins, losses)
    local total = (wins or 0) + (losses or 0)
    if total <= 0 then
        return "--"
    end
    return string.format("%.1f%%", (wins / total) * 100)
end

function BG.RecordText(wins, losses)
    return string.format("%dW - %dL", wins or 0, losses or 0)
end

function BG.FullRecordText(wins, losses)
    return string.format("%dW - %dL (%s)", wins or 0, losses or 0, BG.WinPercentText(wins, losses))
end

------------------------------------------------------------------------
-- Detection helpers
------------------------------------------------------------------------

-- Returns true / false for "inside a PvP battleground instance", or nil if the
-- game returned hidden (secret) values and we should leave state alone.
function BG:IsInPvPInstance()
    if not IsInInstance then
        return false
    end
    local ok, inInstance, instanceType = pcall(IsInInstance)
    if not ok or Fn.ValueHidden(inInstance) or Fn.ValueHidden(instanceType) then
        return nil
    end
    return (inInstance and instanceType == "pvp") and true or false
end

-- Stats key for the battleground we are standing in (English name when known).
function BG:ResolveKey()
    local name, mapID
    if GetInstanceInfo then
        local ok, n, _, _, _, _, _, _, mid = pcall(GetInstanceInfo)
        if ok then
            if not Fn.ValueHidden(n) and type(n) == "string" then
                name = NormalizeName(n)
            end
            if not Fn.ValueHidden(mid) and type(mid) == "number" then
                mapID = mid
            end
        end
    end
    if mapID and self.MAP_NAMES[mapID] then
        return self.MAP_NAMES[mapID]
    end
    if name then
        return name
    end
    return self.UNKNOWN_NAME
end

-- 0 = Horde, 1 = Alliance, nil while the match is still running.
function BG:GetWinner()
    if GetBattlefieldWinner then
        local ok, value = pcall(GetBattlefieldWinner)
        if ok and not Fn.ValueHidden(value) and type(value) == "number" then
            return value
        end
    end
    return nil
end

-- UnitFactionGroup("player"): "Horde" -> 0, "Alliance" -> 1.
function BG:GetPlayerFactionIndex()
    if UnitFactionGroup then
        local ok, faction = pcall(UnitFactionGroup, "player")
        if ok and not Fn.ValueHidden(faction) then
            if faction == "Horde" then
                return 0
            elseif faction == "Alliance" then
                return 1
            end
        end
    end
    -- Neutral Pandaren / odd states: ask the battlefield which side we are on.
    if GetBattlefieldArenaFaction then
        local ok, side = pcall(GetBattlefieldArenaFaction)
        if ok and not Fn.ValueHidden(side) and (side == 0 or side == 1) then
            return side
        end
    end
    return nil
end

------------------------------------------------------------------------
-- State + recording
------------------------------------------------------------------------

function BG:DisplayEnabled()
    local db = FBT.db
    return not db or db.enabled ~= false
end

function BG:IsShowing()
    return self.active and self:DisplayEnabled()
end

function BG:GetCurrentRecord()
    if not self.key then
        return 0, 0
    end
    local entry = self:GetStats()[self.key]
    if type(entry) ~= "table" then
        return 0, 0
    end
    return entry.wins or 0, entry.losses or 0
end

-- Refresh the cached "am I in a BG" state and repaint the HUD if it changed.
function BG:UpdateState()
    local inPvP = self:IsInPvPInstance()
    if inPvP == nil then
        return
    end
    local newKey = inPvP and self:ResolveKey() or nil
    local changed = (self.active ~= inPvP) or (self.key ~= newKey)
    self.active = inPvP
    self.key = newKey
    if changed then
        self:OnStateChanged()
    end
end

function BG:OnStateChanged()
    self:SyncStatMouse()
    self:SyncHeader()
    if FBT.RequestRefresh then
        FBT:RequestRefresh()
    end
end

-- Count the finished match exactly once (recordedThisMatch guard).
function BG:TryRecordResult(eventWinner)
    if self.recorded then
        return
    end
    if self:IsInPvPInstance() ~= true then
        return
    end

    local winner = self:GetWinner()
    if winner == nil and not Fn.ValueHidden(eventWinner) and type(eventWinner) == "number" then
        winner = eventWinner
    end
    if winner ~= 0 and winner ~= 1 then
        return
    end

    -- A result that is already on screen within a few seconds of loading in means
    -- we /reloaded at the scoreboard; that match was already counted.
    if GetTime() - (self.enteredAt or 0) < 3 then
        self.recorded = true
        return
    end

    local myFaction = self:GetPlayerFactionIndex()
    if myFaction == nil then
        return
    end

    self.recorded = true
    local key = self:ResolveKey()
    self.key = key
    self.active = true
    local entry = EnsureEntry(self:GetStats(), key)
    local won = (winner == myFaction)
    if won then
        entry.wins = entry.wins + 1
    else
        entry.losses = entry.losses + 1
    end
    if FBT.Print then
        FBT:Print(string.format("%s: %s. Lifetime record: %s",
            key, won and "|cff4ddb6eVictory|r" or "|cffe85d5dDefeat|r",
            self.FullRecordText(entry.wins, entry.losses)))
    end
    self:OnStateChanged()
end

function BG:ResetStats()
    local stats = self:GetStats()
    for key in pairs(stats) do
        stats[key] = nil
    end
    self:InitDB()
    self:OnStateChanged()
    if FBT.Print then
        FBT:Print("Battleground lifetime Win/Loss records have been reset.")
    end
end

------------------------------------------------------------------------
-- Tooltip text
------------------------------------------------------------------------

function BG:BuildBreakdownText()
    local lines = {}
    if self.key then
        local wins, losses = self:GetCurrentRecord()
        lines[#lines + 1] = "|cffffd24d" .. self.key .. "|r"
        lines[#lines + 1] = self.FullRecordText(wins, losses)
        lines[#lines + 1] = " "
    end
    lines[#lines + 1] = "|cff9fb4ffAll battlegrounds|r"
    local names = {}
    local totalWins, totalLosses = 0, 0
    for key, entry in pairs(self:GetStats()) do
        if type(entry) == "table" then
            local w, l = entry.wins or 0, entry.losses or 0
            totalWins = totalWins + w
            totalLosses = totalLosses + l
            if (w + l) > 0 or key == self.key then
                names[#names + 1] = tostring(key)
            end
        end
    end
    table.sort(names)
    if #names == 0 then
        lines[#lines + 1] = "No battleground matches recorded yet."
    else
        local stats = self:GetStats()
        for i = 1, #names do
            local entry = stats[names[i]] or stats[tonumber(names[i]) or names[i]]
            local w = entry and entry.wins or 0
            local l = entry and entry.losses or 0
            lines[#lines + 1] = string.format("%s: %s", names[i], self.FullRecordText(w, l))
        end
        lines[#lines + 1] = " "
        lines[#lines + 1] = "|cffffd24dTotal:|r " .. self.FullRecordText(totalWins, totalLosses)
    end
    return table.concat(lines, "\n")
end

function BG:ShowTooltip(owner)
    if not self:IsShowing() or not owner or not FBT.ShowTooltip then
        return
    end
    FBT:ShowTooltip(owner, "Battleground Record", self:BuildBreakdownText(), 260)
end

function BG:PrintToChat()
    local stats = self:GetStats()
    local names = {}
    local totalWins, totalLosses = 0, 0
    for key, entry in pairs(stats) do
        if type(entry) == "table" then
            totalWins = totalWins + (entry.wins or 0)
            totalLosses = totalLosses + (entry.losses or 0)
            if ((entry.wins or 0) + (entry.losses or 0)) > 0 then
                names[#names + 1] = tostring(key)
            end
        end
    end
    table.sort(names)
    if #names == 0 then
        FBT:Print("No battleground matches recorded yet.")
        return
    end
    FBT:Print("Battleground lifetime records:")
    for i = 1, #names do
        local entry = stats[names[i]] or stats[tonumber(names[i]) or names[i]]
        FBT:Print(string.format("  %s: %s", names[i], self.FullRecordText(entry and entry.wins or 0, entry and entry.losses or 0)))
    end
    FBT:Print("  Total: " .. self.FullRecordText(totalWins, totalLosses))
end

------------------------------------------------------------------------
-- HUD: header text (always visible on the card while in a BG)
------------------------------------------------------------------------

function BG:EnsureHeaderText()
    if self.headerText then
        return self.headerText
    end
    if not ui.rightPct or not ui.card then
        return nil
    end
    local parent = ui.rightPct:GetParent() or ui.card
    local fs = parent:CreateFontString(nil, "OVERLAY")
    Fn.SetFont(fs, GameFontNormalSmall, Fn.BarTextSize(), "OUTLINE")
    fs:SetJustifyH("RIGHT")
    fs:SetJustifyV("MIDDLE")
    fs:SetWordWrap(false)
    fs:SetPoint("RIGHT", ui.rightPct, "LEFT", -10, 0)
    fs:Hide()
    self.headerText = fs
    return fs
end

function BG:SyncHeader()
    local fs = self.headerText
    if not fs and self:IsShowing() then
        fs = self:EnsureHeaderText()
    end
    if not fs then
        return
    end
    local show = self:IsShowing() and ui.rightPct and ui.rightPct:IsShown() and not Fn.IsIslandPill()
    if not show then
        if fs:IsShown() then
            fs:Hide()
        end
        return
    end

    local parent = ui.rightPct:GetParent()
    if parent and fs:GetParent() ~= parent then
        fs:SetParent(parent)
    end
    -- Island morphs call this every frame, so only touch what actually changed.
    local size = Fn.BarTextSize()
    if self.headerSize ~= size then
        self.headerSize = size
        Fn.SetFont(fs, GameFontNormalSmall, size, "OUTLINE")
    end
    local anchor = ui.rightPct
    local offset = -10
    if ui.dingCheck and ui.dingCheck:IsShown() then
        anchor = ui.dingCheck
        offset = -6
    end
    if self.headerAnchor ~= anchor or self.headerOffset ~= offset or self.headerParent ~= parent then
        self.headerAnchor = anchor
        self.headerOffset = offset
        self.headerParent = parent
        fs:ClearAllPoints()
        fs:SetPoint("RIGHT", anchor, "LEFT", offset, 0)
    end
    local alpha = ui.rightPct:GetAlpha() or 1
    if self.headerAlpha ~= alpha then
        self.headerAlpha = alpha
        fs:SetAlpha(alpha)
    end

    local wins, losses = self:GetCurrentRecord()
    local text = string.format("|cff9fb4ffBG|r |cff4ddb6e%dW|r - |cffe85d5d%dL|r |cffffd24d(%s)|r",
        wins, losses, self.WinPercentText(wins, losses))
    if self.headerCache ~= text then
        self.headerCache = text
        fs:SetText(text)
    end
    if not fs:IsShown() then
        fs:Show()
    end
end

------------------------------------------------------------------------
-- HUD: stat slots (REP / REP/HR slots turn into BG RECORD / BG WIN %)
------------------------------------------------------------------------

function BG:SyncStatMouse()
    -- Retry here in case the card was built after this file loaded.
    self:HookStatTooltips()
    local want = (self:IsShowing() and ui.statsInteractive) and true or false
    if ui.statRepSess then
        ui.statRepSess:EnableMouse(want)
    end
    if ui.statRepHour then
        ui.statRepHour:EnableMouse(want)
    end
end

function BG:HookStatTooltips()
    if self.statTipsHooked or not ui.statRepSess or not ui.statRepHour then
        return
    end
    self.statTipsHooked = true
    local cells = { ui.statRepSess, ui.statRepHour }
    for i = 1, #cells do
        local cell = cells[i]
        cell:SetScript("OnEnter", function(self)
            if Fn.OnCardEnter then
                Fn.OnCardEnter()
            end
            if ui.statsInteractive and BG:IsShowing() then
                BG:ShowTooltip(self)
            end
        end)
        cell:SetScript("OnLeave", function()
            FBT:HideTooltip()
            if Fn.OnCardLeave then
                Fn.OnCardLeave()
            end
        end)
    end
end

------------------------------------------------------------------------
-- Wrap Core functions (Core calls these through the Fn / FBT tables)
------------------------------------------------------------------------

function BG:InstallHooks()
    if self.hooksInstalled then
        return
    end
    self.hooksInstalled = true
    local orig = self.orig

    -- REP / REP-HR stat cells -> BG record while inside a battleground.
    orig.SetStat = Fn.SetStat
    Fn.SetStat = function(stat, label, value, shown, color)
        if stat and BG.active and BG:DisplayEnabled() and (stat == ui.statRepSess or stat == ui.statRepHour) then
            local wins, losses = BG:GetCurrentRecord()
            if stat == ui.statRepSess then
                return orig.SetStat(stat, "BG RECORD", BG.RecordText(wins, losses), true, BG.COLOR_GOLD)
            end
            local total = wins + losses
            local pctColor = BG.COLOR_GOLD
            if total > 0 then
                pctColor = (wins >= losses) and BG.COLOR_WIN or BG.COLOR_LOSS
            end
            return orig.SetStat(stat, "BG WIN %", BG.WinPercentText(wins, losses), true, pctColor)
        end
        return orig.SetStat(stat, label, value, shown, color)
    end

    -- The two cells only take the mouse while a BG is active (for the tooltip).
    orig.SetStatsInteractive = Fn.SetStatsInteractive
    Fn.SetStatsInteractive = function(enabled)
        orig.SetStatsInteractive(enabled)
        BG:SyncStatMouse()
    end

    -- Header text follows header refreshes, layout changes, and island morphs.
    orig.RefreshHeader = FBT.RefreshHeader
    FBT.RefreshHeader = function(selfFBT, ...)
        orig.RefreshHeader(selfFBT, ...)
        BG:SyncHeader()
    end
    orig.LayoutHeaderBars = Fn.LayoutHeaderBars
    Fn.LayoutHeaderBars = function(...)
        orig.LayoutHeaderBars(...)
        BG:SyncHeader()
    end
    orig.ApplyIslandContentAlpha = Fn.ApplyIslandContentAlpha
    Fn.ApplyIslandContentAlpha = function(...)
        orig.ApplyIslandContentAlpha(...)
        BG:SyncHeader()
    end
    orig.ApplyIslandPillChrome = Fn.ApplyIslandPillChrome
    Fn.ApplyIslandPillChrome = function(...)
        orig.ApplyIslandPillChrome(...)
        BG:SyncHeader()
    end

    -- Bar tooltips gain a Battleground block while inside a BG.
    orig.BuildXPBarTooltipBody = Fn.BuildXPBarTooltipBody
    Fn.BuildXPBarTooltipBody = function(...)
        local body = orig.BuildXPBarTooltipBody(...)
        if BG:IsShowing() then
            body = body .. "\n \n|cffd4a85aBattleground Record|r\n" .. BG:BuildBreakdownText()
        end
        return body
    end
    orig.BuildRepBarTooltipBody = Fn.BuildRepBarTooltipBody
    Fn.BuildRepBarTooltipBody = function(...)
        local body = orig.BuildRepBarTooltipBody(...)
        if BG:IsShowing() then
            body = body .. "\n \n|cffd4a85aBattleground Record|r\n" .. BG:BuildBreakdownText()
        end
        return body
    end

    self:HookStatTooltips()
end

------------------------------------------------------------------------
-- Reset confirmation + public entry points
------------------------------------------------------------------------

function FBT:ResetBGStats()
    BG:ResetStats()
end

function FBT:PromptResetBGStats()
    if not StaticPopupDialogs or not StaticPopup_Show then
        BG:ResetStats()
        return
    end
    if not StaticPopupDialogs.XIUSXPREP_RESET_BG_STATS then
        StaticPopupDialogs.XIUSXPREP_RESET_BG_STATS = {
            text = "Reset ALL lifetime battleground Win/Loss records for Xius XP/Rep Tracker?",
            button1 = "Reset",
            button2 = "Cancel",
            OnAccept = function()
                BG:ResetStats()
            end,
            timeout = 0,
            whileDead = true,
            hideOnEscape = true,
            preferredIndex = 3,
        }
    end
    StaticPopup_Show("XIUSXPREP_RESET_BG_STATS")
end

function FBT:PrintBGStats()
    BG:PrintToChat()
end

------------------------------------------------------------------------
-- Events
------------------------------------------------------------------------

function BG:OnZoneChanged()
    self:UpdateState()
    -- Only re-arm when no result is on screen, so the scoreboard cannot double count.
    if self:GetWinner() == nil then
        self.recorded = false
    end
end

function BG:OnEvent(event, ...)
    if event == "PLAYER_ENTERING_WORLD" then
        self.enteredAt = GetTime()
        self.recorded = false
        self:UpdateState()
        -- Loading straight into a finished scoreboard (/reload): never count it again.
        if self.active and self:GetWinner() ~= nil then
            self.recorded = true
        end
        if C_Timer and C_Timer.After then
            C_Timer.After(1.5, function()
                BG:UpdateState()
                if BG.active and not BG.recorded and BG:GetWinner() ~= nil
                    and (GetTime() - (BG.enteredAt or 0)) < 3 then
                    BG.recorded = true
                end
            end)
        end
    elseif event == "ZONE_CHANGED_NEW_AREA" then
        self:OnZoneChanged()
    elseif event == "PVP_MATCH_COMPLETE" then
        local eventWinner = ...
        self:TryRecordResult(eventWinner)
    elseif event == "UPDATE_BATTLEFIELD_STATUS" then
        if not self.recorded then
            self:TryRecordResult(nil)
        end
    end
end

function BG:SyncListening()
    local f = self.eventFrame
    if not f then
        return
    end
    local on = self:DisplayEnabled()
    if on == self.listening then
        return
    end
    self.listening = on
    if on then
        f:RegisterEvent("PLAYER_ENTERING_WORLD")
        local core = _G.XiusCore
        if not (type(core) == "table" and type(core.RegisterCallback) == "function") then
            f:RegisterEvent("ZONE_CHANGED_NEW_AREA")
        end
        f:RegisterEvent("UPDATE_BATTLEFIELD_STATUS")
        Fn.SafeRegisterEvent(f, "PVP_MATCH_COMPLETE")
        return
    end
    f:UnregisterAllEvents()
    f:RegisterEvent("PLAYER_ENTERING_WORLD")
end

function BG:Initialize()
    if self.initialized then
        return
    end
    self.initialized = true
    self:InitDB()
    self:InstallHooks()
    self.enteredAt = GetTime()

    local f = CreateFrame("Frame")
    f:RegisterEvent("PLAYER_ENTERING_WORLD")
    local core = _G.XiusCore
    if type(core) == "table" and type(core.RegisterCallback) == "function" then
        core:RegisterCallback("XIUS_ZONE_UPDATED", BG, BG.OnZoneChanged)
    else
        f:RegisterEvent("ZONE_CHANGED_NEW_AREA")
    end
    f:RegisterEvent("UPDATE_BATTLEFIELD_STATUS")
    Fn.SafeRegisterEvent(f, "PVP_MATCH_COMPLETE")
    f:SetScript("OnEvent", function(_, event, ...)
        BG:OnEvent(event, ...)
    end)
    self.eventFrame = f
    self.listening = true
    self:SyncListening()

    -- Picks up an already-active battleground when enabled mid-session.
    self:UpdateState()
    if self.active and self:GetWinner() ~= nil then
        self.recorded = true
    end
end

local loader = CreateFrame("Frame")
loader:RegisterEvent("ADDON_LOADED")
loader:SetScript("OnEvent", function(self, event, name)
    if event == "ADDON_LOADED" and name == addonName then
        BG:Initialize()
        self:UnregisterEvent("ADDON_LOADED")
    end
end)

--[[
    Xius Tracker — Instance Tracker UI (/xit)
    Compact Xius Flat Dark window with 3 tabs: Instances, Trades, and Alts / Lockouts.
    Zero idle OnUpdate loops; uses weak-keyed side table for row metadata,
    XiusCore.Mover compatibility, and InCombatLockdown() safety.
]]

local _, FBT = ...
FBT.InstanceTracker = FBT.InstanceTracker or {}
local IT = FBT.InstanceTracker
IT.UI = IT.UI or {}
local UI = IT.UI

local type = type
local pairs = pairs
local ipairs = ipairs
local pcall = pcall
local tostring = tostring
local floor = math.floor
local max = math.max
local min = math.min
local format = string.format
local date = date
local sort = table.sort

local CreateFrame = CreateFrame
local UIParent = UIParent
local GameTooltip = GameTooltip
local C_Timer = C_Timer

local WIN_W = 600
local WIN_H = 388
local ROW_H = 22
local ROW_POOL = 12

local mainFrame = nil
local activeTab = "instances" -- "instances" | "trades" | "alts"
local currentList = {}
local updatingScroll = false
local liveTicker = nil
local rowMeta = setmetatable({}, { __mode = "k" })

local function PaintSolid(tex, r, g, b, a)
    if not tex then return end
    if tex.SetColorTexture then
        tex:SetColorTexture(r, g, b, a or 1)
    else
        tex:SetTexture("Interface\\Buttons\\WHITE8X8")
        tex:SetVertexColor(r, g, b, a or 1)
    end
end

local function ClassColor(classFile)
    local colors = _G.CUSTOM_CLASS_COLORS or _G.RAID_CLASS_COLORS
    local c = classFile and colors and colors[classFile]
    if c and c.r and c.g and c.b then
        return c.r, c.g, c.b
    end
    return 0.92, 0.92, 0.92
end

local function FormatClockTime(ts)
    if not ts or ts <= 0 then
        return "-"
    end
    if date then
        return date("%H:%M", ts)
    end
    return tostring(ts)
end

local function FormatAgo(ts)
    if not ts or ts <= 0 then
        return "-"
    end
    local diff = max(0, IT.Now() - ts)
    if diff < 60 then
        return "Just now"
    elseif diff < 3600 then
        return format("%dm ago", floor(diff / 60))
    elseif diff < 86400 then
        return format("%dh ago", floor(diff / 3600))
    end
    return format("%dd ago", floor(diff / 86400))
end

local function StopTicker()
    if liveTicker and liveTicker.Cancel then
        liveTicker:Cancel()
    end
    liveTicker = nil
end

local function StartTicker()
    StopTicker()
    if IT.state.enabled and C_Timer and C_Timer.NewTicker then
        liveTicker = C_Timer.NewTicker(15, function()
            if mainFrame and mainFrame:IsShown() then
                UI.Refresh()
            else
                StopTicker()
            end
        end)
    end
end

function UI.SyncTicker()
    if IT.state.enabled and mainFrame and mainFrame:IsShown() then
        StartTicker()
    else
        StopTicker()
    end
    UI.Refresh()
end

local function BuildAltList()
    local db = IT.EnsureDB()
    local out = {}
    for _, alt in pairs(db.alts) do
        if type(alt) == "table" and alt.name then
            out[#out + 1] = alt
        end
    end
    sort(out, function(a, b)
        local ua = a.updatedAt or 0
        local ub = b.updatedAt or 0
        if ua ~= ub then
            return ua > ub
        end
        return (a.name or "") < (b.name or "")
    end)
    return out
end

local function CountMap(t)
    if type(t) ~= "table" then
        return 0
    end
    local n = 0
    for _ in pairs(t) do
        n = n + 1
    end
    return n
end

local function UpdateHeaders(f)
    if activeTab == "instances" then
        f.tabInst:Disable()
        f.tabTrades:Enable()
        f.tabAlts:Enable()
        f.col1:SetText("Instance")
        f.col2:SetText("Duration")
        f.col3:SetText("Mobs / XP")
        f.col4:SetText("Gold")
        f.col5:SetText("Lockout")
    elseif activeTab == "trades" then
        f.tabInst:Enable()
        f.tabTrades:Disable()
        f.tabAlts:Enable()
        f.col1:SetText("Player")
        f.col2:SetText("Amount")
        f.col3:SetText("Location")
        f.col4:SetText("Character")
        f.col5:SetText("When")
    else
        f.tabInst:Enable()
        f.tabTrades:Enable()
        f.tabAlts:Disable()
        f.col1:SetText("Character")
        f.col2:SetText("Gold")
        f.col3:SetText("Rested / Bags")
        f.col4:SetText("Reals")
        f.col5:SetText("Lockouts / CDs")
    end
end

local function RenderRows()
    if not (mainFrame and mainFrame:IsShown()) then
        return
    end
    local f = mainFrame
    local total = #currentList
    local maxOffset = max(0, total - ROW_POOL)
    updatingScroll = true
    f.scrollBar:SetMinMaxValues(0, maxOffset)
    local offset = floor((f.scrollBar:GetValue() or 0) + 0.5)
    if offset > maxOffset then
        offset = maxOffset
        f.scrollBar:SetValue(offset)
    end
    updatingScroll = false

    f.emptyFS:SetShown(total == 0)
    local now = IT.Now()

    for i = 1, ROW_POOL do
        local row = f.rows[i]
        local idx = offset + i
        local item = currentList[idx]
        if item then
            rowMeta[row] = { tab = activeTab, index = idx, item = item }
            if (idx % 2) == 0 then
                PaintSolid(row.bg, 1, 1, 1, 0.03)
            else
                PaintSolid(row.bg, 0, 0, 0, 0)
            end

            if activeTab == "instances" then
                local cr, cg, cb = ClassColor(item.charClass)
                row.c1:SetTextColor(cr, cg, cb)
                local tag = item.isPvp and " |cff70b0ff[PvP]|r" or ""
                row.c1:SetText((item.instanceName or "Instance") .. tag)

                local endT = item.leftTime or now
                local dur = max(0, endT - (item.enteredTime or endT))
                row.c2:SetTextColor(0.88, 0.88, 0.88)
                row.c2:SetText(item.leftTime and IT.FormatDuration(dur) or ("|cff40ff40Active|r " .. IT.FormatDuration(dur)))

                row.c3:SetTextColor(0.85, 0.85, 0.85)
                row.c3:SetText(format("%d / %d", item.mobCount or 0, item.xpGained or 0))

                row.c4:SetTextColor(1, 0.85, 0.30)
                row.c4:SetText((item.rawMoney and item.rawMoney > 0) and IT.FormatMoney(item.rawMoney) or "-")

                local ref = item.leftTime or item.enteredTime or 0
                local age = now - ref
                if not IT.CountsTowardLockout(item) then
                    row.c5:SetTextColor(0.55, 0.55, 0.55)
                    row.c5:SetText("No cap")
                elseif age < IT.HOUR_SEC then
                    row.c5:SetTextColor(1, 0.65, 0.25)
                    row.c5:SetText(IT.FormatDuration(IT.HOUR_SEC - age))
                elseif age < IT.DAY_SEC then
                    row.c5:SetTextColor(0.65, 0.78, 0.95)
                    row.c5:SetText("24h: " .. IT.FormatDuration(IT.DAY_SEC - age))
                else
                    row.c5:SetTextColor(0.50, 0.50, 0.50)
                    row.c5:SetText("Expired")
                end
                row.delBtn:Show()
            elseif activeTab == "trades" then
                local cr, cg, cb = ClassColor(item.whoClass)
                row.c1:SetTextColor(cr, cg, cb)
                row.c1:SetText(item.who or "Unknown")

                local net = (item.targetMoney or 0) - (item.playerMoney or 0)
                if net >= 0 then
                    row.c2:SetTextColor(0.30, 0.90, 0.45)
                    row.c2:SetText("+" .. IT.FormatMoney(net))
                else
                    row.c2:SetTextColor(0.95, 0.40, 0.40)
                    row.c2:SetText(IT.FormatMoney(net))
                end

                row.c3:SetTextColor(0.85, 0.85, 0.85)
                row.c3:SetText(item.where or "-")

                row.c4:SetTextColor(0.70, 0.70, 0.70)
                row.c4:SetText(item.charName or "-")

                row.c5:SetTextColor(0.60, 0.60, 0.60)
                row.c5:SetText(FormatAgo(item.time))
                row.delBtn:Hide()
            else
                local cr, cg, cb = ClassColor(item.class)
                row.c1:SetTextColor(cr, cg, cb)
                row.c1:SetText(format("%s (%d)", item.name or "Alt", item.level or 0))

                local gold = IT.GetAltGoldFromCore(item)
                row.c2:SetTextColor(1, 0.85, 0.30)
                row.c2:SetText(gold and IT.FormatMoney(gold) or "-")

                row.c3:SetTextColor(0.80, 0.88, 1)
                row.c3:SetText(format("%d%% | %d/%d", item.restedPct or 0, item.freeBags or 0, item.totalBags or 0))

                local realBossCount = CountMap(item.realsDailyBosses)
                row.c4:SetTextColor(0.45, 0.90, 0.55)
                row.c4:SetText(format("%d (%d today)", item.realsCount or 0, realBossCount))

                local activeCDs = 0
                if type(item.cooldowns) == "table" then
                    for _, endAt in pairs(item.cooldowns) do
                        if type(endAt) == "number" and endAt > now then
                            activeCDs = activeCDs + 1
                        end
                    end
                end
                local activeLocks = 0
                if type(item.raidLockouts) == "table" then
                    for j = 1, #item.raidLockouts do
                        if (item.raidLockouts[j].expiresAt or 0) > now then
                            activeLocks = activeLocks + 1
                        end
                    end
                end
                row.c5:SetTextColor(0.85, 0.85, 0.85)
                row.c5:SetText(format("%d lock / %d CD", activeLocks, activeCDs))
                row.delBtn:Hide()
            end
            row:Show()
        else
            rowMeta[row] = nil
            row:Hide()
        end
    end
end

local function ShowRowTooltip(row)
    local meta = rowMeta[row]
    if not (meta and meta.item and GameTooltip) then
        return
    end
    local item = meta.item
    local now = IT.Now()
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")

    if meta.tab == "instances" then
        GameTooltip:AddLine(item.instanceName or "Instance", 1, 209 / 255, 0)
        GameTooltip:AddDoubleLine("Character", format("%s (Lv %d -> %d)", item.charName or "?", item.levelEntered or 0, item.levelLeft or item.levelEntered or 0), 0.7, 0.7, 0.7, 1, 1, 1)
        GameTooltip:AddDoubleLine("Entered / Exited", format("%s / %s", FormatClockTime(item.enteredTime), item.leftTime and FormatClockTime(item.leftTime) or "Active"), 0.7, 0.7, 0.7, 0.9, 0.9, 0.9)
        local dur = max(0, (item.leftTime or now) - (item.enteredTime or now))
        GameTooltip:AddDoubleLine("Duration", IT.FormatDuration(dur), 0.7, 0.7, 0.7, 1, 1, 1)
        local mobs = item.mobCount or 0
        local xp = item.xpGained or 0
        local xpMob = mobs > 0 and floor(xp / mobs) or 0
        GameTooltip:AddDoubleLine("Mobs / XP", format("%d mobs | %d XP (%d/mob)", mobs, xp, xpMob), 0.7, 0.7, 0.7, 0.55, 0.85, 1)
        GameTooltip:AddDoubleLine("Raw Gold", IT.FormatMoney(item.rawMoney or 0), 0.7, 0.7, 0.7, 1, 0.85, 0.30)
        if item.realsGained and item.realsGained > 0 then
            GameTooltip:AddDoubleLine("Reals Looted", tostring(item.realsGained), 0.7, 0.7, 0.7, 0.45, 0.95, 0.55)
        end
        if type(item.rep) == "table" and next(item.rep) then
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine("Reputation:", 1, 209 / 255, 0)
            for fac, amt in pairs(item.rep) do
                GameTooltip:AddDoubleLine("  " .. tostring(fac), "+" .. tostring(amt), 0.85, 0.85, 0.85, 0.45, 0.90, 0.55)
            end
        end
        if type(item.bosses) == "table" and #item.bosses > 0 then
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine("Bosses Defeated:", 1, 209 / 255, 0)
            for i = 1, #item.bosses do
                GameTooltip:AddLine("  " .. tostring(item.bosses[i]), 0.90, 0.90, 0.90)
            end
        end
        if type(item.group) == "table" and #item.group > 0 then
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine("Group Roster:", 1, 209 / 255, 0)
            local limit = min(10, #item.group)
            for i = 1, limit do
                local m = item.group[i]
                local cr, cg, cb = ClassColor(m.class)
                GameTooltip:AddDoubleLine("  " .. (m.name or "?"), "Lv " .. tostring(m.level or 0), cr, cg, cb, 0.75, 0.75, 0.75)
            end
            if #item.group > limit then
                GameTooltip:AddLine(format("  +%d more members", #item.group - limit), 0.65, 0.65, 0.65)
            end
        end
    elseif meta.tab == "trades" then
        GameTooltip:AddLine("Gold Trade", 1, 209 / 255, 0)
        GameTooltip:AddDoubleLine("Partner", item.who or "Unknown", 0.7, 0.7, 0.7, 1, 1, 1)
        if (item.playerMoney or 0) > 0 then
            GameTooltip:AddDoubleLine("Gave", IT.FormatMoney(item.playerMoney), 0.7, 0.7, 0.7, 0.95, 0.40, 0.40)
        end
        if (item.targetMoney or 0) > 0 then
            GameTooltip:AddDoubleLine("Received", IT.FormatMoney(item.targetMoney), 0.7, 0.7, 0.7, 0.30, 0.90, 0.45)
        end
        GameTooltip:AddDoubleLine("Location", item.where or "-", 0.7, 0.7, 0.7, 0.9, 0.9, 0.9)
        GameTooltip:AddDoubleLine("Time", FormatClockTime(item.time) .. " (" .. FormatAgo(item.time) .. ")", 0.7, 0.7, 0.7, 0.75, 0.75, 0.75)
    else
        local cr, cg, cb = ClassColor(item.class)
        GameTooltip:AddLine(format("%s (Lv %d)", item.name or "Alt", item.level or 0), cr, cg, cb)
        GameTooltip:AddDoubleLine("Durability", tostring(item.durabilityPct or 100) .. "%", 0.7, 0.7, 0.7, 1, 1, 1)
        GameTooltip:AddDoubleLine("Rested XP", format("%d%% (%d)", item.restedPct or 0, item.restedXP or 0), 0.7, 0.7, 0.7, 0.55, 0.85, 1)
        GameTooltip:AddDoubleLine("Undermine Reals", format("%d / %d", item.realsCount or 0, IT.REAL_CAP), 0.7, 0.7, 0.7, 0.45, 0.95, 0.55)

        if type(item.realsDailyBosses) == "table" and next(item.realsDailyBosses) then
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine("Daily Real Bosses Looted:", 1, 209 / 255, 0)
            for bName in pairs(item.realsDailyBosses) do
                GameTooltip:AddLine("  " .. tostring(bName), 0.45, 0.95, 0.55)
            end
        end
        if type(item.cooldowns) == "table" and next(item.cooldowns) then
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine("Profession Cooldowns:", 1, 209 / 255, 0)
            for cdName, endAt in pairs(item.cooldowns) do
                if type(endAt) == "number" and endAt > now then
                    GameTooltip:AddDoubleLine("  " .. tostring(cdName), IT.FormatDuration(endAt - now), 0.9, 0.9, 0.9, 1, 0.75, 0.30)
                end
            end
        end
        if type(item.raidLockouts) == "table" and #item.raidLockouts > 0 then
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine("Saved Instance Lockouts:", 1, 209 / 255, 0)
            for i = 1, #item.raidLockouts do
                local lk = item.raidLockouts[i]
                if (lk.expiresAt or 0) > now then
                    GameTooltip:AddDoubleLine(
                        format("  %s (%d/%d)", lk.name or "?", lk.progress or 0, lk.maxBosses or 0),
                        IT.FormatDuration(lk.expiresAt - now),
                        0.9, 0.9, 0.9, 0.75, 0.85, 1
                    )
                end
            end
        end
    end
    GameTooltip:Show()
end

function UI.Refresh()
    if not (mainFrame and mainFrame:IsShown()) then
        return
    end
    local f = mainFrame
    local db = IT.EnsureDB()
    f.lockoutFS:SetText(IT.GetLockoutSummaryLine())
    f.sumCB:SetChecked(db.settings.printSummary and true or false)
    f.resetCB:SetChecked(db.settings.announceReset and true or false)
    UpdateHeaders(f)
    if activeTab == "instances" then
        currentList = db.instances
    elseif activeTab == "trades" then
        currentList = db.trades
    else
        currentList = BuildAltList()
    end
    RenderRows()
end

local function EnsureWindow()
    if mainFrame then
        return mainFrame
    end
    local f = CreateFrame("Frame", "XiusInstanceTrackerFrame", UIParent, "BackdropTemplate")
    f:SetSize(WIN_W, WIN_H)
    f:SetPoint("CENTER")
    f:SetFrameStrata("DIALOG")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetBackdrop({
        bgFile = "Interface\\Buttons\\WHITE8X8",
        edgeFile = "Interface\\Buttons\\WHITE8X8",
        tile = false,
        edgeSize = 1,
        insets = { left = 1, right = 1, top = 1, bottom = 1 },
    })
    f:SetBackdropColor(0.06, 0.06, 0.08, 0.93)
    f:SetBackdropBorderColor(0.29, 0.29, 0.31, 0.95)
    f:Hide()

    f:SetScript("OnDragStart", function(self)
        if not IT.InCombat() then
            self:StartMoving()
        end
    end)
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local p, _, rp, x, y = self:GetPoint(1)
        if p and x and y then
            IT.GetSettings().windowPos = { p, rp or p, floor(x + 0.5), floor(y + 0.5) }
        end
    end)

    local pos = IT.GetSettings().windowPos
    if type(pos) == "table" and pos[1] then
        f:ClearAllPoints()
        f:SetPoint(pos[1], UIParent, pos[2] or pos[1], pos[3] or 0, pos[4] or 0)
    end

    local core = _G.XiusCore
    if type(core) == "table" and core.RegisterMover then
        pcall(core.RegisterMover, core, "instanceTracker", f, "Instance Tracker")
    end

    local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOPLEFT", f, "TOPLEFT", 12, -10)
    title:SetTextColor(1, 209 / 255, 0)
    title:SetText("Xius Instance Tracker")

    local lockoutFS = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    lockoutFS:SetPoint("TOPRIGHT", f, "TOPRIGHT", -32, -11)
    lockoutFS:SetTextColor(0.85, 0.90, 1)
    f.lockoutFS = lockoutFS

    local closeBtn = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    closeBtn:SetPoint("TOPRIGHT", f, "TOPRIGHT", -2, -2)
    closeBtn:SetScript("OnClick", function() f:Hide() end)

    local rule = f:CreateTexture(nil, "ARTWORK")
    rule:SetPoint("TOPLEFT", f, "TOPLEFT", 10, -30)
    rule:SetPoint("TOPRIGHT", f, "TOPRIGHT", -10, -30)
    rule:SetHeight(1)
    PaintSolid(rule, 0.29, 0.29, 0.31, 0.90)

    local function MakeTab(x, w, label, key)
        local b = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
        b:SetSize(w, 22)
        b:SetPoint("TOPLEFT", f, "TOPLEFT", x, -36)
        b:SetText(label)
        b:SetScript("OnClick", function()
            activeTab = key
            f.scrollBar:SetValue(0)
            UI.Refresh()
        end)
        return b
    end
    f.tabInst = MakeTab(12, 92, "Instances", "instances")
    f.tabTrades = MakeTab(108, 82, "Trades", "trades")
    f.tabAlts = MakeTab(194, 112, "Alts / Lockouts", "alts")

    local refreshBtn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    refreshBtn:SetSize(72, 22)
    refreshBtn:SetPoint("TOPRIGHT", f, "TOPRIGHT", -12, -36)
    refreshBtn:SetText("Refresh")
    refreshBtn:SetScript("OnClick", function()
        IT.UpdateAltSnapshot()
        UI.Refresh()
    end)

    local listBox = CreateFrame("Frame", nil, f, "BackdropTemplate")
    listBox:SetPoint("TOPLEFT", f, "TOPLEFT", 12, -64)
    listBox:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -12, 34)
    listBox:SetBackdrop({
        bgFile = "Interface\\Buttons\\WHITE8X8",
        edgeFile = "Interface\\Buttons\\WHITE8X8",
        tile = false,
        edgeSize = 1,
        insets = { left = 1, right = 1, top = 1, bottom = 1 },
    })
    listBox:SetBackdropColor(0.04, 0.04, 0.06, 0.85)
    listBox:SetBackdropBorderColor(0.24, 0.24, 0.28, 0.90)
    listBox:EnableMouseWheel(true)

    local function MakeHeader(x, w)
        local fs = listBox:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        fs:SetPoint("TOPLEFT", listBox, "TOPLEFT", x, -6)
        fs:SetWidth(w)
        fs:SetJustifyH("LEFT")
        fs:SetTextColor(1, 209 / 255, 0)
        return fs
    end
    f.col1 = MakeHeader(10, 165)
    f.col2 = MakeHeader(180, 90)
    f.col3 = MakeHeader(274, 100)
    f.col4 = MakeHeader(378, 86)
    f.col5 = MakeHeader(468, 80)

    local scrollBar = CreateFrame("Slider", nil, listBox, "UIPanelScrollBarTemplate")
    scrollBar:SetPoint("TOPRIGHT", listBox, "TOPRIGHT", -4, -36)
    scrollBar:SetPoint("BOTTOMRIGHT", listBox, "BOTTOMRIGHT", -4, 18)
    scrollBar:SetScript("OnValueChanged", function()
        if not updatingScroll then
            RenderRows()
        end
    end)
    updatingScroll = true
    scrollBar:SetMinMaxValues(0, 0)
    scrollBar:SetValueStep(1)
    scrollBar:SetValue(0)
    updatingScroll = false
    f.scrollBar = scrollBar

    listBox:SetScript("OnMouseWheel", function(_, delta)
        local cur = scrollBar:GetValue() or 0
        local minV, maxV = scrollBar:GetMinMaxValues()
        scrollBar:SetValue(max(minV, min(maxV, cur - (delta * 2))))
    end)

    local emptyFS = listBox:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    emptyFS:SetPoint("CENTER", listBox, "CENTER", 0, -6)
    emptyFS:SetText("No entries recorded yet.")
    emptyFS:Hide()
    f.emptyFS = emptyFS

    f.rows = {}
    for i = 1, ROW_POOL do
        local row = CreateFrame("Button", nil, listBox)
        row:SetHeight(ROW_H)
        row:SetPoint("TOPLEFT", listBox, "TOPLEFT", 2, -22 - ((i - 1) * ROW_H))
        row:SetPoint("TOPRIGHT", listBox, "TOPRIGHT", -24, -22 - ((i - 1) * ROW_H))
        row:Hide()

        local bg = row:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints()
        row.bg = bg

        local function MakeCell(x, w)
            local fs = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            fs:SetPoint("LEFT", row, "LEFT", x, 0)
            fs:SetWidth(w)
            fs:SetJustifyH("LEFT")
            fs:SetWordWrap(false)
            return fs
        end
        row.c1 = MakeCell(8, 165)
        row.c2 = MakeCell(178, 90)
        row.c3 = MakeCell(272, 100)
        row.c4 = MakeCell(376, 86)
        row.c5 = MakeCell(466, 62)

        local delBtn = CreateFrame("Button", nil, row)
        delBtn:SetSize(16, 16)
        delBtn:SetPoint("RIGHT", row, "RIGHT", -2, 0)
        local delFS = delBtn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        delFS:SetPoint("CENTER")
        delFS:SetTextColor(0.90, 0.35, 0.35)
        delFS:SetText("X")
        delBtn:SetScript("OnClick", function()
            local meta = rowMeta[row]
            if meta and meta.tab == "instances" and meta.index then
                IT.DeleteInstance(meta.index)
            end
        end)
        row.delBtn = delBtn

        row:SetScript("OnEnter", function(self)
            PaintSolid(self.bg, 1, 209 / 255, 0, 0.14)
            ShowRowTooltip(self)
        end)
        row:SetScript("OnLeave", function(self)
            local meta = rowMeta[self]
            if meta and (meta.index % 2) == 0 then
                PaintSolid(self.bg, 1, 1, 1, 0.03)
            else
                PaintSolid(self.bg, 0, 0, 0, 0)
            end
            if GameTooltip and GameTooltip:IsOwned(self) then
                GameTooltip:Hide()
            end
        end)
        f.rows[i] = row
    end

    -- Footer quick toggles
    local sumCB = CreateFrame("CheckButton", nil, f, "UICheckButtonTemplate")
    sumCB:SetSize(20, 20)
    sumCB:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 12, 8)
    local sumFS = sumCB:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    sumFS:SetPoint("LEFT", sumCB, "RIGHT", 2, 0)
    sumFS:SetText("Print run summary on exit")
    sumCB:SetScript("OnClick", function(self)
        IT.GetSettings().printSummary = self:GetChecked() and true or false
    end)
    f.sumCB = sumCB

    local resetCB = CreateFrame("CheckButton", nil, f, "UICheckButtonTemplate")
    resetCB:SetSize(20, 20)
    resetCB:SetPoint("LEFT", sumFS, "RIGHT", 18, 0)
    local resetFS = resetCB:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    resetFS:SetPoint("LEFT", resetCB, "RIGHT", 2, 0)
    resetFS:SetText("Announce resets to group")
    resetCB:SetScript("OnClick", function(self)
        IT.GetSettings().announceReset = self:GetChecked() and true or false
    end)
    f.resetCB = resetCB

    f:SetScript("OnShow", function()
        IT.UpdateAltSnapshot()
        UI.Refresh()
        StartTicker()
    end)
    f:SetScript("OnHide", function()
        StopTicker()
    end)

    if _G.UISpecialFrames then
        _G.UISpecialFrames[#_G.UISpecialFrames + 1] = "XiusInstanceTrackerFrame"
    end
    mainFrame = f
    return f
end

function UI.Toggle(tab)
    if IT.InCombat() then
        IT.Log("Cannot toggle window during combat.")
        return
    end
    local f = EnsureWindow()
    if tab and (tab == "instances" or tab == "trades" or tab == "alts") then
        activeTab = tab
    end
    if f:IsShown() and not tab then
        f:Hide()
    else
        f:Show()
        UI.Refresh()
    end
end

function UI.BuildOptionsTab(api)
    local s = IT.GetSettings()
    api:AddSection("Instance Tracker")
    api:AddCheckbox("Enable instance & lockout tracking", function()
        return s.enabled and true or false
    end, function(v)
        IT.SetEnabled(v)
    end, "Track 10/hour & 30/24h lockouts (from exit time), run stats, gold trades, and alt snapshots.")

    api:AddCheckbox("Track PvP battlegrounds & arenas", function()
        return s.trackPvP and true or false
    end, function(v)
        s.trackPvP = v and true or false
        if IT.state.enabled then FBT.Fn.SyncInstanceRunTimer() end
    end, "Log PvP instances in the run list (excluded from the 10/hr & 30/24h dungeon lockout cap).")

    api:AddCheckbox("Print run summary on zoning out", function()
        return s.printSummary and true or false
    end, function(v)
        s.printSummary = v and true or false
    end, "Print a compact duration, mob, XP, and raw gold summary when leaving an instance.")

    api:AddCheckbox("Send run summary to party/raid chat", function()
        return s.summaryToGroup and true or false
    end, function(v)
        s.summaryToGroup = v and true or false
    end, "When enabled alongside run summaries, posts the summary to party/raid instead of local chat.")

    api:AddCheckbox("Announce instance resets to group", function()
        return s.announceReset and true or false
    end, function(v)
        s.announceReset = v and true or false
    end, "Announce instance reset success/failure messages to party or raid chat.")

    api:AddButtonGroup({
        gap = 8,
        buttons = {
            {
                text = "Open Instance Tracker (/xit)",
                width = 185,
                onClick = function()
                    UI.Toggle("instances")
                end,
            },
            {
                text = "Alts & Lockouts",
                width = 120,
                onClick = function()
                    UI.Toggle("alts")
                end,
            },
        },
    })
end

---------------------------------------------------------------------------
-- Slash Command (/xit)
---------------------------------------------------------------------------

local function HandleSlash(msg)
    local cmd = type(msg) == "string" and string.lower(string.gsub(msg, "^%s*(.-)%s*$", "%1")) or ""
    if cmd == "trades" or cmd == "trade" then
        UI.Toggle("trades")
    elseif cmd == "alts" or cmd == "alt" or cmd == "lockouts" then
        UI.Toggle("alts")
    elseif cmd == "instances" or cmd == "runs" then
        UI.Toggle("instances")
    else
        UI.Toggle()
    end
end

if type(_G.SlashCmdList) == "table" and not _G.SlashCmdList["XIUSINSTANCETRACKER"] then
    _G["SLASH_XIUSINSTANCETRACKER1"] = "/xit"
    _G.SlashCmdList["XIUSINSTANCETRACKER"] = HandleSlash
end

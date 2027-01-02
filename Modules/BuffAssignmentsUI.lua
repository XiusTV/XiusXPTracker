--[[
    Xius Tracker — Buff Assignments UI (PallyPower Layout in XiusCore UI Style)
    Matches XiusCore's active UI Style (Blizzard Modern / Blizzard Classic) via
    BasicFrameTemplateWithInset / warm espresso gradient / bronze-gold borders
    and XiusCoreSettingsLib:RegisterThemeCallback.
    Uses LOW frame strata + SetToplevel(false) so the Buff Bar, Pop-Out, and
    Assignment Grid always stay behind default Blizzard UI panels.
]]

local _, FBT = ...
local BA = FBT.BuffAssignments
if not BA then
    return
end

BA.UI = BA.UI or {}
local UI = BA.UI
local State = BA.State

local type = type
local pairs = pairs
local ipairs = ipairs
local pcall = pcall
local tostring = tostring
local tonumber = tonumber
local floor = math.floor
local max = math.max
local min = math.min
local format = string.format
local sort = table.sort
local CreateFrame = CreateFrame
local UIParent = UIParent

_G.BINDING_HEADER_XIUSTRACKER = "Xius Tracker"
_G["BINDING_NAME_CLICK XiusTrackerSmartBuffBtn:LeftButton"] = "All-in-One Smart Buff"

-- Per-row status coloring (subtle dark fills + crisp status borders)
local STATUS_STYLE = {
    ok       = { bg = { 0.086, 0.141, 0.094, 0.92 }, bd = { 0.180, 0.490, 0.196, 0.95 }, tx = { 0.42, 0.88, 0.45 } },
    expiring = { bg = { 0.149, 0.129, 0.071, 0.92 }, bd = { 0.831, 0.627, 0.090, 0.95 }, tx = { 1.00, 0.84, 0.31 } },
    unknown  = { bg = { 0.118, 0.110, 0.078, 0.90 }, bd = { 0.640, 0.540, 0.240, 0.92 }, tx = { 0.92, 0.82, 0.45 } },
    oor      = { bg = { 0.075, 0.075, 0.082, 0.85 }, bd = { 0.360, 0.360, 0.390, 0.80 }, tx = { 0.58, 0.58, 0.62 } },
    missing  = { bg = { 0.149, 0.071, 0.071, 0.92 }, bd = { 0.718, 0.110, 0.110, 0.95 }, tx = { 1.00, 0.42, 0.42 } },
    none     = { bg = { 0.075, 0.065, 0.060, 0.88 }, bd = { 0.420, 0.330, 0.170, 0.88 }, tx = { 0.72, 0.66, 0.56 } },
}
local OOR_ALPHA = 0.48
local RANGE_POLL_INTERVAL = 0.35

local BRONZE_BORDER = { 0.72, 0.56, 0.28, 0.95 }
local BRONZE_DIVIDER = { 0.45, 0.35, 0.16, 0.85 }
local BRONZE_SLOT_BD = { 0.45, 0.35, 0.18, 0.90 }

local BAR_PAD = 8
local BAR_ROW_W = 154
local BAR_W = BAR_ROW_W + BAR_PAD * 2
local ROW_H = 34
local ROW_GAP = 3
local H_PAD = 6
local H_GAP = 5
local H_GRIP_W = 12
local H_SLOT_W = 48
local H_SLOT_H = 54
local POP_PAD = 6
local POP_ROW_W = 186
local POP_H = 30

local GRID_CELL = 36
local GRID_GAP = 6
local GRID_STRIDE = GRID_CELL + GRID_GAP
local GRID_ROW_H = 42
local GRID_NAME_W = 114
local GRID_FOOTER_H = 30

local ORIENTATION_ITEMS = {
    { value = "VERTICAL",   text = "Vertical" },
    { value = "HORIZONTAL", text = "Horizontal" },
}

local barFrame
local handleBtn
local auraBtn
local smartBtn
local classBtns = {}
local popoutFrame
local popBtns = {}
local popCloseTimer = 0
local popActiveClass = nil
local popAnchorBtn = nil
local gridFrame
local gridRows = {}
local moverRegistered = false
local themeCallbackRegistered = false
local pendingCombatRefresh = false
local pendingDragStop = false

local AURA_ORDER = { "none", "devotion", "retribution", "concentration", "shadow", "frost", "fire", "sanctity" }

local function CoreUI()
    return _G.XiusCore and _G.XiusCore.UI or nil
end

local function SettingsLib()
    return _G.XiusCoreSettingsLib or _G.XiusUISettingsLib
end

local function IsClassicTheme()
    local lib = SettingsLib()
    return (lib and lib.IsClassicTheme and lib:IsClassicTheme()) and true or false
end

local function CreateBackdropFrame(name, parent, template)
    local tmpl = template or (BackdropTemplateMixin and "BackdropTemplate") or nil
    if tmpl then
        local ok, frame = pcall(CreateFrame, "Frame", name, parent, tmpl)
        if ok and frame then
            return frame
        end
    end
    return CreateFrame("Frame", name, parent)
end

local function FormatClock(sec)
    if not sec or sec <= 0 then
        return ""
    end
    local s = floor(sec + 0.5)
    local m = floor(s / 60)
    local r = s % 60
    if m >= 60 then
        return format("%dh%02d", floor(m / 60), m % 60)
    end
    return format("%d:%02d", m, r)
end

local function SetOutlineFont(fs, size, r, g, b)
    local cui = CoreUI()
    if cui and cui.StyleHudText then
        cui.StyleHudText(fs, GameFontHighlight, size, r, g, b)
    end
    if fs.GetFont and fs.SetFont then
        local ok, face = pcall(fs.GetFont, fs)
        if ok and type(face) == "string" and face ~= "" then
            pcall(fs.SetFont, fs, face, size or 12, "OUTLINE")
        end
    end
    if r and g and b and fs.SetTextColor then
        fs:SetTextColor(r, g, b, 1)
    end
end

local function MakeEdges(frame, r, g, b, a, thickness)
    local t = thickness or 1
    local edges = {}
    local top = frame:CreateTexture(nil, "OVERLAY")
    top:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
    top:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, 0)
    top:SetHeight(t)
    edges[1] = top

    local bot = frame:CreateTexture(nil, "OVERLAY")
    bot:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 0, 0)
    bot:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 0)
    bot:SetHeight(t)
    edges[2] = bot

    local left = frame:CreateTexture(nil, "OVERLAY")
    left:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
    left:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 0, 0)
    left:SetWidth(t)
    edges[3] = left

    local right = frame:CreateTexture(nil, "OVERLAY")
    right:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, 0)
    right:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 0)
    right:SetWidth(t)
    edges[4] = right

    for i = 1, 4 do
        edges[i]:SetColorTexture(r, g, b, a)
    end
    return edges
end

local function SetEdgeThickness(edges, t)
    if not edges then
        return
    end
    edges[1]:SetHeight(t)
    edges[2]:SetHeight(t)
    edges[3]:SetWidth(t)
    edges[4]:SetWidth(t)
end

local function SafeCoord(v)
    if v == nil then
        return nil
    end
    if type(_G.issecretvalue) == "function" then
        local ok, sec = pcall(_G.issecretvalue, v)
        if ok and sec then
            return nil
        end
    end
    return type(v) == "number" and v or nil
end

local function AnchorBarTooltip(tt, owner, avoidPopout, isPopoutBtn)
    if not tt or not owner then
        return
    end
    if not barFrame then
        tt:SetOwner(owner, "ANCHOR_RIGHT")
        return
    end

    local screenW = SafeCoord(UIParent and UIParent:GetWidth()) or 1920
    local screenH = SafeCoord(UIParent and UIParent:GetHeight()) or 1080
    local bLeft = SafeCoord(barFrame:GetLeft()) or 0
    local bRight = SafeCoord(barFrame:GetRight()) or 0
    local bTop = SafeCoord(barFrame:GetTop()) or 0
    local bBot = SafeCoord(barFrame:GetBottom()) or 0
    local bCx = SafeCoord(barFrame:GetCenter()) or ((bLeft + bRight) * 0.5)
    local _, bCyRaw = barFrame:GetCenter()
    local bCy = SafeCoord(bCyRaw) or ((bTop + bBot) * 0.5)

    local popShown = popoutFrame and popoutFrame:IsShown()
    local pLeft = popShown and SafeCoord(popoutFrame:GetLeft()) or nil
    local pRight = popShown and SafeCoord(popoutFrame:GetRight()) or nil
    local pTop = popShown and SafeCoord(popoutFrame:GetTop()) or nil
    local pBot = popShown and SafeCoord(popoutFrame:GetBottom()) or nil

    local roomTop = screenH - bTop
    local roomBot = bBot
    local roomLeft = bLeft
    local roomRight = screenW - bRight

    tt:SetOwner(owner, "ANCHOR_NONE")
    tt:ClearAllPoints()

    if BA.DB().barOrientation == "HORIZONTAL" then
        local barTopHalf = bCy >= (screenH * 0.5)
        if isPopoutBtn and popShown then
            -- Hovering a popout row under/over a horizontal bar: anchor to the side of the popout with most room
            local pRoomRight = pRight and (screenW - pRight) or roomRight
            local pRoomLeft = pLeft or roomLeft
            if pRoomRight >= 240 or pRoomRight >= pRoomLeft then
                tt:SetPoint("TOPLEFT", popoutFrame, "TOPRIGHT", 8, 0)
            else
                tt:SetPoint("TOPRIGHT", popoutFrame, "TOPLEFT", -8, 0)
            end
        elseif avoidPopout or popShown then
            -- Popout opens below when barTopHalf, above when not barTopHalf; place tooltip on opposite side if room allows, else to the side
            if barTopHalf then
                if roomTop >= 170 then
                    tt:SetPoint("BOTTOM", barFrame, "TOP", 0, 8)
                elseif roomRight >= 240 or roomRight >= roomLeft then
                    tt:SetPoint("TOPLEFT", barFrame, "TOPRIGHT", 10, 0)
                else
                    tt:SetPoint("TOPRIGHT", barFrame, "TOPLEFT", -10, 0)
                end
            else
                if roomBot >= 170 then
                    tt:SetPoint("TOP", barFrame, "BOTTOM", 0, -8)
                elseif roomRight >= 240 or roomRight >= roomLeft then
                    tt:SetPoint("BOTTOMLEFT", barFrame, "BOTTOMRIGHT", 10, 0)
                else
                    tt:SetPoint("BOTTOMRIGHT", barFrame, "BOTTOMLEFT", -10, 0)
                end
            end
        else
            if barTopHalf and roomBot >= 170 then
                tt:SetPoint("TOP", barFrame, "BOTTOM", 0, -8)
            elseif (not barTopHalf) and roomTop >= 170 then
                tt:SetPoint("BOTTOM", barFrame, "TOP", 0, 8)
            elseif roomRight >= 240 or roomRight >= roomLeft then
                tt:SetPoint("TOPLEFT", barFrame, "TOPRIGHT", 10, 0)
            else
                tt:SetPoint("TOPRIGHT", barFrame, "TOPLEFT", -10, 0)
            end
        end
    else
        -- Vertical bar: popout opens LEFT when bar is in right half, RIGHT when bar is in left half
        local barRightHalf = bCx >= (screenW * 0.5)
        if isPopoutBtn and popShown then
            local pRoomLeft = pLeft or 0
            local pRoomRight = pRight and (screenW - pRight) or 0
            local pRoomBot = pBot or 0
            local pRoomTop = pTop and (screenH - pTop) or 0
            if barRightHalf then
                if pRoomLeft >= 240 then
                    tt:SetPoint("TOPRIGHT", popoutFrame, "TOPLEFT", -8, 0)
                elseif pRoomBot >= 150 then
                    tt:SetPoint("TOP", popoutFrame, "BOTTOM", 0, -8)
                elseif pRoomTop >= 150 then
                    tt:SetPoint("BOTTOM", popoutFrame, "TOP", 0, 8)
                else
                    tt:SetPoint("TOPLEFT", barFrame, "TOPRIGHT", 10, 0)
                end
            else
                if pRoomRight >= 240 then
                    tt:SetPoint("TOPLEFT", popoutFrame, "TOPRIGHT", 8, 0)
                elseif pRoomBot >= 150 then
                    tt:SetPoint("TOP", popoutFrame, "BOTTOM", 0, -8)
                elseif pRoomTop >= 150 then
                    tt:SetPoint("BOTTOM", popoutFrame, "TOP", 0, 8)
                else
                    tt:SetPoint("TOPRIGHT", barFrame, "TOPLEFT", -10, 0)
                end
            end
        elseif avoidPopout or popShown then
            -- Anchor on the opposite horizontal side of barFrame from the popout; never over sibling bar buttons
            if barRightHalf then
                if roomRight >= 220 then
                    tt:SetPoint("TOPLEFT", barFrame, "TOPRIGHT", 10, 0)
                elseif roomBot >= 170 then
                    tt:SetPoint("TOP", barFrame, "BOTTOM", 0, -8)
                else
                    tt:SetPoint("BOTTOM", barFrame, "TOP", 0, 8)
                end
            else
                if roomLeft >= 220 then
                    tt:SetPoint("TOPRIGHT", barFrame, "TOPLEFT", -10, 0)
                elseif roomBot >= 170 then
                    tt:SetPoint("TOP", barFrame, "BOTTOM", 0, -8)
                else
                    tt:SetPoint("BOTTOM", barFrame, "TOP", 0, 8)
                end
            end
        else
            if barRightHalf then
                tt:SetPoint("TOPRIGHT", barFrame, "TOPLEFT", -10, 0)
            else
                tt:SetPoint("TOPLEFT", barFrame, "TOPRIGHT", 10, 0)
            end
        end
    end
end

local function ColoredPlayerName(entry)
    local meta = entry and BA.CLASS_META[entry.class]
    local hex = (meta and meta.hex) or "FFFFFF"
    return "|cff" .. hex .. tostring(entry and entry.name or "?") .. "|r"
end

local function ShowCellTooltip(btn)
    if not _G.GameTooltip then
        return
    end
    local s = btn._summary
    if not s then
        return
    end
    local tt = _G.GameTooltip
    AnchorBarTooltip(tt, btn, btn._classToken ~= nil)
    tt:SetText(btn._tipHeader or s.fullLabel or s.label or "Buff", 1, 0.82, 0)
    local total = s.total or 0
    local missing = s.missing or 0
    if total > 0 then
        local buffed = max(0, total - missing)
        if missing == 0 then
            tt:AddLine(format("Buffed: %d/%d", buffed, total), 0.45, 0.95, 0.55)
        else
            tt:AddLine(format("Buffed: %d/%d  (%d missing)", buffed, total, missing), 1.0, 0.65, 0.40)
        end
    else
        tt:AddLine("No eligible players in group.", 0.68, 0.68, 0.68)
    end

    local mList = s.missingList
    if type(mList) == "table" and #mList > 0 then
        tt:AddLine(" ")
        tt:AddLine(format("Missing (%d):", #mList), 1.0, 0.42, 0.42)
        local cap = min(#mList, 20)
        if cap <= 6 then
            for i = 1, cap do
                tt:AddLine("  " .. ColoredPlayerName(mList[i]), 1, 1, 1)
            end
        else
            local line = ""
            for i = 1, cap do
                local nm = ColoredPlayerName(mList[i])
                line = (line == "") and ("  " .. nm) or (line .. ", " .. nm)
                if (i % 4 == 0) or i == cap then
                    tt:AddLine(line, 1, 1, 1)
                    line = ""
                end
            end
        end
        if #mList > cap then
            tt:AddLine(format("  ...and %d more", #mList - cap), 0.72, 0.72, 0.72)
        end
    end

    local eList = s.expiringList
    if type(eList) == "table" and #eList > 0 then
        tt:AddLine(" ")
        tt:AddLine(format("Expiring (%d):", #eList), 1.0, 0.84, 0.30)
        local cap = min(#eList, 20)
        for i = 1, cap do
            local e = eList[i]
            tt:AddLine(format("  %s |cffFFD100(%s)|r", ColoredPlayerName(e), FormatClock(e.rem)), 1, 1, 1)
        end
        if #eList > cap then
            tt:AddLine(format("  ...and %d more", #eList - cap), 0.72, 0.72, 0.72)
        end
    end
    if btn._classToken and BA.PlayerClass() == "PALADIN" then
        tt:AddLine(" ")
        tt:AddLine("Left-Click: Cast  |  Scroll Wheel: Cycle Blessing", 0.72, 0.72, 0.72)
    end
    tt:Show()
end

local function RefreshBuffTrackerAlerts()
    local bt = FBT.BuffTracker
    if bt and bt.Engine and bt.Engine.Refresh then
        bt.Engine.Refresh(true)
    end
end

local function PaintWarmEspressoBg(tex, classic)
    if not tex then
        return
    end
    if classic then
        tex:SetTexture("Interface\\DialogFrame\\UI-DialogBox-Background")
        tex:SetVertexColor(0.95, 0.92, 0.88, 0.96)
    elseif tex.SetGradient and CreateColor then
        tex:SetTexture("Interface\\Buttons\\WHITE8X8")
        tex:SetVertexColor(1, 1, 1, 1)
        pcall(tex.SetGradient, tex, "VERTICAL", CreateColor(0.05, 0.04, 0.04, 0.95), CreateColor(0.09, 0.08, 0.07, 0.92))
    else
        tex:SetColorTexture(0.07, 0.06, 0.06, 0.92)
    end
end

local function ApplyHudSuiteChrome(frame)
    if not frame then
        return
    end
    local classic = IsClassicTheme()
    if not frame._xiusEspressoBg then
        local bg = frame:CreateTexture(nil, "BACKGROUND", nil, -6)
        bg:SetPoint("TOPLEFT", frame, "TOPLEFT", 3, -3)
        bg:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -3, 3)
        frame._xiusEspressoBg = bg
    end
    PaintWarmEspressoBg(frame._xiusEspressoBg, classic)

    if frame.SetBackdrop then
        local edgeFile = classic and "Interface\\DialogFrame\\UI-DialogBox-Gold-Border" or "Interface\\Tooltips\\UI-Tooltip-Border"
        local edgeSize = classic and 16 or 14
        pcall(frame.SetBackdrop, frame, {
            bgFile = nil,
            edgeFile = edgeFile,
            tile = true,
            tileSize = 16,
            edgeSize = edgeSize,
            insets = { left = 4, right = 4, top = 4, bottom = 4 },
        })
        local setBorder = frame["SetBackdropBorderColor"]
        if setBorder then
            if classic then
                pcall(setBorder, frame, 1, 1, 1, 1)
            else
                pcall(setBorder, frame, BRONZE_BORDER[1], BRONZE_BORDER[2], BRONZE_BORDER[3], BRONZE_BORDER[4])
            end
        end
    end
end

local function ApplyGridSuiteChrome(frame)
    if not frame then
        return
    end
    local classic = IsClassicTheme()
    PaintWarmEspressoBg(frame._xiusWindowBg, classic)
    if frame._xiusClassicBorder then
        frame._xiusClassicBorder:SetShown(classic)
    end
    if frame._xiusBronzeFrame then
        frame._xiusBronzeFrame:SetShown(not classic)
    end
    local lib = SettingsLib()
    if frame._xiusHeaderLine then
        if classic and lib and lib.ApplyDividerTheme then
            lib:ApplyDividerTheme(frame._xiusHeaderLine)
        else
            frame._xiusHeaderLine:SetHeight(1)
            frame._xiusHeaderLine:SetColorTexture(BRONZE_DIVIDER[1], BRONZE_DIVIDER[2], BRONZE_DIVIDER[3], BRONZE_DIVIDER[4])
        end
    end
    if frame._xiusFooterLine then
        if classic and lib and lib.ApplyDividerTheme then
            lib:ApplyDividerTheme(frame._xiusFooterLine)
        else
            frame._xiusFooterLine:SetHeight(1)
            frame._xiusFooterLine:SetColorTexture(BRONZE_DIVIDER[1], BRONZE_DIVIDER[2], BRONZE_DIVIDER[3], BRONZE_DIVIDER[4])
        end
    end
end

function UI.ApplyTheme()
    if BA.InLockdown() then
        pendingCombatRefresh = true
        return
    end
    if barFrame then
        ApplyHudSuiteChrome(barFrame)
    end
    if popoutFrame then
        ApplyHudSuiteChrome(popoutFrame)
    end
    if gridFrame then
        ApplyGridSuiteChrome(gridFrame)
    end
end

local function ApplyStatusStyle(frame, stateKey)
    local st = STATUS_STYLE[stateKey] or STATUS_STYLE.none
    if frame.bg then
        frame.bg:SetColorTexture(st.bg[1], st.bg[2], st.bg[3], st.bg[4])
    end
    if frame.edges then
        for i = 1, 4 do
            frame.edges[i]:SetColorTexture(st.bd[1], st.bd[2], st.bd[3], st.bd[4])
        end
    end
    return st
end

local function CreateSuiteButton(parent, text, width, height, onClick)
    local cui = CoreUI()
    if cui and cui.CreateButton then
        return cui.CreateButton(parent, text, width, height, onClick)
    end
    local btn = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    btn:SetSize(width or 100, height or 24)
    btn:SetText(text or "")
    if type(onClick) == "function" then
        btn:SetScript("OnClick", onClick)
    end
    return btn
end

local function CreateSuiteCloseButton(parent, onClick)
    local cui = CoreUI()
    if cui and cui.CreateCloseButton then
        return cui.CreateCloseButton(parent, onClick)
    end
    local btn = CreateFrame("Button", nil, parent, "UIPanelCloseButton")
    if type(onClick) == "function" then
        btn:SetScript("OnClick", onClick)
    end
    return btn
end

local function IsHorizontal()
    return BA.DB().barOrientation == "HORIZONTAL"
end

local function GetBarScale()
    local s = tonumber(BA.DB().barScale) or 1.0
    return max(0.50, min(2.00, s))
end

local function GetGridScale()
    local s = tonumber(BA.DB().gridScale) or 1.0
    return max(0.50, min(2.00, s))
end

local function ApplyBarScale()
    if BA.InLockdown() then
        pendingCombatRefresh = true
        return
    end
    local s = GetBarScale()
    if barFrame then barFrame:SetScale(s) end
    if popoutFrame then popoutFrame:SetScale(s) end
end

local function ApplyGridScale()
    if BA.InLockdown() then
        pendingCombatRefresh = true
        return
    end
    local s = GetGridScale()
    if gridFrame then gridFrame:SetScale(s) end
end

local function ApplyFramePos(frame, posKey, def)
    if not frame or BA.InLockdown() then
        return
    end
    local db = BA.DB()
    local pos = type(db[posKey]) == "table" and db[posKey] or def
    frame:ClearAllPoints()
    frame:SetPoint(pos[1] or def[1], UIParent, pos[2] or def[2], pos[3] or def[3], pos[4] or def[4])
    if frame.SetUserPlaced then
        frame:SetUserPlaced(false)
    end
end

local function SaveFramePos(frame, posKey)
    if not frame then
        return
    end
    local p, _, rp, x, y = frame:GetPoint(1)
    if p and x and y then
        BA.DB()[posKey] = { p, rp or p, floor(x + 0.5), floor(y + 0.5) }
        if posKey == "barPos" and _G.XiusCore and _G.XiusCore.Mover then
            _G.XiusCore.Mover:SyncSavedPosition("XiusTrackerBuffBar", p, rp, x, y)
        end
    end
    if frame.SetUserPlaced then
        frame:SetUserPlaced(false)
    end
end

function UI.FlushPending()
    if not pendingCombatRefresh or BA.InLockdown() then
        return
    end
    pendingCombatRefresh = false
    if pendingDragStop then
        pendingDragStop = false
        barFrame:StopMovingOrSizing()
        SaveFramePos(barFrame, "barPos")
    end
    if popoutFrame and not popActiveClass then
        popoutFrame:Hide()
    end
    -- Init also handles a deferred login, registers the mover once and refreshes.
    UI.Init()
end

local function CycleKey(list, current, delta)
    local idx = 1
    for i = 1, #list do
        if list[i] == current then
            idx = i
            break
        end
    end
    local nextIdx = ((idx - 1 + (delta or 1)) % #list) + 1
    return list[nextIdx]
end

local function LearnedAuraCycle()
    local list = { "none" }
    local known = BA.KnownAuras and BA.KnownAuras() or {}
    for i = 1, #known do
        list[#list + 1] = known[i]
    end
    return list
end

local function LearnedBlessingCycle()
    local list = { "none" }
    local known = BA.KnownBlessings and BA.KnownBlessings() or {}
    for i = 1, #known do
        list[#list + 1] = known[i]
    end
    return list
end

---------------------------------------------------------------------------
-- Hover Side Pop-Out Player Rows (LOW strata, barLevel + 5, Auto-Flip)
---------------------------------------------------------------------------

local function HidePopout()
    popActiveClass = nil
    popAnchorBtn = nil
    if BA.InLockdown() then
        pendingCombatRefresh = true
    elseif popoutFrame then
        popoutFrame:Hide()
    end
end

local function SchedulePopoutClose()
    popCloseTimer = 0.25
    if popoutFrame then
        popoutFrame:SetScript("OnUpdate", function(self, elapsed)
            if self:IsMouseOver() then
                popCloseTimer = 0.25
                return
            end
            for i = 1, #classBtns do
                local cb = classBtns[i]
                if cb and cb:IsShown() and cb:IsMouseOver() then
                    popCloseTimer = 0.25
                    return
                end
            end
            popCloseTimer = popCloseTimer - (elapsed or 0)
            if popCloseTimer <= 0 then
                self:SetScript("OnUpdate", nil)
                HidePopout()
            end
        end)
    end
end

local function EnsurePopout()
    if popoutFrame then
        return popoutFrame
    end
    popoutFrame = CreateBackdropFrame("XiusTrackerClassPopout", UIParent)
    popoutFrame:SetSize(POP_ROW_W + POP_PAD * 2, POP_H + POP_PAD * 2)
    popoutFrame:SetFrameStrata("LOW")
    popoutFrame:SetToplevel(false)
    local baseLvl = (barFrame and barFrame:GetFrameLevel()) or 10
    popoutFrame:SetFrameLevel(baseLvl + 5)
    popoutFrame:SetClampedToScreen(true)
    popoutFrame:EnableMouse(true)
    ApplyHudSuiteChrome(popoutFrame)
    popoutFrame:SetScale(GetBarScale())
    popoutFrame:Hide()
    return popoutFrame
end

local function AcquirePopBtn(index)
    if popBtns[index] then
        return popBtns[index]
    end
    local btn = CreateFrame("Button", "XiusTrackerPopBtn" .. index, popoutFrame, "SecureActionButtonTemplate")
    btn:SetSize(POP_ROW_W, POP_H)
    btn:RegisterForClicks("AnyDown", "AnyUp")
    btn:SetAttribute("checkselfcast", false)
    btn:SetAttribute("checkfocuscast", false)
    btn:SetAttribute("checkmouseovercast", false)
    btn:EnableMouseWheel(true)

    local bg = btn:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    btn.bg = bg
    btn.edges = MakeEdges(btn, BRONZE_SLOT_BD[1], BRONZE_SLOT_BD[2], BRONZE_SLOT_BD[3], BRONZE_SLOT_BD[4], 1)

    local icon = btn:CreateTexture(nil, "ARTWORK")
    icon:SetSize(22, 22)
    icon:SetPoint("LEFT", btn, "LEFT", 4, 0)
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    btn.icon = icon

    local timerFS = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    SetOutlineFont(timerFS, 12, 1.0, 0.85, 0.35)
    timerFS:SetPoint("LEFT", icon, "RIGHT", 6, 0)
    timerFS:SetWidth(42)
    timerFS:SetJustifyH("LEFT")
    btn.timerFS = timerFS

    local nameFS = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    SetOutlineFont(nameFS, 12, 1, 1, 1)
    nameFS:SetPoint("LEFT", timerFS, "RIGHT", 2, 0)
    nameFS:SetPoint("RIGHT", btn, "RIGHT", -28, 0)
    nameFS:SetJustifyH("LEFT")
    nameFS:SetWordWrap(false)
    btn.nameFS = nameFS

    local shield = btn:CreateTexture(nil, "OVERLAY")
    shield:SetSize(14, 14)
    shield:SetPoint("RIGHT", btn, "RIGHT", -16, 0)
    shield:SetTexture(134952)
    shield:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    shield:Hide()
    btn.shield = shield

    local rangeFS = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    SetOutlineFont(rangeFS, 11, 0.35, 0.90, 0.40)
    rangeFS:SetPoint("RIGHT", btn, "RIGHT", -4, 0)
    rangeFS:SetText("R")
    btn.rangeFS = rangeFS

    btn:SetScript("OnEnter", function(self)
        popCloseTimer = 0.25
        if _G.GameTooltip and self._member then
            local m = self._member
            local tt = _G.GameTooltip
            AnchorBarTooltip(tt, self, true, true)
            tt:SetText(m.name .. " (" .. tostring(m.role or "?") .. ")", 1, 0.82, 0)
            tt:AddLine("Left-Click: Cast Single Blessing", 0.45, 0.95, 0.55)
            tt:AddLine("Scroll / Right-Click: Cycle Override  |  Shift+Right: Toggle Tank", 0.72, 0.72, 0.72)
            tt:Show()
        end
    end)
    btn:SetScript("OnLeave", function(self)
        if _G.GameTooltip and _G.GameTooltip:IsOwned(self) then
            _G.GameTooltip:Hide()
        end
        SchedulePopoutClose()
    end)
    btn:SetScript("OnMouseWheel", function(self, delta)
        if BA.InLockdown() or not self._member or BA.PlayerClass() ~= "PALADIN" then
            return
        end
        local myName = BA.PlayerName()
        local cur = BA.GetPlayerOverride(myName, self._member.name) or "none"
        local nextKey = CycleKey(LearnedBlessingCycle(), cur, delta > 0 and -1 or 1)
        BA.SetPlayerOverride(myName, self._member.name, nextKey, false)
        if popActiveClass and self._anchorBtn then
            UI.ShowClassPopout(self._anchorBtn, popActiveClass)
        end
    end)
    btn:SetScript("PostClick", function(self, mouseBtn, down)
        if down or mouseBtn ~= "RightButton" or BA.InLockdown() then
            return
        end
        local m = self._member
        if not m then return end
        local myName = BA.PlayerName()
        if _G.IsShiftKeyDown and _G.IsShiftKeyDown() then
            BA.ToggleManualTank(m.name, false)
        else
            local cur = BA.GetPlayerOverride(myName, m.name) or "none"
            BA.SetPlayerOverride(myName, m.name, CycleKey(BA.BLESSING_ORDER, cur, 1), false)
        end
        if popActiveClass and self._anchorBtn then
            UI.ShowClassPopout(self._anchorBtn, popActiveClass)
        end
    end)

    popBtns[index] = btn
    return btn
end

local function RefreshPopoutRows(anchorBtn, classToken, locked)
    local members = State.byClass[classToken]
    if not members or #members == 0 then
        if not locked then
            HidePopout()
        end
        return false
    end
    local pf = EnsurePopout()
    local meta = BA.CLASS_META[classToken]
    local hex = (meta and meta.hex) or "FFFFFF"

    for i = 1, #members do
        local m = members[i]
        local btn = locked and popBtns[i] or AcquirePopBtn(i)
        if btn then
            btn._member = m
            btn._anchorBtn = anchorBtn
            if not locked then
                btn:ClearAllPoints()
                btn:SetPoint("TOPLEFT", pf, "TOPLEFT", POP_PAD, -(POP_PAD + (i - 1) * (POP_H + ROW_GAP)))
            end

            local st = ApplyStatusStyle(btn, m.effState or "none")
            btn.icon:SetTexture(m.effIcon or 135995)
            btn.icon:SetAlpha(m.effIcon and 1 or 0.35)
            if m.effRem then
                btn.timerFS:SetText(FormatClock(m.effRem))
                btn.timerFS:SetTextColor(st.tx[1], st.tx[2], st.tx[3])
            elseif m.effState == "unknown" then
                btn.timerFS:SetText("?")
                btn.timerFS:SetTextColor(st.tx[1], st.tx[2], st.tx[3])
            elseif m.effState == "missing" then
                btn.timerFS:SetText("--:--")
                btn.timerFS:SetTextColor(1, 0.42, 0.42)
            else
                btn.timerFS:SetText("")
            end
            btn.nameFS:SetText("|cff" .. hex .. m.name .. "|r")
            btn.shield:SetShown(m.isTank == true)

            local inRange = (m.inRange ~= false)
            btn.rangeFS:SetText(inRange and "R" or "")

            if not locked then
                if m.singleSpellName then
                    btn:SetAttribute("type", "spell")
                    btn:SetAttribute("type1", "spell")
                    btn:SetAttribute("type2", "")
                    btn:SetAttribute("spell", m.singleSpellName)
                    btn:SetAttribute("unit", m.unit)
                else
                    btn:SetAttribute("type", "")
                    btn:SetAttribute("type1", "")
                    btn:SetAttribute("type2", "")
                    btn:SetAttribute("spell", nil)
                    btn:SetAttribute("unit", nil)
                end
                btn:Show()
            end
        end
    end
    if not locked then
        for i = #members + 1, #popBtns do
            popBtns[i]:Hide()
        end
        local totalH = POP_PAD * 2 + #members * POP_H + max(0, #members - 1) * ROW_GAP
        pf:SetSize(POP_ROW_W + POP_PAD * 2, totalH)
    end
    return true
end

function UI.ShowClassPopout(anchorBtn, classToken)
    if BA.InLockdown() then
        return
    end
    local members = State.byClass[classToken]
    if not members or #members == 0 then
        HidePopout()
        return
    end
    local pf = EnsurePopout()
    popActiveClass = classToken
    popAnchorBtn = anchorBtn
    if not RefreshPopoutRows(anchorBtn, classToken, false) then
        return
    end

    pf:SetScale(GetBarScale())
    local baseLvl = (barFrame and barFrame:GetFrameLevel()) or 10
    pf:SetFrameStrata("LOW")
    pf:SetFrameLevel(baseLvl + 5)
    pf:ClearAllPoints()

    if IsHorizontal() and barFrame and anchorBtn and anchorBtn:GetParent() == barFrame then
        local _, cy = barFrame:GetCenter()
        cy = cy or 0
        local screenH = UIParent and UIParent:GetHeight() or 1080
        if cy >= (screenH * 0.5) then
            pf:SetPoint("TOP", anchorBtn, "BOTTOM", 0, -6)
        else
            pf:SetPoint("BOTTOM", anchorBtn, "TOP", 0, 6)
        end
    else
        local cx = (anchorBtn and anchorBtn:GetCenter()) or (barFrame and barFrame:GetCenter()) or 0
        local screenW = UIParent and UIParent:GetWidth() or 1920
        if cx >= (screenW * 0.5) then
            pf:SetPoint("TOPRIGHT", anchorBtn, "TOPLEFT", -6, POP_PAD)
        else
            pf:SetPoint("TOPLEFT", anchorBtn, "TOPRIGHT", 6, POP_PAD)
        end
    end
    pf:Show()
    SchedulePopoutClose()
end

---------------------------------------------------------------------------
-- Compact Vertical Buff Bar (LOW strata, SetToplevel(false), XiusCore Chrome)
---------------------------------------------------------------------------

local function ShowSmartTooltip(btn)
    if not _G.GameTooltip or not btn then return end
    local tt = _G.GameTooltip
    AnchorBarTooltip(tt, btn)
    tt:SetText("Smart Buff / Self", 1, 0.82, 0)
    local act = State.nextAction
    if act then
        tt:AddLine("Next: " .. tostring(act.label or act.spellName), 0.45, 0.95, 0.55)
        tt:AddLine("Reason: " .. tostring(act.reason or ""), 0.85, 0.85, 0.85)
    elseif State.hasOutOfRangeNeed then
        tt:AddLine("Out of Range — unbuffed group members are too far away.", 0.72, 0.72, 0.76)
    else
        tt:AddLine("All assigned buffs active.", 0.45, 0.95, 0.55)
    end
    if State.selfRFRem then
        tt:AddLine("Righteous Fury: " .. FormatClock(State.selfRFRem), 1.0, 0.84, 0.30)
    end
    if State.selfBlessRem then
        tt:AddLine("Self Blessing: " .. FormatClock(State.selfBlessRem), 0.45, 0.95, 0.55)
    end
    tt:AddLine("Click or press your Smart Buff keybind.", 0.72, 0.72, 0.72)
    tt:Show()
end

local function EnsureBuffBar()
    if barFrame then
        return barFrame
    end
    barFrame = CreateBackdropFrame("XiusTrackerBuffBar", UIParent)
    barFrame:SetSize(BAR_W, BAR_PAD * 2 + ROW_H * 2 + ROW_GAP)
    barFrame:SetFrameStrata("LOW")
    barFrame:SetToplevel(false)
    barFrame:SetFrameLevel(10)
    barFrame:SetClampedToScreen(true)
    barFrame:SetMovable(true)
    barFrame:EnableMouse(false)

    ApplyHudSuiteChrome(barFrame)

    -- 1. Top Aura Slot
    auraBtn = CreateFrame("Button", "XiusTrackerAuraBtn", barFrame, "SecureActionButtonTemplate")
    auraBtn:SetSize(BAR_ROW_W, ROW_H)
    auraBtn:SetPoint("TOPLEFT", barFrame, "TOPLEFT", BAR_PAD, -BAR_PAD)
    auraBtn:RegisterForClicks("AnyDown", "AnyUp")
    auraBtn:SetAttribute("checkselfcast", false)
    auraBtn:SetAttribute("checkfocuscast", false)
    auraBtn:SetAttribute("checkmouseovercast", false)
    auraBtn:EnableMouseWheel(true)

    local abg = auraBtn:CreateTexture(nil, "BACKGROUND")
    abg:SetAllPoints()
    auraBtn.bg = abg
    auraBtn.edges = MakeEdges(auraBtn, BRONZE_SLOT_BD[1], BRONZE_SLOT_BD[2], BRONZE_SLOT_BD[3], BRONZE_SLOT_BD[4], 1)

    local aIcon = auraBtn:CreateTexture(nil, "ARTWORK")
    aIcon:SetSize(26, 26)
    aIcon:SetPoint("LEFT", auraBtn, "LEFT", 4, 0)
    aIcon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    auraBtn.icon = aIcon

    local aText = auraBtn:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    SetOutlineFont(aText, 12, 1.0, 0.84, 0.25)
    aText:SetPoint("LEFT", aIcon, "RIGHT", 6, 0)
    aText:SetPoint("RIGHT", auraBtn, "RIGHT", -6, 0)
    aText:SetJustifyH("RIGHT")
    aText:SetWordWrap(false)
    auraBtn.label = aText

    auraBtn:SetScript("OnMouseWheel", function(self, delta)
        if BA.InLockdown() or BA.PlayerClass() ~= "PALADIN" then return end
        local myName = BA.PlayerName()
        local cur = BA.GetAuraAssignment(myName)
        BA.SetAuraAssignment(myName, CycleKey(LearnedAuraCycle(), cur, delta > 0 and -1 or 1), false)
        if _G.GameTooltip and _G.GameTooltip:IsOwned(self) then
            local sa = State.selfAura
            _G.GameTooltip:SetText(sa and sa.label or "Aura Slot", 1, 0.82, 0)
            _G.GameTooltip:AddLine("Left-Click: Cast Assigned Aura  |  Scroll Wheel: Cycle Aura", 0.72, 0.72, 0.72)
            _G.GameTooltip:Show()
        end
    end)
    auraBtn:SetScript("OnEnter", function(self)
        if not _G.GameTooltip then return end
        local tt = _G.GameTooltip
        AnchorBarTooltip(tt, self)
        local sa = State.selfAura
        tt:SetText(sa and sa.label or "Aura Slot", 1, 0.82, 0)
        tt:AddLine("Left-Click: Cast Assigned Aura  |  Scroll Wheel: Cycle Aura", 0.72, 0.72, 0.72)
        tt:Show()
    end)
    auraBtn:SetScript("OnLeave", function(self)
        if _G.GameTooltip and _G.GameTooltip:IsOwned(self) then _G.GameTooltip:Hide() end
    end)

    -- 2. Self / Righteous Fury / Smart-Buff Slot (keeps Bindings.xml keybind!)
    smartBtn = CreateFrame("Button", "XiusTrackerSmartBuffBtn", barFrame, "SecureActionButtonTemplate")
    smartBtn:SetSize(BAR_ROW_W, ROW_H)
    smartBtn:SetPoint("TOPLEFT", auraBtn, "BOTTOMLEFT", 0, -ROW_GAP)
    smartBtn:RegisterForClicks("AnyDown", "AnyUp")
    smartBtn:SetAttribute("checkselfcast", false)
    smartBtn:SetAttribute("checkfocuscast", false)
    smartBtn:SetAttribute("checkmouseovercast", false)

    local sbg = smartBtn:CreateTexture(nil, "BACKGROUND")
    sbg:SetAllPoints()
    smartBtn.bg = sbg
    smartBtn.edges = MakeEdges(smartBtn, BRONZE_SLOT_BD[1], BRONZE_SLOT_BD[2], BRONZE_SLOT_BD[3], BRONZE_SLOT_BD[4], 1)

    local sIcon = smartBtn:CreateTexture(nil, "ARTWORK")
    sIcon:SetSize(26, 26)
    sIcon:SetPoint("LEFT", smartBtn, "LEFT", 4, 0)
    sIcon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    sIcon:SetTexture(135962)
    smartBtn.icon = sIcon

    local topTimer = smartBtn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    SetOutlineFont(topTimer, 11, 1.0, 0.85, 0.30)
    topTimer:SetPoint("TOPRIGHT", smartBtn, "TOPRIGHT", -6, -4)
    topTimer:SetJustifyH("RIGHT")
    smartBtn.topTimer = topTimer

    local botTimer = smartBtn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    SetOutlineFont(botTimer, 11, 1.0, 0.85, 0.30)
    botTimer:SetPoint("BOTTOMRIGHT", smartBtn, "BOTTOMRIGHT", -6, 4)
    botTimer:SetJustifyH("RIGHT")
    smartBtn.botTimer = botTimer

    smartBtn:SetScript("OnEnter", function(self)
        ShowSmartTooltip(self)
    end)
    smartBtn:SetScript("OnLeave", function(self)
        if _G.GameTooltip and _G.GameTooltip:IsOwned(self) then _G.GameTooltip:Hide() end
    end)

    -- 3. Handle / Grid Orb (Vertical: corner orb; Horizontal: integrated left grip strip)
    handleBtn = CreateFrame("Button", "XiusTrackerBuffHandle", barFrame)
    handleBtn:SetSize(16, 16)
    handleBtn:SetPoint("CENTER", smartBtn, "BOTTOMLEFT", -2, -1)
    handleBtn:SetFrameLevel(smartBtn:GetFrameLevel() + 3)
    handleBtn:RegisterForDrag("LeftButton")
    handleBtn:RegisterForClicks("LeftButtonUp", "RightButtonUp")

    local gbg = handleBtn:CreateTexture(nil, "BACKGROUND")
    gbg:SetAllPoints()
    gbg:SetColorTexture(0.08, 0.07, 0.06, 0.92)
    gbg:Hide()
    handleBtn.gripBg = gbg
    handleBtn.gripEdges = MakeEdges(handleBtn, BRONZE_SLOT_BD[1], BRONZE_SLOT_BD[2], BRONZE_SLOT_BD[3], BRONZE_SLOT_BD[4], 1)
    for i = 1, 4 do handleBtn.gripEdges[i]:Hide() end

    local orb = handleBtn:CreateTexture(nil, "OVERLAY")
    orb:SetAllPoints()
    orb:SetTexture("Interface\\COMMON\\Indicator-Green")
    handleBtn.orb = orb

    handleBtn:SetScript("OnDragStart", function()
        if BA.DB().lockBar or BA.InLockdown() then return end
        barFrame:StartMoving()
    end)
    handleBtn:SetScript("OnDragStop", function()
        if BA.InLockdown() then
            pendingDragStop = true
            pendingCombatRefresh = true
            return
        end
        barFrame:StopMovingOrSizing()
        SaveFramePos(barFrame, "barPos")
    end)
    handleBtn:SetScript("OnClick", function(_, mouseBtn)
        if mouseBtn == "RightButton" then
            local db = BA.DB()
            db.lockBar = not db.lockBar
            BA.Print("Buff Bar " .. (db.lockBar and "locked." or "unlocked."))
            UI.Refresh()
        else
            UI.ToggleGrid()
        end
    end)
    handleBtn:SetScript("OnEnter", function(self)
        if not _G.GameTooltip then return end
        local tt = _G.GameTooltip
        AnchorBarTooltip(tt, self)
        tt:SetText("Xius Buff Assignments", 1, 0.82, 0)
        tt:AddLine("Left-Click: Open Assignment Grid", 0.9, 0.9, 0.9)
        tt:AddLine("Drag: Move Bar  |  Right-Click: Lock / Unlock", 0.72, 0.72, 0.72)
        tt:Show()
    end)
    handleBtn:SetScript("OnLeave", function(self)
        if _G.GameTooltip and _G.GameTooltip:IsOwned(self) then _G.GameTooltip:Hide() end
    end)

    barFrame:SetScale(GetBarScale())
    ApplyFramePos(barFrame, "barPos", BA.DEFAULTS.barPos)

    -- Lightweight throttled range check active ONLY while the buff bar is shown
    local rangeAcc = 0
    barFrame:SetScript("OnShow", function(self)
        rangeAcc = 0
        self:SetScript("OnUpdate", function(_, elapsed)
            rangeAcc = rangeAcc + (elapsed or 0)
            if rangeAcc >= RANGE_POLL_INTERVAL then
                rangeAcc = 0
                if BA.CheckRangeChanges then
                    BA.CheckRangeChanges()
                end
            end
        end)
    end)
    barFrame:SetScript("OnHide", function(self)
        self:SetScript("OnUpdate", nil)
    end)
    return barFrame
end

local function AcquireClassBtn(index, locked, key)
    if locked then
        -- Only refresh indicators for an existing row with the same assignment.
        local btn = classBtns[index]
        if btn and (btn._classToken or (btn._summary and btn._summary.assigned)) == key then
            return btn
        end
        return nil
    end
    if classBtns[index] then
        return classBtns[index]
    end
    local btn = CreateFrame("Button", "XiusTrackerClassBtn" .. index, barFrame, "SecureActionButtonTemplate")
    btn:SetSize(BAR_ROW_W, ROW_H)
    btn:RegisterForClicks("AnyDown", "AnyUp")
    btn:SetAttribute("checkselfcast", false)
    btn:SetAttribute("checkfocuscast", false)
    btn:SetAttribute("checkmouseovercast", false)
    btn:EnableMouseWheel(true)

    local bg = btn:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    btn.bg = bg
    btn.edges = MakeEdges(btn, BRONZE_SLOT_BD[1], BRONZE_SLOT_BD[2], BRONZE_SLOT_BD[3], BRONZE_SLOT_BD[4], 1)

    local cIcon = btn:CreateTexture(nil, "ARTWORK")
    cIcon:SetSize(26, 26)
    cIcon:SetPoint("LEFT", btn, "LEFT", 4, 0)
    cIcon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    btn.classIcon = cIcon

    local badgeBg = btn:CreateTexture(nil, "OVERLAY", nil, 1)
    badgeBg:SetSize(17, 17)
    badgeBg:SetPoint("TOPLEFT", btn, "TOPLEFT", 2, -2)
    badgeBg:SetColorTexture(0.04, 0.03, 0.03, 0.95)
    badgeBg:Hide()
    btn.badgeBg = badgeBg

    local bIcon = btn:CreateTexture(nil, "ARTWORK")
    bIcon:SetSize(26, 26)
    bIcon:SetPoint("LEFT", cIcon, "RIGHT", 5, 0)
    bIcon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    btn.buffIcon = bIcon

    local timerFS = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    SetOutlineFont(timerFS, 13, 1.0, 0.85, 0.30)
    timerFS:SetPoint("RIGHT", btn, "RIGHT", -6, 0)
    timerFS:SetJustifyH("RIGHT")
    btn.timerFS = timerFS

    btn:SetScript("OnEnter", function(self)
        if self._classToken then
            UI.ShowClassPopout(self, self._classToken)
        end
        if self._summary then
            ShowCellTooltip(self)
        end
    end)
    btn:SetScript("OnMouseWheel", function(self, delta)
        if BA.InLockdown() or not self._classToken or BA.PlayerClass() ~= "PALADIN" then
            return
        end
        local myName = BA.PlayerName()
        local cur = BA.GetClassAssignment(myName, self._classToken)
        local nextKey = CycleKey(LearnedBlessingCycle(), cur, delta > 0 and -1 or 1)
        BA.SetClassAssignment(myName, self._classToken, nextKey, false)
        if _G.GameTooltip and _G.GameTooltip:IsOwned(self) and self._summary then
            ShowCellTooltip(self)
        end
        if popActiveClass == self._classToken then
            UI.ShowClassPopout(self, self._classToken)
        end
    end)
    btn:SetScript("OnLeave", function(self)
        if _G.GameTooltip and _G.GameTooltip:IsOwned(self) then
            _G.GameTooltip:Hide()
        end
        SchedulePopoutClose()
    end)

    classBtns[index] = btn
    return btn
end

---------------------------------------------------------------------------
-- Assignment Grid (XiusCore Blizzard Modern/Classic Chrome + LOW strata + Footer)
---------------------------------------------------------------------------

local function EnsureGrid()
    if gridFrame then
        return gridFrame
    end
    local pad = 16
    local gridW = pad + GRID_NAME_W + GRID_STRIDE + (#BA.CLASS_ORDER * GRID_STRIDE) + pad

    -- Use BasicFrameTemplateWithInset when available (same native bronze/gold beveled chrome as Xius Core)
    local native = false
    local okNative, f = pcall(CreateFrame, "Frame", "XiusTrackerAssignGrid", UIParent, "BasicFrameTemplateWithInset")
    if okNative and f then
        gridFrame = f
        native = true
    else
        gridFrame = CreateBackdropFrame("XiusTrackerAssignGrid", UIParent)
    end

    gridFrame:SetSize(gridW, 250)
    gridFrame:SetFrameStrata("LOW")
    gridFrame:SetToplevel(false)
    gridFrame:SetFrameLevel(20)
    gridFrame:SetClampedToScreen(true)
    gridFrame:SetMovable(true)
    gridFrame:EnableMouse(true)
    gridFrame:RegisterForDrag("LeftButton")

    if native then
        if gridFrame.Bg and gridFrame.Bg.SetAlpha then gridFrame.Bg:SetAlpha(0) end
        if gridFrame.Inset and gridFrame.Inset.Hide then gridFrame.Inset:Hide() end
        if gridFrame.TitleText then gridFrame.TitleText:SetText("") end
        if gridFrame.TitleContainer and gridFrame.TitleContainer.TitleText then
            gridFrame.TitleContainer.TitleText:SetText("")
        end
        if gridFrame.CloseButton then
            gridFrame.CloseButton:SetScript("OnClick", function()
                gridFrame:Hide()
                HidePopout()
            end)
        end
    else
        local closeBtn = CreateSuiteCloseButton(gridFrame, function()
            gridFrame:Hide()
            HidePopout()
        end)
        closeBtn:SetPoint("TOPRIGHT", gridFrame, "TOPRIGHT", -4, -4)
    end

    -- Warm charcoal/espresso gradient fill identical to XiusCore main window
    local windowBg = gridFrame:CreateTexture(nil, "BACKGROUND", nil, -8)
    windowBg:SetPoint("TOPLEFT", gridFrame, "TOPLEFT", 4, -4)
    windowBg:SetPoint("BOTTOMRIGHT", gridFrame, "BOTTOMRIGHT", -4, 4)
    gridFrame._xiusWindowBg = windowBg

    -- Fallback bronze beveled border if BasicFrameTemplateWithInset was unavailable
    if not native and BackdropTemplateMixin then
        local bf = CreateFrame("Frame", nil, gridFrame, "BackdropTemplate")
        bf:SetAllPoints(gridFrame)
        bf:SetFrameLevel(gridFrame:GetFrameLevel() + 1)
        pcall(bf.SetBackdrop, bf, {
            bgFile = nil,
            edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
            tile = true,
            tileSize = 16,
            edgeSize = 16,
            insets = { left = 4, right = 4, top = 4, bottom = 4 },
        })
        local sb = bf["SetBackdropBorderColor"]
        if sb then pcall(sb, bf, BRONZE_BORDER[1], BRONZE_BORDER[2], BRONZE_BORDER[3], BRONZE_BORDER[4]) end
        gridFrame._xiusBronzeFrame = bf
    end

    -- Classic gold border overlay when UI Style == Blizzard Classic
    if BackdropTemplateMixin then
        local cb = CreateFrame("Frame", nil, gridFrame, "BackdropTemplate")
        cb:SetAllPoints(gridFrame)
        cb:SetFrameLevel(gridFrame:GetFrameLevel() + 1)
        pcall(cb.SetBackdrop, cb, {
            bgFile = nil,
            edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Gold-Border",
            tile = true,
            tileSize = 32,
            edgeSize = 24,
            insets = { left = 6, right = 6, top = 6, bottom = 6 },
        })
        cb:Hide()
        gridFrame._xiusClassicBorder = cb
    end

    -- Row 1: Raised Header Strip + Centered Gold Title (matching Xius Core)
    local cui = CoreUI()
    local title = gridFrame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    if cui and cui.StyleHudText then
        cui.StyleHudText(title, GameFontNormal, 13, 1.0, 0.82, 0.0)
    else
        title:SetTextColor(1, 0.82, 0)
    end
    title:SetPoint("TOP", gridFrame, "TOP", 0, -6)
    title:SetText("Xius Tracker — Buff Assignments")

    local headerLine = gridFrame:CreateTexture(nil, "ARTWORK", nil, 1)
    headerLine:SetPoint("TOPLEFT", gridFrame, "TOPLEFT", 6, -26)
    headerLine:SetPoint("TOPRIGHT", gridFrame, "TOPRIGHT", -6, -26)
    headerLine:SetHeight(1)
    headerLine:SetColorTexture(BRONZE_DIVIDER[1], BRONZE_DIVIDER[2], BRONZE_DIVIDER[3], BRONZE_DIVIDER[4])
    gridFrame._xiusHeaderLine = headerLine

    -- Row 2: Dedicated Styled Button Toolbar (zero overlap!)
    local freeBtn = CreateSuiteButton(gridFrame, "Free: ON", 112, 24, function()
        local db = BA.DB()
        db.freeAssignment = not (db.freeAssignment ~= false)
        UI.RefreshGrid()
    end)
    freeBtn:SetPoint("TOPLEFT", gridFrame, "TOPLEFT", pad, -34)
    gridFrame.freeBtn = freeBtn

    local syncBtn = CreateSuiteButton(gridFrame, "Sync", 82, 24, function()
        BA.RequestSync()
        BA.Print("Requested assignment sync (PLPWR / PPF).")
    end)
    syncBtn:SetPoint("LEFT", freeBtn, "RIGHT", 8, 0)

    local autoBtn = CreateSuiteButton(gridFrame, "Auto-Assign", 112, 24, function()
        BA.AutoAssign()
        UI.RefreshGrid()
    end)
    autoBtn:SetPoint("LEFT", syncBtn, "RIGHT", 8, 0)

    local toolbarDiv = gridFrame:CreateTexture(nil, "ARTWORK", nil, 1)
    toolbarDiv:SetPoint("TOPLEFT", gridFrame, "TOPLEFT", 10, -64)
    toolbarDiv:SetPoint("TOPRIGHT", gridFrame, "TOPRIGHT", -10, -64)
    toolbarDiv:SetHeight(1)
    toolbarDiv:SetColorTexture(BRONZE_DIVIDER[1], BRONZE_DIVIDER[2], BRONZE_DIVIDER[3], 0.65)

    -- Row 3: Column Headers (Caster + Aura Icon + 9 Class Icons)
    local hCaster = gridFrame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    if cui and cui.StyleHudText then
        cui.StyleHudText(hCaster, GameFontNormal, 13, 1.0, 0.82, 0.0)
    else
        hCaster:SetTextColor(1, 0.82, 0)
    end
    hCaster:SetPoint("TOPLEFT", gridFrame, "TOPLEFT", pad, -82)
    hCaster:SetText("Caster")

    local function MakeIconHeader(xOff, iconID, tipTitle, tipSub)
        local h = CreateFrame("Frame", nil, gridFrame)
        h:SetSize(32, 32)
        h:SetPoint("TOPLEFT", gridFrame, "TOPLEFT", xOff + 2, -74)
        h:EnableMouse(true)
        local t = h:CreateTexture(nil, "ARTWORK")
        t:SetAllPoints()
        t:SetTexture(iconID)
        t:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        h:SetScript("OnEnter", function(self)
            if not _G.GameTooltip then return end
            _G.GameTooltip:SetOwner(self, "ANCHOR_TOP")
            _G.GameTooltip:SetText(tipTitle, 1, 0.82, 0)
            if tipSub then _G.GameTooltip:AddLine(tipSub, 0.82, 0.82, 0.82) end
            _G.GameTooltip:Show()
        end)
        h:SetScript("OnLeave", function(self)
            if _G.GameTooltip and _G.GameTooltip:IsOwned(self) then _G.GameTooltip:Hide() end
        end)
    end

    MakeIconHeader(pad + GRID_NAME_W, 135893, "Paladin Aura", "Left-Click or Scroll to cycle Aura")

    for cIdx, cls in ipairs(BA.CLASS_ORDER) do
        local meta = BA.CLASS_META[cls]
        local iconID = (meta and meta.icon) or 134400
        local cname = (meta and meta.name) or cls
        MakeIconHeader(pad + GRID_NAME_W + GRID_STRIDE + (cIdx - 1) * GRID_STRIDE, iconID, cname, "Left-Click/Scroll: Cycle  |  Right-Click: Clear  |  Shift+Right: Player Overrides")
    end

    -- Footer Strip along the bottom edge (centered hint text, zero overlap)
    local footerLine = gridFrame:CreateTexture(nil, "ARTWORK", nil, 1)
    footerLine:SetPoint("BOTTOMLEFT", gridFrame, "BOTTOMLEFT", 10, GRID_FOOTER_H + 4)
    footerLine:SetPoint("BOTTOMRIGHT", gridFrame, "BOTTOMRIGHT", -10, GRID_FOOTER_H + 4)
    footerLine:SetHeight(1)
    footerLine:SetColorTexture(BRONZE_DIVIDER[1], BRONZE_DIVIDER[2], BRONZE_DIVIDER[3], BRONZE_DIVIDER[4])
    gridFrame._xiusFooterLine = footerLine

    local footerFS = gridFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    footerFS:SetPoint("BOTTOM", gridFrame, "BOTTOM", 0, 12)
    footerFS:SetTextColor(0.76, 0.72, 0.64, 0.95)
    footerFS:SetText("Left-Click / Scroll: Cycle   |   Right-Click: Clear   |   Shift+Right-Click: Player Overrides")
    gridFrame._xiusFooterFS = footerFS

    gridFrame:SetScript("OnDragStart", function(self)
        if BA.InLockdown() then return end
        self:StartMoving()
    end)
    gridFrame:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        SaveFramePos(self, "gridPos")
    end)

    ApplyGridSuiteChrome(gridFrame)
    gridFrame:SetScale(GetGridScale())
    ApplyFramePos(gridFrame, "gridPos", BA.DEFAULTS.gridPos)
    gridFrame:Hide()
    return gridFrame
end

local function CreateIconCell(parent, size)
    local cell = CreateFrame("Button", nil, parent)
    cell:SetSize(size, size)
    cell:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    cell:EnableMouseWheel(true)

    local bg = cell:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0.07, 0.06, 0.06, 0.92)
    cell.bg = bg
    cell.edges = MakeEdges(cell, BRONZE_SLOT_BD[1], BRONZE_SLOT_BD[2], BRONZE_SLOT_BD[3], BRONZE_SLOT_BD[4], 1)

    local icon = cell:CreateTexture(nil, "ARTWORK")
    icon:SetPoint("TOPLEFT", cell, "TOPLEFT", 2, -2)
    icon:SetPoint("BOTTOMRIGHT", cell, "BOTTOMRIGHT", -2, 2)
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    cell.icon = icon

    local dash = cell:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    dash:SetPoint("CENTER", cell, "CENTER", 0, 0)
    dash:SetText("—")
    dash:SetTextColor(0.55, 0.48, 0.36, 0.85)
    cell.dash = dash

    cell:SetScript("OnEnter", function(self)
        for i = 1, 4 do self.edges[i]:SetColorTexture(1.0, 0.82, 0.0, 0.98) end
        if self._tipTitle and _G.GameTooltip then
            _G.GameTooltip:SetOwner(self, "ANCHOR_TOP")
            _G.GameTooltip:SetText(self._tipTitle, 1, 0.82, 0)
            if self._tipSub then _G.GameTooltip:AddLine(self._tipSub, 0.82, 0.82, 0.82) end
            _G.GameTooltip:Show()
        end
    end)
    cell:SetScript("OnLeave", function(self)
        for i = 1, 4 do self.edges[i]:SetColorTexture(BRONZE_SLOT_BD[1], BRONZE_SLOT_BD[2], BRONZE_SLOT_BD[3], BRONZE_SLOT_BD[4]) end
        if _G.GameTooltip and _G.GameTooltip:IsOwned(self) then _G.GameTooltip:Hide() end
    end)
    return cell
end

function UI.RefreshGrid()
    if not gridFrame or not gridFrame:IsShown() then
        return
    end
    local db = BA.DB()
    if gridFrame.freeBtn and gridFrame.freeBtn.SetText then
        local on = db.freeAssignment ~= false
        gridFrame.freeBtn:SetText(on and "Free: ON" or "Free: OFF")
    end

    local casterList = {}
    for _, entry in pairs(State.casters) do
        if entry.class == "PALADIN" then
            casterList[#casterList + 1] = entry
        end
    end
    sort(casterList, function(a, b)
        return a.name < b.name
    end)

    if not gridFrame._emptyFS then
        local efs = gridFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        efs:SetPoint("TOP", gridFrame, "TOP", 0, -132)
        efs:SetTextColor(0.70, 0.66, 0.58, 0.90)
        efs:SetText("No Paladins in group.")
        gridFrame._emptyFS = efs
    end
    gridFrame._emptyFS:SetShown(#casterList == 0)

    local pad = 16
    local y = -114
    local cui = CoreUI()

    for i = 1, #casterList do
        local c = casterList[i]
        local row = gridRows[i]
        if not row then
            row = CreateFrame("Frame", nil, gridFrame)
            row:SetSize(gridFrame:GetWidth() - pad * 2, GRID_ROW_H)
            local nameFS = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
            if cui and cui.StyleHudText then
                cui.StyleHudText(nameFS, GameFontHighlight, 13, 1, 1, 1)
            end
            nameFS:SetPoint("LEFT", row, "LEFT", 0, 0)
            nameFS:SetWidth(GRID_NAME_W - 8)
            nameFS:SetJustifyH("LEFT")
            nameFS:SetWordWrap(false)
            row.nameFS = nameFS

            row.auraCell = CreateIconCell(row, GRID_CELL)
            row.auraCell:SetPoint("LEFT", row, "LEFT", GRID_NAME_W, 0)

            row.cells = {}
            for cIdx = 1, #BA.CLASS_ORDER do
                local cell = CreateIconCell(row, GRID_CELL)
                cell:SetPoint("LEFT", row, "LEFT", GRID_NAME_W + GRID_STRIDE + (cIdx - 1) * GRID_STRIDE, 0)
                row.cells[cIdx] = cell
            end
            gridRows[i] = row
        end
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", gridFrame, "TOPLEFT", pad, y)
        local cMeta = BA.CLASS_META[c.class]
        row.nameFS:SetText("|cff" .. ((cMeta and cMeta.hex) or "FFFFFF") .. c.name .. "|r")

        if c.class == "PALADIN" then
            local aKey = BA.GetAuraAssignment(c.name)
            local aDef = BA.PALADIN_AURAS[aKey]
            row.auraCell.icon:SetTexture(aDef and aDef.icon or nil)
            row.auraCell.icon:SetShown(aDef ~= nil)
            row.auraCell.dash:SetShown(aDef == nil)
            row.auraCell._tipTitle = aDef and aDef.label or "No Aura Assigned"
            row.auraCell._tipSub = "Left-Click / Scroll: Cycle  |  Right-Click: Clear"
            row.auraCell:SetScript("OnClick", function(_, mouseBtn)
                local nxt = (mouseBtn == "RightButton") and "none" or CycleKey(AURA_ORDER, BA.GetAuraAssignment(c.name), 1)
                BA.SetAuraAssignment(c.name, nxt, false)
                UI.RefreshGrid()
            end)
            row.auraCell:SetScript("OnMouseWheel", function(_, delta)
                BA.SetAuraAssignment(c.name, CycleKey(AURA_ORDER, BA.GetAuraAssignment(c.name), delta > 0 and -1 or 1), false)
                UI.RefreshGrid()
            end)
            row.auraCell:Show()
        else
            row.auraCell:Hide()
        end

        for cIdx, cls in ipairs(BA.CLASS_ORDER) do
            local cell = row.cells[cIdx]
            local meta = BA.CLASS_META[cls]
            local cname = (meta and meta.name) or cls
            if c.class == "PALADIN" then
                local bKey = BA.GetClassAssignment(c.name, cls)
                local bDef = BA.BLESSINGS[bKey]
                cell.icon:SetTexture(bDef and bDef.icon or nil)
                cell.icon:SetShown(bDef ~= nil)
                cell.dash:SetShown(bDef == nil)
                cell._tipTitle = format("%s -> %s: %s", c.name, cname, bDef and bDef.label or "Unassigned")
                cell._tipSub = "Left-Click/Scroll: Cycle  |  Right-Click: Clear  |  Shift+Right: Overrides"
                cell:SetScript("OnClick", function(self, mouseBtn)
                    if mouseBtn == "RightButton" then
                        if _G.IsShiftKeyDown and _G.IsShiftKeyDown() then
                            UI.ShowClassPopout(self, cls)
                        else
                            BA.SetClassAssignment(c.name, cls, "none", false)
                            UI.RefreshGrid()
                        end
                    else
                        BA.SetClassAssignment(c.name, cls, CycleKey(BA.BLESSING_ORDER, BA.GetClassAssignment(c.name, cls), 1), false)
                        UI.RefreshGrid()
                    end
                end)
                cell:SetScript("OnMouseWheel", function(_, delta)
                    BA.SetClassAssignment(c.name, cls, CycleKey(BA.BLESSING_ORDER, BA.GetClassAssignment(c.name, cls), delta > 0 and -1 or 1), false)
                    UI.RefreshGrid()
                end)
                cell:Show()
            else
                local cBuffs = BA.CLASS_BUFFS[c.class]
                local firstDef
                if cBuffs then
                    for _, d in pairs(cBuffs) do firstDef = d; break end
                end
                cell.icon:SetTexture(firstDef and firstDef.icon or 135932)
                cell.icon:SetAlpha(0.85)
                cell.icon:Show()
                cell.dash:Hide()
                cell._tipTitle = format("%s (%s)", c.name, cname)
                cell._tipSub = "Click for player overrides / Tank flags"
                cell:SetScript("OnClick", function(self)
                    UI.ShowClassPopout(self, cls)
                end)
                cell:SetScript("OnMouseWheel", nil)
                cell:Show()
            end
        end
        row:Show()
        y = y - GRID_ROW_H
    end
    for i = #casterList + 1, #gridRows do
        gridRows[i]:Hide()
    end
    gridFrame:SetHeight(max(206, 126 + #casterList * GRID_ROW_H + GRID_FOOTER_H))
end

function UI.ToggleGrid()
    if BA.InLockdown() then
        BA.Print("Assignment Grid opens after combat.")
        return
    end
    if not BA.CanOpenGrid() then
        BA.Print("Buff Assignments are Paladin-only (or Raid Leader / Assistant in a raid).")
        return
    end
    local gf = EnsureGrid()
    if gf:IsShown() then
        gf:Hide()
        HidePopout()
    else
        BA.RefreshRoster()
        gf:SetFrameStrata("LOW")
        gf:SetToplevel(false)
        gf:SetScale(GetGridScale())
        gf:Show()
        UI.RefreshGrid()
    end
end

---------------------------------------------------------------------------
-- Live Refresh & XiusCore Mover / Theme Integration
---------------------------------------------------------------------------

local function LayoutSlotButton(btn, kind, horiz)
    local mode = horiz and "H" or "V"
    if btn._layoutMode == mode then
        return
    end
    btn._layoutMode = mode
    SetEdgeThickness(btn.edges, horiz and 2 or 1)
    if horiz then
        btn:SetSize(H_SLOT_W, H_SLOT_H)
        if kind == "aura" then
            btn.icon:ClearAllPoints()
            btn.icon:SetSize(32, 32)
            btn.icon:SetPoint("TOP", btn, "TOP", 0, -4)
            btn.label:ClearAllPoints()
            btn.label:SetPoint("BOTTOM", btn, "BOTTOM", 0, 4)
            btn.label:SetPoint("LEFT", btn, "LEFT", 2, 0)
            btn.label:SetPoint("RIGHT", btn, "RIGHT", -2, 0)
            btn.label:SetJustifyH("CENTER")
            SetOutlineFont(btn.label, 10, 1.0, 0.84, 0.25)
        elseif kind == "smart" then
            btn.icon:ClearAllPoints()
            btn.icon:SetSize(32, 32)
            btn.icon:SetPoint("TOP", btn, "TOP", 0, -4)
            btn.topTimer:SetText("")
            btn.topTimer:Hide()
            btn.botTimer:ClearAllPoints()
            btn.botTimer:SetPoint("BOTTOM", btn, "BOTTOM", 0, 4)
            btn.botTimer:SetJustifyH("CENTER")
            SetOutlineFont(btn.botTimer, 11, 1.0, 0.85, 0.30)
        elseif kind == "class" then
            btn.buffIcon:ClearAllPoints()
            btn.buffIcon:SetSize(32, 32)
            btn.buffIcon:SetPoint("TOP", btn, "TOP", 0, -4)
            btn.buffIcon:SetDrawLayer("ARTWORK", 0)
            if btn.badgeBg then
                btn.badgeBg:ClearAllPoints()
                btn.badgeBg:SetSize(17, 17)
                btn.badgeBg:SetPoint("TOPLEFT", btn, "TOPLEFT", 2, -2)
                btn.badgeBg:Show()
            end
            btn.classIcon:ClearAllPoints()
            btn.classIcon:SetSize(15, 15)
            btn.classIcon:SetPoint("TOPLEFT", btn, "TOPLEFT", 3, -3)
            btn.classIcon:SetDrawLayer("OVERLAY", 2)
            btn.timerFS:ClearAllPoints()
            btn.timerFS:SetPoint("BOTTOM", btn, "BOTTOM", 0, 4)
            btn.timerFS:SetJustifyH("CENTER")
            SetOutlineFont(btn.timerFS, 11, 1.0, 0.85, 0.30)
        end
    else
        btn:SetSize(BAR_ROW_W, ROW_H)
        if kind == "aura" then
            btn.icon:ClearAllPoints()
            btn.icon:SetSize(26, 26)
            btn.icon:SetPoint("LEFT", btn, "LEFT", 4, 0)
            btn.label:ClearAllPoints()
            btn.label:SetPoint("LEFT", btn.icon, "RIGHT", 6, 0)
            btn.label:SetPoint("RIGHT", btn, "RIGHT", -6, 0)
            btn.label:SetJustifyH("RIGHT")
            SetOutlineFont(btn.label, 12, 1.0, 0.84, 0.25)
        elseif kind == "smart" then
            btn.icon:ClearAllPoints()
            btn.icon:SetSize(26, 26)
            btn.icon:SetPoint("LEFT", btn, "LEFT", 4, 0)
            btn.topTimer:Show()
            btn.topTimer:ClearAllPoints()
            btn.topTimer:SetPoint("TOPRIGHT", btn, "TOPRIGHT", -6, -4)
            btn.topTimer:SetJustifyH("RIGHT")
            SetOutlineFont(btn.topTimer, 11, 1.0, 0.85, 0.30)
            btn.botTimer:ClearAllPoints()
            btn.botTimer:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", -6, 4)
            btn.botTimer:SetJustifyH("RIGHT")
            SetOutlineFont(btn.botTimer, 11, 1.0, 0.85, 0.30)
        elseif kind == "class" then
            if btn.badgeBg then
                btn.badgeBg:Hide()
            end
            btn.classIcon:ClearAllPoints()
            btn.classIcon:SetSize(26, 26)
            btn.classIcon:SetPoint("LEFT", btn, "LEFT", 4, 0)
            btn.classIcon:SetDrawLayer("ARTWORK", 0)
            btn.buffIcon:ClearAllPoints()
            btn.buffIcon:SetSize(26, 26)
            btn.buffIcon:SetPoint("LEFT", btn.classIcon, "RIGHT", 5, 0)
            btn.buffIcon:SetDrawLayer("ARTWORK", 0)
            btn.timerFS:ClearAllPoints()
            btn.timerFS:SetPoint("RIGHT", btn, "RIGHT", -6, 0)
            btn.timerFS:SetJustifyH("RIGHT")
            SetOutlineFont(btn.timerFS, 13, 1.0, 0.85, 0.30)
        end
    end
end

function UI.Refresh()
    local locked = BA.InLockdown()
    if locked then
        pendingCombatRefresh = true
        if not barFrame then
            return
        end
    end
    local db = BA.DB()
    local activeForPlayer = BA.IsActiveForPlayer()
    if not barFrame then
        if not activeForPlayer then
            return
        end
        EnsureBuffBar()
    end
    local horiz = IsHorizontal()
    if not locked then
        ApplyBarScale()
        ApplyGridScale()
        barFrame:SetShown(activeForPlayer)
    end
    if not barFrame:IsShown() then
        return
    end

    -- 1. Update Top/Left Aura Slot
    local myClass = BA.PlayerClass()
    local showAura = (myClass == "PALADIN")
    local hStartX = H_PAD + H_GRIP_W + H_GAP
    if not locked then
        LayoutSlotButton(auraBtn, "aura", horiz)
        LayoutSlotButton(smartBtn, "smart", horiz)
        auraBtn:SetShown(showAura)
        auraBtn:ClearAllPoints()
        smartBtn:ClearAllPoints()
        if horiz then
            auraBtn:SetPoint("TOPLEFT", barFrame, "TOPLEFT", hStartX, -H_PAD)
            if showAura then
                smartBtn:SetPoint("TOPLEFT", auraBtn, "TOPRIGHT", H_GAP, 0)
            else
                smartBtn:SetPoint("TOPLEFT", barFrame, "TOPLEFT", hStartX, -H_PAD)
            end
        else
            auraBtn:SetPoint("TOPLEFT", barFrame, "TOPLEFT", BAR_PAD, -BAR_PAD)
            if showAura then
                smartBtn:SetPoint("TOPLEFT", auraBtn, "BOTTOMLEFT", 0, -ROW_GAP)
            else
                smartBtn:SetPoint("TOPLEFT", barFrame, "TOPLEFT", BAR_PAD, -BAR_PAD)
            end
        end
        if handleBtn then
            handleBtn:ClearAllPoints()
            if horiz then
                handleBtn:SetSize(H_GRIP_W, H_SLOT_H)
                handleBtn:SetPoint("TOPLEFT", barFrame, "TOPLEFT", H_PAD, -H_PAD)
                if handleBtn.gripBg then handleBtn.gripBg:Show() end
                if handleBtn.gripEdges then
                    for i = 1, 4 do handleBtn.gripEdges[i]:Show() end
                end
                if handleBtn.orb then
                    handleBtn.orb:ClearAllPoints()
                    handleBtn.orb:SetSize(10, 10)
                    handleBtn.orb:SetPoint("CENTER", handleBtn, "CENTER", 0, 0)
                end
            else
                handleBtn:SetSize(16, 16)
                handleBtn:SetPoint("CENTER", smartBtn, "BOTTOMLEFT", -2, -1)
                if handleBtn.gripBg then handleBtn.gripBg:Hide() end
                if handleBtn.gripEdges then
                    for i = 1, 4 do handleBtn.gripEdges[i]:Hide() end
                end
                if handleBtn.orb then
                    handleBtn.orb:ClearAllPoints()
                    handleBtn.orb:SetAllPoints(handleBtn)
                end
            end
        end
    end
    if showAura then
        local sa = State.selfAura
        local aState = sa and (sa.active and "ok" or "missing") or "none"
        local st = ApplyStatusStyle(auraBtn, aState)
        auraBtn.icon:SetTexture(sa and sa.icon or 135893)
        auraBtn.icon:SetAlpha(sa and 1 or 0.40)
        if auraBtn.icon.SetDesaturated then
            auraBtn.icon:SetDesaturated(false)
        end
        auraBtn:SetAlpha(1.0)
        if horiz then
            auraBtn.label:SetText(sa and (sa.active and "ON" or "CAST") or "AURA")
        else
            auraBtn.label:SetText(sa and (sa.active and "" or "CAST") or "")
        end
        auraBtn.label:SetTextColor(st.tx[1], st.tx[2], st.tx[3])
        if not locked then
            if sa and sa.spellName then
                auraBtn:SetAttribute("type", "spell")
                auraBtn:SetAttribute("type1", "spell")
                auraBtn:SetAttribute("type2", "")
                auraBtn:SetAttribute("spell", sa.spellName)
                auraBtn:SetAttribute("unit", "player")
            else
                auraBtn:SetAttribute("type", "")
                auraBtn:SetAttribute("type1", "")
                auraBtn:SetAttribute("type2", "")
                auraBtn:SetAttribute("spell", nil)
                auraBtn:SetAttribute("unit", nil)
            end
        end
    end

    -- 2. Update Self / RF / Smart-Buff Slot
    local act = State.nextAction
    local isSelfRF = (act == nil and myClass == "PALADIN" and State.selfRFKnown == true and State.selfRFSpellName ~= nil)
    local smartOOR = (act == nil and not isSelfRF and State.hasOutOfRangeNeed == true)
    local smartIdle = (act == nil and not isSelfRF)
    local rfThreshold = max(5, min(300, tonumber(db.refreshThreshold) or 60))
    local smartState
    if act then
        smartState = (act.reason == "Expiring" or act.reason == "Expiring Self") and "expiring" or "missing"
    elseif isSelfRF then
        if State.selfRFRem then
            smartState = (State.selfRFRem < rfThreshold) and "expiring" or "ok"
        elseif db.autoRighteousFury then
            smartState = "missing"
        else
            smartState = State.selfBlessRem and "ok" or "none"
        end
    else
        smartState = smartOOR and "oor" or "ok"
    end
    local sst = ApplyStatusStyle(smartBtn, smartState)
    smartBtn.icon:SetTexture((act and act.icon) or (myClass == "PALADIN" and 135962 or 135932))
    if smartBtn.icon.SetDesaturated then
        smartBtn.icon:SetDesaturated(smartIdle)
    end
    smartBtn:SetAlpha(smartOOR and OOR_ALPHA or (smartIdle and 0.65 or 1.0))
    if horiz then
        local rfRem = State.selfRFRem
        local blRem = State.selfBlessRem
        local primaryRem = nil
        if rfRem and blRem then
            primaryRem = min(rfRem, blRem)
        else
            primaryRem = rfRem or blRem
        end
        smartBtn.topTimer:SetText("")
        if act then
            local isExpiring = (act.reason == "Expiring" or act.reason == "Expiring Self")
            smartBtn.botTimer:SetText((isExpiring and primaryRem and FormatClock(primaryRem)) or "BUFF")
        elseif isSelfRF then
            smartBtn.botTimer:SetText(rfRem and FormatClock(rfRem) or "RF")
        elseif smartOOR then
            smartBtn.botTimer:SetText("OOR")
        else
            smartBtn.botTimer:SetText(primaryRem and FormatClock(primaryRem) or "OK")
        end
        smartBtn.botTimer:SetTextColor(sst.tx[1], sst.tx[2], sst.tx[3])
    else
        smartBtn.topTimer:SetText(smartOOR and "OOR" or (State.selfRFRem and FormatClock(State.selfRFRem) or (act and act.spellID == BA.RIGHTEOUS_FURY_SPELL and "--:--" or "")))
        smartBtn.topTimer:SetTextColor(sst.tx[1], sst.tx[2], sst.tx[3])
        smartBtn.botTimer:SetText(State.selfBlessRem and FormatClock(State.selfBlessRem) or "")
        smartBtn.botTimer:SetTextColor(sst.tx[1], sst.tx[2], sst.tx[3])
    end

    if not locked then
        if act and act.spellName and act.unit then
            smartBtn:SetAttribute("type", "spell")
            smartBtn:SetAttribute("type1", "spell")
            smartBtn:SetAttribute("type2", "")
            smartBtn:SetAttribute("spell", act.spellName)
            smartBtn:SetAttribute("unit", act.unit)
            smartBtn:SetAttribute("macrotext", nil)
        elseif isSelfRF then
            smartBtn:SetAttribute("type", "spell")
            smartBtn:SetAttribute("type1", "spell")
            smartBtn:SetAttribute("type2", "")
            smartBtn:SetAttribute("spell", State.selfRFSpellName)
            smartBtn:SetAttribute("unit", "player")
            smartBtn:SetAttribute("macrotext", nil)
        else
            smartBtn:SetAttribute("type", nil)
            smartBtn:SetAttribute("type1", nil)
            smartBtn:SetAttribute("type2", nil)
            smartBtn:SetAttribute("spell", nil)
            smartBtn:SetAttribute("unit", nil)
            smartBtn:SetAttribute("macrotext", nil)
        end
    end

    if handleBtn and handleBtn.orb then
        handleBtn.orb:SetTexture(db.lockBar and "Interface\\COMMON\\Indicator-Yellow" or "Interface\\COMMON\\Indicator-Green")
    end

    -- 3. Update Class Slots (Vertical or Horizontal)
    local rowIdx = 0
    local leadCount = showAura and 2 or 1
    local topOffset = BAR_PAD + leadCount * (ROW_H + ROW_GAP)
    local leftOffset = hStartX + leadCount * (H_SLOT_W + H_GAP)

    local function PositionClassBtn(btn, idx)
        LayoutSlotButton(btn, "class", horiz)
        btn:ClearAllPoints()
        if horiz then
            btn:SetPoint("TOPLEFT", barFrame, "TOPLEFT", leftOffset + (idx - 1) * (H_SLOT_W + H_GAP), -H_PAD)
        else
            btn:SetPoint("TOPLEFT", barFrame, "TOPLEFT", BAR_PAD, -(topOffset + (idx - 1) * (ROW_H + ROW_GAP)))
        end
    end

    if myClass == "PALADIN" then
        for _, cls in ipairs(BA.CLASS_ORDER) do
            local s = State.summary[cls]
            local showRow = s and (s.total > 0 or not db.hideEmptyClasses)
            if showRow then
                rowIdx = rowIdx + 1
                local btn = AcquireClassBtn(rowIdx, locked, cls)
                if not btn then return end
                btn._classToken = cls
                if not locked then
                    PositionClassBtn(btn, rowIdx)
                    if s.castSpellName and s.castUnit then
                        btn:SetAttribute("type", "spell")
                        btn:SetAttribute("type1", "spell")
                        btn:SetAttribute("type2", "")
                        btn:SetAttribute("spell", s.castSpellName)
                        btn:SetAttribute("unit", s.castUnit)
                    else
                        btn:SetAttribute("type", "")
                        btn:SetAttribute("type1", "")
                        btn:SetAttribute("type2", "")
                        btn:SetAttribute("spell", nil)
                        btn:SetAttribute("unit", nil)
                    end
                    btn:Show()
                end
                local meta = BA.CLASS_META[cls]
                btn._summary = s
                btn._tipHeader = ((meta and meta.name) or cls) .. (s.label and (" — " .. s.label) or "")
                local isOOR = (s.outOfRange == true)
                local st = ApplyStatusStyle(btn, isOOR and "oor" or (s.state or "none"))
                btn.classIcon:SetTexture((meta and meta.icon) or 134400)
                btn.classIcon:SetAlpha(s.total > 0 and 1.0 or 0.42)
                if btn.classIcon.SetDesaturated then
                    btn.classIcon:SetDesaturated(isOOR)
                end
                if s.icon then
                    btn.buffIcon:SetTexture(s.icon)
                    btn.buffIcon:SetAlpha(s.total > 0 and 1.0 or 0.40)
                    if btn.buffIcon.SetDesaturated then
                        btn.buffIcon:SetDesaturated(isOOR)
                    end
                    btn.buffIcon:Show()
                else
                    btn.buffIcon:Hide()
                end
                btn:SetAlpha(isOOR and OOR_ALPHA or 1.0)
                if s.state == "unknown" then
                    btn.timerFS:SetText("?")
                elseif s.state == "missing" and s.missing > 0 then
                    local covered = max(0, (s.total or 0) - (s.missing or 0))
                    btn.timerFS:SetText(format("%d/%d", covered, s.total or 0))
                elseif s.minRem then
                    btn.timerFS:SetText(FormatClock(s.minRem))
                else
                    btn.timerFS:SetText("")
                end
                btn.timerFS:SetTextColor(st.tx[1], st.tx[2], st.tx[3])
            end
        end
    else
        for buffKey, s in pairs(State.summary) do
            if s.total and s.total > 0 then
                rowIdx = rowIdx + 1
                local btn = AcquireClassBtn(rowIdx, locked, buffKey)
                if not btn then return end
                btn._classToken = nil
                btn._summary = s
                btn._tipHeader = s.fullLabel or s.label or "Buff"
                if not locked then
                    PositionClassBtn(btn, rowIdx)
                    if s.castSpellName and s.castUnit then
                        btn:SetAttribute("type", "spell")
                        btn:SetAttribute("type1", "spell")
                        btn:SetAttribute("type2", "")
                        btn:SetAttribute("spell", s.castSpellName)
                        btn:SetAttribute("unit", s.castUnit)
                    else
                        btn:SetAttribute("type", "")
                        btn:SetAttribute("type1", "")
                        btn:SetAttribute("type2", "")
                        btn:SetAttribute("spell", nil)
                        btn:SetAttribute("unit", nil)
                    end
                    btn:Show()
                end
                local isOOR = (s.outOfRange == true)
                local st = ApplyStatusStyle(btn, isOOR and "oor" or (s.state or "none"))
                local cMeta = BA.CLASS_META[myClass]
                btn.classIcon:SetTexture((cMeta and cMeta.icon) or 134400)
                btn.classIcon:SetAlpha(1)
                if btn.classIcon.SetDesaturated then
                    btn.classIcon:SetDesaturated(isOOR)
                end
                btn.buffIcon:SetTexture(s.icon or 135932)
                btn.buffIcon:SetAlpha(1)
                if btn.buffIcon.SetDesaturated then
                    btn.buffIcon:SetDesaturated(isOOR)
                end
                btn.buffIcon:Show()
                btn:SetAlpha(isOOR and OOR_ALPHA or 1.0)
                if s.state == "unknown" then
                    btn.timerFS:SetText("?")
                elseif s.state == "missing" and s.missing > 0 then
                    local covered = max(0, (s.total or 0) - (s.missing or 0))
                    btn.timerFS:SetText(format("%d/%d", covered, s.total or 0))
                elseif s.minRem then
                    btn.timerFS:SetText(FormatClock(s.minRem))
                else
                    btn.timerFS:SetText("")
                end
                btn.timerFS:SetTextColor(st.tx[1], st.tx[2], st.tx[3])
            end
        end
    end

    if not locked then
        for i = rowIdx + 1, #classBtns do
            classBtns[i]:Hide()
        end
        if horiz then
            local totalSlots = leadCount + rowIdx
            local contentW = hStartX + totalSlots * H_SLOT_W + max(0, totalSlots - 1) * H_GAP + H_PAD
            local contentH = H_PAD * 2 + H_SLOT_H
            barFrame:SetSize(contentW, contentH)
        else
            local contentH = topOffset + rowIdx * ROW_H + max(0, rowIdx - 1) * ROW_GAP + BAR_PAD
            barFrame:SetSize(BAR_W, max(topOffset + BAR_PAD, contentH))
        end
    end

    if popoutFrame and popoutFrame:IsShown() and popActiveClass then
        RefreshPopoutRows(popAnchorBtn, popActiveClass, locked)
    end

    if _G.GameTooltip and _G.GameTooltip.IsOwned then
        if smartBtn and smartBtn:IsShown() and _G.GameTooltip:IsOwned(smartBtn) then
            ShowSmartTooltip(smartBtn)
        else
            for i = 1, rowIdx do
                local cb = classBtns[i]
                if cb and cb:IsShown() and _G.GameTooltip:IsOwned(cb) and cb._summary then
                    ShowCellTooltip(cb)
                    break
                end
            end
        end
    end

    if gridFrame and gridFrame:IsShown() then
        UI.RefreshGrid()
    end
end

function UI.Init()
    if BA.InLockdown() then
        pendingCombatRefresh = true
        return
    end
    EnsureBuffBar()
    if not themeCallbackRegistered then
        local lib = SettingsLib()
        if lib and lib.RegisterThemeCallback then
            lib:RegisterThemeCallback("XiusTrackerBuffAssign", UI.ApplyTheme)
            themeCallbackRegistered = true
        end
    end
    if not moverRegistered then
        local core = _G.XiusCore
        if core and type(core.RegisterMover) == "function" then
            pcall(core.RegisterMover, core, "XiusTrackerBuffBar", barFrame, "Buff Assignments Bar",
                nil,
                function()
                    BA.DB().barPos = { "CENTER", "CENTER", -220, 120 }
                    ApplyFramePos(barFrame, "barPos", BA.DEFAULTS.barPos)
                end,
                function(_, pt, relPt, x, y)
                    if pt and x and y then
                        BA.DB().barPos = { pt, relPt or pt, floor(x + 0.5), floor(y + 0.5) }
                    end
                end
            )
            moverRegistered = true
        end
    end
    UI.ApplyTheme()
    UI.Refresh()
end

---------------------------------------------------------------------------
-- XiusCore Settings Section (embedded inside Tracker -> Buff Tracker)
---------------------------------------------------------------------------

function UI.BuildSettingsSection(api)
    local db = BA.DB()
    local isPaladin = (BA.PlayerClass() == "PALADIN")
    api:AddSection("Buff Assignments & Smart Buffing (Paladin)")

    api:AddCheckbox("Buff Assignments: Paladin Only", function()
        return db.paladinOnly ~= false
    end, function(v)
        db.paladinOnly = v and true or false
        HidePopout()
        UI.Refresh()
        RefreshBuffTrackerAlerts()
    end, "Default ON. Keeps Buff Assignments active on Paladins only so Druid, Priest, and Mage use standard Buff Tracker center-screen alerts.")

    if not isPaladin and db.paladinOnly ~= false then
        api:AddButtonGroup({
            gap = 6,
            buttons = {
                {
                    text = "Paladin Grid (Raid Lead/Assist)",
                    width = 210,
                    onClick = function()
                        UI.ToggleGrid()
                    end,
                },
            },
        })
        return
    end

    api:AddCheckbox("Enable Buff Assignments & Smart Buffing", function()
        return db.enabled ~= false
    end, function(v)
        db.enabled = v and true or false
        BA.Evaluate()
        RefreshBuffTrackerAlerts()
    end, "Enables spec-aware Paladin blessing management and the All-in-One Smart Buff button.")

    api:AddCheckbox("Show Buff Bar", function()
        return db.showBuffBar ~= false
    end, function(v)
        db.showBuffBar = v and true or false
        UI.Refresh()
        RefreshBuffTrackerAlerts()
    end, "Displays the compact PallyPower-style Buff Bar with hover player pop-outs.")

    api:AddDropdown("Buff Bar Orientation", ORIENTATION_ITEMS, function()
        return db.barOrientation or "VERTICAL"
    end, function(v)
        db.barOrientation = (v == "HORIZONTAL") and "HORIZONTAL" or "VERTICAL"
        HidePopout()
        UI.Refresh()
    end, "Switch the Buff Bar between Vertical (stacked top-to-bottom) and Horizontal (left-to-right) layouts.")

    api:AddCheckbox("Hide empty classes on Buff Bar", function()
        return db.hideEmptyClasses ~= false
    end, function(v)
        db.hideEmptyClasses = v and true or false
        UI.Refresh()
    end, "Hides class rows when no members of that class are in your party or raid.")

    api:AddCheckbox("Lock Buff Bar position", function()
        return db.lockBar == true
    end, function(v)
        db.lockBar = v and true or false
        UI.Refresh()
    end)

    api:AddSlider("Buff Bar Scale", 0.50, 2.00, 0.05, function()
        return GetBarScale()
    end, function(v)
        db.barScale = max(0.50, min(2.00, tonumber(v) or 1.0))
        ApplyBarScale()
    end, "Resizes the Buff Bar and its hover player pop-outs in real time.")

    api:AddSlider("Assignment Grid Scale", 0.50, 2.00, 0.05, function()
        return GetGridScale()
    end, function(v)
        db.gridScale = max(0.50, min(2.00, tonumber(v) or 1.0))
        ApplyGridScale()
    end, "Resizes the Buff Assignments Grid window in real time.")

    api:AddCheckbox("Free Assignment (allow all group members to edit)", function()
        return db.freeAssignment ~= false
    end, function(v)
        db.freeAssignment = v and true or false
    end, "When off, only raid leader/assistants or the caster themselves can edit assignments inside instances.")

    api:AddCheckbox("Self-first priority (Aura -> Righteous Fury -> Self)", function()
        return db.selfFirst ~= false
    end, function(v)
        db.selfFirst = v and true or false
        BA.Evaluate()
    end)

    api:AddCheckbox("Auto-maintain Righteous Fury (Paladin)", function()
        return db.autoRighteousFury == true
    end, function(v)
        db.autoRighteousFury = v and true or false
        BA.Evaluate()
        RefreshBuffTrackerAlerts()
    end)

    api:AddCheckbox("Camp Benefits conflict awareness", function()
        return db.campBenefitsAware ~= false
    end, function(v)
        db.campBenefitsAware = v and true or false
        BA.Evaluate()
    end, "Skips Kings with Fish Bowl/Rack/Hut, Might with Lodestone, and Wisdom with Mana Well.")

    api:AddCheckbox("Force overwrite other Paladins' blessings", function()
        return db.forceOverwrite == true
    end, function(v)
        db.forceOverwrite = v and true or false
        BA.Evaluate()
    end)

    api:AddSlider("Refresh threshold (seconds)", 5, 300, 5, function()
        return db.refreshThreshold or 60
    end, function(v)
        db.refreshThreshold = v
        BA.Evaluate()
    end)

    api:AddSlider("Greater Blessing minimum targets", 2, 5, 1, function()
        return db.greaterMinTargets or 2
    end, function(v)
        db.greaterMinTargets = v
        BA.Evaluate()
    end)

    api:AddCheckbox("Social Buffing (buff nearby friendly players out of combat)", function()
        return db.socialBuffing == true
    end, function(v)
        db.socialBuffing = v and true or false
        BA.Evaluate()
    end)

    api:AddCheckbox("Social Buffing: skip PvP-flagged targets when unflagged", function()
        return db.socialSkipPvP ~= false
    end, function(v)
        db.socialSkipPvP = v and true or false
    end)

    api:AddCheckbox("Social Buffing: skip while mounted", function()
        return db.socialSkipMounted ~= false
    end, function(v)
        db.socialSkipMounted = v and true or false
    end)

    api:AddButtonGroup({
        gap = 6,
        buttons = {
            {
                text = "Assignment Grid",
                width = 116,
                onClick = function()
                    UI.ToggleGrid()
                end,
            },
            {
                text = "Auto-Assign",
                width = 96,
                onClick = function()
                    BA.AutoAssign()
                end,
            },
            {
                text = "Sync (PLPWR/PPF)",
                width = 122,
                onClick = function()
                    BA.RequestSync()
                    BA.Print("Requested assignment sync.")
                end,
            },
            {
                text = "Spec Diag",
                width = 86,
                onClick = function()
                    BA.PrintSpecDiagnostics()
                end,
            },
        },
    })
end

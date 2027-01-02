--[[
    Xius Buff Tracker — Click-to-Buff Display & XiusCore Mover Integration
    Uses SecureActionButtonTemplate buttons pre-armed out of combat for click-to-cast,
    plain border textures (zero BackdropTemplate secret-width taint), and native GameTooltip.
]]

local _, FBT = ...
local ns = FBT.BuffTracker

local Display = ns.Display
local Fn = ns.Fn
local State = ns.State

local type = type
local pcall = pcall
local floor = math.floor
local ceil = math.ceil
local max = math.max
local min = math.min
local format = string.format
local CreateFrame = CreateFrame
local UIParent = UIParent
local GetTime = GetTime
local InCombatLockdown = InCombatLockdown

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

local anchor
local moverPlate
local moverUnlocked = false
local moverRegistered = false
local buttons = {}
local pendingList = nil
local countdownFrame
local countdownAcc = 0
local sealFrame
local sealMissing = false
local sealSlot = 0

function Display.RenderSeal(missing)
    if missing ~= nil then sealMissing = missing end
    if not sealFrame then return end
    local db = Fn.DB()
    local size = Fn.Num(db.iconSize) or 42
    local gap = Fn.Num(db.spacing) or 6
    local perRow = max(1, Fn.Num(db.maxPerRow) or 8)
    local vertical = db.layout == "VERTICAL"
    local col = vertical and 0 or (sealSlot % perRow)
    local row = vertical and sealSlot or floor(sealSlot / perRow)
    -- The anchor has secure button children. Position the independent visual
    -- before lockdown so combat updates only touch its non-secure appearance.
    if not InLockdown() then
        sealFrame:ClearAllPoints()
        sealFrame:SetPoint("TOPLEFT", anchor, "TOPLEFT", col * (size + gap), -row * (size + (db.showLabels and 14 or 0) + gap))
        sealFrame:SetSize(size, size)
    end
    sealFrame:SetAlpha(max(0.25, min(1, (Fn.Num(db.iconAlpha) or 100) / 100)))
    local icon
    if C_Spell and C_Spell.GetSpellTexture then
        icon = Fn.Num(Fn.SafeCall(C_Spell.GetSpellTexture, "Seal of Fury"))
    end
    sealFrame.icon:SetTexture(icon or Fn.SpellIcon(21084) or 135924)
    sealFrame.label:SetShown(db.showLabels ~= false)
    sealFrame:SetShown(sealMissing)
end

local FRAME_ATLAS = "UI-HUD-ActionBar-IconFrame"
local MASK_ATLAS = "UI-HUD-ActionBar-IconFrame-Mask"
local HOVER_ATLAS = "UI-HUD-ActionBar-IconFrame-Mouseover"

local function HasAtlas(name)
    if C_Texture and C_Texture.GetAtlasInfo then
        local ok, info = pcall(C_Texture.GetAtlasInfo, name)
        return ok and info ~= nil
    end
    return false
end

local HAS_BLIZZ_ART = HasAtlas(FRAME_ATLAS) and HasAtlas(MASK_ATLAS)

local function FormatRemaining(sec)
    if not sec or sec <= 0 then
        return ""
    end
    if sec >= 3600 then
        return format("%dh", floor(sec / 3600 + 0.5))
    elseif sec >= 60 then
        return format("%dm", ceil(sec / 60))
    end
    return format("%ds", ceil(sec))
end

local function ApplyPosition()
    if not anchor or InLockdown() then
        return
    end
    local db = Fn.DB()
    local pos = type(db.pos) == "table" and db.pos or ns.Const.DEFAULTS.pos
    anchor:ClearAllPoints()
    anchor:SetPoint(pos[1] or "CENTER", UIParent, pos[2] or "CENTER", pos[3] or 0, pos[4] or 170)
    if anchor.SetUserPlaced then
        anchor:SetUserPlaced(false)
    end
end

local function SavePosition(pt, relPt, x, y)
    if not anchor then
        return
    end
    if not (pt and x and y) then
        local p, _, rp, px, py = anchor:GetPoint(1)
        pt, relPt, x, y = p, rp, px, py
    end
    if pt and x and y then
        Fn.DB().pos = { pt, relPt or pt, floor(x + 0.5), floor(y + 0.5) }
    end
    if anchor.SetUserPlaced then
        anchor:SetUserPlaced(false)
    end
end

local function SetMoverUnlocked(unlocked)
    moverUnlocked = unlocked and true or false
    if not anchor then
        return
    end
    anchor:EnableMouse(moverUnlocked)
    if moverUnlocked then
        anchor:SetMovable(true)
        if anchor.RegisterForDrag then
            anchor:RegisterForDrag("LeftButton")
        end
        anchor:SetFrameStrata("DIALOG")
        if moverPlate then
            moverPlate:Show()
        end
        State.testMode = true
        Fn.Refresh()
    else
        anchor:SetFrameStrata("MEDIUM")
        if moverPlate then
            moverPlate:Hide()
        end
        if State.testMode then
            State.testMode = false
            Fn.Refresh()
        end
    end
end

function Display.RegisterMover()
    if moverRegistered or not anchor then
        return moverRegistered
    end
    local core = Fn.Core()
    if not core or type(core.RegisterMover) ~= "function" then
        return false
    end
    local ok = pcall(
        core.RegisterMover,
        core,
        "XiusBuffTracker",
        anchor,
        "Buff Tracker",
        function(u)
            SetMoverUnlocked(u)
        end,
        function()
            Display.ResetPosition()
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

function Display.ResetPosition()
    Fn.DB().pos = { "CENTER", "CENTER", 0, 170 }
    ApplyPosition()
end

local function SetGlowStyle(btn, r, g, b, pulse)
    if btn.edges then
        for i = 1, 4 do
            btn.edges[i]:SetColorTexture(r, g, b, 0.92)
        end
    end
    if btn.glowHolder then
        if pulse then
            btn.glowHolder:Show()
            if btn.glowAnim and not btn.glowAnim:IsPlaying() then
                btn.glowAnim:Play()
            end
        else
            if btn.glowAnim and btn.glowAnim:IsPlaying() then
                btn.glowAnim:Stop()
            end
            btn.glowHolder:Hide()
        end
    end
end

local GLOW_COLORS = {
    gold    = { 0.96, 0.78, 0.28 },
    amber   = { 0.96, 0.65, 0.18 },
    crimson = { 0.92, 0.24, 0.22 },
    cyan    = { 0.28, 0.85, 0.96 },
    green   = { 0.30, 0.92, 0.42 },
    white   = { 0.95, 0.95, 0.95 },
}

local function SizeBlizzArt(btn, size)
    if not btn._blizzArt then
        return
    end
    local fw = floor(size * (46 / 45) + 0.5)
    local mw = floor(size * (91 / 64) + 0.5)
    if btn.iconMask then
        btn.iconMask:ClearAllPoints()
        btn.iconMask:SetPoint("CENTER", btn.icon, "CENTER", 0, 0)
        btn.iconMask:SetSize(mw, mw)
    end
    if btn.frameArt then
        btn.frameArt:ClearAllPoints()
        btn.frameArt:SetPoint("TOPLEFT", btn, "TOPLEFT", 0, 0)
        btn.frameArt:SetSize(fw, size)
    end
    if btn.hoverArt then
        btn.hoverArt:ClearAllPoints()
        btn.hoverArt:SetPoint("TOPLEFT", btn, "TOPLEFT", -2, 2)
        btn.hoverArt:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", 2, -2)
    end
end

local function SetMaskEnabled(btn, enabled)
    if not btn.iconMask then
        return
    end
    local on = enabled and true or false
    if on == btn._maskOn then
        return
    end
    if on then
        if btn.icon and btn.icon.AddMaskTexture then
            btn.icon:AddMaskTexture(btn.iconMask)
        end
        if btn.bg and btn.bg.AddMaskTexture then
            btn.bg:AddMaskTexture(btn.iconMask)
        end
    else
        if btn.icon and btn.icon.RemoveMaskTexture then
            btn.icon:RemoveMaskTexture(btn.iconMask)
        end
        if btn.bg and btn.bg.RemoveMaskTexture then
            btn.bg:RemoveMaskTexture(btn.iconMask)
        end
    end
    btn._maskOn = on
end

local function ApplyIconStyle(btn, useBlizz, size)
    local blizz = useBlizz and btn._blizzArt
    if btn.frameArt then
        btn.frameArt:SetShown(blizz)
    end
    if btn.hoverArt then
        btn.hoverArt:SetShown(blizz)
    end
    if btn.cleanHighlight then
        btn.cleanHighlight:SetShown(not blizz)
    end
    SizeBlizzArt(btn, size)
    SetMaskEnabled(btn, blizz)
    if blizz then
        btn.icon:ClearAllPoints()
        btn.icon:SetAllPoints()
        btn.icon:SetTexCoord(0.04, 0.96, 0.04, 0.96)
    else
        btn.icon:ClearAllPoints()
        btn.icon:SetPoint("TOPLEFT", btn, "TOPLEFT", 2, -2)
        btn.icon:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", -2, 2)
        btn.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    end
    if btn.glowHolder then
        btn.glowHolder:ClearAllPoints()
        btn.glowHolder:SetPoint("TOPLEFT", btn, "TOPLEFT", -2, 2)
        btn.glowHolder:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", 2, -2)
    end
end

local function ShowButtonTooltip(self)
    local entry = self._entry
    local db = Fn.DB()
    if not entry or not db.showTooltips or not _G.GameTooltip then
        return
    end
    local tt = _G.GameTooltip
    tt:SetOwner(self, "ANCHOR_RIGHT")

    local act = entry.action
    local shownNative = false
    if act then
        local itemID = act.itemID
        if not itemID and act.kind == "macro" and type(act.macrotext) == "string" then
            itemID = tonumber(act.macrotext:match("item:(%d+)"))
        end
        if itemID and tt.SetItemByID then
            local ok = pcall(tt.SetItemByID, tt, itemID)
            shownNative = ok and true or false
        elseif act.kind == "spell" and act.spellID and tt.SetSpellByID then
            local ok = pcall(tt.SetSpellByID, tt, act.spellID)
            shownNative = ok and true or false
        end
    end
    if not shownNative then
        tt:SetText(entry.name or "", 1, 0.82, 0)
    else
        tt:AddLine(" ")
    end

    if entry.state == "upgrade" then
        local n = Fn.Num(entry.upgradeCount) or Fn.Num(entry.stackCount) or 1
        tt:AddLine(format("%d spell(s) on your action bars can be upgraded.", n), 0.35, 0.95, 0.45)
        tt:AddLine("Left-Click: Open Spell Upgrade", 0.45, 0.95, 0.55)
    else
        if entry.state == "expiring" and entry.expiresAt then
            local rem = max(0, entry.expiresAt - (GetTime and GetTime() or 0))
            tt:AddLine("Expiring in " .. FormatRemaining(rem), 1, 0.72, 0.20)
        elseif entry.missingCount and entry.totalUnits and entry.totalUnits > 1 then
            tt:AddLine(format("Missing on %d of %d members", entry.missingCount, entry.totalUnits), 1, 0.35, 0.35)
            if type(entry.missingNames) == "table" and #entry.missingNames > 0 then
                tt:AddLine("Missing: " .. table.concat(entry.missingNames, ", "), 1, 0.72, 0.52, true)
            end
        else
            tt:AddLine("Missing", 1, 0.35, 0.35)
        end
        if act and db.clickable then
            local verb = act.kind == "spell" and "Cast" or "Use"
            tt:AddLine("Left-Click: " .. verb .. " " .. (act.label or ""), 0.45, 0.95, 0.55)
        end
    end
    tt:AddLine("Right-Click: Snooze  |  Ctrl+Right-Click: Ignore  |  Shift+Right-Click: Options", 0.72, 0.72, 0.72)
    tt:Show()
end

local function HideButtonTooltip(self)
    if _G.GameTooltip and _G.GameTooltip:IsOwned(self) then
        _G.GameTooltip:Hide()
    end
end

local function UpdateButtonCooldown(btn)
    local cd = btn and btn.cooldown
    if not cd then
        return
    end
    local entry = btn._entry
    local act = entry and entry.action
    if not act then
        if cd.Clear then
            cd:Clear()
        else
            cd:SetCooldown(0, 0)
        end
        return
    end
    local start, duration, enable
    local itemID = act.itemID
    if not itemID and act.kind == "macro" and type(act.macrotext) == "string" then
        itemID = tonumber(act.macrotext:match("item:(%d+)"))
    end
    if itemID then
        if C_Item and C_Item.GetItemCooldown then
            local ok, s, d, e = pcall(C_Item.GetItemCooldown, itemID)
            if ok then
                start, duration, enable = Fn.Num(s), Fn.Num(d), Fn.Num(e)
            end
        elseif _G.GetItemCooldown then
            local ok, s, d, e = pcall(_G.GetItemCooldown, itemID)
            if ok then
                start, duration, enable = Fn.Num(s), Fn.Num(d), Fn.Num(e)
            end
        end
    elseif act.kind == "spell" and act.spellID then
        if C_Spell and C_Spell.GetSpellCooldown then
            local ok, info = pcall(C_Spell.GetSpellCooldown, act.spellID)
            if ok and type(info) == "table" and not Fn.Hidden(info) then
                start = Fn.Num(info.startTime)
                duration = Fn.Num(info.duration)
                enable = Fn.Readable(info.isEnabled, "boolean") == false and 0 or 1
            end
        elseif _G.GetSpellCooldown then
            local ok, s, d, e = pcall(_G.GetSpellCooldown, act.spellID)
            if ok then
                start, duration, enable = Fn.Num(s), Fn.Num(d), Fn.Num(e)
            end
        end
    end
    if start and start > 0 and duration and duration > 0 and enable ~= 0 then
        cd:SetCooldown(start, duration)
    else
        if cd.Clear then
            cd:Clear()
        else
            cd:SetCooldown(0, 0)
        end
    end
end

function Display.UpdateCooldowns()
    for i = 1, #buttons do
        local btn = buttons[i]
        if btn and btn:IsShown() then
            UpdateButtonCooldown(btn)
        end
    end
end

local function AcquireButton(index)
    local btn = buttons[index]
    if btn then
        return btn
    end
    btn = CreateFrame("Button", "XiusBuffTrackerBtn" .. index, anchor, "SecureActionButtonTemplate")
    btn:RegisterForClicks("AnyDown", "AnyUp")

    local bg = btn:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0.05, 0.05, 0.07, 0.85)
    btn.bg = bg

    local icon = btn:CreateTexture(nil, "ARTWORK", nil, 0)
    icon:SetAllPoints()
    btn.icon = icon

    local cleanHl = btn:CreateTexture(nil, "HIGHLIGHT")
    cleanHl:SetPoint("TOPLEFT", btn, "TOPLEFT", 2, -2)
    cleanHl:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", -2, 2)
    cleanHl:SetColorTexture(1, 0.85, 0.35, 0.25)
    btn.cleanHighlight = cleanHl

    if HAS_BLIZZ_ART and btn.CreateMaskTexture and icon.AddMaskTexture then
        icon:SetTexCoord(0.04, 0.96, 0.04, 0.96)
        local mask = btn:CreateMaskTexture()
        mask:SetAtlas(MASK_ATLAS)
        mask:SetPoint("CENTER", icon, "CENTER", 0, 0)
        mask:SetSize(60, 60)
        icon:AddMaskTexture(mask)
        bg:AddMaskTexture(mask)
        btn.iconMask = mask
        btn._maskOn = true

        local frameArt = btn:CreateTexture(nil, "ARTWORK", nil, 7)
        frameArt:SetAtlas(FRAME_ATLAS)
        frameArt:SetPoint("TOPLEFT", btn, "TOPLEFT", 0, 0)
        frameArt:SetSize(43, 42)
        btn.frameArt = frameArt

        if HasAtlas(HOVER_ATLAS) then
            local hl = btn:CreateTexture(nil, "HIGHLIGHT")
            hl:SetAtlas(HOVER_ATLAS)
            hl:SetPoint("TOPLEFT", btn, "TOPLEFT", -2, 2)
            hl:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", 2, -2)
            btn.hoverArt = hl
        end
        btn._blizzArt = true
        cleanHl:Hide()
    else
        icon:SetPoint("TOPLEFT", btn, "TOPLEFT", 2, -2)
        icon:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", -2, 2)
        icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    end

    local glowHolder = CreateFrame("Frame", nil, btn)
    glowHolder:SetPoint("TOPLEFT", -2, 2)
    glowHolder:SetPoint("BOTTOMRIGHT", 2, -2)
    glowHolder:SetFrameLevel(btn:GetFrameLevel() + 3)

    local edges = {}
    local top = glowHolder:CreateTexture(nil, "OVERLAY")
    top:SetPoint("TOPLEFT")
    top:SetPoint("TOPRIGHT")
    top:SetHeight(2)
    edges[1] = top

    local bot = glowHolder:CreateTexture(nil, "OVERLAY")
    bot:SetPoint("BOTTOMLEFT")
    bot:SetPoint("BOTTOMRIGHT")
    bot:SetHeight(2)
    edges[2] = bot

    local left = glowHolder:CreateTexture(nil, "OVERLAY")
    left:SetPoint("TOPLEFT", 0, -2)
    left:SetPoint("BOTTOMLEFT", 0, 2)
    left:SetWidth(2)
    edges[3] = left

    local right = glowHolder:CreateTexture(nil, "OVERLAY")
    right:SetPoint("TOPRIGHT", 0, -2)
    right:SetPoint("BOTTOMRIGHT", 0, 2)
    right:SetWidth(2)
    edges[4] = right

    local ag = glowHolder:CreateAnimationGroup()
    ag:SetLooping("BOUNCE")
    local fade = ag:CreateAnimation("Alpha")
    fade:SetFromAlpha(0.95)
    fade:SetToAlpha(0.28)
    fade:SetDuration(0.75)
    fade:SetSmoothing("IN_OUT")
    glowHolder:Hide()

    btn.glowHolder = glowHolder
    btn.glowAnim = ag
    btn.edges = edges

    local cd = CreateFrame("Cooldown", "XiusBuffTrackerBtn" .. index .. "Cooldown", btn, "CooldownFrameTemplate")
    cd:SetAllPoints(icon)
    cd:SetFrameLevel(btn:GetFrameLevel() + 1)
    if cd.SetDrawEdge then
        cd:SetDrawEdge(true)
    end
    if cd.SetDrawSwipe then
        cd:SetDrawSwipe(true)
    end
    btn.cooldown = cd

    local textHost = CreateFrame("Frame", nil, btn)
    textHost:SetAllPoints(btn)
    textHost:SetFrameLevel(btn:GetFrameLevel() + 4)

    local center = textHost:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
    center:SetPoint("CENTER", 0, 0)
    center:SetShadowOffset(1, -1)
    center:SetJustifyH("CENTER")
    btn.centerText = center

    local stack = textHost:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
    stack:SetPoint("BOTTOMRIGHT", -4, 4)
    if stack.GetFont and stack.SetFont then
        local fPath, fSize = stack:GetFont()
        if fPath and fSize then
            pcall(stack.SetFont, stack, fPath, fSize, "OUTLINE")
        end
    end
    stack:SetShadowOffset(1, -1)
    btn.stackText = stack

    local label = textHost:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    label:SetPoint("TOP", btn, "BOTTOM", 0, -3)
    label:SetShadowOffset(1, -1)
    btn.labelText = label

    btn:SetScript("OnEnter", ShowButtonTooltip)
    btn:SetScript("OnLeave", HideButtonTooltip)
    btn:SetScript("PostClick", function(self, mouseButton, down)
        if down then
            return
        end
        local ent = self._entry
        if mouseButton == "LeftButton" then
            local act = ent and ent.action
            if act and act.kind == "callback" and type(act.onClick) == "function" then
                if InLockdown() then
                    Fn.Print("Spell Upgrade opens after combat.")
                    return
                end
                pcall(act.onClick)
            end
            return
        end
        if mouseButton ~= "RightButton" then
            return
        end
        if _G.IsShiftKeyDown and _G.IsShiftKeyDown() then
            if ns.Options.Open then
                ns.Options.Open()
            end
            return
        end
        if _G.IsControlKeyDown and _G.IsControlKeyDown() then
            if ent and ent.key and Fn.IgnoreBuff then
                Fn.IgnoreBuff(ent)
            end
            return
        end
        if Fn.DB().rightClickSnooze == false then
            return
        end
        if ent and ent.key and ns.Engine.Snooze then
            ns.Engine.Snooze(ent.key)
        end
    end)

    btn:Hide()
    buttons[index] = btn
    return btn
end

local function ArmButton(btn, entry, clickable)
    local act = clickable and entry and entry.action or nil
    local rightOwn = Fn.DB().rightClickSnooze == false
    if not act or act.kind == "callback" then
        btn:SetAttribute("type", "")
        btn:SetAttribute("type1", "")
        btn:SetAttribute("type2", "")
        btn:SetAttribute("spell", nil)
        btn:SetAttribute("item", nil)
        btn:SetAttribute("macrotext", nil)
        btn:SetAttribute("unit", nil)
        return
    end
    if act.kind == "spell" and act.spellID then
        local spellName = Fn.SpellName(act.spellID)
        btn:SetAttribute("type", "spell")
        btn:SetAttribute("type1", "spell")
        btn:SetAttribute("type2", rightOwn and "spell" or "")
        btn:SetAttribute("spell", spellName or act.spellID)
        btn:SetAttribute("item", nil)
        btn:SetAttribute("macrotext", nil)
        btn:SetAttribute("unit", act.unit or nil)
    elseif act.kind == "item" and act.itemID then
        btn:SetAttribute("type", "item")
        btn:SetAttribute("type1", "item")
        btn:SetAttribute("type2", rightOwn and "item" or "")
        btn:SetAttribute("item", "item:" .. act.itemID)
        btn:SetAttribute("spell", nil)
        btn:SetAttribute("macrotext", nil)
        btn:SetAttribute("unit", act.unit or nil)
    elseif act.kind == "macro" and act.macrotext then
        btn:SetAttribute("type", "macro")
        btn:SetAttribute("type1", "macro")
        btn:SetAttribute("type2", rightOwn and "macro" or "")
        btn:SetAttribute("macrotext", act.macrotext)
        btn:SetAttribute("spell", nil)
        btn:SetAttribute("item", nil)
        btn:SetAttribute("unit", nil)
    end
end

local function UpdateCountdowns()
    local now = GetTime and GetTime() or 0
    local anyExpiring = false
    for i = 1, #buttons do
        local btn = buttons[i]
        local ent = btn and btn:IsShown() and btn:GetAlpha() > 0.05 and btn._entry
        if ent and ent.expiresAt then
            local rem = ent.expiresAt - now
            if rem > 0 then
                anyExpiring = true
                btn.centerText:SetText(FormatRemaining(rem))
                btn.centerText:SetTextColor(1, 0.85, 0.25)
            else
                btn.centerText:SetText("")
                if ns.Engine.Refresh then
                    ns.Engine.Refresh(false)
                end
            end
        end
    end
    if not anyExpiring and countdownFrame then
        countdownFrame:Hide()
    end
end

function Display.Render(list)
    if not anchor then
        return
    end
    local db = Fn.DB()
    local targetAlpha = max(0.25, min(1, (Fn.Num(db.iconAlpha) or 100) / 100))

    -- During combat lockdown we cannot Show/Hide or SetAttribute on secure buttons,
    -- but we CAN fade out resolved reminders immediately via SetAlpha(0) and update
    -- live timers/counts so refreshed buffs never stay stuck on screen.
    if InLockdown() then
        pendingList = list
        local activeByKey = {}
        if type(list) == "table" then
            for i = 1, #list do
                local ent = list[i]
                if ent and ent.key then
                    activeByKey[ent.key] = ent
                end
            end
        end
        local anyExpiring = false
        for i = 1, #buttons do
            local btn = buttons[i]
            if btn and btn:IsShown() then
                local cur = btn._entry
                local updated = cur and cur.key and activeByKey[cur.key] or nil
                if not updated then
                    btn:SetAlpha(0)
                    SetGlowStyle(btn, 0.58, 0.45, 0.24, false)
                else
                    btn._entry = updated
                    btn:SetAlpha(targetAlpha)
                    if db.showTimers ~= false and updated.expiresAt then
                        anyExpiring = true
                        local rem = max(0, updated.expiresAt - (GetTime and GetTime() or 0))
                        btn.centerText:SetText(FormatRemaining(rem))
                    elseif db.showTimers ~= false and updated.countText then
                        btn.centerText:SetText(updated.countText)
                    else
                        btn.centerText:SetText("")
                    end
                    UpdateButtonCooldown(btn)
                end
            end
        end
        if countdownFrame then
            countdownFrame:SetShown(anyExpiring)
        end
        return
    end
    pendingList = nil

    local count = type(list) == "table" and #list or 0
    sealSlot = count
    Display.RenderSeal(nil)
    local size = Fn.Num(db.iconSize) or 42
    local gap = Fn.Num(db.spacing) or 6
    local perRow = max(1, Fn.Num(db.maxPerRow) or 8)
    local layout = db.layout or "CENTER"
    local labelPad = db.showLabels and 14 or 0
    local hasExpiring = false

    local cols = layout == "VERTICAL" and 1 or min(max(1, count), perRow)
    local rows = layout == "VERTICAL" and max(1, count) or max(1, ceil(max(1, count) / perRow))
    local totalW = cols * size + max(0, cols - 1) * gap
    local totalH = rows * (size + labelPad) + max(0, rows - 1) * gap
    anchor:SetSize(max(size, totalW), max(size + labelPad, totalH))

    for i = 1, count do
        local ent = list[i]
        local btn = AcquireButton(i)
        btn._entry = ent
        btn:SetSize(size, size)
        btn:SetAlpha(max(0.25, min(1, (Fn.Num(db.iconAlpha) or 100) / 100)))
        ApplyIconStyle(btn, db.iconStyle ~= "clean", size)
        if btn.glowHolder then
            btn.glowHolder:ClearAllPoints()
            btn.glowHolder:SetPoint("TOPLEFT", btn, "TOPLEFT", -2, 2)
            btn.glowHolder:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", 2, -2)
        end
        btn:ClearAllPoints()

        local col, row
        if layout == "VERTICAL" then
            col = 0
            row = i - 1
        else
            col = (i - 1) % perRow
            row = floor((i - 1) / perRow)
        end
        local rowCols = layout == "VERTICAL" and 1 or min(perRow, count - row * perRow)
        local rowW = rowCols * size + max(0, rowCols - 1) * gap
        local startX = (layout == "CENTER") and floor((totalW - rowW) * 0.5) or 0
        local x = startX + col * (size + gap)
        local y = -(row * (size + labelPad + gap))
        btn:SetPoint("TOPLEFT", anchor, "TOPLEFT", x, y)

        btn.icon:SetTexture(ent.icon or 134400)
        if type(ent.iconTint) == "table" then
            btn.icon:SetVertexColor(ent.iconTint[1] or 1, ent.iconTint[2] or 1, ent.iconTint[3] or 1, 1)
        else
            btn.icon:SetVertexColor(1, 1, 1, 1)
        end
        if ent.state == "upgrade" then
            SetGlowStyle(btn, 0.30, 0.92, 0.42, db.glowMissing ~= false)
        elseif ent.state == "expiring" then
            local c = GLOW_COLORS[db.expiringGlowColor or "amber"] or GLOW_COLORS.amber
            SetGlowStyle(btn, c[1], c[2], c[3], db.glowExpiring ~= false)
        else
            local c = GLOW_COLORS[db.missingGlowColor or "gold"] or GLOW_COLORS.gold
            SetGlowStyle(btn, c[1], c[2], c[3], db.glowMissing ~= false)
        end

        if db.showTimers ~= false and ent.expiresAt then
            hasExpiring = true
            local rem = max(0, ent.expiresAt - (GetTime and GetTime() or 0))
            btn.centerText:SetText(FormatRemaining(rem))
            btn.centerText:SetTextColor(1, 0.85, 0.25)
        elseif db.showTimers ~= false and ent.countText then
            btn.centerText:SetText(ent.countText)
            btn.centerText:SetTextColor(1, 0.96, 0.85)
        else
            btn.centerText:SetText("")
        end

        if db.showStackCount and ent.stackCount and ent.stackCount > 0 then
            btn.stackText:SetText(tostring(ent.stackCount))
        else
            btn.stackText:SetText("")
        end

        if db.showLabels and ent.label then
            btn.labelText:SetText(ent.label)
            btn.labelText:Show()
        else
            btn.labelText:Hide()
        end

        ArmButton(btn, ent, db.clickable ~= false)
        UpdateButtonCooldown(btn)
        btn:Show()
    end

    for i = count + 1, #buttons do
        local btn = buttons[i]
        btn._entry = nil
        SetGlowStyle(btn, 0.58, 0.45, 0.24, false)
        ArmButton(btn, nil, false)
        btn:Hide()
    end

    if countdownFrame then
        countdownFrame:SetShown(hasExpiring)
    end
end

function Display.OnLeaveCombat()
    if pendingList then
        Display.Render(pendingList)
    end
end

function Display.SyncCooldownEvents(active)
    local frame = Display.cdEvents
    if not frame then
        return
    end
    if active then
        pcall(frame.RegisterEvent, frame, "BAG_UPDATE_COOLDOWN")
        pcall(frame.RegisterEvent, frame, "SPELL_UPDATE_COOLDOWN")
        return
    end
    if frame.UnregisterAllEvents then
        frame:UnregisterAllEvents()
    else
        pcall(frame.UnregisterEvent, frame, "BAG_UPDATE_COOLDOWN")
        pcall(frame.UnregisterEvent, frame, "SPELL_UPDATE_COOLDOWN")
    end
end

function Display.OnLoaded()
    if anchor then
        return
    end
    anchor = CreateFrame("Frame", "XiusBuffTrackerAnchor", UIParent)
    anchor:SetSize(200, 56)
    anchor:SetClampedToScreen(true)
    anchor:SetMovable(true)
    anchor:EnableMouse(false)
    anchor:SetScript("OnDragStart", function(self)
        if not moverUnlocked or InLockdown() then
            return
        end
        self:StartMoving()
    end)
    anchor:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        SavePosition()
    end)

    -- A separate, non-secure child of UIParent can update during lockdown.
    sealFrame = CreateFrame("Frame", nil, UIParent)
    sealFrame:SetFrameStrata(anchor:GetFrameStrata())
    sealFrame.icon = sealFrame:CreateTexture(nil, "ARTWORK")
    sealFrame.icon:SetAllPoints()
    sealFrame.label = sealFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    sealFrame.label:SetPoint("TOP", sealFrame, "BOTTOM", 0, -3)
    sealFrame.label:SetText("SEAL")
    sealFrame.label:SetShadowOffset(1, -1)
    sealFrame:Hide()
    Display.RenderSeal(nil)

    moverPlate = CreateFrame("Frame", nil, anchor)
    moverPlate:SetPoint("TOPLEFT", anchor, "TOPLEFT", -6, 18)
    moverPlate:SetPoint("BOTTOMRIGHT", anchor, "BOTTOMRIGHT", 6, -6)
    moverPlate:SetFrameLevel(anchor:GetFrameLevel() + 10)
    moverPlate:EnableMouse(true)
    moverPlate:RegisterForDrag("LeftButton")
    moverPlate:SetScript("OnDragStart", function()
        if not moverUnlocked or InLockdown() then
            return
        end
        anchor:StartMoving()
    end)
    moverPlate:SetScript("OnDragStop", function()
        anchor:StopMovingOrSizing()
        SavePosition()
    end)

    local mbg = moverPlate:CreateTexture(nil, "BACKGROUND")
    mbg:SetAllPoints()
    mbg:SetColorTexture(0.06, 0.05, 0.04, 0.72)

    local mbTop = moverPlate:CreateTexture(nil, "BORDER")
    mbTop:SetPoint("TOPLEFT"); mbTop:SetPoint("TOPRIGHT"); mbTop:SetHeight(1)
    mbTop:SetColorTexture(0.95, 0.78, 0.28, 0.95)
    local mbBot = moverPlate:CreateTexture(nil, "BORDER")
    mbBot:SetPoint("BOTTOMLEFT"); mbBot:SetPoint("BOTTOMRIGHT"); mbBot:SetHeight(1)
    mbBot:SetColorTexture(0.95, 0.78, 0.28, 0.95)
    local mbL = moverPlate:CreateTexture(nil, "BORDER")
    mbL:SetPoint("TOPLEFT"); mbL:SetPoint("BOTTOMLEFT"); mbL:SetWidth(1)
    mbL:SetColorTexture(0.95, 0.78, 0.28, 0.95)
    local mbR = moverPlate:CreateTexture(nil, "BORDER")
    mbR:SetPoint("TOPRIGHT"); mbR:SetPoint("BOTTOMRIGHT"); mbR:SetWidth(1)
    mbR:SetColorTexture(0.95, 0.78, 0.28, 0.95)

    local mTitle = moverPlate:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    mTitle:SetPoint("TOP", moverPlate, "TOP", 0, -3)
    mTitle:SetText("Buff Tracker — Drag to Move")
    mTitle:SetShadowOffset(1, -1)
    moverPlate:Hide()

    ApplyPosition()

    countdownFrame = CreateFrame("Frame")
    countdownFrame:Hide()
    countdownFrame:SetScript("OnUpdate", function(_, elapsed)
        countdownAcc = countdownAcc + (elapsed or 0)
        if countdownAcc >= 1.0 then
            countdownAcc = 0
            UpdateCountdowns()
        end
    end)

    Display.cdEvents = CreateFrame("Frame")
    Display.cdEvents:SetScript("OnEvent", function()
        Display.UpdateCooldowns()
    end)
    Display.SyncCooldownEvents(true)

    Display.RegisterMover()
end

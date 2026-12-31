--[[
    Action-bar scanner and spell-rank database.
    Keeps pools and bar maps on ns.Scan so this file stays under 75 locals.
]]

local addonName, FBT = ...
FBT.SpellUpgrade = FBT.SpellUpgrade or {}
local NS = FBT.SpellUpgrade

if NS.disabled then
    return
end

local pairs = pairs
local type = type
local tostring = tostring
local tonumber = tonumber
local pcall = pcall
local next = next
local sort = table.sort
local find = string.find
local lower = string.lower
local match = string.match
local wipe = wipe or function(t)
    for k in pairs(t) do
        t[k] = nil
    end
    return t
end

local GetActionInfo = GetActionInfo
local GetTime = GetTime

local IsSecret = NS.IsSecret
local PlainNumber = NS.PlainNumber
local PlainString = NS.PlainString

local S = NS.Scan or {}
NS.Scan = S

S.PLAYER_BANK = (Enum and Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Player) or 0
S.QUESTION = "Interface\\Icons\\INV_Misc_QuestionMark"
S.spellCache = S.spellCache or {}
S.levelCache = S.levelCache or {}
S.rowPool = S.rowPool or {}
S.candidatePool = S.candidatePool or {}
S.previousSlots = S.previousSlots or {}
S.oldPickedSlots = S.oldPickedSlots or {}
S.slotLabelMap = S.slotLabelMap or {}
S.upgradeBySlot = S.upgradeBySlot or {}
S.overlayFramePool = S.overlayFramePool or {}
S.overlayListPool = S.overlayListPool or {}
S.professionsResolved = S.professionsResolved or false

S.PROFESSIONS = S.PROFESSIONS or {
    Alchemy = true, Blacksmithing = true, Enchanting = true, Engineering = true,
    Herbalism = true, Inscription = true, Jewelcrafting = true, Leatherworking = true,
    Mining = true, Skinning = true, Tailoring = true, Cooking = true,
    ["First Aid"] = true, Fishing = true, Archaeology = true,
}

S.PROFESSION_IDS = S.PROFESSION_IDS or {
    2259, 2018, 7411, 4036, 2366, 45357, 25229, 2108,
    2575, 8613, 3908, 2550, 3273, 7620, 78670,
}

S.BINDING_BY_SLOT = S.BINDING_BY_SLOT or {}
S.FALLBACK_SLOT_LABEL = S.FALLBACK_SLOT_LABEL or {}
do
    local bind = S.BINDING_BY_SLOT
    local label = S.FALLBACK_SLOT_LABEL
    if not bind[1] then
        for i = 1, 12 do
            bind[i] = "ACTIONBUTTON" .. i
            label[i] = "Main Bar #" .. i
        end
        for i = 13, 24 do
            bind[i] = "MULTIACTIONBAR5BUTTON" .. (i - 12)
            label[i] = "Bar 5 #" .. (i - 12)
        end
        for i = 25, 36 do
            bind[i] = "MULTIACTIONBAR3BUTTON" .. (i - 24)
            label[i] = "Bar 3 #" .. (i - 24)
        end
        for i = 37, 48 do
            bind[i] = "MULTIACTIONBAR4BUTTON" .. (i - 36)
            label[i] = "Bar 4 #" .. (i - 36)
        end
        for i = 49, 60 do
            bind[i] = "MULTIACTIONBAR2BUTTON" .. (i - 48)
            label[i] = "Bar 2 #" .. (i - 48)
        end
        for i = 61, 72 do
            bind[i] = "MULTIACTIONBAR1BUTTON" .. (i - 60)
            label[i] = "Bar 1 #" .. (i - 60)
        end
        for i = 73, 120 do
            label[i] = "Action slot " .. i
        end
        for i = 181, 240 do
            label[i] = "Gamepad slot " .. i
        end
    end
end

S.STANDARD_RANGES = { 1, 120, 145, 180 }
S.GAMEPAD_RANGES = { 1, 240 }
S.SPELL_TOOLTIP_TYPE = Enum and Enum.TooltipDataType and Enum.TooltipDataType.Spell

local function ActiveSlotRanges()
    local getCVar = _G.GetCVar
    if type(getCVar) == "function" then
        local ok, val = pcall(getCVar, "GamePadEnable")
        if ok and PlainString(val) == "1" then
            return S.GAMEPAD_RANGES
        end
    end
    return S.STANDARD_RANGES
end

-- Resolve the true spell rank cast by an action slot on WoW Forever 1.60.1
-- (GetActionInfo can report Rank 1 while C_TooltipInfo.GetAction reports the
-- actual placed rank). Guarded against secret values.
local function ResolveSlotSpellID(slot, rawSpellID)
    local tooltip
    if C_TooltipInfo and C_TooltipInfo.GetAction then
        local ok, tip = pcall(C_TooltipInfo.GetAction, slot)
        if ok and IsSecret(tip) then
            return rawSpellID, nil, true
        end
        if ok and type(tip) == "table" and not IsSecret(tip) then
            ---@type any
            local tipData = tip
            tooltip = tipData
            local tid = PlainNumber(tipData.id)
            local ttype = PlainNumber(tipData.type)
            if tid and tid > 0 and (S.SPELL_TOOLTIP_TYPE == nil or ttype == S.SPELL_TOOLTIP_TYPE) then
                return tid, tipData
            end
        end
    end
    local overrideID
    if C_Spell and C_Spell.GetOverrideSpell then
        local ok, v = pcall(C_Spell.GetOverrideSpell, rawSpellID)
        overrideID = ok and PlainNumber(v) or nil
    end
    if not overrideID and _G.FindSpellOverrideByID then
        local ok, v = pcall(_G.FindSpellOverrideByID, rawSpellID)
        overrideID = ok and PlainNumber(v) or nil
    end
    if overrideID and overrideID > 0 then
        return overrideID, tooltip
    end
    return rawSpellID, tooltip
end

-- The first tooltip line carries the rank at the right, even when its spell ID
-- is the base ID. Only interpret text matching the spellbook's rank label.
local function TooltipRank(tip, bestRank)
    if not tip then return nil, false end
    local lines = tip.lines
    if IsSecret(lines) then return nil, true end
    if type(lines) ~= "table" then return nil, false end
    local line = lines[1]
    if IsSecret(line) then return nil, true end
    if type(line) ~= "table" then return nil, false end
    local text = line.rightText
    if IsSecret(text) then return nil, true end
    text = PlainString(text)
    bestRank = PlainString(bestRank)
    if not text or text == "" or not bestRank then return nil, false end
    local number = tonumber(match(text, "(%d+)"))
    if number and text:gsub("%d+", "") == bestRank:gsub("%d+", "") then
        return number, false, text
    end
    return nil, false
end

S.BAR_GROUPS = S.BAR_GROUPS or {
    { prefix = "ActionButton", label = "Main Bar", buttons = {}, slotLabels = {} },
    { prefix = "MultiBarBottomLeftButton", label = "Bottom Left", buttons = {}, slotLabels = {} },
    { prefix = "MultiBarBottomRightButton", label = "Bottom Right", buttons = {}, slotLabels = {} },
    { prefix = "MultiBarRightButton", label = "Right Bar", buttons = {}, slotLabels = {} },
    { prefix = "MultiBarLeftButton", label = "Right Bar 2", buttons = {}, slotLabels = {} },
    { prefix = "MultiBar5Button", label = "Bar 5", buttons = {}, slotLabels = {} },
    { prefix = "MultiBar6Button", label = "Bar 6", buttons = {}, slotLabels = {} },
    { prefix = "MultiBar7Button", label = "Bar 7", buttons = {}, slotLabels = {} },
    { prefix = "BonusActionButton", label = "Stance / Form Bar", buttons = {}, slotLabels = {} },
}
do
    local groups = S.BAR_GROUPS
    for g = 1, #groups do
        local group = groups[g]
        if not group.buttons[1] then
            local count = group.count or 12
            for i = 1, count do
                group.buttons[i] = group.prefix .. i
                group.slotLabels[i] = group.label .. " #" .. i
            end
        end
    end
end

NS.rows = NS.rows or {}
NS.picked = NS.picked or {}
NS.highest = NS.highest or {}
NS.overlaysByButton = NS.overlaysByButton or {}
NS.overlaySlotMap = NS.overlaySlotMap or {}
NS.scanQueued = NS.scanQueued or false
NS.scanToken = NS.scanToken or 0
NS.pendingScan = NS.pendingScan or false
if NS.highestDirty == nil then
    NS.highestDirty = true
end
if NS.barsDirty == nil then
    NS.barsDirty = true
end

local function InFight()
    local gate = NS.combat
    if gate and gate.InCombat then
        return gate:InCombat()
    end
    if InCombatLockdown then
        local ok, locked = pcall(InCombatLockdown)
        if not ok or IsSecret(locked) then
            return true
        end
        return locked and true or false
    end
    return false
end

local function TextureOk(texture)
    if IsSecret(texture) then
        return nil
    end
    if type(texture) == "number" then
        return texture > 0 and texture or nil
    end
    if type(texture) == "string" and texture ~= "" then
        return texture
    end
    return nil
end

local function RankNumber(text)
    text = PlainString(text)
    if not text or text == "" then
        return nil
    end
    return tonumber(match(text, "(%d+)"))
end

S.RankNumber = RankNumber

function NS.SpellInfo(spellID)
    spellID = PlainNumber(spellID)
    if not spellID then
        return nil, nil, "", nil
    end
    local cached = S.spellCache[spellID]
    if cached and cached.name then
        if cached.rank == "" and C_Spell and C_Spell.GetSpellSubtext then
            local ok, subtext = pcall(C_Spell.GetSpellSubtext, spellID)
            local resolved = ok and PlainString(subtext) or nil
            if resolved and resolved ~= "" then
                cached.rank = resolved
                cached.rankNum = RankNumber(resolved)
            end
        end
        return cached.name, cached.icon, cached.rank, cached.rankNum
    end
    local name, icon, rank
    if NS.spellCache and NS.spellCache.GetSpell then
        local coreRow = NS.spellCache:GetSpell(spellID)
        if not IsSecret(coreRow) and type(coreRow) == "table" then
            name = PlainString(coreRow.name)
            icon = TextureOk(coreRow.iconID)
            rank = PlainString(coreRow.subName)
        end
    end
    if not name and C_Spell and C_Spell.GetSpellInfo then
        local ok, info = pcall(C_Spell.GetSpellInfo, spellID)
        if ok and not IsSecret(info) and type(info) == "table" then
            name = PlainString(info.name)
            icon = TextureOk(info.iconID) or TextureOk(info.originalIconID)
        end
    end
    if not name and C_Spell and C_Spell.GetSpellName then
        local ok, spellName = pcall(C_Spell.GetSpellName, spellID)
        if ok then
            name = PlainString(spellName)
        end
    end
    if (not rank or rank == "") and C_Spell and C_Spell.GetSpellSubtext then
        local ok, subtext = pcall(C_Spell.GetSpellSubtext, spellID)
        if ok then
            rank = PlainString(subtext)
        end
    end
    if (not rank or rank == "") and GetSpellSubtext then
        local ok, subtext = pcall(GetSpellSubtext, spellID)
        if ok then
            rank = PlainString(subtext)
        end
    end
    if C_Spell and C_Spell.GetSpellTexture and not icon then
        local packed = { pcall(C_Spell.GetSpellTexture, spellID) }
        if packed[1] then
            icon = TextureOk(packed[2]) or TextureOk(packed[3]) or TextureOk(packed[4])
        end
    end
    rank = rank or ""
    local rankNum = RankNumber(rank)
    if name and icon then
        S.spellCache[spellID] = {
            name = name,
            icon = icon,
            rank = rank,
            rankNum = rankNum,
        }
    end
    return name, icon, rank, rankNum
end

function NS.SpellLink(spellID)
    spellID = PlainNumber(spellID)
    if not spellID then
        return "a spell"
    end
    if C_Spell and C_Spell.GetSpellLink then
        local ok, link = pcall(C_Spell.GetSpellLink, spellID)
        link = ok and PlainString(link) or nil
        if link and link ~= "" then
            return link
        end
    end
    local name = NS.SpellInfo(spellID)
    if name then
        return "|Hspell:" .. spellID .. "|h[" .. name .. "]|h"
    end
    return "Spell " .. spellID
end

function NS.LearnedLevel(spellID)
    spellID = PlainNumber(spellID)
    if not spellID then
        return nil
    end
    local cached = S.levelCache[spellID]
    if cached ~= nil then
        return cached > 0 and cached or nil
    end
    if C_Spell and C_Spell.GetSpellLevelLearned then
        local ok, level = pcall(C_Spell.GetSpellLevelLearned, spellID)
        level = ok and PlainNumber(level) or nil
        if level and level > 0 then
            S.levelCache[spellID] = level
            return level
        end
    elseif GetSpellLevelLearned then
        local ok, level = pcall(GetSpellLevelLearned, spellID)
        level = ok and PlainNumber(level) or nil
        if level and level > 0 then
            S.levelCache[spellID] = level
            return level
        end
    end
    return nil
end

local function RefreshProfessionNames()
    if S.professionsResolved then
        return
    end
    local allFound = true
    local ids = S.PROFESSION_IDS
    for i = 1, #ids do
        local name = NS.SpellInfo(ids[i])
        if name then
            S.PROFESSIONS[name] = true
        else
            allFound = false
        end
    end
    if allFound then
        S.professionsResolved = true
    end
end

function NS.IsProfession(name)
    return name ~= nil and S.PROFESSIONS[name] == true
end

local function SpellItem(info)
    if not info then
        return false
    end
    local kind = info.itemType
    if Enum and Enum.SpellBookItemType and kind == Enum.SpellBookItemType.Spell then
        return true
    end
    return kind == "SPELL" or kind == 1
end

local function IsPassiveSpellID(spellID)
    if not spellID then
        return false
    end
    if C_Spell and C_Spell.IsSpellPassive then
        local ok, passive = pcall(C_Spell.IsSpellPassive, spellID)
        if ok and not IsSecret(passive) then
            return passive and true or false
        end
    end
    return false
end

local function ReadBookSlot(index)
    if not (C_SpellBook and C_SpellBook.GetSpellBookItemInfo) then
        return nil
    end
    local ok, info = pcall(C_SpellBook.GetSpellBookItemInfo, index, S.PLAYER_BANK)
    if not ok or IsSecret(info) or not SpellItem(info) then
        return nil
    end
    if not IsSecret(info.isPassive) and info.isPassive then
        return nil
    end
    local spellID = PlainNumber(info.spellID) or PlainNumber(info.actionID)
    if not spellID or IsPassiveSpellID(spellID) then
        return nil
    end
    local actionID = PlainNumber(info.actionID) or spellID
    local name = PlainString(info.name)
    local rank = PlainString(info.subName)
    if (not name or not rank or rank == "") and C_SpellBook.GetSpellBookItemName then
        local okName, bookName, bookRank = pcall(C_SpellBook.GetSpellBookItemName, index, S.PLAYER_BANK)
        if okName then
            name = name or PlainString(bookName)
            if not rank or rank == "" then
                rank = PlainString(bookRank)
            end
        end
    end
    if spellID and not name then
        name = NS.SpellInfo(spellID)
    end
    if name and spellID then
        return spellID, actionID or spellID, name, rank or ""
    end
    return nil
end

function NS.VisitSpellBook(visitor)
    if C_SpellBook and C_SpellBook.GetNumSpellBookSkillLines and C_SpellBook.GetSpellBookSkillLineInfo then
        local okTabs, rawTabs = pcall(C_SpellBook.GetNumSpellBookSkillLines)
        local tabs = (okTabs and PlainNumber(rawTabs)) or 0
        if tabs > 0 then
            for tab = 1, tabs do
                local okLine, line = pcall(C_SpellBook.GetSpellBookSkillLineInfo, tab)
                if okLine and not IsSecret(line) and type(line) == "table" then
                    local offSpecID = PlainNumber(line.offSpecID)
                    local lineName = PlainString(line.name)
                    local isRacial = lineName and find(lower(lineName), "racial", 1, true)
                    if (offSpecID == nil or offSpecID == 0) and not isRacial and not line.isOffSpec then
                        local offset = PlainNumber(line.itemIndexOffset) or 0
                        local count = PlainNumber(line.numSpellBookItems) or 0
                        for index = offset + 1, offset + count do
                            if visitor(index) then
                                return
                            end
                        end
                    end
                end
            end
            return
        end
    end
    local empty = 0
    for index = 1, 1500 do
        if visitor(index) then
            return
        end
        local found = false
        if C_SpellBook and C_SpellBook.GetSpellBookItemInfo then
            local ok, info = pcall(C_SpellBook.GetSpellBookItemInfo, index, S.PLAYER_BANK)
            found = ok and info ~= nil
        end
        empty = found and 0 or (empty + 1)
        if index > 300 and empty > 150 then
            break
        end
    end
end

local function IsBetterRank(candidate, previous)
    if not previous then
        return true
    end
    local cRank = candidate.rankNum
    local pRank = previous.rankNum
    if cRank and pRank then
        if cRank ~= pRank then
            return cRank > pRank
        end
    elseif cRank and not pRank then
        return true
    elseif pRank and not cRank then
        return false
    end
    local cLevel = candidate.level
    local pLevel = previous.level
    if cLevel and pLevel then
        if cLevel ~= pLevel then
            return cLevel > pLevel
        end
    elseif cLevel and not pLevel then
        return true
    elseif pLevel and not cLevel then
        return false
    end
    return (candidate.spellID or 0) > (previous.spellID or 0)
end

local function AcquireCandidate()
    local pool = S.candidatePool
    local candidate = pool[#pool]
    if candidate then
        pool[#pool] = nil
        return candidate
    end
    return {}
end

local function ReleaseCandidate(candidate)
    if candidate then
        S.candidatePool[#S.candidatePool + 1] = candidate
    end
end

local function IsGenuineUpgrade(actionID, currentRankNum, best)
    if not best or not best.spellID then
        return false
    end
    local bestRankNum = best.rankNum or RankNumber(best.rank)
    if currentRankNum and bestRankNum then
        return bestRankNum > currentRankNum
    end
    local curLevel = NS.LearnedLevel(actionID)
    local bestLevel = best.level
    if not currentRankNum then return false end
    if currentRankNum and not bestRankNum then
        return false
    end
    return (bestLevel and curLevel and bestLevel > curLevel) and true or false
end

function NS.BuildHighest()
    RefreshProfessionNames()
    local highest = NS.highest or {}
    for name, entry in pairs(highest) do
        ReleaseCandidate(entry)
        highest[name] = nil
    end

    local function consider(index, spellID, actionID, name, rank)
        if not spellID or not name or NS.IsProfession(name) then
            return
        end
        local currentNum
        if not rank or rank == "" then
            local _, _, spellRank, cachedNum = NS.SpellInfo(spellID)
            rank = spellRank or ""
            currentNum = cachedNum
        else
            currentNum = RankNumber(rank)
        end
        local candidate = AcquireCandidate()
        candidate.index = index
        candidate.spellID = spellID
        candidate.actionID = actionID or spellID
        candidate.name = name
        candidate.rank = rank or ""
        candidate.rankNum = currentNum
        candidate.level = NS.LearnedLevel(spellID)
        local previous = highest[name]
        if IsBetterRank(candidate, previous) then
            if previous then
                ReleaseCandidate(previous)
            end
            highest[name] = candidate
        else
            ReleaseCandidate(candidate)
        end
    end

    -- Prefer XiusCore's shared SpellCache (single debounced spellbook scan) when populated.
    local usedCache = false
    local sc = NS.spellCache
    if sc and type(sc) == "table" and sc.Get then
        local okSnap, snap = pcall(sc.Get, sc)
        if okSnap and type(snap) == "table" and type(snap.spells) == "table" and (snap.count or #snap.spells) > 0 then
            usedCache = true
            local list = snap.spells
            local total = snap.count or #list
            for i = 1, total do
                local row = list[i]
                if type(row) == "table" and row.spellID and row.name and not IsPassiveSpellID(row.spellID) then
                    consider(nil, row.spellID, row.spellID, row.name, row.subName)
                end
            end
        end
    end

    if not usedCache then
        NS.VisitSpellBook(function(index)
            local spellID, actionID, name, rank = ReadBookSlot(index)
            if spellID and name then
                consider(index, spellID, actionID, name, rank)
            end
            return false
        end)
    end
    NS.highest = highest
    NS.highestDirty = false
    return highest
end

local function ButtonSlot(button)
    if not button then
        return nil
    end
    if ActionButton_GetPagedID then
        local ok, value = pcall(ActionButton_GetPagedID, button)
        value = ok and PlainNumber(value) or nil
        if value then
            return value
        end
    end
    local rawAction = PlainNumber(button.action)
    if rawAction then
        return rawAction
    end
    if not InFight() and button.GetAttribute then
        local okAttr, value = pcall(button.GetAttribute, button, "action")
        value = okAttr and PlainNumber(value) or nil
        if value then
            return value
        end
    end
    return nil
end

local function ReleaseOverlaySlotLists()
    for slot, list in pairs(NS.overlaySlotMap) do
        wipe(list)
        S.overlayListPool[#S.overlayListPool + 1] = list
        NS.overlaySlotMap[slot] = nil
    end
end

local function RebuildSlotLabelMap()
    wipe(S.slotLabelMap)
    ReleaseOverlaySlotLists()
    local groups = S.BAR_GROUPS
    for g = 1, #groups do
        local group = groups[g]
        local names = group.buttons
        local labels = group.slotLabels
        local count = group.count or 12
        for i = 1, count do
            local button = _G[names[i]]
            if button then
                local slot = ButtonSlot(button)
                if slot then
                    if not S.slotLabelMap[slot] then
                        S.slotLabelMap[slot] = labels[i] .. "  |  Slot " .. slot
                    end
                    local list = NS.overlaySlotMap[slot]
                    if not list then
                        list = S.overlayListPool[#S.overlayListPool]
                        if list then
                            S.overlayListPool[#S.overlayListPool] = nil
                        else
                            list = {}
                        end
                        NS.overlaySlotMap[slot] = list
                    end
                    list[#list + 1] = button
                end
            end
        end
    end
end

local function AcquireOverlayFrame()
    local pool = S.overlayFramePool
    local frame = pool[#pool]
    if frame then
        pool[#pool] = nil
        return frame
    end
    frame = CreateFrame("Frame", nil, UIParent)
    frame:SetSize(26, 12)
    frame:SetFrameStrata("HIGH")
    frame:SetFrameLevel(500)
    local tex = frame:CreateTexture(nil, "OVERLAY")
    tex:SetSize(10, 10)
    tex:SetPoint("LEFT", frame, "LEFT", 0, 0)
    if C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo("bags-greenarrow") then
        tex:SetAtlas("bags-greenarrow", false)
        tex:SetVertexColor(0.25, 1.0, 0.25, 1)
    else
        tex:SetTexture("Interface\\Buttons\\Arrow-Up-Up")
        tex:SetTexCoord(0.15, 0.85, 0.15, 0.85)
        tex:SetVertexColor(0.2, 1.0, 0.2, 1)
    end
    frame.tex = tex
    local fs = frame:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
    local fontPath = fs:GetFont() or STANDARD_TEXT_FONT
    if fontPath then
        fs:SetFont(fontPath, 9, "OUTLINE")
    end
    fs:SetPoint("LEFT", tex, "RIGHT", 1, 0)
    fs:SetJustifyH("LEFT")
    fs:SetTextColor(0.35, 1.0, 0.35, 1)
    fs:SetShadowOffset(1, -1)
    fs:SetShadowColor(0, 0, 0, 0.9)
    frame.text = fs
    frame:SetAlpha(0)
    frame:Hide()
    return frame
end

local function EnsureOverlay(button)
    if not button then
        return nil
    end
    local overlay = NS.overlaysByButton[button]
    if overlay then
        return overlay
    end
    if InFight() then
        return nil
    end
    overlay = AcquireOverlayFrame()
    overlay.button = button
    overlay.slot = nil
    overlay:ClearAllPoints()
    overlay:SetPoint("BOTTOMLEFT", button, "BOTTOMLEFT", 1, 1)
    overlay:Show()
    overlay:SetAlpha(0)
    NS.overlaysByButton[button] = overlay
    return overlay
end

local function SetOverlayVisible(overlay, shown, rankText)
    if not overlay then
        return
    end
    if shown then
        overlay:SetAlpha(1)
        if overlay.text then
            if rankText and rankText ~= "" then
                overlay.text:SetText(rankText)
                overlay.text:Show()
            else
                overlay.text:SetText("")
                overlay.text:Hide()
            end
        end
    else
        overlay:SetAlpha(0)
        if overlay.text then
            overlay.text:SetText("")
        end
    end
end

local function OverlayRankLabel(row)
    local label = row and row.maxRank
    if label and find(label, "%d") then
        return "R" .. (match(label, "(%d+)") or "")
    end
    return "!"
end

function NS.RefreshOverlays()
    wipe(S.upgradeBySlot)
    local rows = NS.rows or {}
    for i = 1, #rows do
        local row = rows[i]
        if row and row.slot then
            S.upgradeBySlot[row.slot] = row
        end
    end
    local enabled = not NS.db or NS.db.enabled ~= false
    local inCombat = InFight()
    for button, overlay in pairs(NS.overlaysByButton) do
        local slot = ButtonSlot(button) or overlay.slot
        local row = enabled and slot and S.upgradeBySlot[slot] or nil
        if row then
            if not inCombat and overlay.button == button then
                overlay:ClearAllPoints()
                overlay:SetPoint("BOTTOMLEFT", button, "BOTTOMLEFT", 1, 1)
                if not overlay:IsShown() then
                    overlay:Show()
                end
            end
            SetOverlayVisible(overlay, true, OverlayRankLabel(row))
            overlay.slot = slot
        else
            SetOverlayVisible(overlay, false)
        end
    end
    if not enabled then
        return
    end
    for slot, row in pairs(S.upgradeBySlot) do
        local buttons = NS.overlaySlotMap[slot]
        if buttons then
            for i = 1, #buttons do
                local button = buttons[i]
                local overlay = NS.overlaysByButton[button]
                if not overlay and not inCombat then
                    overlay = EnsureOverlay(button)
                elseif overlay and not inCombat then
                    overlay:ClearAllPoints()
                    overlay:SetPoint("BOTTOMLEFT", button, "BOTTOMLEFT", 1, 1)
                    if not overlay:IsShown() then
                        overlay:Show()
                    end
                end
                if overlay then
                    SetOverlayVisible(overlay, true, OverlayRankLabel(row))
                    overlay.slot = slot
                end
            end
        end
    end
end

function NS.ClearOverlays()
    for button, overlay in pairs(NS.overlaysByButton) do
        SetOverlayVisible(overlay, false)
        if not InFight() then
            overlay:Hide()
            overlay:ClearAllPoints()
            overlay.button = nil
            overlay.slot = nil
            NS.overlaysByButton[button] = nil
            S.overlayFramePool[#S.overlayFramePool + 1] = overlay
        end
    end
end

function NS.Placement(slot)
    return S.slotLabelMap[slot] or S.FALLBACK_SLOT_LABEL[slot] or ("Action slot " .. tostring(slot))
end

function NS.BindingFor(slot)
    local binding = S.BINDING_BY_SLOT[slot]
    if not binding or not GetBindingKey then
        return "Unbound"
    end
    local ok, rawKey = pcall(GetBindingKey, binding)
    local key = ok and PlainString(rawKey) or nil
    if not key or key == "" then
        return "Unbound"
    end
    return key
end

function NS.IconFor(spellID, slot)
    local _, icon = NS.SpellInfo(spellID)
    icon = TextureOk(icon)
    if not icon and slot and C_ActionBar and C_ActionBar.GetActionTexture then
        local ok, value = pcall(C_ActionBar.GetActionTexture, slot)
        if ok then
            icon = TextureOk(value)
        end
    end
    return icon or S.QUESTION
end

local function SortRows(a, b)
    if a.name == b.name then
        return a.slot < b.slot
    end
    return (a.name or "") < (b.name or "")
end

local function OpenUpgradesWindow()
    if NS.ShowWindow then
        NS.ShowWindow("upgrades")
    end
end

local function NotifyBuffTracker(count)
    local loaded = (_G.XiusTracker and _G.XiusTracker.hasEmbeddedBuffTracker) and true or false
    if C_AddOns and type(C_AddOns.IsAddOnLoaded) == "function" then
        local ok, isL = pcall(C_AddOns.IsAddOnLoaded, "XiusBuffTracker")
        loaded = ok and isL and true or false
    elseif type(_G.IsAddOnLoaded) == "function" then
        local ok, isL = pcall(_G.IsAddOnLoaded, "XiusBuffTracker")
        loaded = ok and isL and true or false
    end
    if not loaded then
        return
    end
    local hookFn = _G.XiusBuffTracker_SetSpellUpgradeStatus
    if type(hookFn) == "function" then
        pcall(hookFn, count or 0, OpenUpgradesWindow)
    end
end

function NS.ScanBars(preserveSelection, suppressRefresh)
    if not NS.db then
        NS.InitDB()
    end
    local highest = NS.highest
    if NS.highestDirty or not highest or not next(highest) then
        highest = NS.BuildHighest()
    end
    RebuildSlotLabelMap()

    local rows = NS.rows
    local picked = NS.picked
    local previousSlots = S.previousSlots
    local oldPickedSlots = S.oldPickedSlots
    local rowPool = S.rowPool
    wipe(previousSlots)
    wipe(oldPickedSlots)
    for i = 1, #rows do
        local oldRow = rows[i]
        previousSlots[oldRow.slot] = true
        rowPool[#rowPool + 1] = oldRow
        rows[i] = nil
    end
    for slot, flag in pairs(picked) do
        if flag then
            oldPickedSlots[slot] = true
        end
        picked[slot] = nil
    end

    local ranges = ActiveSlotRanges()
    for r = 1, #ranges, 2 do
        local startSlot, endSlot = ranges[r], ranges[r + 1]
        for slot = startSlot, endSlot do
            local ok, rawType, rawID = pcall(GetActionInfo, slot)
            local actionType = ok and PlainString(rawType) or nil
            local actionID = ok and PlainNumber(rawID) or nil
            if actionType == "spell" and actionID then
                local tip, secretTip
                actionID, tip, secretTip = ResolveSlotSpellID(slot, actionID)
                local name, _, rank, currentRankNum = NS.SpellInfo(actionID)
                local best = name and highest[name] or nil
                local tooltipRank, unreadable, tooltipText = TooltipRank(tip, best and best.rank)
                if tooltipRank then
                    currentRankNum, rank = tooltipRank, tooltipText
                end
                if best and tooltipRank and not secretTip and not unreadable and IsGenuineUpgrade(actionID, currentRankNum, best)
                    and not (NS.IsProtected and NS.IsProtected(actionID)) and not NS.IsProfession(name) then
                    local maxRank = best.rank
                    if not maxRank or maxRank == "" then
                        local _, _, fetchedRank = NS.SpellInfo(best.spellID)
                        maxRank = fetchedRank or ""
                    end
                    local entry = rowPool[#rowPool]
                    if entry then
                        rowPool[#rowPool] = nil
                    else
                        entry = {}
                    end
                    entry.slot = slot
                    entry.name = name
                    entry.currentID = actionID
                    entry.currentRank = rank or ""
                    entry.maxID = best.spellID
                    entry.maxActionID = best.actionID
                    entry.maxRank = maxRank
                    entry.maxIndex = best.index
                    entry.icon = NS.IconFor(actionID, slot)
                    entry.binding = NS.BindingFor(slot)
                    entry.placement = NS.Placement(slot)
                    rows[#rows + 1] = entry
                    if (not preserveSelection) or (not previousSlots[slot]) or oldPickedSlots[slot] then
                        picked[slot] = true
                    end
                end
            end
        end
    end
    sort(rows, SortRows)
    NS.barsDirty = false
    NS.RefreshOverlays()
    NotifyBuffTracker(#rows)
    if not suppressRefresh then
        if NS.RefreshWindow then
            NS.RefreshWindow()
        end
        if NS.OnScanComplete then
            NS.OnScanComplete(rows)
        end
    end
    return rows
end

function NS.QueueScan(delay, force)
    if not force and NS.db and NS.db.enabled == false then
        NS.ClearOverlays()
        NotifyBuffTracker(0)
        return
    end
    -- Never rescan mid-upgrade: PlaceAction fires ACTIONBAR_SLOT_CHANGED and a
    -- concurrent ScanBars would recycle the row tables / fight the place loop.
    if NS.Up and NS.Up.upgrading then
        NS.pendingScan = true
        return
    end
    NS.scanToken = (NS.scanToken or 0) + 1
    local token = NS.scanToken
    NS.scanQueued = true
    local wait = delay or 0.1
    local function run()
        if token ~= NS.scanToken then
            return
        end
        NS.scanQueued = false
        if NS.Up and NS.Up.upgrading then
            NS.pendingScan = true
            return
        end
        if InFight() then
            NS.pendingScan = true
            local gate = NS.combat
            if gate and gate.Defer then
                gate:Defer("xsu-pending-scan", function()
                    if NS.pendingScan then
                        NS.pendingScan = false
                        NS.QueueScan(0.1, true)
                    end
                end)
            end
            return
        end
        NS.ScanBars(true)
    end
    if C_Timer and C_Timer.After then
        C_Timer.After(wait, run)
    else
        run()
    end
end

function NS.FindBookIndex(spellID)
    local found, baseID
    NS.VisitSpellBook(function(index)
        local itemSpellID, itemActionID = ReadBookSlot(index)
        if itemSpellID and (itemSpellID == spellID or itemActionID == spellID) then
            found = index
            baseID = itemActionID
            return true
        end
        return false
    end)
    return found, baseID
end

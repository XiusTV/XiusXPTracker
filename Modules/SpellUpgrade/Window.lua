--[[
    Builds the embedded Upgrades and Kept Ranks sub-tabs inside the
    Xius Core settings window. Reuses pooled row frames across refreshes.
]]

local addonName, FBT = ...
FBT.SpellUpgrade = FBT.SpellUpgrade or {}
local NS = FBT.SpellUpgrade

if NS.disabled then
    return
end

local pairs = pairs
local tostring = tostring
local lower = string.lower
local InCombatLockdown = InCombatLockdown

local function InCombatLocked()
    if not InCombatLockdown then
        return false
    end
    local ok, locked = pcall(InCombatLockdown)
    if not ok then
        return true
    end
    if NS.IsSecret and NS.IsSecret(locked) then
        return true
    end
    if issecretvalue then
        local sok, secret = pcall(issecretvalue, locked)
        if not sok or secret == true then
            return true
        end
    end
    return locked and true or false
end
local wipe = wipe or function(t)
    for k in pairs(t) do
        t[k] = nil
    end
    return t
end

local ROW_H = 54
local QUESTION = "Interface\\Icons\\INV_Misc_QuestionMark"
local WHITE = "Interface\\Buttons\\WHITE8X8"

local BACKDROP_SPEC = {
    bgFile = WHITE,
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    tile = false,
    edgeSize = 12,
    insets = { left = 3, right = 3, top = 3, bottom = 3 },
}

local selectedLabel
local upgradesToolbar
local keptToolbar
local upgradesEmpty
local keptEmpty
local upgradeHolders = {}
local keptHolders = {}
local uniqueSpells = {}
local singleRowArg = {}

local function SettingsLib()
    return _G.XiusCoreSettingsLib or _G.XiusUISettingsLib
end

local function Font(parent, template, justify)
    local text = parent:CreateFontString(nil, "OVERLAY", template or "GameFontHighlight")
    if justify then
        text:SetJustifyH(justify)
    end
    text:SetJustifyV("MIDDLE")
    return text
end

local function PanelButton(parent, label, width)
    local button = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    button:SetSize(width or 110, 22)
    button:SetText(label)
    return button
end

local function PaintCard(row, alt)
    if not row.SetBackdrop then
        return
    end
    local lib = _G.XiusCoreSettingsLib or _G.XiusUISettingsLib
    if lib and lib.ApplyFrameTheme then
        lib:ApplyFrameTheme(row, "inset", { alpha = alt and 0.62 or 0.72 })
        return
    end
    if not row._xiusBackdropApplied then
        row._xiusBackdropApplied = true
        if _G.XiusCore and _G.XiusCore.GuardBackdrop then
            _G.XiusCore:GuardBackdrop(row)
        end
        row:SetBackdrop(BACKDROP_SPEC)
        local cr, cg, cb = 0.86, 0.72, 0.34
        if lib and lib.GetThemeAccent then
            cr, cg, cb = lib:GetThemeAccent()
        elseif _G.XiusUI and _G.XiusUI.Media and _G.XiusUI.Media.GetClassColor then
            cr, cg, cb = _G.XiusUI.Media:GetClassColor(cr, cg, cb)
        end
        row:SetBackdropBorderColor(cr, cg, cb, 0.80)
    end
    if alt then
        row:SetBackdropColor(0.06, 0.06, 0.07, 0.80)
    else
        row:SetBackdropColor(0.09, 0.09, 0.11, 0.84)
    end
end

local function RankText(value, fallback)
    if value and value ~= "" then
        return value
    end
    return fallback or "Rank"
end

local function CountSelected()
    local count = 0
    local rows = NS.rows or {}
    local picked = NS.picked
    if picked then
        for i = 1, #rows do
            if picked[rows[i].slot] then
                count = count + 1
            end
        end
    end
    return count
end

function NS.Summary()
    wipe(uniqueSpells)
    local spells = 0
    local rows = NS.rows or {}
    for i = 1, #rows do
        local name = rows[i].name
        if name and not uniqueSpells[name] then
            uniqueSpells[name] = true
            spells = spells + 1
        end
    end
    return #rows, spells
end

function NS.StatusLine()
    local placements, spells = NS.Summary()
    if placements == 0 then
        return "Bars are current", 0.4, 1, 0.4
    end
    local text = placements .. (placements == 1 and " placement" or " placements") .. " across " .. spells .. (spells == 1 and " spell" or " spells")
    return text, 1, 0.82, 0
end

local function TrackRow(api, row, height, searchText)
    row:SetParent(api.parent)
    row.rowHeight = height
    row.subTab = api.currentSubTab
    row.subTabTitle = api.currentSubTabTitle
    row.searchText = lower(searchText or "")
    row:SetHeight(height)
    api.rows[#api.rows + 1] = row
    row:ClearAllPoints()
    row:SetPoint("TOPLEFT", api.parent, "TOPLEFT", 0, api.y)
    row:SetPoint("RIGHT", api.parent, "RIGHT", 0, 0)
    row:Show()
    api.y = api.y - height
    return row
end

local function EnsureEmptyCard(slotRef, parent, titleText, subText)
    local holder = slotRef
    if not holder then
        holder = CreateFrame("Frame", nil, parent)
        local card = CreateFrame("Frame", nil, holder, "BackdropTemplate")
        card:SetPoint("TOPLEFT", holder, "TOPLEFT", 12, -4)
        card:SetPoint("BOTTOMRIGHT", holder, "BOTTOMRIGHT", -16, 4)
        PaintCard(card, false)

        local heading = Font(card, "GameFontHighlight", "CENTER")
        heading:SetPoint("TOP", card, "TOP", 0, -24)
        heading:SetPoint("LEFT", card, "LEFT", 16, 0)
        heading:SetPoint("RIGHT", card, "RIGHT", -16, 0)
        holder.heading = heading

        local sub = Font(card, "GameFontDisableSmall", "CENTER")
        sub:SetPoint("TOP", heading, "BOTTOM", 0, -8)
        sub:SetPoint("LEFT", card, "LEFT", 16, 0)
        sub:SetPoint("RIGHT", card, "RIGHT", -16, 0)
        holder.sub = sub
    end
    holder.heading:SetText(titleText or "")
    holder.sub:SetText(subText or "")
    return holder
end

function NS.RefreshFooter()
    if selectedLabel and selectedLabel.SetText then
        selectedLabel:SetText(CountSelected() .. " selected")
    end
end

function NS.SyncChecks()
    local picked = NS.picked or {}
    local rows = NS.rows or {}
    for i = 1, #upgradeHolders do
        local holder = upgradeHolders[i]
        if holder and holder.check then
            if i <= #rows and holder.data then
                holder.check:SetChecked(picked[holder.data.slot] and true or false)
            else
                holder.check:SetChecked(false)
            end
        end
    end
    NS.RefreshFooter()
end

-- Plain SetText/AddLine only — never SetHyperlink / SetSpellByID / C_TooltipInfo here
-- (avoids tooltip post-call recursion and Forever secret-value traps).
local tooltipInCallback = false

local function OnRowEnter(self)
    if tooltipInCallback then
        return
    end
    local data = self.data
    if not data or not GameTooltip then
        return
    end
    tooltipInCallback = true
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText(data.name or "Spell", 1, 0.82, 0)
    GameTooltip:AddLine("On the bar: " .. RankText(data.currentRank, "Spell " .. tostring(data.currentID)), 1, 1, 1)
    GameTooltip:AddLine("In your spellbook: " .. RankText(data.maxRank, "Spell " .. tostring(data.maxID)), 0.6, 1, 0.6)
    GameTooltip:AddLine(data.placement or "", 0.8, 0.8, 0.8)
    GameTooltip:AddLine("Key: " .. (data.binding or "Unbound"), 0.8, 0.8, 0.8)
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Upgrade replaces only this button. Keep leaves this rank alone.", 0.9, 0.9, 0.7, true)
    GameTooltip:Show()
    tooltipInCallback = false
end

local function OnRowLeave()
    if tooltipInCallback then
        return
    end
    if GameTooltip then
        GameTooltip:Hide()
    end
end

local function EnsureUpgradeHolder(index, parent)
    local holder = upgradeHolders[index]
    if holder then
        return holder
    end
    holder = CreateFrame("Frame", nil, parent)
    local row = CreateFrame("Frame", nil, holder, "BackdropTemplate")
    row:SetPoint("TOPLEFT", holder, "TOPLEFT", 12, -2)
    row:SetPoint("BOTTOMRIGHT", holder, "BOTTOMRIGHT", -16, 2)
    holder.row = row

    local check = CreateFrame("CheckButton", nil, row, "UICheckButtonTemplate")
    check:SetPoint("LEFT", row, "LEFT", 6, 0)
    check:SetSize(24, 24)
    if check.Text and check.Text.Hide then
        check.Text:Hide()
    end
    check:SetScript("OnClick", function(self)
        if holder.data then
            NS.ToggleSlot(holder.data.slot, self:GetChecked())
        end
    end)
    holder.check = check

    local icon = row:CreateTexture(nil, "ARTWORK")
    icon:SetSize(34, 34)
    icon:SetPoint("LEFT", check, "RIGHT", 4, 0)
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    holder.icon = icon

    local upgradeBtn = PanelButton(row, "Upgrade", 74)
    upgradeBtn:SetPoint("RIGHT", row, "RIGHT", -8, 0)
    upgradeBtn:SetScript("OnClick", function()
        if holder.data then
            singleRowArg[1] = holder.data
            NS.UpgradeRows(singleRowArg)
        end
    end)
    holder.upgradeBtn = upgradeBtn

    local keepBtn = PanelButton(row, "Keep", 58)
    keepBtn:SetPoint("RIGHT", upgradeBtn, "LEFT", -4, 0)
    keepBtn:SetScript("OnClick", function()
        if holder.data then
            NS.ProtectRow(holder.data)
        end
    end)
    holder.keepBtn = keepBtn

    local name = Font(row, "GameFontHighlight", "LEFT")
    name:SetPoint("TOPLEFT", icon, "TOPRIGHT", 8, -2)
    name:SetWidth(150)
    name:SetWordWrap(false)
    holder.name = name

    local ids = Font(row, "GameFontDisableSmall", "LEFT")
    ids:SetPoint("BOTTOMLEFT", icon, "BOTTOMRIGHT", 8, 2)
    ids:SetWidth(150)
    ids:SetWordWrap(false)
    holder.ids = ids

    local currentRank = Font(row, "GameFontNormalSmall", "RIGHT")
    currentRank:SetPoint("LEFT", name, "RIGHT", 6, -7)
    currentRank:SetWidth(62)
    currentRank:SetWordWrap(false)
    holder.currentRank = currentRank

    local arrow = Font(row, "GameFontHighlightSmall", "CENTER")
    arrow:SetPoint("LEFT", currentRank, "RIGHT", 2, 0)
    arrow:SetWidth(14)
    arrow:SetText(">")

    local maxRank = Font(row, "GameFontGreenSmall", "LEFT")
    maxRank:SetPoint("LEFT", arrow, "RIGHT", 2, 0)
    maxRank:SetWidth(66)
    maxRank:SetWordWrap(false)
    holder.maxRank = maxRank

    local place = Font(row, "GameFontHighlightSmall", "LEFT")
    place:SetPoint("LEFT", maxRank, "RIGHT", 6, 6)
    place:SetPoint("RIGHT", keepBtn, "LEFT", -6, 6)
    place:SetWordWrap(false)
    holder.place = place

    local bind = Font(row, "GameFontDisableSmall", "LEFT")
    bind:SetPoint("TOPLEFT", place, "BOTTOMLEFT", 0, -2)
    bind:SetPoint("RIGHT", keepBtn, "LEFT", -6, 0)
    bind:SetWordWrap(false)
    holder.bind = bind

    row:EnableMouse(true)
    row:SetScript("OnEnter", OnRowEnter)
    row:SetScript("OnLeave", OnRowLeave)

    upgradeHolders[index] = holder
    return holder
end

local function EnsureKeptHolder(index, parent)
    local holder = keptHolders[index]
    if holder then
        return holder
    end
    holder = CreateFrame("Frame", nil, parent)
    local row = CreateFrame("Frame", nil, holder, "BackdropTemplate")
    row:SetPoint("TOPLEFT", holder, "TOPLEFT", 12, -2)
    row:SetPoint("BOTTOMRIGHT", holder, "BOTTOMRIGHT", -16, 2)
    holder.row = row

    local icon = row:CreateTexture(nil, "ARTWORK")
    icon:SetSize(34, 34)
    icon:SetPoint("LEFT", row, "LEFT", 10, 0)
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    holder.icon = icon

    local release = PanelButton(row, "Allow upgrade", 116)
    release:SetPoint("RIGHT", row, "RIGHT", -8, 0)
    release:SetScript("OnClick", function()
        if holder.entry then
            NS.ReleaseRank(holder.entry.spellID)
        end
    end)
    holder.release = release

    local name = Font(row, "GameFontHighlight", "LEFT")
    name:SetPoint("TOPLEFT", icon, "TOPRIGHT", 10, -2)
    name:SetPoint("RIGHT", release, "LEFT", -8, 0)
    name:SetWordWrap(false)
    holder.name = name

    local detail = Font(row, "GameFontDisableSmall", "LEFT")
    detail:SetPoint("BOTTOMLEFT", icon, "BOTTOMRIGHT", 10, 2)
    detail:SetPoint("RIGHT", release, "LEFT", -8, 0)
    detail:SetWordWrap(false)
    holder.detail = detail

    keptHolders[index] = holder
    return holder
end

function NS.BuildUpgradesTab(_, api)
    NS._buildingTab = true
    if NS.barsDirty or NS.highestDirty then
        NS.ScanBars(true, true)
    end
    for i = 1, #upgradeHolders do
        local h = upgradeHolders[i]
        h.data = nil
        if h.row then
            h.row.data = nil
        end
        if h.check then
            h.check:SetChecked(false)
        end
        h:Hide()
    end
    if upgradesEmpty then
        upgradesEmpty:Hide()
    end

    if not upgradesToolbar then
        upgradesToolbar = CreateFrame("Frame", nil, api.parent)
        local rescan = PanelButton(upgradesToolbar, "Rescan", 76)
        rescan:SetPoint("LEFT", upgradesToolbar, "LEFT", 12, 0)
        rescan:SetScript("OnClick", function()
            NS.highestDirty = true
            NS.barsDirty = true
            NS.ScanBars(true)
            NS.Print("Action bars rescanned.")
        end)

        local selectAll = PanelButton(upgradesToolbar, "Select all", 82)
        selectAll:SetPoint("LEFT", rescan, "RIGHT", 6, 0)
        selectAll:SetScript("OnClick", function()
            NS.SelectAll(true)
        end)

        local selectNone = PanelButton(upgradesToolbar, "Select none", 88)
        selectNone:SetPoint("LEFT", selectAll, "RIGHT", 6, 0)
        selectNone:SetScript("OnClick", function()
            NS.SelectAll(false)
        end)

        selectedLabel = Font(upgradesToolbar, "GameFontDisableSmall", "LEFT")
        selectedLabel:SetPoint("LEFT", selectNone, "RIGHT", 8, 0)

        local keepSelected = PanelButton(upgradesToolbar, "Keep selected", 106)
        keepSelected:SetPoint("RIGHT", upgradesToolbar, "RIGHT", -16, 0)
        keepSelected:SetScript("OnClick", function()
            NS.ProtectSelected()
        end)

        local upgradeSelected = PanelButton(upgradesToolbar, "Upgrade selected", 124)
        upgradeSelected:SetPoint("RIGHT", keepSelected, "LEFT", -6, 0)
        upgradeSelected:SetScript("OnClick", function()
            NS.UpgradeSelected()
        end)
    end
    selectedLabel:SetText(CountSelected() .. " selected")
    TrackRow(api, upgradesToolbar, 34, "")

    local rows = NS.rows or {}
    if #rows == 0 then
        upgradesEmpty = EnsureEmptyCard(
            upgradesEmpty,
            api.parent,
            "Your action bars match your spellbook.",
            "Train new ranks at a class trainer or click Rescan after changing your action bars."
        )
        TrackRow(api, upgradesEmpty, 92, "Your action bars match your spellbook.")
        NS._buildingTab = false
        return
    end

    for i = 1, #rows do
        local data = rows[i]
        local holder = EnsureUpgradeHolder(i, api.parent)
        PaintCard(holder.row, i % 2 == 0)
        holder.data = data
        holder.row.data = data
        holder.check:SetChecked(NS.picked and NS.picked[data.slot] and true or false)
        holder.icon:SetTexture(data.icon or QUESTION)
        holder.name:SetText(data.name or "Spell")
        holder.ids:SetText("Spell " .. tostring(data.currentID) .. " > " .. tostring(data.maxID))
        holder.currentRank:SetText(RankText(data.currentRank, "Current"))
        holder.maxRank:SetText(RankText(data.maxRank, "Highest"))
        holder.place:SetText(data.placement or "")
        holder.bind:SetText("Key: " .. (data.binding or "Unbound"))

        local searchBlob = (data.name or "") .. " " .. (data.currentRank or "") .. " " .. (data.maxRank or "") .. " " .. (data.placement or "") .. " " .. (data.binding or "") .. " " .. tostring(data.currentID or "") .. " " .. tostring(data.maxID or "")
        TrackRow(api, holder, ROW_H, searchBlob)
    end
    NS._buildingTab = false
end

function NS.BuildKeptTab(_, api)
    for i = 1, #keptHolders do
        keptHolders[i]:Hide()
    end
    if keptEmpty then
        keptEmpty:Hide()
    end

    local list = NS.ProtectedList and NS.ProtectedList() or {}

    if not keptToolbar then
        keptToolbar = CreateFrame("Frame", nil, api.parent)
        local hint = Font(keptToolbar, "GameFontDisableSmall", "LEFT")
        hint:SetPoint("LEFT", keptToolbar, "LEFT", 14, 0)
        hint:SetText("Kept ranks stay on your bars and stay quiet in your own chat reminder.")

        local clearBtn = PanelButton(keptToolbar, "Clear kept ranks", 128)
        clearBtn:SetPoint("RIGHT", keptToolbar, "RIGHT", -16, 0)
        clearBtn:SetScript("OnClick", function()
            if NS.ClearProtected then
                NS.ClearProtected()
            end
        end)
        hint:SetPoint("RIGHT", clearBtn, "LEFT", -8, 0)
        keptToolbar.clearBtn = clearBtn
    end
    keptToolbar.clearBtn:SetShown(#list > 0)
    TrackRow(api, keptToolbar, 34, "")

    if #list == 0 then
        keptEmpty = EnsureEmptyCard(
            keptEmpty,
            api.parent,
            "No kept ranks yet.",
            "Use Keep on an upgrade row when you want to leave a lower rank on your action bar."
        )
        TrackRow(api, keptEmpty, 92, "No kept ranks yet.")
        return
    end

    for i = 1, #list do
        local entry = list[i]
        local holder = EnsureKeptHolder(i, api.parent)
        PaintCard(holder.row, i % 2 == 0)
        holder.entry = entry
        holder.icon:SetTexture(entry.icon or QUESTION)
        local rankSuffix = (entry.rank and entry.rank ~= "") and ("  (" .. entry.rank .. ")") or ""
        holder.name:SetText((entry.name or "Spell") .. rankSuffix)
        holder.detail:SetText("Spell " .. tostring(entry.spellID) .. " stays on your bars until you allow it again.")

        local searchBlob = (entry.name or "") .. " " .. (entry.rank or "") .. " " .. tostring(entry.spellID or "")
        TrackRow(api, holder, ROW_H, searchBlob)
    end
end

function NS.RefreshWindow()
    if NS._buildingTab or InCombatLocked() then
        return
    end
    local Lib = SettingsLib()
    if not Lib or not Lib.frame or not Lib.frame:IsShown() then
        return
    end
    if Lib.page == "XPRep" then
        local pageKey = Lib.page
        local spec = Lib.modules and (Lib.modules[pageKey])
        if spec and spec.activeSubTab == "spellupgrade" then Lib:ShowPage(pageKey, "spellupgrade") end
    end
end

function NS.ShowWindow(subTab)
    if InCombatLocked() then
        NS.Print("Spell Ranks opens after combat.")
        local gate = NS.combat
        if gate and gate.Defer then
            gate:Defer("xsu-show-window", function()
                NS.ShowWindow(subTab)
            end)
        end
        return
    end
    NS.ScanBars(true, true)
    local Lib = SettingsLib()
    if Lib and Lib.OpenModule then
        Lib:OpenModule("XPRep", "spellupgrade")
    end
end

function NS.ToggleWindow(subTab)
    if InCombatLocked() then
        NS.Print("Spell Ranks opens after combat.")
        local gate = NS.combat
        if gate and gate.Defer then
            gate:Defer("xsu-toggle-window", function()
                NS.ToggleWindow(subTab)
            end)
        elseif NS.ShowWindow then
            -- Fall back to the same defer path ShowWindow uses.
            NS.ShowWindow(subTab)
        end
        return
    end
    local Lib = SettingsLib()
    if not Lib then
        return
    end
    local targetTab = "spellupgrade"
    if Lib.frame and Lib.frame:IsShown() and (Lib.page == "XPRep") then
        local spec = Lib.modules and (Lib.modules[Lib.page])
        if not subTab or (spec and spec.activeSubTab == targetTab) then
            Lib.frame:Hide()
            return
        end
    end
    NS.ShowWindow(targetTab)
end

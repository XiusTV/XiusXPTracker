--[[
    Xius XP/Rep Tracker - Farm.lua
    Farm-session tracking: safe gold, estimated loot, GPH, instance lockouts,
    personal-best dungeon timers, and a bounded session history.

    Pricing uses XiusCore vendor-sell cache and the optional market-price hook.
    Bag contents come from XiusCore InventoryCache. This file never scans bags
    on BAG_UPDATE_DELAYED and never keeps a second item-info cache.
]]

local addonName, ns = ...
local FBT = ns

if not ns.Fn or not ns.UI or not ns.State then
    return
end

local Farm = {}
ns.Farm = Farm

local Fn = ns.Fn
local ui = ns.UI

Farm.HISTORY_MAX = 30
Farm.LOCKOUT_WINDOW = 3600
Farm.LOCKOUT_CAP = 5
Farm.LOOT_ROWS_HUD = 8
Farm.RUN_SAMPLE_MAX = 12
Farm.ZONE_MIN_RUNS = 3
Farm.SELL_BATCH = 12
Farm.MAIL_AH_GRACE = 2.0

Farm.COLOR_GOLD = { 1.00, 0.82, 0.30 }
Farm.COLOR_SAFE = { 0.30, 0.86, 0.43 }
Farm.COLOR_EST = { 0.55, 0.78, 0.95 }
Farm.COLOR_WARN = { 0.91, 0.36, 0.36 }

Farm.orig = {}
Farm.sortScratch = {}
Farm.lootIndex = {}
Farm.bagCounts = {}
Farm.vendorSlots = {}
Farm.pendingLoot = {}
Farm.previewSell = {}
Farm.previewKeep = {}
Farm.historyScratch = {}
Farm.medianScratch = {}
Farm.lockoutScratch = {}

Farm.session = nil
Farm.char = nil
Farm.lastMoney = nil
Farm.mailAhUntil = 0
Farm.merchantOpen = false
Farm.inFarmInstance = false
Farm.instanceKey = nil
Farm.instanceName = nil
Farm.instanceEnteredAt = nil
Farm.instanceSafeAtEnter = 0
Farm.instanceEstAtEnter = 0
Farm.lastLockoutKey = nil
Farm.pendingCustomItem = nil
Farm.hooksInstalled = false
Farm.initialized = false
Farm.panelHooks = {}
Farm.dismissPanels = {
    "CharacterFrame",
    "SpellBookFrame",
    "QuestLogFrame",
    "QuestLogDetailFrame",
    "FriendsFrame",
    "WorldMapFrame",
    "GameMenuFrame",
    "MerchantFrame",
    "BankFrame",
    "MailFrame",
    "GossipFrame",
    "QuestFrame",
    "LootFrame",
    "TradeFrame",
    "AuctionFrame",
    "AuctionHouseFrame",
    "DressUpFrame",
    "InspectFrame",
    "GuildFrame",
    "CommunitiesFrame",
    "PVEFrame",
    "EncounterJournal",
    "CollectionsJournal",
    "AchievementFrame",
    "MacroFrame",
    "KeyBindingFrame",
    "AddonList",
    "HelpFrame",
    "ChatConfigFrame",
    "InterfaceOptionsFrame",
    "SettingsPanel",
    "VideoOptionsFrame",
    "XiusUISettingsLibFrame",
}

------------------------------------------------------------------------
-- Small helpers
------------------------------------------------------------------------

function Farm.Wipe(t)
    if type(t) ~= "table" then
        return t
    end
    if wipe then
        return wipe(t)
    end
    for k in pairs(t) do
        t[k] = nil
    end
    return t
end

function Farm.Now()
    if time then
        return time()
    end
    return math.floor(GetTime())
end

function Farm.Core()
    local core = _G.XiusCore
    if type(core) == "table" then
        return core
    end
    return nil
end

function Farm.FormatMoney(copper)
    local core = Farm.Core()
    if core and core.FormatMoney then
        return core:FormatMoney(copper or 0)
    end
    return Fn.CoinString(copper or 0)
end

function Farm.FormatClock(seconds)
    return Fn.FormatClock(seconds or 0)
end

function Farm.Print(msg)
    if FBT.Print then
        FBT:Print(msg)
    end
end

function Farm.DB()
    return FBT.db
end

function Farm:CharDB()
    if type(XiusXPRepTrackerCharDB) ~= "table" then
        XiusXPRepTrackerCharDB = {}
    end
    if type(XiusXPRepTrackerCharDB.farm) ~= "table" then
        XiusXPRepTrackerCharDB.farm = {}
    end
    self.char = XiusXPRepTrackerCharDB.farm
    return self.char
end

function Farm:EnsureCharTables()
    local farm = self:CharDB()
    if type(farm.session) ~= "table" then
        farm.session = self:BlankSession()
    end
    if type(farm.history) ~= "table" then
        farm.history = {}
    end
    if type(farm.zoneStats) ~= "table" then
        farm.zoneStats = {}
    end
    if type(farm.personalBests) ~= "table" then
        farm.personalBests = {}
    end
    if type(farm.lockouts) ~= "table" then
        farm.lockouts = {}
    end
    if type(farm.priceModes) ~= "table" then
        farm.priceModes = {}
    end
    self.session = farm.session
    self:NormalizeSession(self.session)
    return farm
end

function Farm:BlankSession()
    return {
        state = "idle",
        startedAt = 0,
        pausedTotal = 0,
        pausedAt = 0,
        safeGold = 0,
        kills = 0,
        zone = "",
        usedMarket = false,
        loot = {},
        lootOrder = {},
    }
end

function Farm:NormalizeSession(sess)
    if type(sess) ~= "table" then
        return self:BlankSession()
    end
    if sess.state ~= "running" and sess.state ~= "paused" then
        sess.state = "idle"
    end
    sess.startedAt = tonumber(sess.startedAt) or 0
    sess.pausedTotal = tonumber(sess.pausedTotal) or 0
    sess.pausedAt = tonumber(sess.pausedAt) or 0
    sess.safeGold = tonumber(sess.safeGold) or 0
    sess.kills = tonumber(sess.kills) or 0
    if type(sess.zone) ~= "string" then
        sess.zone = ""
    end
    sess.usedMarket = sess.usedMarket and true or false
    if type(sess.loot) ~= "table" then
        sess.loot = {}
    end
    if type(sess.lootOrder) ~= "table" then
        sess.lootOrder = {}
    end
    return sess
end

function Farm:LootCap()
    local db = self.DB()
    local cap = db and tonumber(db.farmLootCap) or 40
    if cap < 8 then
        cap = 8
    elseif cap > 60 then
        cap = 60
    end
    return cap
end

function Farm:IsRunning()
    return self.session and self.session.state == "running"
end

function Farm:IsPaused()
    return self.session and self.session.state == "paused"
end

function Farm:IsActive()
    local state = self.session and self.session.state
    return state == "running" or state == "paused"
end

function Farm:Elapsed()
    local sess = self.session
    if not sess or sess.state == "idle" or (sess.startedAt or 0) <= 0 then
        return 0
    end
    local now = self.Now()
    local paused = sess.pausedTotal or 0
    if sess.state == "paused" and (sess.pausedAt or 0) > 0 then
        paused = paused + math.max(0, now - sess.pausedAt)
    end
    return math.max(0, now - sess.startedAt - paused)
end

function Farm:CurrentZoneName()
    local name
    if GetInstanceInfo then
        local ok, n, instType = pcall(GetInstanceInfo)
        if ok and not Fn.ValueHidden(n) and type(n) == "string" and n ~= "" then
            if not Fn.ValueHidden(instType) and instType and instType ~= "none" then
                return n
            end
            name = n
        end
    end
    if GetRealZoneText then
        local ok, zone = pcall(GetRealZoneText)
        if ok and not Fn.ValueHidden(zone) and type(zone) == "string" and zone ~= "" then
            return zone
        end
    end
    if GetZoneText then
        local ok, zone = pcall(GetZoneText)
        if ok and not Fn.ValueHidden(zone) and type(zone) == "string" and zone ~= "" then
            return zone
        end
    end
    return name or "Unknown"
end

function Farm:IsFarmInstanceType(instType)
    return instType == "party" or instType == "raid" or instType == "scenario"
end

function Farm:MailOrAHOpen()
    local now = GetTime()
    if now < (self.mailAhUntil or 0) then
        return true
    end
    local frames = {
        _G.MailFrame,
        _G.AuctionFrame,
        _G.AuctionHouseFrame,
    }
    for i = 1, #frames do
        local frame = frames[i]
        if frame and frame.IsShown then
            local ok, shown = pcall(frame.IsShown, frame)
            if ok and shown and not Fn.ValueHidden(shown) then
                return true
            end
        end
    end
    return false
end

function Farm:CurrentMoney()
    return Fn.CurrentMoney()
end

------------------------------------------------------------------------
-- Pricing
------------------------------------------------------------------------

function Farm:PriceMode(itemID)
    local farm = self:CharDB()
    local row = farm.priceModes and farm.priceModes[itemID]
    if type(row) == "table" and (row.mode == "vendor" or row.mode == "custom" or row.mode == "auto") then
        return row.mode, tonumber(row.custom) or 0
    end
    return "auto", 0
end

function Farm:SetPriceMode(itemID, mode, custom)
    itemID = tonumber(itemID)
    if not itemID then
        return
    end
    local farm = self:CharDB()
    if type(farm.priceModes) ~= "table" then
        farm.priceModes = {}
    end
    if mode ~= "vendor" and mode ~= "custom" then
        mode = "auto"
    end
    farm.priceModes[itemID] = {
        mode = mode,
        custom = math.max(0, math.floor(tonumber(custom) or 0)),
    }
    local loot = self.session and self.session.loot and self.session.loot[itemID]
    if loot then
        loot.priceMode = mode
        loot.customPrice = farm.priceModes[itemID].custom
    end
    self:RequestUI()
end

function Farm:VendorUnit(itemID, link)
    local core = self.Core()
    if core and core.GetVendorSellPrice then
        return tonumber(core:GetVendorSellPrice(link or itemID)) or 0
    end
    return 0
end

function Farm:MarketUnit(itemID, link)
    local core = self.Core()
    if core and core.GetMarketPrice then
        local price = core:GetMarketPrice(link or itemID)
        price = tonumber(price)
        if price and price > 0 then
            return price
        end
    end
    return nil
end

-- Returns unit copper, usedMarketEstimate
function Farm:UnitValue(itemID, link)
    local mode, custom = self:PriceMode(itemID)
    local vendor = self:VendorUnit(itemID, link)
    if mode == "custom" then
        return math.max(0, custom or 0), false
    end
    if mode == "vendor" then
        return vendor, false
    end
    local market = self:MarketUnit(itemID, link)
    if market then
        return market, true
    end
    return vendor, false
end

function Farm:ParseMoney(text)
    if type(text) ~= "string" then
        return 0
    end
    text = string.lower(text:gsub(",", ""):gsub("%s+", ""))
    if text == "" then
        return 0
    end
    local gold = tonumber(text:match("(%d+)g")) or 0
    local silver = tonumber(text:match("(%d+)s")) or 0
    local copper = tonumber(text:match("(%d+)c")) or 0
    if gold == 0 and silver == 0 and copper == 0 then
        local plain = tonumber(text)
        if plain then
            -- Bare numbers are gold, matching the 150g goal example.
            return math.max(0, math.floor(plain * 10000))
        end
        return 0
    end
    return math.max(0, gold * 10000 + silver * 100 + copper)
end

function Farm:FormatGoalInput(copper)
    copper = math.floor(tonumber(copper) or 0)
    if copper <= 0 then
        return ""
    end
    local g = math.floor(copper / 10000)
    local s = math.floor((copper % 10000) / 100)
    local c = copper % 100
    if s == 0 and c == 0 then
        return tostring(g) .. "g"
    end
    return string.format("%dg %ds %dc", g, s, c)
end

------------------------------------------------------------------------
-- Loot list
------------------------------------------------------------------------

function Farm:LootCount()
    local order = self.session and self.session.lootOrder
    return order and #order or 0
end

function Farm:EnsureLootRow(itemID, link, name, quality)
    local sess = self.session
    local loot = sess.loot[itemID]
    if loot then
        if link and link ~= "" then
            loot.link = link
        end
        if name and name ~= "" then
            loot.name = name
        end
        return loot
    end
    local cap = self:LootCap()
    if #sess.lootOrder >= cap then
        self:EvictLowestLoot()
    end
    local mode, custom = self:PriceMode(itemID)
    loot = {
        itemID = itemID,
        link = link,
        name = name or ("Item " .. tostring(itemID)),
        quality = quality,
        count = 0,
        lastLootAt = self.Now(),
        priceMode = mode,
        customPrice = custom,
    }
    sess.loot[itemID] = loot
    sess.lootOrder[#sess.lootOrder + 1] = itemID
    return loot
end

function Farm:EvictLowestLoot()
    local sess = self.session
    local worstID, worstValue
    for i = 1, #sess.lootOrder do
        local itemID = sess.lootOrder[i]
        local row = sess.loot[itemID]
        if row then
            local unit = self:UnitValue(itemID, row.link)
            local value = (unit or 0) * (row.count or 0)
            if not worstValue or value < worstValue then
                worstValue = value
                worstID = itemID
            end
        end
    end
    if worstID then
        self:RemoveLootID(worstID)
    end
end

function Farm:RemoveLootID(itemID)
    local sess = self.session
    sess.loot[itemID] = nil
    for key, stack in pairs(self.vendorSlots) do
        if stack.itemID == itemID then
            self.vendorSlots[key] = nil
            self.pendingLoot[stack.link] = nil
        end
    end
    local order = sess.lootOrder
    for i = #order, 1, -1 do
        if order[i] == itemID then
            table.remove(order, i)
        end
    end
end

function Farm:AddLoot(itemID, count, link, name, quality)
    if not self:IsRunning() then
        return
    end
    itemID = tonumber(itemID)
    count = math.floor(tonumber(count) or 1)
    if not itemID or count <= 0 then
        return
    end
    local row = self:EnsureLootRow(itemID, link, name, quality)
    row.count = (row.count or 0) + count
    row.lastLootAt = self.Now()
    if link and self.vendorIndex then
        if row.count == count then
            -- The previous Core snapshot includes stacks owned before this drop.
            local prior = self.vendorIndex[itemID]
            for i = 1, prior and #prior or 0 do
                local slot = prior[i]
                if slot.where == "bag" and slot.link then
                    self.vendorSlots[slot.bag .. ":" .. slot.slot] = {
                        itemID = itemID, link = slot.link, count = slot.count, looted = 0,
                    }
                end
            end
        end
        self.pendingLoot[link] = (self.pendingLoot[link] or 0) + count
    end
    if not self.session.zone or self.session.zone == "" then
        self.session.zone = self:CurrentZoneName()
    end
    self:RequestUI()
end

function Farm:SortedLootIDs()
    local scratch = self.Wipe(self.sortScratch)
    local sess = self.session
    if not sess then
        return scratch
    end
    for i = 1, #sess.lootOrder do
        local itemID = sess.lootOrder[i]
        local row = sess.loot[itemID]
        if row and (row.count or 0) > 0 then
            scratch[#scratch + 1] = itemID
        end
    end
    local db = self.DB()
    local newest = db and db.farmLootSort == "newest"
    table.sort(scratch, function(a, b)
        local ra, rb = sess.loot[a], sess.loot[b]
        if newest then
            local ta = ra and ra.lastLootAt or 0
            local tb = rb and rb.lastLootAt or 0
            if ta ~= tb then
                return ta > tb
            end
        else
            local va = ((Farm:UnitValue(a, ra and ra.link)) or 0) * ((ra and ra.count) or 0)
            local vb = ((Farm:UnitValue(b, rb and rb.link)) or 0) * ((rb and rb.count) or 0)
            if va ~= vb then
                return va > vb
            end
        end
        return (a or 0) < (b or 0)
    end)
    return scratch
end

function Farm:EstimatedLootValue()
    local total = 0
    local usedMarket = false
    local sess = self.session
    if not sess then
        return 0, false
    end
    for i = 1, #sess.lootOrder do
        local itemID = sess.lootOrder[i]
        local row = sess.loot[itemID]
        if row and (row.count or 0) > 0 then
            local unit, market = self:UnitValue(itemID, row.link)
            total = total + (unit or 0) * row.count
            if market then
                usedMarket = true
            end
        end
    end
    sess.usedMarket = usedMarket
    return total, usedMarket
end

function Farm:SessionTotal()
    local est = self:EstimatedLootValue()
    return (self.session and self.session.safeGold or 0) + est
end

function Farm:GPH()
    local elapsed = self:Elapsed()
    local total = self:SessionTotal()
    return Fn.RatePerHour(total, elapsed)
end

function Farm:GoalETA()
    local db = self.DB()
    local goal = db and tonumber(db.farmGoldGoal) or 0
    if goal <= 0 then
        return nil
    end
    local remaining = goal - self:SessionTotal()
    if remaining <= 0 then
        return 0
    end
    return Fn.TimeFromRate(remaining, self:GPH())
end

------------------------------------------------------------------------
-- Inventory reconciliation (uses XiusCore InventoryCache only)
------------------------------------------------------------------------

function Farm:Inventory()
    local core = self.Core()
    if core and core.UseService then
        return core:UseService("InventoryCache")
    end
    return nil
end

function Farm:BagCount(itemID)
    local inv = self:Inventory()
    if inv and inv.GetBagCount then
        return tonumber(inv:GetBagCount(itemID)) or 0
    end
    return 0
end

function Farm:SnapshotBagCounts()
    local counts = self.Wipe(self.bagCounts)
    local sess = self.session
    if not sess then
        return counts
    end
    for i = 1, #sess.lootOrder do
        local itemID = sess.lootOrder[i]
        counts[itemID] = self:BagCount(itemID)
    end
    return counts
end

-- Match loot messages to growth in the next Core bag snapshot. Never transfer
-- credit between slots, or infer ownership from saved session totals on reload.
function Farm:UpdateVendorStacks(reset)
    local slots, pending = self.vendorSlots, self.pendingLoot
    if reset then
        self.Wipe(slots)
        self.Wipe(pending)
        self.sellQueue = nil
    end
    local inv = self:Inventory()
    local snap = inv and inv.GetSnapshot and inv:GetSnapshot()
    self.vendorIndex = snap and snap.index
    if not self.vendorIndex then
        self.Wipe(slots)
        self.Wipe(pending)
        return
    end
    for _, itemID in ipairs(self.session.lootOrder) do
        local rows = self.vendorIndex[itemID]
        for i = 1, rows and #rows or 0 do
            local slot = rows[i]
            local link = slot.link
            if slot.where == "bag" and link and slot.count and slot.count > 0 then
                local key = slot.bag .. ":" .. slot.slot
                local stack = slots[key]
                if not stack or stack.link ~= link or stack.itemID ~= slot.itemID then
                    if stack then
                        pending[stack.link] = nil
                    end
                    stack = { itemID = slot.itemID, link = link, count = 0, looted = 0 }
                    slots[key] = stack
                end
                stack.gain = slot.count - stack.count
                stack.count = slot.count
                if stack.gain < 0 then
                    pending[link] = nil
                elseif pending[link] then
                    pending[link] = pending[link] - stack.gain
                end
            end
        end
    end
    for key, stack in pairs(slots) do
        if stack.gain == nil then
            pending[stack.link] = nil
            slots[key] = nil
        end
    end
    for _, stack in pairs(slots) do
        -- Reject ambiguous gains (moves, merges, trades) and charge losses first.
        if stack.gain < 0 or pending[stack.link] == 0 then
            stack.looted = math.max(0, stack.looted + stack.gain)
        end
        stack.gain = nil
    end
    self.Wipe(pending)
end

function Farm:OnInventoryUpdated()
    local sess = self.session
    if not sess or not self:IsActive() then
        self:SnapshotBagCounts()
        return
    end
    self:UpdateVendorStacks()
    for i = #sess.lootOrder, 1, -1 do
        local itemID = sess.lootOrder[i]
        local row = sess.loot[itemID]
        if row then
            local nowCount = self:BagCount(itemID)
            local prev = self.bagCounts[itemID]
            if prev ~= nil and nowCount < prev then
                local lost = prev - nowCount
                row.count = math.max(0, (row.count or 0) - lost)
            end
            self.bagCounts[itemID] = nowCount
            if (row.count or 0) <= 0 then
                self:RemoveLootID(itemID)
            end
        end
    end
    self:RequestUI()
end

------------------------------------------------------------------------
-- Session control
------------------------------------------------------------------------

function Farm:Persist()
    local farm = self:CharDB()
    farm.session = self.session
end

function Farm:SnapshotMoney()
    self.lastMoney = self:CurrentMoney()
end

function Farm:StartSession(silent)
    self:EnsureCharTables()
    if self:IsActive() then
        if self:IsPaused() then
            self:ResumeSession(silent)
        elseif not silent then
            self.Print("Farm session already running (" .. self.FormatClock(self:Elapsed()) .. ").")
        end
        return
    end
    local sess = self:BlankSession()
    sess.state = "running"
    sess.startedAt = self.Now()
    sess.zone = self:CurrentZoneName()
    self.session = sess
    self:CharDB().session = sess
    self:SnapshotMoney()
    local inv = self:Inventory()
    if inv and inv.Refresh and not Fn.InCombatLocked() then
        inv:Refresh()
    end
    self:SnapshotBagCounts()
    self:UpdateVendorStacks(true)
    self:EnsureTicker()
    self:RequestUI()
    if not silent then
        self.Print("Farm session started.")
    end
end

function Farm:PauseSession(silent)
    self:EnsureCharTables()
    if not self:IsRunning() then
        if not silent then
            self.Print(self:IsPaused() and "Farm session is already paused." or "No farm session is running. Press Start first.")
        end
        return
    end
    self.session.state = "paused"
    self.session.pausedAt = self.Now()
    self:Persist()
    self:StopTickerIfIdle()
    self:RequestUI()
    if not silent then
        self.Print("Farm session paused.")
    end
end

function Farm:ResumeSession(silent)
    self:EnsureCharTables()
    if not self:IsPaused() then
        if not self:IsActive() then
            self:StartSession(silent)
            return
        end
        if not silent then
            self.Print("Farm session is already running (" .. self.FormatClock(self:Elapsed()) .. ").")
        end
        return
    end
    local now = self.Now()
    if (self.session.pausedAt or 0) > 0 then
        self.session.pausedTotal = (self.session.pausedTotal or 0) + math.max(0, now - self.session.pausedAt)
    end
    self.session.pausedAt = 0
    self.session.state = "running"
    self:SnapshotMoney()
    self:Persist()
    self:EnsureTicker()
    self:RequestUI()
    if not silent then
        self.Print("Farm session resumed.")
    end
end

function Farm:ArchiveSession()
    if not self:IsActive() then
        return
    end
    local elapsed = self:Elapsed()
    if elapsed < 5 and (self.session.safeGold or 0) <= 0 and self:LootCount() <= 0 then
        return
    end
    local farm = self:CharDB()
    local est = self:EstimatedLootValue()
    local total = (self.session.safeGold or 0) + est
    local gph = Fn.RatePerHour(total, elapsed)
    local kph = Fn.RatePerHour(self.session.kills or 0, elapsed)
    local entry = {
        date = self.Now(),
        zone = self.session.zone ~= "" and self.session.zone or self:CurrentZoneName(),
        duration = elapsed,
        safeGold = self.session.safeGold or 0,
        estimatedTotal = total,
        gph = gph,
        killsPerHour = kph,
    }
    table.insert(farm.history, 1, entry)
    while #farm.history > self.HISTORY_MAX do
        farm.history[#farm.history] = nil
    end
end

function Farm:NewSession(silent)
    if self:IsActive() then
        self:ArchiveSession()
    end
    self.session = self:BlankSession()
    self:CharDB().session = self.session
    self:StartSession(true)
    if not silent then
        self.Print("New farm session started.")
    end
end

function Farm:ResetSession(silent)
    if self:IsActive() then
        self:ArchiveSession()
    end
    self.session = self:BlankSession()
    self:CharDB().session = self.session
    self.sellQueue = nil
    self:StopTickerIfIdle()
    self:RequestUI()
    if not silent then
        self.Print("Farm session reset.")
    end
end

function Farm:RestoreSession()
    self:EnsureCharTables()
    local sess = self.session
    if self:IsActive() then
        self:UpdateVendorStacks(true)
    end
    if sess.state == "running" then
        -- Wall-clock elapsed already includes time spent logged out.
        self:SnapshotMoney()
        self:SnapshotBagCounts()
        self:EnsureTicker()
    elseif sess.state == "paused" then
        if (sess.pausedAt or 0) <= 0 then
            sess.pausedAt = self.Now()
        end
        self:StopTickerIfIdle()
    else
        self:StopTickerIfIdle()
    end
end

------------------------------------------------------------------------
-- Gold / loot events
------------------------------------------------------------------------

function Farm:OnMoneyChanged()
    local money = self:CurrentMoney()
    if money == nil then
        return
    end
    local prev = self.lastMoney
    self.lastMoney = money
    if prev == nil or not self:IsRunning() then
        return
    end
    local delta = money - prev
    if delta <= 0 then
        return
    end
    if self:MailOrAHOpen() then
        return
    end
    self.session.safeGold = (self.session.safeGold or 0) + delta
    if not self.session.zone or self.session.zone == "" then
        self.session.zone = self:CurrentZoneName()
    end
    self:Persist()
    self:RequestUI()
end

function Farm:ParseLootMessage(msg)
    if Fn.ValueHidden(msg) or type(msg) ~= "string" then
        return nil
    end
    local link, count = msg:match("(|c%x+|Hitem:.-|h%[.-%]|h|r)%s*[xX](%d+)")
    if not link then
        link = msg:match("(|c%x+|Hitem:.-|h%[.-%]|h|r)")
        count = 1
    end
    if not link then
        link = msg:match("(|Hitem:.-|h%[.-%]|h)")
        count = tonumber(msg:match("[xX](%d+)")) or 1
    end
    if not link then
        return nil
    end
    local itemID = tonumber(link:match("item:(%d+)"))
    local name = link:match("%[(.-)%]")
    count = tonumber(count) or 1
    return itemID, count, link, name
end

function Farm:OnLootMessage(msg)
    if not self:IsRunning() then
        return
    end
    if Fn.ValueHidden(msg) or type(msg) ~= "string" then
        return
    end
    local playerName
    if UnitName then
        local ok, name = pcall(UnitName, "player")
        if ok and not Fn.ValueHidden(name) then
            playerName = name
        end
    end
    local selfLoot = msg:find("^You ") or (playerName and msg:find(playerName, 1, true) == 1)
    if not selfLoot then
        return
    end
    local itemID, count, link, name = self:ParseLootMessage(msg)
    if not itemID then
        return
    end
    local quality
    local core = self.Core()
    if core and core.GetItemQualityCached then
        quality = core:GetItemQualityCached(itemID)
    end
    if (not name or name == "") and core and core.GetItemNameCached then
        name = core:GetItemNameCached(itemID)
    end
    self:AddLoot(itemID, count, link, name, quality)
    self:SnapshotBagCounts()
    self:Persist()
end

function Farm:OnKill()
    if self:IsRunning() then
        self.session.kills = (self.session.kills or 0) + 1
    end
end

------------------------------------------------------------------------
-- Lockouts, dungeon runs, personal bests
------------------------------------------------------------------------

function Farm:PruneLockouts()
    local farm = self:CharDB()
    local list = farm.lockouts
    local now = self.Now()
    local scratch = self.Wipe(self.lockoutScratch)
    for i = 1, #list do
        local stamp = tonumber(list[i])
        if stamp and (now - stamp) < self.LOCKOUT_WINDOW then
            scratch[#scratch + 1] = stamp
        end
    end
    self.Wipe(list)
    for i = 1, #scratch do
        list[i] = scratch[i]
    end
    return list
end

function Farm:LockoutCount()
    return #self:PruneLockouts()
end

function Farm:LockoutDropoff()
    local list = self:PruneLockouts()
    if #list == 0 then
        return 0
    end
    local oldest = list[1]
    for i = 2, #list do
        if list[i] < oldest then
            oldest = list[i]
        end
    end
    return math.max(0, self.LOCKOUT_WINDOW - (self.Now() - oldest))
end

function Farm:RecordLockout(key)
    if key and key == self.lastLockoutKey then
        return
    end
    local list = self:PruneLockouts()
    list[#list + 1] = self.Now()
    self.lastLockoutKey = key
    self:CharDB().lastLockoutKey = key
end

function Farm:Median(values)
    local scratch = self.Wipe(self.medianScratch)
    if type(values) ~= "table" then
        return nil
    end
    for i = 1, #values do
        local n = tonumber(values[i])
        if n then
            scratch[#scratch + 1] = n
        end
    end
    local n = #scratch
    if n <= 0 then
        return nil
    end
    table.sort(scratch)
    if n % 2 == 1 then
        return scratch[math.floor(n / 2) + 1]
    end
    return (scratch[n / 2] + scratch[n / 2 + 1]) / 2
end

function Farm:ZoneEntry(name)
    local farm = self:CharDB()
    local entry = farm.zoneStats[name]
    if type(entry) ~= "table" then
        entry = { runs = 0, gold = 0, duration = 0, samples = {} }
        farm.zoneStats[name] = entry
    end
    if type(entry.samples) ~= "table" then
        entry.samples = {}
    end
    return entry
end

function Farm:RecordDungeonRun(name, duration, gold)
    if not name or name == "" or duration < 20 then
        return
    end
    local farm = self:CharDB()
    local pb = tonumber(farm.personalBests[name])
    if not pb or duration < pb then
        farm.personalBests[name] = duration
        if pb then
            self.Print(string.format("Personal best for %s: %s", name, self.FormatClock(duration)))
        end
    end
    local entry = self:ZoneEntry(name)
    entry.runs = (entry.runs or 0) + 1
    entry.gold = (entry.gold or 0) + (gold or 0)
    entry.duration = (entry.duration or 0) + duration
    entry.samples[#entry.samples + 1] = gold or 0
    while #entry.samples > self.RUN_SAMPLE_MAX do
        table.remove(entry.samples, 1)
    end
    if entry.runs >= self.ZONE_MIN_RUNS then
        entry.median = self:Median(entry.samples)
    end
end

function Farm:TypicalRunText(name)
    local farm = self:CharDB()
    local entry = farm.zoneStats and farm.zoneStats[name]
    if type(entry) ~= "table" or (entry.runs or 0) < self.ZONE_MIN_RUNS or not entry.median then
        return nil
    end
    return self.FormatMoney(entry.median)
end

function Farm:OnZoneUpdated(visit)
    local inside = visit and self:IsFarmInstanceType(visit.kind)
    local key = inside and visit.key
    local farm = self:CharDB()
    local saved = farm.activeVisit
    if saved and not self.inFarmInstance then
        self.inFarmInstance = true
        self.instanceKey = saved.key
        self.instanceName = saved.name
        self.instanceEnteredAt = saved.enteredAt
        self.instanceSafeAtEnter = saved.gold
        self:EnsureTicker()
    end

    if inside and (not self.inFarmInstance or self.instanceKey ~= key) then
        if self.inFarmInstance and self.instanceName and self.instanceEnteredAt then
            local duration = math.max(0, self.Now() - self.instanceEnteredAt)
            local gained = (self:SessionTotal() - (self.instanceSafeAtEnter or 0))
            self:RecordDungeonRun(self.instanceName, duration, gained)
        end
        self.inFarmInstance = true
        self.instanceKey = key
        self.instanceName = visit.name
        self.instanceEnteredAt = visit.enteredAt
        self:RecordLockout(visit.lockout)
        local db = self.DB()
        if db and db.farmAutoStartDungeon then
            self:NewSession(true)
            self.Print("Farm session started on dungeon entry.")
        elseif self:IsRunning() then
            self.session.zone = self.instanceName
        end
        self.instanceSafeAtEnter = self:SessionTotal()
        farm.activeVisit = { key = key, name = visit.name, enteredAt = visit.enteredAt, gold = self.instanceSafeAtEnter }
        self:EnsureTicker()
    elseif not inside and self.inFarmInstance then
        if self.instanceName and self.instanceEnteredAt then
            local duration = math.max(0, self.Now() - self.instanceEnteredAt)
            local gained = (self:SessionTotal() - (self.instanceSafeAtEnter or 0))
            self:RecordDungeonRun(self.instanceName, duration, gained)
        end
        self.inFarmInstance = false
        self.instanceKey = nil
        self.instanceName = nil
        self.instanceEnteredAt = nil
        farm.activeVisit = nil
        if self:IsRunning() then self.session.zone = self:CurrentZoneName() end
        self:StopTickerIfIdle()
    elseif self:IsRunning() then
        self.session.zone = self:CurrentZoneName()
    end
    self:RequestUI()
end

function Farm:CurrentRunElapsed()
    if not self.inFarmInstance or not self.instanceEnteredAt then
        return 0
    end
    return math.max(0, self.Now() - self.instanceEnteredAt)
end

function Farm:PersonalBest(name)
    local farm = self:CharDB()
    return name and tonumber(farm.personalBests[name]) or nil
end

function Farm:WarnInstanceReset()
    local count = self:LockoutCount()
    if count >= 4 then
        self.Print(string.format("Instance entries this hour: %d/%d. Resetting now may put you at the hourly cap.", count, self.LOCKOUT_CAP))
        return true
    end
    return false
end

function Farm:HookResetConfirm()
    if self.resetHooked or Fn.InCombatLocked() or not StaticPopupDialogs then
        return
    end
    local keys = { "CONFIRM_RESET_INSTANCES", "CONFIRM_RESET_INSTANCE" }
    for i = 1, #keys do
        local dlg = StaticPopupDialogs[keys[i]]
        if type(dlg) == "table" then
            local origShow = dlg.OnShow
            dlg.OnShow = function(popup, ...)
                if origShow then
                    origShow(popup, ...)
                end
                Farm:WarnInstanceReset()
            end
            self.resetHooked = true
        end
    end
    if ResetInstances and not self.resetInstancesHooked then
        hooksecurefunc("ResetInstances", function()
            Farm:WarnInstanceReset()
        end)
        self.resetInstancesHooked = true
    end
end

------------------------------------------------------------------------
-- Ticker
------------------------------------------------------------------------

function Farm:EnsureTicker()
    if Fn.EnsureSessionTicker then Fn.EnsureSessionTicker() end
end

function Farm:StopTickerIfIdle()
    self:EnsureTicker()
end

------------------------------------------------------------------------
-- HUD
------------------------------------------------------------------------

function Farm:RequestUI()
    self.uiDirty = true
    if ui.gridLayoutWidth then
        ui.gridLayoutWidth = nil
    end
    if FBT.RequestRefresh then
        FBT:RequestRefresh(true)
    end
    self:RefreshHUD()
end

local function HookGoldStat(stat)
    if not stat or stat._farmHooked then
        return
    end
    stat._farmHooked = true
    stat:EnableMouse(ui.statsInteractive and true or false)
    stat:SetScript("OnEnter", function(selfStat)
        if Fn.OnCardEnter then
            Fn.OnCardEnter()
        end
        if ui.statsInteractive then
            Farm:ShowFarmTooltip(selfStat)
        end
    end)
    stat:SetScript("OnLeave", function()
        FBT:HideTooltip()
        if Fn.OnCardLeave then
            Fn.OnCardLeave()
        end
    end)
    stat:SetScript("OnMouseDown", function(selfStat, button)
        if button == "RightButton" then
            Farm:ToggleMenu(selfStat)
        elseif button == "LeftButton" and Fn.OnCardMouseDown then
            Fn.OnCardMouseDown(ui.card, button)
        end
    end)
end

function Farm:EnsureHUD()
    if not ui.stats then
        return self.hudReady
    end
    HookGoldStat(ui.statGoldHour)
    HookGoldStat(ui.statGoldSess)
    if self.hudReady then
        return true
    end
    local stats = ui.stats

    local strip = CreateFrame("Button", nil, stats)
    strip:SetHeight(14)
    strip:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    strip:Hide()
    local label = strip:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    label:SetPoint("LEFT", strip, "LEFT", 0, 0)
    label:SetJustifyH("LEFT")
    Fn.SetFont(label, GameFontNormalSmall, Fn.StatLabelSize())
    label:SetTextColor(0.60, 0.63, 0.70, 1)
    label:SetText("FARM")
    local value = strip:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    value:SetPoint("LEFT", label, "RIGHT", 8, 0)
    value:SetPoint("RIGHT", strip, "RIGHT", 0, 0)
    value:SetJustifyH("LEFT")
    Fn.SetFont(value, GameFontHighlightSmall, Fn.StatValueSize(), "OUTLINE")
    strip.label = label
    strip.value = value
    strip:SetScript("OnEnter", function(selfBtn)
        if Fn.OnCardEnter then
            Fn.OnCardEnter()
        end
        Farm:ShowFarmTooltip(selfBtn)
    end)
    strip:SetScript("OnLeave", function()
        FBT:HideTooltip()
        if Fn.OnCardLeave then
            Fn.OnCardLeave()
        end
    end)
    strip:SetScript("OnClick", function(_, button)
        if button == "RightButton" then
            Farm:ToggleMenu(strip)
        end
    end)
    self.strip = strip

    local lootHost = CreateFrame("Frame", nil, stats)
    lootHost:Hide()
    self.lootHost = lootHost
    self.lootButtons = {}
    for i = 1, self.LOOT_ROWS_HUD do
        local row = CreateFrame("Button", nil, lootHost)
        row:SetHeight(13)
        row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        row:Hide()
        local nameFS = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        nameFS:SetPoint("LEFT", row, "LEFT", 0, 0)
        nameFS:SetJustifyH("LEFT")
        Fn.SetFont(nameFS, GameFontHighlightSmall, 10)
        local valueFS = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        valueFS:SetPoint("RIGHT", row, "RIGHT", 0, 0)
        valueFS:SetJustifyH("RIGHT")
        Fn.SetFont(valueFS, GameFontHighlightSmall, 10)
        nameFS:SetPoint("RIGHT", valueFS, "LEFT", -6, 0)
        row.nameFS = nameFS
        row.valueFS = valueFS
        row:SetScript("OnEnter", function(selfRow)
            if Fn.OnCardEnter then
                Fn.OnCardEnter()
            end
            Farm:ShowItemTooltip(selfRow)
        end)
        row:SetScript("OnLeave", function()
            if GameTooltip then
                GameTooltip:Hide()
            end
            if Fn.OnCardLeave then
                Fn.OnCardLeave()
            end
        end)
        row:SetScript("OnClick", function(selfRow, button)
            if button == "RightButton" and selfRow.itemID then
                Farm:TogglePriceMenu(selfRow)
            end
        end)
        self.lootButtons[i] = row
    end
    self.hudReady = true
    return true
end

function Farm:ShowItemTooltip(row)
    if not row or not row.link or not GameTooltip then
        return
    end
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    local ok = pcall(GameTooltip.SetHyperlink, GameTooltip, row.link)
    if not ok then
        GameTooltip:SetText(row.itemName or "Item", 1, 0.82, 0)
    end
    local core = self.Core()
    if core and core.SafeTooltipShow then
        core:SafeTooltipShow(GameTooltip)
    else
        GameTooltip:Show()
    end
end

function Farm:BuildTooltipBody()
    local lines = self.Wipe(self.historyScratch)
    local est, usedMarket = self:EstimatedLootValue()
    local elapsed = self:Elapsed()
    local state = self.session and self.session.state or "idle"
    lines[#lines + 1] = "Status: " .. (state == "running" and "Running" or (state == "paused" and "Paused" or "Idle"))
    lines[#lines + 1] = "Safe gold: " .. self.FormatMoney(self.session and self.session.safeGold or 0)
    lines[#lines + 1] = "Estimated loot: " .. self.FormatMoney(est) .. (usedMarket and " *" or "")
    lines[#lines + 1] = "Session time: " .. self.FormatClock(elapsed)
    local eta = self:GoalETA()
    if eta ~= nil then
        if eta <= 0 then
            lines[#lines + 1] = "Gold goal: reached"
        else
            lines[#lines + 1] = "Gold goal ETA: " .. self.FormatClock(eta)
        end
    end
    local count = self:LockoutCount()
    local drop = self:LockoutDropoff()
    local lockLine = string.format("Instances this hour: %d/%d", count, self.LOCKOUT_CAP)
    if count > 0 and drop > 0 then
        lockLine = lockLine .. "  |  next drop-off " .. self.FormatClock(drop)
    end
    lines[#lines + 1] = lockLine
    if self.inFarmInstance then
        local run = self:CurrentRunElapsed()
        local pb = self:PersonalBest(self.instanceName)
        local runLine = "Current run: " .. self.FormatClock(run)
        if pb then
            runLine = runLine .. "  |  best " .. self.FormatClock(pb)
        end
        lines[#lines + 1] = runLine
        local typical = self.instanceName and self:TypicalRunText(self.instanceName)
        if typical then
            lines[#lines + 1] = "Typical run: " .. typical
        end
    end
    if usedMarket then
        lines[#lines + 1] = "* includes a market estimate"
    end
    return table.concat(lines, "\n")
end

function Farm:ShowFarmTooltip(owner)
    if not owner or not FBT.ShowTooltip then
        return
    end
    FBT:ShowTooltip(owner, "Farm Session", self:BuildTooltipBody(), 280)
end

function Farm:RefreshHUD()
    if not self:EnsureHUD() then
        return
    end
    local db = self.DB()
    local showLoot = db and db.showFarmLoot and true or false
    if self.strip then
        self.strip:Show()
        local text = "Idle"
        if self:IsPaused() then
            text = "Paused  " .. self.FormatClock(self:Elapsed())
        elseif self:IsRunning() then
            text = self.FormatClock(self:Elapsed())
        end
        if self.strip.value._cache ~= text then
            self.strip.value._cache = text
            self.strip.value:SetText(text)
        end
        self.strip.value:SetTextColor(self.COLOR_GOLD[1], self.COLOR_GOLD[2], self.COLOR_GOLD[3], 1)
    end

    local extraLoot = 0
    if showLoot and self:IsActive() then
        self.lootHost:Show()
        local ids = self:SortedLootIDs()
        local shown = math.min(#ids, self.LOOT_ROWS_HUD)
        extraLoot = shown
        for i = 1, self.LOOT_ROWS_HUD do
            local rowBtn = self.lootButtons[i]
            local itemID = ids[i]
            local loot = itemID and self.session.loot[itemID]
            if loot then
                rowBtn.itemID = itemID
                rowBtn.link = loot.link
                rowBtn.itemName = loot.name
                local unit = self:UnitValue(itemID, loot.link)
                local stack = (unit or 0) * (loot.count or 0)
                rowBtn.nameFS:SetText(string.format("%s x%d", loot.name or "Item", loot.count or 0))
                rowBtn.valueFS:SetText(self.FormatMoney(stack))
                rowBtn:Show()
            else
                rowBtn.itemID = nil
                rowBtn:Hide()
            end
        end
        if #ids > self.LOOT_ROWS_HUD then
            extraLoot = extraLoot + 1
        end
    else
        self.lootHost:Hide()
        for i = 1, self.LOOT_ROWS_HUD do
            self.lootButtons[i]:Hide()
        end
    end
    self._lootVisible = extraLoot
end

function Farm:WantsExtra()
    return true
end

function Farm:LayoutExtra()
    if not self:EnsureHUD() then
        return
    end
    self:RefreshHUD()
    local db = self.DB()
    local showLoot = db and db.showFarmLoot and true or false
    local extra = 15
    if showLoot and self:IsActive() then
        extra = extra + ((self._lootVisible or 0) * 13) + 2
    end
    self.extraHeight = extra

    local host = ui.statsHost or ui.card
    local stats = ui.stats
    if not stats then
        return
    end
    if ui.grid then
        ui.grid:ClearAllPoints()
        if ui.resetBtn then
            ui.grid:SetPoint("TOPLEFT", ui.resetBtn, "BOTTOMLEFT", 0, -Fn.DrawerCtrlGap())
        else
            ui.grid:SetPoint("TOPLEFT", stats, "TOPLEFT", 0, 0)
        end
        ui.grid:SetPoint("BOTTOMRIGHT", stats, "BOTTOMRIGHT", 0, extra + 2)
    end
    if self.strip then
        local lootH = (showLoot and self:IsActive()) and ((self._lootVisible or 0) * 13) or 0
        self.strip:ClearAllPoints()
        self.strip:SetPoint("BOTTOMLEFT", stats, "BOTTOMLEFT", 0, lootH)
        self.strip:SetPoint("RIGHT", stats, "RIGHT", 0, 0)
        self.strip:EnableMouse(ui.statsInteractive and true or false)
        self.strip:Show()
    end
    if showLoot and self.lootHost then
        self.lootHost:ClearAllPoints()
        self.lootHost:SetPoint("BOTTOMLEFT", stats, "BOTTOMLEFT", 0, 0)
        self.lootHost:SetPoint("RIGHT", stats, "RIGHT", 0, 0)
        self.lootHost:SetHeight(math.max(1, (self._lootVisible or 0) * 13))
        for i = 1, self.LOOT_ROWS_HUD do
            local row = self.lootButtons[i]
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", self.lootHost, "TOPLEFT", 0, -((i - 1) * 13))
            row:SetPoint("RIGHT", self.lootHost, "RIGHT", 0, 0)
            row:EnableMouse(ui.statsInteractive and true or false)
        end
    end

    ns.State.drawerBodyHeight = (ns.State.drawerBodyHeight or 0) + extra
    if ui.stats and ui.stats:GetParent() == ui.card then
        ui.stats:SetHeight(ns.State.drawerBodyHeight)
        if ui.expanded and not Fn.IsIslandMode() then
            local want = Fn.CardExpandedHeight()
            if math.abs((ui.currentHeight or 0) - want) > 0.5 then
                ui.targetHeight = want
                ui.currentHeight = want
                ui.card:SetHeight(want)
            end
        end
    end
    if ui.panel and host == ui.panel then
        local bodyH = ns.State.drawerBodyHeight or 0
        ui.panel:SetHeight(math.max(bodyH + 28, 96))
    end
end

------------------------------------------------------------------------
-- Menus
------------------------------------------------------------------------

function Farm:IsMenuOpen()
    return (self.menu and self.menu:IsShown()) or (self.priceMenu and self.priceMenu:IsShown()) or false
end

function Farm:HideMenus()
    if self.menu then
        self.menu:Hide()
    end
    if self.priceMenu then
        self.priceMenu:Hide()
    end
    if self.catcher then
        self.catcher:Hide()
    end
end

function Farm:DismissOutside()
    self:HideMenus()
    if FBT.ScheduleCollapse then
        FBT:ScheduleCollapse()
    end
end

function Farm:DismissForPanel()
    self:HideMenus()
    if Fn.IsIslandMode and Fn.IsIslandMode() and FBT.SetIslandHovered then
        FBT:SetIslandHovered(false)
    elseif FBT.ScheduleCollapse then
        FBT:ScheduleCollapse()
    end
end

function Farm:EnsureCatcher()
    if self.catcher then
        return self.catcher
    end
    local catcher = CreateFrame("Button", nil, UIParent)
    catcher:SetAllPoints(UIParent)
    catcher:SetFrameStrata("DIALOG")
    catcher:EnableMouse(true)
    catcher:RegisterForClicks("AnyUp")
    catcher:Hide()
    catcher:SetScript("OnClick", function()
        Farm:DismissOutside()
    end)
    self.catcher = catcher
    return catcher
end

function Farm:ShowCatcher(menu)
    local catcher = self:EnsureCatcher()
    local level = 80
    if menu and menu.GetFrameLevel then
        level = menu:GetFrameLevel() or level
    end
    catcher:SetFrameStrata("DIALOG")
    catcher:SetFrameLevel(math.max(1, level - 1))
    if menu and menu.SetFrameLevel then
        menu:SetFrameStrata("DIALOG")
        menu:SetFrameLevel(level + 5)
    end
    catcher:Show()
end

function Farm:HookPanelDismiss(frame)
    if not frame or self.panelHooks[frame] or not frame.HookScript then
        return
    end
    self.panelHooks[frame] = true
    frame:HookScript("OnShow", function()
        Farm:DismissForPanel()
    end)
end

function Farm:WatchDismissPanels()
    for i = 1, #self.dismissPanels do
        self:HookPanelDismiss(_G[self.dismissPanels[i]])
    end
    local lib = _G.XiusCoreSettingsLib
    if lib and lib.frame then
        self:HookPanelDismiss(lib.frame)
    end
end

function Farm:EnsureMenu()
    if self.menu then
        return self.menu
    end
    local menu = CreateFrame("Frame", nil, UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    menu:SetFrameStrata("DIALOG")
    menu:SetSize(180, 168)
    menu:Hide()
    menu:EnableMouse(true)
    if menu.SetBackdrop then
        menu:SetBackdrop({
            bgFile = "Interface\\Buttons\\WHITE8X8",
            edgeFile = "Interface\\Buttons\\WHITE8X8",
            edgeSize = 1,
        })
        menu:SetBackdropColor(0.06, 0.06, 0.08, 0.96)
        menu:SetBackdropBorderColor(1.0, 0.82, 0.35, 1)
    end
    self.menu = menu
    self.menuButtons = {}
    local labels = {
        { "start", "Start / Resume" },
        { "pause", "Pause" },
        { "new", "New Session" },
        { "reset", "Reset" },
        { "loot", "Toggle Loot Rows" },
        { "settings", "Settings" },
    }
    for i = 1, #labels do
        local btn = CreateFrame("Button", nil, menu)
        btn:SetHeight(20)
        btn:SetPoint("TOPLEFT", menu, "TOPLEFT", 6, -6 - ((i - 1) * 22))
        btn:SetPoint("RIGHT", menu, "RIGHT", -6, 0)
        local fs = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        fs:SetPoint("LEFT", 4, 0)
        fs:SetText(labels[i][2])
        btn.key = labels[i][1]
        btn:SetScript("OnClick", function(selfBtn)
            Farm:OnMenuClick(selfBtn.key)
            Farm:HideMenus()
            if FBT.ScheduleCollapse then
                FBT:ScheduleCollapse()
            end
        end)
        btn:SetScript("OnEnter", function(selfBtn)
            fs:SetTextColor(1, 0.82, 0.3, 1)
        end)
        btn:SetScript("OnLeave", function()
            fs:SetTextColor(1, 1, 1, 1)
        end)
        self.menuButtons[i] = btn
    end
    menu:SetHeight(12 + (#labels * 22))
    return menu
end

function Farm:ToggleMenu(owner)
    local menu = self:EnsureMenu()
    if menu:IsShown() then
        self:DismissOutside()
        return
    end
    if self.priceMenu then
        self.priceMenu:Hide()
    end
    menu:ClearAllPoints()
    menu:SetPoint("TOPLEFT", owner or ui.card, "BOTTOMLEFT", 0, -2)
    menu:Show()
    self:ShowCatcher(menu)
    if Fn.IsIslandMode and Fn.IsIslandMode() and FBT.SetIslandHovered then
        FBT:SetIslandHovered(true)
    end
end

function Farm:OnMenuClick(key)
    local db = self.DB()
    if key == "start" then
        if self:IsPaused() then
            self:ResumeSession()
        else
            self:StartSession()
        end
    elseif key == "pause" then
        self:PauseSession()
    elseif key == "new" then
        self:NewSession()
    elseif key == "reset" then
        self:ResetSession()
    elseif key == "loot" and db then
        db.showFarmLoot = not db.showFarmLoot
        if FBT.NotifySettingsChanged then
            FBT:NotifySettingsChanged("showFarmLoot")
        end
    elseif key == "settings" then
        if FBT.OpenOptions then
            FBT:OpenOptions()
        end
    end
end

function Farm:EnsurePriceMenu()
    if self.priceMenu then
        return self.priceMenu
    end
    local menu = CreateFrame("Frame", nil, UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    menu:SetFrameStrata("DIALOG")
    menu:SetSize(180, 80)
    menu:Hide()
    menu:EnableMouse(true)
    if menu.SetBackdrop then
        menu:SetBackdrop({
            bgFile = "Interface\\Buttons\\WHITE8X8",
            edgeFile = "Interface\\Buttons\\WHITE8X8",
            edgeSize = 1,
        })
        menu:SetBackdropColor(0.06, 0.06, 0.08, 0.96)
        menu:SetBackdropBorderColor(1.0, 0.82, 0.35, 1)
    end
    local labels = {
        { "auto", "Auto (Market/Vendor)" },
        { "vendor", "Vendor Only" },
        { "custom", "Custom Price" },
    }
    for i = 1, #labels do
        local btn = CreateFrame("Button", nil, menu)
        btn:SetHeight(20)
        btn:SetPoint("TOPLEFT", menu, "TOPLEFT", 6, -6 - ((i - 1) * 22))
        btn:SetPoint("RIGHT", menu, "RIGHT", -6, 0)
        local fs = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        fs:SetPoint("LEFT", 4, 0)
        fs:SetText(labels[i][2])
        btn.mode = labels[i][1]
        btn:SetScript("OnClick", function(selfBtn)
            Farm:OnPriceMenuClick(selfBtn.mode)
            if selfBtn.mode ~= "custom" then
                Farm:HideMenus()
                if FBT.ScheduleCollapse then
                    FBT:ScheduleCollapse()
                end
            end
        end)
    end
    self.priceMenu = menu
    return menu
end

function Farm:TogglePriceMenu(row)
    local menu = self:EnsurePriceMenu()
    self.pendingCustomItem = row and row.itemID
    if self.menu then
        self.menu:Hide()
    end
    menu:ClearAllPoints()
    menu:SetPoint("TOPLEFT", row, "BOTTOMLEFT", 0, -2)
    menu:Show()
    self:ShowCatcher(menu)
    if Fn.IsIslandMode and Fn.IsIslandMode() and FBT.SetIslandHovered then
        FBT:SetIslandHovered(true)
    end
end

function Farm:OnPriceMenuClick(mode)
    local itemID = self.pendingCustomItem
    if not itemID then
        return
    end
    if mode == "custom" then
        self:HideMenus()
        self:PromptCustomPrice(itemID)
        return
    end
    self:SetPriceMode(itemID, mode, 0)
end

function Farm:PromptCustomPrice(itemID)
    self.pendingCustomItem = itemID
    if not StaticPopupDialogs or not StaticPopup_Show then
        return
    end
    if not StaticPopupDialogs.XIUSXPREP_FARM_CUSTOM_PRICE then
        StaticPopupDialogs.XIUSXPREP_FARM_CUSTOM_PRICE = {
            text = "Custom price for this item (examples: 12g, 50s, 0g):",
            button1 = "Save",
            button2 = "Cancel",
            hasEditBox = true,
            OnAccept = function(popup)
                local box = popup.editBox or popup.EditBox
                local text = box and box.GetText and box:GetText() or ""
                Farm:SetPriceMode(Farm.pendingCustomItem, "custom", Farm:ParseMoney(text))
            end,
            EditBoxOnEnterPressed = function(box)
                local parent = box:GetParent()
                Farm:SetPriceMode(Farm.pendingCustomItem, "custom", Farm:ParseMoney(box:GetText() or ""))
                if parent then
                    parent:Hide()
                end
            end,
            timeout = 0,
            whileDead = true,
            hideOnEscape = true,
            preferredIndex = 3,
        }
    end
    StaticPopup_Show("XIUSXPREP_FARM_CUSTOM_PRICE")
end

------------------------------------------------------------------------
-- Vendor helper
------------------------------------------------------------------------

function Farm:ItemShouldVendor(itemID, link, quality)
    local db = self.DB()
    local sess = self.session
    local row = sess and sess.loot and sess.loot[itemID]
    if not row or (row.count or 0) <= 0 then
        return false
    end
    if db and db.farmVendorGreys and quality == 0 then
        return true
    end
    local vendor = self:VendorUnit(itemID, link)
    local unit = self:UnitValue(itemID, link)
    if (unit or 0) > (vendor or 0) then
        return false
    end
    return true
end

function Farm:VendorStack(slot)
    local stack = self.vendorSlots[slot.bag .. ":" .. slot.slot]
    if stack and stack.itemID == slot.itemID and stack.link == slot.link
        and stack.count == slot.count and stack.looted == slot.count and slot.count > 0 then
        return stack
    end
end

function Farm:BuildVendorPreview()
    local sell = self.Wipe(self.previewSell)
    local keep = self.Wipe(self.previewKeep)
    local inv = self:Inventory()
    local snap = inv and inv.GetSnapshot and inv:GetSnapshot()
    if type(snap) ~= "table" or type(snap.bags) ~= "table" then
        return sell, keep
    end
    local remaining = self.Wipe(self.lootIndex)
    local sess = self.session
    if sess then
        for i = 1, #sess.lootOrder do
            local itemID = sess.lootOrder[i]
            local row = sess.loot[itemID]
            remaining[itemID] = row and row.count or 0
        end
    end
    local bags = snap.bags
    for i = 1, #bags do
        local slot = bags[i]
        if slot and slot.itemID and not slot.locked then
            local itemID = slot.itemID
            local sessionLeft = remaining[itemID] or 0
            if sessionLeft > 0 then
                if not slot.noValue and self:VendorStack(slot) and slot.count <= sessionLeft
                    and self:ItemShouldVendor(itemID, slot.link, slot.quality) then
                    sell[#sell + 1] = slot
                    remaining[itemID] = sessionLeft - slot.count
                else
                    keep[#keep + 1] = slot
                end
            end
        end
    end
    return sell, keep
end

function Farm:VendorPreviewText()
    local sell, keep = self:BuildVendorPreview()
    local lines = self.Wipe(self.historyScratch)
    lines[#lines + 1] = "Sells this click:"
    if #sell == 0 then
        lines[#lines + 1] = "  nothing"
    else
        for i = 1, math.min(#sell, 12) do
            local slot = sell[i]
            lines[#lines + 1] = "  " .. (slot.link or ("item " .. tostring(slot.itemID)))
        end
    end
    lines[#lines + 1] = "Keeps:"
    if #keep == 0 then
        lines[#lines + 1] = "  session items worth more than vendor"
    else
        for i = 1, math.min(#keep, 8) do
            local slot = keep[i]
            lines[#lines + 1] = "  " .. (slot.link or ("item " .. tostring(slot.itemID)))
        end
    end
    return table.concat(lines, "\n")
end

function Farm:SellSessionLoot()
    if not self.merchantOpen then
        self.Print("Open a merchant to sell session loot.")
        return
    end
    if self.sellQueue or Fn.InCombatLocked() then
        return
    end
    local sell = self:BuildVendorPreview()
    local queue = {}
    for i = 1, #sell do
        local s = sell[i]
        queue[i] = { bag = s.bag, slot = s.slot, itemID = s.itemID, link = s.link, count = s.count }
    end
    self.sellQueue = queue
    self:SellNextBatch(queue)
end

function Farm:VendorSlotMatches(slot)
    if not (C_Container and C_Container.GetContainerItemInfo and C_Container.UseContainerItem) then
        return false
    end
    local ok, live = pcall(C_Container.GetContainerItemInfo, slot.bag, slot.slot)
    if not ok or Fn.ValueHidden(live) or type(live) ~= "table"
        or Fn.ValueHidden(live.isLocked) or live.isLocked or Fn.ValueHidden(live.hasNoValue) or live.hasNoValue
        or Fn.ValueHidden(live.itemID) or Fn.ValueHidden(live.hyperlink) or Fn.ValueHidden(live.stackCount) then
        return false
    end
    return live.itemID == slot.itemID and live.hyperlink == slot.link and live.stackCount == slot.count
end

function Farm:SellNextBatch(queue)
    if not queue or queue ~= self.sellQueue then
        return
    end
    if not self.merchantOpen or not self:IsActive() or Fn.InCombatLocked() then
        self.sellQueue = nil
        return
    end
    local sold = 0
    while sold < self.SELL_BATCH and #queue > 0 do
        local slot = table.remove(queue, 1)
        local stack = self:VendorStack(slot)
        if stack and self:VendorSlotMatches(slot) then
            -- Spend once, before the debounced inventory update or another click.
            stack.looted = 0
            pcall(C_Container.UseContainerItem, slot.bag, slot.slot)
            sold = sold + 1
        end
    end
    if #queue > 0 and C_Timer and C_Timer.After then
        C_Timer.After(0.25, function()
            Farm:SellNextBatch(queue)
        end)
    else
        self.sellQueue = nil
        self:RequestUI()
    end
end

function Farm:EnsureVendorButton()
    if self.vendorBtn then
        return self.vendorBtn
    end
    local parent = _G.MerchantFrame or UIParent
    local btn = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    btn:SetSize(118, 20)
    btn:SetText("Sell Session")
    btn:Hide()
    btn:SetScript("OnClick", function()
        Farm:SellSessionLoot()
    end)
    btn:SetScript("OnEnter", function(selfBtn)
        if FBT.ShowTooltip then
            FBT:ShowTooltip(selfBtn, "Sell Session Loot", Farm:VendorPreviewText(), 260)
        end
    end)
    btn:SetScript("OnLeave", function()
        FBT:HideTooltip()
    end)
    self.vendorBtn = btn
    return btn
end

function Farm:SyncVendorButton()
    local db = self.DB()
    local show = self.merchantOpen and db and db.farmVendorButton ~= false
    local btn = show and self:EnsureVendorButton() or self.vendorBtn
    if not btn then
        return
    end
    if not show then
        btn:Hide()
        return
    end
    local parent = _G.MerchantFrame or UIParent
    btn:SetParent(parent)
    btn:ClearAllPoints()
    if _G.MerchantFrame then
        btn:SetPoint("TOPRIGHT", MerchantFrame, "TOPRIGHT", -8, -28)
    else
        btn:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
    end
    btn:Show()
end

------------------------------------------------------------------------
-- Settings helpers used by the Farm / GPH tab
------------------------------------------------------------------------

function Farm:HistorySummary()
    local farm = self:CharDB()
    local hist = farm.history
    if type(hist) ~= "table" or #hist == 0 then
        return "No farm sessions recorded yet."
    end
    local lines = self.Wipe(self.historyScratch)
    local n = math.min(#hist, 8)
    for i = 1, n do
        local row = hist[i]
        if type(row) == "table" then
            local stamp = ""
            if date and row.date then
                stamp = date("%m/%d %H:%M", row.date) .. "  "
            end
            lines[#lines + 1] = string.format("%s%s  %s  %s  GPH %s",
                stamp,
                row.zone or "Unknown",
                self.FormatClock(row.duration or 0),
                self.FormatMoney(row.estimatedTotal or 0),
                self.FormatMoney(row.gph or 0))
        end
    end
    return table.concat(lines, "\n")
end

function Farm:StatusLine()
    self:EnsureCharTables()
    local state = self.session and self.session.state or "idle"
    if state == "running" then
        return "Farm session: running  " .. self.FormatClock(self:Elapsed())
    end
    if state == "paused" then
        return "Farm session: paused  " .. self.FormatClock(self:Elapsed())
    end
    return "Farm session: idle. Press Start to begin tracking."
end

function Farm:PrintStatus()
    local est = self:EstimatedLootValue()
    self.Print(string.format("Farm %s  |  GPH %s  |  safe %s  |  loot %s  |  %s  |  instances %d/%d",
        self.session and self.session.state or "idle",
        self.FormatMoney(self:GPH()),
        self.FormatMoney(self.session and self.session.safeGold or 0),
        self.FormatMoney(est),
        self.FormatClock(self:Elapsed()),
        self:LockoutCount(),
        self.LOCKOUT_CAP))
end

------------------------------------------------------------------------
-- Hooks into Core
------------------------------------------------------------------------

function Farm:InstallHooks()
    if self.hooksInstalled then
        return
    end
    self.hooksInstalled = true
    local orig = self.orig

    orig.LayoutStatsGrid = Fn.LayoutStatsGrid
    Fn.LayoutStatsGrid = function(...)
        -- Farm extra height is applied after the stats grid. Force a full
        -- stats layout whenever the extra strip is visible so drawer height
        -- is measured from the base grid, then extended once.
        if Farm:WantsExtra() then
            ui.gridLayoutWidth = nil
        end
        orig.LayoutStatsGrid(...)
        Farm:LayoutExtra()
    end

    orig.RefreshStats = FBT.RefreshStats
    FBT.RefreshStats = function(selfFBT, ...)
        orig.RefreshStats(selfFBT, ...)
        Farm:RefreshHUD()
    end

    orig.OnCardMouseDown = Fn.OnCardMouseDown
    Fn.OnCardMouseDown = function(frame, button)
        if button == "RightButton" and not Fn.IsOverStatsButton() then
            Farm:ToggleMenu(ui.card)
            return
        end
        return orig.OnCardMouseDown(frame, button)
    end

    orig.OnPanelMouseDown = Fn.OnPanelMouseDown
    Fn.OnPanelMouseDown = function(frame, button)
        if button == "RightButton" and not Fn.IsOverStatsButton() then
            Farm:ToggleMenu(ui.panel)
            return
        end
        return orig.OnPanelMouseDown(frame, button)
    end

    orig.SetStatsInteractive = Fn.SetStatsInteractive
    Fn.SetStatsInteractive = function(enabled)
        orig.SetStatsInteractive(enabled)
        if Farm.strip then
            Farm.strip:EnableMouse(enabled and true or false)
        end
        if ui.statGoldHour then
            ui.statGoldHour:EnableMouse(enabled and true or false)
        end
        if ui.statGoldSess then
            ui.statGoldSess:EnableMouse(enabled and true or false)
        end
        if Farm.lootButtons then
            for i = 1, #Farm.lootButtons do
                Farm.lootButtons[i]:EnableMouse(enabled and true or false)
            end
        end
    end

    orig.ApplyVisibility = FBT.ApplyVisibility
    FBT.ApplyVisibility = function(selfFBT, ...)
        orig.ApplyVisibility(selfFBT, ...)
        Farm:StopTickerIfIdle()
        Farm:SyncListening()
        if FBT.BG and FBT.BG.SyncListening then
            FBT.BG:SyncListening()
        end
    end

    orig.IsHoverOverUI = FBT.IsHoverOverUI
    FBT.IsHoverOverUI = function(selfFBT)
        if Farm:IsMenuOpen() then
            return true
        end
        if Farm.catcher and Farm.catcher:IsShown() then
            return true
        end
        return orig.IsHoverOverUI(selfFBT)
    end
end

------------------------------------------------------------------------
-- Events
------------------------------------------------------------------------

function Farm:OnEvent(event, ...)
    if event == "PLAYER_MONEY" then
        self:OnMoneyChanged()
    elseif event == "CHAT_MSG_LOOT" then
        local msg = ...
        self:OnLootMessage(msg)
    elseif event == "CHAT_MSG_COMBAT_XP_GAIN" then
        self:OnKill()
    elseif event == "MAIL_SHOW" or event == "AUCTION_HOUSE_SHOW" then
        self.mailAhUntil = GetTime() + 60
        self:DismissForPanel()
    elseif event == "MAIL_CLOSED" or event == "AUCTION_HOUSE_CLOSED" then
        self.mailAhUntil = GetTime() + self.MAIL_AH_GRACE
        self:SnapshotMoney()
    elseif event == "MERCHANT_SHOW" then
        self.merchantOpen = true
        self:DismissForPanel()
        self:SyncVendorButton()
    elseif event == "MERCHANT_CLOSED" then
        self.merchantOpen = false
        self.sellQueue = nil
        self:SyncVendorButton()
        self:SnapshotMoney()
    elseif event == "PLAYER_ENTERING_WORLD" or event == "ZONE_CHANGED_NEW_AREA" or event == "UPDATE_INSTANCE_INFO" then
        self:WatchDismissPanels()
        self:HookResetConfirm()
    elseif event == "ADDON_LOADED" then
        self:WatchDismissPanels()
    elseif event == "PLAYER_LOGOUT" then
        self:Persist()
    elseif event == "PLAYER_LOGIN" then
        self:RestoreSession()
        self:SnapshotMoney()
    end
end

function Farm:SyncListening()
    local f = self.eventFrame
    if not f then
        return
    end
    local on = not (FBT.db and FBT.db.enabled == false)
    if on == self.listening then
        return
    end
    self.listening = on
    if on then
        f:RegisterEvent("PLAYER_MONEY")
        f:RegisterEvent("CHAT_MSG_LOOT")
        f:RegisterEvent("CHAT_MSG_COMBAT_XP_GAIN")
        f:RegisterEvent("PLAYER_ENTERING_WORLD")
        f:RegisterEvent("PLAYER_LOGIN")
        f:RegisterEvent("PLAYER_LOGOUT")
        Fn.SafeRegisterEvent(f, "MAIL_SHOW")
        Fn.SafeRegisterEvent(f, "MAIL_CLOSED")
        Fn.SafeRegisterEvent(f, "AUCTION_HOUSE_SHOW")
        Fn.SafeRegisterEvent(f, "AUCTION_HOUSE_CLOSED")
        Fn.SafeRegisterEvent(f, "MERCHANT_SHOW")
        Fn.SafeRegisterEvent(f, "MERCHANT_CLOSED")
        Fn.SafeRegisterEvent(f, "ZONE_CHANGED_NEW_AREA")
        Fn.SafeRegisterEvent(f, "UPDATE_INSTANCE_INFO")
        Fn.SafeRegisterEvent(f, "ADDON_LOADED")
        return
    end
    self.sellQueue = nil
    self.merchantOpen = false
    f:UnregisterAllEvents()
    f:RegisterEvent("PLAYER_LOGOUT")
end

function Farm:Initialize()
    if self.initialized then
        return
    end
    self.initialized = true
    self:EnsureCharTables()
    local farm = self:CharDB()
    self.lastLockoutKey = farm.lastLockoutKey
    self:InstallHooks()
    self:EnsureHUD()
    self:RestoreSession()
    self:SnapshotMoney()
    self:HookResetConfirm()
    self:WatchDismissPanels()

    local f = CreateFrame("Frame")
    f:RegisterEvent("PLAYER_MONEY")
    f:RegisterEvent("CHAT_MSG_LOOT")
    f:RegisterEvent("CHAT_MSG_COMBAT_XP_GAIN")
    f:RegisterEvent("PLAYER_ENTERING_WORLD")
    f:RegisterEvent("PLAYER_LOGIN")
    f:RegisterEvent("PLAYER_LOGOUT")
    Fn.SafeRegisterEvent(f, "MAIL_SHOW")
    Fn.SafeRegisterEvent(f, "MAIL_CLOSED")
    Fn.SafeRegisterEvent(f, "AUCTION_HOUSE_SHOW")
    Fn.SafeRegisterEvent(f, "AUCTION_HOUSE_CLOSED")
    Fn.SafeRegisterEvent(f, "MERCHANT_SHOW")
    Fn.SafeRegisterEvent(f, "MERCHANT_CLOSED")
    Fn.SafeRegisterEvent(f, "ZONE_CHANGED_NEW_AREA")
    Fn.SafeRegisterEvent(f, "UPDATE_INSTANCE_INFO")
    Fn.SafeRegisterEvent(f, "ADDON_LOADED")
    f:SetScript("OnEvent", function(_, event, ...)
        Farm:OnEvent(event, ...)
    end)
    self.eventFrame = f
    self.listening = true
    self:SyncListening()

    local core = self.Core()
    if core and core.RegisterCallback then
        core:RegisterCallback("XIUS_INVENTORY_UPDATED", Farm, Farm.OnInventoryUpdated)
        if core.UseService then
            core:UseService("InventoryCache")
        end
    end
    self:RequestUI()
end

------------------------------------------------------------------------
-- Public FBT entry points
------------------------------------------------------------------------

function FBT:StartFarmSession()
    Farm:StartSession()
end

function FBT:PauseFarmSession()
    Farm:PauseSession()
end

function FBT:ResumeFarmSession()
    Farm:ResumeSession()
end

function FBT:NewFarmSession()
    Farm:NewSession()
end

function FBT:ResetFarmSession()
    Farm:ResetSession()
end

function FBT:PrintFarmStatus()
    Farm:PrintStatus()
end

local loader = CreateFrame("Frame")
loader:RegisterEvent("ADDON_LOADED")
loader:SetScript("OnEvent", function(self, event, name)
    if event == "ADDON_LOADED" and name == addonName then
        Farm:Initialize()
        self:UnregisterEvent("ADDON_LOADED")
    end
end)

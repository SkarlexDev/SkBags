local _, ns = ...
local UI, COLORS, Bags = ns.UI, ns.COLORS, ns.Bags

local PAD, TOP = 10, 90
local db -- ns.bagsDB after login
local buttons, viewButtons, filterButtons, bagButtons = {}, {}, {}, {}
local items, slotList, waiting, blizzard = {}, {}, {}, {}
local filter, hoverBag, search
local dirty, renderQueued, syncQueued = true, false, false

local win = UI.Window("SkBagsFrame")
Bags.window = win

-- Data ------------------------------------------------------
local function Scan()
    wipe(items)
    wipe(slotList)
    local free, total = 0, 0
    for bag = Enum.BagIndex.Backpack, Enum.BagIndex.ReagentBag do
        local slots = C_Container.GetContainerNumSlots(bag)
        total = total + slots
        free = free + (C_Container.GetContainerNumFreeSlots(bag) or 0)
        for slot = 1, slots do
            local item = ns.ReadItem(bag, slot)
            slotList[#slotList + 1] = { bag = bag, slot = slot, item = item }
            if item then
                item.bag, item.slot = bag, slot
                items[#items + 1] = item
                if item.pending then
                    waiting[item.id] = true
                    C_Item.RequestLoadItemDataByID(item.id)
                end
            end
        end
    end
    return free, total
end

local function Snapshot()
    local old = db.chars[ns.charKey]
    if #slotList == 0 or (#items == 0 and old) then return end
    local list = {}
    for i, e in ipairs(slotList) do
        local it = e.item
        list[i] = it and { id = it.id, link = it.link, name = it.name, icon = it.icon, count = it.count,
            quality = it.quality, ilvl = it.ilvl, boe = it.boe, cat = it.cat } or false
    end
    db.chars[ns.charKey] = { name = ns.playerName, realm = GetRealmName(),
        class = select(2, UnitClass("player")), money = GetMoney(), time = time(), slots = list }
end

local function SellJunk()
    if not (MerchantFrame and MerchantFrame:IsShown()) then print("SkBags: open a vendor first.") return end
    local sold = 0
    for _, item in ipairs(items) do
        if item.cat == "Junk" and not item.noValue and not item.locked and sold < 12 then
            C_Container.UseContainerItem(item.bag, item.slot)
            sold = sold + 1
        end
    end
    print("SkBags: sold " .. sold .. " junk stacks.")
end

-- Fading: search, category filter and bag hover ------------
local function Alpha(bag, item)
    local match = ns.MatchTerms(search.terms, item)
    if hoverBag and bag ~= hoverBag then match = false end
    if filter and (not item or item.cat ~= filter) then match = false end
    return match and 1 or db.dim
end

local function Dim()
    if not db then return end
    for _, b in ipairs(buttons) do
        if b.bag then b.holder:SetAlpha(Alpha(b.bag, b.item)) end
    end
    for _, b in ipairs(viewButtons) do
        if b:IsShown() then b:SetAlpha(Alpha(nil, b.item)) end
    end
end

-- Header ----------------------------------------------------
local title = UI.Text(win, 16)
title:SetPoint("TOPLEFT", PAD, -12)
local close = UI.Button(win, "X", 22, function() CloseAllBags() end, 22)
close:SetPoint("TOPRIGHT", -PAD, -7)
local config = UI.IconButton(win, "Trade_Engineering", 22, "Settings", function() Bags.ToggleSettings() end)
config:SetPoint("RIGHT", close, "LEFT", -5, 0)
local money = UI.Text(win, 14)
money:SetPoint("RIGHT", config, "LEFT", -8, 0)
local footer = UI.Text(win, 13)
footer:SetPoint("TOPRIGHT", -PAD, -67)

local bagBar, altPanel, advanced, ToggleAdvanced
local bagToggle = UI.IconButton(win, "INV_Misc_Bag_07", 24, "Show / hide bags", function()
    if Bags.viewing then return end
    db.showBags = not db.showBags
    bagBar:SetShown(db.showBags)
end)
bagToggle:SetPoint("TOPRIGHT", -PAD, -34)
local altButton = UI.IconButton(win, "INV_Misc_GroupLooking", 24, "Characters and gold", function() Bags.ToggleCharacters() end)
altButton:SetPoint("RIGHT", bagToggle, "LEFT", -5, 0)
local sortButton = UI.IconButton(win, "INV_Pet_Broom", 24, "Sort bags", function() Bags.Sort() end)
sortButton:SetPoint("RIGHT", altButton, "LEFT", -5, 0)
local sellButton = UI.IconButton(win, "INV_Misc_Coin_02", 24, "Sell junk (vendor)", SellJunk)
sellButton:SetPoint("RIGHT", sortButton, "LEFT", -5, 0)
local backButton = UI.Button(win, "Back", 53, function()
    Bags.viewing = nil
    Bags.Render()
    Bags.UpdateCharLists()
end, 24)
backButton:SetPoint("RIGHT", altButton, "LEFT", -5, 0)
backButton:Hide()

local advButton = UI.IconButton(win, "INV_Misc_Spyglass_03", 24, "Advanced search", function()
    altPanel:Hide()
    ToggleAdvanced()
end)
advButton:SetPoint("RIGHT", sellButton, "LEFT", -5, 0)
search = UI.SearchBox(win, "Search...", Dim)
search:SetHeight(24)
search:SetPoint("TOPLEFT", PAD, -34)
search:SetPoint("RIGHT", advButton, "LEFT", -6, 0)
advanced, ToggleAdvanced = ns.NewAdvanced(win, search)
advanced:SetPoint("TOPRIGHT", win, "TOPLEFT", -4, 0)

local function UpdateFilters()
    for name, b in pairs(filterButtons) do UI.Highlight(b, filter == name) end
    Dim()
end
for i, cat in ipairs(ns.CATEGORIES) do
    local b = UI.IconButton(win, cat[2], 20, cat[1], function()
        filter = filter ~= cat[1] and cat[1] or nil
        UpdateFilters()
    end)
    b:SetPoint("TOPLEFT", PAD + (i - 1) * 23, -63)
    filterButtons[cat[1]] = b
end

-- Bag bar ---------------------------------------------------
bagBar = UI.Panel(win)
bagBar:SetSize(5 * 34 + 6, 40)
bagBar:SetPoint("BOTTOMLEFT", win, "TOPLEFT", 0, 4)
for i = 1, 5 do
    local bag = Enum.BagIndex.Backpack + i
    local function InventorySlot() return C_Container.ContainerIDToInventoryID(bag) end
    local b = UI.IconButton(bagBar, "INV_Misc_Bag_08", 32, nil, function()
        if CursorHasItem() then PutItemInBag(InventorySlot()) else PickupBagFromSlot(InventorySlot()) end
    end)
    b:SetPoint("LEFT", 4 + (i - 1) * 34, 0)
    b:RegisterForDrag("LeftButton")
    b:SetScript("OnDragStart", function() PickupBagFromSlot(InventorySlot()) end)
    b:SetScript("OnReceiveDrag", function() PutItemInBag(InventorySlot()) end)
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetFrameStrata("TOOLTIP")
        if not GameTooltip:SetInventoryItem("player", InventorySlot()) then GameTooltip:SetText("Empty bag slot") end
        GameTooltip:Show()
        hoverBag = bag
        Dim()
    end)
    b:SetScript("OnLeave", function()
        GameTooltip_Hide()
        hoverBag = nil
        Dim()
    end)
    bagButtons[bag] = b
end

-- Characters popup ------------------------------------------
altPanel = UI.Panel(win)
altPanel:SetWidth(290)
altPanel:SetFrameStrata("DIALOG")
altPanel:SetClampedToScreen(true)
altPanel:EnableMouse(true)
altPanel:SetPoint("TOPRIGHT", win, "TOPLEFT", -4, 0)
altPanel:Hide()
local altTitle = UI.Text(altPanel, 13)
altTitle:SetPoint("TOPLEFT", 8, -7)
altTitle:SetText("Characters")
UI.Button(altPanel, "X", 16, function() altPanel:Hide() end, 16):SetPoint("TOPRIGHT", -6, -5)
local altList = Bags.NewCharList(altPanel, 278, 8)
altList:SetPoint("TOPLEFT", 6, -26)

function Bags.ToggleCharacters()
    if altPanel:IsShown() then altPanel:Hide() return end
    advanced:Hide()
    local count = 0
    for _ in pairs(db.chars) do count = count + 1 end
    local shown = math.max(1, math.min(count, 8))
    altList:SetHeight(shown * Bags.ROW + 18)
    altPanel:SetHeight(shown * Bags.ROW + 50)
    altPanel:Show()
    altList:Update()
end

-- Item buttons ----------------------------------------------
local function CreatePool()
    if InCombatLockdown() then return end
    for i = #buttons + 1, 240 do
        buttons[i] = ns.NewLiveButton(win, "SkBagsItem" .. i)
    end
end

local function Fill(b, entry)
    local item = entry.item
    b.item = item
    ns.AssignSlot(b, entry.bag, entry.slot)
    local isMaterial = item and (item.class == Enum.ItemClass.Tradegoods or item.class == Enum.ItemClass.Recipe)
    if db.reagentBorders and Bags.IsReagentBag(entry.bag) then
        ns.PaintItem(b.art, item, db, 0.22, 0.88, 0.78)
    elseif db.materialBorders and isMaterial then
        ns.PaintItem(b.art, item, db, 0.91, 0.72, 0.29)
    else
        ns.PaintItem(b.art, item, db)
    end
    b.holder:Show()
    b:Show()
    if b.Cooldown then
        CooldownFrame_Set(b.Cooldown, C_Container.GetContainerItemCooldown(entry.bag, entry.slot))
    end
end

local function Place(frame, i)
    local cell = db.size + db.gap
    frame:SetSize(db.size, db.size)
    frame:ClearAllPoints()
    frame:SetPoint("TOPLEFT", win, "TOPLEFT",
        PAD + ((i - 1) % db.width) * cell, -TOP - math.floor((i - 1) / db.width) * cell)
end

-- Render ----------------------------------------------------
function Bags.Render()
    local r, g, bl = unpack(COLORS.background)
    win:SetBackdropColor(r, g, bl, db.opacity)
    money:SetShown(db.showMoney)
    footer:SetShown(db.showFree)
    local free, total = Scan()
    Snapshot()

    local alt = Bags.viewing and db.chars[Bags.viewing]
    local n, gold = 0, GetMoney()
    if alt then
        n, free, total, gold = #alt.slots, 0, #alt.slots, alt.money
        for i, item in ipairs(alt.slots) do
            local b = viewButtons[i] or ns.NewViewButton(win)
            viewButtons[i] = b
            b.item = item or nil
            Place(b, i)
            ns.PaintItem(b.art, b.item, db)
            if not item then free = free + 1 end
            b:Show()
        end
    else
        n = math.min(#slotList, #buttons)
        for i = 1, n do
            Place(buttons[i].holder, i)
            Fill(buttons[i], slotList[i])
        end
    end
    for i = (alt and 1 or n + 1), #buttons do
        buttons[i].item, buttons[i].bag = nil, nil
        buttons[i].holder:Hide()
    end
    for i = (alt and n + 1 or 1), #viewButtons do viewButtons[i]:Hide() end

    local cell = db.size + db.gap
    local height = TOP + math.ceil(n / db.width) * cell + PAD
    win:SetSize(PAD * 2 + db.width * cell - db.gap, height)
    win:SetScale(math.min(db.scale, UIParent:GetHeight() * 0.88 / (height + 44)))
    bagBar:SetShown(db.showBags and not alt)
    sortButton:SetShown(not alt)
    sellButton:SetShown(not alt)
    bagToggle:SetShown(not alt)
    backButton:SetShown(alt and true or false)
    for bag, b in pairs(bagButtons) do
        b.icon:SetTexture(GetInventoryItemTexture("player", C_Container.ContainerIDToInventoryID(bag))
            or ns.ICONS .. "INV_Misc_Bag_08")
        b.icon:SetDesaturated(C_Container.GetContainerNumSlots(bag) == 0)
    end
    title:SetText(ns.ClassName(alt or db.chars[ns.charKey]
        or { name = ns.playerName, realm = GetRealmName() }, ns.isLegacy))
    footer:SetText(("%d / %d free"):format(free, total))
    money:SetText(ns.Money(gold))
    UpdateFilters()
    dirty = false
end

local function Queue()
    dirty = true
    if renderQueued or not db or not win:IsShown() then return end
    renderQueued = true
    C_Timer.After(0, function()
        renderQueued = false
        Bags.Render()
    end)
end

function Bags.ResetPosition()
    db.x, db.y = nil, nil
    win:ClearAllPoints()
    win:SetPoint("BOTTOMRIGHT", UIParent, "BOTTOMRIGHT", -40, 110)
end

-- Window scripts --------------------------------------------
win:SetScript("OnShow", function() if dirty then Bags.Render() end end)
win:SetScript("OnHide", function()
    altPanel:Hide()
    advanced:Hide()
    Bags.HideSettings()
    Bags.HideConfirm()
    if Bags.viewing then
        Bags.viewing = nil
        Queue()
    end
end)
win:SetScript("OnDragStart", function(self) if not db.locked then self:StartMoving() end end)
win:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    self:SetUserPlaced(false)
    db.x, db.y = self:GetRight() - UIParent:GetRight() / self:GetScale(), self:GetBottom()
    self:ClearAllPoints()
    self:SetPoint("BOTTOMRIGHT", UIParent, "BOTTOMRIGHT", db.x, db.y)
end)

-- Item tooltip counts ---------------------------------------
local function CountOn(c, id)
    local n = 0
    for _, it in ipairs(c.slots or {}) do
        if it and (it.id or tonumber((it.link or ""):match("item:(%d+)"))) == id then n = n + (it.count or 1) end
    end
    return n
end
if TooltipDataProcessor then
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tooltip, data)
        if tooltip ~= GameTooltip or not (db and db.tooltipCounts) then return end
        local id = ns.SafeNum(data and data.id, nil)
        if not id then return end
        local total, lines = 0, 0
        for key, c in pairs(db.chars) do
            local n = key == ns.charKey and C_Item.GetItemCount(id) or CountOn(c, id)
            if n > 0 then
                tooltip:AddDoubleLine(ns.ClassName(c), n)
                total, lines = total + n, lines + 1
            end
        end
        if lines > 1 then tooltip:AddDoubleLine("Total", total) end
    end)
end

-- Blizzard bag takeover: our window mirrors their open state
local function Sync()
    syncQueued = false
    local open = false
    for _, f in ipairs(blizzard) do
        if f:IsShown() then open = true end
    end
    win:SetShown(open)
end
local function QueueSync()
    if syncQueued then return end
    syncQueued = true
    C_Timer.After(0, Sync)
end
local function TakeOver()
    local hidden = CreateFrame("Frame")
    hidden:Hide()
    local frames = { ContainerFrameCombinedBags }
    for i = 1, 13 do frames[#frames + 1] = _G["ContainerFrame" .. i] end
    for _, f in pairs(frames) do
        blizzard[#blizzard + 1] = f
        f:SetParent(hidden)
        hooksecurefunc(f, "Show", QueueSync)
        hooksecurefunc(f, "Hide", QueueSync)
        hooksecurefunc(f, "SetShown", QueueSync)
    end
    for _, name in ipairs({ "ToggleAllBags", "OpenAllBags", "CloseAllBags", "ToggleBackpack",
        "ToggleBag", "OpenBackpack", "CloseBackpack", "OpenBag", "CloseBag" }) do
        if _G[name] then hooksecurefunc(name, QueueSync) end
    end
end

-- Events ----------------------------------------------------
ns.On("PLAYER_LOGIN", function()
    db = ns.bagsDB
    win:SetUserPlaced(false)
    win:ClearAllPoints()
    win:SetPoint("BOTTOMRIGHT", UIParent, "BOTTOMRIGHT", db.x or -40, db.y or 110)
    CreatePool()
    TakeOver()
end)
for _, event in ipairs({ "PLAYER_ENTERING_WORLD", "BAG_UPDATE_DELAYED", "ITEM_LOCK_CHANGED" }) do
    ns.On(event, Queue)
end
ns.On("PLAYER_REGEN_ENABLED", function()
    CreatePool()
    Queue()
end)
ns.On("GET_ITEM_INFO_RECEIVED", function(_, id)
    if waiting[id] then
        waiting[id] = nil
        Queue()
    end
end)
ns.On("PLAYER_MONEY", function()
    if db and not Bags.viewing then money:SetText(ns.Money(GetMoney())) end
end)
ns.On("BAG_UPDATE_COOLDOWN", function()
    if not win:IsShown() or Bags.viewing then return end
    for _, b in ipairs(buttons) do
        if b.bag and b.Cooldown then
            CooldownFrame_Set(b.Cooldown, C_Container.GetContainerItemCooldown(b.bag, b:GetID()))
        end
    end
end)
ns.On("MERCHANT_SHOW", function()
    if db.autoSell then
        C_Timer.After(0.2, function()
            Scan()
            SellJunk()
            Queue()
        end)
    end
end)
ns.On("PLAYER_LOGOUT", function()
    Scan()
    Snapshot()
end)
ns.SKLib:RegisterThemeCallback("SkBags", function()
    search:SetTextColor(unpack(COLORS.text))
    Queue()
end)

local _, ns = ...
local UI, COLORS, Bank = ns.UI, ns.COLORS, ns.Bank

local TOPBAR, BOTTOM, GAP = 106, 76, 3
local db -- ns.bankDB after login
local frame, title, status, hint, search, advanced, ToggleAdvanced
local sortButton, reagentButton, withdrawReagentButton, depositItemsButton, withdrawItemsButton, buyButton, modal, cfg, bagSlots, hoverBag
local warbandText, depositButton, withdrawButton, depositAllButton, withdrawAllButton
local buttons, tabButtons, typeButtons, entries = {}, {}, {}, {}
local syncQueued = false

local function Dim()
    for _, b in ipairs(buttons) do
        if b.holder:IsShown() then
            local match = ns.MatchTerms(search.terms, b.item) and (not hoverBag or b.bag == hoverBag)
            b.holder:SetAlpha(match and 1 or db.dim)
        end
    end
end

local function SelectTab(i)
    db.allTabs = i == 0
    if i > 0 then Bank.View().tab = i end
    Bank.View().offset = 0
    Bank.Refresh()
end

local function TabButton(i)
    if tabButtons[i] then return tabButtons[i] end
    local b = UI.Button(frame, "", 92, function() SelectTab(i) end, 24)
    b:SetPoint("TOPLEFT", 12 + i * 96, -76)
    b.text = UI.Text(b, 12)
    b.text:SetPoint("CENTER")
    b.text:SetWidth(84)
    b.text:SetWordWrap(false)
    tabButtons[i] = b
    return b
end

local function SlotButton(i)
    if buttons[i] then return buttons[i] end
    local b = ns.NewLiveButton(frame, "SkBankSlot" .. i)
    b:HookScript("OnEnter", function(self)
        if not self.bag then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetBagItem(self.bag, self:GetID())
        GameTooltip:Show()
    end)
    b:HookScript("OnLeave", GameTooltip_Hide)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:RegisterForDrag("LeftButton")
    buttons[i] = b
    return b
end

local function RefreshFooter()
    if not ns.hasWarband then return end
    local gold = Bank.WarbandGold()
    warbandText:SetShown(Bank.open)
    warbandText:SetText("Warband  " .. (gold and ns.Money(gold) or "?"))
    local function Can(fn)
        if not Bank.open then return false end
        local ok, result = pcall(fn, Enum.BankType.Account)
        return not ok or result ~= false
    end
    local canDeposit, canWithdraw = Can(C_Bank.CanDepositMoney), Can(C_Bank.CanWithdrawMoney)
    depositButton:SetShown(canDeposit)
    depositAllButton:SetShown(canDeposit)
    withdrawButton:SetShown(canWithdraw)
    withdrawAllButton:SetShown(canWithdraw)
end

function Bank.Refresh()
    if not (frame and frame:IsShown()) then return end
    local cell = db.slotSize + GAP
    local cols, rows = db.columns, db.rows
    local top, bottom = TOPBAR, BOTTOM
    if ns.isForever then
        -- no tabs: one grid, only as tall as the bank needs
        top, bottom, db.allTabs = 76, 92, true
        local total = 0
        local saved = Bank.CurrentData()
        for _, tab in ipairs(saved and saved.tabs or {}) do total = total + #tab.slots end
        rows = math.max(3, math.min(rows, math.ceil(total / cols)))
    end
    local width, height = cols * cell + 21, top + rows * cell + bottom
    frame:SetSize(width, height)
    frame:SetScale(math.min(db.scale, UIParent:GetHeight() * 0.94 / height, UIParent:GetWidth() * 0.94 / width))
    local bg = COLORS.background
    frame:SetBackdropColor(bg[1], bg[2], bg[3], db.opacity)

    local view, data = Bank.View(), Bank.CurrentData()
    local tabs = data and data.tabs or {}
    view.tab = math.max(1, math.min(view.tab, #tabs))
    title:SetText(Bank.type == "warband" and "Warband Bank" or "Bank")
    for kind, b in pairs(typeButtons) do UI.Highlight(b, Bank.type == kind) end

    for i = 0, math.max(#tabs, #tabButtons) do
        local b = TabButton(i)
        b:SetShown(not ns.isForever and #tabs > 0 and i <= #tabs)
        if i <= #tabs then
            b.text:SetText(i == 0 and "All tabs" or tabs[i].name or ("Tab " .. i))
            UI.Highlight(b, i == (db.allTabs and 0 or view.tab))
        end
    end
    if Bank.drawer:IsShown() then Bank.drawer:Update(tabs) end

    wipe(entries)
    local free = 0
    for index, tab in ipairs(tabs) do
        if db.allTabs or index == view.tab then
            for slot = 1, #tab.slots do
                local item = tab.slots[slot] or nil
                entries[#entries + 1] = { bag = tab.id, slot = slot, item = item }
                if not item then free = free + 1 end
            end
        end
    end
    view.offset = math.max(0, math.min(view.offset, math.ceil(#entries / cols) - rows))

    local visible = cols * rows
    for i = 1, math.max(visible, #buttons) do
        local e = i <= visible and entries[view.offset * cols + i]
        local b = buttons[i] or (e and SlotButton(i))
        if e then
            b.item = e.item
            ns.AssignSlot(b, e.bag, e.slot)
            if b.SetBagID then pcall(b.SetBagID, b, e.bag) end
            ns.PaintItem(b.art, e.item, db)
            b.holder:SetSize(db.slotSize, db.slotSize)
            b.holder:ClearAllPoints()
            b.holder:SetPoint("TOPLEFT", frame, "TOPLEFT", 12 + ((i - 1) % cols) * cell,
                -top - math.floor((i - 1) / cols) * cell)
            b.holder:Show()
            b:Show()
        elseif b then
            b.bag, b.item = nil, nil
            b.holder:Hide()
        end
    end

    hint:SetShown(#tabs == 0)
    if Bank.open then
        hint:SetText("No bank tab yet. Click Buy tab (on WoW Forever the first one is free).")
    else
        hint:SetText("Open a banker to use live bank slots.")
    end
    status:SetText(#tabs > 0 and ("%d / %d free%s"):format(free, #entries,
        Bank.open and "  |cff40ff40live|r" or "") or "")
    sortButton:SetShown(Bank.open)
    reagentButton:SetShown(Bank.open)
    withdrawReagentButton:SetShown(Bank.open)
    local warbandItems = Bank.open and Bank.type == "warband"
    if ns.hasWarband then
        depositItemsButton:SetShown(warbandItems)
        withdrawItemsButton:SetShown(warbandItems)
    end
    if bagSlots then
        if Bank.open and #tabs == 0 then hint:SetText("No bank yet. Click Purchase (the first one is free).") end
        bagSlots:Update(tabs)
    elseif buyButton and not InCombatLockdown() then
        local kind = Bank.Kind()
        local canBuy = Bank.open and C_Bank.CanPurchaseBankTab(kind) and not C_Bank.HasMaxBankTabs(kind)
        buyButton:SetAttribute("overrideBankType", kind)
        buyButton:SetShown(canBuy and true or false)
        buyButton:ClearAllPoints()
        if #tabs == 0 then
            buyButton:SetPoint("TOP", hint, "BOTTOM", 0, -12)
        elseif warbandItems then
            buyButton:SetPoint("RIGHT", depositItemsButton, "LEFT", -6, 0)
        else
            buyButton:SetPoint("BOTTOMRIGHT", -12, 40)
        end
    end
    RefreshFooter()
    Dim()
end

local function BuildSettings()
    cfg = ns.NewSettings("SkBank settings", function() return db end, Bank.Refresh)
    cfg:Page("Layout")
    cfg:Stepper("Columns", "columns", 14, 24, 1)
    cfg:Stepper("Rows", "rows", 6, 14, 1)
    cfg:Stepper("Slot size", "slotSize", 32, 48, 2)
    cfg:Stepper("Window scale", "scale", 0.6, 1.4, 0.05, true)
    cfg:Stepper("Background opacity", "opacity", 0.2, 1, 0.1, true)
    cfg:Stepper("Search fade", "dim", 0, 0.6, 0.1, true)
    cfg:Page("Display")
    cfg:Toggle("Item level", "showLevel")
    cfg:Toggle("Stack count", "showCount")
    cfg:Toggle("Quality borders", "qualityBorders")
    cfg:Toggle("All tabs together", "allTabs")
    cfg:Toggle("Lock window", "locked")
    cfg:FooterButton("Theme colors", 10, function() SlashCmdList.SKLIB() end)
end

-- Right-click in the bags is Blizzard code: it deposits into the bank type selected
-- on the (hidden) Blizzard frame, so that frame has to follow our selection.
local function SyncBlizzardTab()
    if not (ns.hasWarband and Bank.open and frame and frame:IsShown()) then return end
    if not (BankFrame and BankFrame.SetTab) then return end
    local id
    if Bank.type == "warband" then id = BankFrame.accountBankTabID else id = BankFrame.characterBankTabID end
    if id then pcall(BankFrame.SetTab, BankFrame, id) end
end

local function SelectBank(kind)
    Bank.type = kind
    SyncBlizzardTab()
    Bank.editor:Hide()
    Bank.Refresh()
end

local function Build()
    frame = UI.Window("SkBankFrame")
    frame:SetPoint(unpack(db.point or { "CENTER" }))
    frame:SetScript("OnDragStart", function(self) if not db.locked then self:StartMoving() end end)
    frame:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        self:SetUserPlaced(false)
        self.restorePoint = nil
        local point, _, _, x, y = self:GetPoint(1)
        db.point = { point, x, y }
    end)
    tinsert(UISpecialFrames, "SkBankFrame")
    frame:SetScript("OnHide", function()
        cfg:Hide()
        if modal then modal:Hide() end
        advanced:Hide()
        Bank.drawer:Hide()
        Bank.editor:Hide()
        if Bank.open and db.replaceBank then pcall(C_Bank.CloseBankFrame) end
    end)
    frame:EnableMouseWheel(true)
    frame:SetScript("OnMouseWheel", function(_, delta)
        Bank.View().offset = Bank.View().offset - delta
        Bank.Refresh()
    end)

    title, status, hint = UI.Text(frame, 18), UI.Text(frame, 13), UI.Text(frame, 14)
    title:SetPoint("TOPLEFT", 12, -13)
    status:SetPoint("BOTTOMLEFT", 12, 44)
    hint:SetPoint("CENTER")
    hint:SetText("Open a banker to use live bank slots.")

    -- header
    local close = UI.Button(frame, "X", 26, function() frame:Hide() end)
    close:SetPoint("TOPRIGHT", -10, -9)
    BuildSettings()
    local config = UI.IconButton(frame, "Trade_Engineering", 26, "Settings", function() cfg:Open() end)
    config:SetPoint("RIGHT", close, "LEFT", -5, 0)
    Bank.drawer = Bank.BuildTabsDrawer(frame)
    Bank.editor = Bank.BuildTabEditor(frame)
    local tabsToggle = UI.IconButton(frame, "INV_Misc_Bag_07", 26, "Show / hide tabs", function()
        if Bank.drawer:IsShown() then
            Bank.drawer:Hide()
        else
            Bank.drawer:Show()
            Bank.Refresh()
        end
    end)
    tabsToggle:SetPoint("RIGHT", config, "LEFT", -6, 0)
    typeButtons.character = UI.Button(frame, "Bank", 88, function() SelectBank("character") end)
    typeButtons.character:SetPoint("TOPLEFT", 140, -9)
    if ns.hasWarband then
        typeButtons.warband = UI.Button(frame, "Warband", 88, function() SelectBank("warband") end)
        typeButtons.warband:SetPoint("LEFT", typeButtons.character, "RIGHT", 6, 0)
    end

    -- toolbar: same search components as the bags, with their own state
    search = UI.SearchBox(frame, "Search...", Dim)
    search:SetPoint("TOPLEFT", 12, -44)
    advanced, ToggleAdvanced = ns.NewAdvanced(frame, search)
    advanced:SetPoint("TOPLEFT", frame, "TOPRIGHT", 4, 0) -- opens outside, on the right
    advanced:SetFrameStrata("DIALOG")
    local restore
    advanced:SetScript("OnShow", function(self)
        -- no room on the right: slide the bank window left while the panel is open
        local screen = UIParent:GetWidth() * UIParent:GetEffectiveScale() / frame:GetEffectiveScale()
        local right, bottom = frame:GetRight(), frame:GetBottom()
        local overflow = right and right + self:GetWidth() + 8 - screen or 0
        if overflow <= 0 then return end
        local point, _, relative, x, y = frame:GetPoint(1)
        restore = { point, UIParent, relative, x, y }
        local left = math.max(0, frame:GetLeft() - overflow)
        frame:ClearAllPoints()
        frame:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", left, bottom)
    end)
    advanced:SetScript("OnHide", function()
        if not restore then return end
        frame:ClearAllPoints()
        frame:SetPoint(unpack(restore))
        restore = nil
    end)
    local advButton = UI.IconButton(frame, "INV_Misc_Spyglass_03", 26, "Advanced search", function() ToggleAdvanced() end)
    sortButton = UI.Button(frame, "Sort", 70, function() if C_Container.SortBank then
            pcall(C_Container.SortBank, Bank.Kind())
        else
            pcall(C_Container.SortBankBags)
        end end)
    sortButton:SetPoint("TOPRIGHT", -12, -44)
    reagentButton = UI.Button(frame, "Deposit reagents", 128, Bank.DepositReagents)
    reagentButton:SetPoint("RIGHT", sortButton, "LEFT", -6, 0)
    withdrawReagentButton = UI.Button(frame, "Withdraw reagents", 136, Bank.WithdrawReagents)
    withdrawReagentButton:SetPoint("RIGHT", reagentButton, "LEFT", -6, 0)
    advButton:SetPoint("RIGHT", withdrawReagentButton, "LEFT", -6, 0)
    search:SetPoint("RIGHT", advButton, "LEFT", -6, 0) -- the box takes the space that is left

    if ns.hasWarband then
        withdrawItemsButton = UI.Button(frame, "Withdraw items", 112, Bank.WithdrawItems, 24)
        withdrawItemsButton:SetPoint("BOTTOMRIGHT", -12, 40)
        depositItemsButton = UI.Button(frame, "Deposit items", 104, Bank.DepositItems, 24)
        depositItemsButton:SetPoint("RIGHT", withdrawItemsButton, "LEFT", -6, 0)
    end

    -- footer: warband gold
    if ns.hasWarband then
        modal = Bank.BuildGoldModal(frame)
        local function All(fn, amount)
            if Bank.open and amount and amount > 0 then pcall(fn, Enum.BankType.Account, amount) end
        end
        withdrawAllButton = UI.Button(frame, "Withdraw All", 96, function() All(C_Bank.WithdrawMoney, Bank.WarbandGold()) end)
        withdrawAllButton:SetPoint("BOTTOMRIGHT", -12, 10)
        depositAllButton = UI.Button(frame, "Deposit All", 92, function() All(C_Bank.DepositMoney, GetMoney()) end)
        depositAllButton:SetPoint("RIGHT", withdrawAllButton, "LEFT", -6, 0)
        withdrawButton = UI.Button(frame, "Withdraw", 84, function() modal:Open(true) end)
        withdrawButton:SetPoint("RIGHT", depositAllButton, "LEFT", -6, 0)
        depositButton = UI.Button(frame, "Deposit", 84, function() modal:Open(false) end)
        depositButton:SetPoint("RIGHT", withdrawButton, "LEFT", -6, 0)
        warbandText = UI.Text(frame, 14)
        warbandText:SetPoint("BOTTOMLEFT", 12, 15)
    end

    -- buying a tab is protected: only Blizzard's secure template may do it
    local ok, buy = pcall(CreateFrame, "Button", nil, frame,
        "UIPanelButtonTemplate, BankPanelPurchaseButtonScriptTemplate")
    if ok then
        buyButton = buy
        buy:SetSize(96, 24)
        buy:SetPoint("BOTTOMRIGHT", -12, 40)
        for _, region in ipairs({ buy:GetRegions() }) do
            if region:IsObjectType("Texture") then region:SetAlpha(0) end
        end
        UI.Background(buy)
        UI.Border(buy)(unpack(COLORS.accent))
        buy:SetText("Buy tab")
        buy:Hide()
    end

    if ns.isForever then
        tabsToggle:Hide()
        for _, b in pairs(typeButtons) do b:Hide() end -- only one bank, no warband
        status:ClearAllPoints()
        status:SetPoint("BOTTOMRIGHT", -12, 17)
        bagSlots = Bank.BuildBagSlots(frame, buyButton, function(bag)
            hoverBag = bag
            Dim()
        end)
    end
end

local function Open()
    if not frame then Build() end
    db.allTabs = true
    frame:Show()
    Bank.Refresh()
    C_Timer.After(0, SyncBlizzardTab) -- after Blizzard has set up its own frame
end

local function Sync()
    syncQueued = false
    if not (Bank.open and db) then return end
    Bank.Save()
    Bank.Refresh()
end

local function QueueSync()
    if not Bank.open or syncQueued then return end
    syncQueued = true
    C_Timer.After(0.05, Sync)
end

ns.On("PLAYER_LOGIN", function()
    db = ns.bankDB
    if BankFrame and db.replaceBank then
        local hidden = CreateFrame("Frame")
        hidden:Hide()
        BankFrame:SetParent(hidden)
    end
end)
ns.On("BANKFRAME_OPENED", function()
    Bank.open = true
    if db.replaceBank then Open() end
    QueueSync()
end)
ns.On("BANKFRAME_CLOSED", function()
    Bank.open = false
    -- a hidden panel makes bag right-click ignore the bank type we selected (avoids taint)
    if ns.hasWarband and BankFrame and BankFrame.BankPanel then BankFrame.BankPanel:Hide() end
    if frame then frame:Hide() end
end)
for _, event in ipairs({ "BAG_UPDATE_DELAYED", "ITEM_LOCK_CHANGED", "PLAYERBANKSLOTS_CHANGED",
    "BANK_TABS_CHANGED", "BANK_TAB_SETTINGS_UPDATED", "BAG_CONTAINER_UPDATE", "PLAYER_ACCOUNT_BANK_TAB_SLOTS_CHANGED" }) do
    ns.On(event, QueueSync)
end
for _, event in ipairs({ "PLAYER_MONEY", "ACCOUNT_MONEY" }) do
    ns.On(event, function()
        if frame and frame:IsShown() then RefreshFooter() end
    end)
end

SLASH_SKBANK1 = "/skbank"
SlashCmdList.SKBANK = function(message)
    if message == "debug" then Bank.Debug() return end
    if frame and frame:IsShown() then frame:Hide() else Open() end
end

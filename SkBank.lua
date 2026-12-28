local SKLib = assert(_G.SKLib, "SkBank requires SKLib")
local UI, COLORS = SKLib.UI, SKLib.Theme.colors

local ACCENT, LINE = COLORS.accent, COLORS.border
local TOPBAR, BOTTOM, GAP = 106, 86, 3

local DEFAULTS = {
    columns = 16,
    rows = 10,
    slotSize = 40,
    scale = 1,
    opacity = 1,
    dim = 0.2,
    countSize = 14,
    levelSize = 13,
    showLevel = true,
    showCount = true,
    qualityBorders = true,
    allTabs = true,
    replaceBank = true,
    locked = false,
}

local db, charKey
local bankOpen, refreshQueued = false, false
local bankType = "character" -- "character" | "warband"
local searchTerms = {}
local tabState = {
    character = { selected = 1, offset = 0, allTabs = true },
    warband = { selected = 1, offset = 0, allTabs = true },
}

local isLegacyInterface = SKLib.isLegacyInterface

-- 12.1.7 / Midnight secret-value guards
local function SafeNum(val, fallback)
    if type(val) == "number" then
        if type(issecretvalue) == "function" then
            local ok, secret = pcall(issecretvalue, val)
            if ok and secret then return fallback end
        end
        return val
    end
    return fallback
end

local function SafeStr(val, fallback)
    if type(val) == "string" then
        if type(issecretvalue) == "function" then
            local ok, secret = pcall(issecretvalue, val)
            if ok and secret then return fallback end
        end
        return val
    end
    return fallback
end

local function Font(fs, size, flags)
    fs:SetFont(SKLib.Theme.fonts.interface, size, flags or "")
    return fs
end

local function Text(parent, size)
    local fs = UI:FontBuilder({ parent = parent, size = size })
    fs:ClearAllPoints()
    return fs
end

local function Panel(parent, name, bg)
    local f = UI:FrameBuilder({
        parent = parent,
        frameName = name,
        background = bg or COLORS.background,
        border = COLORS.border,
    })
    f:ClearAllPoints()
    return f
end

local function Border(frame)
    local edges = {}
    for i, p in ipairs({
        { "TOPLEFT", "TOPRIGHT" },
        { "BOTTOMLEFT", "BOTTOMRIGHT" },
        { "TOPLEFT", "BOTTOMLEFT" },
        { "TOPRIGHT", "BOTTOMRIGHT" },
    }) do
        local t = frame:CreateTexture(nil, "OVERLAY")
        t:SetPoint(p[1]); t:SetPoint(p[2])
        if i < 3 then PixelUtil.SetHeight(t, 1) else PixelUtil.SetWidth(t, 1) end
        edges[i] = t
    end
    return function(r, g, b)
        for _, t in ipairs(edges) do t:SetColorTexture(r, g, b, 1) end
    end
end

local function Money(val)
    return val and SKLib.Util.FormatMoney(val) or "?"
end

-- Search (Bagnon / AdiBags style)
local QUALITY = {
    poor = 0, common = 1, uncommon = 2, rare = 3,
    epic = 4, legendary = 5, artifact = 6, heirloom = 7,
}

local function Category(classID, quality)
    local c = Enum.ItemClass
    if quality == 0 then return "junk" end
    if classID == c.Weapon or classID == c.Armor then return "gear" end
    if classID == c.Consumable then return "consumables" end
    if classID == c.Tradegoods or classID == c.Recipe then return "materials" end
    if classID == c.Questitem then return "quest" end
    return "other"
end

local function ParseSearch(text)
    wipe(searchTerms)
    for token in (text or ""):lower():gmatch("%S+") do
        local neg = #token > 1 and token:sub(1, 1) == "-"
        local body = neg and token:sub(2) or token
        local op, n = body:match("^ilvl:?([<>]=?)(%d+)$")
        local k, v = body:match("^(%a+):(.+)$")
        if op then
            searchTerms[#searchTerms + 1] = { neg = neg, field = "ilvl", op = op, n = tonumber(n) }
        elseif k == "q" then
            searchTerms[#searchTerms + 1] = { neg = neg, field = "q", val = QUALITY[v] or tonumber(v) }
        elseif k == "type" then
            searchTerms[#searchTerms + 1] = { neg = neg, field = "type", val = v }
        else
            searchTerms[#searchTerms + 1] = { neg = neg, field = "name", val = k == "name" and v or body }
        end
    end
end

local function MatchMeta(meta)
    if #searchTerms == 0 then return true end
    if not meta then return false end
    for _, t in ipairs(searchTerms) do
        local ok = false
        if t.field == "ilvl" then
            local v = meta.ilvl or 0
            if t.op == ">" then ok = v > t.n
            elseif t.op == "<" then ok = v > 0 and v < t.n
            elseif t.op == ">=" then ok = v >= t.n
            else ok = v > 0 and v <= t.n end
        elseif t.field == "q" then
            ok = meta.quality == t.val
        elseif t.field == "type" then
            ok = meta.cat == t.val
        else
            ok = (meta.name or ""):find(t.val, 1, true) ~= nil
        end
        if ok == t.neg then return false end
    end
    return true
end

-- Bank helpers (Bagnon/ElvUI container model)
local function BankEnum()
    return bankType == "warband" and Enum.BankType.Account or Enum.BankType.Character
end

local function TabCfg()
    return tabState[bankType]
end

local function FetchTabs(kind)
    if not (C_Bank and C_Bank.CanViewBank and C_Bank.CanViewBank(kind)) then return nil end
    local out = {}
    for _, data in ipairs(C_Bank.FetchPurchasedBankTabData(kind) or {}) do
        local numSlots = C_Container.GetContainerNumSlots(data.ID)
        if numSlots > 0 then
            local slots = {}
            for s = 1, numSlots do
                local info = C_Container.GetContainerItemInfo(data.ID, s)
                local id = info and SafeNum(info.itemID, nil)
                if id then
                    local link = SafeStr(info.hyperlink, nil)
                    local _, _, _, _, _, classID = C_Item.GetItemInfoInstant(id)
                    local q = SafeNum(info.quality, 1)
                    local ilvl = (classID == Enum.ItemClass.Weapon or classID == Enum.ItemClass.Armor)
                        and SafeNum(link and C_Item.GetDetailedItemLevelInfo(link), 0) or 0
                    slots[s] = {
                        id = id,
                        icon = SafeNum(info.iconFileID, nil),
                        count = SafeNum(info.stackCount, 1),
                        quality = q,
                        ilvl = ilvl,
                        name = SafeStr(info.itemName, ""):lower(),
                        cat = Category(SafeNum(classID, 99), q),
                        locked = info.isLocked and true or false,
                    }
                else
                    slots[s] = false
                end
            end
            out[#out + 1] = { id = data.ID, name = data.name, slots = slots }
        end
    end
    return out
end

local function CurrentData()
    if bankType == "warband" then return db.warband end
    local c = db.chars and db.chars[charKey]
    return c and c.bank
end

-- UI references
local frame, title, warbandText, status, hint, searchBox, placeholder, amountBox
local sortBtn, reagentBtn, depBtn, wdrBtn, depAllBtn, wdrAllBtn, buyBtn, cfgPanel
local tabContainers = {}
local slotButtons, tabButtons, typeButtons, entries = {}, {}, {}, {}
local depositing

local function GetTabContainer(bagID)
    local c = tabContainers[bagID]
    if not c then
        c = CreateFrame("Frame", nil, frame)
        c:SetID(bagID)
        tabContainers[bagID] = c
    end
    return c
end

local function ApplyButtonAPI(btn, bagID, slotID)
    if btn.SetBagID then pcall(btn.SetBagID, btn, bagID) end
    if btn.SetSlotID then pcall(btn.SetSlotID, btn, slotID) end
    if btn.UpdateItem then pcall(btn.UpdateItem, btn) end
end

local function NewSlotButton(index)
    local name = "SkBankSlot" .. index
    local b = CreateFrame("ItemButton", name, frame, "ContainerFrameItemButtonTemplate")
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:RegisterForDrag("LeftButton")

    local back = b:CreateTexture(nil, "BACKGROUND", nil, -2)
    back:SetAllPoints()
    back:SetColorTexture(unpack(COLORS.panel))
    SKLib:TrackTextureTheme(back, COLORS.panel)

    if b:GetNormalTexture() then b:GetNormalTexture():SetAlpha(0) end
    for _, key in ipairs({ "IconBorder", "NewItemTexture", "BattlepayItemTexture", "ItemSlotBackground" }) do
        if b[key] then b[key]:SetAlpha(0) end
    end

    local icon = b.icon or _G[name .. "IconTexture"]
    if icon then
        icon:ClearAllPoints()
        icon:SetPoint("TOPLEFT", 1, -1)
        icon:SetPoint("BOTTOMRIGHT", -1, 1)
        icon:SetTexCoord(0.06, 0.94, 0.06, 0.94)
        b._icon = icon
    end

    local count = b.Count or _G[name .. "Count"]
    if count then count:SetAlpha(0) end

    local ov = CreateFrame("Frame", nil, b)
    ov:SetAllPoints()
    ov:SetFrameLevel(b:GetFrameLevel() + 5)
    b.border = Border(ov)
    b.countText = Font(ov:CreateFontString(nil, "OVERLAY"), db.countSize, "OUTLINE")
    b.countText:SetPoint("BOTTOMRIGHT", -2, 2)
    b.levelText = Font(ov:CreateFontString(nil, "OVERLAY"), db.levelSize, "OUTLINE")
    b.levelText:SetPoint("TOPLEFT", 2, -2)

    b:HookScript("PostClick", function(self, button)
        if not bankOpen then return end
        local bagID = self._bagID
        local slotID = self:GetID()
        if not (bagID and bagID > 0 and slotID and slotID > 0) then return end
        if CursorHasItem() then
            pcall(C_Container.PickupContainerItem, bagID, slotID)
        elseif button == "RightButton" then
            pcall(C_Container.UseContainerItem, bagID, slotID)
        end
    end)

    b:HookScript("OnEnter", function(self)
        GameTooltip:SetFrameStrata("TOOLTIP")
        if self._bagID and self._bagID > 0 and self:GetID() > 0 then
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetBagItem(self._bagID, self:GetID())
            GameTooltip:Show()
        end
    end)
    b:HookScript("OnLeave", GameTooltip_Hide)

    slotButtons[index] = b
    return b
end

local function DimSlots()
    if not (frame and frame:IsShown()) then return end
    for _, b in ipairs(slotButtons) do
        if b:IsShown() then
            b:SetAlpha(MatchMeta(b._meta) and 1 or db.dim)
        end
    end
end

local function TabButton(i)
    if tabButtons[i] then return tabButtons[i] end
    local b = UI:ButtonBuilder({
        parent = frame, width = 92, height = 24, text = "",
        onClickScript = function()
            local cfg = TabCfg()
            cfg.allTabs = (i == 0)
            if i > 0 then cfg.selected = i end
            cfg.offset = 0
            SkBank_Refresh()
        end,
    })
    b:ClearAllPoints()
    b:SetPoint("TOPLEFT", frame, "TOPLEFT", 12 + i * 96, -76)
    b:SetClipsChildren(true)
    for _, r in ipairs({ b:GetRegions() }) do
        if r:IsObjectType("Texture") and r ~= b:GetBackdrop() then r:SetAlpha(0) end
    end
    b.tabBorder = Border(b)
    b.text = Text(b, 12); b.text:SetPoint("CENTER"); b.text:SetWidth(84); b.text:SetWordWrap(false)
    tabButtons[i] = b
    return b
end

local function SetHighlight(b, active)
    b.normalBorderColor = active and ACCENT or LINE
    b:SetBackdropBorderColor(unpack(b.normalBorderColor))
    if b.tabBorder then b.tabBorder(unpack(active and ACCENT or LINE)) end
end

local function CanBankMoney(kind, isWithdraw)
    if not bankOpen then return false end
    local fn = isWithdraw and C_Bank.CanWithdrawMoney or C_Bank.CanDepositMoney
    if not fn then return kind == Enum.BankType.Account end
    local ok, res = pcall(fn, kind)
    if not ok then return kind == Enum.BankType.Account end
    return res ~= false
end

local function TransferGold(withdraw, all)
    if not bankOpen then return end
    local kind = Enum.BankType.Account
    local okBal, bal = pcall(C_Bank.FetchDepositedMoney, kind)
    local available = withdraw and (okBal and bal or 0) or GetMoney()
    local copper
    if all then
        copper = available
    else
        local g = tonumber(amountBox:GetText())
        if not (g and g > 0) then print("SkBank: enter a gold amount."); return end
        copper = math.floor(g) * 10000
    end
    if not copper or copper <= 0 then print("SkBank: nothing to transfer."); return end
    if copper > available then print("SkBank: insufficient gold."); return end
    if withdraw then pcall(C_Bank.WithdrawMoney, kind, copper) else pcall(C_Bank.DepositMoney, kind, copper) end
    amountBox:SetText(""); amountBox:ClearFocus()
end

local function DepositReagents()
    if depositing or not bankOpen then return end
    local kind, queue = BankEnum(), {}
    for bag = Enum.BagIndex.Backpack, Enum.BagIndex.ReagentBag do
        for slot = 1, C_Container.GetContainerNumSlots(bag) do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            local itemID = info and SafeNum(info.itemID, nil)
            if itemID and not info.isLocked then
                local _, _, _, _, _, classID = C_Item.GetItemInfoInstant(itemID)
                local loc = ItemLocation:CreateFromBagAndSlot(bag, slot)
                local allowed = not C_Bank.IsItemAllowedInBankType or pcall(C_Bank.IsItemAllowedInBankType, kind, loc)
                if SafeNum(classID, -1) == Enum.ItemClass.Tradegoods and allowed then
                    queue[#queue + 1] = { bag = bag, slot = slot, id = itemID }
                end
            end
        end
    end
    if #queue == 0 then print("SkBank: no reagents to deposit."); return end
    local idx = 0
    depositing = C_Timer.NewTicker(0.15, function(t)
        idx = idx + 1
        local e = queue[idx]
        if e and bankOpen then
            local info = C_Container.GetContainerItemInfo(e.bag, e.slot)
            if info and SafeNum(info.itemID, nil) == e.id then
                pcall(C_Container.UseContainerItem, e.bag, e.slot, nil, kind)
            end
        end
        if idx >= #queue or not bankOpen then
            t:Cancel(); depositing = nil
        end
    end)
end

local function BuildConfig()
    cfgPanel = Panel(UIParent)
    cfgPanel:SetSize(340, 260); cfgPanel:SetFrameStrata("DIALOG"); cfgPanel:SetClampedToScreen(true)
    cfgPanel:SetPoint("CENTER", UIParent, "CENTER", 0, 0); cfgPanel:EnableMouse(true); cfgPanel:SetMovable(true)
    cfgPanel:RegisterForDrag("LeftButton"); cfgPanel:SetScript("OnDragStart", cfgPanel.StartMoving); cfgPanel:SetScript("OnDragStop", cfgPanel.StopMovingOrSizing)
    cfgPanel:Hide()

    local t = Text(cfgPanel, 15); t:SetPoint("TOPLEFT", 12, -12); t:SetText("SkBank settings")
    local x = UI:ButtonBuilder({ parent = cfgPanel, width = 22, height = 22, text = "X", onClickScript = function() cfgPanel:Hide() end })
    x:ClearAllPoints(); x:SetPoint("TOPRIGHT", -8, -8)

    local y, refresh = -46, {}
    local function Stepper(label, key, lo, hi, step, pct)
        local l = Text(cfgPanel, 13); l:SetPoint("TOPLEFT", 16, y + 3); l:SetText(label)
        local v = Text(cfgPanel, 13); v:SetPoint("TOPLEFT", 266, y + 3)
        local function Adj(d)
            local nv = math.floor((db[key] + d * step) / step + 0.5) * step
            db[key] = math.max(lo, math.min(hi, nv))
            for _, fn in ipairs(refresh) do fn() end
            SkBank_Refresh()
        end
        local minus = UI:ButtonBuilder({ parent = cfgPanel, width = 22, height = 20, text = "-", onClickScript = function() Adj(-1) end })
        local plus = UI:ButtonBuilder({ parent = cfgPanel, width = 22, height = 20, text = "+", onClickScript = function() Adj(1) end })
        minus:ClearAllPoints(); minus:SetPoint("TOPLEFT", 236, y)
        plus:ClearAllPoints(); plus:SetPoint("TOPLEFT", 304, y)
        refresh[#refresh + 1] = function() v:SetText(pct and (math.floor(db[key] * 100 + 0.5) .. "%") or db[key]) end
        y = y - 28
    end
    local function Toggle(label, key)
        local l = Text(cfgPanel, 13); l:SetPoint("TOPLEFT", 16, y + 3); l:SetText(label)
        local b = UI:ButtonBuilder({ parent = cfgPanel, width = 56, height = 20, text = "", onClickScript = function()
            db[key] = not db[key]
            for _, fn in ipairs(refresh) do fn() end
            SkBank_Refresh()
        end })
        b:ClearAllPoints(); b:SetPoint("TOPLEFT", 270, y)
        b.txt = Text(b, 12); b.txt:SetPoint("CENTER")
        refresh[#refresh + 1] = function() b.txt:SetText(db[key] and "|cff40ff40On|r" or "|cff999999Off|r") end
        y = y - 28
    end

    Stepper("Columns", "columns", 10, 24, 1)
    Stepper("Rows", "rows", 6, 14, 1)
    Stepper("Slot size", "slotSize", 32, 48, 2)
    Stepper("Scale", "scale", 0.6, 1.4, 0.05, true)
    Toggle("All tabs together", "allTabs")
    Toggle("Replace Blizzard bank", "replaceBank")
    Toggle("Lock window", "locked")

    return function()
        if cfgPanel:IsShown() then cfgPanel:Hide() return end
        for _, fn in ipairs(refresh) do fn() end
        cfgPanel:Show()
    end
end

local ToggleCfg

local function Build()
    frame = Panel(UIParent, "SkBankFrame")
    frame:Hide(); frame:SetFrameStrata("HIGH"); frame:SetClampedToScreen(true)
    frame:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
    frame:EnableMouse(true); frame:SetMovable(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", function(self) if not db.locked then self:StartMoving() end end)
    frame:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
    tinsert(UISpecialFrames, "SkBankFrame")
    frame:SetScript("OnHide", function()
        if cfgPanel then cfgPanel:Hide() end
        if bankOpen and db.replaceBank then pcall(C_Bank.CloseBankFrame) end
    end)
    frame:EnableMouseWheel(true)
    frame:SetScript("OnMouseWheel", function(_, delta)
        local cfg = TabCfg()
        cfg.offset = (cfg.offset or 0) - delta
        SkBank_Refresh()
    end)

    local function Btn(text, w, fn)
        local b = UI:ButtonBuilder({ parent = frame, width = w, height = 26, text = text, onClickScript = fn })
        b:ClearAllPoints(); return b
    end
    local function EditBox(w)
        local eb = UI:FrameBuilder({ parent = frame, frameType = "EditBox", background = COLORS.panel, border = COLORS.border })
        eb:ClearAllPoints(); eb:SetSize(w, 26); eb:SetTextInsets(8, 8, 0, 0); eb:SetAutoFocus(false)
        Font(eb, 14); eb:SetTextColor(unpack(COLORS.text)); eb:SetScript("OnEnterPressed", eb.ClearFocus); return eb
    end

    title, status, hint = Text(frame, 18), Text(frame, 13), Text(frame, 14)
    title:SetPoint("TOPLEFT", 12, -13)
    status:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 12, 64)
    hint:SetPoint("CENTER", frame, "CENTER")
    hint:SetText("Open a banker to use live bank slots.")

    Btn("X", 26, function() frame:Hide() end):SetPoint("TOPRIGHT", -10, -9)
    ToggleCfg = BuildConfig()
    Btn("Options", 80, ToggleCfg):SetPoint("TOPRIGHT", -42, -9)

    typeButtons.character = Btn("Bank", 88, function() bankType = "character"; SkBank_Refresh() end)
    typeButtons.character:SetPoint("TOPLEFT", 120, -9)
    if not isLegacyInterface then
        typeButtons.warband = Btn("Warband", 88, function() bankType = "warband"; SkBank_Refresh() end)
        typeButtons.warband:SetPoint("LEFT", typeButtons.character, "RIGHT", 6, 0)
        
    end  

    searchBox = EditBox(260); searchBox:SetPoint("TOPLEFT", 12, -44)
    placeholder = Text(searchBox, 13); placeholder:SetPoint("LEFT", 8, 0); placeholder:SetText("Search..."); placeholder:SetAlpha(0.5)
    searchBox:SetScript("OnTextChanged", function(self)
        local txt = self:GetText()
        placeholder:SetShown(txt == "")
        ParseSearch(txt)
        DimSlots()
    end)
    searchBox:SetScript("OnEscapePressed", function(self) self:SetText(""); self:ClearFocus() end)

    sortBtn = Btn("Sort", 70, function() pcall(C_Container.SortBank, BankEnum()) end)
    sortBtn:SetPoint("TOPRIGHT", -12, -44)
    reagentBtn = Btn("Deposit reagents", 128, DepositReagents)
    reagentBtn:SetPoint("RIGHT", sortBtn, "LEFT", -6, 0)

    warbandText = Text(frame, 14); warbandText:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 12, 42)
   
    local amtLbl = Text(frame, 13); amtLbl:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 12, 14); amtLbl:SetText("Amount (gold):")
    amountBox = EditBox(100); amountBox:SetNumeric(true); amountBox:SetPoint("LEFT", amtLbl, "RIGHT", 8, 0)
    amountBox:SetScript("OnEscapePressed", amountBox.ClearFocus)
    depBtn = Btn("Deposit", 80, function() TransferGold(false, false) end); depBtn:SetPoint("LEFT", amountBox, "RIGHT", 6, 0)
    wdrBtn = Btn("Withdraw", 80, function() TransferGold(true, false) end); wdrBtn:SetPoint("LEFT", depBtn, "RIGHT", 6, 0)
    depAllBtn = Btn("Deposit All", 92, function() TransferGold(false, true) end); depAllBtn:SetPoint("LEFT", wdrBtn, "RIGHT", 6, 0)
    wdrAllBtn = Btn("Withdraw All", 96, function() TransferGold(true, true) end); wdrAllBtn:SetPoint("LEFT", depAllBtn, "RIGHT", 6, 0)

    local ok, buy = pcall(CreateFrame, "Button", nil, frame, "UIPanelButtonTemplate, BankPanelPurchaseButtonScriptTemplate")
    if ok then
        buyBtn = buy; buy:SetSize(100, 22); buy:SetPoint("BOTTOMRIGHT", -12, 60)
        for _, r in ipairs({ buy:GetRegions() }) do if r:IsObjectType("Texture") then r:SetAlpha(0) end end
        local bg = buy:CreateTexture(nil, "BACKGROUND"); bg:SetAllPoints(); bg:SetColorTexture(unpack(COLORS.panel))
        Border(buy)(unpack(ACCENT)); buy:SetText("Buy tab"); buy:Hide()
    end
end

function SkBank_Refresh()
    if not (frame and frame:IsShown()) then return end
    local cell = db.slotSize + GAP
    local cols, rows = db.columns, db.rows
    local width, height = cols * cell + 24, TOPBAR + rows * cell + BOTTOM
    frame:SetSize(width, height)
    frame:SetScale(math.min(db.scale, UIParent:GetHeight() * 0.94 / height, UIParent:GetWidth() * 0.94 / width))
    frame:SetBackdropColor(COLORS.background[1], COLORS.background[2], COLORS.background[3], db.opacity)

    local cfg = TabCfg()
    local data = CurrentData()
    local tabs = data and data.tabs or {}
    cfg.selected = math.max(1, math.min(cfg.selected or 1, math.max(1, #tabs)))
    local all = cfg.allTabs

    title:SetText(bankType == "warband" and "Warband Bank" or "Bank")
    SetHighlight(typeButtons.character, bankType == "character")
    if not isLegacyInterface then
        SetHighlight(typeButtons.warband, bankType == "warband")
    end

    for i = 0, math.max(#tabs, #tabButtons) do
        local b = TabButton(i)
        b:SetShown(#tabs > 0 and i <= #tabs)
        if i <= #tabs then
            b.text:SetText(i == 0 and "All tabs" or tabs[i].name or ("Tab " .. i))
            SetHighlight(b, (all and i == 0) or (not all and i == cfg.selected))
        end
    end

    wipe(entries)
    local free = 0
    for idx, tab in ipairs(tabs) do
        if all or idx == cfg.selected then
            for s = 1, #tab.slots do
                local meta = tab.slots[s] or nil
                entries[#entries + 1] = { bagID = tab.id, slotID = s, meta = meta }
                if not meta then free = free + 1 end
            end
        end
    end

    local maxOffset = math.max(0, math.ceil(#entries / cols) - rows)
    cfg.offset = math.max(0, math.min(cfg.offset or 0, maxOffset))

    local totalSlots = cols * rows
    for i = 1, math.max(totalSlots, #slotButtons) do
        local b = slotButtons[i] or NewSlotButton(i)
        if i <= totalSlots then
            local e = entries[cfg.offset * cols + i]
            if e then
                local parentBag = GetTabContainer(e.bagID)
                b:SetParent(parentBag)
                b._bagID = e.bagID
                b._meta = e.meta
                b:SetID(e.slotID)
                b:SetSize(db.slotSize, db.slotSize)
                b:ClearAllPoints()
                b:SetPoint("TOPLEFT", frame, "TOPLEFT", 12 + ((i - 1) % cols) * cell, -TOPBAR - math.floor((i - 1) / cols) * cell)
                ApplyButtonAPI(b, e.bagID, e.slotID)

                local m = e.meta
                if b._icon then
                    b._icon:SetTexture(m and m.icon or nil)
                    b._icon:SetShown(m ~= nil)
                    b._icon:SetDesaturated(m and m.locked or false)
                end
                Font(b.countText, db.countSize, "OUTLINE")
                Font(b.levelText, db.levelSize, "OUTLINE")
                b.countText:SetText(db.showCount and m and m.count > 1 and m.count or "")
                b.levelText:SetText(db.showLevel and m and m.ilvl > 0 and m.ilvl or "")
                if db.qualityBorders and m and m.quality > 1 then
                    b.border(C_Item.GetItemQualityColor(m.quality))
                else
                    b.border(unpack(LINE))
                end
                b:Show()
            else
                b._bagID, b._meta = nil, nil
                b:Hide()
            end
        else
            b._bagID, b._meta = nil, nil
            b:Hide()
        end
    end

    hint:SetShown(#tabs == 0)
    status:SetText(#tabs > 0 and ("%d / %d free"):format(free, #entries) or "")

    local okBal, bal = pcall(C_Bank.FetchDepositedMoney, Enum.BankType.Account)
    local wbGold = bankOpen and okBal and bal or (db.warband and db.warband.money)
    warbandText:SetShown(bankOpen)
    if not isLegacyInterface then 
        warbandText:SetText("Warband gold  " .. Money(wbGold))
    end

    local canDep = CanBankMoney(Enum.BankType.Account, false)
    local canWdr = CanBankMoney(Enum.BankType.Account, true)
    depBtn:SetShown(canDep)
    wdrBtn:SetShown(canWdr)
    depAllBtn:SetShown(canDep)
    wdrAllBtn:SetShown(canWdr)

    sortBtn:SetShown(bankOpen)
    reagentBtn:SetShown(bankOpen)
    if buyBtn and not InCombatLockdown() then
        local kind = BankEnum()
        local canBuy = bankOpen and C_Bank.CanPurchaseBankTab(kind) and not C_Bank.HasMaxBankTabs(kind)
        buyBtn:SetAttribute("overrideBankType", kind)
        buyBtn:SetShown(canBuy and true or false)
    end
    DimSlots()
end

local function OpenBank()
    if not frame then Build() end
    tabState.character.allTabs = true
    if not isLegacyInterface then
        tabState.warband.allTabs = true
    end
    frame:Show()
    SkBank_Refresh()
end

local function SyncBank()
    refreshQueued = false
    if not (bankOpen and db) then return end
    local charTabs = FetchTabs(Enum.BankType.Character)
    if charTabs and db.chars[charKey] then
        db.chars[charKey].bank = { tabs = charTabs, time = time() }
        db.chars[charKey].money = GetMoney()
    end
    local wbTabs = FetchTabs(Enum.BankType.Account)
    if wbTabs then
        local okBal, bal = pcall(C_Bank.FetchDepositedMoney, Enum.BankType.Account)
        if not isLegacyInterface then
            db.warband = { tabs = wbTabs, money = okBal and bal or 0, time = time() }
        end
    end
    SkBank_Refresh()
end

local watcher = CreateFrame("Frame")
for _, ev in ipairs({
    "PLAYER_LOGIN", "BANKFRAME_OPENED", "BANKFRAME_CLOSED", "BAG_UPDATE_DELAYED",
    "ITEM_LOCK_CHANGED", "PLAYERBANKSLOTS_CHANGED", "PLAYER_ACCOUNT_BANK_TAB_SLOTS_CHANGED",
    "BANK_TABS_CHANGED", "BANK_TAB_SETTINGS_UPDATED", "ACCOUNT_MONEY", "PLAYER_MONEY",
}) do
    pcall(watcher.RegisterEvent, watcher, ev)
end

watcher:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_LOGIN" then
        SkBankDB = SkBankDB or {}
        db = SkBankDB
        for k, v in pairs(DEFAULTS) do if db[k] == nil then db[k] = v end end
        db.allTabs = true
        db.chars = db.chars or {}
        charKey = UnitName("player") .. "-" .. GetRealmName()
        db.chars[charKey] = db.chars[charKey] or {
            name = UnitName("player"), realm = GetRealmName(),
            class = select(2, UnitClass("player")), money = GetMoney(),
        }
        if BankFrame and db.replaceBank then
            local hidden = CreateFrame("Frame"); hidden:Hide()
            BankFrame:SetParent(hidden)
        end
        return
    elseif event == "BANKFRAME_OPENED" then
        bankOpen = true
        if db and db.replaceBank then OpenBank() end
    elseif event == "BANKFRAME_CLOSED" then
        bankOpen = false
        if frame then frame:Hide() end
    end
    if bankOpen and not refreshQueued then
        refreshQueued = true
        C_Timer.After(0.05, SyncBank)
    end
end)

SLASH_SKBANK1 = "/skbank"
SlashCmdList.SKBANK = function()
    if not frame then Build() end
    if frame:IsShown() then frame:Hide() else OpenBank() end
end
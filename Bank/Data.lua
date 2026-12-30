local _, ns = ...
local Bank = { open = false, type = "character" }
ns.Bank = Bank
local views = { character = { tab = 1, offset = 0 }, warband = { tab = 1, offset = 0 } }
local depositing

function Bank.View() return views[Bank.type] end

function Bank.Kind()
    return Bank.type == "warband" and Enum.BankType.Account or Enum.BankType.Character
end

function Bank.WarbandGold()
    if Bank.open then
        local ok, money = pcall(C_Bank.FetchDepositedMoney, Enum.BankType.Account)
        if ok then return money end
    end
    return ns.bankDB.warband and ns.bankDB.warband.money
end

local function FetchTabs(kind)
    if not (C_Bank and C_Bank.CanViewBank and C_Bank.CanViewBank(kind)) then return nil end
    local tabs, total = {}, 0
    for _, data in ipairs(C_Bank.FetchPurchasedBankTabData(kind) or {}) do
        local size = C_Container.GetContainerNumSlots(data.ID)
        -- retail: 0 slots means "not loaded yet". Forever: it can be a tab with no bag in it
        if size == 0 and not ns.isLegacy then return nil end
        total = total + size
        local slots = {}
        for s = 1, size do slots[s] = ns.ReadItem(data.ID, s) or false end
        tabs[#tabs + 1] = { id = data.ID, name = ns.SafeStr(data.name, nil),
            icon = ns.SafeNum(data.icon, nil), slots = slots }
    end
    if #tabs > 0 and total == 0 then return nil end -- nothing loaded, keep the saved copy
    return tabs
end

-- /skbank debug: what the client reports for the character bank
function Bank.Debug()
    local kind = Enum.BankType.Character
    print(("SkBank: open=%s legacy=%s canView=%s"):format(tostring(Bank.open), tostring(ns.isLegacy),
        tostring(C_Bank and C_Bank.CanViewBank and C_Bank.CanViewBank(kind))))
    local tabs = C_Bank and C_Bank.FetchPurchasedBankTabData(kind) or {}
    print("SkBank: purchased tabs = " .. #tabs)
    for i, data in ipairs(tabs) do
        print(("  %d. bag %s, %s slots"):format(i, tostring(data.ID), tostring(C_Container.GetContainerNumSlots(data.ID))))
    end
end

-- Copies what the banker shows into the saved variables
function Bank.Save()
    local db = ns.bankDB
    local c = db.chars[ns.charKey] or {
        name = ns.playerName, realm = GetRealmName(), class = select(2, UnitClass("player")),
    }
    db.chars[ns.charKey] = c
    c.money = GetMoney()
    local tabs = FetchTabs(Enum.BankType.Character)
    if tabs then c.bank = { tabs = tabs, time = time() } end
    local warband = ns.hasWarband and FetchTabs(Enum.BankType.Account)
    if warband then
        db.warband = { tabs = warband, money = Bank.WarbandGold() or 0, time = time() }
    end
end

function Bank.CurrentData()
    if Bank.type == "warband" then return ns.bankDB.warband end
    local c = ns.bankDB.chars[ns.charKey]
    return c and c.bank
end

-- Item transfers --------------------------------------------
local function IsReagent(id)
    return select(6, C_Item.GetItemInfoInstant(id)) == Enum.ItemClass.Tradegoods
end

local function IsAllowed(kind, bag, slot)
    if not C_Bank.IsItemAllowedInBankType then return true end
    local ok, result = pcall(C_Bank.IsItemAllowedInBankType, kind, ItemLocation:CreateFromBagAndSlot(bag, slot))
    return ok and result
end

local function AddSlots(queue, bag, filter)
    for slot = 1, C_Container.GetContainerNumSlots(bag) do
        local info = C_Container.GetContainerItemInfo(bag, slot)
        local id = info and ns.SafeNum(info.itemID, nil)
        if id and not info.isLocked and filter(id, bag, slot) then
            queue[#queue + 1] = { bag = bag, slot = slot, id = id }
        end
    end
end

-- Is there room in the bags for this item? (the reagent bag only takes reagents)
local function HasRoom(id)
    for bag = Enum.BagIndex.Backpack, Enum.BagIndex.ReagentBag do
        local free, family = C_Container.GetContainerNumFreeSlots(bag)
        local usable
        if bag == Enum.BagIndex.ReagentBag then usable = IsReagent(id) else usable = (family or 0) == 0 end
        if usable and (free or 0) > 0 then return true end
    end
    return false
end

-- One move at a time: the next one starts only after the server has finished the
-- previous one, otherwise the client answers with "Internal bag error"
local TICK, PAUSE, TIMEOUT, MAX_FAILS = 0.1, 0.4, 3, 3

local function RunQueue(queue, kind, withdraw, emptyMessage)
    if #queue == 0 then print("SkBank: " .. emptyMessage) return end
    local index, pending, sentAt, fails, skipped = 0, nil, 0, 0, 0

    local function Stop(message)
        depositing:Cancel()
        depositing = nil
        if message then print("SkBank: " .. message) end
    end

    depositing = C_Timer.NewTicker(TICK, function()
        if not Bank.open then Stop() return end
        local elapsed = GetTime() - sentAt

        if pending then
            local info = C_Container.GetContainerItemInfo(pending.bag, pending.slot)
            local moved = not info or ns.SafeNum(info.itemID, nil) ~= pending.id
                or ns.SafeNum(info.stackCount, 1) ~= pending.count
            if moved and not (info and info.isLocked) then
                if elapsed < PAUSE then return end
                fails = 0
            else
                if elapsed < TIMEOUT then return end
                fails, skipped = fails + 1, skipped + 1
                if fails >= MAX_FAILS then Stop("stopped, items are not moving (is the destination full?).") return end
            end
            pending = nil
        end

        index = index + 1
        local e = queue[index]
        if not e then
            Stop(skipped > 0 and (skipped .. " stacks could not be moved.") or nil)
            return
        end
        local info = C_Container.GetContainerItemInfo(e.bag, e.slot)
        if not info or ns.SafeNum(info.itemID, nil) ~= e.id then return end
        if info.isLocked or (withdraw and not HasRoom(e.id)) then
            skipped = skipped + 1
            return
        end
        e.count = ns.SafeNum(info.stackCount, 1)
        pending, sentAt = e, GetTime()
        pcall(C_Container.UseContainerItem, e.bag, e.slot, nil, kind)
    end)
end

local function Deposit(filter, emptyMessage)
    if depositing or not Bank.open then return end
    local kind, queue = Bank.Kind(), {}
    for bag = Enum.BagIndex.Backpack, Enum.BagIndex.ReagentBag do
        AddSlots(queue, bag, function(id, b, slot) return filter(id) and IsAllowed(kind, b, slot) end)
    end
    RunQueue(queue, kind, false, emptyMessage)
end

local function Withdraw(filter, emptyMessage)
    if depositing or not Bank.open then return end
    local kind, queue = Bank.Kind(), {}
    for _, tab in ipairs(C_Bank.FetchPurchasedBankTabData(kind) or {}) do
        AddSlots(queue, tab.ID, filter)
    end
    RunQueue(queue, kind, true, emptyMessage)
end

-- "Items" means everything except reagents: those have their own buttons
local function IsNotReagent(id) return not IsReagent(id) end

function Bank.DepositReagents() Deposit(IsReagent, "no reagents to deposit.") end
function Bank.DepositItems() Deposit(IsNotReagent, "no items to deposit.") end
function Bank.WithdrawReagents() Withdraw(IsReagent, "no reagents to withdraw.") end
function Bank.WithdrawItems() Withdraw(IsNotReagent, "no items to withdraw.") end

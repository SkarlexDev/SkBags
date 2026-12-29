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

-- One item per tick, so the server keeps up
function Bank.DepositReagents()
    if depositing or not Bank.open then return end
    local kind, queue = Bank.Kind(), {}
    for bag = Enum.BagIndex.Backpack, Enum.BagIndex.ReagentBag do
        for slot = 1, C_Container.GetContainerNumSlots(bag) do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            local id = info and ns.SafeNum(info.itemID, nil)
            if id and not info.isLocked
                and select(6, C_Item.GetItemInfoInstant(id)) == Enum.ItemClass.Tradegoods then
                local allowed = true
                if C_Bank.IsItemAllowedInBankType then
                    local ok, result = pcall(C_Bank.IsItemAllowedInBankType, kind,
                        ItemLocation:CreateFromBagAndSlot(bag, slot))
                    allowed = not ok or result
                end
                if allowed then queue[#queue + 1] = { bag = bag, slot = slot, id = id } end
            end
        end
    end
    if #queue == 0 then print("SkBank: no reagents to deposit.") return end
    local index = 0
    depositing = C_Timer.NewTicker(0.15, function(ticker)
        index = index + 1
        local e = queue[index]
        local info = Bank.open and e and C_Container.GetContainerItemInfo(e.bag, e.slot)
        if info and ns.SafeNum(info.itemID, nil) == e.id then
            pcall(C_Container.UseContainerItem, e.bag, e.slot, nil, kind)
        end
        if index >= #queue or not Bank.open then
            ticker:Cancel()
            depositing = nil
        end
    end)
end

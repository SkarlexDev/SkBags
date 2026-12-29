local _, ns = ...
local Bags = {}
ns.Bags = Bags
local SafeNum, SafeStr = ns.SafeNum, ns.SafeStr

function Bags.IsReagentBag(bag)
    return bag == Enum.BagIndex.ReagentBag
end

local EQUIP_SLOTS = {
    INVTYPE_HEAD = 1, INVTYPE_NECK = 2, INVTYPE_SHOULDER = 3, INVTYPE_BODY = 4,
    INVTYPE_CHEST = 5, INVTYPE_ROBE = 5, INVTYPE_WAIST = 6, INVTYPE_LEGS = 7,
    INVTYPE_FEET = 8, INVTYPE_WRIST = 9, INVTYPE_HAND = 10, INVTYPE_FINGER = 11,
    INVTYPE_TRINKET = 12, INVTYPE_CLOAK = 13, INVTYPE_WEAPON = 14, INVTYPE_SHIELD = 15,
    INVTYPE_2HWEAPON = 16, INVTYPE_WEAPONMAINHAND = 18, INVTYPE_WEAPONOFFHAND = 19,
    INVTYPE_HOLDABLE = 20, INVTYPE_RANGED = 21, INVTYPE_THROWN = 22, INVTYPE_RANGEDRIGHT = 23,
    INVTYPE_RELIC = 24, INVTYPE_TABARD = 25,
}
local RANK = { [0] = 1, [2] = 2, [4] = 3, [3] = 4, [8] = 5, [7] = 6, [9] = 7, [12] = 8 } -- by classID

-- Sort engine: every tick re-reads the real bags and issues all moves that do not share a slot
local TICK, STALL = 0.08, 3
local sortRun = 0 -- changing it cancels the pending tick
local sorting = false

local function StopSort(msg)
    sorting = false
    sortRun = sortRun + 1
    if msg then print("SkBags: " .. msg) end
end

local function ReadSlot(bag, slot, info)
    local e = { bag = bag, slot = slot, sig = "" }
    local id = info and SafeNum(info.itemID, nil)
    if not id then return e end
    local link = SafeStr(info.hyperlink, nil)
    local name, _, quality, ilvl, _, classID, subClassID, _, equipLoc, _, price = C_Item.GetItemInfo(link or id)
    if not name then C_Item.RequestLoadItemDataByID(id) end
    e.id, e.locked = id, info.isLocked
    e.count = SafeNum(info.stackCount, 1)
    e.max = SafeNum(C_Item.GetItemMaxStackSizeByID(id), 1)
    e.sig = (link or id) .. "x" .. e.count
    e.quality = SafeNum(info.quality, SafeNum(quality, 1))
    e.rank = RANK[SafeNum(classID, 99)] or 20
    e.sub = SafeNum(subClassID, 0)
    e.equip = EQUIP_SLOTS[SafeStr(equipLoc, "")] or 99
    e.ilvl = SafeNum(link and C_Item.GetDetailedItemLevelInfo(link), SafeNum(ilvl, 0))
    e.price = SafeNum(price, 0)
    e.name = SafeStr(name, "")
    return e
end

local function ReadSlots()
    local normal, reagent = {}, {}
    for bag = Enum.BagIndex.Backpack, Enum.BagIndex.ReagentBag do
        local _, family = C_Container.GetContainerNumFreeSlots(bag)
        local list = Bags.IsReagentBag(bag) and reagent or ((family or 0) == 0 and normal) or nil
        if list then -- profession bags are left alone
            for slot = 1, C_Container.GetContainerNumSlots(bag) do
                local info = C_Container.GetContainerItemInfo(bag, slot)
                if not (info and ns.bagsDB.ignoredItems[info.itemID]) then
                    list[#list + 1] = ReadSlot(bag, slot, info)
                end
            end
        end
    end
    return normal, reagent
end

local function Move(from, to, busy, amount)
    if busy[from] or busy[to] or from.locked or to.locked or CursorHasItem() then return false end
    if amount then
        C_Container.SplitContainerItem(from.bag, from.slot, amount)
    else
        C_Container.PickupContainerItem(from.bag, from.slot)
    end
    if CursorHasItem() then
        C_Container.PickupContainerItem(to.bag, to.slot)
        if CursorHasItem() then ClearCursor() end
    end
    busy[from], busy[to] = true, true
    return true
end

local function MergeStacks(lists, busy)
    local partial, work = {}, false
    for _, list in ipairs(lists) do
        for _, e in ipairs(list) do
            if e.id and e.count < e.max then
                local t = partial[e.id]
                if t then
                    local need = t.max - t.count
                    Move(e, t, busy, e.count > need and need or nil)
                    partial[e.id], work = nil, true
                else
                    partial[e.id] = e
                end
            end
        end
    end
    return work
end

-- The reagent bag takes only crafting reagents, not every trade good
local function IsCraftingReagent(id)
    if ns.isLegacy then
        return select(6, C_Item.GetItemInfoInstant(id)) == Enum.ItemClass.Tradegoods
    end
    return select(17, C_Item.GetItemInfo(id)) == true
end

local function FillReagentBag(normal, reagent, busy)
    local empty, work = {}, false
    for _, e in ipairs(reagent) do
        if not e.id then empty[#empty + 1] = e end
    end
    local n = 1
    for _, e in ipairs(normal) do
        if empty[n] and e.id and IsCraftingReagent(e.id) then
            Move(e, empty[n], busy)
            n, work = n + 1, true
        end
    end
    return work
end

local SORT_KEYS = { { "quality", true }, { "rank" }, { "sub" }, { "equip" }, { "ilvl", true },
    { "price", true }, { "name" }, { "id" }, { "count", true }, { "sig" } }

local function Before(a, b)
    for _, k in ipairs(SORT_KEYS) do
        local x, y = a[k[1]], b[k[1]]
        if x ~= y then
            if k[2] then return x > y end
            return x < y
        end
    end
    return false
end

local function Arrange(slots, reverse, busy)
    local ordered, goal, spare, work = {}, {}, {}, false
    for _, e in ipairs(slots) do
        if e.id then ordered[#ordered + 1] = e end
    end
    table.sort(ordered, Before)
    for i, e in ipairs(ordered) do
        goal[slots[reverse and (#slots - i + 1) or i]] = e.sig
    end
    for _, e in ipairs(slots) do
        if e.id and goal[e] ~= e.sig then
            spare[e.sig] = spare[e.sig] or {}
            table.insert(spare[e.sig], e)
        end
    end
    for _, target in ipairs(slots) do
        local want = goal[target]
        if want and want ~= target.sig then
            work = true
            for i, source in ipairs(spare[want] or {}) do
                if Move(source, target, busy) then
                    table.remove(spare[want], i)
                    break
                end
            end
        end
    end
    return work
end

local function SortTick(run, last, since)
    if run ~= sortRun then return end
    if CursorHasItem() then StopSort("sort stopped (item on cursor).") return end
    local normal, reagent = ReadSlots()
    local parts = {}
    for _, list in ipairs({ reagent, normal }) do
        for _, e in ipairs(list) do parts[#parts + 1] = e.sig end
    end
    local state, now = table.concat(parts, "|"), GetTime()
    if state ~= last then
        since = now
    elseif now - since > STALL then
        StopSort("some items could not be moved.")
        return
    end
    local busy = {}
    local work = MergeStacks({ reagent, normal }, busy)
        or (ns.bagsDB.fillReagent and FillReagentBag(normal, reagent, busy))
    if not work then
        local a = Arrange(reagent, false, busy)
        local b = Arrange(normal, ns.bagsDB.emptyTop, busy)
        work = a or b
    end
    if not work then StopSort() return end
    C_Timer.After(TICK, function() SortTick(run, state, since) end)
end

function Bags.Sort()
    if sorting then return end
    StopSort()
    sorting = true
    SortTick(sortRun, nil, GetTime())
end


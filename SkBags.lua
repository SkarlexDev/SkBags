local SKLib = assert(_G.SKLib, "SkBags requires SKLib")
local UI, COLORS = SKLib.UI, SKLib.Theme.colors

-- Client compatibility --------------------------------------
-- Single place for everything that depends on the legacy interface.
local isLegacy = SKLib.isLegacyInterface
if type(isLegacy) == "function" then isLegacy = isLegacy(SKLib) end

local playerName = UnitName("player")
if isLegacy then
    local _, surname = UnitFullName("player")
    playerName = playerName .. surname
end

-- Index - 1 is the item quality ID.
local QUALITY_LABELS = { "poor", "common", "uncommon", "rare", "epic" }
if not isLegacy then
    for _, name in ipairs({ "legendary", "artifact", "heirloom" }) do
        QUALITY_LABELS[#QUALITY_LABELS + 1] = name
    end
end

local QUALITY = {}
for i, name in ipairs(QUALITY_LABELS) do QUALITY[name] = i - 1 end

-- Constants -------------------------------------------------
local PAD, TOP, ROW = 10, 90, 36
local TICK, STALL = 0.08, 3
local WHITE, ICONS = "Interface\\Buttons\\WHITE8x8", "Interface\\Icons\\"
local ACCENT, LINE = COLORS.accent, COLORS.border

local CATS = {
    { "Gear", "INV_Chest_Chain" }, { "Consumables", "INV_Potion_54" },
    { "Materials", "INV_Fabric_Linen_01" }, { "Quest", "INV_Misc_Note_01" },
    { "Other", "INV_Misc_Gear_01" }, { "Junk", "INV_Misc_Coin_01" },
}
local DEFAULTS = {
    width = 12, size = 34, gap = 3, scale = 1, opacity = 1, dim = 0.2, countSize = 14, levelSize = 13,
    showLevel = true, showCount = true, qualityBorders = true, materialBorders = true, reagentBorders = true,
    showMoney = true, showFree = true, showBags = false, locked = false,
    emptyTop = true, fillReagent = true, autoSell = false, tooltipCounts = true,
}
local EQUIP_SLOTS = {
    INVTYPE_HEAD = 1, INVTYPE_NECK = 2, INVTYPE_SHOULDER = 3, INVTYPE_BODY = 4,
    INVTYPE_CHEST = 5, INVTYPE_ROBE = 5, INVTYPE_WAIST = 6, INVTYPE_LEGS = 7,
    INVTYPE_FEET = 8, INVTYPE_WRIST = 9, INVTYPE_HAND = 10, INVTYPE_FINGER = 11,
    INVTYPE_TRINKET = 12, INVTYPE_CLOAK = 13, INVTYPE_WEAPON = 14, INVTYPE_SHIELD = 15,
    INVTYPE_2HWEAPON = 16, INVTYPE_WEAPONMAINHAND = 18, INVTYPE_WEAPONOFFHAND = 19,
    INVTYPE_HOLDABLE = 20, INVTYPE_RANGED = 21, INVTYPE_THROWN = 22, INVTYPE_RANGEDRIGHT = 23,
    INVTYPE_RELIC = 24, INVTYPE_TABARD = 25,
}
local RANK = { [0] = 1, [2] = 2, [4] = 3, [3] = 4, [8] = 5, [7] = 6, [9] = 7, [12] = 8 }
local SORT_KEYS = { { "quality", true }, { "rank" }, { "sub" }, { "equip" }, { "ilvl", true },
    { "price", true }, { "name" }, { "id" }, { "count", true }, { "sig" } }

-- State -----------------------------------------------------
local SIZE, GAP = DEFAULTS.size, DEFAULTS.gap
local db, charKey, viewing
local buttons, viewButtons, railButtons, bagButtons = {}, {}, {}, {}
local items, slotList, waiting, blizzard, charLists = {}, {}, {}, {}, {}
local terms, filter, hoverBag = {}, nil, nil
local dirty, renderQueued, syncQueued = true, false, false
local sortRun, sorting = 0, false

-- Forward declarations
local Queue, Render
local ShowAlts, ToggleAdvanced, ToggleConfig

-- Utilities -------------------------------------------------
-- Secret-value guards (12.1.7 / Midnight)
local function IsSecret(val)
    if type(issecretvalue) ~= "function" then return false end
    local ok, secret = pcall(issecretvalue, val)
    return ok and secret
end

local function SafeNum(val, fallback)
    if type(val) == "number" and not IsSecret(val) then return val end
    return fallback
end

local function SafeStr(val, fallback)
    if type(val) == "string" and not IsSecret(val) then return val end
    return fallback
end

local function IsReagentBagID(bag)
    return bag == Enum.BagIndex.ReagentBag
end

local function SplitOutsideQuotes(text, separator)
    local out, current, quoted = {}, "", false
    for c in text:gmatch(".") do
        if c == '"' then quoted = not quoted end
        if not quoted and c:match(separator) then
            if current ~= "" then out[#out + 1] = current end
            current = ""
        else
            current = current .. c
        end
    end
    if current ~= "" then out[#out + 1] = current end
    return out
end

local function ClassName(c, nameOnly)
    local color = RAID_CLASS_COLORS[c.class]
    local text = nameOnly and c.name or (c.name .. " - " .. c.realm)
    return color and color:WrapTextInColorCode(text) or text
end

-- UI helpers ------------------------------------------------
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
    local f = UI:FrameBuilder({ parent = parent, frameName = name,
        background = bg or COLORS.background, border = COLORS.border })
    f:ClearAllPoints()
    return f
end

local function Border(frame)
    local edges = {}
    for i, p in ipairs({ { "TOPLEFT", "TOPRIGHT" }, { "BOTTOMLEFT", "BOTTOMRIGHT" },
        { "TOPLEFT", "BOTTOMLEFT" }, { "TOPRIGHT", "BOTTOMRIGHT" } }) do
        local t = frame:CreateTexture(nil, "OVERLAY")
        t:SetPoint(p[1]); t:SetPoint(p[2])
        if i < 3 then PixelUtil.SetHeight(t, 1) else PixelUtil.SetWidth(t, 1) end
        edges[i] = t
    end
    return function(r, g, b)
        for _, t in ipairs(edges) do t:SetColorTexture(r, g, b, 1) end
    end
end

local function ShowTooltip(owner, anchor, title, lines)
    GameTooltip:SetOwner(owner, anchor or "ANCHOR_RIGHT")
    GameTooltip:SetFrameStrata("TOOLTIP")
    if title then GameTooltip:SetText(title) end
    if lines then
        for _, line in ipairs(lines) do
            GameTooltip:AddLine(line[1], line[2] or 1, line[3] or 1, line[4] or 1)
        end
    end
    GameTooltip:Show()
end

local function IconButton(parent, icon, size, tip, onClick)
    local b = UI:ButtonBuilder({ parent = parent, width = size, height = size,
        onClickScript = onClick,
        onEnterScript = function(self)
            if tip then ShowTooltip(self, "ANCHOR_LEFT", tip) end
        end,
        onLeaveScript = GameTooltip_Hide })
    b:ClearAllPoints()
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetPoint("TOPLEFT", 2, -2)
    b.icon:SetPoint("BOTTOMRIGHT", -2, 2)
    b.icon:SetTexture(ICONS .. icon)
    b.icon:SetTexCoord(0.06, 0.94, 0.06, 0.94)
    return b
end

-- Data ------------------------------------------------------
local function Category(item)
    local c = Enum.ItemClass
    if item.quality == 0 then return "Junk" end
    if item.quest or item.class == c.Questitem then return "Quest" end
    if item.class == c.Weapon or item.class == c.Armor then return "Gear" end
    if item.class == c.Consumable then return "Consumables" end
    if item.class == c.Tradegoods or item.class == c.Recipe then return "Materials" end
    return "Other"
end

local function Scan()
    wipe(items)
    wipe(slotList)
    local free, total = 0, 0
    for bag = Enum.BagIndex.Backpack, Enum.BagIndex.ReagentBag do
        local slots = C_Container.GetContainerNumSlots(bag)
        total = total + slots
        free = free + (C_Container.GetContainerNumFreeSlots(bag) or 0)
        for slot = 1, slots do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            local entry = { bag = bag, slot = slot }
            slotList[#slotList + 1] = entry
            if info and SafeNum(info.itemID, nil) then
                local _, _, _, equip, _, class = C_Item.GetItemInfoInstant(info.itemID)
                local quest = C_Container.GetContainerItemQuestInfo(bag, slot)
                local link = SafeStr(info.hyperlink, nil)
                local item = {
                    bag = bag, slot = slot, id = info.itemID, link = link,
                    name = SafeStr(info.itemName, ""), icon = SafeNum(info.iconFileID, nil),
                    count = SafeNum(info.stackCount, 1), quality = SafeNum(info.quality, 1),
                    locked = info.isLocked and true or false, class = SafeNum(class, 99),
                    quest = quest and (quest.isQuestItem or quest.questID ~= nil),
                    boe = not info.isBound and equip ~= "" and equip ~= "INVTYPE_NON_EQUIP_IGNORE",
                    noValue = info.hasNoValue, ilvl = 0,
                }
                if class == Enum.ItemClass.Weapon or class == Enum.ItemClass.Armor then
                    item.ilvl = SafeNum(link and C_Item.GetDetailedItemLevelInfo(link), 0)
                    if item.ilvl == 0 then
                        waiting[info.itemID] = true
                        C_Item.RequestLoadItemDataByID(info.itemID)
                    end
                end
                item.cat = Category(item)
                items[#items + 1] = item
                entry.item = item
            end
        end
    end
    return free, total
end

-- Character snapshots (bags only)
local function Snapshot()
    local old = db.chars[charKey]
    if #slotList == 0 or (#items == 0 and old) then return end
    local list = {}
    for i, e in ipairs(slotList) do
        local it = e.item
        if it then
            list[i] = { id = it.id, link = it.link, name = it.name, icon = it.icon, count = it.count,
                quality = it.quality, ilvl = it.ilvl, boe = it.boe, cat = it.cat }
        else
            list[i] = false
        end
    end
    db.chars[charKey] = { name = playerName, realm = GetRealmName(),
        class = select(2, UnitClass("player")), money = GetMoney(), time = time(), slots = list }
end

local function CountOn(c, id)
    local n = 0
    for _, it in ipairs(c.slots or {}) do
        if it and (it.id or tonumber((it.link or ""):match("item:(%d+)"))) == id then n = n + (it.count or 1) end
    end
    return n
end

local function SellJunk()
    if not (MerchantFrame and MerchantFrame:IsShown()) then print("SkBags: open a vendor first."); return end
    local sold = 0
    for _, item in ipairs(items) do
        if item.cat == "Junk" and not item.noValue and not item.locked and sold < 12 then
            C_Container.UseContainerItem(item.bag, item.slot); sold = sold + 1
        end
    end
    print("SkBags: sold " .. sold .. " junk stacks.")
end

-- Sort engine -----------------------------------------------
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
        local list = IsReagentBagID(bag) and reagent or ((family or 0) == 0 and normal) or nil
        if list then
            for slot = 1, C_Container.GetContainerNumSlots(bag) do
                local info = C_Container.GetContainerItemInfo(bag, slot)
                local id = info and SafeNum(info.itemID, nil)
                if not (id and db.ignoredItems[id]) then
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

local function FillReagentBag(normal, reagent, busy)
    local empty, work = {}, false
    for _, e in ipairs(reagent) do
        if not e.id then empty[#empty + 1] = e end
    end
    local n = 1
    for _, e in ipairs(normal) do
        if empty[n] and e.id then
            local _, _, _, _, _, classID = C_Item.GetItemInfoInstant(e.id)
            if SafeNum(classID, -1) == Enum.ItemClass.Tradegoods then
                Move(e, empty[n], busy)
                n, work = n + 1, true
            end
        end
    end
    return work
end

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
        or (db.fillReagent and FillReagentBag(normal, reagent, busy))
    if not work then
        local a = Arrange(reagent, false, busy)
        local b = Arrange(normal, db.emptyTop, busy)
        work = a or b
    end
    if not work then StopSort() return end
    C_Timer.After(TICK, function() SortTick(run, state, since) end)
end

local function StartSort()
    if sorting then return end
    StopSort()
    sorting = true
    SortTick(sortRun, nil, GetTime())
end

-- Search language -------------------------------------------
local function ParseTerm(token)
    local neg = #token > 1 and token:sub(1, 1) == "-"
    local body = neg and token:sub(2) or token
    local t = { neg = neg, raw = token }
    local op, n = body:match("^ilvl:?([<>]=?)(%d+)$")
    local field, value = body:match("^(%a+):(.*)$")
    if op then
        t.field, t.op, t.n = "ilvl", op, tonumber(n)
    elseif body == "boe" then
        t.field = "boe"
    elseif field == "q" or field == "type" then
        t.field, t.set = field, {}
        for _, v in ipairs(SplitOutsideQuotes(value, ",")) do
            local key = field == "q" and (QUALITY[v] or tonumber(v)) or v
            if key then t.set[key] = true end
        end
        if not next(t.set) then return nil end
    else
        t.field, t.values = "word", { (body:gsub('"', "")) }
        if field == "name" then
            t.field, t.values, t.value = "name", {}, value
            for _, v in ipairs(SplitOutsideQuotes(value, ",")) do t.values[#t.values + 1] = v:gsub('"', "") end
            if #t.values == 0 then return nil end
        end
    end
    return t
end

local function TestTerm(item, t)
    if not t then return true end
    if t.field == "ilvl" then
        local v, n = item.ilvl, t.n
        if t.op == ">" then return v > n end
        if t.op == "<" then return v > 0 and v < n end
        if t.op == ">=" then return v >= n end
        return v > 0 and v <= n
    elseif t.field == "boe" then
        return item.boe and true or false
    elseif t.field == "q" then
        return t.set[item.quality] or false
    elseif t.field == "type" then
        return t.set[(item.cat or ""):lower()] or false
    end
    local name = (item.name or ""):lower()
    for _, v in ipairs(t.values or {}) do
        if name:find(v, 1, true) then return true end
    end
    return false
end

local function Matches(bag, item)
    if hoverBag and bag ~= hoverBag then return false end
    if not item then return #terms == 0 and not filter end
    if filter and item.cat ~= filter then return false end
    for _, t in ipairs(terms) do
        if TestTerm(item, t) == t.neg then return false end
    end
    return true
end

local function Dim()
    for _, b in ipairs(buttons) do
        if b.bag then b.holder:SetAlpha(Matches(b.bag, b.item) and 1 or db.dim) end
    end
    for _, b in ipairs(viewButtons) do
        if b:IsShown() then b:SetAlpha(Matches(nil, b.item) and 1 or db.dim) end
    end
end

-- Main window -----------------------------------------------
local win = Panel(UIParent, "SkBagsFrame")
win:Hide()
win:SetFrameStrata("HIGH")
win:SetClampedToScreen(true)
win:EnableMouse(true)
win:SetMovable(true)
win:RegisterForDrag("LeftButton")

-- Item buttons ----------------------------------------------
local function NewButton(i)
    local holder = CreateFrame("Frame", nil, win)
    holder:SetSize(SIZE, SIZE)
    holder:Hide()
    local name = "SkBagsItem" .. i
    local b = CreateFrame("ItemButton", name, holder, "ContainerFrameItemButtonTemplate")
    b:SetAllPoints()
    b.holder = holder
    local back = holder:CreateTexture(nil, "BACKGROUND")
    back:SetAllPoints()
    back:SetColorTexture(unpack(COLORS.panel))
    SKLib:TrackTextureTheme(back, COLORS.panel)
    if b:GetNormalTexture() then b:GetNormalTexture():SetAlpha(0) end
    for _, key in ipairs({ "IconBorder", "NewItemTexture", "BattlepayItemTexture", "ItemSlotBackground" }) do
        if b[key] then b[key]:SetAlpha(0) end
    end
    local icon = b.icon or _G[name .. "IconTexture"]
    if icon then icon:SetAlpha(0) end
    local count = b.Count or _G[name .. "Count"]
    if count then count:SetAlpha(0) end
    local art = CreateFrame("Frame", nil, holder)
    art:SetAllPoints()
    art:SetFrameLevel(b:GetFrameLevel() + 5)
    art.icon = art:CreateTexture(nil, "ARTWORK")
    art.icon:SetPoint("TOPLEFT", 1, -1)
    art.icon:SetPoint("BOTTOMRIGHT", -1, 1)
    art.icon:SetTexCoord(0.06, 0.94, 0.06, 0.94)
    art.border = Border(art)
    art.count = Font(art:CreateFontString(nil, "OVERLAY"), 14, "OUTLINE")
    art.count:SetPoint("BOTTOMRIGHT", -2, 2)
    art.level = Font(art:CreateFontString(nil, "OVERLAY"), 13, "OUTLINE")
    art.level:SetPoint("TOPLEFT", 2, -2)
    local glow = art:CreateTexture(nil, "OVERLAY")
    glow:SetAllPoints()
    glow:SetColorTexture(1, 1, 1, 0.15)
    glow:Hide()
    b:HookScript("OnEnter", function()
        glow:Show()
        GameTooltip:SetFrameStrata("TOOLTIP")
    end)
    b:HookScript("OnLeave", function() glow:Hide() end)
    b.art = art
    buttons[i] = b
end

local function CreatePool()
    if InCombatLockdown() then return end
    for i = #buttons + 1, 240 do NewButton(i) end
end

local reported
local function Fill(b, entry)
    local item, art = entry.item, b.art
    b.item, b.bag = item, entry.bag
    b.holder:SetID(entry.bag)
    b:SetID(entry.slot)
    art.icon:SetTexture(item and item.icon or nil)
    art.icon:SetShown(item ~= nil)
    art.icon:SetDesaturated(item and item.locked or false)
    Font(art.count, db.countSize, "OUTLINE")
    Font(art.level, db.levelSize, "OUTLINE")
    art.count:SetText(db.showCount and item and item.count > 1 and item.count or "")

    local isMaterial = item and (item.class == Enum.ItemClass.Tradegoods or item.class == Enum.ItemClass.Recipe)
    if db.reagentBorders and IsReagentBagID(entry.bag) then
        art.border(0.22, 0.88, 0.78)
    elseif db.materialBorders and isMaterial then
        art.border(0.91, 0.72, 0.29)
    elseif db.qualityBorders and item and item.quality > 1 then
        art.border(C_Item.GetItemQualityColor(item.quality))
    else
        art.border(unpack(LINE))
    end

    local ilvl = item and item.ilvl or 0
    art.level:SetText(db.showLevel and ilvl > 0 and ilvl or "")
    if ilvl > 0 then
        local r, g, bl = C_Item.GetItemQualityColor(item.quality)
        art.level:SetTextColor(r, g, bl)
    end
    b.holder:Show()

    local ok, err = pcall(function()
        b:Show()
        if b.Cooldown then
            CooldownFrame_Set(b.Cooldown, C_Container.GetContainerItemCooldown(entry.bag, entry.slot))
        end
    end)
    if not ok and not reported then
        reported = true
        print("SkBags error: " .. tostring(err))
    end
end

local function NewViewButton(parent)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(SIZE, SIZE)
    local back = b:CreateTexture(nil, "BACKGROUND")
    back:SetAllPoints()
    back:SetColorTexture(unpack(COLORS.panel))
    SKLib:TrackTextureTheme(back, COLORS.panel)
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetPoint("TOPLEFT", 1, -1)
    b.icon:SetPoint("BOTTOMRIGHT", -1, 1)
    b.icon:SetTexCoord(0.06, 0.94, 0.06, 0.94)
    b.border = Border(b)
    b.count = Font(b:CreateFontString(nil, "OVERLAY"), 14, "OUTLINE")
    b.count:SetPoint("BOTTOMRIGHT", -2, 2)
    b.level = Font(b:CreateFontString(nil, "OVERLAY"), 13, "OUTLINE")
    b.level:SetPoint("TOPLEFT", 2, -2)
    b:SetScript("OnEnter", function(self)
        if not (self.item and self.item.link) then return end
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetFrameStrata("TOOLTIP")
        GameTooltip:SetHyperlink(self.item.link)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", GameTooltip_Hide)
    return b
end

local function ViewButton(i)
    viewButtons[i] = viewButtons[i] or NewViewButton(win)
    return viewButtons[i]
end

-- Header ----------------------------------------------------
local title = Text(win, 16)
title:SetPoint("TOPLEFT", PAD, -12)
local close = UI:ButtonBuilder({ parent = win, width = 22, height = 22, text = "X",
    onClickScript = function() CloseAllBags() end })
close:ClearAllPoints()
close:SetPoint("TOPRIGHT", -PAD, -7)
local money = Text(win, 14)
local footer = Text(win, 13)
footer:SetPoint("TOPRIGHT", -PAD, -67)

local bagBar
local bagToggle = IconButton(win, "INV_Misc_Bag_07", 24, "Show / hide bags", function()
    if viewing then return end
    db.showBags = not db.showBags
    bagBar:SetShown(db.showBags)
    Queue()
end)
bagToggle:SetPoint("TOPRIGHT", -PAD, -34)
local altButton = IconButton(win, "INV_Misc_GroupLooking", 24, "Characters and gold", function() ShowAlts() end)
altButton:SetPoint("RIGHT", bagToggle, "LEFT", -5, 0)
local sortButton = IconButton(win, "INV_Pet_Broom", 24, "Sort bags", function() StartSort() end)
sortButton:SetPoint("RIGHT", altButton, "LEFT", -5, 0)
local sellButton = IconButton(win, "INV_Misc_Coin_02", 24, "Sell junk (vendor)", SellJunk)
sellButton:SetPoint("RIGHT", sortButton, "LEFT", -5, 0)

local backButton = UI:ButtonBuilder({ parent = win, width = 53, height = 24, text = "Back",
    onClickScript = function()
        viewing = nil
        Render()
        for _, list in ipairs(charLists) do
            if list:IsVisible() then list:Update() end
        end
    end })
backButton:ClearAllPoints()
backButton:SetPoint("RIGHT", altButton, "LEFT", -5, 0)
backButton:Hide()

local configButton = IconButton(win, "Trade_Engineering", 22, "Settings", function() ToggleConfig() end)
configButton:SetPoint("RIGHT", close, "LEFT", -5, 0)
money:ClearAllPoints()
money:SetPoint("RIGHT", configButton, "LEFT", -8, 0)

-- Search box
local search = UI:FrameBuilder({ parent = win, frameType = "EditBox", background = COLORS.panel, border = COLORS.border })
search:ClearAllPoints()
search:SetPoint("TOPLEFT", PAD, -34)
local advButton = IconButton(win, "INV_Misc_Spyglass_03", 24, "Advanced search", function() ToggleAdvanced() end)
advButton:SetPoint("RIGHT", sellButton, "LEFT", -5, 0)
search:SetPoint("RIGHT", advButton, "LEFT", -6, 0)
search:SetHeight(24)
search:SetTextInsets(8, 8, 0, 0)
search:SetAutoFocus(false)
Font(search, 14)
search:SetTextColor(unpack(COLORS.text))
local placeholder = Text(search, 13)
placeholder:SetPoint("LEFT", 8, 0)
placeholder:SetText("Search...")
placeholder:SetAlpha(0.5)
search:SetScript("OnEscapePressed", function(self) self:SetText(""); self:ClearFocus() end)
search:SetScript("OnEnterPressed", search.ClearFocus)
search:SetScript("OnTextChanged", function(self)
    local text = self:GetText()
    placeholder:SetShown(text == "")
    wipe(terms)
    for _, token in ipairs(SplitOutsideQuotes(text:lower(), "%s")) do
        local t = ParseTerm(token)
        if t then terms[#terms + 1] = t end
    end
    Dim()
end)

-- Category filters
local function UpdateFilters()
    for name, b in pairs(railButtons) do
        b.normalBorderColor = filter == name and ACCENT or LINE
        b:SetBackdropBorderColor(unpack(b.normalBorderColor))
    end
    Dim()
end

for i, cat in ipairs(CATS) do
    local b = IconButton(win, cat[2], 20, cat[1], function()
        filter = filter ~= cat[1] and cat[1] or nil
        UpdateFilters()
    end)
    b:SetPoint("TOPLEFT", PAD + (i - 1) * 23, -63)
    railButtons[cat[1]] = b
end

-- Bag bar ---------------------------------------------------
bagBar = Panel(win)
bagBar:SetSize(5 * 34 + 6, 40)
bagBar:SetPoint("BOTTOMLEFT", win, "TOPLEFT", 0, 4)

for i = 1, 5 do
    local bag = Enum.BagIndex.Backpack + i
    local b = IconButton(bagBar, "INV_Misc_Bag_08", 32, nil, function()
        local slot = C_Container.ContainerIDToInventoryID(bag)
        if CursorHasItem() then PutItemInBag(slot) else PickupBagFromSlot(slot) end
    end)
    b:SetPoint("LEFT", 4 + (i - 1) * 34, 0)
    b:RegisterForDrag("LeftButton")
    b:SetScript("OnDragStart", function() PickupBagFromSlot(C_Container.ContainerIDToInventoryID(bag)) end)
    b:SetScript("OnReceiveDrag", function() PutItemInBag(C_Container.ContainerIDToInventoryID(bag)) end)
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetFrameStrata("TOOLTIP")
        if not GameTooltip:SetInventoryItem("player", C_Container.ContainerIDToInventoryID(bag)) then
            GameTooltip:SetText("Empty bag slot")
        end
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

-- Character lists -------------------------------------------
local function UpdateCharLists()
    for _, list in ipairs(charLists) do
        if list:IsVisible() then list:Update() end
    end
end

local confirm, confirmText, pendingDelete
local function AskDelete(key)
    if not confirm then
        confirm = Panel(win)
        confirm:SetSize(260, 90)
        confirm:SetFrameStrata("FULLSCREEN_DIALOG")
        confirm:SetPoint("CENTER", UIParent, "CENTER", 0, 100)
        confirm:EnableMouse(true)
        confirmText = Text(confirm, 13)
        confirmText:SetPoint("TOP", 0, -16)
        local function Choice(text, x, onClick)
            local b = UI:ButtonBuilder({ parent = confirm, width = 100, height = 24, text = text, onClickScript = onClick })
            b:ClearAllPoints(); b:SetPoint("BOTTOMLEFT", x, 12)
        end
        Choice("Delete", 20, function()
            db.chars[pendingDelete] = nil
            if viewing == pendingDelete then viewing = nil end
            confirm:Hide(); Render(); UpdateCharLists()
        end)
        Choice("Cancel", 140, function() confirm:Hide() end)
    end
    local c = db.chars[key]
    pendingDelete = key
    confirmText:SetText("Delete " .. c.name .. " - " .. c.realm .. "?")
    confirm:Show()
end

local function CharList(parent, width, visible)
    local list = CreateFrame("Frame", nil, parent)
    list:SetSize(width, visible * ROW + 18)
    local rows, offset = {}, 0
    local total = Text(list, 12); total:SetPoint("BOTTOMRIGHT", -8, 2)
    local range = Text(list, 11); range:SetPoint("BOTTOMLEFT", 4, 2)
    local thumb = list:CreateTexture(nil, "ARTWORK")
    thumb:SetColorTexture(unpack(ACCENT)); thumb:SetWidth(2)

    local function Row(i)
        if rows[i] then return rows[i] end
        local row = CreateFrame("Button", nil, list)
        row:SetSize(width - 4, ROW - 2)
        row:SetPoint("TOPLEFT", 0, -(i - 1) * ROW)
        row.back = row:CreateTexture(nil, "BACKGROUND"); row.back:SetAllPoints()
        row:SetHighlightTexture(WHITE); row:GetHighlightTexture():SetVertexColor(1, 1, 1, 0.06)
        row.stripe = row:CreateTexture(nil, "ARTWORK")
        row.stripe:SetPoint("TOPLEFT"); row.stripe:SetPoint("BOTTOMLEFT"); row.stripe:SetWidth(2)
        row.name, row.gold, row.info = Text(row, 13), Text(row, 12), Text(row, 11)
        row.name:SetPoint("TOPLEFT", 9, -4); row.gold:SetPoint("TOPRIGHT", -6, -4); row.info:SetPoint("BOTTOMLEFT", 9, 4)
        row.delete = UI:ButtonBuilder({ parent = row, width = 16, height = 16, text = "x",
            onClickScript = function() AskDelete(row.key) end })
        row.delete:ClearAllPoints(); row.delete:SetPoint("BOTTOMRIGHT", -5, 3); row.delete:Hide()
        local function Hover()
            local over = row:IsMouseOver()
            row.delete:SetShown(over and row.key ~= charKey)
            if not over then GameTooltip_Hide() return end
            local c = db.chars[row.key]
            if c then
                ShowTooltip(row, "ANCHOR_LEFT", c.name .. " - " .. c.realm, {
                    { SKLib.Util.FormatMoney(c.money) },
                    { "Updated " .. date("%d.%m %H:%M", c.time), 0.6, 0.6, 0.6 },
                })
            end
        end
        row:SetScript("OnEnter", Hover); row:SetScript("OnLeave", Hover)
        row.delete:HookScript("OnLeave", Hover)
        row.delete:HookScript("OnEnter", function(self) ShowTooltip(self, "ANCHOR_LEFT", "Delete character") end)
        row:SetScript("OnClick", function()
            viewing = row.key ~= charKey and row.key or nil
            Render(); UpdateCharLists()
        end)
        rows[i] = row
        return row
    end

    function list:Update()
        local keys, gold = {}, 0
        for key, c in pairs(db.chars) do keys[#keys + 1] = key; gold = gold + (c.money or 0) end
        table.sort(keys, function(a, b) return (db.chars[a].money or 0) > (db.chars[b].money or 0) end)
        offset = math.max(0, math.min(offset, #keys - visible))
        for i = 1, visible do
            local key = keys[i + offset]
            if key then
                local c, row = db.chars[key], Row(i)
                local color = RAID_CLASS_COLORS[c.class]
                if isLegacy then 
                    c.realm = "Forever"
                end
                local free = 0
                for _, it in ipairs(c.slots or {}) do if not it then free = free + 1 end end
                row.key = key
                row.name:SetText((color and color:WrapTextInColorCode(c.name) or c.name)
                    .. (key == charKey and "  |cff40ff40(you)|r" or key == viewing and "  |cffffd100(viewing)|r" or ""))
                row.info:SetText(("|cff888888%s  -  %d free|r"):format(c.realm, free))
                row.gold:SetText(SKLib.Util.FormatMoney(c.money or 0))
                row.stripe:SetColorTexture(color and color.r or 1, color and color.g or 1, color and color.b or 1, 1)
                local shown = key == (viewing or charKey)
                row.back:SetColorTexture(1, 1, 1, shown and 0.1 or 0.02)
                row.delete:SetShown(row:IsMouseOver() and key ~= charKey)
                row:Show()
            elseif rows[i] then rows[i]:Hide() end
        end
        local scrolls = #keys > visible
        thumb:SetShown(scrolls)
        if scrolls then
            local h = visible * ROW - 2
            thumb:SetHeight(h * visible / #keys)
            thumb:ClearAllPoints(); thumb:SetPoint("TOPRIGHT", 0, -h * offset / #keys)
        end
        total:SetText("Total  " .. SKLib.Util.FormatMoney(gold))
        range:SetText(scrolls and ("|cff888888%d-%d of %d|r"):format(offset + 1, offset + visible, #keys) or "")
    end

    list:EnableMouseWheel(true)
    list:SetScript("OnMouseWheel", function(self, delta) offset = offset - delta; self:Update() end)
    charLists[#charLists + 1] = list
    return list
end

-- Characters panel ------------------------------------------
local altPanel = Panel(win)
altPanel:SetWidth(290); altPanel:SetFrameStrata("DIALOG"); altPanel:SetClampedToScreen(true)
altPanel:EnableMouse(true); altPanel:SetPoint("TOPRIGHT", win, "TOPLEFT", -4, 0); altPanel:Hide()
local altTitle = Text(altPanel, 13); altTitle:SetPoint("TOPLEFT", 8, -7); altTitle:SetText("Characters")
local altClose = UI:ButtonBuilder({ parent = altPanel, width = 16, height = 16, text = "x", onClickScript = function() altPanel:Hide() end })
altClose:ClearAllPoints(); altClose:SetPoint("TOPRIGHT", -6, -5)
local altList = CharList(altPanel, 278, 8); altList:SetPoint("TOPLEFT", 6, -26)

-- Advanced search (left of SkBagsFrame) ---------------------
local advPanel = Panel(win)
do
    -- Rows below the quality grid move with the number of qualities.
    local typeTop = -120 - math.ceil(#QUALITY_LABELS / 2) * 24

    advPanel:SetSize(248, 238 - typeTop)
    advPanel:SetFrameStrata("DIALOG")
    advPanel:SetClampedToScreen(true)
    advPanel:EnableMouse(true)
    advPanel:SetPoint("TOPRIGHT", win, "TOPLEFT", -4, 0)
    advPanel:Hide()

    local qualities, types, extra, boe = {}, {}, {}, nil
    local nameBox, excludeBox, minBox, maxBox, Apply

    local function Label(text, x, y) local fs = Text(advPanel, 13); fs:SetPoint("TOPLEFT", x, y); fs:SetText(text) end
    local function Input(x, y, width)
        local box = UI:FrameBuilder({ parent = advPanel, frameType = "EditBox", background = COLORS.panel, border = COLORS.border })
        box:ClearAllPoints(); box:SetPoint("TOPLEFT", x, y); box:SetSize(width, 22)
        box:SetTextInsets(6, 6, 0, 0); box:SetAutoFocus(false); Font(box, 13); box:SetTextColor(unpack(COLORS.text))
        box:SetScript("OnEscapePressed", box.ClearFocus)
        box:SetScript("OnEnterPressed", function() Apply() end)
        return box
    end
    local function Button(text, x, y, width, onClick)
        local b = UI:ButtonBuilder({ parent = advPanel, width = width, height = 22, text = text, onClickScript = onClick })
        b:ClearAllPoints(); b:SetPoint("TOPLEFT", x, y); return b
    end
    local function Mark(b, on)
        b.selected = on; b.normalBorderColor = on and ACCENT or LINE
        b:SetBackdropBorderColor(unpack(b.normalBorderColor)); b:SetAlpha(on and 1 or 0.55)
    end
    local function Toggle(text, i, top)
        local b
        b = Button(text, 10 + ((i - 1) % 2) * 116, top - math.floor((i - 1) / 2) * 24, 112, function() Mark(b, not b.selected) end)
        Mark(b, false); return b
    end

    Label("Name (comma = or)", 10, -10); nameBox = Input(10, -26, 228)
    Label("Exclude", 10, -54); excludeBox = Input(10, -70, 228)
    Label("Quality", 10, -100)
    for i, name in ipairs(QUALITY_LABELS) do
        local _, _, _, hex = C_Item.GetItemQualityColor(i - 1)
        qualities[i] = Toggle("|c" .. hex .. name:gsub("^%l", string.upper) .. "|r", i, -116)
        qualities[i].key = name
    end
    Label("Type", 10, typeTop)
    for i, cat in ipairs(CATS) do
        types[i] = Toggle(cat[1], i, typeTop - 16); types[i].key = cat[1]:lower()
    end
    Label("Item level: min", 10, typeTop - 96); Label("max", 126, typeTop - 96)
    minBox, maxBox = Input(10, typeTop - 112, 112), Input(126, typeTop - 112, 112)
    minBox:SetNumeric(true); maxBox:SetNumeric(true)
    boe = Toggle("Bind on Equip", 1, typeTop - 144)

    local function Selected(src)
        local keys = {}; for _, b in ipairs(src) do if b.selected then keys[#keys + 1] = b.key end end
        return table.concat(keys, ",")
    end
    local function Parts(text)
        local out = {}
        for _, v in ipairs(SplitOutsideQuotes(text:lower(), ",")) do
            v = v:match("^%s*(.-)%s*$"); if v ~= "" then out[#out + 1] = v end
        end
        return out
    end
    local function Quote(v) v = v:gsub('"', ""); return v:find("%s") and ('"' .. v .. '"') or v end

    function Apply()
        local query = {}
        local function Add(v) query[#query + 1] = v end
        local names = Parts(nameBox:GetText())
        if #names > 1 then
            for i, v in ipairs(names) do names[i] = Quote(v) end
            Add("name:" .. table.concat(names, ","))
        elseif names[1] then
            Add(names[1]:sub(1, 1) == '"' and "name:" .. names[1] or names[1])
        end
        for _, v in ipairs(Parts(excludeBox:GetText())) do
            v = Quote(v); Add(v:sub(1, 1) == '"' and "-name:" .. v or "-" .. v)
        end
        local q, kind = Selected(qualities), Selected(types)
        if q ~= "" then Add("q:" .. q) end
        if kind ~= "" then Add("type:" .. kind) end
        if minBox:GetText() ~= "" then Add("ilvl>=" .. minBox:GetText()) end
        if maxBox:GetText() ~= "" then Add("ilvl<=" .. maxBox:GetText()) end
        if boe.selected then Add("boe") end
        for _, v in ipairs(extra) do Add(v) end
        search:SetText(table.concat(query, " ")); search:ClearFocus(); advPanel:Hide()
    end

    local function Load()
        local words, excluded, named = {}, {}, nil
        wipe(extra)
        for _, b in ipairs(qualities) do Mark(b, false) end
        for _, b in ipairs(types) do Mark(b, false) end
        Mark(boe, false); minBox:SetText(""); maxBox:SetText("")
        for _, t in ipairs(terms) do
            if t.neg and (t.field == "word" or (t.field == "name" and #t.values == 1)) then
                excluded[#excluded + 1] = t.values[1]
            elseif t.neg then extra[#extra + 1] = t.raw
            elseif t.field == "word" then words[#words + 1] = t.raw
            elseif t.field == "name" and not named then named = #t.values > 1 and table.concat(t.values, ", ") or t.value
            elseif t.field == "q" or t.field == "type" then
                for i, b in ipairs(t.field == "q" and qualities or types) do
                    local key = t.field == "q" and i - 1 or b.key
                    if t.set[key] then Mark(b, true) end
                end
            elseif t.field == "ilvl" and t.op == ">=" then minBox:SetText(t.n)
            elseif t.field == "ilvl" and t.op == "<=" then maxBox:SetText(t.n)
            elseif t.field == "boe" then Mark(boe, true)
            else extra[#extra + 1] = t.raw end
        end
        if named then for _, w in ipairs(words) do extra[#extra + 1] = w end end
        nameBox:SetText(named or table.concat(words, " "))
        excludeBox:SetText(table.concat(excluded, ", "))
    end

    Button("Search", 10, typeTop - 204, 112, Apply)
    Button("Clear", 126, typeTop - 204, 112, function() search:SetText(""); Load() end)

    function ToggleAdvanced()
        if advPanel:IsShown() then advPanel:Hide() return end
        altPanel:Hide()
        Load(); advPanel:Show()
    end
end

function ShowAlts()
    if altPanel:IsShown() then altPanel:Hide() return end
    advPanel:Hide()
    local count = 0; for _ in pairs(db.chars) do count = count + 1 end
    local shown = math.max(1, math.min(count, 8))
    altList:SetHeight(shown * ROW + 18); altPanel:SetHeight(shown * ROW + 50)
    altPanel:Show(); altList:Update()
end

-- Settings window -------------------------------------------
local cfgPanel = Panel(UIParent)
do
    cfgPanel:SetSize(440, 470); cfgPanel:SetFrameStrata("DIALOG"); cfgPanel:SetClampedToScreen(true)
    cfgPanel:SetPoint("CENTER", UIParent, "CENTER", 0, 0); cfgPanel:EnableMouse(true); cfgPanel:SetMovable(true)
    cfgPanel:RegisterForDrag("LeftButton"); cfgPanel:SetScript("OnDragStart", cfgPanel.StartMoving)
    cfgPanel:SetScript("OnDragStop", cfgPanel.StopMovingOrSizing); cfgPanel:Hide()

    local refresh, pages, tabs = {}, {}, {}
    local page, y

    local function Label(parent, text, x, top) local fs = Text(parent, 13); fs:SetPoint("TOPLEFT", x, top); fs:SetText(text); return fs end
    local function Button(parent, text, x, top, width, onClick)
        local b = UI:ButtonBuilder({ parent = parent, width = width, height = 20, text = text, onClickScript = onClick })
        b:ClearAllPoints(); b:SetPoint("TOPLEFT", x, top); return b
    end
    local function Refresh() for _, u in ipairs(refresh) do u() end end
    local function Changed() Refresh(); Render() end
    local function Select(index)
        for i, frame in ipairs(pages) do
            frame:SetShown(i == index)
            tabs[i].normalBorderColor = i == index and ACCENT or LINE
            tabs[i]:SetBackdropBorderColor(unpack(tabs[i].normalBorderColor))
        end
        UpdateCharLists()
    end
    local function Page(name)
        local index = #pages + 1
        page = CreateFrame("Frame", nil, cfgPanel); page:SetPoint("TOPLEFT", 0, -62); page:SetSize(440, 364)
        pages[index] = page
        tabs[index] = Button(cfgPanel, name, 10 + (index - 1) * 106, -34, 102, function() Select(index) end)
        y = 0
    end
    local function Stepper(text, key, low, high, step, percent)
        Label(page, text, 16, y - 3)
        local function Change(dir)
            local v = math.floor((db[key] + dir * step) / step + 0.5) * step
            db[key] = math.max(low, math.min(high, v)); Changed()
        end
        Button(page, "-", 320, y, 22, function() Change(-1) end)
        local value = Label(page, "", 356, y - 3)
        Button(page, "+", 402, y, 22, function() Change(1) end)
        refresh[#refresh + 1] = function() value:SetText(percent and (math.floor(db[key] * 100 + 0.5) .. "%") or db[key]) end
        y = y - 30
    end
    local function Toggle(text, key)
        Label(page, text, 16, y - 3)
        local b = Button(page, "", 378, y, 46, function() db[key] = not db[key]; Changed() end)
        local state = Text(b, 12); state:SetPoint("CENTER")
        refresh[#refresh + 1] = function() state:SetText(db[key] and "|cff40ff40On|r" or "|cff999999Off|r") end
        y = y - 30
    end

    Label(cfgPanel, "SkBags settings", 10, -10)
    Button(cfgPanel, "X", 408, -6, 22, function() cfgPanel:Hide() end)
    Page("Layout")
    Stepper("Columns", "width", 10, 20, 1); Stepper("Slot size", "size", 28, 48, 2); Stepper("Slot spacing", "gap", 0, 8, 1)
    Stepper("Window scale", "scale", 0.6, 1.5, 0.05, true); Stepper("Background opacity", "opacity", 0.2, 1, 0.1, true)
    Stepper("Search fade", "dim", 0, 0.6, 0.1, true); Stepper("Stack count font", "countSize", 8, 20, 1); Stepper("Item level font", "levelSize", 8, 20, 1)
    Page("Display")
    Toggle("Item level", "showLevel"); Toggle("Stack count", "showCount"); Toggle("Quality borders", "qualityBorders")
    Toggle("Material borders", "materialBorders"); Toggle("Reagent bag borders", "reagentBorders"); Toggle("Gold", "showMoney")
    Toggle("Free slots", "showFree"); Toggle("Bag bar", "showBags"); Toggle("Lock window", "locked")
    Page("Features")
    Toggle("Empty slots at top after sort", "emptyTop"); Toggle("Move reagents to reagent bag", "fillReagent")
    Toggle("Auto-sell junk (12 per visit)", "autoSell"); Toggle("Item counts in tooltips", "tooltipCounts")
    Page("Characters")
    local list = CharList(page, 420, 9); list:SetPoint("TOPLEFT", 10, 0)
    refresh[#refresh + 1] = function() list:Update() end
    Button(cfgPanel, "Theme colors", 10, -438, 130, function() SlashCmdList.SKLIB() end)
    Button(cfgPanel, "Reset position", 155, -438, 130, function()
        db.x, db.y = nil, nil; win:ClearAllPoints(); win:SetPoint("BOTTOMRIGHT", UIParent, "BOTTOMRIGHT", -40, 110)
    end)
    Button(cfgPanel, "Defaults", 300, -438, 130, function() for k, v in pairs(DEFAULTS) do db[k] = v end; Changed() end)

    function ToggleConfig(index)
        if cfgPanel:IsShown() and not index then cfgPanel:Hide() return end
        cfgPanel:Show(); Select(index or 1); Refresh()
    end
end

-- Render ----------------------------------------------------
local function Place(frame, i)
    local cell = SIZE + GAP
    frame:SetSize(SIZE, SIZE); frame:ClearAllPoints()
    frame:SetPoint("TOPLEFT", win, "TOPLEFT", PAD + ((i - 1) % db.width) * cell, -TOP - math.floor((i - 1) / db.width) * cell)
end

function Render()
    SIZE, GAP = db.size, db.gap
    local r, g, bl = unpack(COLORS.background)
    win:SetBackdropColor(r, g, bl, db.opacity)
    money:SetShown(db.showMoney); footer:SetShown(db.showFree)
    local free, total = Scan(); Snapshot()
    local alt = viewing and db.chars[viewing]
    local n, shownMoney = 0, GetMoney()
    if alt then
        n, free, total, shownMoney = #alt.slots, 0, #alt.slots, alt.money
        for i, item in ipairs(alt.slots) do
            local b = ViewButton(i)
            b.item = item or nil
            Place(b, i); b.icon:SetTexture(item and item.icon or nil)
            Font(b.count, db.countSize, "OUTLINE"); Font(b.level, db.levelSize, "OUTLINE")
            b.count:SetText(db.showCount and item and item.count > 1 and item.count or "")
            b.level:SetText(db.showLevel and item and item.ilvl > 0 and item.ilvl or "")
            if db.qualityBorders and item and item.quality > 1 then b.border(C_Item.GetItemQualityColor(item.quality)) else b.border(unpack(LINE)) end
            if not item then free = free + 1 end
            b:Show()
        end
    else
        n = math.min(#slotList, #buttons)
        for i = 1, n do Place(buttons[i].holder, i); Fill(buttons[i], slotList[i]) end
    end
    for i = (alt and 1 or n + 1), #buttons do buttons[i].item, buttons[i].bag = nil, nil; buttons[i].holder:Hide() end
    for i = (alt and n + 1 or 1), #viewButtons do viewButtons[i]:Hide() end

    local cell = SIZE + GAP
    local height = TOP + math.ceil(n / db.width) * cell + PAD
    win:SetSize(PAD * 2 + db.width * cell - GAP, height)
    win:SetScale(math.min(db.scale, UIParent:GetHeight() * 0.88 / (height + 44)))
    bagBar:SetShown(db.showBags and not alt); sortButton:SetShown(not alt); sellButton:SetShown(not alt)
    bagToggle:SetShown(not alt); backButton:SetShown(alt and true or false)
    for bag, b in pairs(bagButtons) do
        b.icon:SetTexture(GetInventoryItemTexture("player", C_Container.ContainerIDToInventoryID(bag)) or ICONS .. "INV_Misc_Bag_08")
        b.icon:SetDesaturated(C_Container.GetContainerNumSlots(bag) == 0)
    end
    title:SetText(ClassName(alt or db.chars[charKey] or { playerName, realm = GetRealmName() }, isLegacy))
    footer:SetText(("%d / %d free"):format(free, total))
    money:SetText(SKLib.Util.FormatMoney(shownMoney))
    UpdateFilters(); dirty = false
end

function Queue()
    dirty = true
    if renderQueued or not db or not win:IsShown() then return end
    renderQueued = true
    C_Timer.After(0, function() renderQueued = false; Render() end)
end

-- Window scripts --------------------------------------------
win:SetScript("OnShow", function() if dirty then Render() end end)
win:SetScript("OnHide", function()
    altPanel:Hide(); advPanel:Hide(); cfgPanel:Hide()
    if viewing then viewing = nil; Queue() end
end)
win:SetScript("OnDragStart", function(self) if not db.locked then self:StartMoving() end end)
win:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing(); self:SetUserPlaced(false)
    local s = self:GetScale()
    db.x, db.y = self:GetRight() - UIParent:GetRight() / s, self:GetBottom()
    self:ClearAllPoints(); self:SetPoint("BOTTOMRIGHT", UIParent, "BOTTOMRIGHT", db.x, db.y)
end)

-- Item tooltip counts ---------------------------------------
if TooltipDataProcessor then
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tooltip, data)
        if tooltip ~= GameTooltip or not (db and db.tooltipCounts) then return end
        local id = SafeNum(data and data.id, nil)
        if not id then return end
        local total, lines = 0, 0
        for key, c in pairs(db.chars) do
            local n = key == charKey and C_Item.GetItemCount(id) or CountOn(c, id)
            if n > 0 then
                tooltip:AddDoubleLine(ClassName(c), n)
                total, lines = total + n, lines + 1
            end
        end
        if lines > 1 then tooltip:AddDoubleLine("Total", total) end
    end)
end

-- Blizzard bag takeover -------------------------------------
local function Sync()
    syncQueued = false
    local open = false
    for _, f in ipairs(blizzard) do if f:IsShown() then open = true end end
    win:SetShown(open)
end

local function QueueSync()
    if syncQueued then return end
    syncQueued = true; C_Timer.After(0, Sync)
end

local function TakeOver()
    local hidden = CreateFrame("Frame"); hidden:Hide()
    local frames = { ContainerFrameCombinedBags }
    for i = 1, 13 do frames[#frames + 1] = _G["ContainerFrame" .. i] end
    for _, f in pairs(frames) do
        blizzard[#blizzard + 1] = f; f:SetParent(hidden)
        hooksecurefunc(f, "Show", QueueSync); hooksecurefunc(f, "Hide", QueueSync); hooksecurefunc(f, "SetShown", QueueSync)
    end
    for _, name in ipairs({ "ToggleAllBags", "OpenAllBags", "CloseAllBags", "ToggleBackpack",
        "ToggleBag", "OpenBackpack", "CloseBackpack", "OpenBag", "CloseBag" }) do
        if _G[name] then hooksecurefunc(name, QueueSync) end
    end
end

-- Events ----------------------------------------------------
local events = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD", "PLAYER_REGEN_ENABLED", "BAG_UPDATE_DELAYED",
    "ITEM_LOCK_CHANGED", "BAG_UPDATE_COOLDOWN", "PLAYER_MONEY", "GET_ITEM_INFO_RECEIVED", "PLAYER_LOGOUT", "MERCHANT_SHOW" }) do
    events:RegisterEvent(e)
end
events:SetScript("OnEvent", function(_, event, arg1)
    if event == "PLAYER_LOGIN" then
        SkBagsDB = SkBagsDB or {}; db = SkBagsDB
        for k, v in pairs(DEFAULTS) do if db[k] == nil then db[k] = v end end
        db.chars = db.chars or {}; db.ignoredItems = {}
        charKey = playerName .. "-" .. GetRealmName(); db.favorites = nil
        win:SetUserPlaced(false); win:ClearAllPoints()
        win:SetPoint("BOTTOMRIGHT", UIParent, "BOTTOMRIGHT", db.x or -40, db.y or 110)
        CreatePool(); TakeOver()
    elseif event == "MERCHANT_SHOW" then
        if db.autoSell then C_Timer.After(0.2, function() Scan(); SellJunk(); Queue() end) end
        return
    elseif event == "PLAYER_LOGOUT" then
        Scan(); Snapshot(); return
    elseif event == "PLAYER_MONEY" then
        if not viewing then money:SetText(SKLib.Util.FormatMoney(GetMoney())) end; return
    elseif event == "BAG_UPDATE_COOLDOWN" then
        if win:IsShown() and not viewing then
            for _, b in ipairs(buttons) do
                if b.bag and b.Cooldown then CooldownFrame_Set(b.Cooldown, C_Container.GetContainerItemCooldown(b.bag, b:GetID())) end
            end
        end
        return
    elseif event == "PLAYER_REGEN_ENABLED" then CreatePool()
    elseif event == "GET_ITEM_INFO_RECEIVED" then
        if not waiting[arg1] then return end; waiting[arg1] = nil
    end
    Queue()
end)

SKLib:RegisterThemeCallback("SkBags", function()
    if db then search:SetTextColor(unpack(COLORS.text)); Queue() end
end)
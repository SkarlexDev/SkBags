local _, ns = ...
local SafeNum, SafeStr = ns.SafeNum, ns.SafeStr

local function Category(item)
    local c = Enum.ItemClass
    if item.quality == 0 then return "Junk" end
    if item.quest or item.class == c.Questitem then return "Quest" end
    if item.class == c.Weapon or item.class == c.Armor then return "Gear" end
    if item.class == c.Consumable then return "Consumables" end
    if item.class == c.Tradegoods or item.class == c.Recipe then return "Materials" end
    return "Other"
end

-- One slot of any container (bags or bank). Returns nil when empty.
function ns.ReadItem(bag, slot)
    local info = C_Container.GetContainerItemInfo(bag, slot)
    local id = info and SafeNum(info.itemID, nil)
    if not id then return nil end
    local link = SafeStr(info.hyperlink, nil)
    local _, _, _, equip, _, class = C_Item.GetItemInfoInstant(id)
    local quest = C_Container.GetContainerItemQuestInfo(bag, slot)
    local item = {
        id = id, link = link, name = SafeStr(info.itemName, ""), icon = SafeNum(info.iconFileID, nil),
        count = SafeNum(info.stackCount, 1), quality = SafeNum(info.quality, 1),
        locked = info.isLocked and true or false, class = SafeNum(class, 99), ilvl = 0,
        quest = quest and (quest.isQuestItem or quest.questID ~= nil) or false,
        boe = not info.isBound and equip ~= "" and equip ~= "INVTYPE_NON_EQUIP_IGNORE",
        noValue = info.hasNoValue,
    }
    if class == Enum.ItemClass.Weapon or class == Enum.ItemClass.Armor then
        item.ilvl = SafeNum(link and C_Item.GetDetailedItemLevelInfo(link), 0)
        item.pending = item.ilvl == 0 -- data not cached yet
    end
    item.cat = Category(item)
    return item
end

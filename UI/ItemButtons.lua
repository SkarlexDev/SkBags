local _, ns = ...
local UI, COLORS = ns.UI, ns.COLORS

-- Icon, border, stack count and item level: shared by every kind of slot
local function AddArt(owner)
    local art = CreateFrame("Frame", nil, owner)
    art:SetAllPoints()
    art.icon = art:CreateTexture(nil, "ARTWORK")
    art.icon:SetPoint("TOPLEFT", 1, -1)
    art.icon:SetPoint("BOTTOMRIGHT", -1, 1)
    art.icon:SetTexCoord(0.06, 0.94, 0.06, 0.94)
    art.border = UI.Border(art)
    art.count = UI.Font(art:CreateFontString(nil, "OVERLAY"), 14, "OUTLINE")
    art.count:SetPoint("BOTTOMRIGHT", -2, 2)
    art.level = UI.Font(art:CreateFontString(nil, "OVERLAY"), 13, "OUTLINE")
    art.level:SetPoint("TOPLEFT", 2, -2)
    return art
end

function ns.PaintItem(art, item, db, r, g, b)
    art.icon:SetTexture(item and item.icon or nil)
    art.icon:SetShown(item ~= nil)
    art.icon:SetDesaturated(item and item.locked or false)
    UI.Font(art.count, db.countSize, "OUTLINE")
    UI.Font(art.level, db.levelSize, "OUTLINE")
    art.count:SetText(db.showCount and item and (item.count or 1) > 1 and item.count or "")
    local ilvl = item and item.ilvl or 0
    art.level:SetText(db.showLevel and ilvl > 0 and ilvl or "")
    if ilvl > 0 then
        local qr, qg, qb = C_Item.GetItemQualityColor(item.quality)
        art.level:SetTextColor(qr, qg, qb)
    end
    if r then
        art.border(r, g, b)
    elseif db.qualityBorders and item and item.quality > 1 then
        art.border(C_Item.GetItemQualityColor(item.quality))
    else
        art.border(unpack(COLORS.border))
    end
end

-- A real item button. Its holder carries the bag ID, the button the slot ID.
function ns.NewLiveButton(parent, name)
    local holder = CreateFrame("Frame", nil, parent)
    holder:Hide()
    local b = CreateFrame("ItemButton", name, holder, "ContainerFrameItemButtonTemplate")
    b:SetAllPoints()
    b.holder = holder
    UI.Background(holder)
    if b:GetNormalTexture() then b:GetNormalTexture():SetAlpha(0) end
    for _, key in ipairs({ "IconBorder", "NewItemTexture", "BattlepayItemTexture", "ItemSlotBackground" }) do
        if b[key] then b[key]:SetAlpha(0) end
    end
    for _, region in ipairs({ b.icon or _G[name .. "IconTexture"], b.Count or _G[name .. "Count"] }) do
        region:SetAlpha(0) -- drawn by the art frame instead
    end
    b.art = AddArt(holder)
    b.art:SetFrameLevel(b:GetFrameLevel() + 5)
    local glow = b.art:CreateTexture(nil, "OVERLAY")
    glow:SetAllPoints()
    glow:SetColorTexture(1, 1, 1, 0.15)
    glow:Hide()
    b:HookScript("OnEnter", function()
        glow:Show()
        GameTooltip:SetFrameStrata("TOOLTIP")
    end)
    b:HookScript("OnLeave", function() glow:Hide() end)
    return b
end

function ns.AssignSlot(button, bag, slot)
    button.bag = bag
    button.holder:SetID(bag)
    button:SetID(slot)
end

-- A read-only copy of a slot
function ns.NewViewButton(parent)
    local b = CreateFrame("Button", nil, parent)
    UI.Background(b)
    b.art = AddArt(b)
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

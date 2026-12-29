local _, ns = ...
local UI, Bags = ns.UI, ns.Bags
local ROW = 36
Bags.ROW = ROW
local charLists = {}

function Bags.UpdateCharLists()
    for _, list in ipairs(charLists) do
        if list:IsVisible() then list:Update() end
    end
end

local confirm, confirmText, pendingDelete
function Bags.HideConfirm()
    if confirm then confirm:Hide() end
end

local function AskDelete(key)
    if not confirm then
        confirm = UI.Panel(UIParent)
        confirm:SetSize(260, 90)
        confirm:SetFrameStrata("FULLSCREEN_DIALOG")
        confirm:SetPoint("CENTER", 0, 100)
        confirm:EnableMouse(true)
        confirmText = UI.Text(confirm, 13)
        confirmText:SetPoint("TOP", 0, -16)
        UI.Button(confirm, "Delete", 100, function()
            ns.bagsDB.chars[pendingDelete] = nil
            if Bags.viewing == pendingDelete then Bags.viewing = nil end
            confirm:Hide()
            Bags.Render()
            Bags.UpdateCharLists()
        end, 24):SetPoint("BOTTOMLEFT", 20, 12)
        UI.Button(confirm, "Cancel", 100, function() confirm:Hide() end, 24):SetPoint("BOTTOMLEFT", 140, 12)
    end
    local c = ns.bagsDB.chars[key]
    pendingDelete = key
    confirmText:SetText("Delete " .. c.name .. " - " .. c.realm .. "?")
    confirm:Show()
end

function Bags.NewCharList(parent, width, visible)
    local list = CreateFrame("Frame", nil, parent)
    list:SetSize(width, visible * ROW + 18)
    local rows, offset = {}, 0

    local total = UI.Text(list, 12)
    total:SetPoint("BOTTOMRIGHT", -8, 2)
    local range = UI.Text(list, 11)
    range:SetPoint("BOTTOMLEFT", 4, 2)
    local thumb = list:CreateTexture(nil, "ARTWORK")
    thumb:SetColorTexture(unpack(ns.COLORS.accent))
    thumb:SetWidth(2)

    local function Row(i)
        if rows[i] then return rows[i] end
        local row = CreateFrame("Button", nil, list)
        row:SetSize(width - 4, ROW - 2)
        row:SetPoint("TOPLEFT", 0, -(i - 1) * ROW)
        row.back = row:CreateTexture(nil, "BACKGROUND")
        row.back:SetAllPoints()
        row:SetHighlightTexture(ns.WHITE)
        row:GetHighlightTexture():SetVertexColor(1, 1, 1, 0.06)
        row.stripe = row:CreateTexture(nil, "ARTWORK")
        row.stripe:SetPoint("TOPLEFT")
        row.stripe:SetPoint("BOTTOMLEFT")
        row.stripe:SetWidth(2)
        row.name, row.gold, row.info = UI.Text(row, 13), UI.Text(row, 12), UI.Text(row, 11)
        row.name:SetPoint("TOPLEFT", 9, -4)
        row.gold:SetPoint("TOPRIGHT", -6, -4)
        row.info:SetPoint("BOTTOMLEFT", 9, 4)

        -- always visible on every character but your own
        row.delete = UI.CrossButton(row, 16, "Delete character", function() AskDelete(row.key) end)
        row.delete:SetPoint("BOTTOMRIGHT", -5, 3)
        row:SetScript("OnEnter", function()
            local c = ns.bagsDB.chars[row.key]
            if not c then return end
            UI.Tooltip(row, "ANCHOR_LEFT", c.name .. " - " .. c.realm, {
                { ns.Money(c.money) }, { "Updated " .. date("%d.%m %H:%M", c.time), 0.6, 0.6, 0.6 },
            })
        end)
        row:SetScript("OnLeave", GameTooltip_Hide)
        row:SetScript("OnClick", function()
            Bags.viewing = row.key ~= ns.charKey and row.key or nil
            Bags.Render()
            Bags.UpdateCharLists()
        end)
        rows[i] = row
        return row
    end

    function list:Update()
        local keys, gold = {}, 0
        for key, c in pairs(ns.bagsDB.chars) do
            keys[#keys + 1] = key
            gold = gold + c.money
        end
        table.sort(keys, function(a, b) return ns.bagsDB.chars[a].money > ns.bagsDB.chars[b].money end)
        offset = math.max(0, math.min(offset, #keys - visible))
        for i = 1, visible do
            local key = keys[i + offset]
            if key then
                local c, row = ns.bagsDB.chars[key], Row(i)
                local color = RAID_CLASS_COLORS[c.class]
                local free = 0
                for _, it in ipairs(c.slots) do
                    if not it then free = free + 1 end
                end
                row.key = key
                row.name:SetText((color and color:WrapTextInColorCode(c.name) or c.name)
                    .. (key == ns.charKey and "  |cff40ff40(you)|r" or key == Bags.viewing and "  |cffffd100(Bags.viewing)|r" or ""))
                row.info:SetText(("|cff888888%s  -  %d free|r"):format(ns.isLegacy and "Forever" or c.realm, free))
                row.gold:SetText(ns.Money(c.money))
                row.stripe:SetColorTexture(color and color.r or 1, color and color.g or 1, color and color.b or 1, 1)
                -- the character whose bags are on screen is the lit row
                local shown = key == (Bags.viewing or ns.charKey)
                row.back:SetColorTexture(1, 1, 1, shown and 0.1 or 0.02)
                row.delete:SetShown(key ~= ns.charKey)
                row:Show()
            elseif rows[i] then
                rows[i]:Hide()
            end
        end
        local scrolls = #keys > visible
        thumb:SetShown(scrolls)
        if scrolls then
            local height = visible * ROW - 2
            thumb:SetHeight(height * visible / #keys)
            thumb:ClearAllPoints()
            thumb:SetPoint("TOPRIGHT", 0, -height * offset / #keys)
        end
        total:SetText("Total  " .. ns.Money(gold))
        range:SetText(scrolls and ("|cff888888%d-%d of %d|r"):format(offset + 1, offset + visible, #keys) or "")
    end

    list:EnableMouseWheel(true)
    list:SetScript("OnMouseWheel", function(self, delta)
        offset = offset - delta
        self:Update()
    end)
    charLists[#charLists + 1] = list
    return list
end


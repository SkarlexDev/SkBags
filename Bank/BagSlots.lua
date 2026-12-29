local _, ns = ...
local UI, COLORS, Bank = ns.UI, ns.COLORS, ns.Bank

-- WoW Forever bank: 48 base slots plus bought bag slots that need a bag.
-- Client model: tab 1 is the base bank, tabs 2..9 are bag sockets.
local SOCKETS = 8
local LOCK = "Interface\\PetBattles\\PetBattle-LockIcon"

local function Container()
    return Enum.BagIndex.Characterbanktab or -2
end

local function SocketIcon(index)
    local ok, icon = pcall(function()
        local location = ItemLocation:CreateFromBagAndSlot(Container(), index)
        return C_Item.DoesItemExist(location) and C_Item.GetItemIcon(location) or nil
    end)
    return ok and icon or nil
end

function Bank.BuildBagSlots(frame, buyButton, onHover)
    local row = {}
    local label = UI.Text(frame, 14)
    label:SetPoint("BOTTOMLEFT", 12, 54)
    label:SetText("Bag slots:")
    local cost = UI.Text(frame, 14)
    cost:SetPoint("BOTTOMLEFT", 12, 17)
    if buyButton then
        buyButton:SetText("Purchase")
        buyButton:SetSize(120, 26)
    end

    local slots = {}
    for i = 1, SOCKETS do
        local index = i + 1 -- socket number used by the client
        local b = CreateFrame("Button", nil, frame)
        b:SetSize(34, 34)
        b:SetPoint("BOTTOMLEFT", 104 + (i - 1) * 39, 44)
        UI.Background(b)
        b.icon = b:CreateTexture(nil, "ARTWORK")
        b.border = UI.Border(b)
        b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        b:RegisterForDrag("LeftButton")

        -- picks up, places or swaps the bag, like the game's own socket
        local function UseSocket()
            if not (Bank.open and b.owned) then return end
            if InCombatLockdown() then print("SkBank: you cannot change bags in combat.") return end
            C_Container.PickupContainerItem(Container(), index)
        end
        b:SetScript("OnClick", UseSocket)
        b:SetScript("OnDragStart", UseSocket)
        b:SetScript("OnReceiveDrag", UseSocket)
        b:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:SetFrameStrata("TOOLTIP")
            if not self.owned then
                GameTooltip:SetText("Locked: buy this bag slot first")
            elseif not (Bank.open and GameTooltip:SetBagItem(Container(), index)) then
                GameTooltip:SetText("Empty bag slot: drop a bag here")
            end
            GameTooltip:Show()
            if self.bagID then onHover(self.bagID) end
        end)
        b:SetScript("OnLeave", function()
            GameTooltip_Hide()
            onHover(nil)
        end)
        slots[i] = b
    end

    function row:Update(tabs)
        for i, b in ipairs(slots) do
            local tab = tabs[i + 1]
            b.owned, b.bagID = tab ~= nil, tab and tab.id
            local icon = b.owned and Bank.open and SocketIcon(i + 1) or nil
            b.icon:ClearAllPoints()
            if b.owned then
                b.icon:SetPoint("TOPLEFT", 1, -1)
                b.icon:SetPoint("BOTTOMRIGHT", -1, 1)
                b.icon:SetTexCoord(0.06, 0.94, 0.06, 0.94)
                b.icon:SetTexture(icon)
                b.icon:SetShown(icon ~= nil)
                b.border(unpack(COLORS.accent))
            else
                b.icon:SetPoint("CENTER")
                b.icon:SetSize(18, 18)
                b.icon:SetTexCoord(0, 1, 0, 1)
                b.icon:SetTexture(LOCK)
                b.icon:Show()
                b.border(unpack(COLORS.border))
            end
        end

        local kind = Enum.BankType.Character
        local nextTab = Bank.open and C_Bank.FetchNextPurchasableBankTabData
            and C_Bank.FetchNextPurchasableBankTabData(kind)
        cost:SetShown(nextTab and true or false)
        cost:SetText(nextTab and ("Cost: " .. ns.Money(nextTab.tabCost)) or "")
        if buyButton and not InCombatLockdown() then
            buyButton:SetAttribute("overrideBankType", kind)
            buyButton:SetShown(nextTab and true or false)
            buyButton:ClearAllPoints()
            buyButton:SetPoint("BOTTOMLEFT", 180, 10)
        end
    end
    return row
end

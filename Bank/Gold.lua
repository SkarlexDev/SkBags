local _, ns = ...
local UI, COLORS, Bank = ns.UI, ns.COLORS, ns.Bank

function Bank.BuildGoldModal(frame)
    -- the shade covers the bank window and swallows clicks behind the popup
    local shade = CreateFrame("Frame", nil, frame)
    shade:SetAllPoints()
    shade:SetFrameStrata("DIALOG")
    shade:EnableMouse(true)
    shade:EnableMouseWheel(true)
    shade:SetScript("OnMouseWheel", function() end)
    local tint = shade:CreateTexture(nil, "BACKGROUND")
    tint:SetAllPoints()
    tint:SetColorTexture(0, 0, 0, 0.55)
    shade:Hide()

    local box = UI.Panel(shade)
    box:SetSize(320, 150)
    box:SetPoint("CENTER")

    local heading, info = UI.Text(box, 15), UI.Text(box, 12)
    heading:SetPoint("TOP", 0, -12)
    info:SetPoint("TOP", 0, -34)

    local inputs, withdraw = {}, false
    local function Close()
        for _, input in ipairs(inputs) do input:ClearFocus() end
        shade:Hide()
    end
    local function Available()
        return (withdraw and Bank.WarbandGold() or not withdraw and GetMoney()) or 0
    end
    local function RunTransfer(amount)
        if amount <= 0 then info:SetText("|cffff5555Enter an amount.|r") return end
        if amount > Available() then info:SetText("|cffff5555Not enough gold.|r") return end
        local fn = withdraw and C_Bank.WithdrawMoney or C_Bank.DepositMoney
        if Bank.open then pcall(fn, Enum.BankType.Account, amount) end
        Close()
    end
    local function Accept()
        local gold = tonumber(inputs[1]:GetText()) or 0
        local silver = tonumber(inputs[2]:GetText()) or 0
        local copper = tonumber(inputs[3]:GetText()) or 0
        RunTransfer(gold * 10000 + silver * 100 + copper)
    end

    local coins = { { "Gold", 110, 9 }, { "Silver", 64, 2 }, { "Copper", 64, 2 } }
    local x = 26
    for i, coin in ipairs(coins) do
        local input = UI.EditBox(box, coin[2])
        input:SetPoint("TOPLEFT", x, -58)
        input:SetNumeric(true)
        input:SetMaxLetters(coin[3])
        input:SetTextInsets(8, 22, 0, 0)
        local icon = input:CreateTexture(nil, "OVERLAY")
        icon:SetSize(14, 14)
        icon:SetPoint("RIGHT", -5, 0)
        icon:SetTexture("Interface\\MoneyFrame\\UI-" .. coin[1] .. "Icon")
        input:SetScript("OnEnterPressed", Accept)
        input:SetScript("OnEscapePressed", Close)
        input:SetScript("OnTabPressed", function() inputs[i % 3 + 1]:SetFocus() end)
        inputs[i] = input
        x = x + coin[2] + 15
    end

    UI.Button(box, "Accept", 92, Accept):SetPoint("BOTTOMLEFT", 14, 14)
    UI.Button(box, "All", 92, function() RunTransfer(Available()) end):SetPoint("BOTTOM", 0, 14)
    UI.Button(box, "Cancel", 92, Close):SetPoint("BOTTOMRIGHT", -14, 14)

    function shade:Open(isWithdraw)
        withdraw = isWithdraw
        heading:SetText(withdraw and "Amount to withdraw:" or "Amount to deposit:")
        info:SetText("Available  " .. ns.Money(Available()))
        for _, input in ipairs(inputs) do input:SetText("") end
        self:Show()
        inputs[1]:SetFocus()
    end
    return shade
end


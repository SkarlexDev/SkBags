local _, ns = ...
local UI, COLORS, Bank = ns.UI, ns.COLORS, ns.Bank
local SKLib = ns.SKLib

function Bank.BuildTabEditor(frame)
    local ICON, COLS, ROWS, STEP = 36, 8, 5, 40
    local editor = UI.Panel(frame)
    editor:SetSize(COLS * STEP + 24, 530)
    editor:SetFrameStrata("FULLSCREEN_DIALOG")
    editor:SetClampedToScreen(true)
    editor:EnableMouse(true)
    editor:Hide()

    local kind, tabID, icon, flags, offset = nil, nil, nil, 0, 0
    local iconSet, icons, checks, cells, filters, expansions = "all", {}, {}, {}, {}, {}
    local flag = Enum.BagSlotFlags or {}

    local function Label(text, x, y)
        local fs = UI.Text(editor, 13)
        fs:SetPoint("TOPLEFT", x, y)
        fs:SetText(text)
    end
    local function Texture(value)
        if type(value) == "number" then return value end
        return "Interface\\Icons\\" .. tostring(value)
    end

    Label("Tab name", 14, -12)
    local nameBox = UI.EditBox(editor, 230)
    nameBox:SetPoint("TOPLEFT", 14, -30)
    nameBox:SetMaxLetters(15)
    nameBox:SetScript("OnEscapePressed", function() editor:Hide() end)
    local preview = editor:CreateTexture(nil, "ARTWORK")
    preview:SetSize(40, 40)
    preview:SetPoint("TOPRIGHT", -14, -14)

    local function Paint()
        preview:SetTexture(Texture(icon))
        for key, b in pairs(checks) do
            local on = bit.band(flags, flag[key]) ~= 0
            b.state:SetText(on and "|cff40ff40x|r" or "")
            UI.Highlight(b, on)
        end
        local current = flag.ExpansionCurrent and bit.band(flags, flag.ExpansionCurrent) ~= 0
        local legacy = flag.ExpansionLegacy and bit.band(flags, flag.ExpansionLegacy) ~= 0
        for key, b in pairs(expansions) do
            UI.Highlight(b, key == (current and "ExpansionCurrent" or legacy and "ExpansionLegacy" or "all"))
        end
        for key, b in pairs(filters) do UI.Highlight(b, key == iconSet) end
        for i, cell in ipairs(cells) do
            local value = icons[offset * COLS + i]
            cell.value = value
            cell:SetShown(value ~= nil)
            if value then
                cell.texture:SetTexture(Texture(value))
                cell.border(unpack(value == icon and COLORS.accent or COLORS.border))
            end
        end
    end

    -- expansion (only one of them can be set)
    Label("Expansion:", 14, -66)
    local x = 14
    for _, option in ipairs({ { "all", "All" }, { "ExpansionCurrent", "Current" }, { "ExpansionLegacy", "Legacy" } }) do
        local key = option[1]
        if key == "all" or flag[key] then
            local b = UI.Button(editor, option[2], 80, function()
                for _, name in ipairs({ "ExpansionCurrent", "ExpansionLegacy" }) do
                    if flag[name] then flags = bit.band(flags, bit.bnot(flag[name])) end
                end
                if key ~= "all" then flags = bit.bor(flags, flag[key]) end
                Paint()
            end, 22)
            b:SetPoint("TOPLEFT", x, -84)
            expansions[key] = b
            x = x + 86
        end
    end

    local function Check(key, label, cx, cy)
        if not flag[key] then return end
        local b = UI.Button(editor, "", 20, function()
            flags = bit.bxor(flags, flag[key])
            Paint()
        end, 20)
        b:SetPoint("TOPLEFT", cx, cy)
        b.state = UI.Text(b, 14)
        b.state:SetPoint("CENTER")
        Label(label, cx + 26, cy - 3)
        checks[key] = b
    end
    Label("Assign to tab:", 14, -116)
    Check("ClassEquipment", "Equipment", 14, -134)
    Check("ClassConsumables", "Consumables", 14, -158)
    Check("ClassProfessionGoods", "Profession goods", 14, -182)
    Check("ClassReagents", "Reagents", 170, -134)
    Check("ClassJunk", "Junk", 170, -158)
    Check("DisableAutoSort", "Ignore this tab on cleanup", 14, -212)

    Label("Choose an icon:", 14, -240)
    local function LoadIcons()
        wipe(icons)
        icons[1] = 134400 -- question mark
        if iconSet ~= "items" and GetMacroIcons then GetMacroIcons(icons) end
        if iconSet ~= "spells" and GetMacroItemIcons then GetMacroItemIcons(icons) end
        offset = 0
    end
    for i, option in ipairs({ { "all", "All icons" }, { "spells", "Spells" }, { "items", "Items" } }) do
        local b = UI.Button(editor, option[2], 76, function()
            iconSet = option[1]
            LoadIcons()
            Paint()
        end, 22)
        b:SetPoint("TOPLEFT", 14 + (i - 1) * 82, -258)
        filters[option[1]] = b
    end

    for i = 1, COLS * ROWS do
        local cell = CreateFrame("Button", nil, editor)
        cell:SetSize(ICON, ICON)
        cell:SetPoint("TOPLEFT", 14 + ((i - 1) % COLS) * STEP, -288 - math.floor((i - 1) / COLS) * STEP)
        cell.texture = cell:CreateTexture(nil, "ARTWORK")
        cell.texture:SetPoint("TOPLEFT", 1, -1)
        cell.texture:SetPoint("BOTTOMRIGHT", -1, 1)
        cell.border = UI.Border(cell)
        cell:SetScript("OnClick", function(self)
            icon = self.value
            Paint()
        end)
        cells[i] = cell
    end
    editor:EnableMouseWheel(true)
    editor:SetScript("OnMouseWheel", function(_, delta)
        local last = math.max(0, math.ceil(#icons / COLS) - ROWS)
        offset = math.max(0, math.min(last, offset - delta * 2))
        Paint()
    end)

    UI.Button(editor, "Cancel", 90, function() editor:Hide() end):SetPoint("BOTTOMRIGHT", -14, 12)
    UI.Button(editor, "Okay", 90, function()
        local name = strtrim(nameBox:GetText())
        if name == "" then print("SkBank: the tab needs a name.") return end
        if Bank.open then
            local ok, err = pcall(C_Bank.UpdateBankTabSettings, kind, tabID, name, icon, flags)
            if not ok then print("SkBank: " .. tostring(err)) end
        end
        editor:Hide()
    end):SetPoint("BOTTOMRIGHT", -110, 12)

    editor:SetScript("OnHide", function()
        nameBox:ClearFocus()
        if frame.restorePoint then -- put the window back where it was
            frame:ClearAllPoints()
            frame:SetPoint(unpack(frame.restorePoint))
            frame.restorePoint = nil
        end
    end)

    -- slide the window right when there is no room on its left
    local function MakeRoom()
        local need = Bank.drawer:GetWidth() + editor:GetWidth() + 12
        local left, bottom = frame:GetLeft(), frame:GetBottom()
        local screen = UIParent:GetWidth() * UIParent:GetEffectiveScale() / frame:GetEffectiveScale()
        local target = math.min(need, math.max(0, screen - frame:GetWidth()))
        if not left or left >= target or frame.restorePoint then return end
        local point, _, relative, x, y = frame:GetPoint(1)
        frame.restorePoint = { point, UIParent, relative, x, y }
        frame:ClearAllPoints()
        frame:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", target, bottom)
    end

    function editor:Open(bankKind, id)
        for _, data in ipairs(C_Bank.FetchPurchasedBankTabData(bankKind) or {}) do
            if data.ID == id then
                kind, tabID = bankKind, id
                icon = data.icon or 134400
                flags = data.depositFlags or 0 -- unknown bits are kept as they are
                nameBox:SetText(data.name or "")
                if #icons == 0 then LoadIcons() end
                offset = 0
                MakeRoom()
                self:ClearAllPoints()
                self:SetPoint("TOPRIGHT", Bank.drawer, "TOPLEFT", -4, 0)
                self:Show()
                Paint()
                return
            end
        end
    end
    return editor
end


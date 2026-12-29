local _, ns = ...
local UI, COLORS, Bank = ns.UI, ns.COLORS, ns.Bank
local SKLib = ns.SKLib

function Bank.BuildTabsDrawer(frame)
    local WIDTH, ROW = 224, 42
    local panel = UI.Panel(frame)
    local drawerButtons = {}
    panel:SetWidth(WIDTH)
    panel:SetPoint("TOPRIGHT", frame, "TOPLEFT", -4, 0)
    panel:SetFrameStrata("DIALOG")
    panel:EnableMouse(true)
    panel:Hide()

    local heading = UI.Text(panel, 15)
    heading:SetPoint("TOPLEFT", 12, -12)
    heading:SetText("Bank tabs")
    UI.Button(panel, "X", 22, function() panel:Hide() end, 22):SetPoint("TOPRIGHT", -8, -8)

    local function Select(i)
        ns.bankDB.allTabs = i == 0
        if i > 0 then Bank.View().tab = i end
        Bank.View().offset = 0
        Bank.Refresh()
    end

    local function Row(i)
        if drawerButtons[i] then return drawerButtons[i] end
        local row = CreateFrame("Button", nil, panel)
        row:SetSize(WIDTH - 16, ROW - 4)
        row:SetPoint("TOPLEFT", 8, -40 - i * ROW)
        row:RegisterForClicks("LeftButtonUp", "RightButtonUp")

        local back = row:CreateTexture(nil, "BACKGROUND")
        back:SetAllPoints()
        back:SetColorTexture(unpack(COLORS.panel))
        SKLib:TrackTextureTheme(back, COLORS.panel)
        row:SetHighlightTexture("Interface\\Buttons\\WHITE8x8")
        row:GetHighlightTexture():SetVertexColor(1, 1, 1, 0.07)

        row.stripe = row:CreateTexture(nil, "ARTWORK")
        row.stripe:SetPoint("TOPLEFT")
        row.stripe:SetPoint("BOTTOMLEFT")
        row.stripe:SetWidth(3)
        row.icon = row:CreateTexture(nil, "ARTWORK")
        row.icon:SetSize(30, 30)
        row.icon:SetPoint("LEFT", 9, 0)
        row.icon:SetTexCoord(0.06, 0.94, 0.06, 0.94)

        row.name, row.info = UI.Text(row, 13), UI.Text(row, 11)
        row.name:SetPoint("TOPLEFT", 47, -5)
        row.name:SetPoint("RIGHT", -32, 0)
        row.name:SetJustifyH("LEFT")
        row.name:SetWordWrap(false)
        row.info:SetPoint("BOTTOMLEFT", 47, 5)
        row.info:SetAlpha(0.6)

        -- gear: same as right-click
        row.gear = UI.IconButton(row, "Trade_Engineering", 22, "Tab settings", function()
            if Bank.open and row.tabID then Bank.editor:Open(Bank.Kind(), row.tabID) end
        end)
        row.gear:SetPoint("RIGHT", -6, 0)

        row:SetScript("OnClick", function(_, mouse)
            if mouse ~= "RightButton" then
                Select(i)
            elseif Bank.open and row.tabID then
                Bank.editor:Open(Bank.Kind(), row.tabID)
            end
        end)
        drawerButtons[i] = row
        return row
    end

    local function Free(tab)
        local free = 0
        for slot = 1, #tab.slots do
            if not tab.slots[slot] then free = free + 1 end
        end
        return free, #tab.slots
    end

    function panel:Update(tabs)
        local state = Bank.View()
        local allFree, allSize = 0, 0
        for _, tab in ipairs(tabs) do
            local free, size = Free(tab)
            allFree, allSize = allFree + free, allSize + size
        end
        for i = 0, math.max(#tabs, #drawerButtons) do
            local row = Row(i)
            row:SetShown(i <= #tabs)
            if i <= #tabs then
                local tab = i > 0 and tabs[i] or nil
                local free, size = allFree, allSize
                if tab then free, size = Free(tab) end
                row.tabID = tab and tab.id
                row.name:SetText(not tab and "All tabs"
                    or (tab.name and tab.name ~= "" and tab.name) or ("Tab " .. i))
                row.info:SetText(("%d / %d free"):format(free, size))
                row.icon:SetTexture(tab and (tab.icon or 134400) or ns.ICONS .. "INV_Misc_Bag_08")
                row.gear:SetShown(Bank.open and tab ~= nil)
                local active = i == (ns.bankDB.allTabs and 0 or state.tab)
                row.stripe:SetColorTexture(unpack(active and COLORS.accent or COLORS.border))
                row.name:SetTextColor(unpack(active and COLORS.accent or COLORS.text))
            end
        end
        panel:SetHeight(44 + (#tabs + 1) * ROW)
    end

    panel:SetScript("OnHide", function()
        if Bank.editor then Bank.editor:Hide() end
    end)
    return panel
end


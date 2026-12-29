local _, ns = ...
local UI = ns.UI

-- Tabbed settings window. getDB is a function because saved data loads late.
function ns.NewSettings(title, getDB, onChange)
    local f = UI.Window(nil)
    f:SetFrameStrata("DIALOG")
    f:SetSize(440, 470)
    f:SetPoint("CENTER")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)

    local heading = UI.Text(f, 14)
    heading:SetPoint("TOPLEFT", 10, -10)
    heading:SetText(title)
    UI.Button(f, "X", 22, function() f:Hide() end, 20):SetPoint("TOPRIGHT", -10, -6)

    local pages, tabs, updates, page, y = {}, {}, {}, nil, 0
    local function Refresh()
        for _, update in ipairs(updates) do update() end
    end
    local function Changed()
        Refresh()
        onChange()
    end
    local function Label(text, x, top)
        local fs = UI.Text(page, 13)
        fs:SetPoint("TOPLEFT", x, top)
        fs:SetText(text)
        return fs
    end
    local function Button(text, x, width, onClick)
        local b = UI.Button(page, text, width, onClick, 20)
        b:SetPoint("TOPLEFT", x, y)
        return b
    end
    local function Select(index)
        for i, p in ipairs(pages) do
            p:SetShown(i == index)
            UI.Highlight(tabs[i], i == index)
        end
        Refresh()
    end

    function f:Page(name)
        local index = #pages + 1
        page = CreateFrame("Frame", nil, f)
        page:SetPoint("TOPLEFT", 0, -62)
        page:SetSize(440, 364)
        pages[index], y = page, 0
        tabs[index] = UI.Button(f, name, 102, function() Select(index) end, 20)
        tabs[index]:SetPoint("TOPLEFT", 10 + (index - 1) * 106, -34)
        return page
    end
    function f:Stepper(label, key, low, high, step, percent)
        Label(label, 16, y - 3)
        local function Adjust(direction)
            local db = getDB()
            local v = math.floor((db[key] + direction * step) / step + 0.5) * step
            db[key] = math.max(low, math.min(high, v))
            Changed()
        end
        Button("-", 320, 22, function() Adjust(-1) end)
        local value = Label("", 356, y - 3)
        Button("+", 402, 22, function() Adjust(1) end)
        updates[#updates + 1] = function()
            local v = getDB()[key]
            value:SetText(percent and (math.floor(v * 100 + 0.5) .. "%") or v)
        end
        y = y - 30
    end
    function f:Toggle(label, key)
        Label(label, 16, y - 3)
        local b = Button("", 378, 46, function()
            local db = getDB()
            db[key] = not db[key]
            Changed()
        end)
        local state = UI.Text(b, 12)
        state:SetPoint("CENTER")
        updates[#updates + 1] = function()
            state:SetText(getDB()[key] and "|cff40ff40On|r" or "|cff999999Off|r")
        end
        y = y - 30
    end
    function f:FooterButton(text, x, onClick)
        UI.Button(f, text, 130, onClick, 20):SetPoint("TOPLEFT", x, -438)
    end
    function f:OnRefresh(fn) updates[#updates + 1] = fn end
    function f:Open(index)
        if self:IsShown() and not index then self:Hide() return end
        self:Show()
        Select(index or 1)
    end
    return f
end

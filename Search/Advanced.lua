local _, ns = ...
local UI, COLORS = ns.UI, ns.COLORS

-- Builds the query text and reads it back from the search box it belongs to
function ns.NewAdvanced(parent, target)
    local list = target.terms
    local panel = UI.Panel(parent)
    local typeTop = -120 - math.ceil(#ns.QUALITY_LABELS / 2) * 24 -- follows the quality grid
    local Open
    panel:SetSize(248, 238 - typeTop)
    panel:SetFrameStrata("DIALOG")
    panel:SetClampedToScreen(true)
    panel:EnableMouse(true)
    panel:Hide()

    local qualities, types, extra, boe = {}, {}, {}, nil
    local nameBox, excludeBox, minBox, maxBox, Apply

    local function Label(text, x, y)
        local fs = UI.Text(panel, 13)
        fs:SetPoint("TOPLEFT", x, y)
        fs:SetText(text)
    end
    local function Input(x, y, width)
        local box = UI.EditBox(panel, width, 22)
        box:SetPoint("TOPLEFT", x, y)
        box:SetTextInsets(6, 6, 0, 0)
        UI.Font(box, 13)
        box:SetTextColor(unpack(COLORS.text))
        box:SetScript("OnEscapePressed", box.ClearFocus)
        box:SetScript("OnEnterPressed", function() Apply() end)
        return box
    end
    local function Button(text, x, y, width, onClick)
        local b = UI.Button(panel, text, width, onClick, 22)
        b:SetPoint("TOPLEFT", x, y)
        return b
    end
    local function Mark(b, on)
        b.selected = on
        b.normalBorderColor = on and COLORS.accent or COLORS.border
        b:SetBackdropBorderColor(unpack(b.normalBorderColor))
        b:SetAlpha(on and 1 or 0.55)
    end
    local function Toggle(text, i, top)
        local b
        b = Button(text, 10 + ((i - 1) % 2) * 116, top - math.floor((i - 1) / 2) * 24, 112,
            function() Mark(b, not b.selected) end)
        Mark(b, false)
        return b
    end

    Label("Name (comma = or)", 10, -10)
    nameBox = Input(10, -26, 228)
    Label("Exclude", 10, -54)
    excludeBox = Input(10, -70, 228)

    Label("Quality", 10, -100)
    for i, name in ipairs(ns.QUALITY_LABELS) do
        local _, _, _, hex = C_Item.GetItemQualityColor(i - 1)
        qualities[i] = Toggle("|c" .. hex .. name:gsub("^%l", string.upper) .. "|r", i, -116)
        qualities[i].key = name
    end

    Label("Type", 10, typeTop)
    for i, cat in ipairs(ns.CATEGORIES) do
        types[i] = Toggle(cat[1], i, typeTop - 16)
        types[i].key = cat[1]:lower()
    end
    Label("Item level: min", 10, typeTop - 96)
    Label("max", 126, typeTop - 96)
    minBox, maxBox = Input(10, typeTop - 112, 112), Input(126, typeTop - 112, 112)
    minBox:SetNumeric(true)
    maxBox:SetNumeric(true)
    boe = Toggle("Bind on Equip", 1, typeTop - 144)

    local function Selected(list)
        local keys = {}
        for _, b in ipairs(list) do
            if b.selected then keys[#keys + 1] = b.key end
        end
        return table.concat(keys, ",")
    end
    local function Parts(text)
        local out = {}
        for _, v in ipairs(ns.Split(text:lower(), ",")) do
            v = v:match("^%s*(.-)%s*$")
            if v ~= "" then out[#out + 1] = v end
        end
        return out
    end
    local function Quote(v)
        v = v:gsub('"', "")
        return v:find("%s") and ('"' .. v .. '"') or v
    end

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
            v = Quote(v)
            Add(v:sub(1, 1) == '"' and "-name:" .. v or "-" .. v)
        end
        local q, kind = Selected(qualities), Selected(types)
        if q ~= "" then Add("q:" .. q) end
        if kind ~= "" then Add("type:" .. kind) end
        if minBox:GetText() ~= "" then Add("ilvl>=" .. minBox:GetText()) end
        if maxBox:GetText() ~= "" then Add("ilvl<=" .. maxBox:GetText()) end
        if boe.selected then Add("boe") end
        for _, v in ipairs(extra) do Add(v) end
        target:SetText(table.concat(query, " "))
        target:ClearFocus()
        panel:Hide()
    end

    local function Load()
        local words, excluded, named = {}, {}, nil
        wipe(extra)
        for _, b in ipairs(qualities) do Mark(b, false) end
        for _, b in ipairs(types) do Mark(b, false) end
        Mark(boe, false)
        minBox:SetText("")
        maxBox:SetText("")
        for _, t in ipairs(list) do
            if t.neg and (t.field == "word" or (t.field == "name" and #t.values == 1)) then
                excluded[#excluded + 1] = t.values[1]
            elseif t.neg then
                extra[#extra + 1] = t.raw
            elseif t.field == "word" then
                words[#words + 1] = t.raw
            elseif t.field == "name" and not named then
                named = #t.values > 1 and table.concat(t.values, ", ") or t.value
            elseif t.field == "q" or t.field == "type" then
                for i, b in ipairs(t.field == "q" and qualities or types) do
                    local key = t.field == "q" and i - 1 or b.key
                    if t.set[key] then Mark(b, true) end
                end
            elseif t.field == "ilvl" and t.op == ">=" then
                minBox:SetText(t.n)
            elseif t.field == "ilvl" and t.op == "<=" then
                maxBox:SetText(t.n)
            elseif t.field == "boe" then
                Mark(boe, true)
            else
                extra[#extra + 1] = t.raw
            end
        end
        if named then
            for _, w in ipairs(words) do extra[#extra + 1] = w end
        end
        nameBox:SetText(named or table.concat(words, " "))
        excludeBox:SetText(table.concat(excluded, ", "))
    end

    Button("Search", 10, typeTop - 204, 112, function() Apply() end)
    Button("Clear", 126, typeTop - 204, 112, function()
        target:SetText("")
        Load()
    end)

    function Open()
        if panel:IsShown() then panel:Hide() return end
        Load()
        panel:Show()
    end
    return panel, Open
end

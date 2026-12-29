local _, ns = ...
local SKLib, COLORS = ns.SKLib, ns.COLORS
local Kit = SKLib.UI
local UI = {}
ns.UI = UI

function UI.Font(fs, size, flags)
    fs:SetFont(SKLib.Theme.fonts.interface, size, flags or "")
    return fs
end

function UI.Text(parent, size)
    local fs = Kit:FontBuilder({ parent = parent, size = size })
    fs:ClearAllPoints()
    return fs
end

function UI.Panel(parent, name, background)
    local f = Kit:FrameBuilder({ parent = parent, frameName = name,
        background = background or COLORS.background, border = COLORS.border })
    f:ClearAllPoints()
    return f
end

function UI.Button(parent, text, width, onClick, height)
    local b = Kit:ButtonBuilder({ parent = parent, width = width, height = height or 26,
        text = text, onClickScript = onClick })
    b:ClearAllPoints()
    return b
end

function UI.Tooltip(owner, anchor, title, lines)
    GameTooltip:SetOwner(owner, anchor or "ANCHOR_RIGHT")
    GameTooltip:SetFrameStrata("TOOLTIP")
    if title then GameTooltip:SetText(title) end
    for _, line in ipairs(lines or {}) do
        GameTooltip:AddLine(line[1], line[2] or 1, line[3] or 1, line[4] or 1)
    end
    GameTooltip:Show()
end

function UI.IconButton(parent, icon, size, tip, onClick)
    local b = Kit:ButtonBuilder({ parent = parent, width = size, height = size, onClickScript = onClick,
        onEnterScript = function(self)
            if tip then UI.Tooltip(self, "ANCHOR_LEFT", tip) end
        end,
        onLeaveScript = GameTooltip_Hide })
    b:ClearAllPoints()
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetPoint("TOPLEFT", 2, -2)
    b.icon:SetPoint("BOTTOMRIGHT", -2, 2)
    b.icon:SetTexture(type(icon) == "number" and icon or (ns.ICONS .. icon))
    b.icon:SetTexCoord(0.06, 0.94, 0.06, 0.94)
    return b
end

-- A red X drawn with a game texture, so it is always visible
function UI.CrossButton(parent, size, tip, onClick)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(size, size)
    b:SetNormalTexture("Interface\\Buttons\\UI-GroupLoot-Pass-Up")
    b:SetPushedTexture("Interface\\Buttons\\UI-GroupLoot-Pass-Down")
    b:SetHighlightTexture("Interface\\Buttons\\UI-GroupLoot-Pass-Highlight", "ADD")
    b:SetScript("OnClick", onClick)
    b:SetScript("OnEnter", function(self) UI.Tooltip(self, "ANCHOR_LEFT", tip) end)
    b:SetScript("OnLeave", GameTooltip_Hide)
    return b
end

function UI.EditBox(parent, width, height)
    local box = Kit:FrameBuilder({ parent = parent, frameType = "EditBox",
        background = COLORS.panel, border = COLORS.border })
    box:ClearAllPoints()
    box:SetSize(width, height or 26)
    box:SetTextInsets(8, 8, 0, 0)
    box:SetAutoFocus(false)
    UI.Font(box, 14)
    box:SetTextColor(unpack(COLORS.text))
    box:SetScript("OnEnterPressed", box.ClearFocus)
    box:SetScript("OnEscapePressed", box.ClearFocus)
    return box
end

-- Search box: placeholder, permanent clear button and its own parsed terms
function UI.SearchBox(parent, hint, onChange)
    local box = UI.EditBox(parent, 260)
    box.terms = {}
    box:SetTextInsets(8, 28, 0, 0)
    local placeholder = UI.Text(box, 13)
    placeholder:SetPoint("LEFT", 8, 0)
    placeholder:SetPoint("RIGHT", -28, 0)
    placeholder:SetJustifyH("LEFT")
    placeholder:SetWordWrap(false)
    placeholder:SetText(hint)
    placeholder:SetAlpha(0.5)
    local function Clear()
        box:SetText("")
        box:ClearFocus()
    end
    box.clear = UI.CrossButton(box, 16, "Clear search", Clear)
    box.clear:SetPoint("RIGHT", -5, 0)
    box:SetScript("OnEscapePressed", Clear)
    box:SetScript("OnTextChanged", function(self)
        local text = self:GetText()
        placeholder:SetShown(text == "")
        ns.ParseQuery(text, self.terms)
        onChange()
    end)
    return box
end

-- Four 1px lines; returns a colour setter
function UI.Border(owner)
    local edges = {}
    for i, p in ipairs({ { "TOPLEFT", "TOPRIGHT" }, { "BOTTOMLEFT", "BOTTOMRIGHT" },
        { "TOPLEFT", "BOTTOMLEFT" }, { "TOPRIGHT", "BOTTOMRIGHT" } }) do
        local t = owner:CreateTexture(nil, "OVERLAY")
        t:SetPoint(p[1]); t:SetPoint(p[2])
        if i < 3 then PixelUtil.SetHeight(t, 1) else PixelUtil.SetWidth(t, 1) end
        edges[i] = t
    end
    return function(r, g, b)
        for _, t in ipairs(edges) do t:SetColorTexture(r, g, b, 1) end
    end
end

function UI.Highlight(button, active)
    button.normalBorderColor = active and COLORS.accent or COLORS.border
    button:SetBackdropBorderColor(unpack(button.normalBorderColor))
end

function UI.Background(frame)
    local back = frame:CreateTexture(nil, "BACKGROUND")
    back:SetAllPoints()
    back:SetColorTexture(unpack(COLORS.panel))
    SKLib:TrackTextureTheme(back, COLORS.panel)
    return back
end

function UI.Window(name)
    local f = UI.Panel(UIParent, name)
    f:Hide()
    f:SetFrameStrata("HIGH")
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f:SetMovable(true)
    f:RegisterForDrag("LeftButton")
    return f
end

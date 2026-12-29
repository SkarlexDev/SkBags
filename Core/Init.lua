local _, ns = ...
local SKLib = assert(_G.SKLib, "SkBags requires SKLib")
ns.SKLib, ns.COLORS = SKLib, SKLib.Theme.colors
ns.WHITE, ns.ICONS = "Interface\\Buttons\\WHITE8x8", "Interface\\Icons\\"

-- Client compatibility: everything legacy-specific is decided here
local isLegacy = SKLib.isLegacyInterface
if type(isLegacy) == "function" then isLegacy = isLegacy(SKLib) end
ns.isLegacy, ns.hasWarband = isLegacy and true or false, not isLegacy
local interface = tonumber(SKLib.interface) or 0
ns.isForever = ns.isLegacy and interface >= 16000 and interface < 20000
    or (WOW_PROJECT_CAMELOT ~= nil and WOW_PROJECT_ID == WOW_PROJECT_CAMELOT)

ns.playerName = UnitName("player")
if isLegacy then
    local _, surname = UnitFullName("player")
    ns.playerName = ns.playerName .. (surname or "")
end

-- Index - 1 is the item quality ID
ns.QUALITY_LABELS = { "poor", "common", "uncommon", "rare", "epic" }
if not isLegacy then
    for _, name in ipairs({ "legendary", "artifact", "heirloom" }) do
        ns.QUALITY_LABELS[#ns.QUALITY_LABELS + 1] = name
    end
end
ns.CATEGORIES = {
    { "Gear", "INV_Chest_Chain" }, { "Consumables", "INV_Potion_54" },
    { "Materials", "INV_Fabric_Linen_01" }, { "Quest", "INV_Misc_Note_01" },
    { "Other", "INV_Misc_Gear_01" }, { "Junk", "INV_Misc_Coin_01" },
}

-- Utilities (secret-value guards for Midnight)
local function IsSecret(value)
    if type(issecretvalue) ~= "function" then return false end
    local ok, secret = pcall(issecretvalue, value)
    return ok and secret
end
function ns.SafeNum(value, fallback)
    if type(value) == "number" and not IsSecret(value) then return value end
    return fallback
end
function ns.SafeStr(value, fallback)
    if type(value) == "string" and not IsSecret(value) then return value end
    return fallback
end
function ns.ClassName(c, nameOnly)
    local color = RAID_CLASS_COLORS[c.class]
    local text = nameOnly and c.name or (c.name .. " - " .. c.realm)
    return color and color:WrapTextInColorCode(text) or text
end
function ns.Money(value)
    return SKLib.Util.FormatMoney(value or 0)
end

-- Events: one frame, many listeners, called in registration order
local frame, listeners = CreateFrame("Frame"), {}
function ns.On(event, handler)
    if not listeners[event] then
        listeners[event] = {}
        pcall(frame.RegisterEvent, frame, event) -- unknown events are skipped
    end
    table.insert(listeners[event], handler)
end
frame:SetScript("OnEvent", function(_, event, ...)
    for _, handler in ipairs(listeners[event] or {}) do handler(event, ...) end
end)

-- Saved variables: one table for the bags, one for the bank
local function Defaults(db, values)
    for k, v in pairs(values) do
        if db[k] == nil then db[k] = v end
    end
    return db
end

ns.BAG_DEFAULTS = {
    width = 12, size = 34, gap = 3, scale = 1, opacity = 1, dim = 0.2, countSize = 14, levelSize = 13,
    showLevel = true, showCount = true, qualityBorders = true, materialBorders = true, reagentBorders = true,
    showMoney = true, showFree = true, showBags = false, locked = false,
    emptyTop = true, fillReagent = true, autoSell = false, tooltipCounts = true,
}
ns.BANK_DEFAULTS = {
    columns = 16, rows = 10, slotSize = 40, scale = 1, opacity = 1, dim = 0.2, countSize = 14, levelSize = 13,
    showLevel = true, showCount = true, qualityBorders = true, allTabs = true, replaceBank = true, locked = false,
}

ns.On("PLAYER_LOGIN", function()
    SkBagsDB, SkBankDB = SkBagsDB or {}, SkBankDB or {}
    ns.bagsDB = Defaults(SkBagsDB, ns.BAG_DEFAULTS)
    ns.bankDB = Defaults(SkBankDB, ns.BANK_DEFAULTS)
    ns.bagsDB.chars = ns.bagsDB.chars or {}
    ns.bagsDB.ignoredItems = {}
    ns.bankDB.chars = ns.bankDB.chars or {}
    ns.bankDB.columns = math.max(14, ns.bankDB.columns)
    ns.charKey = ns.playerName .. "-" .. GetRealmName()
end)

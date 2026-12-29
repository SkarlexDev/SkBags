local _, ns = ...
local Bags = ns.Bags

local cfg = ns.NewSettings("SkBags settings", function() return ns.bagsDB end, function() Bags.Render() end)

cfg:Page("Layout")
cfg:Stepper("Columns", "width", 10, 20, 1)
cfg:Stepper("Slot size", "size", 28, 48, 2)
cfg:Stepper("Slot spacing", "gap", 0, 8, 1)
cfg:Stepper("Window scale", "scale", 0.6, 1.5, 0.05, true)
cfg:Stepper("Background opacity", "opacity", 0.2, 1, 0.1, true)
cfg:Stepper("Search fade", "dim", 0, 0.6, 0.1, true)
cfg:Stepper("Stack count font", "countSize", 8, 20, 1)
cfg:Stepper("Item level font", "levelSize", 8, 20, 1)

cfg:Page("Display")
cfg:Toggle("Item level", "showLevel")
cfg:Toggle("Stack count", "showCount")
cfg:Toggle("Quality borders", "qualityBorders")
cfg:Toggle("Material borders", "materialBorders")
cfg:Toggle("Reagent bag borders", "reagentBorders")
cfg:Toggle("Gold", "showMoney")
cfg:Toggle("Free slots", "showFree")
cfg:Toggle("Bag bar", "showBags")
cfg:Toggle("Lock window", "locked")

cfg:Page("Features")
cfg:Toggle("Empty slots at top after sort", "emptyTop")
cfg:Toggle("Move reagents to reagent bag", "fillReagent")
cfg:Toggle("Auto-sell junk (12 per visit)", "autoSell")
cfg:Toggle("Item counts in tooltips", "tooltipCounts")

local page = cfg:Page("Characters")
local list = Bags.NewCharList(page, 420, 9)
list:SetPoint("TOPLEFT", 10, 0)
cfg:OnRefresh(function() list:Update() end)

cfg:FooterButton("Theme colors", 10, function() SlashCmdList.SKLIB() end)
cfg:FooterButton("Reset position", 155, Bags.ResetPosition)
cfg:FooterButton("Defaults", 300, function()
    for k, v in pairs(ns.BAG_DEFAULTS) do ns.bagsDB[k] = v end
    Bags.Render()
    cfg:Open(1)
end)

function Bags.ToggleSettings() cfg:Open() end
function Bags.HideSettings() cfg:Hide() end

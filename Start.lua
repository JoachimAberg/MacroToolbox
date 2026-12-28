-- MacroToolbox: uppstart, kommandon och knapp i spelets makrofönster

local ADDON, ns = ...

EventUtil.ContinueOnAddOnLoaded(ADDON, function()
    MacroToolboxDB = MacroToolboxDB or {}
    MacroToolboxDB.drafts = MacroToolboxDB.drafts or {}
    MacroToolboxCharDB = MacroToolboxCharDB or {}
    MacroToolboxCharDB.drafts = MacroToolboxCharDB.drafts or {}
end)

SLASH_MACROTOOLBOX1 = "/mtb"
SLASH_MACROTOOLBOX2 = "/macrotoolbox"
SLASH_MACROTOOLBOX3 = "/makro"
SlashCmdList.MACROTOOLBOX = function() ns.UI.Toggle() end

function MacroToolbox_OnAddonCompartmentClick() ns.UI.Toggle() end

EventUtil.ContinueOnAddOnLoaded("Blizzard_MacroUI", function()
    local b = CreateFrame("Button", nil, MacroFrame, "UIPanelButtonTemplate")
    b:SetSize(82, 22)
    b:SetPoint("BOTTOMLEFT", 87, 4) -- mellan Ta bort och Nytt
    b:SetText("Toolbox")
    b:SetScript("OnClick", function() ns.UI.Open() end)
end)

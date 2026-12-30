-- MacroToolbox: uppstart, kommandon och knapp i spelets makrofönster

local ADDON, ns = ...

local function LoadDB(name)
    local db = _G[name] or {}
    db.drafts = db.drafts or {}
    _G[name] = db
    return db
end

EventUtil.ContinueOnAddOnLoaded(ADDON, function()
    ns.db, ns.charDb = LoadDB(ns.SV_DB), LoadDB(ns.SV_CHAR)
    ns.Minimap.Create()
end)

-- UPDATE_MACROS: makrona kan läsas in efter formerna när man loggar in
local events = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_ENTERING_WORLD", "UPDATE_SHAPESHIFT_FORMS", "UPDATE_MACROS", "PLAYER_REGEN_ENABLED" }) do
    events:RegisterEvent(e)
end
events:SetScript("OnEvent", function() if ns.db then ns.Makron.SyncForms() end end)

for i, cmd in ipairs(ns.SLASH_COMMANDS) do _G["SLASH_" .. ns.KEY .. i] = cmd end
SlashCmdList[ns.KEY] = function(msg)
    if (msg or ""):lower():find("^%s*minimap%s*$") then return ns.Minimap.Toggle() end
    ns.UI.Toggle()
end

_G[ns.NAME .. "_OnAddonCompartmentClick"] = function() ns.UI.Toggle() end

EventUtil.ContinueOnAddOnLoaded("Blizzard_MacroUI", function()
    local b = CreateFrame("Button", nil, MacroFrame, "UIPanelButtonTemplate")
    if ns.IS_DEV then
        -- Under fönstret, så att den inte hamnar ovanpå den riktiga versionens knapp
        b:SetSize(110, 22)
        b:SetPoint("TOPLEFT", MacroFrame, "BOTTOMLEFT", 87, -2)
        b:SetText("Toolbox DEV")
    else
        b:SetSize(82, 22)
        b:SetPoint("BOTTOMLEFT", 87, 4) -- mellan Ta bort och Nytt
        b:SetText("Toolbox")
    end
    b:SetScript("OnClick", function() ns.UI.Open() end)
end)

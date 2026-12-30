-- MacroToolbox: knappen vid minimappen
--
-- Klick öppnar fönstret, dra flyttar knappen runt kanten. Läget och om den är
-- dold sparas per konto i ns.db.minimap.

local ADDON, ns = ...
local K = {}
ns.Minimap = K

local button

local function Place()
    local angle = math.rad(ns.db.minimap.angle)
    local radius = Minimap:GetWidth() / 2 + 10
    button:ClearAllPoints()
    button:SetPoint("CENTER", Minimap, "CENTER", math.cos(angle) * radius, math.sin(angle) * radius)
end

local function FollowCursor()
    local mx, my = Minimap:GetCenter()
    local cx, cy = GetCursorPosition()
    local scale = Minimap:GetEffectiveScale()
    ns.db.minimap.angle = math.deg(math.atan2(cy / scale - my, cx / scale - mx))
    Place()
end

function K.Create()
    -- Dev-versionen börjar en bit bort, så att knapparna inte hamnar på varandra
    ns.db.minimap = ns.db.minimap or { angle = ns.IS_DEV and 250 or 225, hide = false }

    button = CreateFrame("Button", ns.NAME .. "MinimapButton", Minimap)
    button:SetSize(31, 31)
    button:SetFrameStrata("MEDIUM")
    button:SetFrameLevel(8)
    button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    button:RegisterForDrag("LeftButton")
    button:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

    local border = button:CreateTexture(nil, "OVERLAY")
    border:SetSize(53, 53)
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    border:SetPoint("TOPLEFT")
    local bg = button:CreateTexture(nil, "BACKGROUND")
    bg:SetSize(20, 20)
    bg:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
    bg:SetPoint("TOPLEFT", 7, -5)
    local icon = button:CreateTexture(nil, "ARTWORK")
    icon:SetSize(17, 17)
    icon:SetTexture("Interface\\Icons\\INV_Misc_Wrench_01")
    icon:SetTexCoord(0.05, 0.95, 0.05, 0.95)
    icon:SetPoint("TOPLEFT", 7, -6)
    if ns.IS_DEV then icon:SetVertexColor(1, 0.55, 0.2) end -- orange som [DEV]

    button:SetScript("OnClick", function() ns.UI.Toggle() end)
    button:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetText(ns.TITLE)
        GameTooltip:AddLine("|cffffff00Click:|r open or close", 1, 1, 1)
        GameTooltip:AddLine("|cffffff00Drag:|r move this button", 1, 1, 1)
        GameTooltip:AddLine("|cffffff00" .. ns.SLASH_COMMANDS[1] .. " minimap:|r hide or show it", 1, 1, 1)
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", GameTooltip_Hide)
    button:SetScript("OnDragStart", function(self)
        GameTooltip:Hide()
        self:SetScript("OnUpdate", FollowCursor)
    end)
    button:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)

    Place()
    button:SetShown(not ns.db.minimap.hide)
end

function K.Toggle()
    local m = ns.db.minimap
    m.hide = not m.hide
    button:SetShown(not m.hide)
    print(ns.TITLE .. ": " .. (m.hide and "minimap button hidden. Type " .. ns.SLASH_COMMANDS[1] .. " minimap to show it again."
        or "minimap button shown."))
end

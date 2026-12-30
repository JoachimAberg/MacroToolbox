-- MacroToolbox: fönstret
--
-- Vänster: källor (förmågor, föremål, platser, sparade makron).
-- Höger: utkastet, med flikarna Keybind (en rad per modifier),
-- Sequence (flera steg på samma modifier) och Gear.

local ADDON, ns = ...
local L, D, M, T = ns.Logik, ns.Data, ns.Makron, ns.Tangent
local U = {}
ns.UI = U

local W, H, LIST_W = 800, 640, 262
local f                              -- fönstret
local draft = L.NewDraft()
local page = "rows"                  -- "rows", "seq" eller "gear"
local source = "spells"              -- "spells", "items", "slots", "macros"
local selRow, selMod, selSlot = "none", "none", nil
local selStance                      -- form-ID, nil = alla former
local allRanks = false
local showChar, showAcc = true, true -- vilka makron listan visar
local rows, cells, steps, srcTabs = {}, {}, {}, {}

local ROW_DEFS = {
    { "none", "No modifier" }, { "shift", "Shift" }, { "ctrl", "Ctrl" }, { "alt", "Alt" },
    { "shiftctrl", "Shift + Ctrl" }, { "shiftalt", "Shift + Alt" }, { "ctrlalt", "Ctrl + Alt" },
    { "always", "Always first" },
}
local MOD_DEFS = { { "none", "None" }, { "shift", "Shift" }, { "ctrl", "Ctrl" }, { "alt", "Alt" } }
local MOD_NAME = { none = "No modifier", shift = "Shift", ctrl = "Ctrl", alt = "Alt" }

local SLOT_BG = "Interface\\PaperDoll\\UI-Backpack-EmptySlot"

-- ---------------------------------------------------------------- Småsaker

local function Say(text, good)
    if not f then return end
    f.status:SetText((good and "|cff66ff66" or "|cffff8866") .. (text or "") .. "|r")
end

-- Menyer ritas om först när klicket är klart, annars byts menyn ut medan den är öppen
local function Later() C_Timer.After(0, function() U.Refresh() end) end

local function Text(parent, font, justify)
    local t = parent:CreateFontString(nil, "ARTWORK", font or "GameFontHighlightSmall")
    t:SetJustifyH(justify or "LEFT")
    t:SetWordWrap(false)
    return t
end

local function Button(parent, text, w, onClick, tip)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(w, 22)
    b:SetText(text)
    b:SetScript("OnClick", onClick)
    if tip then
        b:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText(tip, 1, 1, 1, 1, true)
            GameTooltip:Show()
        end)
        b:SetScript("OnLeave", GameTooltip_Hide)
    end
    return b
end

local function Check(parent, text, tip, get, set)
    local c = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    c:SetSize(24, 24)
    c.label = Text(c)
    c.label:SetPoint("LEFT", c, "RIGHT", 1, 0)
    c.label:SetText(text)
    c:SetHitRectInsets(0, -c.label:GetStringWidth(), 0, 0)
    c:SetScript("OnClick", function(self) set(self:GetChecked() and true or false) U.Refresh() end)
    c:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(tip, 1, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    c:SetScript("OnLeave", GameTooltip_Hide)
    c.Update = function(self) self:SetChecked(get()) end
    return c
end

local function Tooltip(owner, a)
    if not a then return end
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    if a.kind == "seq" then
        GameTooltip:SetText("Cast sequence")
        for i, st in ipairs(a.steps) do GameTooltip:AddLine(i .. ". " .. (st.text or st.name), 1, 1, 1) end
        GameTooltip:AddLine("Click the icon to edit.", 0.5, 0.8, 1)
    elseif not a.id and a.kind ~= "macro" then
        GameTooltip:SetText(a.text or a.name)
        GameTooltip:AddLine("This character doesn't have it.", 1, 0.5, 0.4)
    elseif a.kind == "spell" then GameTooltip:SetSpellByID(a.id)
    elseif a.kind == "slot" then
        if not GameTooltip:SetInventoryItem("player", a.id) then GameTooltip:SetText(a.name) end
    elseif a.kind == "macro" then
        GameTooltip:SetText(a.name)
        GameTooltip:AddLine(a.body, 1, 1, 1)
        GameTooltip:AddLine((a.draft and "Click to edit." or "Click to import.") .. " Drag to an action bar.", 0.5, 0.8, 1)
    elseif a.link then GameTooltip:SetHyperlink(a.link)
    elseif a.id then GameTooltip:SetHyperlink("item:" .. a.id) end
    GameTooltip:Show()
end

-- En fyrkantig ruta med ikon som går att välja och släppa saker på
local function Slot(parent, size)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(size, size)
    b.bg = b:CreateTexture(nil, "BACKGROUND")
    b.bg:SetAllPoints()
    b.bg:SetTexture(SLOT_BG)
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetPoint("TOPLEFT", 1, -1)
    b.icon:SetPoint("BOTTOMRIGHT", -1, 1)
    b.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    b.sel = b:CreateTexture(nil, "OVERLAY")
    b.sel:SetTexture("Interface\\Buttons\\CheckButtonHilight")
    b.sel:SetBlendMode("ADD")
    b.sel:SetAllPoints()
    b.sel:Hide()
    b.drop = b:CreateTexture(nil, "OVERLAY")
    b.drop:SetColorTexture(0.2, 1, 0.3, 0.3)
    b.drop:SetAllPoints()
    b.drop:Hide()
    b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:SetScript("OnLeave", GameTooltip_Hide)
    return b
end

local function CanEdit()
    if InCombatLockdown() then Say("Wait until combat is over.") return false end
    return true
end

-- ---------------------------------------------------------------- Ändra utkastet

-- Raderna för vald form
local function Rows()
    if not selStance then return draft.rows end
    local st = draft.stances[selStance]
    return st and st.rows or {}
end

local function PutRow(key, a)
    if not selStance then draft.rows[key] = a return end
    local st = draft.stances[selStance]
    if not st then
        if not a then return end
        st = { rows = {} }
        for _, x in ipairs(D.Stances()) do
            if x.id == selStance then st.name, st.icon = x.name, x.icon end
        end
        draft.stances[selStance] = st
    end
    st.rows[key] = a
    if not next(st.rows) then draft.stances[selStance] = nil end
end

local function SetRow(key, a)
    if not a then return end
    if a.kind == "item" and not (a.usable or a.equip) then
        return Say(a.name .. " can't be used or equipped.")
    end
    local old = Rows()[key]
    if L.IsSeq(old) then
        return Say("That row is a sequence. Edit it under Sequence, or clear it first.")
    end
    local new = L.Copy(a)
    -- Målet följer med när man byter förmåga. Platser har inget eget mål.
    new.target = a.kind ~= "slot" and old and old.target or "std"
    PutRow(key, new)
    Say()
    U.Refresh()
end

-- Lägger ett steg i sekvensen för vald modifier. pos = byt ut det steget.
local function SetStep(pos, a)
    if not a then return end
    if a.kind == "item" and not a.usable then
        return Say(a.name .. " has no use effect, so the sequence would get stuck on it.")
    end
    local old = Rows()[selRow]
    local list = L.Copy(L.Steps(old))
    if not (pos and list[pos]) then pos = #list + 1 end
    if pos > L.MAX_STEPS then return Say("A sequence can have at most " .. L.MAX_STEPS .. " steps.") end
    list[pos] = a
    PutRow(selRow, L.FromSteps(list, old))
    Say()
    U.Refresh()
end

local function MoveStep(from, to)
    local old = Rows()[selRow]
    local list = L.Copy(L.Steps(old))
    if not list[from] then return end
    local st = table.remove(list, from)
    if to then table.insert(list, math.min(to, #list + 1), st) end -- utan to: ta bort steget
    PutRow(selRow, L.FromSteps(list, old))
    U.Refresh()
end

local function Gear(mod)
    local g = draft.gear[mod]
    if not g then g = { slots = {} } draft.gear[mod] = g end
    return g
end

local function SetGear(slot, a)
    if not a then return end
    if a.kind ~= "item" or not a.equip then return Say("Only equipment fits here.") end
    if not slot then
        local fits = L.SlotsFor(a.loc)
        slot = fits[1]
        if fits[2] and Gear(selMod).slots[slot] then slot = fits[2] end
    elseif not L.Fits(a.loc, slot) then
        return Say(a.name .. " doesn't fit in the " .. (D.SLOT_NAME[slot] or "selected"):lower() .. " slot.")
    end
    if not slot then return end
    Gear(selMod).slots[slot] = { name = a.name, id = a.id, icon = a.icon, loc = a.loc, link = a.link }
    Say()
    U.Refresh()
end

-- Tar emot det som hålls med muspekaren. Returnerar true om något togs emot.
local function TakeCursor(fn)
    if not D.CursorUsable() then return false end
    local a = D.FromCursor()
    ClearCursor()
    if a then fn(a) else Say("That can't be used here.") end
    return true
end

local function LoadDraft(d)
    draft = L.Copy(d)
    draft.rows, draft.gear = draft.rows or {}, draft.gear or {}
    draft.stances = draft.stances or {}
    selRow, selMod, selSlot, selStance = "none", "none", nil, nil
    if not next(draft.rows) then selStance = next(draft.stances) end
    page = not next(draft.rows) and not selStance and next(draft.gear) and "gear" or "rows"
    if f then
        f.name:SetText(draft.name or "")
        Say()
        U.Refresh()
    end
end

-- ---------------------------------------------------------------- Listan till vänster

local function SourceList()
    local all
    if source == "spells" then all = D.Spells()
    elseif source == "items" then all = D.Items()
    elseif source == "slots" then all = D.SlotActions()
    else all = M.All() end

    local q = (f.search:GetText() or ""):lower()
    local out = {}
    for _, a in ipairs(all) do
        local ok = q == "" or a.name:lower():find(q, 1, true) or (a.sub or ""):lower():find(q, 1, true)
        if source == "spells" and a.low and not allRanks then ok = false end
        if source == "items" and page == "gear" then
            ok = ok and a.equip and (not selSlot or L.Fits(a.loc, selSlot))
        end
        if source == "macros" then ok = ok and ((a.perChar and showChar) or (not a.perChar and showAcc)) end
        if source == "items" and page == "seq" then ok = ok and a.usable end
        if ok then out[#out + 1] = a end
    end
    return out
end

local EMPTY = {
    spells = "No spells found.", items = "No items found.",
    slots = "No slots found.", macros = "No macros found.",
}

local function RefreshList()
    if not f:IsShown() then return end
    local list = SourceList()
    if source == "macros" then
        local nChar, maxChar, nAcc, maxAcc = M.Counts()
        f.onlyChar.label:SetText(("Character (%d/%d)"):format(nChar, maxChar))
        f.onlyAcc.label:SetText(("Account (%d/%d)"):format(nAcc, maxAcc))
    end
    f.listData:Flush()
    f.listData:InsertTable(list)
    f.empty:SetText(#list == 0 and EMPTY[source] or "")
end

local function PickSource(a)
    if a.kind == "macro" then
        if a.draft then return LoadDraft(a.draft) end
        local d, note = M.Import(a)
        LoadDraft(d)
        return Say(note, true)
    end
    if draft.raw then
        -- Skriv in namnet där markören står i texten
        f.preview:Insert(a.kind == "slot" and tostring(a.id) or a.text or a.name)
        draft.raw = f.preview:GetText()
        return U.Refresh()
    end
    if page == "gear" then
        if a.kind == "item" then return SetGear(selSlot, a) end
        return Say("Pick an item for the gear swap, or switch to the Keybind tab.")
    end
    if page == "seq" then return SetStep(nil, a) end
    SetRow(selRow, a)
end

local function DragSource(a)
    if not CanEdit() then return end
    if a.kind == "spell" then
        if a.book then C_SpellBook.PickupSpellBookItem(a.book, a.bank) else C_Spell.PickupSpell(a.id) end
    elseif a.kind == "item" then C_Item.PickupItem(a.link)
    elseif a.kind == "macro" then
        if a.index then PickupMacro(a.index) else Say("The macro doesn't exist in the game. Open it and save it again.") end
    end
end

local function InitEntry(b, a)
    if not b.icon then
        b:SetHeight(30)
        b.icon = b:CreateTexture(nil, "ARTWORK")
        b.icon:SetSize(26, 26)
        b.icon:SetPoint("LEFT", 2, 0)
        b.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
        b.name = Text(b, "GameFontHighlight")
        b.sub = Text(b, "GameFontDisableSmall")
        b.del = CreateFrame("Button", nil, b, "UIPanelCloseButtonNoScripts")
        b.del:SetSize(20, 20)
        b.del:SetFrameLevel(b:GetFrameLevel() + 2)
        b.del:SetPoint("RIGHT", -2, 0)
        b.del:SetScript("OnClick", function()
            StaticPopup_Show(ns.KEY .. "_DELETE", b.a.name, nil, b.a)
        end)
        b:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
        b:RegisterForDrag("LeftButton")
        b:SetScript("OnClick", function(self)
            -- Klickar man här med något på muspekaren vill man lägga tillbaka det
            if D.CursorUsable() then return ClearCursor() end
            PickSource(self.a)
        end)
        b:SetScript("OnDragStart", function(self) DragSource(self.a) end)
        b:SetScript("OnEnter", function(self) Tooltip(self, self.a) end)
        b:SetScript("OnLeave", GameTooltip_Hide)
    end
    b.a = a
    b.icon:SetTexture(a.icon or L.AUTO_ICON)
    b.name:SetText(a.name)
    local sub = a.sub
    if a.kind == "item" then
        sub = a.worn and "equipped" or (a.equip and "equipment" or "")
        local r, g, bl = C_Item.GetItemQualityColor(a.quality)
        b.name:SetTextColor(r or 1, g or 1, bl or 1)
    else
        b.name:SetTextColor(1, 1, 1)
    end
    local hasSub = sub and sub ~= ""
    b.sub:SetText(sub or "")
    b.del:SetShown(a.kind == "macro")
    local right = a.kind == "macro" and -24 or -4
    b.name:ClearAllPoints()
    b.name:SetPoint("LEFT", b.icon, "RIGHT", 6, hasSub and 6 or 0)
    b.name:SetPoint("RIGHT", right, hasSub and 6 or 0)
    b.sub:ClearAllPoints()
    b.sub:SetPoint("LEFT", b.icon, "RIGHT", 6, -7)
    b.sub:SetPoint("RIGHT", right, -7)
end

local function SetSource(id)
    source = id
    for key, b in pairs(srcTabs) do b:SetEnabled(key ~= id) end
    f.ranks:SetShown(id == "spells")
    f.onlyChar:SetShown(id == "macros")
    f.onlyAcc:SetShown(id == "macros")
    if id == "macros" then f.onlyChar:Update() f.onlyAcc:Update() end
    RefreshList()
end

local function CreateList()
    local box = CreateFrame("Frame", nil, f, "InsetFrameTemplate")
    box:SetPoint("TOPLEFT", 10, -64)
    box:SetPoint("BOTTOMLEFT", 10, 12)
    box:SetWidth(LIST_W)

    local x = 6
    for _, d in ipairs({ { "spells", "Spells", 60 }, { "items", "Items", 60 }, { "slots", "Slots", 60 }, { "macros", "Macros", 68 } }) do
        local id = d[1]
        local b = Button(box, d[2], d[3], function() SetSource(id) end)
        b:SetNormalFontObject("GameFontNormalSmall")
        b:SetHighlightFontObject("GameFontHighlightSmall")
        b:SetDisabledFontObject("GameFontHighlightSmall")
        b:SetPoint("TOPLEFT", x, -7)
        x = x + d[3] + 1
        srcTabs[id] = b
    end

    f.search = CreateFrame("EditBox", nil, box, "SearchBoxTemplate")
    f.search:SetSize(LIST_W - 26, 20)
    f.search:SetPoint("TOPLEFT", 14, -34)
    f.search:HookScript("OnTextChanged", RefreshList)

    f.ranks = Check(box, "Show lower ranks", "Lower ranks are written with their rank in the macro. The highest is written without it, so the macro keeps up when you learn a new rank.",
        function() return allRanks end, function(v) allRanks = v RefreshList() end)
    f.ranks:SetPoint("BOTTOMLEFT", 6, 4)
    f.onlyChar = Check(box, "Character", "Show macros that belong to this character.",
        function() return showChar end, function(v) showChar = v RefreshList() end)
    f.onlyChar:SetPoint("BOTTOMLEFT", 6, 4)
    f.onlyAcc = Check(box, "Account", "Show macros shared by all your characters.",
        function() return showAcc end, function(v) showAcc = v RefreshList() end)
    f.onlyAcc:SetPoint("BOTTOMLEFT", 132, 4)

    local scroll = CreateFrame("Frame", nil, box, "WowScrollBoxList")
    scroll:SetPoint("TOPLEFT", 6, -60)
    scroll:SetPoint("BOTTOMRIGHT", -22, 30)
    local bar = CreateFrame("EventFrame", nil, box, "MinimalScrollBar")
    bar:SetPoint("TOPLEFT", scroll, "TOPRIGHT", 6, -2)
    bar:SetPoint("BOTTOMLEFT", scroll, "BOTTOMRIGHT", 6, 2)
    local view = CreateScrollBoxListLinearView()
    view:SetElementExtent(31)
    view:SetElementInitializer("Button", InitEntry)
    ScrollUtil.InitScrollBoxListWithScrollBar(scroll, bar, view)
    f.listData = CreateDataProvider()
    scroll:SetDataProvider(f.listData)

    f.empty = Text(box, "GameFontDisable", "CENTER")
    f.empty:SetWordWrap(true)
    f.empty:SetPoint("TOPLEFT", 20, -110)
    f.empty:SetPoint("TOPRIGHT", -30, -110)
    f.list = box
end

-- ---------------------------------------------------------------- Val av form

local function FormWord() return L.formWord == "form" and "form" or "stance" end

local function StanceDropdown(parent, x, y, w)
    local dd = CreateFrame("DropdownButton", nil, parent, "WowStyle1DropdownTemplate")
    dd:SetPoint("TOPLEFT", x, y)
    dd:SetWidth(w)
    dd:SetupMenu(function(_, root)
        local function Is(id) return (selStance or "any") == id end
        local function Set(id)
            selStance = id ~= "any" and id or nil
            if selRow == "always" then selRow = "none" end
            Later()
        end
        local function Add(id, name, set)
            local n = 0
            for _ in pairs(set or {}) do n = n + 1 end
            root:CreateRadio(name .. (n > 0 and " |cff66ff66(" .. n .. ")|r" or ""), Is, Set, id)
        end
        Add("any", "Any " .. FormWord(), draft.rows)
        local known = {}
        for _, st in ipairs(D.Stances()) do
            known[st.id] = true
            Add(st.id, st.name, draft.stances[st.id] and draft.stances[st.id].rows)
        end
        -- Former från en annan karaktär ska gå att se och tömma
        for id, st in pairs(draft.stances) do
            if not known[id] then Add(id, st.name .. " |cffff8866(missing)|r", st.rows) end
        end
    end)
    return dd
end

local function HasStances() return #D.Stances() > 0 or next(draft.stances) ~= nil end

-- ---------------------------------------------------------------- Fliken Tangent

local function CreateRows(parent)
    local p = CreateFrame("Frame", nil, parent)
    p:SetAllPoints()
    p.stanceLabel = Text(p, "GameFontNormal")
    p.stanceLabel:SetPoint("TOPLEFT", 14, -14)
    p.stanceLabel:SetText("In " .. FormWord() .. ":")
    p.stance = StanceDropdown(p, 112, -7, 150)
    p.hint = Text(p, "GameFontDisableSmall")

    for i, def in ipairs(ROW_DEFS) do
        local key = def[1]
        local r = CreateFrame("Button", nil, p)
        r:SetHeight(33)
        r:SetPoint("TOPLEFT", 6, -38 - (i - 1) * 35 - (key == "always" and 5 or 0))
        r:SetPoint("RIGHT", -6, 0)
        r.bg = r:CreateTexture(nil, "BACKGROUND")
        r.bg:SetAllPoints()

        r.label = Text(r, "GameFontNormal")
        r.label:SetPoint("LEFT", 8, 0)
        r.label:SetWidth(100)
        r.label:SetText(def[2])

        r.slot = Slot(r, 30)
        r.slot:SetPoint("LEFT", 110, 0)
        r.name = Text(r, "GameFontHighlight")
        r.name:SetPoint("LEFT", r.slot, "RIGHT", 8, 0)
        r.name:SetWidth(130)

        local dd = CreateFrame("DropdownButton", nil, r, "WowStyle1DropdownTemplate")
        dd:SetPoint("RIGHT", -28, 0)
        dd:SetWidth(172)
        dd:SetupMenu(function(_, root)
            for _, t in ipairs(L.TARGETS) do
                root:CreateRadio(t.text,
                    function(id) local a = Rows()[key] return ((a and a.target) or "std") == id end,
                    function(id) if Rows()[key] then Rows()[key].target = id Later() end end,
                    t.id)
            end
        end)
        r.target = dd

        r.clear = CreateFrame("Button", nil, r, "UIPanelCloseButtonNoScripts")
        r.clear:SetSize(20, 20)
        r.clear:SetFrameLevel(r:GetFrameLevel() + 2)
        r.clear:SetPoint("RIGHT", -4, 0)
        r.clear:SetScript("OnClick", function() PutRow(key, nil) U.Refresh() end)

        local function Click(self, button)
            if TakeCursor(function(a) SetRow(key, a) end) then return end
            if button == "RightButton" then PutRow(key, nil) end
            selRow = key
            if self == r.slot and L.IsSeq(Rows()[key]) then return U.SetPage("seq") end
            U.Refresh()
        end
        local function Drop() TakeCursor(function(a) SetRow(key, a) end) end
        r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        r:SetScript("OnClick", Click)
        r:SetScript("OnReceiveDrag", Drop)
        r.slot:SetScript("OnClick", Click)
        r.slot:SetScript("OnReceiveDrag", Drop)
        r.slot:SetScript("OnEnter", function(self)
            if Rows()[key] then return Tooltip(self, Rows()[key]) end
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText(def[2])
            if key == "always" then
                GameTooltip:AddLine("Used before the rows above, whatever the modifier. Good for trinkets and spells off the global cooldown.", 1, 1, 1, true)
            else
                GameTooltip:AddLine("Drag a spell or item here, or click here and pick from the list on the left.", 1, 1, 1, true)
            end
            GameTooltip:Show()
        end)
        rows[key] = r
    end
    f.rowsPage = p
end

local function RefreshRows()
    local form = GetShapeshiftForm() or 0
    local active, layer = L.ActiveRow(draft, IsShiftKeyDown(), IsControlKeyDown(), IsAltKeyDown(), form)
    -- En tom rad för formen man står i använder raden för alla former
    local here = layer == selStance or (not layer and selStance and L.FormIndex(selStance) == form)

    local p, has = f.rowsPage, HasStances()
    p.stanceLabel:SetShown(has)
    p.stance:SetShown(has)
    if has then p.stance:GenerateMenu() end
    p.hint:ClearAllPoints()
    p.hint:SetPoint("TOPLEFT", has and 272 or 14, -15)
    p.hint:SetPoint("RIGHT", p, "RIGHT", -8, 0)
    p.hint:SetText(not has and "Drag spells or items here, or click a row and pick from the list."
        or selStance and "Empty rows use Any " .. FormWord() .. "."
        or "Used unless a " .. FormWord() .. " has its own row.")
    for key, r in pairs(rows) do
        local a = Rows()[key]
        r.slot.icon:SetTexture(a and (a.icon or L.AUTO_ICON) or nil)
        r.slot.sel:SetShown(key == selRow)
        r:SetShown(key ~= "always" or not selStance)
        local text = a and (a.text or a.name) or "|cff808080empty|r"
        if not a and selStance and draft.rows[key] then
            text = "|cff808080" .. draft.rows[key].name .. " (any)|r"
        end
        if L.IsSeq(a) then
            local names = {}
            for i, st in ipairs(a.steps) do names[i] = st.name end
            text = table.concat(names, " > ")
        end
        r.name:SetText(text)
        r.target:SetShown(a ~= nil and a.kind ~= "slot")
        r.clear:SetShown(a ~= nil)
        if a then r.target:GenerateMenu() end
        if key == active and here then r.bg:SetColorTexture(0.2, 0.8, 0.3, 0.18)
        elseif key == selRow then r.bg:SetColorTexture(1, 0.82, 0, 0.12)
        else r.bg:SetColorTexture(1, 1, 1, 0.04) end
    end
end

-- ---------------------------------------------------------------- Fliken Sequence

local function Reset()
    local a = Rows()[selRow]
    if not a then return {} end
    a.reset = a.reset or { target = true }
    return a.reset
end

local function CreateSeq(parent)
    local p = CreateFrame("Frame", nil, parent)
    p:SetAllPoints()

    local label = Text(p, "GameFontNormal")
    label:SetPoint("TOPLEFT", 10, -16)
    label:SetText("Sequence for:")
    p.mod = CreateFrame("DropdownButton", nil, p, "WowStyle1DropdownTemplate")
    p.mod:SetPoint("TOPLEFT", 112, -10)
    p.mod:SetWidth(150)
    p.mod:SetupMenu(function(_, root)
        for _, def in ipairs(ROW_DEFS) do
            if def[1] ~= "always" then
                root:CreateRadio(def[2], function(id) return selRow == id end, function(id) selRow = id Later() end, def[1])
            end
        end
    end)
    p.stance = StanceDropdown(p, 268, -10, 146)
    local clear = Button(p, "Clear", 60, function() PutRow(selRow, nil) U.Refresh() end)
    clear:SetPoint("TOPRIGHT", -10, -11)

    for i = 1, L.MAX_STEPS do
        local col, line = (i - 1) % 4, math.floor((i - 1) / 4)
        local c = Slot(p, 38)
        c:SetPoint("TOPLEFT", 10 + col * 121, -58 - line * 56)
        c.num = Text(c, "GameFontNormalSmall")
        c.num:SetPoint("TOPLEFT", c, "TOPRIGHT", 5, -2)
        c.num:SetText("Step " .. i)
        c.name = Text(c)
        c.name:SetPoint("TOPLEFT", c.num, "BOTTOMLEFT", 0, -3)
        c.name:SetSize(74, 24)
        c.name:SetWordWrap(true)
        c.name:SetJustifyV("TOP")
        c:RegisterForDrag("LeftButton")
        c:SetScript("OnClick", function(_, button)
            if TakeCursor(function(a) SetStep(i, a) end) then return end
            if button == "RightButton" then MoveStep(i) end
        end)
        c:SetScript("OnReceiveDrag", function() TakeCursor(function(a) SetStep(i, a) end) end)
        c:SetScript("OnDragStart", function(self) if self.step then self:SetAlpha(0.4) end end)
        c:SetScript("OnDragStop", function(self)
            self:SetAlpha(1)
            for to, other in ipairs(steps) do
                if other ~= self and other:IsMouseOver() then return MoveStep(i, to) end
            end
        end)
        c:SetScript("OnEnter", function(self)
            Tooltip(self, self.step)
            if self.step then
                GameTooltip:AddLine("Drag to another step to reorder. Right-click to remove.", 0.5, 0.8, 1)
            else
                GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                GameTooltip:SetText("Step " .. i)
                GameTooltip:AddLine("Drag a spell or usable item here, or pick one from the list on the left.", 1, 1, 1, true)
            end
            GameTooltip:Show()
        end)
        steps[i] = c
    end

    local again = Text(p, "GameFontNormal")
    again:SetPoint("TOPLEFT", 10, -184)
    again:SetText("Start over when:")
    p.byTarget = Check(p, "I change target", "Adds reset=target.",
        function() return Reset().target end, function(v) Reset().target = v or nil end)
    p.byTarget:SetPoint("TOPLEFT", 8, -204)
    p.byCombat = Check(p, "Combat ends", "Adds reset=combat.",
        function() return Reset().combat end, function(v) Reset().combat = v or nil end)
    p.byCombat:SetPoint("TOPLEFT", 134, -204)
    p.byTime = CreateFrame("DropdownButton", nil, p, "WowStyle1DropdownTemplate")
    p.byTime:SetPoint("TOPLEFT", 252, -203)
    p.byTime:SetWidth(200)
    p.byTime:SetupMenu(function(_, root)
        local function Is(n) return (Reset().seconds or 0) == n end
        local function Set(n) Reset().seconds = n > 0 and n or nil Later() end
        root:CreateRadio("No time limit", Is, Set, 0)
        for _, n in ipairs({ 3, 5, 8, 10, 15, 20, 30, 60 }) do
            root:CreateRadio(n .. " sec without a press", Is, Set, n)
        end
    end)

    p.help = Text(p, "GameFontDisableSmall")
    p.help:SetWordWrap(true)
    p.help:SetPoint("TOPLEFT", 10, -244)
    p.help:SetPoint("TOPRIGHT", -10, -244)
    f.seqPage = p
end

local function RefreshSeq()
    if selRow == "always" then selRow = "none" end
    local p, a = f.seqPage, Rows()[selRow]
    local list = L.Steps(a)
    local isSeq = L.IsSeq(a)
    p.mod:GenerateMenu()
    p.stance:SetShown(HasStances())
    p.stance:GenerateMenu()
    for i, c in ipairs(steps) do
        local st = list[i]
        c.step = st
        c.icon:SetTexture(st and (st.icon or L.AUTO_ICON) or nil)
        c.name:SetText(st and (st.text or st.name) or "|cff808080empty|r")
        c.sel:SetShown(i == #list + 1)
        c:SetShown(i <= #list + 1)
    end
    for _, x in ipairs({ p.byTarget, p.byCombat }) do x:Update() x:SetEnabled(isSeq) end
    p.byTime:GenerateMenu()
    p.byTime:SetEnabled(isSeq)
    p.help:SetText(isSeq
        and "Each press uses the next step, and it starts over after the last one. A step has to succeed before the sequence moves on, so a spell on cooldown makes it wait. Choose the target under Keybind."
        or "Add at least two steps to make a sequence. With a single step it is a normal spell.")
end

-- ---------------------------------------------------------------- Textmakron

-- Visas i stället för flikarna när makrot inte går att visa som rader
local function CreateRaw(parent)
    local p = CreateFrame("Frame", nil, parent)
    p:SetAllPoints()
    local title = Text(p, "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", 16, -20)
    title:SetText("Text macro")
    p.why = Text(p, "GameFontHighlight")
    p.why:SetWordWrap(true)
    p.why:SetPoint("TOPLEFT", 16, -50)
    p.why:SetPoint("TOPRIGHT", -16, -50)
    local help = Text(p, "GameFontHighlight")
    help:SetWordWrap(true)
    help:SetPoint("TOPLEFT", p.why, "BOTTOMLEFT", 0, -14)
    help:SetPoint("TOPRIGHT", p.why, "BOTTOMRIGHT", 0, -14)
    help:SetText("You can edit it as text in the box below. Click a spell or item in the list to insert its name at the cursor.")
    local again = Button(p, "Try as rows", 120, function()
        local d, text = L.Parse(draft.raw, D.Lookup())
        if not d then
            draft.why = text
            U.Refresh()
            return Say("Still can't be shown as rows.")
        end
        d.name, d.perChar, d.saved = draft.name, draft.perChar, draft.saved
        d.icon, d.keepIcon = draft.icon, draft.keepIcon
        LoadDraft(d)
        Say("Converted. Nothing changes until you save.", true)
    end, "Reads the text again and turns it into rows, if you have changed the part that couldn't be shown.")
    again:SetPoint("TOPLEFT", help, "BOTTOMLEFT", 0, -16)
    f.rawPage = p
end

-- ---------------------------------------------------------------- Fliken Utrustning

local function CreateGear(parent)
    local p = CreateFrame("Frame", nil, parent)
    p:SetAllPoints()

    local label = Text(p, "GameFontNormal")
    label:SetPoint("TOPLEFT", 10, -14)
    label:SetText("Gear for:")
    p.mods = {}
    for i, def in ipairs(MOD_DEFS) do
        local id = def[1]
        local b = Button(p, def[2], 62, function() selMod = id U.Refresh() end)
        b:SetPoint("TOPLEFT", 112 + (i - 1) * 64, -9)
        p.mods[id] = b
    end

    local setLabel = Text(p, "GameFontNormal")
    setLabel:SetPoint("TOPLEFT", 10, -46)
    setLabel:SetText("Saved set:")
    p.set = CreateFrame("DropdownButton", nil, p, "WowStyle1DropdownTemplate")
    p.set:SetPoint("TOPLEFT", 112, -40)
    p.set:SetWidth(170)
    p.set:SetupMenu(function(_, root)
        local function Is(name) local g = draft.gear[selMod] return ((g and g.set) or "") == name end
        root:CreateRadio("None", Is, function() local g = Gear(selMod) g.set, g.setIcon = nil, nil Later() end, "")
        for _, s in ipairs(D.EquipmentSets()) do
            root:CreateRadio(s.name, Is, function(name) local g = Gear(selMod) g.set, g.setIcon = name, s.icon Later() end, s.name)
        end
    end)

    local fill = Button(p, "My equipped weapons", 160, function()
        for _, slot in ipairs({ 16, 17, 18 }) do
            local it = D.Worn(slot)
            Gear(selMod).slots[slot] = it and { name = it.name, id = it.id, icon = it.icon, loc = it.loc, link = it.link } or nil
        end
        Say()
        U.Refresh()
    end, "Fills in the weapons you have equipped right now. A full outfit won't fit in a macro, so use a saved set for that.")
    fill:SetPoint("TOPLEFT", 292, -41)
    local clear = Button(p, "Clear", 50, function() draft.gear[selMod] = nil U.Refresh() end)
    clear:SetPoint("LEFT", fill, "RIGHT", 2, 0)

    for i, s in ipairs(D.SLOTS) do
        local slot, name, col, line = s[1], s[2], (i - 1) % 3, math.floor((i - 1) / 3)
        local c = Slot(p, 34)
        c:SetPoint("TOPLEFT", 10 + col * 168, -76 - line * 40)
        c.empty = D.EmptySlotTexture(slot)
        c.title = Text(c, "GameFontNormalSmall")
        c.title:SetPoint("TOPLEFT", c, "TOPRIGHT", 5, -4)
        c.title:SetText(name)
        c.name = Text(c)
        c.name:SetPoint("TOPLEFT", c.title, "BOTTOMLEFT", 0, -3)
        c.name:SetWidth(122)
        c:SetScript("OnClick", function(_, button)
            if TakeCursor(function(a) SetGear(slot, a) end) then return end
            if button == "RightButton" then
                if draft.gear[selMod] then draft.gear[selMod].slots[slot] = nil end
            else
                selSlot = selSlot ~= slot and slot or nil
                SetSource("items")
            end
            U.Refresh()
        end)
        c:SetScript("OnReceiveDrag", function() TakeCursor(function(a) SetGear(slot, a) end) end)
        c:SetScript("OnEnter", function(self)
            local g = draft.gear[selMod]
            local it = g and g.slots[slot]
            if it then return Tooltip(self, it) end
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText(name)
            GameTooltip:AddLine("Drag an item here from your bags, or click to list only what fits here.", 1, 1, 1, true)
            GameTooltip:Show()
        end)
        cells[slot] = c
    end
    f.gearPage = p
end

local function RefreshGear()
    local g = draft.gear[selMod]
    for id, b in pairs(f.gearPage.mods) do b:SetEnabled(id ~= selMod) end
    f.gearPage.set:GenerateMenu()
    for slot, c in pairs(cells) do
        local it = g and g.slots[slot]
        c.icon:SetTexture(it and (it.icon or L.AUTO_ICON) or c.empty)
        c.icon:SetAlpha(it and 1 or 0.6)
        c.sel:SetShown(slot == selSlot)
        c.name:SetText(it and it.name or "|cff808080no swap|r")
    end
end

-- ---------------------------------------------------------------- Spara

local function AfterSave(index)
    f.name:SetText(draft.name)
    U.Refresh()
    if source == "macros" then RefreshList() end
    Say("Saved as \"" .. draft.name .. "\". Drag the icon to an action bar.", true)
end

local function Save(force)
    draft.name = f.name:GetText()
    local index, why, name = M.Save(draft, force)
    if index then return AfterSave(index) end
    if why == "exists" then return StaticPopup_Show(ns.KEY .. "_REPLACE", name) end
    Say(why)
end

local function PickupSaved()
    if not CanEdit() then return end
    local index = M.IndexOf(draft)
    if not index then return Say("Save the macro first.") end
    PickupMacro(index)
end

StaticPopupDialogs[ns.KEY .. "_REPLACE"] = {
    text = "A macro named \"%s\" already exists. Do you want to overwrite it?",
    button1 = "Overwrite", button2 = CANCEL,
    OnAccept = function() Save(true) end,
    timeout = 0, whileDead = 1, hideOnEscape = 1, showAlert = 1,
}
StaticPopupDialogs[ns.KEY .. "_DELETE"] = {
    text = "Delete the macro \"%s\"? It will also disappear from your action bars.",
    button1 = "Delete", button2 = CANCEL,
    OnAccept = function(_, entry)
        local ok, why = M.Delete(entry)
        Say(ok and "Deleted." or why, ok)
        U.Refresh()
        RefreshList()
    end,
    timeout = 0, whileDead = 1, hideOnEscape = 1, showAlert = 1,
}
StaticPopupDialogs[ns.KEY .. "_FREE"] = {
    text = "These keys are already bound, so they never reach the macro:\n\n%s\n\nDo you want to remove those bindings?",
    button1 = "Unbind", button2 = CANCEL,
    OnAccept = function(_, list)
        if T.Free(list) then Say("The keys are free now.", true) else Say("Keybinds can't be changed in combat.") end
    end,
    timeout = 0, whileDead = 1, hideOnEscape = 1,
}

local function StopCapture()
    local b = f.keyBtn
    b.waiting = false
    b:EnableKeyboard(false)
    b:SetText("Check key")
end

local function CheckKey(key)
    StopCapture()
    draft.name = f.name:GetText()
    local list = T.Conflicts(draft, key)
    local lost = T.ShiftLost(draft, key)
    if lost then Say(key .. ": Windows drops Shift on the numpad. Use Ctrl or another key.") end
    if #list == 0 then
        if lost then return end
        return Say(key .. ": nothing in the way, all modifiers reach the macro.", true)
    end
    local lines, free = {}, 0
    for _, c in ipairs(list) do
        lines[#lines + 1] = c.key .. ": " .. c.label .. (c.locked and " (set by another addon)" or "")
        if not c.locked then free = free + 1 end
    end
    if free == 0 then
        return Say("Already bound: " .. table.concat(lines, ", ") .. ". Change it in that addon.")
    end
    StaticPopup_Show(ns.KEY .. "_FREE", table.concat(lines, "\n"), nil, list)
end

-- ---------------------------------------------------------------- Fönstret

function U.SetPage(id)
    page = id
    if id == "gear" and source ~= "items" then SetSource("items")
    elseif id == "seq" and source == "macros" then SetSource("spells")
    else RefreshList() end
    U.Refresh()
end

local function Warnings(body, fits, short)
    if not fits then
        return "|cffff5555Too long. " .. (draft.raw and "Shorten the text.|r" or "Remove something, or use a saved set for the gear.|r")
    end
    local missing = L.MissingStances(draft)
    if #missing > 0 then
        return "|cffffcc55This character doesn't have " .. table.concat(missing, ", ") .. ", so those rows are left out.|r"
    end
    local clash = T.SelfCastClash(draft)
    if clash then
        return "|cffffcc55" .. MOD_NAME[clash] .. " is also the game's self-cast key, so that row will target you. Change the modifier or turn off self-cast.|r"
    end
    if L.HasArmorSwap(draft) then
        return "|cffffcc55In combat you can only swap weapons, not other gear.|r"
    end
    if short then return "|cffaaaaaaShortened automatically to fit.|r" end
    return ""
end

function U.Refresh()
    if not f or not f:IsShown() then return end
    local raw = draft.raw ~= nil
    f.rowsPage:SetShown(page == "rows" and not raw)
    f.seqPage:SetShown(page == "seq" and not raw)
    f.gearPage:SetShown(page == "gear" and not raw)
    f.rawPage:SetShown(raw)
    f.pageRows:SetEnabled(page ~= "rows" and not raw)
    f.pageSeq:SetEnabled(page ~= "seq" and not raw)
    f.pageGear:SetEnabled(page ~= "gear" and not raw)
    -- Den första rutan är "bara den här karaktären", resten gäller bara rader
    for i = 2, #f.checks do f.checks[i]:SetShown(not raw) end
    if raw then
        f.rawPage.why:SetText("This macro can't be shown as rows: " .. (draft.why or "unknown reason") .. ".")
    elseif page == "rows" then RefreshRows() elseif page == "seq" then RefreshSeq() else RefreshGear() end
    for _, c in ipairs(f.checks) do c:Update() end

    local body, fits, short = L.Compile(draft)
    f.body = body
    if f.preview:GetText() ~= body then f.preview:SetText(body) end
    f.count:SetText((fits and "" or "|cffff5555") .. #body .. " / " .. L.MAX)
    f.warn:SetText(Warnings(body, fits, short))
    f.save:SetEnabled(fits and body ~= "")
    local index = M.IndexOf(draft)
    local copy = index and draft.saved.perChar ~= draft.perChar
    f.save:SetText(copy and "Save as copy" or index and "Update" or "Create macro")
    f.pick:SetEnabled(index ~= nil)

    local icon = draft.icon
    if not icon and index then icon = select(2, GetMacroInfo(index)) end
    if not icon then
        local first = L.FirstRow(draft, { "none", "shift", "ctrl", "alt" })
        icon = first and first.icon or L.IconFor(draft, body)
    end
    f.icon.icon:SetTexture(icon)
end

local function CreateMain()
    f = CreateFrame("Frame", ns.NAME .. "Frame", UIParent, "PortraitFrameTemplate")
    f:Hide()
    f:SetSize(W, H)
    f:SetFrameStrata("HIGH")
    f:SetToplevel(true)
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local p, _, rp, x, y = self:GetPoint()
        ns.db.pos = { p, rp, x, y }
    end)
    local pos = ns.db.pos
    if pos then f:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4]) else f:SetPoint("CENTER") end
    f:SetTitle(ns.TITLE)
    f:SetPortraitToAsset("Interface\\Icons\\INV_Misc_Wrench_01")
    tinsert(UISpecialFrames, ns.NAME .. "Frame")

    local rx = LIST_W + 20 -- vänsterkant för högra halvan

    -- Ikon, namn och var makrot hör hemma
    f.icon = Slot(f, 38)
    f.icon:SetPoint("TOPLEFT", rx, -30)
    f.icon:RegisterForDrag("LeftButton")
    f.icon:SetScript("OnDragStart", PickupSaved)
    f.icon:SetScript("OnReceiveDrag", function() TakeCursor(function(a) draft.icon = a.icon U.Refresh() end) end)
    f.icon:SetScript("OnClick", function(_, button)
        if TakeCursor(function(a) draft.icon = a.icon U.Refresh() end) then return end
        if button == "RightButton" then draft.icon, draft.keepIcon = nil, nil U.Refresh() else PickupSaved() end
    end)
    f.icon:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Macro icon")
        GameTooltip:AddLine("Drag from here to an action bar once the macro is saved.", 1, 1, 1, true)
        GameTooltip:AddLine("Drop a spell or item here to lock the icon. Right-click for an automatic icon.", 1, 1, 1, true)
        GameTooltip:Show()
    end)

    local nameLabel = Text(f, "GameFontNormalSmall")
    nameLabel:SetPoint("TOPLEFT", f.icon, "TOPRIGHT", 10, 0)
    nameLabel:SetText("Name")
    f.name = CreateFrame("EditBox", nil, f, "InputBoxTemplate")
    f.name:SetSize(150, 20)
    f.name:SetPoint("TOPLEFT", f.icon, "TOPRIGHT", 14, -15)
    f.name:SetAutoFocus(false)
    f.name:SetMaxLetters(L.MAX_NAME)
    f.name:SetScript("OnTextChanged", function(self) draft.name = self:GetText() end)
    f.name:SetScript("OnEnterPressed", f.name.ClearFocus)

    f.checks = {}
    local function AddCheck(parent, x, y, point, text, tip, field)
        local c = Check(parent, text, tip, function() return draft[field] end, function(v) draft[field] = v end)
        c:SetPoint(point, x, y)
        f.checks[#f.checks + 1] = c
        return c
    end
    AddCheck(f, rx + 212, -42, "TOPLEFT", "This character only", "Off: the macro is saved as an account macro, shared by all your characters.", "perChar")
    local new = Button(f, "New", 80, function() LoadDraft(L.NewDraft()) end)
    new:SetPoint("TOPRIGHT", -12, -43)

    -- Flikar
    f.pageRows = Button(f, "Keybind", 110, function() U.SetPage("rows") end)
    f.pageRows:SetPoint("TOPLEFT", rx, -74)
    f.pageSeq = Button(f, "Sequence", 110, function() U.SetPage("seq") end)
    f.pageSeq:SetPoint("LEFT", f.pageRows, "RIGHT", 2, 0)
    f.pageGear = Button(f, "Gear", 110, function() U.SetPage("gear") end)
    f.pageGear:SetPoint("LEFT", f.pageSeq, "RIGHT", 2, 0)
    f.keyBtn = Button(f, "Check key", 130, function(self)
        if self.waiting then return StopCapture() end
        self.waiting = true
        self:EnableKeyboard(true)
        self:SetText("Press a key")
        Say("Press the key the macro will sit on, without a modifier.", true)
    end, "Checks whether for example Shift+1 is already bound to something else, in which case Shift never reaches the macro.")
    f.keyBtn:SetPoint("TOPRIGHT", -12, -74)
    f.keyBtn:EnableKeyboard(false)
    f.keyBtn:SetScript("OnKeyDown", function(self, key)
        if not self.waiting then return end
        if key == "ESCAPE" then Say() return StopCapture() end
        if T.IsRealKey(key) then CheckKey(key) end
    end)

    local inset = CreateFrame("Frame", nil, f, "InsetFrameTemplate")
    inset:SetPoint("TOPLEFT", rx, -100)
    inset:SetPoint("TOPRIGHT", -10, -100)
    inset:SetHeight(328)
    CreateRows(inset)
    CreateSeq(inset)
    CreateGear(inset)
    CreateRaw(inset)

    AddCheck(f, rx, -432, "TOPLEFT", "Show icon and tooltip", "Adds #showtooltip, so the icon follows the modifier you hold down.", "showtooltip")
    AddCheck(f, rx + 170, -432, "TOPLEFT", "Start attack", "Adds /startattack if the target is hostile.", "startattack")
    AddCheck(f, rx + 270, -432, "TOPLEFT", "Stop current cast", "Adds /stopcasting first, so you don't have to wait for a cast to finish.", "stopcasting")

    -- Förhandsvisning
    local box = CreateFrame("Frame", nil, f, "InsetFrameTemplate")
    box:SetPoint("TOPLEFT", rx, -460)
    box:SetPoint("BOTTOMRIGHT", -10, 62)
    local scroll = CreateFrame("ScrollFrame", nil, box, "ScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 8, -7)
    scroll:SetPoint("BOTTOMRIGHT", -26, 18)
    f.preview = CreateFrame("EditBox", nil, scroll)
    f.preview:SetMultiLine(true)
    f.preview:SetAutoFocus(false)
    f.preview:SetFontObject("ChatFontNormal")
    f.preview:SetWidth(W - rx - 54)
    f.preview:SetHeight(20)
    -- Går att markera och kopiera. Bara textmakron går att ändra här.
    f.preview:SetScript("OnTextChanged", function(self, user)
        if not user then return end
        if draft.raw then
            draft.raw = self:GetText()
            U.Refresh()
        else
            self:SetText(f.body or "")
        end
    end)
    f.preview:SetScript("OnEscapePressed", f.preview.ClearFocus)
    scroll:SetScrollChild(f.preview)
    f.count = Text(box, "GameFontDisableSmall", "RIGHT")
    f.count:SetPoint("BOTTOMRIGHT", -8, 6)
    f.warn = Text(box)
    f.warn:SetPoint("BOTTOMLEFT", 8, 6)
    f.warn:SetPoint("RIGHT", f.count, "LEFT", -8, 0)

    f.status = Text(f)
    f.status:SetPoint("BOTTOMLEFT", rx + 2, 42)
    f.status:SetPoint("BOTTOMRIGHT", -14, 42)

    f.save = Button(f, "Create macro", 130, function() Save(false) end)
    f.save:SetPoint("BOTTOMRIGHT", -12, 14)
    f.pick = Button(f, "Place on action bar", 150, PickupSaved)
    f.pick:SetPoint("RIGHT", f.save, "LEFT", -4, 0)
    f.pick:SetMotionScriptsWhileDisabled(true) -- så att tooltipen kan förklara varför den är grå
    f.pick:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(self:IsEnabled() and "Picks up the macro on your cursor. Then click a slot on your action bar."
            or "Create the macro first.", 1, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    f.pick:SetScript("OnLeave", GameTooltip_Hide)

    CreateList()

    f:SetScript("OnShow", function()
        SetSource(source)
        U.Refresh()
    end)
    f:SetScript("OnHide", function() StopCapture() end)

    local pending
    f:SetScript("OnEvent", function(_, event)
        if not f:IsShown() then return end
        if event == "MODIFIER_STATE_CHANGED" or event == "UPDATE_SHAPESHIFT_FORM" then
            if page == "rows" then RefreshRows() end
        elseif event == "CURSOR_CHANGED" then
            local on = D.CursorUsable()
            for _, r in pairs(rows) do r.slot.drop:SetShown(on) end
            for _, c in pairs(cells) do c.drop:SetShown(on) end
            for _, c in pairs(steps) do c.drop:SetShown(on) end
        elseif event == "PLAYER_REGEN_DISABLED" then
            StopCapture()
        elseif not pending then
            -- Väskor och makron skickar många händelser på rad, så samla ihop dem
            pending = true
            C_Timer.After(0.2, function()
                pending = false
                if f:IsShown() then RefreshList() U.Refresh() end
            end)
        end
    end)
    for _, e in ipairs({ "MODIFIER_STATE_CHANGED", "CURSOR_CHANGED", "PLAYER_REGEN_DISABLED", "SPELLS_CHANGED",
        "BAG_UPDATE_DELAYED", "PLAYER_EQUIPMENT_CHANGED", "UPDATE_MACROS", "UPDATE_SHAPESHIFT_FORM", "UPDATE_SHAPESHIFT_FORMS" }) do
        f:RegisterEvent(e)
    end
end

function U.Toggle()
    if not f then CreateMain() end
    f:SetShown(not f:IsShown())
end

function U.Open()
    if not f then CreateMain() end
    f:Show()
end

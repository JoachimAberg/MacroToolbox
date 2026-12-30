-- MacroToolbox: hämtar förmågor, föremål och utrustning från spelet

local ADDON, ns = ...
local L = ns.Logik
local D = {}
ns.Data = D

local PLAYER, PET = Enum.SpellBookSpellBank.Player, Enum.SpellBookSpellBank.Pet
local ITEMTYPE = Enum.SpellBookItemType

D.SLOTS = {
    { 1, "Head", "HEADSLOT" }, { 2, "Neck", "NECKSLOT" }, { 3, "Shoulders", "SHOULDERSLOT" },
    { 15, "Back", "BACKSLOT" }, { 5, "Chest", "CHESTSLOT" }, { 9, "Wrists", "WRISTSLOT" },
    { 10, "Hands", "HANDSSLOT" }, { 6, "Waist", "WAISTSLOT" }, { 7, "Legs", "LEGSSLOT" },
    { 8, "Feet", "FEETSLOT" }, { 11, "Ring 1", "FINGER0SLOT" }, { 12, "Ring 2", "FINGER1SLOT" },
    { 13, "Trinket 1", "TRINKET0SLOT" }, { 14, "Trinket 2", "TRINKET1SLOT" },
    { 16, "Main hand", "MAINHANDSLOT" }, { 17, "Off hand", "SECONDARYHANDSLOT" },
    { 18, "Ranged", "RANGEDSLOT" },
}
D.SLOT_NAME = {}
for _, s in ipairs(D.SLOTS) do D.SLOT_NAME[s[1]] = s[2] end

function D.EmptySlotTexture(slot)
    for _, s in ipairs(D.SLOTS) do
        if s[1] == slot then
            local _, tex = C_PaperDollInfo.GetInventorySlotInfo(s[3])
            return tex
        end
    end
end

-- ---------------------------------------------------------------- Förmågor

-- Resurrection, Redemption, Ancestral Spirit, Rebirth, Revive: ska träffa döda mål
local REZ_IDS = { 2006, 7328, 2008, 20484, 50769 }
local rezNames
local function IsRez(name)
    if not rezNames then
        rezNames = {}
        for _, id in ipairs(REZ_IDS) do
            local n = C_Spell.GetSpellName(id)
            if n then rezNames[n] = true end
        end
    end
    return rezNames[name] or false
end

local function MakeSpell(id, name, sub, icon, low)
    return {
        kind = "spell", id = id, name = name, sub = sub or "", icon = icon, low = low or false, text = name,
        helpful = C_Spell.IsSpellHelpful(id) or false,
        harmful = C_Spell.IsSpellHarmful(id) or false,
        rez = IsRez(name),
    }
end

-- Texten efter /cast. Utan rank använder spelet alltid den högsta man kan.
local function SetText(s, sharedName)
    if s.sub ~= "" and (s.low or sharedName) then
        s.text = s.name .. "(" .. s.sub .. ")"
    elseif s.name:find("%)$") and not C_Spell.GetSpellInfo(s.name) then
        s.text = s.name .. "()"   -- namn som själva slutar med parentes
    end
end

local function AddBank(list, first, last, bank)
    for i = first, last do
        local info = C_SpellBook.GetSpellBookItemInfo(i, bank)
        if info and not info.isPassive and not info.isOffSpec then
            if info.itemType == ITEMTYPE.Spell or (info.itemType == ITEMTYPE.PetAction and info.spellID) then
                local id = info.spellID or info.actionID
                local s = MakeSpell(id, info.name, info.subName, info.iconID, C_SpellBook.IsSpellBookItemLowRank(i, bank))
                s.book, s.bank = i, bank
                list[#list + 1] = s
            elseif info.itemType == ITEMTYPE.Flyout and GetFlyoutInfo then
                local _, _, n, known = GetFlyoutInfo(info.actionID)
                for k = 1, known and n or 0 do
                    local base, override, slotKnown, name = GetFlyoutSlotInfo(info.actionID, k)
                    local id = override or base
                    if slotKnown and id and name then
                        list[#list + 1] = MakeSpell(id, name, C_Spell.GetSpellSubtext(id), C_Spell.GetSpellTexture(id))
                    end
                end
            end
        end
    end
end

-- Alla aktiva förmågor. Lägre ranker finns med och har low = true.
function D.Spells()
    local raw = {}
    for line = 1, C_SpellBook.GetNumSpellBookSkillLines() do
        local info = C_SpellBook.GetSpellBookSkillLineInfo(line)
        if info and not info.shouldHide and not info.offSpecID then
            AddBank(raw, info.itemIndexOffset + 1, info.itemIndexOffset + info.numSpellBookItems, PLAYER)
        end
    end
    local pet = C_SpellBook.HasPetSpells()
    if pet then AddBank(raw, 1, pet, PET) end

    local list, seen, count = {}, {}, {}
    for _, s in ipairs(raw) do
        if not seen[s.id] then
            seen[s.id] = true
            list[#list + 1] = s
            if not s.low then count[s.name] = (count[s.name] or 0) + 1 end
        end
    end
    for _, s in ipairs(list) do SetText(s, not s.low and count[s.name] > 1) end
    table.sort(list, function(a, b)
        if a.name ~= b.name then return a.name < b.name end
        if a.low ~= b.low then return b.low end
        local ra, rb = tonumber(a.sub:match("%d+")) or 0, tonumber(b.sub:match("%d+")) or 0
        if ra ~= rb then return ra > rb end
        return a.id < b.id
    end)
    return list
end

function D.SpellByID(id)
    if not id then return nil end
    for _, s in ipairs(D.Spells()) do if s.id == id then return s end end
    local info = C_Spell.GetSpellInfo(id)
    if not info then return nil end
    local s = MakeSpell(id, info.name, C_Spell.GetSpellSubtext(id), info.iconID)
    SetText(s)
    return s
end

-- ---------------------------------------------------------------- Föremål

function D.ItemByLink(link)
    local id, _, _, loc, icon = C_Item.GetItemInfoInstant(link)
    if not id then return nil end
    -- Namnet i länken har med ändelser som "of the Bear"
    local name = type(link) == "string" and link:match("%[(.-)%]") or C_Item.GetItemNameByID(link)
    if not name or name == "" then return nil end
    return {
        kind = "item", id = id, name = name, icon = icon, loc = loc, link = link,
        equip = #L.SlotsFor(loc) > 0,
        usable = C_Item.GetItemSpell(link) ~= nil,
        quality = C_Item.GetItemQualityByID(link) or 1,
    }
end

-- Föremål i väskorna och på kroppen som går att använda eller bära
function D.Items()
    local list, seen = {}, {}
    local function Add(link, worn)
        local it = link and D.ItemByLink(link)
        if it and (it.equip or it.usable) and not seen[it.name] then
            seen[it.name] = true
            it.worn = worn
            list[#list + 1] = it
        end
    end
    for _, s in ipairs(D.SLOTS) do Add(GetInventoryItemLink("player", s[1]), true) end
    for bag = 0, NUM_TOTAL_EQUIPPED_BAG_SLOTS or 4 do
        for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
            Add(C_Container.GetContainerItemLink(bag, slot))
        end
    end
    table.sort(list, function(a, b) return a.name < b.name end)
    return list
end

function D.Worn(slot)
    local link = GetInventoryItemLink("player", slot)
    return link and D.ItemByLink(link) or nil
end

-- Utrustningsplatser som "använd det som sitter här"
function D.SlotActions()
    local list = {}
    for _, i in ipairs({ 13, 14, 16, 17, 18, 1, 2, 3, 15, 5, 9, 10, 6, 7, 8, 11, 12 }) do
        local it = D.Worn(i)
        list[#list + 1] = {
            kind = "slot", id = i, name = D.SLOT_NAME[i],
            sub = it and it.name or "empty",
            icon = it and it.icon or D.EmptySlotTexture(i),
        }
    end
    return list
end

function D.EquipmentSets()
    local list = {}
    if not (C_EquipmentSet and C_EquipmentSet.GetEquipmentSetIDs) then return list end
    for _, id in ipairs(C_EquipmentSet.GetEquipmentSetIDs() or {}) do
        local name, icon = C_EquipmentSet.GetEquipmentSetInfo(id)
        if name then list[#list + 1] = { name = name, icon = icon } end
    end
    return list
end

-- ---------------------------------------------------------------- Former (stances)

local CLASS = select(2, UnitClass("player"))
L.formWord = CLASS == "DRUID" and "form" or "stance"

-- Dire Bear Form ersätter Bear Form, så de räknas som samma form
local SAME_FORM = { [9634] = 5487 }

-- Karaktärens former: { id, name, icon, index }
function D.Stances()
    local list = {}
    for i = 1, GetNumShapeshiftForms() or 0 do
        local _, _, _, spellID = GetShapeshiftFormInfo(i)
        local name = spellID and C_Spell.GetSpellName(spellID)
        if name then
            list[#list + 1] = {
                id = SAME_FORM[spellID] or spellID, name = name,
                icon = C_Spell.GetSpellTexture(spellID), index = i,
            }
        end
    end
    -- En warrior står alltid i någon stance
    if #list > 0 and CLASS ~= "WARRIOR" then
        list[#list + 1] = { id = 0, name = CLASS == "DRUID" and "No form (caster)" or "No stance", index = 0 }
    end
    return list
end

function L.FormIndex(id)
    if id == 0 then return 0 end
    for _, st in ipairs(D.Stances()) do if st.id == id then return st.index end end
    return nil
end

-- ---------------------------------------------------------------- Muspekaren

-- Det som hålls med muspekaren, eller nil
function D.FromCursor()
    local kind, a, b, spellID = GetCursorInfo()
    if kind == "spell" then return D.SpellByID(spellID) end
    if kind == "petaction" then return D.SpellByID(a) end
    if kind == "item" then return D.ItemByLink(b or a) end
    return nil
end

function D.CursorUsable()
    local kind = GetCursorInfo()
    return kind == "spell" or kind == "petaction" or kind == "item"
end

-- ---------------------------------------------------------------- Import

-- Uppslag för L.Parse. Listorna hämtas en gång per import.
function D.Lookup()
    local spells, items, forms
    local find = {}

    function find.spell(text)
        spells = spells or D.Spells()
        local want = text:gsub("^!", ""):gsub("%(%)$", ""):lower()
        for _, s in ipairs(spells) do
            if s.text:lower() == want or (not s.low and s.name:lower() == want)
                or (s.sub ~= "" and (s.name .. "(" .. s.sub .. ")"):lower() == want) then
                return s
            end
        end
    end

    function find.item(text)
        if text:lower():find("^item:%d+$") then return D.ItemByLink(text:lower()) end
        items = items or D.Items()
        for _, it in ipairs(items) do if it.name:lower() == text:lower() then return it end end
    end

    function find.form(index)
        forms = forms or D.Stances()
        for _, st in ipairs(forms) do if st.index == index then return st end end
    end

    function find.slot(slot) return D.SLOT_NAME[slot] or ("Slot " .. slot) end
    function find.slotIcon(slot)
        local it = D.Worn(slot)
        return it and it.icon or D.EmptySlotTexture(slot)
    end
    return find
end

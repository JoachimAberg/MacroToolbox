-- MacroToolbox: makrologik
--
-- Gör om ett utkast (draft) till makrotext. Filen använder inga WoW-funktioner,
-- så den går att köra och testa utanför spelet.
--
-- Utkastets form:
--   draft = {
--       name, perChar, icon,
--       showtooltip, startattack, stopcasting,
--       rows = { [radnyckel] = action },            -- "always", "none", "shift", ...
--       stances = { [form-ID] = { name, icon, rows = { ... } } },  -- 0 = ingen form
--       gear = { [modifier] = { set = "Tank", slots = { [16] = item } } },
--   }
--   Ett makro som inte går att visa som rader har i stället raw = "hela texten".
--   action = { kind = "spell"|"item"|"slot", text, name, icon, id, target,
--              helpful, harmful, rez }
--   Sekvens: action = { kind = "seq", steps = { action, ... },
--                       reset = { target, combat, seconds }, target }
--   item   = { name, id, icon, loc }

local ADDON, ns = ...
local L = {}
ns.Logik = L

L.MAX = 255          -- max tecken i ett makro
L.MAX_NAME = 16      -- max tecken i makronamnet
L.AUTO_ICON = 134400 -- frågetecknet: spelet väljer ikon efter #showtooltip

-- Mest specifika först: spelet tar den första delen som stämmer
L.ROWS = { "shiftctrl", "shiftalt", "ctrlalt", "shift", "ctrl", "alt", "none" }
L.GEAR_MODS = { "shift", "ctrl", "alt", "none" }

local MODCOND = {
    none = "", shift = "mod:shift", ctrl = "mod:ctrl", alt = "mod:alt",
    shiftctrl = "mod:shift,mod:ctrl",
    shiftalt = "mod:shift,mod:alt",
    ctrlalt = "mod:ctrl,mod:alt",
}
local SINGLE = { "shift", "ctrl", "alt" }

L.TARGETS = {
    { id = "std",           text = "Normal target" },
    { id = "mouseover",     text = "Mouseover, else target" },
    { id = "mouseoverself", text = "Mouseover, target, self" },
    { id = "mouseoveronly", text = "Mouseover only" },
    { id = "self",          text = "Myself" },
    { id = "focus",         text = "Focus, else target" },
    { id = "tot",           text = "Target of target, else target" },
    { id = "cursor",        text = "At cursor" },
}

function L.NewDraft()
    return { name = "", perChar = true, showtooltip = true, rows = {}, stances = {}, gear = {} }
end

function L.Copy(t)
    if type(t) ~= "table" then return t end
    local c = {}
    for k, v in pairs(t) do c[k] = L.Copy(v) end
    return c
end

local function GearUsed(g)
    return g and ((g.set and g.set ~= "") or (g.slots and next(g.slots) ~= nil)) and true or false
end

-- ---------------------------------------------------------------- Former (stances)
--
-- Utkastet minns vilken form man menar (förmågans ID). Makrot behöver formens
-- nummer, och det ändras när man lär sig nya former, så det slås upp varje gång.

L.formWord = "stance"                      -- "form" för druider, sätts av Data.lua
function L.FormIndex(id) return id end     -- ersätts av Data.lua; nil = finns inte här

-- Formerna i utkastet i fast ordning. cond är nil om karaktären saknar formen.
local function Layers(draft)
    local list = {}
    for id, st in pairs(draft.stances or {}) do
        local index = L.FormIndex(id)
        list[#list + 1] = {
            id = id, name = st.name, rows = st.rows, index = index,
            cond = index and (index == 0 and "no" .. L.formWord or L.formWord .. ":" .. index) or nil,
        }
    end
    table.sort(list, function(a, b) return a.id < b.id end)
    return list
end

function L.MissingStances(draft)
    local names = {}
    for _, y in ipairs(Layers(draft)) do if not y.cond then names[#names + 1] = y.name end end
    return names
end

-- Vilka nummer makrot byggdes med, t.ex. "768=3". nil om inga former eller om någon saknas.
function L.FormSignature(draft)
    local parts = {}
    for i, y in ipairs(Layers(draft)) do
        if not y.index then return nil end
        parts[i] = y.id .. "=" .. y.index
    end
    return #parts > 0 and table.concat(parts, ",") or nil
end

-- Första ifyllda raden bland nycklarna, oavsett form
function L.FirstRow(draft, keys)
    for _, key in ipairs(keys) do
        if draft.rows[key] then return draft.rows[key] end
        for _, y in ipairs(Layers(draft)) do if y.rows[key] then return y.rows[key] end end
    end
end

-- Används modifiern någonstans i makrot?
function L.ModUsed(draft, mod)
    if draft.raw then
        for args in draft.raw:lower():gmatch("mod%a*:([^,%]]+)") do
            if args:find(mod, 1, true) then return true end
        end
        return false
    end
    return L.FirstRow(draft, { mod }) ~= nil or GearUsed(draft.gear[mod])
end

-- ---------------------------------------------------------------- Sekvenser

L.MAX_STEPS = 8

function L.IsSeq(a) return a ~= nil and a.kind == "seq" end

-- Stegen i en rad. En vanlig förmåga räknas som ett enda steg.
function L.Steps(a)
    if not a then return {} end
    return L.IsSeq(a) and a.steps or { a }
end

-- Bygger en rad av stegen: inget, en vanlig förmåga eller en sekvens.
-- old = det som låg på raden, så att mål och återställning följer med.
function L.FromSteps(steps, old)
    if #steps == 0 then return nil end
    local a
    if #steps == 1 then
        a = L.Copy(steps[1])
    else
        a = { kind = "seq", steps = {}, name = steps[1].name, icon = steps[1].icon, helpful = false, harmful = false }
        for i, st in ipairs(steps) do
            local c = L.Copy(st)
            c.target, c.reset = nil, nil
            a.steps[i] = c
            -- Blandas läkande och skadande blir målvillkoret bara "exists"
            a.helpful = a.helpful or st.helpful or false
            a.harmful = a.harmful or st.harmful or false
        end
    end
    a.target = a.kind ~= "slot" and old and old.target or "std"
    a.reset = old and old.reset or { target = true }
    return a
end

function L.IsEmpty(draft)
    if draft.raw then return not draft.raw:find("%S") end
    if next(draft.rows) or next(draft.stances or {}) then return false end
    for _, g in pairs(draft.gear) do if GearUsed(g) then return false end end
    return true
end

local PARTS = {
    none = {}, shift = { "shift" }, ctrl = { "ctrl" }, alt = { "alt" },
    shiftctrl = { "shift", "ctrl" }, shiftalt = { "shift", "alt" }, ctrlalt = { "ctrl", "alt" },
}

-- Alla rader i den ordning spelet ska prova dem: modifier först, sedan form, sedan
-- "vilken form som helst". block = här ska inget hända, och inget längre ner heller.
local function Clauses(draft)
    local list, layers = {}, Layers(draft)
    local function Add(key, a, layer)
        list[#list + 1] = { key = key, a = a, layer = layer }
        -- "Bara mouseover" får inte falla igenom till nästa rad
        if a.target == "mouseoveronly" then list[#list + 1] = { key = key, layer = layer, block = true } end
    end
    for _, key in ipairs(L.ROWS) do
        for _, y in ipairs(layers) do
            if y.cond and y.rows[key] then Add(key, y.rows[key], y) end
        end
        if draft.rows[key] then
            Add(key, draft.rows[key])
        elseif #PARTS[key] == 1 and GearUsed(draft.gear[key]) then
            -- Modifiern byter bara utrustning, så standardraden ska inte följa med
            list[#list + 1] = { key = key, block = true }
        end
    end
    return list
end

-- Vilken rad gäller just nu? form = numret på aktiv form (0 = ingen).
-- Returnerar radnyckel och form-ID (nil = raden för alla former).
function L.ActiveRow(draft, shift, ctrl, alt, form)
    local down = { shift = shift, ctrl = ctrl, alt = alt }
    for _, c in ipairs(Clauses(draft)) do
        local ok = not c.layer or c.layer.index == (form or 0)
        for _, m in ipairs(PARTS[c.key]) do ok = ok and down[m] end
        if ok then
            if c.block then return nil end
            return c.key, c.layer and c.layer.id
        end
    end
end

local function Cond(...)
    local parts = {}
    for i = 1, select("#", ...) do
        local s = select(i, ...)
        if s and s ~= "" then parts[#parts + 1] = s end
    end
    return table.concat(parts, ",")
end

-- Målvillkor för en förmåga, i den ordning de ska provas
local function TargetConds(a)
    local t = a.target or "std"
    local who = "exists"
    if a.helpful and not a.harmful then who = "help"
    elseif a.harmful and not a.helpful then who = "harm" end
    -- Återupplivning ska träffa döda, allt annat levande
    local ok = who .. "," .. (a.rez and "dead" or "nodead")

    if t == "mouseoverself" and (a.rez or who == "harm") then t = "mouseover" end
    if t == "mouseover" then return { "@mouseover," .. ok, "" } end
    if t == "mouseoverself" then
        return { "@mouseover,help,nodead", "help,nodead", "@player" }
    end
    if t == "mouseoveronly" then return { "@mouseover," .. ok } end
    if t == "self" then return { "@player" } end
    if t == "focus" then return { "@focus," .. ok, "" } end
    if t == "tot" then return { "@targettarget," .. ok, "" } end
    if t == "cursor" then return { "@cursor" } end
    return { "" }
end

local function Brackets(modcond, conds)
    if #conds == 1 and Cond(modcond, conds[1]) == "" then return "" end
    local s = ""
    for _, c in ipairs(conds) do s = s .. "[" .. Cond(modcond, c) .. "]" end
    return s .. " "
end

local function ItemText(item, ids)
    if ids and item.id then return "item:" .. item.id end
    return item.name
end

local function ActionText(a, ids)
    if a.kind == "slot" then return tostring(a.id) end
    if a.kind == "item" then return ItemText(a, ids) end
    return a.text or a.name
end

-- "reset=target/combat/5 A, B, C"
local function SeqText(a, ids)
    local reset, parts = {}, {}
    local rs = a.reset or {}
    if rs.target then reset[#reset + 1] = "target" end
    if rs.combat then reset[#reset + 1] = "combat" end
    if rs.seconds then reset[#reset + 1] = tostring(rs.seconds) end
    for i, st in ipairs(a.steps) do
        -- Kommatecken skiljer stegen åt, så namn med komma måste skrivas som ID
        parts[i] = ActionText(st, ids or (st.kind == "item" and st.name:find(",", 1, true) ~= nil))
    end
    return (#reset > 0 and ("reset=" .. table.concat(reset, "/") .. " ") or "") .. table.concat(parts, ", ")
end

-- "nomod:shift/ctrl" för modifiers som används i makrot men saknas här. Det gör
-- att en modifier bara gör det man lagt på den, utan att standardraden följer med.
local function NoMod(draft, has)
    local miss = {}
    for _, m in ipairs(SINGLE) do
        if L.ModUsed(draft, m) and not has(m) then miss[#miss + 1] = m end
    end
    return #miss > 0 and ("nomod:" .. table.concat(miss, "/")) or ""
end

local function Any() return true end
local function Plain(a) return not L.IsSeq(a) end

-- Behövs stoppet på plats i? Bara om en senare förmåga i listan också kan stämma.
local function StopNeeded(list, i, last)
    local stop, held = list[i], {}
    for _, m in ipairs(PARTS[stop.key]) do held[m] = true end
    for j = i + 1, last do
        local c = list[j]
        if c.a and (not c.layer or not stop.layer or c.layer == stop.layer) then
            local fits = true
            for _, m in ipairs(PARTS[c.key]) do fits = fits and held[m] end
            if fits then return true end
        end
    end
    return false
end

-- "[mod:shift] A; B" för de rader som mine(rad) släpper igenom.
--
-- Sekvenser och vanliga förmågor hamnar på var sin rad i makrot. När en rad på den
-- andra sidan gäller måste den här hålla sig undan, så där läggs ett stopp in:
-- samma villkor men med nothing i stället för en förmåga. tip = för #showtooltip.
local function RowOptions(draft, ids, mine, nothing, tip)
    local list, last, plainRows = {}, 0, 0
    for _, c in ipairs(Clauses(draft)) do
        local act = not c.block and mine(c.a)
        list[#list + 1] = { key = c.key, layer = c.layer, a = act and c.a or nil }
        if act then
            last = #list
            if c.key == "none" then plainRows = plainRows + 1 end
        end
    end
    if last == 0 then return "" end

    -- Finns bara en rad utan modifier blir [nomod:shift] på den kortare än ett stopp
    local nomod, short = {}, plainRows == 1 and list[last].key == "none"
    local parts, prev = {}, nil
    for i = 1, last do
        local c = list[i]
        local where = c.layer and c.layer.cond or ""
        if c.a then
            local m = MODCOND[c.key]
            if i == last and #nomod > 0 then m = "nomod:" .. table.concat(nomod, "/") end
            local conds = {}
            for _, t in ipairs(tip and { "" } or TargetConds(c.a)) do conds[#conds + 1] = Cond(m, where, t) end
            local text = tip and ActionText(L.Steps(c.a)[1], ids)
                or (L.IsSeq(c.a) and SeqText(c.a, ids) or ActionText(c.a, ids))
            parts[#parts + 1] = Brackets("", conds) .. text
            prev = nil
        elseif not StopNeeded(list, i, last) then
            prev = nil
        elseif short and #PARTS[c.key] == 1 and not c.layer then
            if nomod[#nomod] ~= c.key then nomod[#nomod + 1] = c.key end
        elseif not tip then
            local stop = Brackets("", { Cond(MODCOND[c.key], where) }) .. nothing
            if stop ~= prev then parts[#parts + 1] = stop end
            prev = stop
        end
    end
    return table.concat(parts, "; ")
end

-- Platser där /equip kan välja fel (två ringar, två trinkets, två vapen)
local NEEDS_SLOT = { [11] = true, [12] = true, [13] = true, [14] = true, [16] = true, [17] = true }

L.SLOT_ORDER = { 16, 17, 18, 1, 2, 3, 15, 5, 9, 10, 6, 7, 8, 11, 12, 13, 14, 4, 19 }

local function GearOptions(draft, get)
    local parts = {}
    for _, mod in ipairs(L.GEAR_MODS) do
        local v = get(draft.gear[mod])
        if v then
            local m = MODCOND[mod]
            if mod == "none" then
                m = NoMod(draft, function(x) return get(draft.gear[x]) ~= nil end)
            end
            parts[#parts + 1] = Brackets(m, { "" }) .. v
        end
    end
    return #parts > 0 and table.concat(parts, "; ") or nil
end

local function GearLines(draft, ids)
    local lines = {}
    local sets = GearOptions(draft, function(g) return g and g.set ~= "" and g.set or nil end)
    if sets then lines[#lines + 1] = "/equipset " .. sets end
    for _, slot in ipairs(L.SLOT_ORDER) do
        local opts = GearOptions(draft, function(g)
            local it = g and g.slots and g.slots[slot]
            if not it then return nil end
            return (NEEDS_SLOT[slot] and (slot .. " ") or "") .. ItemText(it, ids)
        end)
        if opts then
            lines[#lines + 1] = (NEEDS_SLOT[slot] and "/equipslot " or "/equip ") .. opts
        end
    end
    return lines
end

local function FirstGearTip(draft, ids)
    for _, slot in ipairs(L.SLOT_ORDER) do
        local opts = GearOptions(draft, function(g)
            local it = g and g.slots and g.slots[slot]
            return it and ItemText(it, ids) or nil
        end)
        if opts then return opts end
    end
end

-- tip: "full" = skriv ut vad som ska visas, "kort" = bara #showtooltip, nil = ingen rad
local function Build(draft, ids, tip)
    local lines = {}
    local gear = GearLines(draft, ids)
    local main = RowOptions(draft, ids, Plain, "-")
    local seq = RowOptions(draft, ids, L.IsSeq, "")
    local always = draft.rows.always

    if tip == "kort" then
        lines[1] = "#showtooltip"
    elseif tip == "full" then
        local what = (main ~= "" or seq ~= "") and RowOptions(draft, ids, Any, "", true)
            or (always and ActionText(always, ids))
            or FirstGearTip(draft, ids)
        lines[1] = "#showtooltip" .. (what and (" " .. what) or "")
    end
    if draft.stopcasting then lines[#lines + 1] = "/stopcasting" end
    for _, l in ipairs(gear) do lines[#lines + 1] = l end
    if always then
        lines[#lines + 1] = (always.kind == "spell" and "/cast " or "/use ")
            .. Brackets("", TargetConds(always)) .. ActionText(always, ids)
    end
    if seq ~= "" then lines[#lines + 1] = "/castsequence " .. seq end
    if main ~= "" then
        -- /cast 13 kan tolkas som förmåga nummer 13, så allt med föremål använder /use
        local cmd = "/cast "
        for _, c in ipairs(Clauses(draft)) do
            if c.a and Plain(c.a) and c.a.kind ~= "spell" then cmd = "/use " end
        end
        lines[#lines + 1] = cmd .. main
    end
    if draft.startattack then lines[#lines + 1] = "/startattack [harm,nodead]" end
    return table.concat(lines, "\n")
end

-- Bygger makrot. Blir det för långt provas kortare varianter i tur och ordning.
-- Returnerar text, får plats (true/false), förkortat (true/false)
function L.Compile(draft)
    if draft.raw then return draft.raw, #draft.raw <= L.MAX, false end
    if L.IsEmpty(draft) then return "", true, false end
    -- Spelet väljer själv rätt ikon så länge raderna är det enda i makrot
    local simple = not draft.rows.always
    for _, g in pairs(draft.gear) do if GearUsed(g) then simple = false end end
    -- Alla rader hör till former som karaktären inte har
    if simple and #Clauses(draft) == 0 then return "", true, false end
    local best = simple and "kort" or "full"

    local tries
    if draft.showtooltip then
        tries = { { false, best }, { true, best }, { false, "kort" }, { true, "kort" }, { true, nil } }
    else
        tries = { { false, nil }, { true, nil } }
    end
    local body
    for i, t in ipairs(tries) do
        body = Build(draft, t[1], t[2])
        if #body <= L.MAX then return body, true, i > 1 end
    end
    return body, false, true
end

-- Kortar till n tecken utan att klippa mitt i ett UTF-8-tecken
function L.Trim(s, n)
    local out, count = {}, 0
    for ch in s:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
        if count == n then break end
        count = count + 1
        out[count] = ch
    end
    return (table.concat(out):gsub("%s+$", ""))
end

-- Namnet i fältet, annars ett förslag efter innehållet
function L.NameFor(draft)
    -- Ett importerat makro får behålla sitt namn precis som det är
    if draft.saved and draft.name == draft.saved.name then return draft.name end
    local n = (draft.name or ""):gsub('"', ""):gsub("^%s+", ""):gsub("%s+$", "")
    if n ~= "" then return L.Trim(n, L.MAX_NAME) end
    local first = L.FirstRow(draft, { "none", "shift", "ctrl", "alt", "shiftctrl", "shiftalt", "ctrlalt", "always" })
    if first then return L.Trim(first.name, L.MAX_NAME) end
    for _, mod in ipairs(L.GEAR_MODS) do
        if GearUsed(draft.gear[mod]) then return "Swap gear" end
    end
    return "Macro"
end

-- Statisk ikon när det inte finns något för #showtooltip att visa
function L.IconFor(draft, body)
    if draft.icon then return draft.icon end
    if draft.raw then return L.AUTO_ICON end
    if body:find("^#showtooltip") and (L.FirstRow(draft, L.ROWS) or draft.rows.always or FirstGearTip(draft)) then return L.AUTO_ICON end
    local first = L.FirstRow(draft, { "none", "shift", "ctrl", "alt", "always" })
    if first and first.icon then return first.icon end
    for _, mod in ipairs({ "none", "shift", "ctrl", "alt" }) do
        local g = draft.gear[mod]
        if g and g.slots then
            for _, slot in ipairs(L.SLOT_ORDER) do
                if g.slots[slot] and g.slots[slot].icon then return g.slots[slot].icon end
            end
        end
        if g and g.setIcon then return g.setIcon end
    end
    return L.AUTO_ICON
end

-- Passar ett föremål i en plats? loc = "INVTYPE_..."
local FITS = {
    INVTYPE_HEAD = { 1 }, INVTYPE_NECK = { 2 }, INVTYPE_SHOULDER = { 3 }, INVTYPE_BODY = { 4 },
    INVTYPE_CHEST = { 5 }, INVTYPE_ROBE = { 5 }, INVTYPE_WAIST = { 6 }, INVTYPE_LEGS = { 7 },
    INVTYPE_FEET = { 8 }, INVTYPE_WRIST = { 9 }, INVTYPE_HAND = { 10 }, INVTYPE_FINGER = { 11, 12 },
    INVTYPE_TRINKET = { 13, 14 }, INVTYPE_CLOAK = { 15 }, INVTYPE_WEAPON = { 16, 17 },
    INVTYPE_2HWEAPON = { 16 }, INVTYPE_WEAPONMAINHAND = { 16 }, INVTYPE_WEAPONOFFHAND = { 17 },
    INVTYPE_SHIELD = { 17 }, INVTYPE_HOLDABLE = { 17 }, INVTYPE_RANGED = { 18 },
    INVTYPE_RANGEDRIGHT = { 18 }, INVTYPE_THROWN = { 18 }, INVTYPE_RELIC = { 18 }, INVTYPE_TABARD = { 19 },
}
function L.SlotsFor(loc) return FITS[loc] or {} end
function L.Fits(loc, slot)
    for _, s in ipairs(L.SlotsFor(loc)) do if s == slot then return true end end
    return false
end

-- Byts något som inte är vapen? Det går inte i strid.
function L.HasArmorSwap(draft)
    for _, g in pairs(draft.gear) do
        if g.set and g.set ~= "" then return true end
        for slot in pairs(g.slots or {}) do
            if slot < 16 or slot > 18 then return true end
        end
    end
    return false
end

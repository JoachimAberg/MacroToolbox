-- MacroToolbox: tolkar färdiga makron till rader
--
-- L.Parse(text, slå_upp) returnerar ett utkast, eller nil + varför det inte gick.
-- Utkastet byggs om till makrotext och jämförs med originalet för alla
-- kombinationer av modifiers och former. Gör de inte samma sak räknas det som att
-- det inte gick, så att en import aldrig ändrar vad ett makro gör i smyg.
--
-- slå_upp (från Data.lua) = { spell(namn), item(namn), form(nummer) }.
-- Precis som Logik.lua använder filen inga WoW-funktioner.

local ADDON, ns = ...
local L = ns.Logik

local function Trim(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end

local function Split(s, sep)
    local out = {}
    for part in (s .. sep):gmatch("(.-)" .. sep) do out[#out + 1] = Trim(part) end
    return out
end

local COMMANDS = {
    cast = "plain", spell = "plain", use = "plain", castsequence = "seq",
    equip = "equip", eq = "equip", equipslot = "equipslot", equipset = "equipset",
    stopcasting = "stopcasting", startattack = "startattack",
}
local IS_MOD = { shift = true, ctrl = true, alt = true }
local FLAG = { help = true, harm = true, exists = true, dead = true, nodead = true }

-- Ett villkor, t.ex. "mod:shift" -> { kind = "mod", args = { "shift" } }
local function Token(text)
    local t = text:lower():gsub("%s+", "")
    local unit = t:match("^@(.+)$") or t:match("^target=(.+)$")
    if unit then return { kind = "unit", unit = unit } end
    if FLAG[t] then return { kind = "flag", flag = t } end
    local word, args = t:match("^(%a+):(.+)$")
    word = word or t
    word = word:gsub("modifier", "mod"):gsub("stance", "form")
    args = args and Split(args, "/") or nil
    if word == "mod" or word == "nomod" then
        for _, a in ipairs(args or {}) do if not IS_MOD[a] then return nil end end
        if word == "mod" and not args then return nil end
        return { kind = word, args = args }
    end
    if word == "form" and args then
        for i, a in ipairs(args) do
            args[i] = tonumber(a)
            if not args[i] then return nil end
        end
        return { kind = "form", args = args }
    end
    if word == "noform" and not args then return { kind = "form", args = { 0 } } end
    return nil
end

-- "[a][b] X; Y" -> { { groups = { {villkor}, ... }, action = "X" }, ... }
local function Options(text)
    local clauses = {}
    for _, part in ipairs(Split(text, ";")) do
        local c = { groups = {} }
        while true do
            local inside, rest = part:match("^%[(.-)%]%s*(.*)$")
            if not inside then break end
            local group = {}
            for _, t in ipairs(Split(inside, ",")) do
                if t ~= "" then
                    local token = Token(t)
                    if not token then return nil, "[" .. t .. "] can't be shown as a row" end
                    group[#group + 1] = token
                end
            end
            c.groups[#c.groups + 1] = group
            part = rest
        end
        if part:find("[%[%]]") then return nil, "the brackets don't match up" end
        c.action = Trim(part)
        clauses[#clauses + 1] = c
    end
    return clauses
end

-- Delar upp makrot i rader: { kind, clauses }
local function Program(body)
    local ops = {}
    for _, raw in ipairs(Split(body:gsub("\r", ""), "\n")) do
        if raw ~= "" then
            local cmd, rest = raw:match("^/(%a+)%s*(.*)$")
            if raw:lower():find("^#showtooltip") then
                ops.showtooltip = true
            elseif not cmd or not COMMANDS[cmd:lower()] then
                return nil, "\"" .. L.Trim(raw, 40) .. "\" isn't something the rows can do"
            else
                local clauses, why = Options(rest)
                if not clauses then return nil, why end
                ops[#ops + 1] = { kind = COMMANDS[cmd:lower()], clauses = clauses, rest = rest }
            end
        end
    end
    return ops
end

-- ---------------------------------------------------------------- Jämförelse

-- ctx = { shift, ctrl, alt, form, all }. all = alla mål finns och passar alla
-- villkor, annars finns bara det egna målet.
local function GroupMatches(group, ctx)
    local unit
    for _, t in ipairs(group) do if t.kind == "unit" then unit = t.unit end end
    if unit and not ctx.all and unit ~= "target" and unit ~= "player" and unit ~= "cursor" then return false end
    for _, t in ipairs(group) do
        if t.kind == "mod" or t.kind == "nomod" then
            local any = false
            for _, m in ipairs(t.args or { "shift", "ctrl", "alt" }) do any = any or ctx[m] or false end
            if any ~= (t.kind == "mod") then return false end
        elseif t.kind == "form" then
            local any = false
            for _, n in ipairs(t.args) do any = any or n == ctx.form end
            if not any then return false end
        end
    end
    return true
end

local function Choose(clauses, ctx)
    for _, c in ipairs(clauses) do
        if #c.groups == 0 then return c.action end
        for _, g in ipairs(c.groups) do if GroupMatches(g, ctx) then return c.action end end
    end
end

local function ItemKey(text, find)
    local it = text:lower():find("^item:%d+$") and find.item(text)
    return (it and it.name or text):lower()
end

local function SeqParts(text)
    local reset, rest = text:match("^reset=(%S+)%s*(.*)$")
    return reset and Split(reset:lower(), "/") or {}, Split(rest or text, ",")
end

-- Vad makrot gör i ett visst läge, som en text som går att jämföra
local function Outcome(ops, ctx, find)
    local gear, casts = {}, {}
    for _, op in ipairs(ops) do
        local a = Choose(op.clauses, ctx)
        if a and a ~= "" and a ~= "-" then
            if op.kind == "plain" then
                casts[#casts + 1] = ItemKey(a, find)
            elseif op.kind == "seq" then
                local reset, steps = SeqParts(a)
                table.sort(reset)
                for i, st in ipairs(steps) do steps[i] = ItemKey(st, find) end
                casts[#casts + 1] = "seq " .. table.concat(reset, "/") .. " " .. table.concat(steps, ",")
            elseif op.kind == "equipset" then
                gear[#gear + 1] = "set " .. a:lower()
            elseif op.kind == "equipslot" then
                local slot, name = a:match("^(%d+)%s+(.+)$")
                gear[#gear + 1] = (slot or "?") .. " " .. ItemKey(name or a, find)
            elseif op.kind == "equip" then
                local it = find.item(a)
                gear[#gear + 1] = (it and L.SlotsFor(it.loc)[1] or "?") .. " " .. ItemKey(a, find)
            end
        end
    end
    table.sort(gear)
    return table.concat(gear, "|") .. "#" .. table.concat(casts, "|")
end

-- Lägena som är värda att jämföra: bara modifiers och former som makrot nämner.
-- Två modifiers samtidigt räknas bara om makrot har en egen rad för det.
local function SameBehaviour(a, b, find)
    local mods, combos, forms = {}, {}, { [0] = true, [98] = true }
    for _, op in ipairs(a) do
        for _, c in ipairs(op.clauses) do
            for _, g in ipairs(c.groups) do
                local held = {}
                for _, t in ipairs(g) do
                    if t.kind == "mod" or t.kind == "nomod" then
                        for _, m in ipairs(t.args or {}) do mods[m] = true end
                    end
                    if t.kind == "mod" then held[#held + 1] = t.args end
                    if t.kind == "form" then for _, n in ipairs(t.args) do forms[n] = true end end
                end
                if #held == 2 then
                    for _, x in ipairs(held[1]) do
                        for _, y in ipairs(held[2]) do combos[#combos + 1] = { [x] = true, [y] = true } end
                    end
                end
            end
        end
    end
    local states = { {} }
    for m in pairs(mods) do states[#states + 1] = { [m] = true } end
    for _, c in ipairs(combos) do states[#states + 1] = c end
    for _, st in ipairs(states) do
        for form in pairs(forms) do
            for _, all in ipairs({ true, false }) do
                local ctx = { shift = st.shift, ctrl = st.ctrl, alt = st.alt, form = form, all = all }
                if Outcome(a, ctx, find) ~= Outcome(b, ctx, find) then return false end
            end
        end
    end
    return true
end

-- ---------------------------------------------------------------- Till rader

-- Vilka radnycklar och former en villkorsgrupp gäller, och vilket mål
local function Where(group)
    local held, forms, unit, flags = { {} }, nil, "", false
    for _, t in ipairs(group) do
        if t.kind == "mod" then
            local out = {}
            for _, h in ipairs(held) do
                for _, m in ipairs(t.args) do
                    local c = L.Copy(h)
                    c[m] = true
                    out[#out + 1] = c
                end
            end
            held = out
        elseif t.kind == "form" then
            if forms then return nil end
            forms = t.args
        elseif t.kind == "unit" then unit = t.unit ~= "target" and t.unit or ""
        elseif t.kind == "flag" then flags = true end
    end
    local keys = {}
    for _, h in ipairs(held) do
        local key = (h.shift and "shift" or "") .. (h.ctrl and "ctrl" or "") .. (h.alt and "alt" or "")
        if key == "shiftctrlalt" then return nil end
        keys[#keys + 1] = key == "" and "none" or key
    end
    return keys, forms or { false }, { unit = unit, flags = flags }
end

-- Känner igen målvalet i en rad utifrån ordningen på villkoren
local function TargetFor(conds, last)
    local units = {}
    for i, c in ipairs(conds) do
        units[i] = c.unit
        -- [harm] A; [help] B väljer efter målet, och det finns inga rader för det
        if c.unit == "" and c.flags and not last and conds[i + 1] == nil then return nil end
    end
    local s = table.concat(units, ">")
    return ({
        [""] = "std", ["mouseover"] = "mouseoveronly", ["mouseover>"] = "mouseover",
        ["mouseover>>player"] = "mouseoverself", ["player"] = "self", ["cursor"] = "cursor",
        ["focus>"] = "focus", ["targettarget>"] = "tot",
    })[s]
end

local function Action(text, find)
    local slot = tonumber(text)
    if slot then
        if slot < 1 or slot > 19 then return nil end
        return { kind = "slot", id = slot, name = find.slot(slot), icon = find.slotIcon(slot) }
    end
    if text:find("^%d+%s+%d+$") then return nil end -- väska och plats
    local a = find.spell(text) or find.item(text)
    a = a and L.Copy(a) or { kind = "spell", name = (text:gsub("^!", "")) }
    if a.kind == "spell" then a.text = text end -- behåll rank och utropstecken som de står
    return a
end

local function SeqAction(text, find)
    local reset, names = SeqParts(text)
    if #names < 2 then return nil, "a sequence needs at least two steps" end
    if #names > L.MAX_STEPS then return nil, "the sequence has more than " .. L.MAX_STEPS .. " steps" end
    local rs, steps = {}, {}
    for _, w in ipairs(reset) do
        if w == "target" or w == "combat" then rs[w] = true
        elseif tonumber(w) then rs.seconds = tonumber(w)
        else return nil, "reset=" .. w .. " isn't supported" end
    end
    for i, n in ipairs(names) do
        steps[i] = n ~= "" and Action(n, find) or nil
        if not steps[i] then return nil, "step " .. i .. " can't be read" end
    end
    return L.FromSteps(steps, { reset = rs })
end

-- Lägger en rad ur makrot i utkastet. Returnerar false + varför om det inte går.
local function AddRows(draft, op, find)
    local mine = {} -- rader som kom från samma makrorad; där vinner den första
    for i, c in ipairs(op.clauses) do
        local groups = #c.groups > 0 and c.groups or { {} }
        local order, conds = {}, {}
        for _, g in ipairs(groups) do
            local keys, forms, target = Where(g)
            if not keys then return false, "some of the conditions can't be combined in a row" end
            for _, key in ipairs(keys) do
                for _, form in ipairs(forms) do
                    local id = key .. ":" .. tostring(form)
                    if not conds[id] then
                        conds[id] = { key = key, form = form }
                        order[#order + 1] = conds[id]
                    end
                    table.insert(conds[id], target)
                end
            end
        end
        if c.action ~= "" and c.action ~= "-" then
            for _, w in ipairs(order) do
                local a, why
                if op.kind == "seq" then a, why = SeqAction(c.action, find) else a = Action(c.action, find) end
                if not a then return false, why or ("\"" .. c.action .. "\" can't be read") end
                a.target = TargetFor(w, i == #op.clauses)
                if not a.target then return false, "the target conditions don't match any of the target choices" end

                local rows = draft.rows
                if w.form then
                    local st = find.form(w.form)
                    if not st then return false, "this character has no form or stance number " .. w.form end
                    local layer = draft.stances[st.id] or { name = st.name, icon = st.icon, rows = {} }
                    draft.stances[st.id] = layer
                    rows = layer.rows
                end
                if not rows[w.key] then
                    rows[w.key] = a
                    mine[a] = true
                elseif not mine[rows[w.key]] then
                    return false, "more than one line is used at the same time"
                end
            end
        end
    end
    return true
end

local function AddGear(draft, op, find)
    for _, c in ipairs(op.clauses) do
        for _, g in ipairs(#c.groups > 0 and c.groups or { {} }) do
            local keys, forms, target = Where(g)
            if not keys or forms[1] or target.unit ~= "" or target.flags then
                return false, "gear swaps can only depend on one modifier"
            end
            for _, key in ipairs(c.action ~= "" and keys or {}) do
                if #key > 5 or key == "ctrlalt" then return false, "gear swaps can only depend on one modifier" end
                local gear = draft.gear[key] or { slots = {} }
                draft.gear[key] = gear
                if op.kind == "equipset" then
                    gear.set = gear.set or c.action
                else
                    local slot, name = c.action:match("^(%d+)%s+(.+)$")
                    if op.kind == "equip" then slot, name = nil, c.action end
                    local it = name and find.item(name)
                    if op.kind == "equip" then
                        local fits = it and L.SlotsFor(it.loc) or {}
                        if #fits ~= 1 then return false, "can't tell which slot \"" .. c.action .. "\" goes in" end
                        slot = fits[1]
                    end
                    slot = tonumber(slot)
                    if not slot or slot < 1 or slot > 19 then return false, "\"" .. c.action .. "\" can't be read" end
                    gear.slots[slot] = gear.slots[slot]
                        or (it and { name = it.name, id = it.id, icon = it.icon, loc = it.loc, link = it.link })
                        or { name = name }
                end
            end
        end
    end
    return true
end

local function IsAlways(op)
    if op.kind ~= "plain" or #op.clauses ~= 1 then return false end
    for _, g in ipairs(op.clauses[1].groups) do
        for _, t in ipairs(g) do
            if t.kind ~= "unit" and t.kind ~= "flag" then return false end
        end
    end
    return true
end

function L.Parse(body, find)
    local ops, why = Program(body)
    if not ops then return nil, why end
    local draft = L.NewDraft()
    draft.showtooltip = ops.showtooltip or false

    local lines = {}
    for _, op in ipairs(ops) do
        local ok = true
        if op.kind == "stopcasting" then
            if op.rest ~= "" or #lines > 0 then return nil, "/stopcasting isn't first in the macro" end
            draft.stopcasting = true
        elseif op.kind == "startattack" then
            for _, c in ipairs(op.clauses) do
                if c.action ~= "" or #op.clauses > 1 or #c.groups > 1 then return nil, "/startattack has its own target" end
                for _, t in ipairs(c.groups[1] or {}) do
                    if t.kind ~= "flag" or t.flag == "help" or t.flag == "dead" then return nil, "/startattack has its own conditions" end
                end
            end
            draft.startattack = true
        elseif op.kind == "plain" or op.kind == "seq" then
            lines[#lines + 1] = op
        else
            if #lines > 0 then return nil, "the gear swap comes after a spell" end
            ok, why = AddGear(draft, op, find)
        end
        if not ok then return nil, why end
    end

    for i, op in ipairs(lines) do
        local ok
        if i == 1 and #lines > 1 and IsAlways(op) then
            local tmp = L.NewDraft()
            ok, why = AddRows(tmp, op, find)
            draft.rows.always = tmp.rows.none
        else
            ok, why = AddRows(draft, op, find)
        end
        if not ok then return nil, why end
    end
    if L.IsEmpty(draft) then return nil, "there are no spells or items in it" end

    local text, fits = L.Compile(draft)
    if not fits then return nil, "it would be too long when written by the toolbox" end
    if not SameBehaviour(ops, Program(text) or {}, find) then
        return nil, "it does something the rows can't express"
    end
    return draft, text
end

-- Är texterna samma makro, bortsett från mellanslag, stora bokstäver och #showtooltip?
function L.SameText(a, b)
    local function Plain(s)
        return (s:lower():gsub("#showtooltip[^\n]*", ""):gsub("modifier", "mod"):gsub("stance", "form"):gsub("target=", "@"):gsub("%s+", ""))
    end
    return Plain(a) == Plain(b)
end

-- MacroToolbox: kollar att modifiers verkligen når makrot
--
-- Sitter makrot på 1 och SHIFT-1 är bunden till något annat (i standardläget byter
-- den actionbar-sida) når Shift aldrig makrot.

local ADDON, ns = ...
local L = ns.Logik
local T = {}
ns.Tangent = T

local PREFIX = {
    shift = "SHIFT-", ctrl = "CTRL-", alt = "ALT-",
    shiftctrl = "CTRL-SHIFT-", shiftalt = "ALT-SHIFT-", ctrlalt = "ALT-CTRL-",
}
local ORDER = { "shift", "ctrl", "alt", "shiftctrl", "shiftalt", "ctrlalt" }

local function Label(action)
    local name = GetBindingName(action)
    return (name and name ~= "") and name or action
end

-- Returnerar en lista { key, label, locked } med tangenter som är upptagna.
-- locked = en annan addon har tagit tangenten, så den kan inte frigöras härifrån.
function T.Conflicts(draft, key)
    local list = {}
    for _, m in ipairs(ORDER) do
        if L.ModUsed(draft, m) then
            local full = PREFIX[m] .. key
            local normal = GetBindingAction(full) or ""
            local active = GetBindingAction(full, true) or ""
            if active ~= "" then
                list[#list + 1] = { key = full, label = Label(active), locked = active ~= normal }
            end
        end
    end
    return list
end

-- Windows släpper Shift när man trycker på siffrorna (och kommat) på numpaden,
-- så Shift+numpad når aldrig ett makro. Det syns inte bland bindningarna.
function T.ShiftLost(draft, key)
    if IsMacClient and IsMacClient() then return false end
    if not (key:find("^NUMPAD%d$") or key == "NUMPADDECIMAL") then return false end
    return L.ModUsed(draft, "shift") or L.ModUsed(draft, "shiftctrl") or L.ModUsed(draft, "shiftalt")
end

function T.Free(list)
    if InCombatLockdown() then return false end
    for _, c in ipairs(list) do
        if not c.locked then SetBinding(c.key) end
    end
    SaveBindings(GetCurrentBindingSet())
    return true
end

local IGNORE = {
    LSHIFT = true, RSHIFT = true, LCTRL = true, RCTRL = true, LALT = true, RALT = true,
    LMETA = true, RMETA = true, UNKNOWN = true, ESCAPE = true,
}
function T.IsRealKey(key) return not IGNORE[key] end

-- Är en använd modifier också spelets självkast-tangent?
function T.SelfCastClash(draft)
    local key = GetModifiedClick and GetModifiedClick("SELFCAST")
    if not key or key == "NONE" then return nil end
    for _, m in ipairs({ "shift", "ctrl", "alt" }) do
        local a = L.FirstRow(draft, { m })
        if key:lower():find(m, 1, true) and a and (a.kind == "spell" or a.kind == "seq") and a.helpful
            and (a.target or "std") == "std" then
            return m
        end
    end
end

-- MacroToolbox: sparar och hittar makron
--
-- Spelet sorterar om makron efter namn, så index går inte att spara. Varje utkast
-- minns i stället namn och text från senaste sparningen (draft.saved).

local ADDON, ns = ...
local L = ns.Logik
local M = {}
ns.Makron = M

local ACC = Constants.MacroConsts.MAX_ACCOUNT_MACROS
local CHAR = Constants.MacroConsts.MAX_CHARACTER_MACROS

local function Store(perChar)
    return perChar and ns.charDb.drafts or ns.db.drafts
end

local function Clean(s) return ((s or ""):gsub("%s+$", "")) end

local function Range(perChar)
    local nAcc, nChar = GetNumMacros()
    if perChar then return ACC + 1, ACC + nChar end
    return 1, nAcc
end

-- Index för ett makro. Finns flera med samma namn vinner det med samma text.
function M.Find(name, perChar, body)
    local first, last = Range(perChar)
    local byName
    for i = first, last do
        local n, _, b = GetMacroInfo(i)
        if n == name then
            if body and Clean(b) == Clean(body) then return i end
            byName = byName or i
        end
    end
    return byName
end

function M.IndexOf(draft)
    local s = draft.saved
    return s and M.Find(s.name, s.perChar, s.body) or nil
end

function M.All()
    local list = {}
    for _, perChar in ipairs({ true, false }) do
        for i, d in ipairs(Store(perChar)) do
            local index = M.IndexOf(d)
            local _, icon = nil, nil
            if index then _, icon = GetMacroInfo(index) end
            list[#list + 1] = {
                kind = "macro", draft = d, pos = i, perChar = perChar, index = index,
                name = d.saved.name, icon = icon or L.AUTO_ICON,
                sub = not index and "missing in game" or (perChar and "character" or "account"),
            }
        end
    end
    return list
end

local function Remember(draft, old)
    -- Ta bort det gamla utkastet, även om makrot bytt namn eller plats
    for _, perChar in ipairs({ true, false }) do
        local store = Store(perChar)
        for i = #store, 1, -1 do
            local s = store[i].saved
            if (old and s.name == old.name and s.perChar == old.perChar)
                or (s.name == draft.saved.name and s.perChar == draft.saved.perChar) then
                table.remove(store, i)
            end
        end
    end
    table.insert(Store(draft.perChar), L.Copy(draft))
end

-- Sparar utkastet som makro.
-- Returnerar index, eller nil + orsak ("exists" = namnet är upptaget, force skriver över)
function M.Save(draft, force)
    if InCombatLockdown() then return nil, "Macros can't be saved in combat." end
    if L.IsEmpty(draft) then return nil, "Add at least one spell or item first." end
    local body, fits = L.Compile(draft)
    if not fits then return nil, ("The macro is too long (%d of %d characters)."):format(#body, L.MAX) end

    -- Makrofönstret sparar sin egen text när det stängs, så stäng det innan index ändras
    if MacroFrame and MacroFrame:IsShown() then HideUIPanel(MacroFrame) end

    local name, icon = L.NameFor(draft), L.IconFor(draft, body)
    local old = draft.saved
    local index = M.IndexOf(draft)
    local other = M.Find(name, draft.perChar)
    local sameScope = old and old.perChar == draft.perChar
    if other and other ~= index and not force then return nil, "exists", name end

    if index and sameScope then
        index = EditMacro(index, name, icon, body)
    elseif other then
        index = EditMacro(other, name, icon, body)
    else
        local nAcc, nChar = GetNumMacros()
        if draft.perChar and nChar >= CHAR then return nil, "You already have the maximum number of character macros (" .. CHAR .. ")." end
        if not draft.perChar and nAcc >= ACC then return nil, "You already have the maximum number of account macros (" .. ACC .. ")." end
        index = CreateMacro(name, icon, body, draft.perChar)
    end
    if not index then return nil, "The game refused to create the macro." end

    draft.name = name
    draft.saved = { name = name, perChar = draft.perChar, body = body, forms = L.FormSignature(draft) }
    -- Bytte det mellan konto och karaktär finns det gamla kvar: då är det ett eget makro
    Remember(draft, sameScope and old or nil)
    return M.IndexOf(draft) or index
end

function M.Delete(entry)
    if InCombatLockdown() then return false, "Macros can't be deleted in combat." end
    if MacroFrame and MacroFrame:IsShown() then HideUIPanel(MacroFrame) end
    local index = M.IndexOf(entry.draft)
    if index then DeleteMacro(index) end
    local store = Store(entry.perChar)
    for i = #store, 1, -1 do
        if store[i] == entry.draft then table.remove(store, i) end
    end
    return true
end

-- Formernas nummer ändras när man lär sig en ny form. Då skrivs de makron om som
-- byggdes med de gamla numren. Makron som ändrats utanför addonen lämnas ifred.
function M.SyncForms()
    if InCombatLockdown() or (MacroFrame and MacroFrame:IsShown()) then return end
    for _, perChar in ipairs({ true, false }) do
        for _, d in ipairs(Store(perChar)) do
            local forms = d.saved.forms and L.FormSignature(d)
            local index = forms and forms ~= d.saved.forms and M.IndexOf(d)
            if index and Clean(select(3, GetMacroInfo(index))) == Clean(d.saved.body) then
                local body, fits = L.Compile(d)
                if fits then
                    EditMacro(index, d.saved.name, L.IconFor(d, body), body)
                    d.saved.body, d.saved.forms = body, forms
                    print(ns.TITLE .. ": updated \"" .. d.saved.name .. "\" because your forms or stances have changed.")
                end
            end
        end
    end
end

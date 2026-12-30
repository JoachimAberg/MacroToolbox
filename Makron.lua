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

-- Alla makron i spelet, karaktärens först. draft finns om makrot är sparat härifrån
-- och ser likadant ut i spelet. Sist i varje grupp: utkast vars makro är borttaget.
function M.All()
    local list = {}
    for _, perChar in ipairs({ true, false }) do
        local where = perChar and "character" or "account"
        local seen = {}
        local first, last = Range(perChar)
        for i = first, last do
            local name, icon, body = GetMacroInfo(i)
            if name then
                local draft, changed
                for _, d in ipairs(Store(perChar)) do
                    if d.saved.name == name then
                        seen[d] = true
                        if Clean(d.saved.body) == Clean(body) then draft = draft or d else changed = true end
                    end
                end
                list[#list + 1] = {
                    kind = "macro", perChar = perChar, index = i, name = name, body = body or "",
                    icon = icon or L.AUTO_ICON, draft = draft,
                    sub = where .. (draft and "" or changed and ", changed in the game" or ", not imported"),
                }
            end
        end
        for _, d in ipairs(Store(perChar)) do
            if not seen[d] then
                list[#list + 1] = {
                    kind = "macro", perChar = perChar, name = d.saved.name, body = d.saved.body,
                    icon = L.AUTO_ICON, draft = d, sub = where .. ", missing in game",
                }
            end
        end
    end
    return list
end

-- Antal och max: karaktär, konto
function M.Counts()
    local nAcc, nChar = GetNumMacros()
    return nChar, CHAR, nAcc, ACC
end

-- Gör ett utkast av ett makro som inte är sparat härifrån. Inget ändras i spelet
-- förrän man trycker på Update. Returnerar utkast och en text att visa.
function M.Import(entry)
    local draft, text = L.Parse(entry.body, ns.Data.Lookup())
    local note
    if draft then
        note = L.SameText(entry.body, text) and "Imported. Nothing changes until you press Update."
            or "Imported, but written a little differently. Check the text before you press Update."
    else
        draft = L.NewDraft()
        draft.raw, draft.why = entry.body, text
    end
    draft.name, draft.perChar = entry.name, entry.perChar
    draft.saved = { name = entry.name, perChar = entry.perChar, body = entry.body }
    draft.keepIcon = true -- spelet säger inte om ikonen är vald eller automatisk
    return draft, note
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
    if draft.keepIcon and not draft.icon and index then
        -- nil = rör inte ikonen. En kopia får den ikon som syns nu.
        icon = not sameScope and not body:lower():find("^#showtooltip") and select(2, GetMacroInfo(index)) or icon
        if sameScope then icon = nil end
    end
    -- Två makron i spelet kan heta likadant. Det är bara en krock om namnet är nytt.
    local mine = index and sameScope and name == old.name
    if other and other ~= index and not mine and not force then return nil, "exists", name end

    if index and sameScope then
        index = EditMacro(index, name, icon, body)
    elseif other then
        index = EditMacro(other, name, icon or L.IconFor(draft, body), body)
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
    local index = M.Find(entry.name, entry.perChar, entry.body)
    if index and Clean(select(3, GetMacroInfo(index))) == Clean(entry.body) then DeleteMacro(index) end
    local store = Store(entry.perChar)
    for i = #store, 1, -1 do
        -- Även ett gammalt utkast till ett makro som ändrats i spelet
        if store[i] == entry.draft or (store[i].saved.name == entry.name and not M.Find(entry.name, entry.perChar)) then
            table.remove(store, i)
        end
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
                    EditMacro(index, d.saved.name, not d.keepIcon and L.IconFor(d, body) or d.icon, body)
                    d.saved.body, d.saved.forms = body, forms
                    print(ns.TITLE .. ": updated \"" .. d.saved.name .. "\" because your forms or stances have changed.")
                end
            end
        end
    end
end

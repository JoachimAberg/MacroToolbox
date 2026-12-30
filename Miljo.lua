-- MacroToolbox: miljö (dev eller skarp version)
--
-- Laddas först av alla filer. Avgör utifrån mappnamnet om det är dev-versionen
-- (MacroToolbox_dev) eller den riktiga (MacroToolbox), så att båda kan vara
-- installerade samtidigt utan att krocka:
--   * egna SavedVariables      (MacroToolboxDevDB / MacroToolboxDevCharDB)
--   * egna namn på fönster och dialogrutor
--   * egna slash-kommandon     (/mtbdev, /mtd)
--
-- Själva makrona ligger i spelet och delas av båda versionerna.
--
-- Namnen här måste stämma med .toc-filen (SavedVariables, AddonCompartmentFunc).
-- Byggskripten skriver om .toc-filen till den riktiga versionens namn.

local ADDON, ns = ...

ns.IS_DEV = ADDON ~= "MacroToolbox"
ns.NAME = ns.IS_DEV and "MacroToolboxDev" or "MacroToolbox"
ns.TITLE = ns.IS_DEV and "Macro Toolbox |cffff8800[DEV]|r" or "Macro Toolbox"

ns.SV_DB = ns.NAME .. "DB"
ns.SV_CHAR = ns.NAME .. "CharDB"

ns.KEY = ns.NAME:upper() -- för slash-kommandon och dialogrutor
ns.SLASH_COMMANDS = ns.IS_DEV and { "/mtbdev", "/mtd" } or { "/mtb", "/macrotoolbox", "/makro" }

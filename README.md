# MacroToolbox

Bygg makron i WoW Forever utan att skriva dem själv. Öppna med `/mtb`, `/makro`,
knappen "Toolbox" i makrofönstret eller addon-menyn vid minimappen.

## Så funkar det

1. **Keybind**: en rad per modifier. Dra in en förmåga från spellbook, ett föremål
   från väskan, eller klicka på raden och välj i listan till vänster. Raden som
   gäller lyser grönt när du håller ner modifiern.
2. **Sequence**: flera steg på samma modifier (`/castsequence`). Varje tryck tar nästa steg.
   Dra steg till varandra för att byta ordning, högerklicka för att ta bort.
3. **Gear**: välj modifier och lägg in det som ska bytas, eller ett sparat set.
4. **Create macro**, och dra sedan ikonen till en action bar.

- En modifier som används gör bara det du lagt på den. Standardraden följer inte med.
- "Always first" används före raderna, t.ex. en trinket.
- "Check key" ser om t.ex. Shift+1 redan är bunden till något annat.
- Blir makrot över 255 tecken kortas det automatiskt (`item:ID` i stället för namn).
- Bara makron som sparats härifrån går att öppna igen. Ändringar som gjorts i
  spelets makrofönster skrivs över när du trycker på Update.

## Filer

| Fil | Innehåll |
|---|---|
| `Logik.lua` | Utkast till makrotext. Inga WoW-anrop. |
| `Data.lua` | Förmågor, föremål, platser och det som hålls med muspekaren. |
| `Makron.lua` | Skapar, uppdaterar, hittar och tar bort makron. |
| `Tangent.lua` | Krockar mellan modifiers och andra bindningar. |
| `UI.lua` | Fönstret. |
| `Start.lua` | SavedVariables, kommandon, knappen i makrofönstret. |
# MacroToolbox

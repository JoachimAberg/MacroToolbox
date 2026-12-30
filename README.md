# MacroToolbox

Bygg makron i WoW Forever utan att skriva dem själv. Öppna med `/mtb`, `/makro`,
knappen vid minimappen, "Toolbox" i makrofönstret eller addon-menyn.
Dra minimapknappen för att flytta den. `/mtb minimap` döljer eller visar den.

## Så funkar det

1. **Keybind**: en rad per modifier. Dra in en förmåga från spellbook, ett föremål
   från väskan, eller klicka på raden och välj i listan till vänster. Raden som
   gäller lyser grönt när du håller ner modifiern.
2. **Sequence**: flera steg på samma modifier (`/castsequence`). Varje tryck tar nästa steg.
   Dra steg till varandra för att byta ordning, högerklicka för att ta bort.
3. **Gear**: välj modifier och lägg in det som ska bytas, eller ett sparat set.
4. **Create macro**, och dra sedan ikonen till en action bar.

- En modifier som används gör bara det du lagt på den. Standardraden följer inte med.
- **Former och stances:** välj form ovanför raderna för att ge den egna rader. Tomma rader
  använder "Any". Numren i makrot (`form:1`) räknas ut automatiskt och uppdateras när du
  lär dig en ny form. Gäller inte fliken Gear.
- "Always first" används före raderna, t.ex. en trinket.
- "Check key" ser om t.ex. Shift+1 redan är bunden till något annat.
- Blir makrot över 255 tecken kortas det automatiskt (`item:ID` i stället för namn).
- **Macros** visar alla makron, både kontots och karaktärens. Klicka på ett för att
  importera det. Inget ändras i spelet förrän du trycker på Update. Makron som inte går
  att visa som rader (t.ex. `/run` eller `[combat]`) öppnas som redigerbar text.

## Filer

| Fil | Innehåll |
|---|---|
| `Miljo.lua` | Dev eller riktig version, utifrån mappnamnet. |
| `Logik.lua` | Utkast till makrotext. Inga WoW-anrop. |
| `Tolka.lua` | Färdig makrotext till utkast, vid import. Inga WoW-anrop. |
| `Data.lua` | Förmågor, föremål, platser och det som hålls med muspekaren. |
| `Makron.lua` | Skapar, uppdaterar, hittar och tar bort makron. |
| `Tangent.lua` | Krockar mellan modifiers och andra bindningar. |
| `UI.lua` | Fönstret. |
| `Minimap.lua` | Knappen vid minimappen. |
| `Start.lua` | SavedVariables, kommandon, knappen i makrofönstret. |

## Installation

1. Hämta `MacroToolbox-<version>.zip` under [Releases](https://github.com/JoachimAberg/MacroToolbox/releases).
2. Packa upp den i `World of Warcraft\_forever_\Interface\AddOns\`, så att det blir en mapp som heter `MacroToolbox`.
3. Starta spelet och skriv `/mtb`.

## Dev-versionen

Repot är dev-versionen och ska ligga i `Interface\AddOns\MacroToolbox_dev`:

```
git clone https://github.com/JoachimAberg/MacroToolbox.git MacroToolbox_dev
```

Den kan vara installerad samtidigt som den riktiga:

| | Dev | Riktig |
|---|---|---|
| Titel i addonlistan | Macro Toolbox [DEV] | Macro Toolbox |
| Kommando | `/mtbdev`, `/mtd` | `/mtb`, `/macrotoolbox`, `/makro` |
| SavedVariables | `MacroToolboxDevDB`, `MacroToolboxDevCharDB` | `MacroToolboxDB`, `MacroToolboxCharDB` |

Koden är densamma, bara `.toc`-filen skiljer. `Miljo.lua` känner av mappnamnet.
Själva makrona ligger i spelet och delas av båda versionerna.

## Bygga och släppa

GitHub bygger zip-filen automatiskt (`.github/workflows/build.yml`). En tagg som
`v0.2.0` blir en Release med zip-filen.

1. Höj `## Version:` i `MacroToolbox_dev.toc`.
2. Lägg till ett avsnitt för versionen överst i `CHANGELOG.md`, på engelska (`## 0.2.1`).
   Det blir texten på releasen, och den går att klistra in på CurseForge.
3. Committa och tagga med samma version (annars stoppas bygget):
   ```
   git add -A
   git commit -m "Version 0.2.1"
   git tag v0.2.1
   git push
   git push origin v0.2.1
   ```

Varje push till `main` byggs också. Den zip-filen ligger under
*Actions → körningen → Artifacts*. Bygget kan även startas för hand under
*Actions → Bygg → Run workflow*.

Lokalt: `build.bat` (Windows) eller `./build.sh` (Linux, macOS, Git Bash).
Zip-filen hamnar i `dist/`. Med `-Install` / `--install` installeras den dessutom i
`..\MacroToolbox` och ersätter det som ligger där.

Nya filer måste läggas till i `MacroToolbox_dev.toc`, annars kommer de inte med.
Bilder och ljud (`.tga`, `.blp`, `.ogg`, `.mp3`) och `LICENSE` tas med ändå.

## Licens

MIT, se [`LICENSE`](LICENSE).

#!/usr/bin/env bash
# Bygger en release-zip av MacroToolbox (Linux, macOS, Git Bash på Windows).
#
#   ./build.sh   -> dist/MacroToolbox-<version>.zip
#
# Tar .toc-filen och filerna som står i den (plus bilder och ljud) och packar
# allt under MacroToolbox/ i zip-filen. Gör samma sak som build.ps1.
#
# Packar med det första som finns av: zip, python3/python, PowerShell.

set -euo pipefail

NAME=MacroToolbox
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

for arg in "$@"; do
    case "$arg" in
        -h|--help) sed -n '2,9p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) echo "Okänt argument: $arg" >&2; exit 1 ;;
    esac
done

die() { echo "Fel: $*" >&2; exit 1; }

# --- Läs .toc --------------------------------------------------------------
shopt -s nullglob
tocs=("$ROOT"/*.toc)
shopt -u nullglob
[ "${#tocs[@]}" -eq 1 ] || die "hittade ${#tocs[@]} .toc-filer i $ROOT, väntade exakt en."
TOC="${tocs[0]}"

# Läs raderna utan eventuella CR (filen kan ha Windows-radslut)
mapfile -t lines < <(sed 's/\r$//' "$TOC")

version=""
for l in "${lines[@]}"; do
    if [[ "$l" =~ ^\#\#[[:space:]]*Version:[[:space:]]*(.*)$ ]]; then
        version="${BASH_REMATCH[1]}"
        version="${version%"${version##*[![:space:]]}"}"
        break
    fi
done
[ -n "$version" ] || die 'ingen "## Version:" i .toc-filen.'

# Filerna som addonen laddar (rader som inte är tomma eller kommentarer)
files=()
for l in "${lines[@]}"; do
    f="${l#"${l%%[![:space:]]*}"}"
    f="${f%"${f##*[![:space:]]}"}"
    [ -z "$f" ] && continue
    [[ "$f" == \#* ]] && continue
    files+=("${f//\\//}")
done

# Bilder och ljud som inte står i .toc men refereras från koden
while IFS= read -r -d '' m; do
    rel="${m#"$ROOT"/}"
    skip=0
    for f in "${files[@]}"; do [ "$f" = "$rel" ] && skip=1 && break; done
    [ $skip -eq 0 ] && files+=("$rel")
done < <(find "$ROOT" \( -path "$ROOT/.git" -o -path "$ROOT/dist" \) -prune -o \
    -type f \( -iname '*.tga' -o -iname '*.blp' -o -iname '*.ogg' -o -iname '*.mp3' \) -print0)

for f in "${files[@]}"; do
    [ -f "$ROOT/$f" ] || die "filen '$f' står i .toc men finns inte."
done

# --- Bygg upp mappen som ska packas ----------------------------------------
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
mkdir -p "$STAGE/$NAME"
printf '%s\n' "${lines[@]}" > "$STAGE/$NAME/$NAME.toc"
for f in "${files[@]}"; do
    mkdir -p "$STAGE/$NAME/$(dirname "$f")"
    cp "$ROOT/$f" "$STAGE/$NAME/$f"
done

# --- Packa zip -------------------------------------------------------------
mkdir -p "$ROOT/dist"
ZIP="$ROOT/dist/$NAME-$version.zip"
rm -f "$ZIP"

have_python() {
    for py in python3 python; do
        # "python3" på Windows kan vara Microsoft Stores tomma stubbe, så provkör den
        if command -v "$py" >/dev/null 2>&1 && "$py" -c 'import zipfile' >/dev/null 2>&1; then
            PY="$py"; return 0
        fi
    done
    return 1
}

to_native() { # Windows-sökväg för PowerShell/Python när vi kör i Git Bash
    if command -v cygpath >/dev/null 2>&1; then cygpath -w "$1"; else printf '%s' "$1"; fi
}

if command -v zip >/dev/null 2>&1; then
    (cd "$STAGE" && zip -rqX "$ZIP" "$NAME")
elif have_python; then
    "$PY" - "$(to_native "$STAGE")" "$(to_native "$ZIP")" "$NAME" <<'PY'
import os, sys, zipfile
stage, out, name = sys.argv[1:4]
with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as z:
    for dirpath, _, filenames in os.walk(os.path.join(stage, name)):
        for fn in sorted(filenames):
            full = os.path.join(dirpath, fn)
            z.write(full, os.path.relpath(full, stage).replace(os.sep, "/"))
PY
elif command -v powershell.exe >/dev/null 2>&1 || command -v pwsh >/dev/null 2>&1; then
    PS="$(command -v pwsh || command -v powershell.exe)"
    "$PS" -NoProfile -Command "
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        [IO.Compression.ZipFile]::CreateFromDirectory('$(to_native "$STAGE/$NAME")', '$(to_native "$ZIP")', 'Optimal', \$true)"
else
    die "hittar varken zip, python eller PowerShell att packa med."
fi

echo "Byggde $ZIP"
echo "  version $version, $(( ${#files[@]} + 1 )) filer"

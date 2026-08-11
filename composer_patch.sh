#!/bin/bash
#
# composer_patch.sh — generuje composer patch z różnicy między dwoma plikami PHP.
#
# Skrypt porównuje oryginalny plik z vendor z jego zmodyfikowaną wersją,
# tworzy plik .patch w formacie zgodnym z cweagans/composer-patches
# i podaje gotowy wpis do wklejenia w composer.json.
#
# ──────────────────────────────────────────────────────────────
# UŻYCIE (uruchamiać z głównego katalogu projektu Magento):
#
#   ../inne_skrypty/composer_patch/inne_skrypty/composer_patch.sh.sh <fileOrg> <fileMod> <nazwa.patch>
#
#   fileOrg     - ścieżka do oryginalnego pliku z vendor/ (niezmienionego)
#   fileMod     - ścieżka do zmodyfikowanej wersji pliku
#   nazwa.patch - nazwa pliku wynikowego (tylko nazwa, bez ścieżki)
#
# ──────────────────────────────────────────────────────────────
# PRZYKŁAD:
#
#   Krok 1. Skopiuj oryginalny plik i wprowadź zmiany:
#             cp vendor/geissweb/module-euvat/Validator/Vies.php \
#                vendor/geissweb/module-euvat/Validator/ViesMod.php
#             # ... edytuj ViesMod.php ...
#
#   Krok 2. Wygeneruj patch:
#             ../inne_skrypty/composer_patch/composer_patch.sh.sh \
#                 vendor/geissweb/module-euvat/Validator/Vies.php \
#                 vendor/geissweb/module-euvat/Validator/ViesMod.php \
#                 fix-vat.patch
#
#   Lub w jednej linii:
#             ../inne_skrypty/composer_patch/composer_patch.sh.sh vendor/geissweb/module-euvat/Validator/Vies.php vendor/geissweb/module-euvat/Validator/ViesMod.php test.patch
#
#   Krok 3. Skrypt wyświetli ścieżkę bezwzględną pliku, gotowy wpis do composer.json
#           i automatycznie dopisze go do sekcji extra.patches w composer.json projektu:
#             "patch": "/bezwzględna/ścieżka/do/patches/composer/geissweb/euvat/fix-vat.patch"
#
#             add to composer.json "geissweb/module-euvat": {
#                 "": "patches/composer/geissweb/euvat/fix-vat.patch"
#             }
#
# ──────────────────────────────────────────────────────────────
# FOLDER DOCELOWY:
#
#   Budowany automatycznie z pola "name" w composer.json modułu.
#   Dla "name": "geissweb/module-euvat" patch trafi do:
#     patches/composer/geissweb/euvat/fix-vat.patch
#   (prefiks "module-" jest usuwany z drugiego członu nazwy)
# ──────────────────────────────────────────────────────────────

PATCHES_BASE="patches/composer"

set -euo pipefail

if [ "$#" -ne 3 ]; then
    echo "Użycie: $0 <fileOrg> <fileMod> <nazwa.patch>"
    echo ""
    echo "Przykład:"
    echo "  $0 vendor/geissweb/module-euvat/Validator/Vies.php \\"
    echo "     vendor/geissweb/module-euvat/Validator/ViesMod.php \\"
    echo "     fix-vat.patch"
    echo ""
    echo "Szczegóły: patrz komentarz na górze pliku."
    exit 1
fi

FILE_ORG="$1"
FILE_MOD="$2"
PATCH_NAME="$3"

if [ ! -f "$FILE_ORG" ]; then
    echo "Error: fileOrg '$FILE_ORG' not found"
    exit 1
fi

if [ ! -f "$FILE_MOD" ]; then
    echo "Error: fileMod '$FILE_MOD' not found"
    exit 1
fi

# Extract package name from vendor module's composer.json
PKG_ROOT=$(echo "$FILE_ORG" | sed 's|\(.*vendor/[^/]*/[^/]*\)/.*|\1|')
PKG_COMPOSER="${PKG_ROOT}/composer.json"

if [ ! -f "$PKG_COMPOSER" ]; then
    echo "Error: nie znaleziono '${PKG_COMPOSER}'"
    exit 1
fi

PKG_NAME=$(python3 -c "import json; print(json.load(open('${PKG_COMPOSER}'))['name'])")

# Build patch folder from name: "geissweb/module-euvat" -> "geissweb/euvat"
PKG_VENDOR=$(echo "$PKG_NAME" | cut -d'/' -f1)
PKG_MODULE=$(echo "$PKG_NAME" | cut -d'/' -f2 | sed 's/^module-//')
PATCH_FILE="${PATCHES_BASE}/${PKG_VENDOR}/${PKG_MODULE}/${PATCH_NAME}"

# Get file modification timestamps
if stat -f "%Sm" /dev/null &>/dev/null; then
    # macOS
    TS_ORG=$(stat -f "%Sm" -t "%Y-%m-%d %H:%M:%S" "$FILE_ORG")
    TS_MOD=$(stat -f "%Sm" -t "%Y-%m-%d %H:%M:%S" "$FILE_MOD")
else
    # Linux
    TS_ORG=$(stat -c "%y" "$FILE_ORG" | sed 's/\.[0-9]* .*//')
    TS_MOD=$(stat -c "%y" "$FILE_MOD" | sed 's/\.[0-9]* .*//')
fi

# Strip leading slash for use in patch headers
FILE_PATH="${FILE_ORG#/}"

mkdir -p "$(dirname "$PATCH_FILE")"

# Generate raw diff (exit code 1 = files differ = normal, 0 = identical, 2 = error)
diff -u "$FILE_ORG" "$FILE_MOD" > "$PATCH_FILE" || {
    code=$?
    if [ "$code" -ne 1 ]; then
        echo "Error: diff failed with exit code $code"
        exit "$code"
    fi
}

if [ ! -s "$PATCH_FILE" ]; then
    echo "Files are identical, no patch generated"
    rm -f "$PATCH_FILE"
    exit 0
fi

# Replace the first two lines (--- / +++) with git-style header
TEMP=$(mktemp)
tail -n +3 "$PATCH_FILE" > "$TEMP"

{
    printf '%s\n' "diff --git a/${FILE_PATH} b/${FILE_PATH}"
    printf '%s\n' "--- a/${FILE_PATH}"$'\t'"${TS_ORG}"
    printf '%s\n' "+++ b/${FILE_PATH}"$'\t'"${TS_MOD}"
    cat "$TEMP"
} > "$PATCH_FILE"

rm "$TEMP"

echo ""
echo "\"patch\": \"$(realpath "$PATCH_FILE")\""
echo ""
echo "add to composer.json \"${PKG_NAME}\": {"
echo "    \"\": \"${PATCH_FILE}\""
echo "}"

# Add entry to project's composer.json
if [ -f "composer.json" ]; then
    _PKG="$PKG_NAME" _PATCH="$PATCH_FILE" python3 - <<'PYEOF'
import json, os, sys

pkg   = os.environ['_PKG']
patch = os.environ['_PATCH']

with open('composer.json', 'r', encoding='utf-8') as f:
    data = json.load(f)

data.setdefault('extra', {})
data['extra'].setdefault('patches', {})
data['extra']['patches'].setdefault(pkg, {})[''] = patch

with open('composer.json', 'w', encoding='utf-8') as f:
    json.dump(data, f, indent=4, ensure_ascii=False)
    f.write('\n')

print(f"\nZaktualizowano composer.json — dodano wpis dla {pkg}.")
PYEOF
else
    echo ""
    echo "Uwaga: brak composer.json w bieżącym katalogu, pominięto aktualizację."
fi

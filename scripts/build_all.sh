#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"

bash "$SCRIPT_DIR/build_tweak.sh"
echo ""
bash "$SCRIPT_DIR/build_diagnostic_ipa.sh"

echo ""
echo "=================================================================="
echo " SUKCES! Wygenerowano niezależne artefakty ARM64 dla LiveContainer:"
echo "  1) Tweak (.dylib):        $ROOT_DIR/dist/PrivacyToolkit.dylib"
echo "  2) Diagnostyka (.ipa):    $ROOT_DIR/dist/PrivacyDiagnostic.ipa"
echo "=================================================================="

if command -v otool >/dev/null 2>&1; then
    echo ""
    echo "--- Weryfikacja zależności Mach-O (brak jailbreakowego CydiaSubstrate!) ---"
    otool -L "$ROOT_DIR/dist/PrivacyToolkit.dylib"
fi

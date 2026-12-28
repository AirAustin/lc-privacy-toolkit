#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DIST_DIR="$ROOT_DIR/dist"
OUT_DYLIB="$DIST_DIR/PrivacyToolkit.dylib"

mkdir -p "$DIST_DIR"

echo "=== [1/2] Kompilacja Tweaka: PrivacyToolkit.dylib (ARM64 / iOS 15.0+) ==="

if command -v xcrun >/dev/null 2>&1 && xcrun --sdk iphoneos --show-sdk-path >/dev/null 2>&1; then
    SDK_PATH="$(xcrun --sdk iphoneos --show-sdk-path)"
    CLANG_BIN="$(xcrun --sdk iphoneos --find clang)"

    echo "-> Wykryto Apple iPhoneOS SDK: $SDK_PATH"
    "$CLANG_BIN" \
        -arch arm64 \
        -dynamiclib \
        -isysroot "$SDK_PATH" \
        -miphoneos-version-min=15.0 \
        -fobjc-arc \
        -O2 \
        -Wall -Wextra -Wno-deprecated-declarations -Wno-unused-parameter \
        -install_name "@rpath/PrivacyToolkit.dylib" \
        -I"$ROOT_DIR/Tweak/Sources" \
        "$ROOT_DIR/Tweak/Sources/PTConfig.m" \
        "$ROOT_DIR/Tweak/Sources/PTHookEngine.c" \
        "$ROOT_DIR/Tweak/Sources/PTHookEngineObjC.m" \
        "$ROOT_DIR/Tweak/Sources/PTHooks_DeviceAndOS.m" \
        "$ROOT_DIR/Tweak/Sources/PTHooks_ScreenAndUI.m" \
        "$ROOT_DIR/Tweak/Sources/PTHooks_LocaleAndTime.m" \
        "$ROOT_DIR/Tweak/Sources/PTHooks_IdentifiersAndTel.m" \
        "$ROOT_DIR/Tweak/Sources/PTHooks_NetworkAndStealth.m" \
        "$ROOT_DIR/Tweak/Sources/PTIsolation_Storage.m" \
        "$ROOT_DIR/Tweak/Sources/PTIsolation_NetworkAndWeb.m" \
        "$ROOT_DIR/Tweak/Sources/PTIsolation_SDKAndPasteboard.m" \
        "$ROOT_DIR/Tweak/Sources/PTAppearance.m" \
        "$ROOT_DIR/Tweak/Sources/PTUIWindow.m" \
        "$ROOT_DIR/Tweak/Sources/PTSettingsViewController.m" \
        "$ROOT_DIR/Tweak/Sources/PTTweakEntry.m" \
        -framework Foundation \
        -framework UIKit \
        -framework CoreFoundation \
        -framework Security \
        -framework WebKit \
        -framework AuthenticationServices \
        -framework CFNetwork \
        -framework SystemConfiguration \
        -framework QuartzCore \
        -framework CoreGraphics \
        -framework UniformTypeIdentifiers \
        -weak_framework CoreTelephony \
        -weak_framework CoreMotion \
        -weak_framework CoreLocation \
        -weak_framework AdSupport \
        -weak_framework AppTrackingTransparency \
        -weak_framework LocalAuthentication \
        -weak_framework DeviceCheck \
        -weak_framework Metal \
        -weak_framework AVFoundation \
        -o "$OUT_DYLIB"

    if command -v ldid >/dev/null 2>&1; then
        ldid -S "$OUT_DYLIB"
    elif command -v codesign >/dev/null 2>&1; then
        codesign -f -s - "$OUT_DYLIB"
    fi

elif [[ -n "${THEOS:-}" ]]; then
    echo "-> Wykryto środowisko Theos ($THEOS). Budowanie przez Makefile..."
    make -C "$ROOT_DIR/Tweak" clean all FINALPACKAGE=1
    FOUND_DYLIB="$(find "$ROOT_DIR/Tweak/.theos/obj" -name "PrivacyToolkit.dylib" | head -n 1)"
    if [[ -z "$FOUND_DYLIB" ]]; then
        echo "BŁĄD: Nie znaleziono skompilowanego pliku PrivacyToolkit.dylib w .theos/obj" >&2
        exit 1
    fi
    cp "$FOUND_DYLIB" "$OUT_DYLIB"
else
    echo "BŁĄD: Wymagany jest pakiet Xcode Command Line Tools z iPhoneOS.sdk (xcrun) lub skonfigurowany THEOS (\$THEOS)." >&2
    exit 1
fi

echo "-> Gotowe: $OUT_DYLIB"
if command -v file >/dev/null 2>&1; then
    file "$OUT_DYLIB"
fi

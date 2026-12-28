#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DIST_DIR="$ROOT_DIR/dist"
BUILD_TMP="$ROOT_DIR/build/ipa_staging"
APP_BUNDLE="$BUILD_TMP/Payload/PrivacyDiagnostic.app"
OUT_IPA="$DIST_DIR/PrivacyDiagnostic.ipa"

mkdir -p "$DIST_DIR"
rm -rf "$BUILD_TMP"
mkdir -p "$APP_BUNDLE"

echo "=== [2/2] Kompilacja Aplikacji Diagnostycznej: PrivacyDiagnostic.ipa (ARM64 / iOS 15.0+) ==="

if command -v xcrun >/dev/null 2>&1 && xcrun --sdk iphoneos --show-sdk-path >/dev/null 2>&1; then
    SDK_PATH="$(xcrun --sdk iphoneos --show-sdk-path)"
    CLANG_BIN="$(xcrun --sdk iphoneos --find clang)"

    echo "-> Wykryto Apple iPhoneOS SDK: $SDK_PATH"
    "$CLANG_BIN" \
        -arch arm64 \
        -isysroot "$SDK_PATH" \
        -miphoneos-version-min=15.0 \
        -fobjc-arc \
        -O2 \
        -Wall -Wextra -Wno-deprecated-declarations -Wno-unused-parameter \
        -I"$ROOT_DIR/DiagnosticApp/Sources" \
        "$ROOT_DIR/DiagnosticApp/Sources/main.m" \
        "$ROOT_DIR/DiagnosticApp/Sources/PDAppDelegate.m" \
        "$ROOT_DIR/DiagnosticApp/Sources/PDAppearance.m" \
        "$ROOT_DIR/DiagnosticApp/Sources/PDSnapshotModel.m" \
        "$ROOT_DIR/DiagnosticApp/Sources/PDScreenDiagnostics.m" \
        "$ROOT_DIR/DiagnosticApp/Sources/PDConsistencyAuditor.m" \
        "$ROOT_DIR/DiagnosticApp/Sources/PDContainerComparator.m" \
        "$ROOT_DIR/DiagnosticApp/Sources/PDCollector_System.m" \
        "$ROOT_DIR/DiagnosticApp/Sources/PDCollector_LocaleUI.m" \
        "$ROOT_DIR/DiagnosticApp/Sources/PDCollector_IDsAndSensors.m" \
        "$ROOT_DIR/DiagnosticApp/Sources/PDIsolationMarkers.m" \
        "$ROOT_DIR/DiagnosticApp/Sources/PDCollector_Isolation.m" \
        "$ROOT_DIR/DiagnosticApp/Sources/PDDashboardViewController.m" \
        -framework Foundation \
        -framework UIKit \
        -framework CoreFoundation \
        -framework Security \
        -framework WebKit \
        -framework CFNetwork \
        -framework SystemConfiguration \
        -framework CoreGraphics \
        -framework QuartzCore \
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
        -o "$APP_BUNDLE/PrivacyDiagnostic"

    cp "$ROOT_DIR/DiagnosticApp/Info.plist" "$APP_BUNDLE/Info.plist"
    cp "$ROOT_DIR"/DiagnosticApp/Resources/AppIcon*@*.png "$APP_BUNDLE/"
    printf "APPL????" > "$APP_BUNDLE/PkgInfo"
    chmod +x "$APP_BUNDLE/PrivacyDiagnostic"

    if command -v ldid >/dev/null 2>&1; then
        ldid -S"$ROOT_DIR/DiagnosticApp/Entitlements.plist" "$APP_BUNDLE/PrivacyDiagnostic"
    elif command -v codesign >/dev/null 2>&1; then
        codesign --force --sign - --timestamp=none "$APP_BUNDLE"
    fi

    rm -f "$OUT_IPA"
    (cd "$BUILD_TMP" && zip -qry "$OUT_IPA" Payload)

elif [[ -n "${THEOS:-}" ]]; then
    echo "-> Wykryto środowisko Theos ($THEOS). Budowanie aplikacji przez Makefile..."
    make -C "$ROOT_DIR/DiagnosticApp" clean stage FINALPACKAGE=1
else
    echo "BŁĄD: Wymagany jest pakiet Xcode Command Line Tools z iPhoneOS.sdk (xcrun) lub skonfigurowany THEOS (\$THEOS)." >&2
    exit 1
fi

echo "-> Gotowe: $OUT_IPA"

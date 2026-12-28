TARGET := iphone:clang:latest:15.0
ARCHS := arm64
INSTALL_TARGET_PROCESSES := LiveContainer

include $(THEOS)/makefiles/common.mk

TWEAK_NAME := PrivacyToolkit

PrivacyToolkit_FILES := \
	Sources/PTConfig.m \
	Sources/PTHookEngine.c \
	Sources/PTHookEngineObjC.m \
	Sources/PTHooks_DeviceAndOS.m \
	Sources/PTHooks_ScreenAndUI.m \
	Sources/PTHooks_LocaleAndTime.m \
	Sources/PTHooks_IdentifiersAndTel.m \
	Sources/PTHooks_NetworkAndStealth.m \
	Sources/PTIsolation_Storage.m \
	Sources/PTIsolation_NetworkAndWeb.m \
	Sources/PTIsolation_SDKAndPasteboard.m \
	Sources/PTAppearance.m \
	Sources/PTUIWindow.m \
	Sources/PTSettingsViewController.m \
	Sources/PTTweakEntry.m

PrivacyToolkit_CFLAGS := -fobjc-arc -Wno-deprecated-declarations -ISources
# Nie linkujemy twardo CydiaSubstrate (/Library/Frameworks/...), ponieważ PrivacyToolkit
# posiada własny silnik ARM64 Mach-O GOT/Chained-Fixups + ObjC Swizzler działający w LiveContainer bez jailbreaka i bez JIT!
PrivacyToolkit_USE_SUBSTRATE := 0

PrivacyToolkit_FRAMEWORKS := \
	Foundation \
	UIKit \
	CoreFoundation \
	Security \
	WebKit \
	AuthenticationServices \
	CFNetwork \
	SystemConfiguration \
	QuartzCore \
	CoreGraphics \
	UniformTypeIdentifiers

PrivacyToolkit_WEAK_FRAMEWORKS := \
	CoreTelephony \
	CoreMotion \
	CoreLocation \
	AdSupport \
	AppTrackingTransparency \
	LocalAuthentication \
	DeviceCheck \
	Metal \
	AVFoundation

include $(THEOS_MAKE_PATH)/tweak.mk

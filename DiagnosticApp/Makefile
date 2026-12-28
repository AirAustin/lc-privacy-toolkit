TARGET := iphone:clang:latest:15.0
ARCHS := arm64

include $(THEOS)/makefiles/common.mk

APPLICATION_NAME := PrivacyDiagnostic
PrivacyDiagnostic_RESOURCE_FILES := Info.plist $(wildcard Resources/AppIcon*@*.png)

PrivacyDiagnostic_FILES := \
	Sources/main.m \
	Sources/PDAppDelegate.m \
	Sources/PDAppearance.m \
	Sources/PDSnapshotModel.m \
	Sources/PDScreenDiagnostics.m \
	Sources/PDConsistencyAuditor.m \
	Sources/PDContainerComparator.m \
	Sources/PDCollector_System.m \
	Sources/PDCollector_LocaleUI.m \
	Sources/PDCollector_IDsAndSensors.m \
	Sources/PDIsolationMarkers.m \
	Sources/PDCollector_Isolation.m \
	Sources/PDDashboardViewController.m

PrivacyDiagnostic_CFLAGS := -fobjc-arc -Wno-deprecated-declarations -ISources

PrivacyDiagnostic_FRAMEWORKS := \
	Foundation \
	UIKit \
	CoreFoundation \
	Security \
	WebKit \
	CFNetwork \
	SystemConfiguration \
	CoreGraphics \
	QuartzCore \
	UniformTypeIdentifiers

PrivacyDiagnostic_WEAK_FRAMEWORKS := \
	CoreTelephony \
	CoreMotion \
	CoreLocation \
	AdSupport \
	AppTrackingTransparency \
	LocalAuthentication \
	DeviceCheck \
	Metal \
	AVFoundation

include $(THEOS_MAKE_PATH)/application.mk

after-PrivacyDiagnostic-stage::
	@mkdir -p $(THEOS_STAGING_DIR)/Payload
	@cp -R $(THEOS_STAGING_DIR)/Applications/PrivacyDiagnostic.app $(THEOS_STAGING_DIR)/Payload/
	@mkdir -p ../dist
	@cd $(THEOS_STAGING_DIR) && zip -qry $(CURDIR)/../dist/PrivacyDiagnostic.ipa Payload
	@echo "[Theos] Wygenerowano ../dist/PrivacyDiagnostic.ipa (ARM64)"

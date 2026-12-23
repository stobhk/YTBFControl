ARCHS = arm64 arm64e
TARGET = iphone:clang:latest:16.5
PACKAGE_SCHEME ?= rootless
THEOS_PACKAGE_SCHEME = $(PACKAGE_SCHEME)

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = YTBFControl
YTBFControl_FILES = Tweak.xm Settings.x YTBFSettingsController.m YTBFPreferences.m
YTBFControl_FRAMEWORKS = UIKit AVFoundation
YTBFControl_CFLAGS = -fobjc-arc
YTBFControl_INSTALL_TARGET_PROCESSES = YouTube

include $(THEOS_MAKE_PATH)/tweak.mk

after-install::
	install.exec "killall -9 YouTube 2>/dev/null || true"

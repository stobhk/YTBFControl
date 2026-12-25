ARCHS = arm64 arm64e
TARGET = iphone:clang:latest:16.5
THEOS_PACKAGE_SCHEME ?= rootless

# 运行时代码里的版本号也从 control 读取，避免第二处硬编码
CONTROL_VERSION := $(shell awk -F': *' '/^Version:/ {print $$2; exit}' control)

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = YTBFControl
YTBFControl_FILES = Tweak.xm Settings.x YTBFSettingsController.m YTBFPreferences.m
YTBFControl_FRAMEWORKS = UIKit AVFoundation
YTBFControl_CFLAGS = -fobjc-arc -DYTBFCONTROL_VERSION='@"$(CONTROL_VERSION)"'
YTBFControl_INSTALL_TARGET_PROCESSES = YouTube

include $(THEOS_MAKE_PATH)/tweak.mk

after-install::
	install.exec "killall -9 YouTube 2>/dev/null || true"

# 版本号唯一来源是 control；打包前校验 prefs/Resources/Info.plist 与之一致，防止两处漂移
before-package::
	@control_version=$$(awk -F': *' '/^Version:/ {print $$2; exit}' control); \
	plist_version=$$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' prefs/Resources/Info.plist); \
	if [ "$$control_version" != "$$plist_version" ]; then \
		echo "版本号不一致：control=$${control_version} prefs/Resources/Info.plist=$${plist_version}" >&2; \
		exit 1; \
	fi

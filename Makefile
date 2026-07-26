THEOS_PACKAGE_SCHEME ?= rootless

ifeq ($(THEOS_PACKAGE_SCHEME),rootless)
TARGET := iphone:clang:latest:15.0
ARCHS = arm64 arm64e
else
TARGET := iphone:clang:latest:14.0
ARCHS = arm64 arm64e
endif

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = BTService

BTService_FILES = Tweak.xm
BTService_FRAMEWORKS = Foundation UIKit
BTService_LIBRARIES = z
BTService_CFLAGS = -fobjc-arc -Wno-error=deprecated-declarations -fvisibility=hidden -fvisibility-inlines-hidden
BTService_LDFLAGS = -Wl,-x -Wl,-S

include $(THEOS_MAKE_PATH)/tweak.mk

TARGET := iphone:clang:latest:14.0
ARCHS = arm64 arm64e
THEOS_PACKAGE_SCHEME ?= rootless

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = BTService

BTService_FILES = Tweak.xm
BTService_FRAMEWORKS = Foundation UIKit
BTService_LIBRARIES = z
BTService_CFLAGS = -fobjc-arc -Wno-error=deprecated-declarations -fvisibility=hidden -fvisibility-inlines-hidden
BTService_LDFLAGS = -Wl,-x -Wl,-S

include $(THEOS_MAKE_PATH)/tweak.mk

TARGET := iphone:clang:latest:14.0
ARCHS = arm64 arm64e
THEOS_PACKAGE_SCHEME ?= roothide

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = Ajie

Ajie_FILES = Tweak.xm
Ajie_FRAMEWORKS = Foundation UIKit
Ajie_LIBRARIES = z
Ajie_CFLAGS = -fobjc-arc -Wno-error=deprecated-declarations -Wno-unused-function

include $(THEOS_MAKE_PATH)/tweak.mk

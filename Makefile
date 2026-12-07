
# AmeLock – Makefile (rootless, iOS 16.x, arm64 / arm64e)

# Rootless séma – a common.mk előtt kell lennie!
THEOS_PACKAGE_SCHEME = rootless

# iOS 15.0+ deployment target, a legfrissebb telepített SDK-val
TARGET := iphone:clang:latest:15.0

# A12+ eszközök: arm64e, régebbiek (A11 és korábbi): arm64
ARCHS = arm64 arm64e

# A telepítés után respringeli a SpringBoardot
INSTALL_TARGET_PROCESSES = SpringBoard

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = AmeLock

AmeLock_FILES = Tweak.x
AmeLock_CFLAGS = -fobjc-arc -Wno-deprecated-declarations -Wno-unused-variable
AmeLock_FRAMEWORKS = UIKit QuartzCore CoreGraphics

include $(THEOS_MAKE_PATH)/tweak.mk
AmeLock_LDFLAGS += -Wl,-undefined,dynamic_lookup
AmeLock_FRAMEWORKS = UIKit QuartzCore

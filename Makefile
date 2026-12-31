TARGET := iphone:clang:latest:15.0
ARCHS = arm64
PACKAGE_VERSION = 0.2.0

include $(THEOS)/makefiles/common.mk

LIBRARY_NAME = OXClient
OXClient_FILES = \
    Sources/OXMain.m \
    Sources/XYZActivationViewController.m \
    Sources/DMGPanelController.m \
    Sources/IL2CPPBridge.m \
    Sources/XYZI2.m \
    Sources/XYZAdvanced.m \
    Sources/XYZFeaturesViewController.m \
    Sources/XYZItemTable.m \
    Sources/XYZConfigVault.m \
    Sources/XYZLicenseManager.m \
    Sources/XYZRequestFilter.m \
    Sources/XYZGlassUI.m
OXClient_CFLAGS = -fobjc-arc -ISources -include Sources/XYZObfuscate.h -DNDEBUG
OXClient_FRAMEWORKS = UIKit Foundation Security CoreGraphics QuartzCore
OXClient_INSTALL_PATH = /usr/lib

include $(THEOS_MAKE_PATH)/library.mk

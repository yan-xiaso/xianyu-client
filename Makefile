TARGET := iphone:clang:latest:15.0
ARCHS = arm64
PACKAGE_VERSION = 0.1.0

include $(THEOS)/makefiles/common.mk

LIBRARY_NAME = XianYuClient
XianYuClient_FILES = \
    Sources/XianYuMain.m \
    Sources/XYZActivationViewController.m \
    Sources/DMGPanelController.m \
    Sources/IL2CPPBridge.m \
    Sources/XYZItemTable.m \
    Sources/XYZLicenseManager.m
XianYuClient_CFLAGS = -fobjc-arc -ISources
XianYuClient_FRAMEWORKS = UIKit Foundation Security
XianYuClient_INSTALL_PATH = /usr/lib

include $(THEOS_MAKE_PATH)/library.mk

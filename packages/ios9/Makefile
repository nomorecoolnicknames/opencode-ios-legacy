ARCHS = armv7
ifeq ($(OC9_LEGACY_WEB),1)
TARGET = iphone:clang:10.3:6.0
APP = OpenCode6
else
TARGET = iphone:clang:10.3:9.0
APP = OpenCode9
endif
OC9_BUILD ?= $(CURDIR)/build
OC9_NET = $(abspath $(OC9_BUILD))/transport
THEOS_PACKAGE_DIR_NAME = packages
INSTALL_TARGET_PROCESSES = $(APP)

include $(THEOS)/makefiles/common.mk

APPLICATION_NAME = $(APP)
$(APP)_FILES = Sources/main.m Sources/OC9Agent.m Sources/OC9Network.m \
    Sources/OC9Workspace.m Sources/OC9Builder.m Sources/OC9Archive.c Sources/OC9Runtime.c \
    Vendor/QuickJS/quickjs.c Vendor/QuickJS/dtoa.c Vendor/QuickJS/libunicode.c Vendor/QuickJS/libregexp.c
$(APP)_FRAMEWORKS = UIKit Foundation Security CoreGraphics QuartzCore
$(APP)_LIBRARIES = z
# The legacy Theos SDK omits these Darwin libc exports for armv7. Only these
# functions listed here use dyld lookup. Clang emits memset_pattern16 when
# optimizing QuickJS. The iOS SDK declares it for iOS 3 and newer.
$(APP)_LDFLAGS = -Wl,-U,_memchr,-U,_memcmp,-U,_memcpy,-U,_memset,-U,_strchr,-U,_strcmp,-U,_memmove,-U,_strncmp,-U,_memset_pattern16
$(APP)_LDFLAGS += $(OC9_NET)/lib/libcurl.a $(OC9_NET)/lib/libmbedtls.a \
    $(OC9_NET)/lib/libmbedx509.a $(OC9_NET)/lib/libmbedcrypto.a
$(APP)_CFLAGS = -I$(OC9_NET)/include -DMBEDTLS_PLATFORM_MS_TIME_ALT -DMBEDTLS_THREADING_C -DMBEDTLS_THREADING_PTHREAD
$(APP)_CFLAGS += -Wall -Wno-unused-parameter -fno-modules -fobjc-arc -IVendor/QuickJS -DNDEBUG -Os
ifeq ($(OC9_LEGACY_WEB),1)
$(APP)_CFLAGS += -DOC9_LEGACY_WEB=1 -Wno-deprecated-declarations
else
$(APP)_FRAMEWORKS += WebKit
endif
$(APP)_RESOURCE_DIRS = Resources
$(APP)_CODESIGN_FLAGS = -SOpenCode9.entitlements

include $(THEOS_MAKE_PATH)/application.mk

ifneq ($(OC9_LEGACY_WEB),1)
before-all::
	@Tools/prepare.sh
endif

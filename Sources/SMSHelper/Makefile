# The daemon that reads the SMS database on SpringBoard's behalf.
#
# SpringBoard cannot open `sms.db`: it is data-protected, and a dylib injected
# into SpringBoard cannot be granted the Messages entitlement either — AMFI
# refuses entitlements on anything that is not a main binary, which is what
# `constraint violation ... has entitlements but is not a main binary` in the
# kernel log says. So the lookup has to happen in a process launchd starts with
# its entitlements intact.
#
# This is that process. It was a dylib injected into `imagent` before, borrowing
# that daemon's permissions; that needed libSandy to widen imagent's sandbox,
# SandyXpc to reach it, and a `mach-register` exception to stop a refused
# `bootstrap_check_in` from aborting the daemon. None of that is needed here.
#
# Built as a tool, not a tweak: nothing is injected, and there is no Logos.

# One architecture, matching the parent project.
ifeq ($(THEOS_PACKAGE_SCHEME),rootless)
	ARCHS = arm64
else ifeq ($(THEOS_PACKAGE_SCHEME),roothide)
	ARCHS = arm64e
else
$(error THEOS_PACKAGE_SCHEME must be set: use THEOS_PACKAGE_SCHEME=roothide (or =rootless). Building this subproject on its own would otherwise pick arm64e by default and produce a binary for the wrong layout)
endif

include $(THEOS)/makefiles/common.mk

TOOL_NAME = PusherSMSHelper
PusherSMSHelper_FILES = main.m
PusherSMSHelper_FRAMEWORKS = Foundation
# sqlite3 lives in the shared cache, so linking it adds no file.
PusherSMSHelper_LIBRARIES = sqlite3
# The LaunchDaemon plist installs this to read the database; without the
# entitlement `sqlite3_open_v2` returns SQLITE_AUTH.
PusherSMSHelper_CODESIGN_FLAGS = -SSMSHelper.entitlements
PusherSMSHelper_INSTALL_PATH = /usr/libexec

include $(THEOS_MAKE_PATH)/tool.mk

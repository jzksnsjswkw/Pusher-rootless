# Flipswitch bundle (control-center toggle).
#
# Match the root Makefile's language mode. No concurrency is used here, but
# keeping one mode per scheme avoids surprises when files move between targets.
PusherFlipswitch_SWIFT_VERSION = $(if $(THEOS_PACKAGE_SCHEME),6,5)

# Compiles only the shared preference layer plus the switch itself: the toggle
# needs to read and write one preference, not the push pipeline.

# One architecture, matching the parent project: each scheme installs on one kind
# of device only, so building both doubles the work for a binary half of which is
# discarded.

include $(THEOS)/makefiles/common.mk

BUNDLE_NAME = PusherFlipswitch
PusherFlipswitch_FILES = PusherSwitch.swift \
                         ../Core/PusherConstants.swift \
                         ../Shared/Prefs.swift \
                         ../Shared/PrefsStore.swift
PusherFlipswitch_SWIFT_BRIDGING_HEADER = PusherFlipswitch-Bridging-Header.h
PusherFlipswitch_FRAMEWORKS = UIKit Foundation
PusherFlipswitch_LIBRARIES = flipswitch
PusherFlipswitch_INSTALL_PATH = /Library/Switches

include $(THEOS_MAKE_PATH)/bundle.mk

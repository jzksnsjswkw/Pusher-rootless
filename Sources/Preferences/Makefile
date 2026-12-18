# Preferences bundle.
#
# Bundles cannot have Swift static libraries, so the Core sources are compiled
# into this bundle directly (the same files the tweak compiles). That keeps one
# copy of the pipeline and guarantees the UI and the tweak read prefs the same
# way.

# Swift 5 mode on rootful keeps the concurrency runtime dependency compatible
# with iOS 13; see the root Makefile for why.
Pusher_SWIFT_VERSION = $(if $(THEOS_PACKAGE_SCHEME),6,5)

# The same Swift optimisation setting the tweak uses: this bundle compiles the
# identical Core sources, and two builds of one codebase that optimise differently
# would be a difference nobody could explain later. `-num-threads` is what makes a
# whole-module build use more than one core.
SWIFT_OPTFLAG = -O -whole-module-optimization -num-threads $(shell sysctl -n hw.ncpu)

# One architecture, matching the parent project: each scheme installs on one kind
# of device only, so building both doubles the work for a binary half of which is
# discarded.

include $(THEOS)/makefiles/common.mk

BUNDLE_NAME = Pusher

Pusher_FILES = $(shell find $(THEOS_PROJECT_DIR)/Sources/Core $(THEOS_PROJECT_DIR)/Sources/Shared -name '*.swift') \
               $(wildcard *.swift)
Pusher_SWIFT_BRIDGING_HEADER = PusherBundle-Bridging-Header.h
Pusher_INSTALL_PATH = /Library/PreferenceBundles
Pusher_EXTRA_FRAMEWORKS = AltList
Pusher_FRAMEWORKS = UIKit Foundation SystemConfiguration MobileCoreServices
Pusher_LIBRARIES = z
Pusher_PRIVATE_FRAMEWORKS = Preferences AppSupport
Pusher_CFLAGS = -fobjc-arc
ifeq ($(THEOS_PACKAGE_SCHEME),roothide)
	Pusher_LDFLAGS += -rpath @loader_path/.jbroot/Library/Frameworks -rpath @loader_path/.jbroot/usr/lib
else ifeq ($(THEOS_PACKAGE_SCHEME),)
	# Rootful installs at the real /Library/PreferenceBundles/Pusher.bundle.
	# AltList lives at /Library/Frameworks, which from the bundle executable is
	# @loader_path/../../Frameworks. Without this rpath dyld cannot resolve
	# @rpath/AltList.framework/AltList and refuses to load the bundle.
	Pusher_LDFLAGS += -rpath @loader_path/../../Frameworks
endif

include $(THEOS_MAKE_PATH)/bundle.mk

internal-stage::
	$(ECHO_NOTHING)mkdir -p $(THEOS_STAGING_DIR)/Library/PreferenceLoader/Preferences$(ECHO_END)
	$(ECHO_NOTHING)cp Resources/entry.plist $(THEOS_STAGING_DIR)/Library/PreferenceLoader/Preferences/Pusher.plist$(ECHO_END)

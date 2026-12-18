THEOS_DEVICE_IP=192.168.0.219
THEOS_DEVICE_PORT=22

FINALPACKAGE = 1

# Package scheme. It picks the install layout, the linked libraries, the
# architectures and the iOS floor:
#
#   (unset)                                    rootful — iOS 13 floor
#   make package THEOS_PACKAGE_SCHEME=rootless  /var/jb — iOS 15 floor
#   make package THEOS_PACKAGE_SCHEME=roothide  random jbroot — iOS 15 floor
#
# Every scheme builds both architectures: arm64 for A11 and older, arm64e for
# A12 and newer, whose arm64e processes (SpringBoard among them) refuse to load
# an arm64 dylib. One `ARCHS` for all schemes keeps the rules identical and lets
# a single deb serve both device generations, whichever layout it targets.
ARCHS = arm64 arm64e
export ARCHS

# The SDK is picked from Theos's own `sdks/` directory instead of `:latest:`.
#
# Theos resolves `latest` across both its own SDKs and the Xcode platform SDKs and
# keeps the highest. Xcode's SDK has no `System/Library/PrivateFrameworks` at all
# — no AppSupport, no BulletinBoard, no Preferences — so on a runner whose Xcode
# is newer than the newest downloaded SDK the link dies with
# `ld: framework 'AppSupport' not found`. Clang stays at `latest`; only the SDK
# the headers and stubs come from is chosen here.
#
# Not every downloaded SDK works either. The Swift parts of UIKit and CryptoKit
# live in the SDK's `usr/lib/swift/libswiftUIKit.tbd` / CryptoKit `.tbd`, and from
# iPhoneOS17.0 on those stubs no longer export them, so `HashedAuthenticationCode
# <SHA256>` (FeishuService) and `UIListContentConfiguration` (LegacyUI) fail with
# `undefined symbols`. The rule is therefore: the newest SDK that still exports
# both. That is the SDK every release so far has been built against.
PUSHER_SDK_CANDIDATES := $(shell ls -d $(or $(THEOS),/opt/theos)/sdks/iPhoneOS*.sdk 2>/dev/null | sort -V -r)
PUSHER_SDK := $(shell for sdk in $(PUSHER_SDK_CANDIDATES); do \
                 grep -q 'CryptoKit6SHA256V' $$sdk/System/Library/Frameworks/CryptoKit.framework/CryptoKit.tbd 2>/dev/null || continue; \
                 grep -q 's5UIKit26UIListContentConfigurationVMn' $$sdk/usr/lib/swift/libswiftUIKit.tbd 2>/dev/null || continue; \
                 [ -d $$sdk/System/Library/PrivateFrameworks/AppSupport.framework ] || continue; \
                 echo $$sdk | sed -e 's|.*/iPhoneOS||' -e 's|\.sdk$$||'; break; \
               done)
PUSHER_SDK := $(if $(strip $(PUSHER_SDK)),$(strip $(PUSHER_SDK)),latest)

ifeq ($(THEOS_PACKAGE_SCHEME),rootless)
	TARGET = iphone:clang:$(PUSHER_SDK):15.0
else ifeq ($(THEOS_PACKAGE_SCHEME),roothide)
	TARGET = iphone:clang:$(PUSHER_SDK):15.0
else ifeq ($(THEOS_PACKAGE_SCHEME),)
	TARGET = iphone:clang:$(PUSHER_SDK):13.0
else
$(error Unknown THEOS_PACKAGE_SCHEME '$(THEOS_PACKAGE_SCHEME)': use unset (rootful), rootless, or roothide)
endif

# The scheme also decides the install prefix and the rpath the Preferences
# bundle needs; without one, AltList.framework fails to load at runtime
# ("Library not loaded: @rpath/AltList.framework/AltList").

# The rootless and roothide builds ship `com.jzksnsjswkw.pusher-rootless` and
# display as `Pusher-rootless`. The rootful build is a different package: an
# arm64 device can install two builds under one name only if dpkg treats them as
# the same package, and a rootless upgrade must not replace a working rootful
# install. Keeping the names distinct makes the two layouts independent.
#
# The source `control` is a template, never shipped: `deb.mk` reads it at parse
# time and the per-scheme copy below is what ends up inside the deb. One place
# decides `Package:`, `Name:` and `Depends:`, so a template edit cannot make two
# schemes disagree.
ifeq ($(THEOS_PACKAGE_SCHEME),)
	PUSHER_PACKAGE_NAME := com.jzksnsjswkw.pusher
	PUSHER_DISPLAY_NAME := Pusher
	PUSHER_MIN_IOS := 13.0
else
	PUSHER_PACKAGE_NAME := com.jzksnsjswkw.pusher-rootless
	PUSHER_DISPLAY_NAME := Pusher-rootless
	PUSHER_MIN_IOS := 15.0
endif

PUSHER_SCHEME_KEY := $(if $(THEOS_PACKAGE_SCHEME),$(THEOS_PACKAGE_SCHEME),rootful)
# `THEOS_PROJECT_DIR` is only set by `common.mk`, which is included below, so
# the first generation of this control file has to use `CURDIR`. The same command
# is run again after the include, where `THEOS_PROJECT_DIR` exists; using one
# stable path means the two writes land in the same file.
PUSHER_CONTROL := $(CURDIR)/.theos/control.$(PUSHER_SCHEME_KEY)
PUSHER_CONTROL_CMD = mkdir -p $(CURDIR)/.theos && \
        /usr/bin/sed -e 's|^Package: .*|Package: $(PUSHER_PACKAGE_NAME)|' \
                      -e 's|^Name: .*|Name: $(PUSHER_DISPLAY_NAME)|' \
                      -e 's|^Depends: .*|Depends: mobilesubstrate, firmware (>= $(PUSHER_MIN_IOS)), com.opa334.altlist|' \
            $(CURDIR)/control > $(PUSHER_CONTROL)
$(shell $(PUSHER_CONTROL_CMD))
_THEOS_DEB_PACKAGE_CONTROL_PATH := $(PUSHER_CONTROL)

include $(THEOS)/makefiles/common.mk

# `deb.mk` reads the project's `control` file at parse time, with `:=`, so the
# copy has to be handed over *after* that include — and before the packaging rules
# expand their recipes.
$(shell $(PUSHER_CONTROL_CMD))
_THEOS_DEB_PACKAGE_CONTROL_PATH := $(PUSHER_CONTROL)

# `package.mk` clears `THEOS_PACKAGE_NAME` and `deb.mk` recomputes it from the
# *source* control, so without this the deb is named after whatever the template
# says. The filename is what a release uploads and what the index links to; it has
# to carry the name the package does.
THEOS_PACKAGE_NAME := $(PUSHER_PACKAGE_NAME)

# Rootful also reaches iOS 14, where Apple Clang 21's default Objective-C
# pointer authentication on arm64e produces signed class pointers that iOS 14's
# dyld does not finish rebasing — libobjc then reads a class pointer with the PAC
# bits still in it and SpringBoard respring-loops. Ask the compiler not to sign
# them. The options are probed so older clang (which does not sign by default)
# still builds; the probe has to use the *rootful* deployment target.
ifeq ($(THEOS_PACKAGE_SCHEME),)
PUSHER_OBJC_PTRAUTH_OPTOUT := $(shell "$(TARGET_CC)" -target arm64e-apple-ios13.0 -fno-ptrauth-objc-class-ro -fno-ptrauth-objc-isa -fno-ptrauth-objc-interface-sel -x c -fsyntax-only /dev/null >/dev/null 2>&1 && echo "-fno-ptrauth-objc-class-ro -fno-ptrauth-objc-isa -fno-ptrauth-objc-interface-sel")
ifneq ($(strip $(PUSHER_OBJC_PTRAUTH_OPTOUT)),)
# The flags reach the subprojects (and Swift, via -Xcc) through ADDITIONAL_CFLAGS,
# which must be exported. A plain `+=` would append them again in every recursive
# make — the exported value is the starting point there — and the changed flag
# list changes Theos's object-file tag, so swiftc cannot find the output map the
# parent generated. Keep the flags present exactly once.
ADDITIONAL_CFLAGS := $(PUSHER_OBJC_PTRAUTH_OPTOUT) $(filter-out $(PUSHER_OBJC_PTRAUTH_OPTOUT),$(ADDITIONAL_CFLAGS))
export ADDITIONAL_CFLAGS
endif
endif

# Swift build settings for every target in this project.
#
# Rootful targets iOS 13, where the OS has no Swift concurrency runtime: a
# binary built in Swift 6 mode carries a weak `@rpath/libswift_Concurrency.dylib`
# dependency that dyld cannot satisfy there. The per-target `*_SWIFT_VERSION`
# variables below set Swift 5 mode on rootful, keeping the `async`/`await`
# source but using the compatibility library shipped with the OS.
#
# Theos defaults to `-O -whole-module-optimization -num-threads 1`: one `swiftc`
# invocation for the whole module, optimising with a single thread. That is the
# reason a build sits with one compiler process busy while eleven cores idle — the
# parallelism is inside that process, and it was switched off.
#
# `-num-threads` is raised to the core count. WMO then optimises functions on
# several threads inside the one invocation, which needs no change to the build
# graph and is where the wall-clock saving is.
#
# The Preferences bundle compiles the same Core sources, so it gets the same
# setting below.
PUSHER_SWIFT_OPTFLAG := -O -whole-module-optimization -num-threads $(shell sysctl -n hw.ncpu)
SWIFT_OPTFLAG = $(PUSHER_SWIFT_OPTFLAG)
export SWIFT_OPTFLAG

# Swift 5 language mode on rootful is a belt-and-braces guard: the settings UI
# no longer uses `async`/`await` at all (see ProviderAPI), so no concurrency
# runtime is needed on iOS 13. Keeping Swift 5 mode means a future accidental
# `Task` cannot silently reintroduce a `swift_task_*` dependency into a binary
# that must load on iOS 13. The rootless schemes stay on Swift 6.
TWEAK_NAME = Pusher
Pusher_SWIFT_VERSION = $(if $(THEOS_PACKAGE_SCHEME),6,5)

# Swift is the default language: Sources/Core is the whole pipeline,
# Sources/Shared is preference storage and logging, and only the two Logos files
# in Sources/Hooks are ObjC, because `%hook`/`%orig`/`%init` have no Swift
# equivalent.
Pusher_FILES = $(shell find Sources/Core Sources/Shared -name '*.swift') \
               Sources/Hooks/PusherHooks.xm \
               Sources/Hooks/TestPush.xm \
               Sources/Hooks/ShortcutHooks.xm \
               Sources/Hooks/PusherBanner.m \
               $(shell find Sources/Core -name "*.m")
Pusher_SWIFT_BRIDGING_HEADER = Sources/Hooks/Pusher-Bridging-Header.h
Pusher_CFLAGS = -fobjc-arc
Pusher_FRAMEWORKS = UIKit Foundation SystemConfiguration
# zlib: the icon encoder writes a palette PNG by hand (see IconPalette), and
# that needs a deflate pass; libz is in the shared cache, so this adds no file.
# `z` for the palette PNG encoder. The SMS lookup is an NSXPCConnection to the
# LaunchDaemon in Sources/SMSHelper — no library, no libSandy profile, no XPC
# wrapper: a daemon launchd starts with its own entitlements is reachable by
# plain XPC.
Pusher_LIBRARIES = z
Pusher_PRIVATE_FRAMEWORKS = AppSupport BulletinBoard

include $(THEOS_MAKE_PATH)/tweak.mk

after-install::
	install.exec "killall -9 SpringBoard"

SUBPROJECTS += Sources/Preferences
SUBPROJECTS += Sources/Flipswitch
# The daemon that reads the SMS database. A tool, not a tweak: nothing is
# injected into it, and it is started by launchd with the Messages entitlement —
# which is the whole point, since a dylib cannot hold one.
SUBPROJECTS += Sources/SMSHelper
include $(THEOS_MAKE_PATH)/aggregate.mk

# Rootful is the only scheme that runs on iOS 14. The compiler opt-out above
# asks clang not to sign Objective-C class pointers, but as a fallback rewrite
# any arm64e __objc_data auth-rebases that slipped through into plain rebases,
# then re-sign (the fixup changes bytes the signature covers). This recipe is
# deliberately after aggregate.mk: double-colon recipes run in definition order,
# and the staged binaries only exist once the subprojects have staged.
ifeq ($(THEOS_PACKAGE_SCHEME),)
PUSHER_ARM64E_FIXUPS = $(THEOS_PROJECT_DIR)/.github/scripts/patch_arm64e_fixups.py
PUSHER_STAGED_BINARIES = \
	$(THEOS_STAGING_DIR)/Library/MobileSubstrate/DynamicLibraries/Pusher.dylib \
	$(THEOS_STAGING_DIR)/Library/PreferenceBundles/Pusher.bundle/Pusher \
	$(THEOS_STAGING_DIR)/Library/Switches/PusherFlipswitch.bundle/PusherFlipswitch \
	$(THEOS_STAGING_DIR)/usr/libexec/PusherSMSHelper

internal-stage::
	@set -e; \
	for f in $(PUSHER_STAGED_BINARIES); do \
		[ -f "$$f" ] || { echo "pusher: missing staged file: $$f" >&2; exit 1; }; \
	done; \
	status=0; \
	python3 $(PUSHER_ARM64E_FIXUPS) --status $(PUSHER_STAGED_BINARIES) || status=$$?; \
	if [ "$$status" -eq 0 ]; then \
		CODESIGN_ALLOCATE="$(TARGET_CODESIGN_ALLOCATE)" $(TARGET_CODESIGN) \
			-S$(THEOS_PROJECT_DIR)/Sources/SMSHelper/SMSHelper.entitlements \
			"$(THEOS_STAGING_DIR)/usr/libexec/PusherSMSHelper"; \
		for f in $(filter-out $(THEOS_STAGING_DIR)/usr/libexec/PusherSMSHelper,$(PUSHER_STAGED_BINARIES)); do \
			CODESIGN_ALLOCATE="$(TARGET_CODESIGN_ALLOCATE)" $(TARGET_CODESIGN) -S "$$f"; \
		done; \
	elif [ "$$status" -ne 3 ]; then \
		exit "$$status"; \
	fi
endif

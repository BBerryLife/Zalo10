QMAKE_TARGET  = Zalo10
PROJECT_DIR	  := $(dir $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST)))
I18N_DIR	  := $(PROJECT_DIR)/translations

include mk/cs-base.mk

# Build the headless service together with the UI app. bar-descriptor.xml packages
# src/headless/<arm|x86>/Zalo10Headless, so it must be up to date before packaging.
# Hooked onto every build target that cs-base.mk defines; the sub-make inherits the -I flag.
HEADLESS_DIR := $(PROJECT_DIR)src/headless
define BUILD_HEADLESS_RULE
.PHONY: headless-$(1)
headless-$(1):
	$$(MAKE) -C "$(HEADLESS_DIR)" $(1)
$(1): headless-$(1)
endef
$(foreach t,Device-Debug Device-Release Device-Profile Simulator-Debug,$(eval $(call BUILD_HEADLESS_RULE,$(t))))

# Rebuild the native lock screen call screen from its source on every device build, so the packaged
# binary can never be older than lockscreen_call.c (same commands as voice/lockscreen/build.bat).
VOICE_DIR := $(PROJECT_DIR)src/third_party/voice
.PHONY: lockscreen
lockscreen:
	qcc -Vgcc_ntoarmv7le -O2 -Wc,-std=gnu99 -I"$(QNX_TARGET)/usr/include/freetype2" "$(VOICE_DIR)/lockscreen/lockscreen_call.c" -o "$(VOICE_DIR)/lockscreen_call" -lscreen -limg -lfreetype -lm
	qcc -Vgcc_ntoarmv7le -O2 "$(VOICE_DIR)/lockscreen/lockscreen_spawn.c" -o "$(VOICE_DIR)/lockscreen_spawn"

Device-Debug Device-Release Device-Profile: lockscreen

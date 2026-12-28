GNUSTEP_MAKEFILES ?= $(shell gnustep-config --variable=GNUSTEP_MAKEFILES)
include $(GNUSTEP_MAKEFILES)/common.make

APP_NAME = SecondChance
ENTRY = main.m
ifeq ($(GUI_TEST),yes)
APP_NAME = GridTests
ENTRY = Tests/GUI.m
endif
$(APP_NAME)_OBJC_FILES = $(ENTRY) SCController.m SCGridClient.m SCScene.m \
  SCSimulator.m SCWorldView.m SCAvatar.m
ADDITIONAL_OBJCFLAGS += $(shell pkg-config --cflags libcurl libxml-2.0)
$(APP_NAME)_GUI_LIBS = -lcurl -lxml2 -lGL -lGLU

include $(GNUSTEP_MAKEFILES)/application.make

.PHONY: check
check:: all
	$(MAKE) GUI_TEST=yes all
	python3 -B Tests/login.py ./GridTests.app/GridTests

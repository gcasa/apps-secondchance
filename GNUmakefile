GNUSTEP_MAKEFILES ?= $(shell gnustep-config --variable=GNUSTEP_MAKEFILES)
include $(GNUSTEP_MAKEFILES)/common.make

APP_NAME = SecondChance
ENTRY = main.m
ifeq ($(GUI_TEST),yes)
APP_NAME = GridTests
ENTRY = Tests/GUI.m
ADDITIONAL_OBJCFLAGS += -DSC_TESTING
endif
$(APP_NAME)_OBJC_FILES = $(ENTRY) SCController.m SCGridClient.m SCScene.m \
  SCSimulator.m SCWorldView.m SCAvatar.m SCActions.m SCAssets.m SCTools.m \
  SCVoice.m
PACKAGES = libcurl libxml-2.0 libopenjp2
ADDITIONAL_OBJCFLAGS += $(shell pkg-config --cflags $(PACKAGES))
$(APP_NAME)_GUI_LIBS = -lcurl -lxml2 -lGL -lGLU -luuid -lz -lopenjp2

GST_PACKAGES = gstreamer-webrtc-1.0 gstreamer-sdp-1.0
GST_RUNTIME = $(shell $(CC) -print-file-name=libgstwebrtc-1.0.so.0)
ifneq ($(shell pkg-config --exists gobject-2.0 && echo yes),)
ifneq ($(shell pkg-config --exists $(GST_PACKAGES) && echo yes),)
ADDITIONAL_OBJCFLAGS += -DSC_WEBRTC $(shell pkg-config --cflags gobject-2.0)
$(APP_NAME)_GUI_LIBS += $(shell pkg-config --libs $(GST_PACKAGES))
else ifneq ($(wildcard $(GST_RUNTIME)),)
ADDITIONAL_OBJCFLAGS += -DSC_WEBRTC $(shell pkg-config --cflags gobject-2.0)
$(APP_NAME)_GUI_LIBS += $(shell pkg-config --libs gobject-2.0) \
  -l:libgstreamer-1.0.so.0 -l:libgstwebrtc-1.0.so.0 -l:libgstsdp-1.0.so.0
endif
endif

include $(GNUSTEP_MAKEFILES)/application.make

.PHONY: check
check:: all
	$(MAKE) GUI_TEST=yes all
	python3 -B Tests/login.py ./GridTests.app/GridTests

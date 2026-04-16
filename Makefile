APP_NAME := CheatSheet
BUNDLE_ID := local.cheatsheet.menubar
BUILD_DIR := .build/release
APP_DIR := .build/$(APP_NAME).app
CONTENTS_DIR := $(APP_DIR)/Contents
MACOS_DIR := $(CONTENTS_DIR)/MacOS
RESOURCES_DIR := $(CONTENTS_DIR)/Resources
RESOURCE_BUNDLE := $(APP_NAME)_$(APP_NAME).bundle

.PHONY: build run app clean

build:
	swift build

run:
	swift run $(APP_NAME)

app:
	swift build -c release
	rm -rf "$(APP_DIR)"
	mkdir -p "$(MACOS_DIR)"
	mkdir -p "$(RESOURCES_DIR)"
	cp "$(BUILD_DIR)/$(APP_NAME)" "$(MACOS_DIR)/$(APP_NAME)"
	cp -R "$(BUILD_DIR)/$(RESOURCE_BUNDLE)" "$(RESOURCES_DIR)/$(RESOURCE_BUNDLE)"
	/usr/libexec/PlistBuddy -c "Clear dict" "$(CONTENTS_DIR)/Info.plist" 2>/dev/null || true
	/usr/libexec/PlistBuddy -c "Add :CFBundleExecutable string $(APP_NAME)" "$(CONTENTS_DIR)/Info.plist"
	/usr/libexec/PlistBuddy -c "Add :CFBundleIdentifier string $(BUNDLE_ID)" "$(CONTENTS_DIR)/Info.plist"
	/usr/libexec/PlistBuddy -c "Add :CFBundleName string $(APP_NAME)" "$(CONTENTS_DIR)/Info.plist"
	/usr/libexec/PlistBuddy -c "Add :CFBundlePackageType string APPL" "$(CONTENTS_DIR)/Info.plist"
	/usr/libexec/PlistBuddy -c "Add :CFBundleShortVersionString string 0.1.0" "$(CONTENTS_DIR)/Info.plist"
	/usr/libexec/PlistBuddy -c "Add :CFBundleVersion string 1" "$(CONTENTS_DIR)/Info.plist"
	/usr/libexec/PlistBuddy -c "Add :LSUIElement bool true" "$(CONTENTS_DIR)/Info.plist"
	codesign --force --deep --sign - --identifier "$(BUNDLE_ID)" -r='designated => identifier "$(BUNDLE_ID)"' "$(APP_DIR)"
	@echo "Built $(APP_DIR)"

clean:
	rm -rf .build

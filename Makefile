APP_NAME := Smart Scan
BUNDLE_ID := com.giuseppe.smartscan
EXECUTABLE := SmartScanApp
INSTALL_DIR := /Applications
APP_BUNDLE := $(INSTALL_DIR)/$(APP_NAME).app

.PHONY: build install uninstall clean update run

# Build the release binary
build:
	@echo "Building $(APP_NAME)..."
	@swift build -c release --quiet
	@echo "Build complete."

# Build and install to /Applications
install: build
	@echo "Installing $(APP_NAME) to $(INSTALL_DIR)..."
	@# Kill running instance if any
	@pkill -f "$(EXECUTABLE)" 2>/dev/null || true
	@sleep 1
	@# Create .app bundle structure
	@mkdir -p "$(APP_BUNDLE)/Contents/MacOS"
	@mkdir -p "$(APP_BUNDLE)/Contents/Resources"
	@# Copy app icon
	@if [ -f Assets/AppIcon.icns ]; then \
		cp Assets/AppIcon.icns "$(APP_BUNDLE)/Contents/Resources/AppIcon.icns"; \
	fi
	@# Copy executable
	@cp "$$(swift build -c release --show-bin-path)/$(EXECUTABLE)" "$(APP_BUNDLE)/Contents/MacOS/$(EXECUTABLE)"
	@# Generate Info.plist
	@/usr/libexec/PlistBuddy -c "Clear dict" "$(APP_BUNDLE)/Contents/Info.plist" 2>/dev/null || true
	@/usr/libexec/PlistBuddy -c "Add :CFBundleName string '$(APP_NAME)'" "$(APP_BUNDLE)/Contents/Info.plist"
	@/usr/libexec/PlistBuddy -c "Add :CFBundleDisplayName string '$(APP_NAME)'" "$(APP_BUNDLE)/Contents/Info.plist"
	@/usr/libexec/PlistBuddy -c "Add :CFBundleIdentifier string '$(BUNDLE_ID)'" "$(APP_BUNDLE)/Contents/Info.plist"
	@/usr/libexec/PlistBuddy -c "Add :CFBundleVersion string '$$(date +%Y%m%d.%H%M%S)'" "$(APP_BUNDLE)/Contents/Info.plist"
	@/usr/libexec/PlistBuddy -c "Add :CFBundleShortVersionString string '1.0.0'" "$(APP_BUNDLE)/Contents/Info.plist"
	@/usr/libexec/PlistBuddy -c "Add :CFBundlePackageType string 'APPL'" "$(APP_BUNDLE)/Contents/Info.plist"
	@/usr/libexec/PlistBuddy -c "Add :CFBundleExecutable string '$(EXECUTABLE)'" "$(APP_BUNDLE)/Contents/Info.plist"
	@/usr/libexec/PlistBuddy -c "Add :CFBundleIconFile string 'AppIcon'" "$(APP_BUNDLE)/Contents/Info.plist"
	@/usr/libexec/PlistBuddy -c "Add :LSMinimumSystemVersion string '14.0'" "$(APP_BUNDLE)/Contents/Info.plist"
	@/usr/libexec/PlistBuddy -c "Add :NSHighResolutionCapable bool true" "$(APP_BUNDLE)/Contents/Info.plist"
	@/usr/libexec/PlistBuddy -c "Add :LSUIElement bool false" "$(APP_BUNDLE)/Contents/Info.plist"
	@# Local network access (required for eSCL scanner communication)
	@/usr/libexec/PlistBuddy -c "Add :NSLocalNetworkUsageDescription string 'Smart Scan needs local network access to communicate with your scanner.'" "$(APP_BUNDLE)/Contents/Info.plist"
	@/usr/libexec/PlistBuddy -c "Add :NSBonjourServices array" "$(APP_BUNDLE)/Contents/Info.plist"
	@/usr/libexec/PlistBuddy -c "Add :NSBonjourServices:0 string '_uscan._tcp'" "$(APP_BUNDLE)/Contents/Info.plist"
	@/usr/libexec/PlistBuddy -c "Add :NSBonjourServices:1 string '_uscans._tcp'" "$(APP_BUNDLE)/Contents/Info.plist"
	@/usr/libexec/PlistBuddy -c "Add :NSAppTransportSecurity dict" "$(APP_BUNDLE)/Contents/Info.plist"
	@/usr/libexec/PlistBuddy -c "Add :NSAppTransportSecurity:NSAllowsLocalNetworking bool true" "$(APP_BUNDLE)/Contents/Info.plist"
	@# Ad-hoc code sign (required for local execution)
	@codesign --force --deep --sign - "$(APP_BUNDLE)"
	@echo "$(APP_NAME) installed to $(APP_BUNDLE)"
	@echo "You can now launch it from Spotlight, Launchpad, or Finder."

# Rebuild and reinstall (same as install, alias for convenience)
update: install
	@echo "$(APP_NAME) updated."

# Run from the build directory (without installing)
run:
	@swift run $(EXECUTABLE)

# Remove from /Applications
uninstall:
	@echo "Removing $(APP_NAME)..."
	@pkill -f "$(EXECUTABLE)" 2>/dev/null || true
	@rm -rf "$(APP_BUNDLE)"
	@echo "$(APP_NAME) uninstalled."

# Clean build artifacts
clean:
	@swift package clean
	@echo "Build artifacts cleaned."

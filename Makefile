# Makefile for local development and CI/CD (macOS + Safari Web Extension)
#
# Usage:
#   make test     — Run the JS DOM test suite (npm test)
#   make build    — Local Debug build of the macOS app & Safari extension
#   make release  — Release build of the macOS app & Safari extension
#   make package     — Build Release and create a tester-ready zip + SHA-256 in dist/
#   make publish     — Run tests, package Release, and upload to GitHub Releases via `gh`
#   make app-publish — Archive and upload a signed build to App Store Connect / TestFlight
#   make version     — Print the resolved version & sync extension/manifest.json
#   make clean       — Remove build/ and dist/ artifacts (and unregister local build copies)
#
# Versioning & CI/CD overrides:
#   VERSION         resolves from: VERSION= flag > git tag on HEAD (v1.2.3 -> 1.2.3) > VERSION.txt
#   BUILD_NUMBER    defaults to UTC CalVer YYYYMMDDHHMMSS (App Store-compatible, monotonically increasing)
#   GIT_COMMIT_HASH defaults to current short git hash (stored in Info.plist GitCommitHash)
#   All can be overridden via flag / env var:
#     make build VERSION=1.2.0
#     make package VERSION=1.2.0 CODE_SIGN_IDENTITY="Developer ID Application: Name (TEAMID)"
#     make publish VERSION=1.2.0 PRERELEASE=true
#     make app-publish TEAM_ID=YOURTEAMID

SHELL := /bin/zsh

APP_NAME          := FB Reels Blocker
EXTENSION_NAME    := FB Reels Blocker Extension
PROJECT           := FB Reels Blocker/FB Reels Blocker.xcodeproj
SCHEME            := FB Reels Blocker
BUILD_DIR         := build
DERIVED_DATA      := $(BUILD_DIR)/DerivedData
DIST_DIR          := dist
DEBUG_APP_PATH    := $(DERIVED_DATA)/Build/Products/Debug/$(APP_NAME).app
RELEASE_APP_PATH  := $(DERIVED_DATA)/Build/Products/Release/$(APP_NAME).app

# Externalized version precedence:
#   1. Explicit flag / env var (VERSION=1.2.3)
#   2. Git tag on HEAD (strips optional leading "v", e.g. v1.2.3 -> 1.2.3)
#   3. Fallback to VERSION.txt
# BUILD_NUMBER defaults to UTC CalVer (YYYYMMDDHHMMSS) — strictly numeric, no leading zeros,
# and monotonically increasing for App Store / TestFlight without tracking a counter.
# GIT_COMMIT_HASH tracks the exact commit in Info.plist under `GitCommitHash`.
VERSION           ?= $(shell tag=$$(git describe --tags --exact-match 2>/dev/null); if [ -n "$$tag" ]; then echo "$$tag" | sed 's/^v//'; else tr -d '[:space:]' < VERSION.txt; fi)
BUILD_NUMBER      ?= $(shell date -u +%Y%m%d%H%M%S)
GIT_COMMIT_HASH   ?= $(shell git rev-parse --short HEAD 2>/dev/null || echo dev)

PACKAGE_NAME      := FB-Reels-Blocker-$(VERSION)
STAGE_DIR         := $(DIST_DIR)/$(PACKAGE_NAME)
ZIP_PATH          := $(DIST_DIR)/$(PACKAGE_NAME).zip
SHA_PATH          := $(ZIP_PATH).sha256

# GitHub Release settings for `make publish`
TAG               ?= v$(VERSION)
RELEASE_TITLE     ?= $(APP_NAME) $(TAG)
PRERELEASE        ?= false
DRAFT             ?= false

# Default to ad-hoc signing ("-") for local/CI builds without a Developer ID cert.
CODE_SIGN_IDENTITY   ?= -
CODE_SIGNING_ALLOWED ?= YES

# App Store Connect settings for `make app-publish`
ARCHIVE_PATH         := $(BUILD_DIR)/$(APP_NAME).xcarchive
EXPORT_OPTIONS_PLIST := $(BUILD_DIR)/ExportOptions.plist
TEAM_ID              ?=
# Optional App Store Connect API key flags for headless CI/CD:
ASC_KEY_PATH         ?=
ASC_KEY_ID           ?=
ASC_ISSUER_ID        ?=

.PHONY: help version sync-version test build release _xcodebuild package publish app-publish clean

help:
	@echo "FB Reels Blocker (version $(VERSION), build $(BUILD_NUMBER), commit $(GIT_COMMIT_HASH))"
	@echo ""
	@echo "Available targets:"
	@echo "  make test         Run extension JavaScript tests (npm test)"
	@echo "  make build        Build Debug macOS app and Safari extension"
	@echo "  make release      Build Release macOS app and Safari extension"
	@echo "  make package      Build Release and package into $(ZIP_PATH)"
	@echo "  make publish      Run tests, package Release, and upload to GitHub Releases via gh"
	@echo "  make app-publish  Archive and upload to App Store Connect / TestFlight (requires TEAM_ID)"
	@echo "  make version      Show resolved version and sync extension/manifest.json"
	@echo "  make clean        Remove $(BUILD_DIR)/ and $(DIST_DIR)/ artifacts"

# Print the active version and keep extension/manifest.json in sync.
version: sync-version
	@echo "VERSION=$(VERSION) BUILD_NUMBER=$(BUILD_NUMBER) GIT_COMMIT_HASH=$(GIT_COMMIT_HASH)"

# Updates extension/manifest.json's "version" field only if it differs from $(VERSION).
sync-version:
	@node -e ' \
		const fs = require("fs"); \
		const version = process.argv[1]; \
		if (!/^\d+(\.\d+){0,3}$$/.test(version)) { \
			console.error("Invalid Safari extension version:", version); \
			process.exit(1); \
		} \
		const file = "extension/manifest.json"; \
		const manifest = JSON.parse(fs.readFileSync(file, "utf8")); \
		if (manifest.version !== version) { \
			manifest.version = version; \
			fs.writeFileSync(file, JSON.stringify(manifest, null, 2) + "\n"); \
			console.log("Synced " + file + " -> " + version); \
		} \
	' "$(VERSION)"

# Run the JS unit/DOM test suite (installs npm dependencies if missing).
test:
	@if [ ! -d node_modules ]; then npm ci; fi
	npm test

# Local Debug build and optimized Release build share the single `_xcodebuild` recipe.
build: CONFIGURATION := Debug
build: _xcodebuild

release: CONFIGURATION := Release
release: _xcodebuild

_xcodebuild: sync-version
	xcodebuild \
		-project "$(PROJECT)" \
		-scheme "$(SCHEME)" \
		-configuration "$(CONFIGURATION)" \
		-derivedDataPath "$(DERIVED_DATA)" \
		MARKETING_VERSION="$(VERSION)" \
		CURRENT_PROJECT_VERSION="$(BUILD_NUMBER)" \
		GIT_COMMIT_HASH="$(GIT_COMMIT_HASH)" \
		CODE_SIGN_IDENTITY="$(CODE_SIGN_IDENTITY)" \
		CODE_SIGNING_ALLOWED="$(CODE_SIGNING_ALLOWED)" \
		build

# Build Release and assemble a self-contained zip (app + INSTALL.txt) plus a .sha256 file.
# Uses `ditto` to preserve macOS .app bundle symlinks, permissions, and code signatures.
package: release
	@rm -rf "$(STAGE_DIR)" "$(ZIP_PATH)" "$(SHA_PATH)"
	@mkdir -p "$(STAGE_DIR)"
	ditto "$(RELEASE_APP_PATH)" "$(STAGE_DIR)/$(APP_NAME).app"
	cp INSTALL.txt "$(STAGE_DIR)/INSTALL.txt"
	ditto -c -k --sequesterRsrc --keepParent "$(STAGE_DIR)" "$(ZIP_PATH)"
	@rm -rf "$(STAGE_DIR)"
	@shasum -a 256 "$(ZIP_PATH)" | tee "$(SHA_PATH)"
	@echo "Packaged: $(ZIP_PATH)"

# Run tests, build & package Release, and upload the zip + checksum to GitHub Releases via `gh`.
# If the release for $(TAG) already exists, replaces its uploaded assets (--clobber).
publish: test package
	@command -v gh >/dev/null 2>&1 || { echo "Error: GitHub CLI (gh) is not installed. Run: brew install gh"; exit 1; }
	@if gh release view "$(TAG)" >/dev/null 2>&1; then \
		echo "Release $(TAG) already exists — uploading updated assets..."; \
		gh release upload "$(TAG)" "$(ZIP_PATH)" "$(SHA_PATH)" --clobber; \
	else \
		flags=(); \
		if [ "$(PRERELEASE)" = "true" ]; then flags+=(--prerelease); fi; \
		if [ "$(DRAFT)" = "true" ]; then flags+=(--draft); fi; \
		gh release create "$(TAG)" "$(ZIP_PATH)" "$(SHA_PATH)" \
			--title "$(RELEASE_TITLE)" \
			--notes "$$(printf '## %s\n\n- **Version:** `%s`\n- **Build:** `%s`\n- **Commit:** `%s`\n\n### Tester Installation\n1. Download and unzip `%s.zip`.\n2. Drag **FB Reels Blocker.app** to `/Applications` and open it once.\n3. Follow the included `INSTALL.txt` to enable the extension in Safari Settings.\n' "$(RELEASE_TITLE)" "$(VERSION)" "$(BUILD_NUMBER)" "$(GIT_COMMIT_HASH)" "$(PACKAGE_NAME)")" \
			"$${flags[@]}"; \
	fi

# Run tests, archive with Apple Distribution signing, and upload to App Store Connect / TestFlight.
# Requires TEAM_ID=<Apple Developer Team ID>. For headless CI/CD, also pass
# ASC_KEY_PATH, ASC_KEY_ID, and ASC_ISSUER_ID.
app-publish: test sync-version
	@test -n "$(TEAM_ID)" || { echo "Error: TEAM_ID is required. Example: make app-publish TEAM_ID=YOURTEAMID"; exit 1; }
	@mkdir -p "$(BUILD_DIR)"
	@rm -rf "$(ARCHIVE_PATH)"
	xcodebuild \
		-project "$(PROJECT)" \
		-scheme "$(SCHEME)" \
		-configuration Release \
		-archivePath "$(ARCHIVE_PATH)" \
		DEVELOPMENT_TEAM="$(TEAM_ID)" \
		MARKETING_VERSION="$(VERSION)" \
		CURRENT_PROJECT_VERSION="$(BUILD_NUMBER)" \
		GIT_COMMIT_HASH="$(GIT_COMMIT_HASH)" \
		-allowProvisioningUpdates \
		archive
	@printf '<?xml version="1.0" encoding="UTF-8"?>\n<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">\n<plist version="1.0">\n<dict>\n\t<key>destination</key>\n\t<string>upload</string>\n\t<key>method</key>\n\t<string>app-store-connect</string>\n\t<key>signingStyle</key>\n\t<string>automatic</string>\n\t<key>teamID</key>\n\t<string>%s</string>\n</dict>\n</plist>\n' "$(TEAM_ID)" > "$(EXPORT_OPTIONS_PLIST)"
	@auth_flags=(); \
	if [ -n "$(ASC_KEY_PATH)" ] && [ -n "$(ASC_KEY_ID)" ] && [ -n "$(ASC_ISSUER_ID)" ]; then \
		auth_flags+=(-authenticationKeyPath "$(ASC_KEY_PATH)" -authenticationKeyID "$(ASC_KEY_ID)" -authenticationKeyIssuerID "$(ASC_ISSUER_ID)"); \
	fi; \
	xcodebuild \
		-exportArchive \
		-archivePath "$(ARCHIVE_PATH)" \
		-exportOptionsPlist "$(EXPORT_OPTIONS_PLIST)" \
		-allowProvisioningUpdates \
		"$${auth_flags[@]}"

# Remove CI/CD build outputs and unregister any local build .appex copies from PlugInKit
# so Safari doesn't show duplicate extensions alongside Xcode's DerivedData build.
clean:
	@for app in "$(DEBUG_APP_PATH)" "$(RELEASE_APP_PATH)"; do \
		appex="$$app/Contents/PlugIns/$(EXTENSION_NAME).appex"; \
		if [ -d "$$appex" ]; then pluginkit -r "$$(pwd)/$$appex" 2>/dev/null || true; fi; \
	done
	rm -rf "$(BUILD_DIR)" "$(DIST_DIR)"

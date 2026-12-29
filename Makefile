# Makefile for local development and CI/CD (macOS + Safari Web Extension)
#
# Usage:
#   make test     — Run the JS DOM test suite (npm test)
#   make build    — Local Debug build of the macOS app & Safari extension
#   make release  — Release build of the macOS app & Safari extension
#   make package  — Build Release and zip the .app bundle into dist/
#   make version  — Print the resolved version & sync extension/manifest.json
#   make clean    — Remove build/ and dist/ artifacts (and unregister local build copies)
#
# Versioning & CI/CD overrides:
#   VERSION         resolves from: VERSION= flag > git tag on HEAD (v1.2.3 -> 1.2.3) > VERSION.txt
#   BUILD_NUMBER    defaults to UTC CalVer YYYYMMDDHHMMSS (App Store-compatible, monotonically increasing)
#   GIT_COMMIT_HASH defaults to current short git hash (stored in Info.plist GitCommitHash)
#   All can be overridden via flag / env var:
#     make build VERSION=1.2.0
#     make package VERSION=1.2.0 BUILD_NUMBER=20261229160530 CODE_SIGN_IDENTITY="Developer ID Application: Name (TEAMID)"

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
ZIP_PATH          := $(DIST_DIR)/FB-Reels-Blocker-$(VERSION).zip

# Default to ad-hoc signing ("-") for local/CI builds without a Developer ID cert.
CODE_SIGN_IDENTITY   ?= -
CODE_SIGNING_ALLOWED ?= YES

.PHONY: help version sync-version test build release _xcodebuild package clean

help:
	@echo "FB Reels Blocker (version $(VERSION), build $(BUILD_NUMBER), commit $(GIT_COMMIT_HASH))"
	@echo ""
	@echo "Available targets:"
	@echo "  make test     Run extension JavaScript tests (npm test)"
	@echo "  make build    Build Debug macOS app and Safari extension"
	@echo "  make release  Build Release macOS app and Safari extension"
	@echo "  make package  Build Release and package into $(ZIP_PATH)"
	@echo "  make version  Show resolved version and sync extension/manifest.json"
	@echo "  make clean    Remove $(BUILD_DIR)/ and $(DIST_DIR)/ artifacts"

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

# Build Release and archive the .app bundle into a versioned zip using `ditto`
# (preserves macOS bundle symlinks, permissions, and code signatures).
package: release
	@mkdir -p "$(DIST_DIR)"
	@rm -f "$(ZIP_PATH)"
	ditto -c -k --sequesterRsrc --keepParent "$(RELEASE_APP_PATH)" "$(ZIP_PATH)"
	@echo "Packaged: $(ZIP_PATH)"
	@shasum -a 256 "$(ZIP_PATH)"

# Remove CI/CD build outputs and unregister any local build .appex copies from PlugInKit
# so Safari doesn't show duplicate extensions alongside Xcode's DerivedData build.
clean:
	@for app in "$(DEBUG_APP_PATH)" "$(RELEASE_APP_PATH)"; do \
		appex="$$app/Contents/PlugIns/$(EXTENSION_NAME).appex"; \
		if [ -d "$$appex" ]; then pluginkit -r "$$(pwd)/$$appex" 2>/dev/null || true; fi; \
	done
	rm -rf "$(BUILD_DIR)" "$(DIST_DIR)"

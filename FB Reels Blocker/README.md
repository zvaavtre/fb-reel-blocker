# FB Reels Blocker — macOS Xcode Project

This directory contains the native macOS SwiftUI host app (`FB Reels Blocker`) and embedded Safari Web Extension target (`FB Reels Blocker Extension`).

The extension's JavaScript, CSS, and `manifest.json` live in [../extension](../extension) and are referenced directly by `FB Reels Blocker.xcodeproj`.

For setup, Safari installation steps, versioning, and CI/CD commands (`make test`, `make build`, `make release`, `make package`), see the root [README.md](../README.md) and [Makefile](../Makefile).

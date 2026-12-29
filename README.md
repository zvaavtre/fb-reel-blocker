> [!NOTE]
> Old head shakes fist at facebook! I don't really spend a lot of time there (really!). But when I do I'm assaulted by >Reels!<.  So one morning
> I decided to let the robot take care of that for me.
>
> Nothing really new here and there's probably a dozen of these in the app store. But this was quick and you can look at the source code to see that
> it's not doing anything unnatural with your data.
>
> For devs you can see the prompting done to guide the robot to a better solution than it came up with on it's own.

# FB Reels Blocker (Safari Extension for macOS)

A lightweight macOS Safari Web Extension that hides Facebook Reels from your News Feed, navigation bars, and sidebars—while still allowing you to open direct `/reel/` links if someone shares one with you.



## What It Blocks

- **News Feed Reels:** Hides Reels shelves/carousels (e.g., *"Reels and short videos"*) and suggested Reels posts in the feed.
- **Navigation & Sidebars:** Hides Reels links in the top navigation bar, left sidebar bookmarks, tab lists, and the *"Reels"* tab in the Stories/Reels tray.
- **Direct Links Preserved:** Opening a direct `facebook.com/reel/...` URL still works normally.

## Project Structure

- [extension/manifest.json](extension/manifest.json) — Manifest V3 configuration (scoped only to `*://*.facebook.com/*`).
- [extension/content.css](extension/content.css) — Instant pre-hiding rules for Reels navigation links to prevent flicker.
- [extension/content.js](extension/content.js) — `MutationObserver`-based detector for Reels shelves, feed units, and sidebar/nav items.
- [FB Reels Blocker/FB Reels Blocker.xcodeproj](FB%20Reels%20Blocker/FB%20Reels%20Blocker.xcodeproj) — Native macOS Xcode wrapper project generated with `safari-web-extension-converter` (links directly to `extension/`).
- [DEVELOPMENT.md](DEVELOPMENT.md) — Summary of all customizations made from the default Apple template (SwiftUI host app, `@MainActor`, `#Preview`, CalVer + `GitCommitHash`, `jsdom` tests, and `Makefile`).

## Build & Install in Safari

1. Open `FB Reels Blocker/FB Reels Blocker.xcodeproj` in Xcode:
   ```bash
   open "FB Reels Blocker/FB Reels Blocker.xcodeproj"
   ```
2. Select the **FB Reels Blocker** scheme (My Mac) and press **Run (`⌘R`)**.
   - If you don't have a paid Apple Developer account, you can sign locally with your Apple ID under **Signing & Capabilities** for both the `FB Reels Blocker` and `FB Reels Blocker Extension` targets, or use ad-hoc signing.
3. Enable unsigned extensions in Safari (required if not signed with a Developer ID certificate):
   - In Safari, open **Settings (`⌘,`) → Advanced** and check **Show features for web developers**.
   - In the menu bar, click **Develop → Allow Unsigned Extensions** (note: Safari resets this setting whenever Safari quits).
4. Enable the extension:
   - Open **Safari → Settings (`⌘,`) → Extensions**.
   - Check **FB Reels Blocker**.
   - Under permissions for `facebook.com`, choose **Always Allow on Every Website** or **Always Allow on facebook.com**.
5. Reload Facebook—Reels shelves and sidebar/nav links will be hidden.

## Running Tests & CI/CD

```bash
make test                       # Run extension DOM tests (npm test)
make build                      # Local Debug build (reads VERSION.txt + git metadata)
make release                    # Release build (reads VERSION.txt + git metadata)
make package                    # Build Release and zip app + INSTALL.txt into dist/
make publish                    # Run tests, package Release, and upload to GitHub Releases via `gh`
make publish PRERELEASE=true    # Upload as a GitHub prerelease (also supports DRAFT=true)
make app-publish TEAM_ID=...    # Archive and upload to App Store Connect / TestFlight
make package VERSION=1.2.0      # Override version via flag (also supports BUILD_NUMBER / GIT_COMMIT_HASH)
make clean                      # Clean build/ and dist/ artifacts
```

Versioning resolves in order: explicit `VERSION=1.2.0` flag → Git tag on `HEAD` (e.g., `v1.2.0` → `1.2.0`) → [VERSION.txt](VERSION.txt). `BUILD_NUMBER` defaults to UTC CalVer (`YYYYMMDDHHMMSS`, strictly numeric and monotonically increasing for App Store Connect with nothing to track), and `GIT_COMMIT_HASH` defaults to `git rev-parse --short HEAD` and is embedded in `Info.plist` under `GitCommitHash` for tracking. `make build` and `make release` pass all three to `xcodebuild` and automatically sync `extension/manifest.json`.

The test suite in [tests/content.test.mjs](tests/content.test.mjs) runs `extension/content.js` inside `jsdom` to verify sidebar/nav hiding, feed shelf/post blocking, comment-link exclusions, direct `/reel/` URL preservation, and `MutationObserver` infinite scroll handling.

## Updating the Extension

Because the Xcode project references the files in `extension/` directly, any edits to `extension/content.js` or `extension/content.css` take effect the next time you build and run in Xcode (`⌘R`) and reload Facebook.

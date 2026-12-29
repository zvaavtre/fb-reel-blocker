//
//  FBReelsBlockerApp.swift
//  FB Reels Blocker
//
//  What is this file?
//  Safari Web Extensions on macOS must be packaged inside a regular macOS "host app".
//  Launching this app registers the bundled Safari extension with macOS and shows a
//  simple SwiftUI window where you can check its status and jump straight to
//  Safari → Settings → Extensions.
//
//  The actual Reels-blocking logic lives in `extension/content.js` and `extension/content.css`,
//  which Safari injects into facebook.com pages.
//

import AppKit
import SafariServices
import SwiftUI

// Must match the `PRODUCT_BUNDLE_IDENTIFIER` of the "FB Reels Blocker Extension" target
// in Xcode so macOS knows which Safari extension to inspect and open settings for.
private let extensionBundleIdentifier = "com.local.fbreelsblocker.Extension"

// `@main` marks the entry point of the macOS SwiftUI application.
@main
struct FBReelsBlockerApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
        // Size the window neatly to fit the SwiftUI layout instead of a huge blank window.
        .windowResizability(.contentSize)
    }
}

/// Represents whether Safari currently reports the extension as enabled.
enum ExtensionStatus {
    case checking
    case enabled
    case disabled
    case unknown
}

struct ContentView: View {
    // `@State` tells SwiftUI to re-render this view whenever `status` changes.
    @State private var status: ExtensionStatus
    // Disabled in Xcode Previews so `SFSafariExtensionManager` doesn't overwrite preview states.
    private let shouldQuerySafari: Bool

    init(initialStatus: ExtensionStatus = .checking, shouldQuerySafari: Bool = true) {
        _status = State(initialValue: initialStatus)
        self.shouldQuerySafari = shouldQuerySafari
    }

    var body: some View {
        VStack(spacing: 16) {
            // SF Symbol (Apple's built-in vector font glyph) that updates with the extension status.
            Image(systemName: statusSymbolName)
                .font(.system(size: 56))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(statusColor)
                .frame(height: 64)

            VStack(spacing: 4) {
                Text("FB Reels Blocker")
                    .font(.title2.bold())

                // Reads CFBundleShortVersionString (VERSION.txt / MARKETING_VERSION)
                // and CFBundleVersion (BUILD_NUMBER / CURRENT_PROJECT_VERSION) from Info.plist.
                Text(versionText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            
            
            Text(statusMessage)
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            
            if(status == .enabled){
                HStack{
                    Image(systemName: "info.app.fill")
                        .font(.body)
                        .foregroundStyle(.yellow)
                        .padding()
                    Text("You do not need to run this dialog more than once. It's ok to quit now.")
                        .font(.body)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.leading)
                }
            }
            Button("Quit and Open Safari Settings…") {
                Task {
                    await openSafariExtensionSettings()
                }
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
        }
        .padding(32)
        .frame(width: 400)
        // `.task` runs automatically in an async context when the view first appears.
        .task {
            if shouldQuerySafari {
                await refreshExtensionStatus()
            }
        }
        // Re-check status if the user switches back to this app from Safari.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            if shouldQuerySafari {
                Task {
                    await refreshExtensionStatus()
                }
            }
        }
    }

    /// Formats the app's semver, numeric build number, and short git commit hash from Info.plist.
    private var versionText: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "<not set>"
        let build = info?["CFBundleVersion"] as? String ?? "<not set>"
        let commit = info?["GitCommitHash"] as? String ?? "<not set>"
        return "Version \(version) (\(build) · \(commit))"
    }

    private var statusSymbolName: String {
        switch status {
        case .checking:
            return "hourglass"
        case .enabled:
            return "checkmark.shield.fill"
        case .disabled:
            return "shield.slash.fill"
        case .unknown:
            return "questionmark.circle.fill"
        }
    }

    private var statusColor: Color {
        switch status {
        case .checking, .unknown:
            return .secondary
        case .enabled:
            return .green
        case .disabled:
            return .orange
        }
    }

    private var statusMessage: String {
        switch status {
        case .checking:
            return "Checking Safari extension status…"
        case .enabled:
            return "FB Reels Blocker is currently on. You can manage it in the Extensions section of Safari Settings."
        case .disabled:
            return "FB Reels Blocker is currently off. Turn it on in the Extensions section of Safari Settings."
        case .unknown:
            return "You can turn on FB Reels Blocker in the Extensions section of Safari Settings."
        }
    }

    /// Queries Safari for whether our bundled extension is currently enabled.
    /// `@MainActor` guarantees `status` is updated on the main thread after `await` resumes,
    /// without needing `DispatchQueue.main.async`.
    @MainActor
    private func refreshExtensionStatus() async {
        do {
            let state = try await SFSafariExtensionManager.stateOfSafariExtension(
                withIdentifier: extensionBundleIdentifier
            )
            status = state.isEnabled ? .enabled : .disabled
        } catch {
            status = .unknown
        }
    }

    /// Opens Safari directly to the Extensions settings pane and quits this host app.
    @MainActor
    private func openSafariExtensionSettings() async {
        try? await SFSafariApplication.showPreferencesForExtension(
            withIdentifier: extensionBundleIdentifier
        )
        NSApplication.shared.terminate(nil)
    }
}

// MARK: - Xcode Previews
// `#Preview` blocks render live inside Xcode's Canvas (Option+Cmd+Return) without
// building and running the whole app. We pass `shouldQuerySafari: false` so each
// preview stays locked to the state we want to inspect.

#Preview("Enabled") {
    ContentView(initialStatus: .enabled, shouldQuerySafari: false)
}

#Preview("Disabled") {
    ContentView(initialStatus: .disabled, shouldQuerySafari: false)
}

#Preview("Checking") {
    ContentView(initialStatus: .checking, shouldQuerySafari: false)
}




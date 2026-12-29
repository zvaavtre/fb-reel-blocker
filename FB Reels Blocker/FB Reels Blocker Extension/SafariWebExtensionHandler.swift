//
//  SafariWebExtensionHandler.swift
//  FB Reels Blocker Extension
//
//  Created by dave minnigerode on 12/29/26.
//
//  What is this file?
//  This is the native Swift side of the Safari Web Extension target (`.appex`).
//  If your extension's JavaScript ever calls `browser.runtime.sendNativeMessage(...)`
//  to run native macOS/Swift code, Safari routes that message here.
//
//  FB Reels Blocker does all of its work in `extension/content.js` and `content.css`
//  and doesn't need native messaging right now—this default handler is kept because
//  Safari's extension Info.plist expects a principal class conforming to
//  `NSExtensionRequestHandling`.
//

import SafariServices
import os.log

class SafariWebExtensionHandler: NSObject, NSExtensionRequestHandling {

    // Called by Safari whenever extension JavaScript sends a native message.
    func beginRequest(with context: NSExtensionContext) {
        let request = context.inputItems.first as? NSExtensionItem

        // Safari 17+ supports multiple browser profiles; extract the profile UUID if present.
        let profile: UUID?
        if #available(iOS 17.0, macOS 14.0, *) {
            profile = request?.userInfo?[SFExtensionProfileKey] as? UUID
        } else {
            profile = request?.userInfo?["profile"] as? UUID
        }

        // Extract the JSON payload sent from JavaScript.
        let message: Any?
        if #available(iOS 15.0, macOS 11.0, *) {
            message = request?.userInfo?[SFExtensionMessageKey]
        } else {
            message = request?.userInfo?["message"]
        }

        // Log the received message to Console.app for debugging.
        os_log(.default, "Received message from browser.runtime.sendNativeMessage: %@ (profile: %@)", String(describing: message), profile?.uuidString ?? "none")

        // Echo the message back to JavaScript as a response.
        let response = NSExtensionItem()
        if #available(iOS 15.0, macOS 11.0, *) {
            response.userInfo = [ SFExtensionMessageKey: [ "echo": message ] ]
        } else {
            response.userInfo = [ "message": [ "echo": message ] ]
        }

        // Tell Safari we're done handling this native request.
        context.completeRequest(returningItems: [ response ], completionHandler: nil)
    }

}

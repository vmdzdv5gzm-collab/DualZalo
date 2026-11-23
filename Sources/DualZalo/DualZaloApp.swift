import AppKit
import SwiftUI

final class DualZaloAppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }
}

@main
struct DualZaloApp: App {
    @NSApplicationDelegateAdaptor(DualZaloAppDelegate.self) private var appDelegate
    @StateObject private var store = ProfileStore()
    @StateObject private var webStore = DualWebSessionStore()

    var body: some Scene {
        Window("DualZalo", id: "dashboard") {
            MainDashboardView(store: store, webStore: webStore)
        }
        .defaultSize(width: 1060, height: 660)
        .windowToolbarStyle(.unified)

        MenuBarExtra("DualZalo", systemImage: "bubble.left.and.bubble.right.fill") {
            MenuBarPopupView(store: store)
        }
        .menuBarExtraStyle(.window)
    }
}

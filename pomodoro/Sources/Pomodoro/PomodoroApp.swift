import AppKit
import SwiftUI
import UserNotifications

@main
struct PomodoroApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var store = AppStore.shared

    init() {
        FontLoader.registerBundledFonts()
    }

    var body: some Scene {
        Window("Pomodoro", id: "main") {
            ContentView()
                .environmentObject(store)
                .environmentObject(store.engine)
                .environmentObject(store.stats)
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentMinSize)
        .commands {
            CommandMenu("Timer") {
                Button("Pause / Resume") { store.engine.toggle() }
                    .keyboardShortcut("p")
                Button("Skip to Next") { store.engine.skip() }
                    .keyboardShortcut("]")
                Button("Restart Current") { store.engine.restartSegment() }
                    .keyboardShortcut("r")
                Divider()
                Button("End Session") { store.engine.stop() }
                    .keyboardShortcut(".")
                Divider()
                Button("Study Log") { store.showingStats = true }
                    .keyboardShortcut("l")
            }
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    private var statusBar: StatusBarController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Menu bar item: drawn by us (not MenuBarExtra) so it can use Quicksand and the theme colors.
        statusBar = StatusBarController(store: .shared)

        // Needed when launched via `swift run` so the window comes to the front.
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)

        if Notifier.canUseNotificationCenter {
            UNUserNotificationCenter.current().delegate = self
            Notifier.requestPermission()
        }
    }

    /// Keep running in the menu bar when the window is closed.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    /// Show banners even while the app is in front.
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .list])
    }
}

enum Notifier {
    /// UNUserNotificationCenter only works inside a real .app bundle
    /// (it crashes under a bare `swift run` binary), so check first.
    static var canUseNotificationCenter: Bool {
        Bundle.main.bundleIdentifier != nil && Bundle.main.bundleURL.pathExtension == "app"
    }

    static func requestPermission() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    static func post(title: String, body: String, sound: Bool) {
        if sound { NSSound(named: NSSound.Name("Glass"))?.play() }

        guard canUseNotificationCenter else {
            NSApp.requestUserAttention(.informationalRequest)  // bounce the Dock icon instead
            return
        }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }
}

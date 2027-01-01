import AppKit
import ServiceManagement
import UserNotifications

/// Posts "new models" notifications and brings the app forward when one is clicked.
@MainActor
final class Notifier: NSObject, UNUserNotificationCenterDelegate {
    static let shared = Notifier()

    /// Opens the model a notification was about.
    var open: (String) -> Void = { _ in }

    func setUp() { UNUserNotificationCenter.current().delegate = self }

    enum Permission { case granted, denied, unanswered }

    /// Asks macOS the first time. macOS asks only once, in a banner at the top right; closing it counts as a no.
    func requestPermission() async -> Permission {
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
        return await permission()
    }

    func permission() async -> Permission {
        switch await UNUserNotificationCenter.current().notificationSettings().authorizationStatus {
        case .authorized, .provisional: .granted
        case .notDetermined: .unanswered
        default: .denied
        }
    }

    static func openSystemSettings() {
        let id = Bundle.main.bundleIdentifier ?? ""
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension?id=\(id)")!)
    }

    func post(_ items: [Item]) {
        guard let first = items.first else { return }
        let c = UNMutableNotificationContent()
        if items.count == 1 {
            c.title = first.name
            c.subtitle = "\(first.category.rawValue) · \(first.org)"
            c.body = [first.license.label, first.size.map { "\($0) parameters" }, first.macReady ? "Mac-ready" : nil].compactMap { $0 }.joined(separator: " · ")
            c.userInfo = ["model": first.id]
        } else {
            c.title = "\(items.count) new models"
            c.body = items.prefix(4).map(\.name).joined(separator: ", ") + (items.count > 4 ? " and more" : "")
        }
        c.sound = .default
        let req = UNNotificationRequest(identifier: UUID().uuidString, content: c, trigger: nil)
        UNUserNotificationCenter.current().add(req)
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            didReceive response: UNNotificationResponse) async {
        let id = response.notification.request.content.userInfo["model"] as? String
        await MainActor.run { if let id { Self.shared.open(id) } else { Self.showMainWindow() } }
    }

    /// Re-opens the main window if it was closed (same as clicking the Dock icon).
    static func showMainWindow() {
        NSApp.activate()
        if let w = NSApp.windows.first(where: { $0.identifier?.rawValue.hasPrefix("main") == true && $0.isVisible }) {
            w.makeKeyAndOrderFront(nil)
        } else {
            NSWorkspace.shared.open(Bundle.main.bundleURL)
        }
    }
}

enum LoginItem {
    static var isOn: Bool { SMAppService.mainApp.status == .enabled }
    static func set(_ on: Bool) {
        if on { try? SMAppService.mainApp.register() } else { try? SMAppService.mainApp.unregister() }
    }
}

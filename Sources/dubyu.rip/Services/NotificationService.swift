import AppKit
import Foundation
import UserNotifications

/// Thin wrapper around UNUserNotificationCenter.
/// Notifications only work from a real `.app` bundle, so everything is a no-op under `swift run`.
@MainActor
final class NotificationService {
    static let shared = NotificationService()

    private var isAvailable: Bool {
        Bundle.main.bundleURL.pathExtension == "app" && Bundle.main.bundleIdentifier != nil
    }

    private var didRequestAuthorization = false

    func requestAuthorizationIfNeeded() {
        guard isAvailable, !didRequestAuthorization else { return }
        didRequestAuthorization = true
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    /// Posts a notification only while the app is in the background.
    func notify(title: String, body: String) {
        guard isAvailable, !NSApp.isActive else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request, withCompletionHandler: nil)
    }

    func playFinishSound() {
        NSSound(named: NSSound.Name("Glass"))?.play()
    }
}

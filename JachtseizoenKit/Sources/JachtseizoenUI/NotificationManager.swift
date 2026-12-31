import Foundation
import UserNotifications
import JachtseizoenCore

@MainActor
public final class NotificationManager {
    private var isAvailable: Bool {
        Bundle.main.bundleURL.pathExtension == "app"
    }

    public init() {}

    public func requestPermission() {
        guard isAvailable else { return }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
    }

    public func postLocalAlert(_ alert: GameAlert) {
        guard isAvailable else { return }
        let content = UNMutableNotificationContent()
        content.title = alert.title
        content.body = alert.body
        content.sound = (alert.severity == .urgent || alert.severity == .warning) ? .defaultCritical : .default

        let request = UNNotificationRequest(
            identifier: "jacht-\(alert.id)",
            content: content,
            trigger: nil
        )
        UNUserNotificationCenter.current().add(request)
    }
}

import AppKit
import Foundation
import UserNotifications

@MainActor
enum NotificationService {
    private static var currentSound: NSSound?

    static func requestPermission() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) {
            _, error in
            if let error {
                Log.error("notification permission request failed: \(error)", "notify")
            }
        }
    }

    static func sendStatusChanged(repo: RepoSummary, passed: Bool, playSound: Bool = true) {
        let content = UNMutableNotificationContent()
        content.title = passed ? "Checks Passed" : "Checks Failed"
        content.body = repo.fullName
        if playSound {
            if let sound = NSSound(named: passed ? "Glass" : "Basso") {
                currentSound = sound
                if !sound.play() {
                    Log.warn("notification sound could not be played", "notify")
                }
            } else {
                Log.warn("notification sound unavailable", "notify")
            }
        }
        content.sound = nil

        let request = UNNotificationRequest(
            identifier: "status-\(repo.fullName)-\(Date().timeIntervalSince1970)",
            content: content,
            trigger: nil
        )
        let requestID = request.identifier
        UNUserNotificationCenter.current().add(request) { error in
            if let error {
                Log.error("notification delivery failed id=\(requestID): \(error)", "notify")
            }
        }
    }
}

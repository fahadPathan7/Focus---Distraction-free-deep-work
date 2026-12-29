import AppKit
import UserNotifications

/// Schedules session-end notifications. They are scheduled when a session starts so they
/// fire on time even if the app is busy. Sound comes from `ChimePlayer`, not the notification.
final class NotificationScheduler: NSObject, EngineNotifying, UNUserNotificationCenterDelegate {
    private enum ID {
        static let focus = "focus-end"
        static let breakEnd = "break-end"
    }

    var subjectName: (UUID) -> String = { _ in "your topic" }
    /// Whether the running session is followed by a break.
    var hasBreak: () -> Bool = { true }
    /// The evening goals reminder was clicked.
    var onOpenGoals: () -> Void = {}
    private static let goalPrefix = "daily-goals-"

    private var center: UNUserNotificationCenter { .current() }

    func activate() {
        center.delegate = self
    }

    func requestAuthorization() {
        center.requestAuthorization(options: [.alert]) { _, error in
            if let error { Log.app.info("Notifications not authorized: \(error.localizedDescription, privacy: .public)") }
        }
    }

    func scheduleFocusEnd(at date: Date, run: FocusRun) {
        let content = UNMutableNotificationContent()
        content.title = "Focus session complete"
        let description = run.topics.changes.isEmpty ? subjectName(run.subjectID) : "focus"
        content.body = "Nice work. \(run.plannedMinutes) minutes of \(description)."
            + ((run.originalBreak.map { $0 > 0 } ?? hasBreak()) ? " Time for a break." : "")
        content.interruptionLevel = .timeSensitive
        add(ID.focus, content, at: date)
    }

    func scheduleBreakEnd(at date: Date) {
        let content = UNMutableNotificationContent()
        content.title = "Break's over"
        content.body = "Ready when you are."
        add(ID.breakEnd, content, at: date)
    }

    /// Replaces the pending goal reminders. `todayLeft` names what is still unticked today.
    func scheduleGoalReminders(at dates: [Date], todayLeft: [String]) {
        let prefix = Self.goalPrefix
        center.removePendingNotificationRequests(withIdentifiers: (0..<7).map { prefix + String($0) })
        for (index, date) in dates.prefix(7).enumerated() {
            let content = UNMutableNotificationContent()
            content.title = "Daily goals"
            content.body = StudyDay.of(date) == StudyDay.today && !todayLeft.isEmpty
                ? "Still to tick: \(todayLeft.joined(separator: ", "))"
                : "Tick off today's goals."
            add(prefix + String(index), content, at: date)
        }
    }

    func cancelAll() {
        center.removePendingNotificationRequests(withIdentifiers: [ID.focus, ID.breakEnd])
    }

    private func add(_ id: String, _ content: UNMutableNotificationContent, at date: Date) {
        let interval = max(1, date.timeIntervalSinceNow)
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: interval, repeats: false)
        center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger)) { error in
            if let error { Log.app.info("Notification not scheduled: \(error.localizedDescription, privacy: .public)") }
        }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .list]
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            didReceive response: UNNotificationResponse) async {
        guard response.notification.request.identifier.hasPrefix("daily-goals-") else { return }
        await MainActor.run { onOpenGoals() }
    }
}

/// Two soft, distinct chimes bundled with the app.
final class ChimePlayer {
    enum Kind: String {
        case focusEnd = "focus-end"
        case breakEnd = "break-end"
    }

    private var sounds: [Kind: NSSound] = [:]
    var isEnabled: () -> Bool = { true }

    func play(_ kind: Kind) {
        guard isEnabled() else { return }
        let sound = sounds[kind] ?? Bundle.main.url(forResource: kind.rawValue, withExtension: "wav")
            .flatMap { NSSound(contentsOf: $0, byReference: true) }
        guard let sound else { return }
        sounds[kind] = sound
        sound.volume = 0.7
        sound.stop()
        sound.play()
    }
}

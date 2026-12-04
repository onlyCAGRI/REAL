import AlarmKit
import AppIntents
import Foundation

// Compiled into the app and the widget extension (project.yml: AlarmShared): the alarm's metadata, which the snooze
// Live Activity (RealWidgets/AlarmLiveActivity.swift) draws from, and the intent behind its "Şimdi kapat" button.

/// What REAL puts on each system alarm. `title` and `english` are optional so alarms scheduled before they existed
/// still decode.
@available(iOS 26.0, *)
struct RealAlarmMetadata: AlarmMetadata {
    var reminderId: Int64
    var title: String?
    var english: Bool?
}

/// "Şimdi kapat" on the snooze countdown: the alarm does not ring again.
@available(iOS 26.0, *)
struct StopRealAlarmIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Alarmı kapat"

    @Parameter(title: "Alarm")
    var alarmId: String

    init() { alarmId = "" }
    init(alarmId: String) { self.alarmId = alarmId }

    func perform() async throws -> some IntentResult {
        if let id = UUID(uuidString: alarmId) { try? AlarmManager.shared.cancel(id: id) }
        return .result()
    }
}

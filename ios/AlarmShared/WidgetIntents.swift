import AppIntents
import Foundation

/// Liste (small): + opens REAL on a new card. A small widget takes no links, so this button leaves the request in the
/// widgets' queue (WidgetBridge.sync reads it as REAL comes forward) and opens REAL. Compiled into the app and the
/// widgets (like the alarm's intent), so the system can run it in REAL itself.
struct NewCardIntent: AppIntent {
    static var title: LocalizedStringResource = "Yeni kart"
    static var isDiscoverable = false
    static var openAppWhenRun = true
    /// The category's id, or 0 for home.
    @Parameter(title: "Kategori") var category: Int

    init() {}
    init(category: Int64?) { self.category = Int(category ?? 0) }

    func perform() async throws -> some IntentResult {
        WidgetData.queueNewCard(category: category > 0 ? Int64(category) : nil)
        // Run inside REAL while it was open: it reads the queue now instead of at its next activation.
        await MainActor.run { NotificationCenter.default.post(name: WidgetData.actionsQueued, object: nil) }
        return .result()
    }
}

import Foundation

/// Milliseconds since 1970, same unit the Android app stores, so payloads stay interchangeable.
typealias EpochMillis = Int64
/// Days since 1970-01-01 (java.time.LocalDate.toEpochDay).
typealias EpochDay = Int64

enum AttachmentType: String, Codable { case image = "IMAGE", file = "FILE", textSnippet = "TEXT_SNIPPET" }

struct ReminderAttachment: Codable, Identifiable, Hashable {
    var id: String
    var localPath: String = ""
    var type: AttachmentType = .image
    var mimeType: String? = nil
    var displayName: String? = nil
    var sizeBytes: Int64? = nil
    var text: String? = nil
    /// Snippet origin title; the retired "REAL_TEXT_BLOCK" text boxes are turned into stack cards on decode.
    var sourceTitle: String? = nil
    /// Text snippet origin (Android SnippetSource): "WHATSAPP_TEXT", "EMAIL_TEXT", "PLAIN_TEXT". Kept so an edit here
    /// never drops what Android set.
    var source: String? = nil
    var photoScale: Double? = nil
    var photoX: Double? = nil
    var photoY: Double? = nil
}

enum JournalMood: String, Codable, CaseIterable, Identifiable {
    case veryGood = "very_good", good, neutral, hard, bad, happy, excited, calm, tired, bored, stressed, angry, sad, low
    case fuckOff = "fuck_off"

    var id: String { rawValue }
    var label: String {
        switch self {
        case .veryGood: return t("Çok iyi")
        case .good: return t("İyi")
        case .neutral: return t("Normal")
        case .hard: return t("Zor")
        case .bad: return t("Kötü")
        case .happy: return t("Mutlu")
        case .excited: return t("Heyecanlı")
        case .calm: return t("Sakin")
        case .tired: return t("Yorgun")
        case .bored: return t("Sıkılmış")
        case .stressed: return t("Stresli")
        case .angry: return t("Sinirli")
        case .sad: return t("Üzgün")
        case .low: return t("Keyifsiz")
        case .fuckOff: return "F*ck off"
        }
    }
    var emoji: String {
        switch self {
        case .veryGood: return "😄"
        case .good: return "🙂"
        case .neutral: return "😐"
        case .hard: return "😣"
        case .bad: return "☹️"
        case .happy: return "😊"
        case .excited: return "🤩"
        case .calm: return "😌"
        case .tired: return "🥱"
        case .bored: return "😑"
        case .stressed: return "😰"
        case .angry: return "😠"
        case .sad: return "😢"
        case .low: return "😔"
        case .fuckOff: return "🖕"
        }
    }
}

struct ReminderJournal: Codable, Hashable {
    var mood: JournalMood?
    var text: String
    var createdAt: EpochMillis
    var updatedAt: EpochMillis
    /// Format bar styles over `text` (Android ReminderJournal.styles, stored as "styles").
    var styles: [BodySpan] = []
}

extension ReminderJournal {
    enum CodingKeys: String, CodingKey { case mood, text, createdAt, updatedAt, styles }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        mood = try c.decodeIfPresent(JournalMood.self, forKey: .mood)
        text = try c.decodeIfPresent(String.self, forKey: .text) ?? ""
        createdAt = try c.decode(EpochMillis.self, forKey: .createdAt)
        updatedAt = try c.decodeIfPresent(EpochMillis.self, forKey: .updatedAt) ?? createdAt
        styles = BodySpans.normalize((try? c.decodeIfPresent(StoredBodySpans.self, forKey: .styles))?.spans ?? [], text.utf16.count)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(mood, forKey: .mood)
        try c.encode(text, forKey: .text)
        try c.encode(createdAt, forKey: .createdAt)
        try c.encode(updatedAt, forKey: .updatedAt)
        if !styles.isEmpty { try c.encode(styles, forKey: .styles) }
    }
}

struct ChecklistItem: Codable, Identifiable, Hashable {
    var id: Int64
    var text: String
    var completedAt: EpochMillis? = nil

    var isCompleted: Bool { completedAt != nil }

    func toggled(now: EpochMillis = .now) -> ChecklistItem {
        var copy = self
        copy.completedAt = isCompleted ? nil : now
        return copy
    }
}

struct ReminderLocation: Codable, Hashable {
    var placeName: String
    var address: String = ""
    var latitude: Double? = nil
    var longitude: Double? = nil
    var mapsUrl: String? = nil
}

/// "Konuma varınca hatırlat" (LocationTrigger.kt): fires once on arriving at / leaving the place, then is cleared.
struct LocationTrigger: Codable, Hashable {
    var placeName: String
    var latitude: Double
    var longitude: Double
    var radiusMeters: Int = LocationTrigger.defaultRadius
    var onExit: Bool = false

    /// "Normal"; the composer map uses `preciseRadius` ("Hassas").
    static let defaultRadius = 250
    static let preciseRadius = 100
    static let radiusChoices = [100, 200, 500]

    var label: String { (onExit ? t("Ayrılınca · ") : t("Varınca · ")) + placeName }
}

/// One card inside a Card Stack (CardStackBlock.kt).
struct CardStackCard: Codable, Identifiable, Hashable {
    var id: String = UUID().uuidString
    var title: String = ""
    var body: String = ""
    var colorArgb: Int? = nil
    var imageUri: String? = nil
    var stackGroupId: String? = nil
    /// Format bar styles over `body` (UTF-16 ranges) and the stack's writing settings; both left out of JSON when empty.
    var bodyStyles: [BodySpan] = []
    var bodyFormat = BodyFormat()
}

extension CardStackCard {
    enum CodingKeys: String, CodingKey { case id, title, body, colorArgb, imageUri, stackGroupId, bodyStyles, bodyFormat }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        body = try c.decodeIfPresent(String.self, forKey: .body) ?? ""
        colorArgb = try c.decodeIfPresent(Int.self, forKey: .colorArgb)
        imageUri = try c.decodeIfPresent(String.self, forKey: .imageUri)
        stackGroupId = try c.decodeIfPresent(String.self, forKey: .stackGroupId)
        bodyStyles = BodySpans.normalize((try? c.decodeIfPresent(StoredBodySpans.self, forKey: .bodyStyles))?.spans ?? [], body.utf16.count)
        bodyFormat = (try? c.decodeIfPresent(BodyFormat.self, forKey: .bodyFormat)) ?? BodyFormat()
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(title, forKey: .title)
        try c.encode(body, forKey: .body)
        try c.encodeIfPresent(colorArgb, forKey: .colorArgb)
        try c.encodeIfPresent(imageUri, forKey: .imageUri)
        try c.encodeIfPresent(stackGroupId, forKey: .stackGroupId)
        if !bodyStyles.isEmpty { try c.encode(bodyStyles, forKey: .bodyStyles) }
        if !bodyFormat.isDefault { try c.encode(bodyFormat, forKey: .bodyFormat) }
    }
}

struct CardStackBlock: Codable, Hashable {
    var id: String = UUID().uuidString
    var prompt: String? = nil
    var cards: [CardStackCard] = []
    var createdAt: EpochMillis = .now
}

/// Who the card is with ("Annem ile", CardPerson.kt). A label on the card, it shares nothing by itself. `uid` and
/// `pictureVersion` are set when the person is one of the user's connections; without them the avatar is the name's
/// first letter.
struct CardPerson: Codable, Hashable {
    var name: String
    var uid: String? = nil
    var pictureVersion: Int64? = nil
}

extension CardPerson {
    enum CodingKeys: String, CodingKey { case name, personUid, uid, pictureVersion }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.decode(String.self, forKey: .name)
        uid = try c.decodeIfPresent(String.self, forKey: .personUid) ?? c.decodeIfPresent(String.self, forKey: .uid)
        pictureVersion = try c.decodeIfPresent(Int64.self, forKey: .pictureVersion)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(name, forKey: .name)
        try c.encodeIfPresent(uid, forKey: .personUid)
        try c.encodeIfPresent(pictureVersion, forKey: .pictureVersion)
    }
}

/// The REAL card. Field names and semantics mirror ReminderItem.kt.
struct ReminderItem: Codable, Identifiable, Hashable {
    var id: Int64
    var text: String
    var createdAt: EpochMillis
    var updatedAt: EpochMillis
    var completedAt: EpochMillis? = nil
    var isImportant: Bool = false
    var alertAt: EpochMillis? = nil
    /// Date-only planning. Keeps a calendar day without inventing a clock time.
    var plannedDateEpochDay: EpochDay? = nil
    /// Temporary rolling 24-hour focus bucket.
    var quick24HourUntilAt: EpochMillis? = nil
    var notifiedAlertAt: EpochMillis? = nil
    var accentStart: Int? = nil
    var accentEnd: Int? = nil
    var repeatRule: RecurrenceRule = .none
    var anchorAlertAt: EpochMillis? = nil
    var customCategoryId: Int64? = nil
    var isChecklist: Bool = false
    var checklistItems: [ChecklistItem] = []
    var sendImmediateNotification: Bool = true
    var referenceUrl: String? = nil
    var gradientBlendFraction: Double? = nil
    var customSolidColorArgb: Int? = nil
    var useDarkText: Bool = false
    var attachments: [ReminderAttachment] = []
    var journal: ReminderJournal? = nil
    var mood: JournalMood? = nil
    var location: ReminderLocation? = nil
    var cardStack: CardStackBlock? = nil
    var voiceRecordings: [ReminderVoiceRecording] = []
    var musicBlocks: [MusicBlock] = []
    var mediaBlocks: [MediaBlock] = []
    /// Oyun bloğu (own field; see CardGameBlock).
    var gameBlocks: [CardGameBlock] = []
    /// Who the card is with (JSON key "cardPeople"; distinct from planner `people`).
    var cardPeople: [CardPerson] = []
    var contentBlockLayout: [String: CardBlockPlacement] = [:]
    /// PlannerEventDetails.colorIndex (Takvim card pastel).
    var plannerColorIndex: Int?
    /// Weekday set for a WEEKLY repeat (bit0 = Monday ... bit6 = Sunday). 0 = plain single-day repeat.
    var repeatWeekdaysMask: Int = 0
    /// Inclusive last day of a repeat series. nil = repeats forever.
    var repeatUntilEpochDay: EpochDay? = nil
    /// Local epoch days of single occurrences deleted from a repeating series.
    var repeatSkippedEpochDays: [EpochDay] = []
    /// Planner metadata (PlannerEventDetails): duration and people.
    var durationMinutes: Int? = nil
    var people: [String] = []
    /// Detail block order (contentBlockOrder): keys like "text", "checklist", "photos:<id>".
    var contentBlockOrder: [String] = []
    /// When the event ends ("Bitiş"), possibly days later. Independent of [durationMinutes]: a 4-day course of 1 hour a
    /// day keeps "60 dk" and this end.
    var endAt: EpochMillis? = nil
    /// "Erken uyarı": a heads-up this many minutes before [alertAt] (5 dk … 30 gün). nil = none.
    var earlyAlertMinutes: Int? = nil
    /// Alarm: at [alertAt] the card rings as an alarm (AlarmKit on iOS 26+) instead of a plain notification.
    var isAlarm = false
    /// Konuma varınca hatırlat: the card notifies at a place instead of (or as well as) a time.
    var locationTrigger: LocationTrigger? = nil
    /// Ortak kategori: the card's server id when it lives in a shared category (never part of personal sync).
    var sharedCardId: String? = nil
    /// Who added it; shown bottom-right when it is someone else.
    var sharedAuthorUid: String? = nil
    var sharedAuthorName: String? = nil
    /// A card someone sent to this account: the sender's name and the share it came from (set by the server on
    /// delivery, kept through sync). The card detail shows who sent it, with Şikayet et and Engelle.
    var sentBy: String? = nil
    var shareOrigin: String? = nil
    /// Ayraç: not a card but a divider line in its category's list; `text` is its title (may be empty). It sits at its
    /// `createdAt` among the cards and stays out of every other list, count, alert and share.
    var isDivider = false
    /// Tamamlama notu: a short line left when the card was completed; shown under "Tamamlandı".
    var completionNote: String? = nil
    /// Kontrol ettir: someone (or you) asked for this card to be looked at; it glows for them until they open it.
    var checkRequest: CheckRequest? = nil

    init(id: Int64, text: String, createdAt: EpochMillis, updatedAt: EpochMillis? = nil) {
        self.id = id
        self.text = text
        self.createdAt = createdAt
        self.updatedAt = updatedAt ?? createdAt
    }

    var isCompleted: Bool { completedAt != nil }
    var hasRepeat: Bool { repeatRule != .none }

    /// ReminderTime.kt eventEndAt: a timed event with an end ("Bitiş"). From alertAt until this it reads "Devam ediyor",
    /// after it "Bitti · işaretle" and an end notification asks "Bitti mi?". Repeating cards keep their old look.
    var eventEndAt: EpochMillis? {
        guard let start = alertAt, let end = endAt, !hasRepeat, end > start else { return nil }
        return end
    }

    /// ReminderTime.kt runningSpan: the occurrence running at [now]. A one-off card runs from alertAt to eventEndAt; a
    /// repeating card ("her gün 9–10 spor") repeats its first occurrence's length (endAt − anchorAlertAt, at most a day)
    /// at each occurrence of its rule. iOS keeps alertAt on the series, so the occurrence comes from the rule itself.
    func runningSpan(at now: EpochMillis) -> (start: EpochMillis, end: EpochMillis)? {
        guard !isCompleted else { return nil }
        if !hasRepeat {
            guard let start = alertAt, let end = eventEndAt, now >= start, now < end else { return nil }
            return (start, end)
        }
        guard let first = anchorAlertAt ?? alertAt, let endAt else { return nil }
        let length = endAt - first
        guard length > 0, length <= 24 * 60 * 60_000 else { return nil }
        let windowStart = now - length
        if first > windowStart, first <= now,
           !repeatSkippedEpochDays.contains(Calendar.real.epochDay(ofMillis: first)) { return (first, first + length) }
        guard let start = Recurrence.nextRepeat(base: first, rule: repeatRule, weekdaysMask: repeatWeekdaysMask,
                                                untilEpochDay: repeatUntilEpochDay, after: windowStart,
                                                skipped: repeatSkippedEpochDays),
              start <= now else { return nil }
        return (start, start + length)
    }

    /// ReminderTime.kt conflictingCardIds — Çakışma: ids of open timed cards (REAL and phone calendar) whose times
    /// overlap, for occurrences not yet over. A card without an end is a moment: it overlaps only inside another's span
    /// or at the same start. All-day cards, dividers and done cards never count.
    static func conflictingIds(_ cards: [ReminderItem], now: EpochMillis) -> Set<Int64> {
        Set(conflictPairs(cards, now: now).flatMap { [$0.0.id, $0.1.id] })
    }

    /// conflictPartners: the cards [card] overlaps with, in time order ("Diş hekimi ile çakışıyor").
    static func conflictPartners(of card: ReminderItem, in cards: [ReminderItem], now: EpochMillis) -> [ReminderItem] {
        var seen = Set<Int64>()
        return conflictPairs(cards.filter { $0.id != card.id } + [card], now: now).compactMap { a, b in
            a.id == card.id ? b : b.id == card.id ? a : nil
        }.filter { seen.insert($0.id).inserted }
    }

    private static func conflictPairs(_ cards: [ReminderItem], now: EpochMillis) -> [(ReminderItem, ReminderItem)] {
        struct Span { let card: ReminderItem; let start: EpochMillis; let end: EpochMillis }
        let spans: [Span] = cards.compactMap { r in
            guard !r.isCompleted, !r.isDivider, let start = r.alertAt else { return nil }
            var length: EpochMillis = 0
            if !r.hasRepeat { length = max(0, (r.endAt ?? start) - start) }
            else if let end = r.endAt {
                let l = end - (r.anchorAlertAt ?? start)
                if l > 0 && l <= 24 * 60 * 60_000 { length = l }
            }
            let span = Span(card: r, start: start, end: start + length)
            return span.end >= now || span.start >= now - 60_000 ? span : nil
        }.sorted { $0.start < $1.start }
        var out: [(ReminderItem, ReminderItem)] = []
        for i in spans.indices {
            for j in (i + 1)..<spans.count {
                let a = spans[i], b = spans[j]
                if b.start > a.end { break }
                if a.card.id != b.card.id && (a.start == b.start || b.start < a.end) { out.append((a.card, b.card)) }
            }
        }
        return out
    }

    /// 0...1 through the running occurrence, or nil when nothing is running at [now].
    func ongoingProgress(at now: EpochMillis) -> Double? {
        guard let span = runningSpan(at: now) else { return nil }
        return Double(now - span.start) / Double(span.end - span.start)
    }

    /// The event's end passed and the card is still open: grey "Bitti · işaretle", not the red of an overdue alert.
    func hasEventEnded(at now: EpochMillis) -> Bool {
        guard !isCompleted, let end = eventEndAt else { return false }
        return now >= end
    }

    /// When the early warning for the current alert fires, or nil without one.
    var earlyAlertAt: EpochMillis? {
        guard let alertAt, let minutes = earlyAlertMinutes, (1...ReminderItem.maxEarlyAlertMinutes).contains(minutes) else { return nil }
        return alertAt - EpochMillis(minutes) * 60_000
    }
    static let maxEarlyAlertMinutes = 30 * 24 * 60

    func isNoAlert(now: EpochMillis = .now) -> Bool {
        CategoryRules.isNoAlert(completed: isCompleted, alertAt: alertAt, plannedDay: plannedDateEpochDay,
                                quickUntil: quick24HourUntilAt, categoryId: customCategoryId, now: now)
    }

    func isQuick24HourActive(now: EpochMillis = .now) -> Bool {
        CategoryRules.isQuick24HourActive(completed: isCompleted, until: quick24HourUntilAt, now: now)
    }

    func isIn24HourWindow(now: EpochMillis = .now, calendar: Calendar = .real) -> Bool {
        let today = calendar.epochDay(ofMillis: now)
        return CategoryRules.isIn24HourWindow(completed: isCompleted, alertAt: alertAt, plannedDay: plannedDateEpochDay,
                                              quickUntil: quick24HourUntilAt, now: now, todayEpochDay: today)
    }

    /// ReminderItem.toggleCompleted: repeating cards roll to their next occurrence instead of completing.
    func toggledCompleted(now: EpochMillis, calendar: Calendar = .real) -> ReminderItem {
        var copy = self
        copy.updatedAt = now
        if isCompleted {
            copy.completedAt = nil
            copy.notifiedAlertAt = nil
            return copy
        }
        if hasRepeat, let alertAt {
            if notifiedAlertAt != nil {
                copy.notifiedAlertAt = nil
                return copy
            }
            let anchor = anchorAlertAt ?? alertAt
            if let next = Recurrence.nextRepeat(base: anchor, rule: repeatRule, weekdaysMask: repeatWeekdaysMask,
                                                untilEpochDay: repeatUntilEpochDay, after: max(now, alertAt),
                                                skipped: repeatSkippedEpochDays, calendar: calendar) {
                copy.alertAt = next
                copy.anchorAlertAt = anchor
                copy.notifiedAlertAt = nil
                return copy
            }
        }
        copy.completedAt = now
        return copy
    }

    /// cardContentKeys: which detail blocks this card has, in natural order.
    func cardContentKeys(includeEmptyChecklist: Bool = false, includeVoiceRecorder: Bool = false, includeJournal: Bool = false) -> [String] {
        var keys = ["text"]
        if let stack = cardStack, !stack.cards.isEmpty { keys.append("card_stack") }
        if mood != nil { keys.append("mood") }
        if !checklistItems.isEmpty || includeEmptyChecklist { keys.append("checklist") }
        keys += attachments.filter { $0.type == .image }.map { "photos:\($0.id)" }
        keys += attachments.filter { $0.type != .image }.map { "files:\($0.id)" }
        if referenceUrl != nil { keys.append("files:reference") }
        if !voiceRecordings.isEmpty || includeVoiceRecorder { keys.append("voice") }
        keys += musicBlocks.map { "music:\($0.id)" }
        keys += mediaBlocks.map { "media:\($0.id)" }
        keys += gameBlocks.map { "game:\($0.id)" }
        if location != nil { keys.append("location") }
        // Hava durumu: added by itself when the card has a time (or a day) and a place with coordinates.
        if alertAt != nil || plannedDateEpochDay != nil, location?.latitude != nil, location?.longitude != nil { keys.append("weather") }
        if journal != nil || includeJournal { keys.append("journal") }
        return keys
    }

    /// resolveCardContentOrder: saved order first, new blocks appended.
    func resolvedBlockOrder(_ active: [String]) -> [String] {
        var ordered: [String] = []
        for key in contentBlockOrder {
            if active.contains(key) { if !ordered.contains(key) { ordered.append(key) } }
            else if !key.contains(":") { active.filter { $0.split(separator: ":").first.map(String.init) == key && !ordered.contains($0) }.forEach { ordered.append($0) } }
        }
        return ordered + active.filter { !ordered.contains($0) }
    }

    var gradientBlendResolved: Double { min(max(gradientBlendFraction ?? 0.5, 0), 1) }

    /// buildReminderShareText
    var shareText: String {
        guard isChecklist else { return text }
        let items = checklistItems.filter { !$0.text.trimmingCharacters(in: .whitespaces).isEmpty }
        guard !items.isEmpty else { return text }
        let lines = items.map { ($0.isCompleted ? "☑ " : "☐ ") + $0.text.trimmingCharacters(in: .whitespaces) }
        return text.trimmingCharacters(in: .whitespaces) + "\n\n" + lines.joined(separator: "\n")
    }
}

extension ReminderItem {
    // Codable that tolerates missing keys so older JSON (and Android exports) decode cleanly.
    enum CodingKeys: String, CodingKey {
        case id, text, createdAt, updatedAt, completedAt, isImportant, alertAt, plannedDateEpochDay,
             quick24HourUntilAt, notifiedAlertAt, accentStart, accentEnd, repeatRule, anchorAlertAt,
             customCategoryId, isChecklist, checklistItems, sendImmediateNotification, referenceUrl,
             gradientBlendFraction, customSolidColorArgb, useDarkText, attachments, journal, mood, location,
             cardStack, voiceRecordings, musicBlocks, mediaBlocks, gameBlocks, cardPeople, repeatWeekdaysMask, repeatUntilEpochDay, repeatSkippedEpochDays, durationMinutes, people, contentBlockOrder, contentBlockLayout, plannerColorIndex,
             endAt, earlyAlertMinutes, isAlarm, locationTrigger, sharedCardId, sharedAuthorUid, sharedAuthorName, sentBy, shareOrigin, isDivider, completionNote, checkRequest
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(Int64.self, forKey: .id)
        text = try c.decodeIfPresent(String.self, forKey: .text) ?? ""
        createdAt = try c.decodeIfPresent(EpochMillis.self, forKey: .createdAt) ?? .now
        updatedAt = try c.decodeIfPresent(EpochMillis.self, forKey: .updatedAt) ?? createdAt
        completedAt = try c.decodeIfPresent(EpochMillis.self, forKey: .completedAt)
        isImportant = try c.decodeIfPresent(Bool.self, forKey: .isImportant) ?? false
        alertAt = try c.decodeIfPresent(EpochMillis.self, forKey: .alertAt)
        plannedDateEpochDay = try c.decodeIfPresent(EpochDay.self, forKey: .plannedDateEpochDay)
        quick24HourUntilAt = try c.decodeIfPresent(EpochMillis.self, forKey: .quick24HourUntilAt)
        notifiedAlertAt = try c.decodeIfPresent(EpochMillis.self, forKey: .notifiedAlertAt)
        accentStart = try c.decodeIfPresent(Int.self, forKey: .accentStart)
        accentEnd = try c.decodeIfPresent(Int.self, forKey: .accentEnd)
        repeatRule = try c.decodeIfPresent(RecurrenceRule.self, forKey: .repeatRule) ?? .none
        anchorAlertAt = try c.decodeIfPresent(EpochMillis.self, forKey: .anchorAlertAt) ?? alertAt
        customCategoryId = try c.decodeIfPresent(Int64.self, forKey: .customCategoryId)
        isChecklist = try c.decodeIfPresent(Bool.self, forKey: .isChecklist) ?? false
        checklistItems = try c.decodeIfPresent([ChecklistItem].self, forKey: .checklistItems) ?? []
        sendImmediateNotification = try c.decodeIfPresent(Bool.self, forKey: .sendImmediateNotification) ?? true
        referenceUrl = try c.decodeIfPresent(String.self, forKey: .referenceUrl)
        gradientBlendFraction = try c.decodeIfPresent(Double.self, forKey: .gradientBlendFraction)
        customSolidColorArgb = try c.decodeIfPresent(Int.self, forKey: .customSolidColorArgb)
        useDarkText = try c.decodeIfPresent(Bool.self, forKey: .useDarkText) ?? false
        attachments = try c.decodeIfPresent([ReminderAttachment].self, forKey: .attachments) ?? []
        journal = try c.decodeIfPresent(ReminderJournal.self, forKey: .journal)
        mood = try c.decodeIfPresent(JournalMood.self, forKey: .mood)
        location = try c.decodeIfPresent(ReminderLocation.self, forKey: .location)
        cardStack = try c.decodeIfPresent(CardStackBlock.self, forKey: .cardStack)
        voiceRecordings = try c.decodeIfPresent([ReminderVoiceRecording].self, forKey: .voiceRecordings) ?? []
        musicBlocks = try c.decodeIfPresent([MusicBlock].self, forKey: .musicBlocks) ?? []
        mediaBlocks = try c.decodeIfPresent([MediaBlock].self, forKey: .mediaBlocks) ?? []
        gameBlocks = (try? c.decodeIfPresent([CardGameBlock].self, forKey: .gameBlocks)) ?? []
        cardPeople = (try? c.decodeIfPresent([CardPerson].self, forKey: .cardPeople)) ?? []
        repeatWeekdaysMask = try c.decodeIfPresent(Int.self, forKey: .repeatWeekdaysMask) ?? 0
        repeatUntilEpochDay = try c.decodeIfPresent(EpochDay.self, forKey: .repeatUntilEpochDay)
        repeatSkippedEpochDays = try c.decodeIfPresent([EpochDay].self, forKey: .repeatSkippedEpochDays) ?? []
        durationMinutes = try c.decodeIfPresent(Int.self, forKey: .durationMinutes)
        people = try c.decodeIfPresent([String].self, forKey: .people) ?? []
        contentBlockOrder = try c.decodeIfPresent([String].self, forKey: .contentBlockOrder) ?? []
        contentBlockLayout = try c.decodeIfPresent([String: CardBlockPlacement].self, forKey: .contentBlockLayout) ?? [:]
        plannerColorIndex = try c.decodeIfPresent(Int.self, forKey: .plannerColorIndex)
        endAt = try c.decodeIfPresent(EpochMillis.self, forKey: .endAt)
        earlyAlertMinutes = (try c.decodeIfPresent(Int.self, forKey: .earlyAlertMinutes)).flatMap { (1...ReminderItem.maxEarlyAlertMinutes).contains($0) ? $0 : nil }
        isAlarm = try c.decodeIfPresent(Bool.self, forKey: .isAlarm) ?? false
        locationTrigger = try? c.decodeIfPresent(LocationTrigger.self, forKey: .locationTrigger)
        sharedCardId = try c.decodeIfPresent(String.self, forKey: .sharedCardId)
        sharedAuthorUid = try c.decodeIfPresent(String.self, forKey: .sharedAuthorUid)
        sharedAuthorName = try c.decodeIfPresent(String.self, forKey: .sharedAuthorName)
        sentBy = ((try? c.decodeIfPresent(String.self, forKey: .sentBy)) ?? nil).flatMap { $0.isEmpty ? nil : $0 }
        shareOrigin = (try? c.decodeIfPresent(String.self, forKey: .shareOrigin)) ?? nil
        isDivider = try c.decodeIfPresent(Bool.self, forKey: .isDivider) ?? false
        completionNote = (try c.decodeIfPresent(String.self, forKey: .completionNote)).flatMap { $0.isEmpty ? nil : $0 }
        checkRequest = try? c.decodeIfPresent(CheckRequest.self, forKey: .checkRequest)
        migrateTextBoxesToCardStack()
    }

    /// The standalone text box is gone (withTextBoxesAsCardStacks on Android): each written box becomes a stack card,
    /// empty ones are dropped, and the box's place in the order goes to the stack.
    private mutating func migrateTextBoxesToCardStack() {
        let boxes = attachments.filter { $0.sourceTitle == "REAL_TEXT_BLOCK" }
        guard !boxes.isEmpty else { return }
        attachments.removeAll { $0.sourceTitle == "REAL_TEXT_BLOCK" }
        let cards = boxes.compactMap { box -> CardStackCard? in
            let body = (box.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !body.isEmpty else { return nil }
            let group = "tb" + String(box.id.filter { $0.isLetter || $0.isNumber || $0 == "_" || $0 == "-" }.prefix(70))
            return CardStackCard(id: box.id, body: body, stackGroupId: group)
        }
        let boxKeys = Set(boxes.map { "files:\($0.id)" })
        var order: [String] = []
        for key in contentBlockOrder {
            let mapped = boxKeys.contains(key) ? (cards.isEmpty && cardStack == nil ? nil : "card_stack") : key
            if let mapped, !order.contains(mapped) { order.append(mapped) }
        }
        contentBlockOrder = order
        for key in boxKeys {
            if let p = contentBlockLayout.removeValue(forKey: key), contentBlockLayout["card_stack"] == nil, !cards.isEmpty { contentBlockLayout["card_stack"] = p }
        }
        guard !cards.isEmpty else { return }
        var stack = cardStack ?? CardStackBlock()
        stack.cards += cards
        cardStack = stack
    }
}

/// Kontrol ettir (CheckRequest in ReminderItem.kt). `to`: uids in a shared category, "me" for your own cards, "*" for all
/// members but `from`. `at` identifies the request; `startEpochDay`: it glows from that day; `color`: nil = automatic.
struct CheckRequest: Codable, Hashable {
    static let me = "me"
    static let everyone = "*"
    var to: [String]
    var from: String?
    var at: EpochMillis
    var startEpochDay: Int64? = nil
    var color: Int? = nil
}

/// Where each Ayraç sits in a category's sorted `cards`: index → dividers drawn before cards[index] (index == count: after
/// the last card). Only the added-time orders show them (dividerSlots in ReminderItem.kt).
func dividerSlots(_ cards: [ReminderItem], _ dividers: [ReminderItem], sort: ReminderSortOrder) -> [Int: [ReminderItem]] {
    guard !dividers.isEmpty, sort == .recentlyAdded || sort == .oldestFirst else { return [:] }
    let newestFirst = sort == .recentlyAdded
    var out: [Int: [ReminderItem]] = [:]
    for d in dividers.sorted(by: { newestFirst ? $0.createdAt > $1.createdAt : $0.createdAt < $1.createdAt }) {
        let index = cards.firstIndex { c in c.id >= 0 && (newestFirst ? c.createdAt < d.createdAt : c.createdAt > d.createdAt) } ?? cards.count
        out[index, default: []].append(d)
    }
    return out
}

enum ReminderSortOrder: String, CaseIterable, Codable {
    case recentlyAdded, reminderTime, oldestFirst, nearestDate

    var label: String {
        switch self {
        case .recentlyAdded: return t("Son eklenen")
        case .reminderTime: return t("Hatırlatma saati")
        case .oldestFirst: return t("İlk eklenen")
        case .nearestDate: return t("En yakın tarih")
        }
    }
}

/// filterAndSortReminders
func filterAndSortReminders(_ reminders: [ReminderItem], colorFilter: Int? = nil, sort: ReminderSortOrder,
                            now: EpochMillis = .now, calendar: Calendar = .real) -> [ReminderItem] {
    var result = reminders
    if let colorFilter {
        result = colorFilter == -1
            ? result.filter { $0.accentStart == nil }
            : result.filter { $0.accentStart == colorFilter || $0.accentEnd == colorFilter }
    }
    switch sort {
    case .recentlyAdded:
        result.sort { $0.createdAt > $1.createdAt }
    case .oldestFirst:
        result.sort { ($0.createdAt, $0.id) < ($1.createdAt, $1.id) }
    case .nearestDate:
        func due(_ r: ReminderItem) -> EpochMillis? {
            r.alertAt ?? r.plannedDateEpochDay.map { calendar.startOfDayMillis(epochDay: $0) }
        }
        result.sort { a, b in
            let da = due(a), db = due(b)
            if (da == nil) != (db == nil) { return da != nil }
            let ka = da.map { abs($0 - now) } ?? 0, kb = db.map { abs($0 - now) } ?? 0
            if ka != kb { return ka < kb }
            return a.createdAt > b.createdAt
        }
    case .reminderTime:
        // "Tarihi en yakın üstte": by due (the alert, else the planned day, else today in the 24-hour bucket), not
        // by the alert alone; a planned-day card used to fall among the undated ones.
        result.sort { a, b in
            let x = HomeOrder.due(a, now: now, calendar: calendar), y = HomeOrder.due(b, now: now, calendar: calendar)
            if (x == nil) != (y == nil) { return x != nil }
            if let x, let y, x != y { return x < y }
            return a.createdAt > b.createdAt
        }
    }
    return result
}

extension EpochMillis {
    static var now: EpochMillis { EpochMillis(Date().timeIntervalSince1970 * 1000) }
    var date: Date { Date(timeIntervalSince1970: TimeInterval(self) / 1000) }
}

extension Date {
    var epochMillis: EpochMillis { EpochMillis(timeIntervalSince1970 * 1000) }
}

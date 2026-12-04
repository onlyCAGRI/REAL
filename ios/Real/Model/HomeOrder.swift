import Foundation

/// Home's card order (Android's new Home order): cards whose day is near "rise" above the undated ones.
///
/// - due: the alert time, else the start of the planned day, else today while the card is in the 24-hour bucket.
///   No due: undated.
/// - A card rises from [riseDays] days before its due day; an overdue one stays up until it is done or moved.
///   Repeating cards never rise. A phone-calendar card (negative id) rises only on its own day.
/// - "Son eklenen üstte/altta": risen cards by due, then undated cards in the picked order, then the other dated
///   cards (phone calendar included) by due. "Tarihi en yakın üstte": every dated card by due, undated last.
/// Home only: categories and search keep [filterAndSortReminders].
enum HomeOrder {
    static let riseDays = 3

    static func isCalendar(_ r: ReminderItem) -> Bool { r.id < 0 }

    static func due(_ r: ReminderItem, now: EpochMillis, calendar: Calendar) -> EpochMillis? {
        if let alertAt = r.alertAt { return alertAt }
        if let day = r.plannedDateEpochDay { return calendar.startOfDayMillis(epochDay: day) }
        if r.isQuick24HourActive(now: now) { return calendar.startOfDayMillis(epochDay: calendar.epochDay(ofMillis: now)) }
        return nil
    }

    static func rises(_ r: ReminderItem, now: EpochMillis, calendar: Calendar) -> Bool {
        guard !r.isCompleted, let due = due(r, now: now, calendar: calendar) else { return false }
        let day = calendar.epochDay(ofMillis: due), today = calendar.epochDay(ofMillis: now)
        if isCalendar(r) { return day == today }
        if r.hasRepeat { return false }
        return day <= today + EpochDay(riseDays)
    }

    private static func byDue(_ items: [ReminderItem], now: EpochMillis, calendar: Calendar) -> [ReminderItem] {
        items.sorted { a, b in
            let da = due(a, now: now, calendar: calendar) ?? .max, db = due(b, now: now, calendar: calendar) ?? .max
            if da != db { return da < db }
            if a.createdAt != b.createdAt { return a.createdAt > b.createdAt }
            return a.id > b.id
        }
    }

    private static func byAdded(_ items: [ReminderItem], newestFirst: Bool) -> [ReminderItem] {
        items.sorted { a, b in
            if a.createdAt != b.createdAt { return newestFirst ? a.createdAt > b.createdAt : a.createdAt < b.createdAt }
            return newestFirst ? a.id > b.id : a.id < b.id
        }
    }

    /// "Son eklenen üstte/altta". [mayRise] keeps a card that has just risen in its old place (among the dated ones)
    /// until Home lets it slide up; by default every rising card is up.
    static func addedOrder(_ items: [ReminderItem], newestFirst: Bool, now: EpochMillis, calendar: Calendar,
                           mayRise: (ReminderItem) -> Bool = { _ in true }) -> [ReminderItem] {
        var risen: [ReminderItem] = [], undated: [ReminderItem] = [], dated: [ReminderItem] = []
        for r in items {
            if rises(r, now: now, calendar: calendar) && mayRise(r) { risen.append(r) }
            else if due(r, now: now, calendar: calendar) == nil { undated.append(r) }
            else { dated.append(r) }
        }
        return byDue(risen, now: now, calendar: calendar) + byAdded(undated, newestFirst: newestFirst)
            + byDue(dated, now: now, calendar: calendar)
    }

    /// "Tarihi en yakın üstte": every dated card by due (the phone calendar merged in), undated ones last.
    static func dateOrder(_ items: [ReminderItem], now: EpochMillis, calendar: Calendar) -> [ReminderItem] {
        byDue(items.filter { due($0, now: now, calendar: calendar) != nil }, now: now, calendar: calendar)
            + byAdded(items.filter { due($0, now: now, calendar: calendar) == nil }, newestFirst: true)
    }
}

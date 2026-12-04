import SwiftUI
import UIKit
import Combine

/// Planner: "24 hour" (today header + the next 24 hours' cards) and "Takvim" (the month grid with the picked day's plans).
struct PlannerScreen: View {
    @Environment(ReminderStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Binding var path: [Route]
    @State private var selectedDay: Date
    @State private var addRequest: PlannerAddRequest?
    @State private var calendarConnection = CalendarConnection.shared
    @State private var externalDetail: CalendarOccurrence?
    @State private var now = Date()
    /// "Süre ekle" on a 24 hour card opens start / end / duration under it.
    @State private var durationEditorId: String?
    /// Last active Planner view mode: "hours_24" or the month ("monthly"; an older "daily" value also opens the month).
    @AppStorage("planner_view_mode") private var modeRaw = "hours_24"

    private let calendar = Calendar.real
    private let timer = Timer.publish(every: 60, on: .main, in: .common).autoconnect()

    init(path: Binding<[Route]>, initialDay: Date = Date()) {
        _path = path
        _selectedDay = State(initialValue: Calendar.real.startOfDay(for: initialDay))
    }

    /// Synthetic, negative-id card for a device calendar event (never stored).
    static func externalCard(_ o: CalendarOccurrence) -> ReminderItem {
        var r = ReminderItem(id: -Int64(abs(o.id.hashValue % 1_000_000_000) + 1), text: o.title, createdAt: o.start.epochMillis)
        if o.allDay { r.plannedDateEpochDay = Calendar.real.epochDay(of: o.start) }
        else {
            r.alertAt = o.start.epochMillis
            r.durationMinutes = min(1440, max(1, Int(o.end.timeIntervalSince(o.start) / 60)))
        }
        // Several days long (a race weekend): the month view joins its days.
        r.endAt = o.end.epochMillis
        r.customSolidColorArgb = argbInt(o.color)
        // "Kategorize et": shown in that category's colour (and inside it).
        r.customCategoryId = CalendarCategoryLinks.shared.categoryFor(o)
        return r
    }

    private static func argbInt(_ c: Color) -> Int {
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        UIColor(c).getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        let v = (0xFF << 24) | (Int(red * 255) << 16) | (Int(green * 255) << 8) | Int(blue * 255)
        return Int(Int32(truncatingIfNeeded: v))
    }

    private func openEvent(_ id: Int64, _ externals: [CalendarOccurrence]? = nil) {
        if id < 0 {
            let day = calendar.startOfDay(for: selectedDay)
            let list = externals ?? calendarConnection.occurrences(from: day, to: calendar.date(byAdding: .day, value: 1, to: day)!)
            externalDetail = list.first { Self.externalCard($0).id == id }
        } else {
            path.append(.detail(id))
        }
    }

    var body: some View {
        let today = calendar.startOfDay(for: now)
        // Every card the user scheduled in REAL is in its calendar and in "Next 24 hours". The category switch
        // "REAL takviminde göster" only decides which category cards the calendar lists.
        let calendarReminders = store.cards

        let isCalendar = modeRaw != "hours_24"
        ZStack {
            if isCalendar {
                // Takvim is the month: the grid and the picked day's plans. Category goals open from the category screen.
                PlannerMonthView(selectedDay: $selectedDay, today: today,
                                 externals: { from, to in calendarConnection.occurrences(from: from, to: to).map(Self.externalCard) },
                                 onOpenEvent: { openEvent($0) },
                                 onSwipeBack: { modeRaw = "hours_24" })
                    .transition(.asymmetric(insertion: .opacity.combined(with: .offset(x: 80)), removal: .opacity.combined(with: .offset(x: 80))))
            } else {
                hours24Content(reminders: calendarReminders)
                    .transition(.asymmetric(insertion: .opacity.combined(with: .offset(x: -80)), removal: .opacity.combined(with: .offset(x: -80))))
            }
        }
        .animation(.timingCurve(0.2, 0, 0, 1, duration: 0.28), value: modeRaw)
        .background(Color.black.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .safeAreaInset(edge: .top) { topBar(isCalendar: isCalendar) }
        .sheet(item: $externalDetail) { ExternalCalendarEventDetail(event: $0) }
        .task { calendarConnection.reconcile(store.cards) }
        .overlay {
            if let request = addRequest {
                PlannerEventEditor(request: request) { addRequest = nil }.id(request.id).zIndex(10)
            }
        }
        .onReceive(timer) { now = $0 }
        .simultaneousGesture(DragGesture(minimumDistance: 40).onEnded { value in
            guard abs(value.translation.width) > abs(value.translation.height) * 2 else { return }
            // Swipe between 24 hour and Takvim like Android; inside Takvim a swipe changes the day.
            if !isCalendar {
                if value.translation.width < 0 { modeRaw = "monthly" }
            } else if value.translation.width > 0 && value.startLocation.x < 40 {
                modeRaw = "hours_24"                     // edge swipe back; elsewhere the month grid swipes months
            }
        })
    }

    /// 24 hour view: PlannerTodayHeader (big dd.MM / month, world clocks) + "Next 24 hours" cards.
    private func hours24Content(reminders: [ReminderItem]) -> some View {
        let nowMs = now.epochMillis
        let end = nowMs + CategoryRules.rolling24HoursMillis
        let timed = Planner.events(reminders, rangeStart: nowMs, rangeEnd: end, calendar: calendar).filter { !$0.isDateOnly }
        let manual = reminders.filter { r in
            r.isQuick24HourActive(now: nowMs) && !(r.alertAt.map { $0 >= nowMs && $0 <= end } ?? false)
        }.map { PlannerEvent(reminder: $0, startMillis: $0.alertAt ?? $0.createdAt, isDateOnly: $0.alertAt == nil) }
        let todayDay = calendar.epochDay(of: now)
        let dateOnly = reminders.filter { !$0.isCompleted && $0.plannedDateEpochDay == todayDay && !$0.isQuick24HourActive(now: nowMs) }
            .map { PlannerEvent(reminder: $0, startMillis: calendar.startOfDayMillis(epochDay: todayDay), isDateOnly: true) }
        // Timed plans first, nearest at the top; all-day / 24 hour cards follow below them.
        let items = (manual + dateOnly + timed).sorted {
            ($0.isDateOnly ? 1 : 0, $0.startMillis, $0.reminder.id) < ($1.isDateOnly ? 1 : 0, $1.startMillis, $1.reminder.id)
        }
        let next = items.first { !$0.isDateOnly && $0.startMillis >= nowMs }?.startMillis
        return ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                PlannerTodayHeader(now: now)
                Color.clear.frame(height: 10)
                VStack(alignment: .leading, spacing: 4) {
                    Text(t("Sonraki 24 saat")).font(RealType.editorialItem).kerning(-1).foregroundStyle(Color(argb: 0xFFF3F1F4))
                    Text(next24Summary(count: items.count, next: next)).font(RealFont.inter(13)).foregroundStyle(Color(argb: 0xFF8C8C95))
                }
                .padding(.horizontal, 6).padding(.vertical, 8)
                if items.isEmpty {
                    Text(t("Önündeki 24 saatte etkinlik yok."))
                        .font(RealFont.inter(14)).foregroundStyle(Color(argb: 0xFF8E8E93))
                        .frame(maxWidth: .infinity).padding(.vertical, 32)
                } else {
                    VStack(spacing: 14) {
                        ForEach(items) { event in
                            VStack(spacing: 0) {
                                PlannerNext24Card(event: event, categories: store.categories, ownerName: store.ownerName, now: now,
                                                  onDurationTap: event.reminder.id < 0 ? nil : {
                                                      withAnimation(.timingCurve(0.16, 1, 0.3, 1, duration: 0.26)) {
                                                          durationEditorId = durationEditorId == event.id ? nil : event.id
                                                      }
                                                  })
                                    .onTapGesture { openEvent(event.reminder.id) }
                                if durationEditorId == event.id {
                                    PlannerInlineEventEditor(reminderId: event.reminder.id)
                                        .transition(.opacity.combined(with: .move(edge: .top)))
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 2).padding(.vertical, 8)
                }
                Color.clear.frame(height: 40)
            }
            .padding(.horizontal, 12)
        }
    }

    private func next24Summary(count: Int, next: EpochMillis?) -> String {
        if count == 0 { return t("Plan yok") }
        let plans = count == 1 ? t("1 plan") : t("{0} plan", count)
        guard let next else { return plans }
        let minutes = max(0, (next - now.epochMillis) / 60_000)
        let countdown = minutes < 1 ? t("şimdi")
            : (minutes < 60 ? t("{0} dk", minutes) : t("{0} sa {1} dk", minutes / 60, String(format: "%02d", minutes % 60)))
        return "\(plans)  ·  " + t("sıradaki {0} sonra", countdown)
    }

    /// Glass back · "24 hour | Takvim" segmented · + (PlannerScreen.kt chrome).
    private func topBar(isCalendar: Bool) -> some View {
        HStack(spacing: 8) {
            Button { dismiss() } label: {
                RealSymbol("chevron.left", size: 19.5).foregroundStyle(.white)
                    .frame(width: 44, height: 44).liquidGlass(Circle())
            }
            .accessibilityLabel(t("Önceki görünüme dön"))
            LiquidSegmentedControl(labels: ["24 hour", t("Takvim")], selected: Binding(
                get: { isCalendar ? 1 : 0 },
                set: { modeRaw = $0 == 1 ? "monthly" : "hours_24" }))
                .frame(height: 44)
            Button {
                let base = Date().addingTimeInterval(3600)
                addRequest = PlannerAddRequest(day: isCalendar ? selectedDay : base, hour: calendar.component(.hour, from: base))
            } label: {
                RealSymbol("plus", size: 20.7).foregroundStyle(.white)
                    .frame(width: 44, height: 44).liquidGlass(Circle())
            }
            .padding(.leading, 2)
            .accessibilityLabel(t("Yeni etkinlik ekle"))
        }
        .padding(.horizontal, 14)
        .padding(.top, 10).padding(.bottom, 6)
        .background(LinearGradient(colors: [.black, .black.opacity(0.85), .black.opacity(0)], startPoint: .top, endPoint: .bottom).ignoresSafeArea())
    }

}

struct PlannerAddRequest: Identifiable {
    let id = UUID()
    let day: Date
    let hour: Int?
}

/// PlannerTodayHeader: weekday, giant "dd.MM" + month, divider, Türkiye / Almanya clocks.
struct PlannerTodayHeader: View {
    let now: Date

    var body: some View {
        let cal = Calendar.real
        let c = cal.dateComponents([.day, .month], from: now)
        let months = ["OCA", "ŞUB", "MAR", "NİS", "MAY", "HAZ", "TEM", "AĞU", "EYL", "EKİ", "KAS", "ARA"].map { t($0) }
        HStack(alignment: .center, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                Text(cal.isoWeekday(of: now).full).font(RealFont.inter(14)).foregroundStyle(Color(argb: 0xFF8C8C95)).padding(.bottom, 8)
                Text(String(format: "%02d.%02d", c.day ?? 1, c.month ?? 1)).font(RealFont.inter(58)).kerning(-2.6)
                    .foregroundStyle(Color(argb: 0xFFF3F1F4)).lineLimit(1)
                Text(months[(c.month ?? 1) - 1]).font(RealFont.inter(58)).kerning(-2.2).foregroundStyle(Color(argb: 0xFFF3F1F4))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Rectangle().fill(Color(argb: 0xFF3A3A42)).frame(width: 1, height: 98)
            VStack(alignment: .leading, spacing: 18) {
                clock("Europe/Istanbul", t("Türkiye"))
                clock("Europe/Berlin", t("Almanya"))
            }
            .frame(width: 118, alignment: .leading)
            .padding(.leading, 18)
        }
        .padding(.horizontal, 12).padding(.vertical, 22)
    }

    private func clock(_ zone: String, _ label: String) -> some View {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: zone) ?? .current
        let c = cal.dateComponents([.hour, .minute], from: now)
        return VStack(alignment: .leading, spacing: 0) {
            Text(String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)).font(RealFont.inter(22)).kerning(-0.6).foregroundStyle(Color(argb: 0xFFF3F1F4))
            Text(label).font(RealFont.inter(12)).foregroundStyle(Color(argb: 0xFF85858E))
        }
    }
}

/// PlannerNext24Card: pastel card, title + owner avatar, Start · duration pill · End, progress while running.
struct PlannerNext24Card: View {
    let event: PlannerEvent
    let categories: [CustomCategory]
    let ownerName: String
    let now: Date
    /// "Süre ekle" opens the start / end / duration editor under the card instead of opening the card.
    var onDurationTap: (() -> Void)? = nil

    private static func amPm(_ millis: EpochMillis) -> String {
        let c = Calendar.real.dateComponents([.hour, .minute], from: millis.date)
        let hour = c.hour ?? 0
        if !I18n.isEnglish { return String(format: "%02d:%02d", hour, c.minute ?? 0) }
        let h = hour == 0 ? 12 : (hour <= 12 ? hour : hour - 12)
        return String(format: "%d:%02d %@", h, c.minute ?? 0, hour < 12 ? "am" : "pm")
    }

    var body: some View {
        let surface = plannerCardColor(event.reminder, categories: categories)
        let end = event.endMillis
        let span: EpochMillis = (!event.isDateOnly && end != nil && end! > event.startMillis) ? end! - event.startMillis : 0
        let progress: Double = span > 0 ? min(max(Double(now.epochMillis - event.startMillis) / Double(span), 0), 1) : 0
        let ink = plannerInk(on: surface)
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                Text(event.reminder.text)
                    .font(RealType.editorialItem).kerning(-1)
                    .foregroundStyle(event.reminder.isCompleted ? ink.opacity(0.5) : ink)
                    .strikethrough(event.reminder.isCompleted)
                    .lineLimit(2)
                Spacer(minLength: 12)
                ProfileAvatar(name: ownerName, size: 32).overlay(Circle().strokeBorder(Color.white.opacity(0.7), lineWidth: 1.5))
            }
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(event.isDateOnly ? t("Tüm gün") : Self.amPm(event.startMillis)).font(RealFont.inter(22)).kerning(-0.6).foregroundStyle(ink).lineLimit(1)
                    Text(t("Başlangıç")).font(RealFont.inter(12)).foregroundStyle(ink.opacity(0.55))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Text(event.isDateOnly ? "24h" : (event.reminder.durationMinutes.map { t("{0} dk", $0) } ?? t("Süre ekle")))
                    .font(RealFont.inter(12)).foregroundStyle(ink.opacity(0.78))
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .background(RoundedRectangle(cornerRadius: 16).fill(ink.opacity(0.10)))
                    .padding(4).contentShape(Rectangle())
                    .onTapGesture { onDurationTap?() }
                    .allowsHitTesting(onDurationTap != nil)
                // Bitiş on a later day: the card keeps its own duration and names the last day under End.
                let lastDay: Date? = event.isMultiDay() ? event.lastDay() : nil
                let endTime: String = {
                    if !event.isDateOnly, let end { return Self.amPm(end) }
                    if lastDay != nil, !event.isDateOnly, let span = event.spanEndMillis { return Self.amPm(span) }
                    return "—"
                }()
                VStack(alignment: .trailing, spacing: 2) {
                    Text(endTime).font(RealFont.inter(22)).kerning(-0.6).foregroundStyle(ink).lineLimit(1)
                    Text(lastDay.map { t("Son gün {0} ", Calendar.real.component(.day, from: $0)) + $0.formatted(.dateTime.month(.abbreviated).locale(I18n.locale)) } ?? t("Bitiş"))
                        .font(RealFont.inter(12)).foregroundStyle(ink.opacity(0.55)).lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .padding(.top, 26)
            if span > 0 {
                Capsule().fill(ink.opacity(0.14)).frame(height: 4)
                    .overlay(alignment: .leading) { GeometryReader { g in Capsule().fill(ink).frame(width: g.size.width * progress) } }
                    .padding(.top, 18)
            }
        }
        .padding(22)
        .background(RoundedRectangle(cornerRadius: 32, style: .continuous).fill(surface))
        .contentShape(RoundedRectangle(cornerRadius: 32))
    }
}


/// "Süre ekle" on a 24 hour / month card: start, end and duration under it (PlannerInlineEventEditor.kt). Opens
/// without a bounce.
struct PlannerInlineEventEditor: View {
    let reminderId: Int64
    @Environment(ReminderStore.self) private var store
    @State private var showStart = false
    @State private var showEnd = false
    @State private var startDraft = ScheduleDraft()
    @State private var endDraft = ScheduleDraft()

    var body: some View {
        let item = store.reminder(reminderId)
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                tile(t("Başlangıç"), item?.alertAt.map { RealDates.time($0.date) } ?? t("Saat ekle")) {
                    if let item { startDraft = ScheduleDraft(from: item) }
                    withoutAnimation { showStart = true }
                }
                tile(t("Bitiş"), item?.endAt.map { RealDates.reminder($0) } ?? (item?.durationMinutes.flatMap { d in item?.alertAt.map { RealDates.time(($0 + EpochMillis(d) * 60_000).date) } } ?? t("Bitiş ekle"))) {
                    var d = ScheduleDraft()
                    d.date = (item?.endAt ?? item?.alertAt.map { $0 + EpochMillis((item?.durationMinutes ?? 60)) * 60_000 })?.date
                    d.hasTime = true
                    endDraft = d
                    withoutAnimation { showEnd = true }
                }
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach([30, 45, 60, 90, 120, 150, 180], id: \.self) { mins in
                        let sel = item?.durationMinutes == mins
                        Button { store.mutate(reminderId) { $0.durationMinutes = sel ? nil : mins } } label: {
                            Text("\(mins) dk").font(RealFont.inter(12, sel ? .semibold : .regular))
                                .foregroundStyle(sel ? Color.black : .white.opacity(0.8))
                                .padding(.horizontal, 12).padding(.vertical, 8)
                                .background(Capsule().fill(sel ? Color.white : .white.opacity(0.07)))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(LiquidGlassTokens.contentColor))
        .padding(.top, 8)
        .realOverlay(isPresented: $showStart) { ScheduleSheet(draft: $startDraft) }
        .realOverlay(isPresented: $showEnd) { ScheduleSheet(draft: $endDraft, showTiming: false) }
        .onChange(of: startDraft) { _, d in
            guard d.date != nil else { return }
            store.mutate(reminderId) { d.apply(to: &$0) }
        }
        .onChange(of: endDraft) { _, d in
            store.mutate(reminderId) { r in
                let start = r.alertAt ?? r.plannedDateEpochDay.map { Calendar.real.startOfDayMillis(epochDay: $0) } ?? 0
                r.endAt = d.date.map(\.epochMillis).flatMap { $0 > start ? $0 : nil }
            }
        }
    }

    private func tile(_ label: String, _ value: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 2) {
                Text(label).font(RealFont.inter(10)).foregroundStyle(.white.opacity(0.5))
                Text(value).font(RealFont.inter(15, .medium)).foregroundStyle(.white).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12).padding(.vertical, 9)
            .background(RoundedRectangle(cornerRadius: 14).fill(.white.opacity(0.055)))
        }
        .buttonStyle(.plain)
    }
}

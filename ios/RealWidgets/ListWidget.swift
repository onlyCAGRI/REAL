import AppIntents
import SwiftUI
import WidgetKit

// MARK: Liste (Kategori and Liste in one)

/// What the widget lists: Kartlarım ("home") or a category ("custom:12"). The type, the query and the intent keep the
/// old Kategori widget's names, so the Kategori widgets already on Home Screens keep their category.
struct CategoryEntity: AppEntity {
    let id: String
    let title: String

    static let home = "home"
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Kaynak"
    static var defaultQuery = CategoryQuery()
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(title)") }
}

struct CategoryQuery: EntityQuery {
    private func all() -> [CategoryEntity] {
        let data = WidgetData.read()
        return [CategoryEntity(id: CategoryEntity.home, title: data.isEnglish ? "My Cards" : "Kartlarım")]
            + data.categories.map { CategoryEntity(id: $0.id, title: $0.title) }
    }
    func entities(for identifiers: [String]) async throws -> [CategoryEntity] { all().filter { identifiers.contains($0.id) } }
    func suggestedEntities() async throws -> [CategoryEntity] { all() }
    /// A new widget shows the first category (as Kategori did), Kartlarım when there is none.
    func defaultResult() async -> CategoryEntity? { all().dropFirst().first ?? all().first }
}

/// Liste's surface: the source's colour filling the widget, a glow of it from the corner, or the plain surface.
enum ListSurface: String, AppEnum {
    case color, glow, plain

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Zemin"
    static var caseDisplayRepresentations: [ListSurface: DisplayRepresentation] = [
        .color: "Renkli",
        .glow: "Işıma",
        .plain: "Düz"
    ]
}

struct SelectCategoryIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Liste"
    static var description = IntentDescription("Kartlarım ya da bir kategori, ve zemin.")
    @Parameter(title: "Kaynak") var category: CategoryEntity?
    @Parameter(title: "Zemin", default: .color) var surface: ListSurface

    init() {}
}

/// Kartlarım or one category as a list, small, medium or large: one header (title, "N açık", +) and one row style,
/// each size showing as many rows as it holds. The header opens the source in REAL, a row its card, the ring ticks
/// it and + starts a new card there.
///
/// Kind "RealCategory" is the old Kategori widget's (on TestFlight since mid-November); the newer Liste ("RealList")
/// is gone, and the Liste widgets placed with it leave the Home Screen.
struct ListWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "RealCategory", intent: SelectCategoryIntent.self,
                               provider: ConfiguredProvider<SelectCategoryIntent> { config, entry, preview in
                                   // The gallery's example draws invented data: show its first category.
                                   entry.categoryId = preview ? nil : config.category?.id
                                   entry.listSurface = config.surface
                               }) { entry in
            ListWidgetView(entry: entry)
                .environment(\.locale, entry.locale)
                .containerBackground(for: .widget) { ListTheme(entry).background }
        }
        .configurationDisplayName("Liste")
        .description("Kartlarım ya da bir kategori, liste hâlinde. Tik ile tamamla, + ile yeni kart.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
        .contentMarginsDisabled()
    }
}

/// The source's colours and the inks that read on them; every size draws with the same theme.
struct ListTheme {
    /// The picked category; Kartlarım for "home" or a deleted category. No pick yet is the first category.
    let category: WidgetData.Category?
    let start: Color
    let end: Color
    let surface: ListSurface
    let ink: Color
    let sub: Color
    let hair: Color
    let ring: Color
    let plusFill: Color
    let plusInk: Color

    /// Kartlarım's colour: the app's default category colour into the widgets' blue.
    static let homeStart = Int(UInt32(0xFF233F73))
    static let homeEnd = Int(UInt32(0xFF2E8BFF))

    static func category(_ entry: RealEntry) -> WidgetData.Category? {
        guard let id = entry.categoryId else { return entry.data.categories.first }
        return entry.data.categories.first { $0.id == id }
    }

    /// The widgets' own surface and inks, for lists inside other widgets (Kartlarım, Takvim's day).
    static var plain: ListTheme { ListTheme(category: nil, surface: .plain) }

    init(_ entry: RealEntry) { self.init(category: Self.category(entry), surface: entry.listSurface) }

    private init(category: WidgetData.Category?, surface: ListSurface) {
        let a = category?.start ?? Self.homeStart
        let b = category?.end ?? Self.homeEnd
        self.category = category
        start = Color(argb: a)
        end = Color(argb: b)
        self.surface = surface
        if surface == .color {
            // Dark text on a light colour, as categoryForeground decides in the app.
            ink = (widgetLuminance(a) + widgetLuminance(b)) / 2 > 0.42 ? Color(hex: 0xFF101010) : .white
            sub = ink.opacity(0.74)
            hair = ink.opacity(0.2)
            ring = ink.opacity(0.85)
            plusFill = ink
            plusInk = ink == .white ? start : end
        } else {
            ink = WColor.text
            sub = WColor.sub
            hair = WColor.hair
            ring = WColor.circle
            plusFill = WColor.plusFill
            plusInk = WColor.plusInk
        }
    }

    @ViewBuilder var background: some View {
        switch surface {
        case .color:
            // CategoryTileView: the colour's gradient over 14151C.
            ZStack {
                Color(hex: 0xFF14151C)
                LinearGradient(colors: [start, end], startPoint: .topLeading, endPoint: .bottomTrailing)
            }
        case .glow: WidgetSurface(glow: start == end ? start : end)
        case .plain: WidgetSurface()
        }
    }
}

struct ListWidgetView: View {
    let entry: RealEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        let theme = ListTheme(entry)
        let category = theme.category
        let cards = category.map { entry.cards(in: $0.id) } ?? entry.visible(entry.data.cards)
        let open = category?.open ?? entry.data.cards.filter { !$0.done }.count
        let localId = category.map { $0.id.replacingOccurrences(of: "custom:", with: "") }
        let rowHeight: CGFloat = family == .systemLarge ? 34 : 27
        let dated = family != .systemSmall
        let home = URL(string: localId.map { "real://widget/category/" + $0 } ?? "real://widget/home")!
        GeometryReader { geo in
            VStack(alignment: .leading, spacing: 0) {
                ListHeader(title: category?.title ?? entry.s("Kartlarım", "My Cards"),
                           count: entry.s("\(open) açık", "\(open) open"),
                           theme: theme, url: home, newCard: localId.flatMap { Int64($0) }, linked: dated)
                    .padding(.bottom, 6)
                if cards.isEmpty {
                    Text(category != nil ? entry.s("Bu kategoride açık kart yok.", "No open cards in this category.")
                                         : entry.s("Açık kart yok.", "No open cards."))
                        .font(.system(size: 13)).foregroundStyle(theme.sub).multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    // As many rows as the height holds under the header (a widget does not scroll).
                    let rows = max(1, Int((geo.size.height - 64) / rowHeight))
                    ForEach(cards.prefix(rows)) {
                        ListRow(card: $0, entry: entry, theme: theme, showCategory: category == nil, dated: dated, height: rowHeight)
                    }
                    Spacer(minLength: 0)
                }
            }
            .padding(.horizontal, 14).padding(.top, 12).padding(.bottom, 8)
        }
        .widgetURL(home)
    }
}

/// Title, "N açık" under it and the round +. On a plain surface a dot of the source's colour leads the title.
struct ListHeader: View {
    let title: String
    let count: String
    let theme: ListTheme
    let url: URL
    /// The category's local id for +; nil is Kartlarım.
    let newCard: Int64?
    /// Medium and large take links; the small widget is one tap target (its widgetURL) and buttons.
    let linked: Bool

    var body: some View {
        HStack(spacing: 6) {
            if linked { Link(destination: url) { titles } } else { titles }
            Spacer(minLength: 0)
            plus
        }
    }

    private var titles: some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 5) {
                if theme.surface != .color { Circle().fill(theme.start == theme.end ? theme.start : theme.end).frame(width: 8, height: 8) }
                Text(title).font(.system(size: 17, weight: .bold)).foregroundStyle(theme.ink).lineLimit(1)
            }
            Text(count).font(.system(size: 12, weight: .semibold)).foregroundStyle(theme.sub).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }

    private var plus: some View { NewCardPlus(category: newCard, linked: linked, theme: theme) }
}

/// The round + that starts a new card in a category (nil: Kartlarım): a link where the widget can have links; the
/// small widget opens REAL through an intent.
struct NewCardPlus: View {
    let category: Int64?
    let linked: Bool
    var theme: ListTheme = .plain

    var body: some View {
        let disc = PlusDisc(size: 30, glyph: 15, fill: theme.plusFill, ink: theme.plusInk)
        if linked, let url = URL(string: "real://widget/new/" + (category.map { String($0) } ?? "home")) {
            Link(destination: url) { disc }
        } else {
            Button(intent: NewCardIntent(category: category)) { disc }.buttonStyle(.plain)
        }
    }
}

/// A row under a hairline: ring, title, then (medium and large) its time, "Gecikti · …" or "Sürüyor"; small marks a
/// running or late card with a dot instead. Kartlarım adds each card's category colour as a dot.
struct ListRow: View {
    let card: WidgetData.Card
    let entry: RealEntry
    let theme: ListTheme
    let showCategory: Bool
    let dated: Bool
    let height: CGFloat
    /// A list of one day (Takvim): the hour alone, never the day's name.
    var clockOnly = false

    var body: some View {
        let roomy = height > 30
        let late = entry.overdue(card)
        let running = card.running(at: entry.now)
        let tick: CGFloat = roomy ? 20 : 18
        HStack(spacing: 9) {
            // A phone-calendar event (negative id) has nothing to tick.
            if card.id > 0 {
                Button(intent: ToggleCardIntent(card: card.id)) { WidgetTick(done: card.done, size: tick, ring: theme.ring) }
                    .buttonStyle(.plain)
            } else {
                Color.clear.frame(width: tick, height: tick)
            }
            Link(destination: card.url) {
                HStack(spacing: 6) {
                    Text(card.title).font(.system(size: roomy ? 15 : 14)).foregroundStyle(theme.ink)
                        .strikethrough(card.done, color: theme.ink).lineLimit(1)
                    Spacer(minLength: 4)
                    if showCategory, let a = card.stripeA { dot(Color(argb: a)) }
                    if dated, let time = time(running: running, late: late) {
                        status(time, running: running, late: late)
                    } else if !dated, running || late {
                        dot(running ? WColor.green : WColor.late)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
            }
        }
        .frame(height: height)
        .overlay(alignment: .top) { Rectangle().fill(theme.hair).frame(height: 1) }
        .opacity(card.done ? 0.5 : 1)
    }

    private func time(running: Bool, late: Bool) -> String? {
        if running { return entry.s("Sürüyor", "Ongoing") }
        guard let time = clockOnly ? card.alertAt.map(entry.clock) : entry.shortTime(card) else { return nil }
        return late ? entry.s("Gecikti · ", "Late · ") + time : time
    }

    /// On the plain surfaces the status is green or orange text; on the source's colour (where orange may be the
    /// colour itself) it is the ink in a dark capsule with a status dot.
    @ViewBuilder private func status(_ text: String, running: Bool, late: Bool) -> some View {
        let flagged = running || late
        let label = Text(text).font(.system(size: 12.5, weight: flagged ? .semibold : .regular)).lineLimit(1)
        if theme.surface == .color {
            HStack(spacing: 4) {
                if flagged { Circle().fill(running ? WColor.green : WColor.late).frame(width: 6, height: 6) }
                label.foregroundStyle(flagged ? theme.ink : theme.sub)
            }
            .padding(.horizontal, flagged ? 7 : 0).padding(.vertical, flagged ? 1 : 0)
            .background { if flagged { Capsule().fill(Color.black.opacity(0.2)) } }
        } else {
            label.foregroundStyle(running ? WColor.green : late ? WColor.late : WColor.sub)
        }
    }

    /// A status or category dot, ringed in the ink so it shows on any colour.
    private func dot(_ color: Color) -> some View {
        Circle().fill(color).frame(width: 7, height: 7)
            .overlay { if theme.surface == .color { Circle().strokeBorder(theme.ink.opacity(0.7), lineWidth: 1) } }
    }
}

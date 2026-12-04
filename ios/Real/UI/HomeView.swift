import SwiftUI
import Combine
import UIKit

enum Route: Hashable {
    case category(ReminderCategory)
    case customCategory(Int64)
    case detail(Int64)
    case planner
    /// The planner opened on a day (local epoch day): Takvim widget's links.
    case plannerDay(Int)
    case goal(Int64)
    case module(String)
}

struct RootView: View {
    @Environment(ReminderStore.self) private var store
    @State private var path: [Route]
    @Namespace private var nav
    @State private var showWelcome = false
    /// Just signed in: the skeleton holds the home until the account's cards are back.
    @State private var restoreCover = false
    /// Cold start: the launch screen's "Real" slides into the header and the rows rise (StartupIntroOverlay).
    @State private var startupShown = !ProcessInfo.processInfo.arguments.contains("-REALNoStartup")
    /// Varınca / Ayrılınca notification tapped (or the developer test): the arrival focus screen.
    @State private var arrival: ArrivalFocusContext?
    @Environment(\.scenePhase) private var scenePhase

    init(initialPath: [Route] = []) {
        _path = State(initialValue: initialPath)
    }

    var body: some View {
        NavigationStack(path: $path) {
            HomeView(path: $path)
                .navigationDestination(for: Route.self) { route in
                    switch route {
                    case .category(let c): CategoryScreen(builtIn: c, customId: nil, path: $path).zoomDestination("cat-builtin:\(c.rawValue)", in: nav)
                    case .customCategory(let id): CategoryScreen(builtIn: nil, customId: id, path: $path).zoomDestination("cat-custom:\(id)", in: nav)
                    case .detail(let id): ReminderDetailView(reminderId: id, fromHome: path.count == 1).zoomDestination("card-\(id)", in: nav)
                    case .planner: PlannerScreen(path: $path)
                    case .plannerDay(let day): PlannerScreen(path: $path, initialDay: WidgetData.date(ofEpochDay: day))
                    case .goal(let id): PlannerGoalScreen(categoryId: id, path: $path).zoomDestination("goal-\(id)", in: nav)
                    case .module(let name):
                        if name == "Yaşam" {
                            YasamScreen(onOpenCard: { id in path.append(.detail(id)) }).toolbar(.hidden, for: .navigationBar)
                        } else if name == "Pano" {
                            PanoScreen()
                        } else if name == "Film" || name == "FilmDeck" || name == "Oyun" {
                            DiscoveryScreen(kind: name == "Oyun" ? .game : .film, startInDeck: name == "FilmDeck", onClose: {})
                                .toolbar(.hidden, for: .navigationBar)
                        } else if name == "Ayarlar" {
                            SettingsScreen(onBack: {}).toolbar(.hidden, for: .navigationBar)
                        } else if name == "Moods" {
                            MoodHistoryScreen(onAdd: {}).toolbar(.hidden, for: .navigationBar)
                        } else if name == "Kitaplar" {
                            BooksModuleScreen().toolbar(.hidden, for: .navigationBar)
                        } else if name == "Okuyucu" {
                            BooksModuleScreen(resumeBookId: "demo_txt").toolbar(.hidden, for: .navigationBar)
                        } else if name == "Su" {
                            WaterTrackerScreen().toolbar(.hidden, for: .navigationBar)
                        } else if name == "Adım" {
                            YasamStepsScreen(onClose: {}).toolbar(.hidden, for: .navigationBar)
                        } else if name == "Kahve" {
                            YasamCoffeeScreen(onClose: {}).toolbar(.hidden, for: .navigationBar)
                        } else if name == "Alkol" {
                            YasamAlcoholScreen(onClose: {}).toolbar(.hidden, for: .navigationBar)
                        } else if name == "Günlük" {
                            YasamJournalScreen(onClose: {}, onWrite: {}, onOpen: { _ in }).toolbar(.hidden, for: .navigationBar)
                        } else if name == "Puanla" {
                            RatingsScreen(onClose: {}).toolbar(.hidden, for: .navigationBar)
                        } else {
                            ModulePlaceholderScreen(name: name)
                        }
                    }
                }
        }
        .liftedTopSafeArea()
        .environment(\.navNamespace, nav)
        .tint(RealColors.accentBlue)
        .preferredColorScheme(.dark)
        .overlay {
            if startupShown && !showWelcome {
                StartupIntroOverlay { startupShown = false }
            }
        }
        .overlay {
            if RealPet.available && !startupShown && !showWelcome { RealPetLayer().ignoresSafeArea() }
        }
        .onChange(of: path, initial: true) { _, now in RealPet.shared.setHome(now.isEmpty) }
        .onChange(of: scenePhase) { _, now in RealPet.shared.scene(active: now == .active) }
        .overlay {
            if restoreCover {
                StartupSkeletonReveal(ready: { !AccountRestore.shared.running }) { restoreCover = false }
            }
        }
        .alert(t("Giriş yapıldı ama kartlar alınamadı. Hesap menüsünden yeniden deneyebilirsin."),
               isPresented: Binding(get: { AccountRestore.shared.failed && !restoreCover }, set: { AccountRestore.shared.failed = $0 })) {
            Button(t("Tamam"), role: .cancel) {}
        }
        .overlay {
            // WelcomeScreen on first launch (no name yet), like MainActivity.
            if showWelcome {
                WelcomeScreen { name in
                    store.setOwnerName(name)
                    restoreCover = AccountRestore.shared.coverPending
                    AccountRestore.shared.coverPending = false
                    withAnimation(.easeOut(duration: 0.35)) { showWelcome = false }
                }
                .transition(.opacity)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .realOpenReminder)) { note in
            if let ctx = ArrivalFocusContext(userInfo: note.userInfo ?? [:]), ctx.sample || store.reminder(ctx.id) != nil {
                arrival = ctx
            } else if let id = note.userInfo?["reminderId"] as? Int64, store.reminder(id) != nil {
                path.append(.detail(id))
            }
        }
        // The Kategori widget opens its category.
        .onReceive(NotificationCenter.default.publisher(for: .realOpenCategory)) { note in
            if let id = note.userInfo?["categoryId"] as? Int64, store.categories.contains(where: { $0.id == id }) {
                path = [.customCategory(id)]
            }
        }
        // The Takvim widget's month title and "+N daha": the planner on that day.
        .onReceive(NotificationCenter.default.publisher(for: .realOpenPlannerDay)) { note in
            if let day = note.userInfo?["day"] as? Int { path = [.plannerDay(day)] }
        }
        // The Liste widget's +: back to home, where the composer opens (ComposerBar takes the request).
        .onReceive(NotificationCenter.default.publisher(for: .realShowHome)) { _ in path = [] }
        .fullScreenCover(item: $arrival) { ctx in
            LocationArrivalFocusScreen(
                context: ctx,
                onOpenCard: {
                    closeArrival()
                    if !ctx.sample { path.append(.detail(ctx.id)) }
                },
                onClose: closeArrival
            )
            .environment(store)
            .presentationBackground(.clear)
        }
        .onAppear { ReminderStore.current = store }
        .task {
            // CI screenshot of a tip (RealUITests).
            guard ProcessInfo.processInfo.arguments.contains("-REALTipTest") else { return }
            try? await Task.sleep(for: .seconds(3))
            RealTips.shared.show("test", force: true)
        }
        .onAppear { if store.ownerName.trimmingCharacters(in: .whitespaces).isEmpty || ProcessInfo.processInfo.arguments.contains("-REALWelcome") { showWelcome = true } }
    }

    /// The focus screen already shrank into a dot itself; the cover leaves without its slide.
    private func closeArrival() {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) { arrival = nil }
    }
}

struct HomeView: View {
    @Environment(ReminderStore.self) private var store
    @Environment(BookStore.self) private var books
    @Environment(PanoStore.self) private var pano
    @Environment(\.navNamespace) private var nav
    @Binding var path: [Route]
    @State private var expanded = false
    /// Home "Tamamlandı": 2 + a 3rd under glass until "Daha fazla" opens 10, then 10 more each time.
    @State private var completedShown = 3
    @Environment(\.scenePhase) private var scenePhase
    @State private var selectedIds: Set<Int64> = []
    /// Kontrol ettir: the cards it is for and the people to pick from (nil = sheet closed).
    @State private var checkIds: Set<Int64> = []
    @State private var checkTargets: [CheckTarget]?
    @State private var editingBuiltIn: ReminderCategory?
    @State private var showNewCategory = false
    @State private var showSettings = false
    /// Back on Home from a pushed page: the dock waits for the zoom back to finish.
    @State private var dockReturning = false
    /// The home deck pager: the finger's sideways pull, each page's height and the deck's width.
    @State private var deckDrag: CGFloat = 0
    @State private var deckHeights: [CGFloat] = [0, 0]
    @State private var deckWidth: CGFloat = 360
    @State private var deckDragAxis: Axis?
    @State private var showAccountMenu = false
    @State private var showCategoryOrder = false
    @State private var showYasam = false
    @State private var showMeRename = false
    /// Custom categories picked with a long press on the deck (Android: selectedCategoryIds).
    @State private var selectedCategoryIds: Set<Int64> = []
    @State private var pressedTile: String?
    @State private var showPano = false
    /// Home deck page: 0 categories, 1 boards (swipe the deck sideways, HomeDeckDots under it).
    @State private var deckPage = ProcessInfo.processInfo.arguments.contains("panodeck") ? 1 : 0
    /// A board opened straight from the home deck; closing it comes back home.
    @State private var homeBoard: PanoBoard?

    /// A tapped Pano push: open its board (after a pull if this phone has not met the board yet).
    private func openPendingBoard() {
        guard let id = PanoStore.pendingOpen else { return }
        PanoStore.pendingOpen = nil
        if let board = pano.boards.first(where: { $0.id == id }) { homeBoard = board; return }
        Task { @MainActor in
            await pano.sync()
            homeBoard = pano.boards.first { $0.id == id }
        }
    }
    @State private var contextTarget: ContextCardType?
    @AppStorage("sort_order") private var homeSort = ReminderSortOrder.recentlyAdded.rawValue
    /// What the sort arrow now does, under it on the right; it fades after a moment.
    @State private var sortHint: (id: Int, text: String)?
    /// Cards already shown risen (HomeOrder): a card that rises later (also while the app was closed) appears in its
    /// old place first and slides up a moment after. Keys: "c:<card id>" or "e:<phone calendar event id>".
    @AppStorage("home_risen_shown_v1") private var risenShownRaw = ""
    /// "Yaklaşan N" beside "Kartlarım" while cards rise; it fades like the sort hint.
    @State private var riseHint: (id: Int, count: Int)?
    @AppStorage(HomeCardStyle.plainKey) private var plainCards = true
    @AppStorage(CalendarCards.homeDaysKey) private var calendarDays = 0
    @State private var externalDetail: CalendarOccurrence?
    /// "Kartlarım" swiped left: search the cards (hidden-from-Home categories too); the categories step aside meanwhile.
    @State private var searchOpen = false
    /// The composer is open: the page behind it dims (LiquidGlassTokens.openScrim).
    @State private var composerOpen = false

    private func setComposerOpen(_ open: Bool) {
        withAnimation(.easeOut(duration: 0.22)) { composerOpen = open }
    }

    private var composerScrim: some View {
        Color.black.opacity(composerOpen && path.isEmpty ? LiquidGlassTokens.openScrim : 0)
            .ignoresSafeArea()
            .allowsHitTesting(false)
    }
    @State private var searchQuery = ""
    private var keyboard: KeyboardWatcher { KeyboardWatcher.shared }

    /// "Ana sayfada göster" in Kategori düzeni (Android ui/home_category_preview_count_v1).
    @AppStorage("home_category_preview_count_v1") private var previewCount = 4

    var body: some View {
        let search = searchOpen ? searchQuery.trimmingCharacters(in: .whitespaces).lowercased(with: Locale(identifier: "tr_TR")) : ""
        let searching = !search.isEmpty
        let matches: (ReminderItem) -> Bool = { r in
            let tr = Locale(identifier: "tr_TR")
            return r.text.lowercased(with: tr).contains(search) || r.checklistItems.contains { $0.text.lowercased(with: tr).contains(search) } ||
                (store.category(r.customCategoryId)?.name.lowercased(with: tr).contains(search) ?? false)
        }
        let active = searching
            ? filterAndSortReminders(store.cards.filter { !$0.isCompleted && matches($0) }, sort: ReminderSortOrder(rawValue: homeSort) ?? .recentlyAdded)
            : filterAndSortReminders(store.homeActive(), sort: ReminderSortOrder(rawValue: homeSort) ?? .recentlyAdded)
        let completed = searching ? store.cards.inCategory(.completed).filter(matches) : store.homeCompleted()
        // Ayarlar → "Ana ekranda takvim": the phone calendar's next 7 / 14 days as cards too (categorized ones carry
        // their category stripe; hidden-from-home categories stay out).
        let hidden = Set(store.categories.filter(\.hideFromGeneralLists).map(\.id))
        let calendarItems = calendarDays > 0 ? CalendarCards.upcoming(days: calendarDays).filter { o in
            searching ? matches(CalendarCards.card(o)) : !(CalendarCategoryLinks.shared.categoryFor(o).map(hidden.contains) ?? false)
        } : []
        // Home's own order (HomeOrder): the cards and the phone calendar in one list; search keeps its old order.
        let home = homeRows(active: active, calendarItems: calendarItems, searching: searching)
        ScrollView {
            LazyVStack(spacing: 0) {
                header
                    .padding(.horizontal, 16)
                    .padding(.top, 20)
                    .padding(.bottom, 22)
                    .opacity(selectedIds.isEmpty ? 1 : 0)
                if !searchOpen { homeDeck.padding(.horizontal, 16).startupRise(0).zIndex(1).transition(.opacity) }
                // "Kartlarım" (swipe left to search) + the category screen's sort arrow: newest on top → newest at the
                // bottom → nearest date.
                HomeCardsSearchTitle(open: $searchOpen.animation(.timingCurve(0.2, 0, 0, 1, duration: 0.3)), query: $searchQuery,
                                     note: riseHint.map { String(format: t("Yaklaşan %lld"), $0.count) }) {
                    Button { changeHomeSort() } label: {
                        SortArrow(sort: ReminderSortOrder(rawValue: homeSort) ?? .recentlyAdded, fg: Color(argb: 0xFFF2F2F4))
                            .frame(width: 44, height: 44)
                    }
                    .accessibilityLabel(t("Sıralamayı değiştir"))
                }
                .padding(.leading, 18).padding(.trailing, 6).padding(.top, 12).padding(.bottom, 12)
                .startupRise(1)
                if let sortHint {
                    Text(sortHint.text).font(RealFont.inter(13, .medium)).foregroundStyle(Color(argb: 0xFFB8B9C2))
                        .frame(maxWidth: .infinity, alignment: .trailing)
                        .padding(.horizontal, 24).padding(.bottom, 12)
                        .transition(.opacity)
                        .task(id: sortHint.id) {
                            try? await Task.sleep(for: .seconds(1.6))
                            withAnimation(.easeOut(duration: 0.3)) { self.sortHint = nil }
                        }
                }
                if active.isEmpty && completed.isEmpty && calendarItems.isEmpty && searching {
                    Text(t("Bununla eşleşen kart yok")).font(RealFont.inter(14)).foregroundStyle(Color(argb: 0xFF888890)).padding(.top, 40)
                } else if active.isEmpty && completed.isEmpty {
                    Text(t("Bir REAL yaz, gerisini biz hatırlayalım."))
                        .font(RealType.cardTitle)
                        .foregroundStyle(RealColors.textMuted)
                        .padding(.top, 40)
                }
                if selectedIds.isEmpty && !searching {
                    HomeContextCard(onOpen: openContext)
                    if !ProcessInfo.processInfo.arguments.contains("-REALShowcase") { GuestBackupNudge(cardCount: store.reminders.count) }
                }
                ForEach(Array(home.rows.enumerated()), id: \.element.id) { index, row in
                    switch row {
                    case .card(let reminder): card(reminder, swipe: true, label: searching).startupRise(2 + index)
                    case .event(let o): eventCard(o)
                    }
                }
                if !completed.isEmpty {
                    SectionTitle(text: t("Tamamlandı")).padding(.top, 18)
                    let shown = Array(completed.prefix(completedShown))
                    let more = completed.count > completedShown
                    ForEach(Array(shown.enumerated()), id: \.element.id) { index, reminder in
                        if more && index == shown.count - 1 {
                            // The last card shown, while more remain, sits under glass with "Daha fazla" on it.
                            card(reminder, swipe: false)
                                .blur(radius: 6)
                                .opacity(0.5)
                                .allowsHitTesting(false)
                                // "Daha fazla" in the middle of the card (it used to sit on its top edge, against the dock).
                                .overlay {
                                    Button {
                                        withAnimation(.spring(duration: 0.35)) {
                                            completedShown = completedShown < 11 ? 11 : completedShown + 10
                                        }
                                    } label: {
                                        Text(t("Daha fazla")).font(RealFont.inter(14, .medium)).foregroundStyle(.white)
                                            .padding(.horizontal, 18).padding(.vertical, 9)
                                            .liquidGlass(Capsule(), role: .chrome)
                                    }
                                    .buttonStyle(.plain)
                                    .padding(.bottom, 8)   // the card's own bottom gap
                                }
                        } else {
                            card(reminder, swipe: false)
                        }
                    }
                }
                // While "Daha fazla" is up the list ends at the card under glass: no extra room to pull it further.
                if completed.count <= completedShown { Color.clear.frame(height: 140) }
            }
            .animation(.spring(duration: 0.35), value: home.rows.map(\.id))
        }
        // Cards that have just risen: a moment in their old place (after the launch intro), then they slide up.
        .task(id: home.newlyRisen.sorted().joined(separator: "|") + "/" + home.stale.sorted().joined(separator: "|")) {
            await settleRisen(home)
        }
        .task(id: riseHint?.id) {
            guard riseHint != nil else { return }
            try? await Task.sleep(for: .seconds(1.6))
            withAnimation(.easeOut(duration: 0.3)) { riseHint = nil }
        }
        .environment(\.cardConflicts, ReminderItem.conflictingIds(store.reminders + calendarItems.map(CalendarCards.card), now: .now))
        .scrollDismissesKeyboard(.interactively)
        .hideBottomScrollEdgeEffect()
        .onChange(of: path.isEmpty) { _, empty in
            guard empty else { return }
            dockReturning = true
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(340))
                withAnimation(.easeOut(duration: 0.24)) { dockReturning = false }
            }
        }
        .background(RealColors.background.ignoresSafeArea())
        // Open composer: the page dims under the dock (the dock is the safe-area inset, so it stays above this).
        .overlay { composerScrim }
        .safeAreaInset(edge: .bottom) {
            if !selectedCategoryIds.isEmpty {
                // Categories picked with a long press (Android): delete them, their cards stay without a category.
                SelectionBar(count: selectedCategoryIds.count, onStar: nil, onComplete: nil,
                             onDelete: {
                                 let ids = selectedCategoryIds
                                 selectedCategoryIds = []
                                 withAnimation(.spring(duration: 0.35)) { ids.forEach { store.deleteCategory($0, deleteReminders: false) } }
                             },
                             onCancel: { selectedCategoryIds = [] })
            } else if selectedIds.isEmpty {
                ComposerBar(defaultCategoryId: nil, isHome: true,
                            onOpenPlanner: { path.append(.planner) },
                            onOpenYasam: { withoutAnimation { showYasam = true } },
                            onOpenPano: { showPano = true },
                            onExpandedChange: setComposerOpen)
                    .realPetPerch("composer")
                    .startupRise(5)
                    // Out of the way while a card or category zooms open or back: the zooming page passed under it.
                    // It comes back once the card has landed.
                    .opacity(path.isEmpty && !dockReturning ? 1 : 0)
                    .allowsHitTesting(path.isEmpty)
                    // The fade belongs to the dock: drawn above every card (stacked category cards included) and
                    // below the composer, from above the dock down to the screen edge.
                    .background(alignment: .bottom) { BottomFade() }
            } else {
                SelectionBar(count: selectedIds.count,
                             onStar: {
                                 let allStarred = selectedIds.allSatisfy { store.reminder($0)?.isImportant == true }
                                 selectedIds.forEach { id in store.mutate(id) { $0.isImportant = !allStarred } }
                                 selectedIds = []
                             },
                             onComplete: { selectedIds.forEach(store.toggleCompleted); selectedIds = [] },
                             // As on Android: delete at once, "N kart silindi · Geri al" brings them back.
                             onDelete: { let ids = selectedIds; selectedIds = []; withAnimation(.spring(duration: 0.3)) { store.deleteWithUndo(ids) } },
                             onCancel: { selectedIds = [] },
                             onCheck: {
                                 let ids = selectedIds
                                 Task { checkTargets = await store.checkTargets(for: ids); checkIds = ids; selectedIds = [] }
                             })
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .onChange(of: path) { _, now in
            if now.contains(where: { if case .detail = $0 { return false } else { return true } }) { completedShown = 3 }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { completedShown = 3; pano.syncBeforeBackground() }
            // Profile picture for connected people (only uploads when it, or the photo-sharing switch, changed).
            if phase == .active { Task { await ProfilePictures.push() } }
            // Boards changed while REAL was away: the red dot and "yeni" are there when home comes back.
            if phase == .active { pano.requestSync(delay: 0.3) }
            // "Çıkma vakti": traffic changes, and so may where the phone is.
            if phase == .active, NotificationScheduler.enabled { DepartureReminder.refresh(store.reminders) }
            // iOS keeps only the soonest 64 pending requests: refill the later repeats each time REAL comes back.
            if phase == .active { NotificationScheduler.reschedule(store.reminders, alarms: false) }
            if phase == .active, NotificationScheduler.enabled, #available(iOS 26.0, *) { RealAlarmKit.takeOverRinging() }
        }
        .task { await ProfilePictures.push() }
        .cloudSpaceNotice()
        .sheet(item: $editingBuiltIn) { category in
            BuiltInCategoryColorSheet(category: category)
        }
        .sheet(isPresented: $showNewCategory) { CategoryEditorSheet(existing: nil) }
        .realOverlay(isPresented: $showAccountMenu) {
            AccountMenuOverlay(onSettings: { withoutAnimation { showSettings = true } }, onCategoryOrder: { showCategoryOrder = true })
        }
        .fullScreenCover(isPresented: $showSettings) {
            // A pushed page (in from the right, back swipe follows the finger), not a sheet from the bottom.
            PushPage(onClosed: { showSettings = false }) { close in SettingsScreen(onBack: close).liftedTopSafeArea() }
        }
        .sheet(isPresented: $showCategoryOrder) { CategoryOrderSheet() }
        .fullScreenCover(item: $homeBoard) { b in PanoBoardScreen(boardId: b.id).liftedTopSafeArea().presentationBackground(.black) }
        .onReceive(NotificationCenter.default.publisher(for: .realOpenPanoBoard)) { _ in openPendingBoard() }
        .onAppear { openPendingBoard() }
        .fullScreenCover(isPresented: $showPano) { PanoScreen().liftedTopSafeArea().pullToClose { showPano = false }.presentationBackground(.black) }
        .fullScreenCover(item: $contextTarget) { target in
            Group {
                switch target {
                case .water: WaterTrackerScreen().presentationBackground(.black)
                case .mood: MoodAddSheet()
                case .book: BooksModuleScreen(resumeBookId: books.books.last { books.page($0) > 0 }?.id)
                case .media: DiscoveryScreen(kind: .film) { contextTarget = nil }
                case .watch: RatingsScreen { contextTarget = nil }
                case .listen: MusicDiscoveryScreen(startInList: false) { contextTarget = nil }
                case .play: DiscoveryScreen(kind: .game) { contextTarget = nil }
                case .journal:
                    YasamJournalSheet { text, styles in
                        _ = store.addReminder(text: YasamJournalSheet.title()) { r in
                            r.journal = ReminderJournal(mood: nil, text: text, createdAt: .now, updatedAt: .now, styles: styles)
                        }
                        return true
                    }
                }
            }
            .liftedTopSafeArea()
        }
        .fullScreenCover(isPresented: $showYasam) {
            YasamScreen(onOpenCard: { id in
                withoutAnimation { showYasam = false }
                path.append(.detail(id))
            })
            .liftedTopSafeArea()
        }
        .sheet(item: $externalDetail) { ExternalCalendarEventDetail(event: $0) }
        .sheet(isPresented: $showMeRename) { YasamRenameSheet() }
        .sheet(isPresented: checkSheetShown) { checkSheet }
    }

    // Kept out of body: the body is at the compiler's type-check limit.
    private var checkSheetShown: Binding<Bool> {
        Binding(get: { checkTargets != nil }, set: { if !$0 { checkTargets = nil } })
    }

    private var checkSheet: some View {
        CheckRequestSheet(targets: checkTargets ?? [], canClear: checkIds.contains { store.reminder($0)?.checkRequest != nil },
                          onSave: { target, day, color in store.setCheckRequest(checkIds, target: target, startEpochDay: day, color: color) },
                          onClear: { store.setCheckRequest(checkIds, target: nil) })
    }

    /// One row of "Kartlarım": a card or a phone-calendar event.
    enum HomeRow: Identifiable {
        case card(ReminderItem)
        case event(CalendarOccurrence)
        var id: String {
            switch self {
            case .card(let r): return "c:\(r.id)"
            case .event(let o): return "e:\(o.id)"
            }
        }
    }

    /// The rows in Home's order, plus what the rise animation needs: [newlyRisen] rise now but were not shown risen
    /// yet (they stay in their old place for a moment); [stale] were shown risen but no longer rise.
    struct HomeRows {
        var rows: [HomeRow]
        var newlyRisen: Set<String> = []
        var stale: Set<String> = []
        var rising: Set<String> = []
        var dateSort = false
    }

    private var risenShown: Set<String> { Set(risenShownRaw.split(separator: "\n").map(String.init)) }

    private func homeRows(active: [ReminderItem], calendarItems: [CalendarOccurrence], searching: Bool) -> HomeRows {
        if searching {
            return HomeRows(rows: active.map(HomeRow.card) + calendarItems.map(HomeRow.event))
        }
        // A calendar event's card id changes from launch to launch; its event id is the stable key.
        var events: [Int64: CalendarOccurrence] = [:]
        let eventCards = calendarItems.map { o -> ReminderItem in let r = CalendarCards.card(o); events[r.id] = o; return r }
        func key(_ r: ReminderItem) -> String { events[r.id].map { "e:\($0.id)" } ?? "c:\(r.id)" }
        let items = active + eventCards
        let now = EpochMillis.now, calendar = Calendar.real
        let sort = ReminderSortOrder(rawValue: homeSort) ?? .recentlyAdded
        let rising = Set(items.filter { HomeOrder.rises($0, now: now, calendar: calendar) }.map(key))
        let shown = risenShown
        let dateSort = sort == .reminderTime || sort == .nearestDate
        let ordered = dateSort
            ? HomeOrder.dateOrder(items, now: now, calendar: calendar)
            : HomeOrder.addedOrder(items, newestFirst: sort != .oldestFirst, now: now, calendar: calendar,
                                   mayRise: { shown.contains(key($0)) })
        let rows = ordered.map { r in events[r.id].map(HomeRow.event) ?? .card(r) }
        return HomeRows(rows: rows, newlyRisen: rising.subtracting(shown), stale: shown.subtracting(rising), rising: rising,
                        dateSort: dateSort)
    }

    /// Lets newly risen cards slide up: after the launch intro has landed they wait 0.65 s in their old place while
    /// "Yaklaşan N" shows, then move. In the date sort (no risen block) they are only remembered.
    private func settleRisen(_ home: HomeRows) async {
        guard !home.newlyRisen.isEmpty || !home.stale.isEmpty else { return }
        let keep = risenShown.intersection(home.rising)
        guard !home.newlyRisen.isEmpty else { risenShownRaw = keep.sorted().joined(separator: "\n"); return }
        if !home.dateSort {
            for _ in 0..<40 where !StartupIntro.shared.landed { try? await Task.sleep(for: .milliseconds(100)) }
            withAnimation(.easeOut(duration: 0.2)) { riseHint = ((riseHint?.id ?? 0) + 1, home.newlyRisen.count) }
            try? await Task.sleep(for: .milliseconds(650))
            guard !Task.isCancelled else { return }
        }
        withAnimation(.spring(duration: 0.55)) {
            risenShownRaw = keep.union(home.newlyRisen).sorted().joined(separator: "\n")
        }
    }

    /// A phone-calendar event: opens the event window; no completing or selecting. Once it ended today it is faded,
    /// and a left swipe hides it.
    private func eventCard(_ o: CalendarOccurrence) -> some View {
        let past = CalendarCards.isPast(o)
        return ReminderCardView(reminder: CalendarCards.card(o), category: store.category(CalendarCategoryLinks.shared.categoryFor(o)),
                                onOpen: { if !keyboard.consumeTap() { externalDetail = o } },
                                onSwipeDelete: past ? { CalendarPastDismissals.shared.dismiss(o) } : nil,
                                swipeLeftHides: past)
            .opacity(past ? 0.45 : 1)
            .padding(.horizontal, 16).padding(.bottom, 8)
    }

    private func changeHomeSort() {
        let current = ReminderSortOrder(rawValue: homeSort) ?? .recentlyAdded
        let next: ReminderSortOrder = current == .recentlyAdded ? .oldestFirst : (current == .oldestFirst ? .reminderTime : .recentlyAdded)
        homeSort = next.rawValue
        let text: String
        switch next {
        case .oldestFirst: text = t("Son eklenen altta")
        case .reminderTime, .nearestDate: text = t("Tarihi en yakın üstte")
        case .recentlyAdded: text = t("Son eklenen üstte")
        }
        withAnimation(.easeOut(duration: 0.2)) { sortHint = ((sortHint?.id ?? 0) + 1, text) }
    }

    private func openContext(_ type: ContextCardType) { contextTarget = type }

    private var header: some View {
        HStack {
            // The app icon's "Real" (Inter Tight Bold) at header size.
            Image("RealWordmark").resizable().scaledToFit()
                .frame(width: 73, height: 30, alignment: .leading)
                .accessibilityLabel("Real")
                // Hidden while the startup intro's own copy slides into this spot; reports where that is.
                .opacity(StartupIntro.shared.landed ? 1 : 0)
                .background(GeometryReader { g in
                    Color.clear
                        .onAppear { StartupIntro.shared.headerFrame = g.frame(in: .global) }
                        .onChange(of: g.frame(in: .global)) { _, f in
                            if !StartupIntro.shared.landed { StartupIntro.shared.headerFrame = f }
                        }
                })
                // Me beside the brand: small and grey so Real stays the focus, its baseline on the bottom of the
                // letters. Tap opens Me, long press renames it.
                .overlay(alignment: .bottomLeading) {
                    if YasamLayout.shared.enabled {
                        Text(YasamLayout.shared.name).font(RealFont.inter(20, .bold)).kerning(-0.4)
                            .foregroundStyle(Color(argb: 0xFF55545E)).lineLimit(1).fixedSize()
                            .padding(.horizontal, 4).padding(.vertical, 2)
                            .contentShape(Rectangle())
                            .onTapGesture { withoutAnimation { showYasam = true } }
                            .onLongPressGesture { showMeRename = true }
                            .accessibilityAddTraits(.isButton)
                            .accessibilityAction(named: t("Adını değiştir")) { showMeRename = true }
                            .offset(x: 77, y: 3)
                            .opacity(StartupIntro.shared.landed ? 1 : 0)
                    }
                }
            Spacer()
            HomeStatusCapsule()
            Button { withoutAnimation { showAccountMenu = true } } label: {
                ProfileAvatar(name: store.ownerName, size: 44).startupAvatar()
            }
            .accessibilityLabel(t("Hesap menüsünü aç"))
        }
    }

    /// Categories and boards share the deck's place: swipe sideways between them (HomeBoardDeck.kt pager). Both pages
    /// sit side by side and follow the finger; the deck's height moves between theirs, so the list below glides
    /// instead of jumping (the two decks used to cross-fade on top of each other).
    private var homeDeck: some View {
        let selecting = !selectedCategoryIds.isEmpty
        // New blocks or a pending invite light the boards dot.
        let news = PanoSeen.shared.unread(pano).values.contains { $0 > 0 } || !pano.invites.isEmpty
        let page = selecting ? 0 : deckPage
        let span = deckWidth + 32   // one page: the deck and the screen margins on both sides
        let progress = min(1, max(0, CGFloat(page) - deckDrag / span))
        let h0 = deckHeights[0], h1 = deckHeights[1]
        // Between pages the deck takes a height between theirs; on a page it is that page's own (so "Tümünü
        // göster" still grows and shrinks the categories freely) and the page out of view takes no room.
        let between = !selecting && progress > 0 && progress < 1 && h0 > 0 && h1 > 0
        let height: CGFloat? = between ? h0 + (h1 - h0) * progress : nil
        return VStack(spacing: 0) {
            ZStack(alignment: .top) {
                categoryDeck
                    .fixedSize(horizontal: false, vertical: true)   // keep its height; the mask cuts it, nothing squeezes it
                    .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { deckHeights[0] = $0 }
                    .frame(height: progress >= 1 ? 0 : nil, alignment: .top)
                    .offset(x: -progress * span)
                    .allowsHitTesting(progress < 0.5)
                if !selecting {
                    HomeBoardDeck(previewCount: previewCount) { homeBoard = $0 }
                        .fixedSize(horizontal: false, vertical: true)
                        .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { deckHeights[1] = $0 }
                        .frame(height: progress <= 0 ? 0 : nil, alignment: .top)
                        .offset(x: (1 - progress) * span)
                        .allowsHitTesting(progress >= 0.5)
                        .accessibilityHidden(progress < 0.5)
                }
            }
            .frame(height: height, alignment: .top)
            // Cut the page that is not shown at the deck's height, but let both slide in from the screen's edges.
            .mask { Rectangle().padding(.horizontal, -48).padding(.bottom, -2) }
            .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { deckWidth = $0 }
            .modifier(DeckPager(enabled: !selecting,
                                onChanged: { deckPan(page: page, dx: $0) },
                                onEnded: { deckPanEnded(page: page, span: span, dx: $0, flick: $1) },
                                swiftUIDrag: legacyDeckDrag(page: page, span: span)))
            if !selecting {
                HomeDeckDots(page: deckPage, boardsNews: news, categoriesNews: CardNews.shared.anyInCategories)
                    .padding(.bottom, 10)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        UISelectionFeedbackGenerator().selectionChanged()
                        withAnimation(RealMotion.move) { deckPage = 1 - deckPage }
                    }
            }
        }
        .onAppear { pano.requestSync(delay: 0.4) }
    }

    /// The deck follows a sideways finger; past the first or last page it gives a little and pulls back.
    private func deckPan(page: Int, dx raw: CGFloat) {
        var dx = raw
        if (page == 0 && dx > 0) || (page == 1 && dx < 0) { dx *= 0.22 }
        var t = Transaction(); t.disablesAnimations = true
        withTransaction(t) { deckDrag = dx }
    }

    private func deckPanEnded(page: Int, span: CGFloat, dx: CGFloat, flick: CGFloat) {
        var next = page
        if dx < -span * 0.3 || flick < -span * 0.5 { next = 1 } else if dx > span * 0.3 || flick > span * 0.5 { next = 0 }
        if next != deckPage { UISelectionFeedbackGenerator().selectionChanged() }
        withAnimation(RealMotion.move) { deckPage = next; deckDrag = 0 }
    }

    /// iOS 17 only (see DeckPager): the SwiftUI drag, which decides its axis from the first 14 pt.
    private func legacyDeckDrag(page: Int, span: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 14)
            .onChanged { v in
                if deckDragAxis == nil {
                    deckDragAxis = abs(v.translation.width) > abs(v.translation.height) * 1.2 ? .horizontal : .vertical
                }
                guard deckDragAxis == .horizontal else { return }
                deckPan(page: page, dx: v.translation.width)
            }
            .onEnded { v in
                defer { deckDragAxis = nil }
                guard deckDragAxis == .horizontal else { return }
                deckPanEnded(page: page, span: span, dx: v.translation.width, flick: v.predictedEndTranslation.width)
            }
    }

    private var categoryDeck: some View {
        let order = store.homeCategoryOrder
        let selecting = !selectedCategoryIds.isEmpty
        let visible = expanded || selecting ? order : Array(order.prefix(previewCount))
        return VStack(spacing: 0) {
            VStack(spacing: -72) {
                ForEach(Array(visible.enumerated()), id: \.element.id) { index, item in
                    let customId: Int64? = { if case .custom(let c) = item { return c.id } else { return nil } }()
                    CategoryTileView(visual: visual(item), count: store.count(for: item) + calendarCount(item), description: description(item),
                                     extendUnderNext: index < visible.count - 1,
                                     isSelected: customId.map(selectedCategoryIds.contains) ?? false,
                                     selectionMode: selecting && customId != nil,
                                     newCount: customId.map { CardNews.shared.count(in: $0) } ?? 0)
                        .realPetPerch("category:\(item.orderKey)")
                        .scaleEffect(pressedTile == item.orderKey ? 0.985 : 1)
                        .contentShape(Rectangle())
                        // CollectionCategoryCard: tap opens (or picks while picking); long press edits a built-in
                        // category's colour, or starts picking custom categories.
                        .onTapGesture {
                            if keyboard.consumeTap() { return }
                            if selecting { if let customId { toggleCategory(customId) } } else { open(item) }
                        }
                        .onLongPressGesture(minimumDuration: 0.4, perform: {
                            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                            if let customId { selectedIds = []; toggleCategory(customId) }
                            else if !selecting, case .builtIn(let c) = item { editingBuiltIn = c }
                        }, onPressingChanged: { pressing in
                            withAnimation(.spring(duration: 0.2)) { pressedTile = pressing ? item.orderKey : nil }
                        })
                        .accessibilityAddTraits(.isButton)
                        .accessibilityAction(named: customId != nil ? t("Kategorileri seç") : t("Kategori rengini düzenle")) {
                            if let customId { toggleCategory(customId) } else if case .builtIn(let c) = item { editingBuiltIn = c }
                        }
                        .zoomSource("cat-\(item.orderKey)", in: nav)
                        .zIndex(Double(index))
                        .modifier(StackPin(index: index, count: visible.count))
                }
            }
            if expanded && !selecting {
                Button { showNewCategory = true } label: {
                    Text(t("＋  Yeni kategori"))
                        .font(RealFont.inter(15))
                        .foregroundStyle(Color(argb: 0xFFCCCCD3))
                        .frame(maxWidth: .infinity)
                        .padding(14)
                        .overlay(RoundedRectangle(cornerRadius: 24).strokeBorder(Color(argb: 0xFF35353A), lineWidth: 0.75))
                }
                .padding(.top, 16)
                .padding(.bottom, 8)
            }
            if !selecting && (order.count > previewCount || !expanded) && !store.hiddenHomeKeys.contains(ReminderStore.showAllKey) {
                Button(expanded ? t("Daha az göster") : t("Tümünü göster")) {
                    withAnimation(.spring(duration: 0.4)) { expanded.toggle() }
                }
                .font(RealFont.inter(14, .medium))
                .foregroundStyle(Color(argb: 0xFFB7B7C0))
                .padding(.vertical, 10)
            }
        }
        .padding(.bottom, 12)
    }

    /// Upcoming phone-calendar events filed under a category count with its cards.
    private func calendarCount(_ item: OrderedCategory) -> Int {
        if case .custom(let c) = item { return CalendarCards.inCategory(c.id).count }
        return 0
    }

    private func card(_ reminder: ReminderItem, swipe: Bool, label: Bool = false) -> some View {
        let category = store.category(reminder.customCategoryId)
        // Sınırlı access to a shared category: the card is only looked at.
        let viewOnly = category?.isReadOnlyShared == true
        // Sade kartlar: a right swipe completes (or, on a completed card, undoes); otherwise it moves to 24 hour.
        var rightAction: (() -> Void)? = nil
        if !viewOnly {
            if plainCards { rightAction = { withAnimation(.spring(duration: 0.35)) { store.toggleCompleted(reminder.id) } } }
            else if swipe { rightAction = { withAnimation { store.moveTo24Hour(reminder.id) } } }
        }
        let deleteAction: (() -> Void)? = viewOnly ? nil : { withAnimation(.spring(duration: 0.3)) { store.deleteWithUndo([reminder.id]) } }
        return ReminderCardView(
            reminder: reminder,
            category: category,
            isSelectionMode: !selectedIds.isEmpty,
            isSelected: selectedIds.contains(reminder.id),
            onToggle: { if !viewOnly && !keyboard.consumeTap() { withAnimation(.spring(duration: 0.35)) { store.toggleCompleted(reminder.id) } } },
            onOpen: {
                if keyboard.consumeTap() { return }
                if selectedIds.isEmpty { path.append(.detail(reminder.id)) } else if !viewOnly { toggleSelection(reminder.id) }
            },
            onLongPress: { if !viewOnly { toggleSelection(reminder.id) } },
            onSwipeTo24Hour: rightAction,
            onSwipeDelete: deleteAction,
            swipeRightLabel: plainCards ? (reminder.isCompleted ? t("Geri al") : t("Tamamla")) : "Move 24 hour",
            swipeRightKeepsCard: !plainCards || (reminder.hasRepeat && !reminder.isCompleted),
            plainStyle: plainCards,
            categoryLabel: label
        )
        .zoomSource("card-\(reminder.id)", in: nav)
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
        .transition(.opacity.combined(with: .move(edge: .bottom)))
    }

    private func toggleCategory(_ id: Int64) {
        if selectedCategoryIds.contains(id) { selectedCategoryIds.remove(id) } else { selectedCategoryIds.insert(id) }
    }

    private func toggleSelection(_ id: Int64) {
        if selectedIds.contains(id) { selectedIds.remove(id) } else { selectedIds.insert(id) }
    }

    private func visual(_ item: OrderedCategory) -> CategoryVisual {
        switch item {
        case .builtIn(let c): return c.visual(override: store.builtInColors[c])
        case .custom(let c): return c.visual
        }
    }

    private func description(_ item: OrderedCategory) -> String {
        if case .custom(let c) = item { return c.description }
        return ""
    }

    private func open(_ item: OrderedCategory) {
        switch item {
        case .builtIn(let c): path.append(.category(c))
        case .custom(let c): path.append(.customCategory(c.id))
        }
    }
}

struct SectionTitle: View {
    let text: String
    var body: some View {
        Text(text)
            .font(RealType.sectionTitle)
            .foregroundStyle(RealColors.text)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 20)
            .padding(.bottom, 10)
    }
}

struct PressScaleStyle: ButtonStyle {
    var scale: CGFloat = 0.985
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1)
            .brightness(configuration.isPressed ? -0.04 : 0)
            // Down quickly with the finger, back up with a little life when it lifts.
            .animation(configuration.isPressed ? .easeOut(duration: 0.12) : .spring(duration: 0.36, bounce: 0.35),
                       value: configuration.isPressed)
    }
}

/// A row in a list or menu: a soft highlight behind it while pressed (iOS's own menus), no shrinking.
struct PressRowStyle: ButtonStyle {
    var cornerRadius: CGFloat = 14
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(.white.opacity(configuration.isPressed ? 0.09 : 0))
                    .padding(.horizontal, -8)
            }
            .animation(configuration.isPressed ? nil : .easeOut(duration: 0.25), value: configuration.isPressed)
    }
}

/// ConnectionAvatar (ConnectionUi.kt): someone else's avatar — their initial on a soft colour picked from their uid
/// (same colour as on Android). The profile photo is this phone's own and never shown for other people.
struct ConnectionAvatar: View {
    let name: String
    let key: String
    var size: CGFloat = 44
    /// Their shared profile picture (avatar or photo); shown instead of the initial once it has loaded.
    var pictureVersion: Int64? = nil
    @State private var picture: UIImage?

    private static let tones: [UInt32] = [0xFF6FD6FF, 0xFFFFB86F, 0xFFB59BFF, 0xFF7BE0A4, 0xFFFF8FB1, 0xFFF2E27A]

    /// Java/Kotlin String.hashCode over UTF-16, so a person gets the same colour on both platforms.
    private var tone: Color {
        var h: Int32 = 0
        for unit in key.utf16 { h = h &* 31 &+ Int32(unit) }
        return Color(argb: Self.tones[Int(Int64(h) & 0x7fffffff) % Self.tones.count])
    }

    var body: some View {
        let initial = name.trimmingCharacters(in: .whitespaces).first.map { String($0).uppercased(with: I18n.locale) } ?? "R"
        Circle()
            .fill(LinearGradient(colors: [tone.opacity(0.38), tone.opacity(0.14)], startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay(Circle().strokeBorder(tone.opacity(0.45), lineWidth: 1))
            .overlay(Text(initial).font(RealFont.inter(size * 0.42, .semibold)).foregroundStyle(.white))
            .overlay { if let picture { Image(uiImage: picture).resizable().scaledToFill() } }
            .frame(width: size, height: size)
            .clipShape(Circle())
            .accessibilityHidden(true)
            .task(id: pictureVersion) {
                picture = nil
                if let pictureVersion { picture = await ProfilePictures.load(uid: key, version: pictureVersion) }
            }
    }
}

/// This phone's own avatar (its profile photo, or initials). Only for the signed-in person; others get ConnectionAvatar.
struct ProfileAvatar: View {
    let name: String
    var size: CGFloat = 44
    @AppStorage("profile_photo_revision") private var photoRevision: Double = 0
    var body: some View {
        if photoRevision > 0, let photo = ProfilePhotoStore.load() {
            Image(uiImage: photo).resizable().scaledToFill()
                .frame(width: size, height: size)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .id(photoRevision)
        } else {
            initialsAvatar
        }
    }

    private var initialsAvatar: some View {
        ZStack {
            Circle().fill(LinearGradient(colors: [Color(argb: 0xFF2A2B33), Color(argb: 0xFF15161B)], startPoint: .top, endPoint: .bottom))
            Circle().strokeBorder(.white.opacity(0.14), lineWidth: 0.75)
            let initials = Planner.initials(name)
            if initials.isEmpty {
                ActionIcon(.person, color: Color(argb: 0xFFB8B8BE), size: size * 0.48)
            } else {
                Text(initials).font(RealFont.inter(size * 0.36, .medium)).foregroundStyle(.white)
            }
        }
        .frame(width: size, height: size)
    }
}

/// Multi-select actions (SelectionActionButtons.kt).
struct SelectionBar: View {
    let count: Int
    /// nil while categories are selected: only delete (Android shows the same bar).
    let onStar: (() -> Void)?
    let onComplete: (() -> Void)?
    let onDelete: () -> Void
    let onCancel: () -> Void
    /// Kontrol ettir for the selected cards (nil hides it).
    var onCheck: (() -> Void)? = nil

    var body: some View {
        HStack(spacing: 18) {
            Button(action: onCancel) { ActionIcon(.close, size: 21) }
            Text(t("{0} seçili", count)).font(RealFont.inter(15, .medium))
            Spacer()
            if let onStar { Button(action: onStar) { ActionIcon(.star, size: 21) } }
            if let onComplete { Button(action: onComplete) { ActionIcon(.check, size: 21) } }
            if let onCheck {
                Button(action: onCheck) {
                    Text(t("Kontrol")).font(RealFont.inter(14, .semibold)).foregroundStyle(CheckRequests.otherColor)
                        .padding(.horizontal, 12).frame(height: 34)
                        .background(Capsule().fill(CheckRequests.otherColor.opacity(0.14)))
                }
                .accessibilityLabel(t("Kontrol ettir"))
            }
            Button(action: onDelete) { ActionIcon(.delete, size: 21) }.tint(RealColors.overdue)
        }
        .font(.system(size: 18))
        .foregroundStyle(.white)
        .padding(.horizontal, 22)
        .frame(height: 58)
        .liquidGlass(Capsule())
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
    }
}

/// Yaşam and Pano are not part of the iOS scope yet; the dock keeps their entries like Android.
struct ModulePlaceholderScreen: View {
    @Environment(\.dismiss) private var dismiss
    let name: String
    var body: some View {
        VStack(spacing: 14) {
            Text(name).font(RealType.editorialTitle).kerning(-2.2).foregroundStyle(Color(argb: 0xFFF3F1F4))
            Text(t("iOS sürümünde yakında")).font(RealType.editorialSubtitle).foregroundStyle(Color(argb: 0xFF8C8C95))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black.ignoresSafeArea())
        .overlay(alignment: .topLeading) {
            Button { dismiss() } label: {
                RealSymbol("chevron.left", size: 19.5).foregroundStyle(.white)
                    .frame(width: 44, height: 44).liquidGlass(Circle())
            }
            .padding(16)
        }
        .toolbar(.hidden, for: .navigationBar)
    }
}

/// Stacked-card pinning of the home deck (CollectionCategoryCard graphicsLayer): while the list scrolls, each tile
/// sticks at topInset + index * 60 until the whole stack is compressed, so the deck reads as a stack of titles.
struct StackPin: ViewModifier {
    let index: Int
    let count: Int

    func body(content: Content) -> some View {
        content.visualEffect { view, proxy in
            let frame = proxy.frame(in: .scrollView)
            let natural = frame.minY
            let stride = max(frame.height - 72, 0)
            let remaining = CGFloat(count - 1 - index)
            let lastNatural = natural + remaining * stride
            let pinned = max(natural, 8 + CGFloat(index) * 60)
            let final = min(pinned, lastNatural - remaining * 60)
            return view.offset(y: max(final - natural, 0))
        }
    }
}

/// Home deck paging between categories and boards. iOS 18+: the UIKit sideways pan (HorizontalSwipeGesture), which
/// fails at once for an up/down move, so a drag that starts on a category or board card scrolls the page (a SwiftUI
/// DragGesture there, even simultaneous, kept the scroll view from taking the touch). iOS 17 keeps the SwiftUI drag.
private struct DeckPager<G: Gesture>: ViewModifier {
    let enabled: Bool
    let onChanged: (CGFloat) -> Void
    let onEnded: (CGFloat, CGFloat) -> Void
    let swiftUIDrag: G

    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content.gesture(HorizontalSwipeGesture(enabled: enabled, onBegan: { _ in }, onChanged: onChanged, onEnded: onEnded))
        } else {
            content.simultaneousGesture(swiftUIDrag, including: enabled ? .all : .subviews)
        }
    }
}

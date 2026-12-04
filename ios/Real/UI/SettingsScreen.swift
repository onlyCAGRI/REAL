import SwiftUI
import PhotosUI
import UserNotifications

// MARK: - Account menu (AccountMenu.kt)

/// AccountMenuOverlay: dim scrim + top glass panel (Hesap · Bu cihazdaki notlar · avatar row · items).
struct AccountMenuOverlay: View {
    let onSettings: () -> Void
    let onCategoryOrder: () -> Void
    @Environment(ReminderStore.self) private var store
    @Environment(LifeStore.self) private var life
    @Environment(PanoStore.self) private var pano
    @Environment(\.dismiss) private var dismiss
    @State private var auth = RealAuth.shared
    @State private var progress: CGFloat = 0
    @State private var photoItem: PhotosPickerItem?
    @State private var showPhotoPicker = false
    @State private var showPhotoChoice = false
    @State private var showAvatarEditor = false
    @State private var showProfile = false
    @State private var showAuthChoice = false
    @State private var notice: String?
    @State private var showPeople = false
    @State private var showManage = false
    @State private var showPro = false

    /// Google sign-in, then the account's cards / categories / moods replace this device's (read-only restore).
    /// Hesap ekle: Google or e-posta (AuthChoiceSheet), then the account's cards come back.
    private func signInAndRestore() { showAuthChoice = true }

    private func restore(keepGuest: Bool = false) {
        Task { @MainActor in
            do {
                RealCloudSync.shared.reset()
                let summary = try await RealCloudRestore.run(store: store, life: life, keepGuest: keepGuest)
                var text = t("Hesabından {0} kart, {1} kategori ve {2} mood yüklendi", summary.cards, summary.categories, summary.moods)
                if summary.categoryOrder { text += t(", kategori sıralaman uygulandı") }
                // Boards come from their own service; a failure there does not undo the cards.
                if let boards = try? await RealBoardsRestore.run(pano: pano) {
                    text += t(". {0} pano geldi", boards.boards)
                    if boards.skipped > 0 { text += t(" ({0} blok türü iOS'ta henüz gösterilemiyor)", boards.skipped) }
                    await pano.sync()
                } else {
                    text += t(". Panolar şu anda alınamadı")
                }
                notice = text + (summary.files > 0 ? t(". {0} fotoğraf, dosya ve ses kaydı arka planda iniyor.", summary.files) : ".")
            } catch let failure as AppCheckUnavailable {
                notice = t("Kartlar alınamadı: uygulama doğrulaması yapılamadı ({0}).", failure.reason)
            } catch let failure as RealBackend.Failure {
                notice = t("Kartlar alınamadı (sunucu: {0}).", failure.status)
            } catch {
                notice = t("Kartlar alınamadı. İnternet bağlantını kontrol et.")
            }
        }
    }

    var body: some View {
        ZStack(alignment: .top) {
            Color.black.opacity(0.40 * progress).ignoresSafeArea()
                .onTapGesture { close() }
                .accessibilityLabel(t("Hesap menüsünü kapat"))
            VStack(alignment: .leading, spacing: 0) {
                Text(t("Hesap")).font(RealFont.inter(21, .bold)).foregroundStyle(Color(argb: 0xFFF7F7F8))
                Text(auth.account?.email ?? t("Bu cihazdaki notlar")).font(RealFont.inter(14, .medium)).foregroundStyle(Color(argb: 0xFFA4A4AD)).padding(.top, 12)
                // The avatar and name open the profile too.
                Button { showProfile = true } label: {
                    HStack(spacing: 12) {
                        ProfileAvatar(name: store.ownerName, size: 44)
                        Text(store.ownerName.trimmingCharacters(in: .whitespaces).isEmpty ? t("Kullanıcı") : store.ownerName)
                            .font(RealFont.inter(16, .medium)).foregroundStyle(Color(argb: 0xFFF7F7F8))
                        Spacer()
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(t("Profilini aç"))
                .padding(.top, 13)
                VStack(spacing: 3) {
                    item(.person, t("Profilin")) { showProfile = true }
                    item(.star, "REAL Pro") { showPro = true }
                    if auth.account == nil {
                        item(.add, auth.busy ? t("Google açılıyor…") : t("Hesap ekle")) { signInAndRestore() }
                            .sheet(isPresented: $showAuthChoice) { AuthChoiceSheet { _ in restore(keepGuest: true) } }
                    } else {
                        item(.manage, t("Hesapları yönet")) { showManage = true }
                    }
                    item(.person, t("Kişilerim")) { showPeople = true }
                    item(.category, t("Kategori sıralaması")) { close(then: onCategoryOrder) }
                    item(.settings, t("Ayarlar")) { close(then: onSettings) }
                }
                .padding(.top, 12)
            }
            .padding(.horizontal, 18).padding(.vertical, 15)
            .frame(maxWidth: 380, alignment: .leading)
            .liquidGlass(RoundedRectangle(cornerRadius: 30, style: .continuous), role: .sheet)
            .padding(.horizontal, 20)
            .padding(.top, 14)
            .scaleEffect(0.96 + 0.04 * progress)
            .offset(y: (1 - progress) * -16)
            .opacity(progress)
        }
        .onAppear { withAnimation(.timingCurve(0.16, 1, 0.3, 1, duration: 0.26)) { progress = 1 } }
        // ProfilePhotoChooser.kt: your own photo, or a Humation avatar drawn in REAL.
        .confirmationDialog(t("Profil görünümün"), isPresented: $showPhotoChoice, titleVisibility: .visible) {
            Button(t("Fotoğraf seç")) { showPhotoPicker = true }
            Button(t("Avatar oluştur")) { showAvatarEditor = true }
            Button(t("Vazgeç"), role: .cancel) {}
        } message: { Text(t("Avatar kişilerinde her zaman görünür; fotoğraf yalnız Ayarlar'da paylaşmayı açarsan.")) }
        .fullScreenCover(isPresented: $showAvatarEditor) { AvatarEditorView() }
        .fullScreenCover(isPresented: $showProfile) { ProfileScreen().environment(store) }
        .photosPicker(isPresented: $showPhotoPicker, selection: $photoItem, matching: .images)
        .onChange(of: photoItem) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self), let img = UIImage(data: data) {
                    ProfilePhotoStore.save(img)
                    await ProfilePictures.push()
                }
            }
        }
        .alert("REAL", isPresented: Binding(get: { notice != nil }, set: { if !$0 { notice = nil } })) {
            Button(t("Tamam"), role: .cancel) {}
        } message: { Text(notice ?? "") }
        .sheet(isPresented: $showPeople) { PeopleScreen() }
        .fullScreenCover(isPresented: $showPro) { RealProScreen() }
        .sheet(isPresented: $showManage) {
            AccountManageSheet(
                onEditName: { showManage = false; close(then: { RealAuth.shared.nameEditRequested = true }) },
                onRestore: { showManage = false; restore() },
                onSignOut: {
                    showManage = false
                    Task {
                        await RealPush.shared.release()
                        auth.signOut()
                        notice = t("Hesaptan çıkıldı. Kartlar bu cihazda kalmaya devam ediyor.")
                    }
                })
        }
    }

    private func item(_ glyph: ActionGlyph, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 13) {
                ActionIcon(glyph, color: Color(argb: 0xFFF1F1F5), size: 22).frame(width: 31, height: 31)
                Text(label).font(RealFont.inter(16, .medium)).foregroundStyle(Color(argb: 0xFFF7F7F8))
                Spacer()
            }
            .padding(.vertical, 6).contentShape(Rectangle())
        }
        .buttonStyle(PressRowStyle())
        .accessibilityLabel(label)
    }

    private func close(then: (() -> Void)? = nil) {
        // The next page starts as the menu fades (it used to wait for the menu and a beat after it).
        withAnimation(.easeIn(duration: 0.14)) { progress = 0 }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.14) {
            withoutAnimation { dismiss() }
            if let then { DispatchQueue.main.async { then() } }
        }
    }
}

/// Profile photo chosen in the account menu (AvatarEditorActivity stores the user's photo the same way).
enum ProfilePhotoStore {
    static var url: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("profile_photo.jpg")
    }
    /// "photo" (shared only when "Fotoğrafımı kişilerimle paylaş" is on) or "avatar" (always shared, as on Android).
    static var kind: String {
        get { UserDefaults.standard.string(forKey: "profile_photo_kind") ?? "photo" }
        set { UserDefaults.standard.set(newValue, forKey: "profile_photo_kind") }
    }
    static func save(_ image: UIImage, kind: String = "photo") {
        self.kind = kind
        let side: CGFloat = 512
        let scale = side / max(1, min(image.size.width, image.size.height))
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let thumb = UIGraphicsImageRenderer(size: size).image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? thumb.jpegData(compressionQuality: 0.88)?.write(to: url, options: .atomic)
        UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: "profile_photo_revision")
    }
    static func load() -> UIImage? { UIImage(contentsOfFile: url.path) }
}

// MARK: - Settings (SettingsScreen.kt)

/// Geliştirici araçları (Ayarlar) and the switches behind it exist on the simulator and in debug builds only:
/// a phone build (TestFlight, App Store) has neither the section nor a test switch left on from before.
enum RealBuild {
    #if DEBUG || targetEnvironment(simulator)
    static let developerTools = true
    #else
    static let developerTools = false
    #endif
}

struct SettingsScreen: View {
    let onBack: () -> Void
    @State private var sharePhoto = ProfilePictures.sharePhoto
    @Environment(LifeStore.self) private var life
    @Environment(ReminderStore.self) private var store
    @AppStorage("reduce_animations") private var reduceAnimations = false
    @AppStorage("reduce_dynamic_blur") private var reduceDynamicBlur = false
    @AppStorage("context_cards_enabled") private var contextCards = true
    @State private var notificationsAllowed = true
    @State private var page: Page = .main
    @State private var showLicenses = false
    @State private var showAiPrivacy = false
    @State private var showClearMoods = false
    @State private var showRatingReset = false
    @State private var showSuggestionReset = false
    @Environment(DiscoveryStore.self) private var discovery
    @State private var showCalendar = false
    @State private var notice: String?
    @Environment(\.openURL) private var openURL
    @State private var language = LanguageSettings.shared
    @State private var showLanguage = false
    @State private var alarmSnooze = RealAlarmSettings.snoozeMinutes
    /// The bottom sheet open over Settings (ChoiceSheet / ConfirmSheet), nil = none.
    @State private var sheet: SettingsSheet?
    /// Ben ekranının sırala / gizle sayfası (Ben'deki "Düzenle" ile aynı).
    @State private var showYasamLayout = false
    @State private var showMeRename = false
    @State private var showPro = false
    @AppStorage(MapAppearance.darkKey) private var mapDark = false
    @AppStorage(MapAppearance.plainKey) private var mapPlain = false
    /// "Sadece Kişilerim ulaşsın": nil until the server answered (the switch waits for it).
    @State private var contactsOnly: Bool?
    @State private var showBlocked = false

    /// Home-screen icon: nil = white AppIcon, "AppIconDark" = black.
    @State private var iconDark = UIApplication.shared.alternateIconName != nil

    private enum SettingsSheet { case language, appIcon, map, calendar, travel, vi, music, snooze, suggestionReset, ratingReset }
    /// Set after asking; nil = read AlarmKit's state.
    @State private var alarmAllowed: Bool?
    @State private var notificationTest: String?

    private enum Page { case main, developer, sources }

    private func setContactsOnly(_ on: Bool) {
        let before = contactsOnly
        contactsOnly = on
        Task { @MainActor in
            do { contactsOnly = try await RealSafety.shared.contactsOnly(on) }
            catch {
                contactsOnly = before
                RealToast.shared.show(t("Kaydedilemedi. İnternet bağlantını kontrol et."))
            }
        }
    }

    var body: some View {
        SettingsLayout(onBack: {
            if page != .main { withAnimation(.easeOut(duration: 0.2)) { page = .main } } else { onBack() }
        }, interactiveBack: page == .main) {
            switch page {
            case .main: mainPage
            case .developer: developerPage
            case .sources: sourcesPage
            }
        }
        .task { await refreshNotificationStatus() }
        .sheet(isPresented: $showLicenses) { LicensesSheet() }
        .sheet(isPresented: $showYasamLayout) { YasamLayoutSheet() }
        .sheet(isPresented: $showMeRename) { YasamRenameSheet() }
        .sheet(isPresented: $showAiPrivacy) { AiPrivacySheet() }
        .sheet(isPresented: $showBlocked) { BlockedPeopleSheet() }
        .fullScreenCover(isPresented: $showPro) { RealProScreen() }
        .fullScreenCover(isPresented: $showCalendar) { CalendarConnectionScreen { showCalendar = false }.liftedTopSafeArea() }
        .overlay { sheetOverlay }
        .alert(t("Tüm mood kayıtlarını sil?"), isPresented: $showClearMoods) {
            Button(t("Sil"), role: .destructive) {
                life.clearAllMoods()
                for r in store.reminders where r.mood != nil { store.mutate(r.id) { $0.mood = nil } }
            }
            Button(t("Vazgeç"), role: .cancel) {}
        } message: { Text(t("Moods kayıtları ve REAL kartlarındaki Mood blokları silinecek. Günlükler korunacak.")) }
        .alert("REAL", isPresented: Binding(get: { notice != nil }, set: { if !$0 { notice = nil } })) {
            Button(t("Tamam"), role: .cancel) {}
        } message: { Text(notice ?? "") }
    }

    @ViewBuilder
    private var sheetOverlay: some View {
        let close = { sheet = nil }
        switch sheet {
        case .language:
            ChoiceSheet(title: t("Uygulama dilini seç"),
                        choices: [SheetChoice(value: AppLanguage.system, label: t("Sistem")),
                                  SheetChoice(value: AppLanguage.turkish, label: t("Türkçe")),
                                  SheetChoice(value: AppLanguage.english, label: "English")],
                        selected: language.choice, onSelect: { language.set($0) }, onDismiss: close)
        case .appIcon:
            ChoiceSheet(title: t("Uygulama simgesi"),
                        choices: [SheetChoice(value: false, label: t("Beyaz"), detail: t("Beyaz zemin, siyah yazı")),
                                  SheetChoice(value: true, label: t("Siyah"), detail: t("Siyah zemin, beyaz yazı"))],
                        selected: iconDark, onSelect: { dark in
                            guard dark != iconDark else { return }
                            UIApplication.shared.setAlternateIconName(dark ? "AppIconDark" : nil) { error in
                                if error == nil { Task { @MainActor in iconDark = dark } }
                            }
                        }, onDismiss: close)
        case .map:
            ChoiceSheet(title: t("Harita görünümü"),
                        choices: [SheetChoice(value: false, label: t("Açık"), detail: t("Renkli: yeşil alanlar, mavi deniz")),
                                  SheetChoice(value: true, label: t("Koyu"), detail: t("Siyah zemin, belirgin deniz"))],
                        selected: mapDark, onSelect: { mapDark = $0 }, onDismiss: close,
                        toggle: SheetToggle(label: t("Sade harita"), detail: t("Haritada mekan adlarını gizler"), isOn: $mapPlain))
        case .calendar:
            ChoiceSheet(title: t("Ana ekranda takvim"),
                        choices: [0, 7, 14].map { SheetChoice(value: $0, label: $0 > 0 ? t("Önümüzdeki {0} gün", $0) : t("Kapalı")) },
                        selected: calendarHomeDays, onSelect: { calendarHomeDays = $0 }, onDismiss: close)
        case .travel:
            ChoiceSheet(title: t("Yola çıkış"),
                        choices: TravelMode.allCases.map { SheetChoice(value: $0.rawValue, label: $0.label) },
                        selected: travelModeRaw, onSelect: { travelModeRaw = $0 }, onDismiss: close)
        case .vi:
            ChoiceSheet(title: "Vi",
                        choices: [SheetChoice(value: "normal", label: t("Açık")), SheetChoice(value: "kapali", label: t("Kapalı"))],
                        selected: petMode, onSelect: { petMode = $0; RealPet.shared.modeChanged() }, onDismiss: close)
        case .music:
            ChoiceSheet(title: t("Müzik uygulaması"),
                        choices: MusicSource.allCases.map { SheetChoice(value: $0, label: $0.label, detail: t("Şarkılar burada açılır")) },
                        selected: musicSource, onSelect: { musicSource = $0; MusicSource.saved = $0 }, onDismiss: close)
        case .snooze:
            ChoiceSheet(title: t("Alarm erteleme"),
                        choices: RealAlarmSettings.snoozeChoices.map { SheetChoice(value: $0, label: t("{0} dakika", $0)) },
                        selected: alarmSnooze, onSelect: { alarmSnooze = $0; RealAlarmSettings.snoozeMinutes = $0 }, onDismiss: close)
        case .suggestionReset:
            ConfirmSheet(title: t("Önerileri sıfırlamak istediğine emin misin?"),
                         message: t("Müzik, film, dizi ve oyunda geçtiklerin ve mevcut desteler temizlenir. Kaydettiğin listeler ile İzledim / Oynadım dediklerin kalır."),
                         confirmLabel: t("Sıfırla"), onDismiss: close) {
                MusicDiscoveryStore.shared.resetSeen()
                discovery.resetSeen()
                RealToast.shared.show(t("Öneriler sıfırlandı"))
            }
        case .ratingReset:
            ConfirmSheet(title: t("Puanları sıfırlamak istediğine emin misin?"),
                         message: t("Puanlarım listesi boşalır. Bu geri alınamaz."),
                         confirmLabel: t("Sıfırla"), onDismiss: close) {
                MediaRatingStore.shared.reset(watched: discovery.film.watched)
                RealToast.shared.show(t("Puanlar sıfırlandı"))
            }
        case nil:
            EmptyView()
        }
    }

    @AppStorage(HomeCardStyle.plainKey) private var plainCards = true
    @AppStorage(CalendarCards.homeDaysKey) private var calendarHomeDays = 0
    /// "Yola çıkış" (DepartureReminder.TravelMode): Ortalama by default.
    @AppStorage(TravelMode.storageKey) private var travelModeRaw = TravelMode.average.rawValue
    @AppStorage(RealPet.modeKey) private var petMode = "normal"
    @State private var musicSource = MusicSource.saved

    @ViewBuilder
    private var mainPage: some View {
        SettingsGlassGroup {
            SettingsActionRow(icon: .star, title: "REAL Pro", subtitle: t("Pro’yu keşfet, mağaza aboneliklerini yönet")) { showPro = true }
        }
        .padding(.top, 6)
        SettingsSectionHeader(title: t("BİLDİRİMLER VE ALARMLAR"))
        SettingsGlassGroup {
            // One row for notifications: Android's separate "Hatırlatıcı kanalı" only opened iOS's notification settings,
            // and "Tam saatinde hatırlatma" was always on with nothing to change on iOS.
            SettingsStatusRow(icon: .bell, title: t("Bildirimler"), status: notificationsAllowed ? t("Açık") : t("Kapalı"),
                              statusColor: notificationsAllowed ? Color(argb: 0xFF91B9FF) : Color(argb: 0xFFA5A5AF),
                              subtitle: notificationsAllowed ? t("Hatırlatıcılar bu cihazda açık.") : t("Hatırlatıcıları alabilmek için izni aç."),
                              actionLabel: notificationsAllowed ? t("Ses ve görünüm") : t("İzni aç")) {
                if notificationsAllowed {
                    if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
                    return
                }
                // Never asked: iOS's question here (Settings would have no Notifications row yet); otherwise iOS Settings.
                Task {
                    await NotificationScheduler.allowFromSettings()
                    let status = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
                    notificationsAllowed = status == .authorized || status == .provisional
                }
            }
            SettingsDivider()
            // Alarm cards: iOS plays its own alarm sound (apps cannot use the phone's ringtones); REAL's page has its chime.
            if #available(iOS 26.0, *) {
                let allowed = alarmAllowed ?? RealAlarmKit.authorized
                SettingsStatusRow(icon: .bell, title: t("Alarm izni"), status: allowed ? t("Açık") : t("Kapalı"),
                                  statusColor: allowed ? Color(argb: 0xFF91B9FF) : Color(argb: 0xFFA5A5AF),
                                  subtitle: allowed ? t("Alarm kartları sessiz modda da çalar.")
                                                    : t("Alarm kartları sessiz modda da çalsın diye izin ver."),
                                  actionLabel: allowed ? nil : t("İzin ver")) {
                    Task {
                        let ok = await RealAlarmKit.requestAuthorization()
                        alarmAllowed = ok
                        if ok { NotificationScheduler.reschedule(store.reminders) }
                        else if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                    }
                }
                SettingsDivider()
            }
            SettingsChoiceRow(icon: .repeat_, title: t("Alarm erteleme"), value: t("{0} dakika", alarmSnooze)) { sheet = .snooze }
        }
        SettingsSectionHeader(title: t("ANA EKRAN VE KARTLAR"))
        SettingsGlassGroup {
            // Me: on/off, its name (the person picks it) and its cards.
            SettingsToggleRow(icon: .person, title: YasamLayout.shared.name,
                              subtitle: t("Logonun yanında. Kapatsan da verilerin kalır."),
                              isOn: Binding(get: { YasamLayout.shared.enabled }, set: { YasamLayout.shared.setEnabled($0) }))
            if YasamLayout.shared.enabled {
                SettingsDivider()
                SettingsActionRow(icon: .edit, title: t("Adını değiştir"), subtitle: t("Şu an: {0}", YasamLayout.shared.name)) {
                    showMeRename = true
                }
                SettingsDivider()
                SettingsActionRow(icon: .cards, title: t("Kartlar"), subtitle: t("Sırala, göster ya da gizle")) {
                    showYasamLayout = true
                }
            }
            SettingsDivider()
            SettingsToggleRow(icon: .check, title: t("Sade kartlar"),
                              subtitle: t("Tamamlamak için kartı sağa kaydır."), isOn: $plainCards)
            SettingsDivider()
            SettingsToggleRow(icon: .category, title: t("Bağlam kartları"), subtitle: t("Ana ekranın altında ara sıra öneri kartları"), isOn: $contextCards)
            SettingsDivider()
            // Kapalı / 7 gün / 14 gün, picked in a sheet.
            SettingsChoiceRow(icon: .calendar, title: t("Ana ekranda takvim"),
                              value: calendarHomeDays > 0 ? t("Önümüzdeki {0} gün", calendarHomeDays) : t("Kapalı")) { sheet = .calendar }
            SettingsDivider()
            // "Çıkma vakti": how the time to leave for a card's place is counted.
            SettingsChoiceRow(icon: .pin, title: t("Yola çıkış"), subtitle: t("Konumlu kartlarda ne zaman yola çıkacağın"),
                              value: (TravelMode(rawValue: travelModeRaw) ?? .average).label) { sheet = .travel }
            SettingsDivider()
            if RealPet.available {
                SettingsChoiceRow(icon: .cat, title: "Vi", subtitle: t("Ana ekrandaki kedi"), value: petMode == "kapali" ? t("Kapalı") : t("Açık")) { sheet = .vi }
            } else {
                SettingsToggleRow(icon: .cat, title: "Vi", subtitle: t("Geçici olarak devre dışı bırakıldı"), isOn: .constant(false), enabled: false)
            }
        }
        SettingsSectionHeader(title: t("DİL VE GÖRÜNÜM"))
        SettingsGlassGroup {
            SettingsChoiceRow(icon: .theme, title: t("Dil"), value: language.currentLabel) { sheet = .language }
            SettingsDivider()
            SettingsChoiceRow(icon: .theme, title: t("Uygulama simgesi"), value: iconDark ? t("Siyah") : t("Beyaz")) { sheet = .appIcon }
            SettingsDivider()
            SettingsChoiceRow(icon: .pin, title: t("Harita görünümü"),
                              value: (mapDark ? t("Koyu") : t("Açık")) + (mapPlain ? " · " + t("Sade") : "")) { sheet = .map }
            SettingsDivider()
            SettingsToggleRow(icon: .motionOff, title: t("Animasyonu azalt"), subtitle: t("Arayüz hareketlerini ve geçiş efektlerini sakinleştirir"), isOn: $reduceAnimations)
            SettingsDivider()
            SettingsToggleRow(icon: .blurOff, title: t("Dinamik bulanıklığı azalt"), subtitle: t("Bulanıklık efektleri yerine sabit koyu yüzeyler kullanır"), isOn: $reduceDynamicBlur)
        }
        SettingsSectionHeader(title: t("BAĞLANTILAR"))
        SettingsGlassGroup {
            SettingsActionRow(icon: .calendar, title: t("Takvim bağlantısı"), subtitle: t("Google / iCloud takvimlerini göster ve planlarını gönder")) {
                showCalendar = true
            }
            SettingsDivider()
            // Where songs open (music discovery's up-swipe, the music search's default).
            SettingsChoiceRow(icon: .music, title: t("Müzik uygulaması"), value: musicSource.label) { sheet = .music }
            SettingsDivider()
            // Apple Music hesabı: "Sana özel" in Müzik keşfi, a right swipe also adds to the library.
            let appleMusic = AppleMusicAccount.shared
            SettingsActionRow(icon: .music, title: t("Apple Music hesabı"),
                              subtitle: appleMusic.isConnected ? t("Bağlı · dokun, bağlantıyı kes") : t("Bağla · sana özel öneriler, REAL çalma listesi")) {
                if appleMusic.isConnected { appleMusic.disconnect() } else { appleMusic.connect() }
            }
        }
        SettingsSectionHeader(title: t("ÖNERİLER VE PUANLAR"))
        SettingsGlassGroup {
            // Puanlarım: film / dizi / bölüm puanlarını siler (şimdilik test için).
            // Öneriler (müzik, film / dizi, oyun): geçilenler yeniden gelebilir; kayıtlı listeler ve İzledim / Oynadım kalır.
            SettingsActionRow(icon: .music, title: t("Önerileri sıfırla"), subtitle: t("Müzik, film, dizi ve oyunda geçtiklerin yeniden gelebilir; listelerin silinmez")) {
                sheet = .suggestionReset
            }
            SettingsDivider()
            SettingsActionRow(icon: .delete, title: t("Puanlarımı sıfırla"), subtitle: t("Film, dizi ve bölüm puanlarının hepsini siler")) {
                sheet = .ratingReset
            }
        }
        SettingsSectionHeader(title: t("GİZLİLİK"))
        SettingsGlassGroup {
            SettingsActionRow(icon: .note, title: t("Veri kullanımı"), subtitle: t("Hesap, bulut, paylaşım ve cihaz izinleri")) {
                notice = t("Kartların, kategorilerin, su, mood ve kitap kayıtların bu iPhone'da saklanıyor. REAL hesabınla giriş yaptığında kartlar, kategoriler, mood ve su kayıtları hesabınla iki yönlü eşitlenir; durumu Hesapları yönet → Eşitleme'de görürsün.")
            }
            SettingsDivider()
            SettingsActionRow(icon: .note, title: t("AI ve gizlilik"), subtitle: t("Açıklamalar ve veri aktarımı onayları")) {
                showAiPrivacy = true
            }
            SettingsDivider()
            SettingsActionRow(icon: .note, title: t("Veri hakları ve talepler"), subtitle: t("Kopya, düzeltme, silme veya itiraz talebi")) {
                notice = t("Hesap verilerin için kopya, düzeltme veya silme talebini gizlilik sayfasındaki adresten yapabilirsin. Bu iPhone'daki verileri uygulamayı silerek tamamen kaldırabilirsin.")
            }
            SettingsDivider()
            // Off by default: the profile photo goes to Kişilerim and shared-category people only when this is on.
            SettingsToggleRow(icon: .person, title: t("Fotoğrafımı kişilerimle paylaş"),
                              subtitle: t("Profil fotoğrafın Kişilerim'de ve ortak kategorilerde görünür"),
                              isOn: Binding(get: { sharePhoto }, set: { on in
                                  sharePhoto = on
                                  ProfilePictures.sharePhoto = on
                                  Task { await ProfilePictures.push() }
                              }))
            // Cards and board invites sent to this account's e-mail: from everyone, or only from Kişilerim.
            if RealAuth.shared.account != nil {
                SettingsDivider()
                SettingsToggleRow(icon: .person, title: t("Sadece Kişilerim ulaşsın"),
                                  subtitle: t("Açıkken Kişilerim dışındakiler sana kart gönderemez, seni panoya çağıramaz."),
                                  isOn: Binding(get: { contactsOnly ?? false }, set: { setContactsOnly($0) }),
                                  enabled: contactsOnly != nil)
                    .task { if contactsOnly == nil { contactsOnly = try? await RealSafety.shared.contactsOnly() } }
                SettingsDivider()
                SettingsActionRow(icon: .person, title: t("Engellenenler"), subtitle: t("Engellediğin kişiler. Buradan engeli kaldırabilirsin.")) {
                    showBlocked = true
                }
            }
        }
        SettingsSectionHeader(title: t("YARDIM"))
        SettingsGlassGroup {
            SettingsActionRow(icon: .note, title: t("Bize yaz"), subtitle: RealSafety.contactEmail) {
                if let url = URL(string: "mailto:" + RealSafety.contactEmail) {
                    openURL(url) { accepted in if !accepted { RealToast.shared.show(t("E-posta uygulaması bulunamadı.")) } }
                }
            }
            SettingsDivider()
            SettingsActionRow(icon: .note, title: t("Kullanım Koşulları"), subtitle: t("Uygunsuz içeriğe sıfır tolerans; şikayetler 24 saat içinde incelenir.")) {
                if let url = RealSafety.termsURL { openURL(url) }
            }
        }
        SettingsSectionHeader(title: t("HAKKINDA"))
        SettingsGlassGroup {
            HStack(spacing: 14) {
                ActionIcon(.checklist, color: .white, size: 20)
                VStack(alignment: .leading, spacing: 0) {
                    Text("REAL").font(RealFont.inter(15, .medium)).foregroundStyle(.white)
                    Text("v" + (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "-"))
                        .font(RealFont.inter(12)).foregroundStyle(Color(argb: 0xFFA3A3AB))
                }
                Spacer()
            }
            .padding(.horizontal, 16).padding(.vertical, 14)
            SettingsDivider()
            SettingsActionRow(icon: .note, title: t("Açık kaynak lisansları"), subtitle: t("Humation, Tabler Icons ve üçüncü taraf bildirimleri")) { showLicenses = true }
            SettingsDivider()
            SettingsActionRow(icon: .note, title: t("Veri kaynakları ve lisanslar"), subtitle: t("TheTVDB, TVmaze ve IGDB")) {
                withAnimation(.easeOut(duration: 0.2)) { page = .sources }
            }
        }
        if RealBuild.developerTools {
            SettingsSectionHeader(title: t("GELİŞTİRİCİ"))
            SettingsGlassGroup {
                SettingsActionRow(icon: .settings, title: t("Geliştirici araçları"), subtitle: t("Tanılama, testler ve tasarım demoları")) {
                    withAnimation(.easeOut(duration: 0.2)) { page = .developer }
                }
            }
        }
        Color.clear.frame(height: 40)
    }

    /// Opens the Varınca / Ayrılınca focus screen as a notification tap would: a card with a place trigger, else an
    /// open checklist card, else a sample list (nothing written). The place falls back to a test spot in Kadıköy.
    private func openArrivalTest(onExit: Bool) {
        let card = store.reminders.first { $0.locationTrigger != nil && !$0.isCompleted }
            ?? store.reminders.first { $0.isChecklist && !$0.checklistItems.isEmpty && !$0.isCompleted }
        let trigger = card?.locationTrigger
        let place = card?.location
        let ctx = ArrivalFocusContext(
            id: card?.id ?? -9_001,
            placeName: trigger?.placeName ?? place?.placeName ?? t("Test konumu"),
            onExit: onExit,
            latitude: trigger?.latitude ?? place?.latitude ?? 40.9901,
            longitude: trigger?.longitude ?? place?.longitude ?? 29.0290,
            sample: card == nil
        )
        NotificationCenter.default.post(name: .realOpenReminder, object: nil, userInfo: ctx.userInfo)
    }

    @ViewBuilder
    private var developerPage: some View {
        SettingsSectionHeader(title: t("GELİŞTİRİCİ ARAÇLARI"))
        SettingsGlassGroup {
            SettingsToggleRow(icon: .settings, title: t("Eğitim ipuçları hep açık"), subtitle: t("Geliştirirken her dokunuşta ipucu çıkar; kapalıyken her ipucu bir kez"),
                              isOn: Binding(get: { RealTips.shared.alwaysOn }, set: { RealTips.shared.setAlwaysOn($0) }))
            SettingsDivider()
            SettingsActionRow(icon: .settings, title: t("Eğitimi sıfırla"), subtitle: t("Görülen ipuçları yeniden birer kez çıkar")) {
                RealTips.shared.resetSeen()
                RealToast.shared.show(t("Eğitim sıfırlandı"))
            }
            SettingsDivider()
            SettingsActionRow(icon: .settings, title: t("İpucunu dene"), subtitle: t("Örnek eğitim ipucunu gösterir")) {
                RealTips.shared.show("test", force: true)
            }
            // Hidden while achievements are paused: every part is open anyway.
            if !AvatarUnlocks.paused {
                SettingsDivider()
                SettingsToggleRow(icon: .person, title: t("Tüm avatar parçaları açık"),
                                  subtitle: t("Deneme için: başarım ödülü olan kilitli parçalar da seçilebilir."),
                                  isOn: Binding(get: { AvatarUnlocks.allOpen }, set: { AvatarUnlocks.allOpen = $0 }))
            }
        }
        SettingsSectionHeader(title: t("BİLDİRİM TESTİ"))
        SettingsGlassGroup {
            // The status pill is one line: the card plan and the last refusal go in the subtitle.
            let testLines = notificationTest?.components(separatedBy: "\n") ?? []
            SettingsStatusRow(icon: .bell, title: t("Bildirim testi"), status: testLines.first ?? "", statusColor: Color(argb: 0xFF91B9FF),
                              subtitle: testLines.count > 1 ? testLines.dropFirst().joined(separator: "\n")
                                                            : t("10 saniye sonra deneme bildirimi gelir ve bekleyen bildirim sayısı görünür."),
                              actionLabel: t("Dene")) {
                Task { notificationTest = await NotificationScheduler.sendTest() }
            }
        }
        SettingsSectionHeader(title: t("VARINCA / AYRILINCA TESTİ"))
        SettingsGlassGroup {
            SettingsActionRow(icon: .pin, title: t("Varınca ekranını dene"), subtitle: t("Konumla hatırlatma kurulu kart, yoksa listeli kart, yoksa örnek liste")) {
                openArrivalTest(onExit: false)
            }
            SettingsDivider()
            SettingsActionRow(icon: .pin, title: t("Ayrılınca ekranını dene"), subtitle: t("Aynı kartla, konumdan ayrılmış gibi")) {
                openArrivalTest(onExit: true)
            }
        }
        SettingsSectionHeader(title: t("BAĞLAM KARTLARI TESTİ"))
        SettingsGlassGroup {
            let tests: [(ContextCardType, ActionGlyph, String)] = [(.water, .bell, t("Su kartını göster")), (.mood, .moodNeutral, t("Mood kartını göster")),
                                                                  (.book, .note, t("Kitap kartını göster")), (.media, .video, t("Film & dizi kartını göster")),
                                                                  (.watch, .play, t("Sıradaki bölüm kartını göster")), (.listen, .music, t("Müzik kartını göster")),
                                                                  (.play, .cards, t("Oyun kartını göster")), (.journal, .edit, t("Günlük kartını göster"))]
            SettingsActionRow(icon: .cards, title: t("Tüm kartları göster"), subtitle: t("Sadece test: bütün türler sırayla gelir (normalde günde en fazla 2 kart)")) {
                ContextCardStore.forceAll()
                notice = t("Kartlar ana ekranda Kartlarım'ın en üstünde, sırayla görünecek.")
            }
            SettingsDivider()
            ForEach(Array(tests.enumerated()), id: \.offset) { i, test in
                if i > 0 { SettingsDivider() }
                SettingsActionRow(icon: test.1, title: test.2, subtitle: t("Saat ve limit kurallarını yok sayar; Kartlarım'ın en üstünde görünür")) {
                    ContextCardStore.force(test.0)
                    notice = t("Kart ana ekranda Kartlarım'ın en üstünde görünecek.")
                }
            }
            SettingsDivider()
            SettingsActionRow(icon: .undo, title: t("Kart geçmişini sıfırla"), subtitle: t("Günlük limit, bekleme ve sessize alma sayaçlarını temizler")) {
                ContextCardStore.update { ContextCardHistory(enabled: $0.enabled) }
                notice = t("Bağlam kartı geçmişi sıfırlandı.")
            }
        }
        SettingsSectionHeader(title: t("MOOD TEST VE VERİ"))
        SettingsGlassGroup {
            VStack(alignment: .leading, spacing: 10) {
                Text(t("Mood Test ve Veri")).font(RealFont.inter(15)).foregroundStyle(.white)
                Text(t("Mood kayıtlarını geliştirme sırasında sıfırla")).font(RealFont.inter(12)).foregroundStyle(Color(argb: 0xFFA5A5AF))
                Button { showClearMoods = true } label: {
                    Text(t("Tüm moodları sil")).font(RealFont.inter(13, .semibold)).foregroundStyle(Color(argb: 0xFFFF6B72))
                }
                .buttonStyle(.plain)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16).padding(.vertical, 14)
        }
        Color.clear.frame(height: 40)
    }

    @ViewBuilder
    private var sourcesPage: some View {
        SettingsSectionHeader(title: t("VERİ KAYNAKLARI VE LİSANSLAR"))
        ForEach(CatalogSourceNotice.all, id: \.name) { source in
            SettingsGlassGroup {
                SettingsActionRow(icon: .note, title: source.name, subtitle: t("Resmî kaynağı aç")) { if let u = URL(string: source.website) { openURL(u) } }
                Text(t(source.summary)).font(RealFont.inter(13)).foregroundStyle(Color(argb: 0xFFA3A3AB)).lineSpacing(6)
                    .padding(.horizontal, 16).padding(.vertical, 12)
                SettingsDivider()
                SettingsActionRow(icon: .note, title: t("Lisans ve kullanım koşulları"), subtitle: source.name) { if let u = URL(string: source.terms) { openURL(u) } }
            }
            .padding(.bottom, 10)
        }
        Color.clear.frame(height: 40)
    }

    private func refreshNotificationStatus() async {
        let s = await UNUserNotificationCenter.current().notificationSettings()
        notificationsAllowed = s.authorizationStatus == .authorized || s.authorizationStatus == .provisional
    }
}

struct CatalogSourceNotice {
    let name: String
    let summary: String
    let website: String
    let terms: String

    static var all: [CatalogSourceNotice] {
        [
            CatalogSourceNotice(name: "TheTVDB", summary: t("Film bilgileri TheTVDB tarafından sağlanır. API kullanımı TheTVDB'nin proje lisansı ve kullanım koşullarına tabidir. Afişler ve oyuncu görselleri ilgili hak sahiplerine aittir; API erişimi görsel kullanım haklarını otomatik olarak vermez."), website: "https://thetvdb.com/", terms: "https://www.thetvdb.com/api-information"),
            CatalogSourceNotice(name: "TVmaze", summary: t("Dizi bilgileri TVmaze tarafından sağlanır. API verileri CC BY-SA lisansıyla sunulur; kaynak gösterme ve uyarlanmış materyal için aynı lisans koşullarını koruma yükümlülüğü vardır. Kapaklar ve oyuncu görselleri ilgili hak sahiplerine aittir."), website: "https://www.tvmaze.com/", terms: "https://www.tvmaze.com/api#licensing"),
            CatalogSourceNotice(name: "IGDB", summary: t("Oyun bilgileri ve kapaklar IGDB'den alınır. IGDB, ticari kullanım için partner başvurusu ve görünür kaynak gösterimi ister. API'nin ücretsiz sunulması bu başvuru koşulunu kaldırmaz. Oyun kapakları ve marka hakları ilgili hak sahiplerine aittir."), website: "https://www.igdb.com/", terms: "https://api-docs.igdb.com/#business-related-faq"),
            CatalogSourceNotice(name: "Apple iTunes", summary: t("Müzik araması, kapaklar ve önizleme bağlantıları Apple iTunes Search API'den alınır. Önizlemeler tanıtım amaçlıdır; indirilip kitaplığa kaydedilmez. Apple'ın önizleme, kaynak gösterimi ve mağazaya bağlantı koşulları geçerlidir."), website: "https://www.apple.com/itunes/", terms: "https://developer.apple.com/library/archive/documentation/AudioVideo/Conceptual/iTuneSearchAPI/index.html"),
            CatalogSourceNotice(name: "OpenFreeMap / OpenStreetMap", summary: t("Harita karoları OpenFreeMap üzerinden gelir. OpenMapTiles ve OpenStreetMap katkıda bulunanları harita verisinin kaynaklarıdır. Haritada görünen kaynak gösterimi korunmalıdır; bu sayfa harita üzerindeki kaynak gösteriminin yerine geçmez."), website: "https://openfreemap.org/", terms: "https://osmfoundation.org/wiki/Licence/Attribution_Guidelines"),
        ]
    }
}

// MARK: - Layout pieces (LiquidSettingsLayout.kt + SettingsScreen.kt private composables)

/// SettingsLayout: black backdrop with soft glows, a top glass bar (back · "Ayarlar") and a large glass sheet body.
struct SettingsLayout<Content: View>: View {
    let onBack: () -> Void
    var title = t("Ayarlar")
    /// The page itself follows the back swipe (a page that closes); off for a sub-page, which steps back instead.
    var interactiveBack = false
    @ViewBuilder let content: () -> Content

    var body: some View {
        ZStack(alignment: .top) {
            GeometryReader { g in
                ZStack {
                    Color.black
                    RadialGradient(colors: [.white.opacity(0.075), .clear], center: UnitPoint(x: 0.82, y: 0.08), startRadius: 0, endRadius: g.size.width * 0.78)
                    RadialGradient(colors: [.white.opacity(0.055), .clear], center: UnitPoint(x: 0.12, y: 0.82), startRadius: 0, endRadius: g.size.width * 0.92)
                    LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: Color(argb: 0x12000000), location: 0.64),
                                           .init(color: Color(argb: 0xA6000000), location: 1)], startPoint: .top, endPoint: .bottom)
                }
            }
            .ignoresSafeArea()
            // One layer: the groups scroll straight on the page and pass under the header. The page used to sit in a
            // large glass box of its own, which cut the groups' corners and let their edges run past its rounded end.
            ScrollView {
                VStack(alignment: .leading, spacing: 0) { content() }
                    .padding(.horizontal, 16).padding(.top, 4).padding(.bottom, 28)
            }
            .scrollIndicators(.hidden)
            .safeAreaInset(edge: .top, spacing: 6) { header }
        }
        .background(Color.black.ignoresSafeArea())
        // Pages, as in iOS's own Settings: the back button or a swipe from the left edge (a sub-page first).
        .edgeSwipeBack(enabled: !interactiveBack) { onBack() }
        .interactiveEdgeBack(enabled: interactiveBack) { onBack() }
    }

    private var header: some View {
            ZStack {
                HStack {
                    Button(action: onBack) {
                        ActionIcon(.back, color: .white, size: 20).frame(width: 44, height: 44)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(t("Geri"))
                    Spacer()
                }
                Text(title).font(RealFont.inter(18, .semibold)).kerning(-0.3).foregroundStyle(.white)
            }
            .padding(.horizontal, 4)
            .frame(height: 52)
            // Frosted: rows pass under the header now, and clear glass let their words read through the title.
            .liquidGlass(RoundedRectangle(cornerRadius: 26, style: .continuous), role: .chrome, frosted: true)
            .padding(.horizontal, 16).padding(.top, 8)
            // The status bar above it darkens, so scrolled rows fade out instead of running under the clock.
            .background(alignment: .top) {
                LinearGradient(colors: [.black, .black.opacity(0.8), .clear], startPoint: .top, endPoint: .bottom)
                    .padding(.bottom, -14)
                    .ignoresSafeArea(edges: .top)
                    .allowsHitTesting(false)
            }
    }
}

struct SettingsSectionHeader: View {
    let title: String
    var body: some View {
        Text(title).font(RealFont.inter(11.5, .semibold)).kerning(1.2).foregroundStyle(Color(argb: 0xFFA3A3AB).opacity(0.9))
            .padding(.leading, 12).padding(.top, 22).padding(.bottom, 9)
    }
}

struct SettingsGlassGroup<Content: View>: View {
    @ViewBuilder let content: () -> Content
    var body: some View {
        VStack(alignment: .leading, spacing: 0) { content() }
            .padding(.vertical, 4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 28, style: .continuous)
                .fill(LinearGradient(colors: [Color(argb: 0xB5202022), Color(argb: 0xCC0D0D0F)], startPoint: .top, endPoint: .bottom)))
            .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous).strokeBorder(liquidRim(.chrome), lineWidth: 0.65))
    }
}

struct SettingsDivider: View {
    var body: some View {
        Rectangle().fill(.white.opacity(0.07)).frame(height: 0.75).padding(.leading, 64).padding(.trailing, 16)
    }
}

/// SettingsIconTile: 36pt liquid tile holding a 19pt glyph.
struct SettingsIconTile: View {
    let icon: ActionGlyph
    var body: some View {
        ActionIcon(icon, color: .white, size: 19)
            .frame(width: 36, height: 36)
            .background(RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(LinearGradient(colors: [.white.opacity(0.17), .white.opacity(0.06)], startPoint: .top, endPoint: .bottom)))
            .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(liquidRim(.chrome), lineWidth: 0.75))
    }
}

private struct SettingsTexts: View {
    let title: String
    let subtitle: String
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(RealFont.inter(16)).kerning(-0.2).foregroundStyle(.white)
            if !subtitle.isEmpty {
                Text(subtitle).font(RealFont.inter(12.5)).foregroundStyle(Color(argb: 0xFF9A9AA5)).lineSpacing(4).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

struct SettingsToggleRow: View {
    let icon: ActionGlyph
    let title: String
    let subtitle: String
    @Binding var isOn: Bool
    var enabled = true

    var body: some View {
        HStack(spacing: 14) {
            SettingsIconTile(icon: icon)
            SettingsTexts(title: title, subtitle: subtitle).frame(maxWidth: .infinity, alignment: .leading).padding(.trailing, 12)
            Toggle("", isOn: $isOn).labelsHidden().tint(Color(argb: 0xFF3B82F6)).disabled(!enabled)
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .opacity(enabled ? 1 : 0.5)
        .contentShape(Rectangle())
        .onTapGesture { if enabled { isOn.toggle() } }
    }
}

struct SettingsActionRow: View {
    let icon: ActionGlyph
    let title: String
    let subtitle: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                SettingsIconTile(icon: icon)
                SettingsTexts(title: title, subtitle: subtitle).frame(maxWidth: .infinity, alignment: .leading).padding(.trailing, 8)
                ActionIcon(.chevronRight, color: Color(argb: 0xFF75757F), size: 16)
            }
            .padding(.horizontal, 14).padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct SettingsStatusRow: View {
    let icon: ActionGlyph
    let title: String
    let status: String
    let statusColor: Color
    let subtitle: String
    let actionLabel: String?
    let action: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 14) {
                SettingsIconTile(icon: icon)
                VStack(alignment: .leading, spacing: 0) {
                    HStack {
                        Text(title).font(RealFont.inter(16)).kerning(-0.2).foregroundStyle(.white)
                        Spacer(minLength: 8)
                        Text(status).font(RealFont.inter(12, .medium)).foregroundStyle(statusColor).lineLimit(1)
                            .padding(.horizontal, 10).padding(.vertical, 3)
                            .background(Capsule().fill(statusColor.opacity(0.14)))
                            .overlay(Capsule().strokeBorder(statusColor.opacity(0.30), lineWidth: 0.75))
                    }
                    .frame(minHeight: 36)
                    Text(subtitle).font(RealFont.inter(12.5)).foregroundStyle(Color(argb: 0xFF9A9AA5)).lineSpacing(4).fixedSize(horizontal: false, vertical: true)
                }
            }
            if let actionLabel {
                // A link under the text (it used to be a large button on a line of its own, making the row tall).
                Button(action: action) {
                    HStack(spacing: 3) {
                        Text(actionLabel).font(RealFont.inter(13.5, .semibold))
                        ActionIcon(.chevronRight, color: Color(argb: 0xFF91B9FF), size: 12)
                    }
                    .foregroundStyle(Color(argb: 0xFF91B9FF))
                    .padding(.vertical, 4)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.leading, 50).padding(.top, 4)
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
    }
}

/// LicensesDialog: Humation / Tabler Icons / Inter tabs with the bundled license text.
struct LicensesSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var index = 0
    private var entries: [(String, String, String)] {
        [("Humation", t("Humation 1 avatar varlıkları (MIT)"), "Humation-MIT"),
         ("Tabler Icons", t("Tabler Icons vektör simge seti (MIT)"), "Tabler-Icons-MIT"),
         ("Inter Font", t("Inter değişken yazı tipi (SIL OFL 1.1)"), "Inter-OFL")]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(t("Açık kaynak lisansları")).font(RealFont.inter(18, .semibold)).foregroundStyle(.white)
                Text(t(entries[index].1)).font(RealFont.inter(12)).foregroundStyle(Color(argb: 0xFF9D9DA7))
            }
            HStack(spacing: 0) {
                ForEach(entries.indices, id: \.self) { i in
                    Button { index = i } label: {
                        Text(entries[i].0).font(RealFont.inter(12, i == index ? .semibold : .regular))
                            .foregroundStyle(i == index ? .white : Color(argb: 0xFF90909A))
                            .frame(maxWidth: .infinity).padding(.vertical, 6)
                            .background(RoundedRectangle(cornerRadius: 8).fill(i == index ? Color(argb: 0xFF333338) : .clear))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(2)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color(argb: 0xFF202024)))
            ScrollView {
                Text(text).font(.system(size: 11, design: .monospaced)).foregroundStyle(Color(argb: 0xFFCBCBD4)).lineSpacing(5)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(12)
            .frame(height: 280)
            .background(RoundedRectangle(cornerRadius: 12).fill(Color(argb: 0xFF0F0F12)))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color(argb: 0xFF28282C), lineWidth: 0.75))
            HStack {
                Spacer()
                Button(t("Kapat")) { dismiss() }.font(RealFont.inter(15, .semibold)).foregroundStyle(Color(argb: 0xFF91B9FF))
            }
        }
        .padding(22)
        .presentationDetents([.medium, .large])
        .presentationBackground(Color(argb: 0xFF15161A))
    }

    private var text: String {
        guard let url = Bundle.main.url(forResource: entries[index].2, withExtension: "txt"),
              let s = try? String(contentsOf: url, encoding: .utf8) else { return t("Lisans metni okunamadı.") }
        return s
    }
}


/// Hesapları yönet (AccountManagementSheet.kt): the account card with "Adını değiştir", reload cards, sign out.
struct AccountManageSheet: View {
    let onEditName: () -> Void
    let onRestore: () -> Void
    let onSignOut: () -> Void
    @State private var auth = RealAuth.shared
    @State private var confirmDelete = false
    @State private var cloud = RealCloudSync.shared
    @State private var syncing = false
    @State private var showIssues = false
    @State private var issueLimit = 5
    /// The choice waiting for "Onayla" (conflict id + choice).
    @State private var pendingChoice: (String, RealCloudSync.Choice)?
    @State private var openConflicts: Set<String> = []
    @State private var bulkConfirm = false
    @State private var deleteConfirm = false
    @State private var localSize = "…"
    @State private var cloudData = CloudAccountData()
    @Environment(ReminderStore.self) private var store
    @Environment(LifeStore.self) private var life

    private var syncLine: String {
        if let e = cloud.lastError { return t("Son deneme olmadı: {0}", e) }
        guard let date = cloud.lastSuccess else { return t("Bu oturumda henüz eşitlenmedi.") }
        return t("Son eşitleme: {0}", date.formatted(.relative(presentation: .named, unitsStyle: .wide).locale(I18n.locale)))
    }

    private func syncNow() {
        syncing = true
        Task { await cloud.runFully(store, life); syncing = false }
    }

    /// Edits this iPhone sent for records another device had deleted: the deletion stood. Shown once.
    @ViewBuilder private var deletedElsewhereBox: some View {
        if !cloud.deletedElsewhere.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text(t("Başka cihazda silindi")).font(RealFont.inter(13, .medium)).foregroundStyle(.white)
                Text(t("Bunları bu iPhone'da değiştirmiştin ama başka bir cihazda silinmişlerdi; silme geçerli oldu."))
                    .font(RealFont.inter(12)).foregroundStyle(Color(argb: 0xFF8A8A93)).fixedSize(horizontal: false, vertical: true)
                ForEach(Array(cloud.deletedElsewhere.prefix(8).enumerated()), id: \.offset) { _, title in
                    Text("• " + title).font(RealFont.inter(12)).foregroundStyle(Color(argb: 0xFFA4A4AD)).lineLimit(1)
                }
            }
            .padding(10).frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.white.opacity(0.05)))
            .onDisappear { cloud.clearDeletedElsewhere() }
        }
    }

    /// The mass-delete check held this run's deletions: nothing leaves the account until the person allows it.
    @ViewBuilder private var heldDeletionsBox: some View {
        if cloud.heldDeletions > 0 {
            VStack(alignment: .leading, spacing: 6) {
                Text(t("Toplu silme bekletildi")).font(RealFont.inter(13, .medium)).foregroundStyle(.white)
                Text(t("Bu eşitleme hesabından {0} kaydı silecekti. Bu iPhone'daki veriler kaybolmuş olabilir; sen izin vermeden hiçbiri silinmez.", cloud.heldDeletions))
                    .font(RealFont.inter(12)).foregroundStyle(Color(argb: 0xFF8A8A93)).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 14) {
                    if deleteConfirm {
                        Button(t("Onayla: {0} kaydı hesaptan sil", cloud.heldDeletions)) {
                            deleteConfirm = false
                            act { await cloud.allowHeldDeletions(store, life) }
                        }
                        Button(t("Vazgeç")) { deleteConfirm = false }
                    } else {
                        Button(t("Silmeye izin ver")) { deleteConfirm = true }
                    }
                }
                .font(RealFont.inter(13, .medium)).foregroundStyle(.white).disabled(syncing)
            }
            .padding(10).frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.white.opacity(0.05)))
        }
    }

    private func act(_ work: @escaping () async -> Void) {
        syncing = true
        Task { await work(); syncing = false }
    }

    private func choiceLabel(_ c: RealCloudSync.ConflictInfo, _ choice: RealCloudSync.Choice) -> String {
        switch choice {
        case .keepLocal: return t("Bu iPhone'daki sürüm hesaba gönderilecek; hesaptaki sürüm değişecek.")
        case .useAccount: return c.remote == nil ? t("Kart bu iPhone'dan da kaldırılacak.") : t("Bu iPhone'da hesaptaki sürüm kullanılacak.")
        case .keepAsNewCard: return c.remote == nil
            ? t("Kart hesaba yeni bir kart olarak gönderilecek; bu iPhone'da içeriği aynen kalır.")
            : t("Bu iPhone'daki içerik ayrı bir kartta korunacak; eski karta hesaptaki sürüm uygulanacak.")
        }
    }

    @ViewBuilder private func conflictRow(_ c: RealCloudSync.ConflictInfo) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            // One line per conflict; tapping it opens the versions and the choices.
            Button {
                withAnimation(.snappy) { if openConflicts.contains(c.id) { openConflicts.remove(c.id) } else { openConflicts.insert(c.id) } }
            } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(c.title).font(RealFont.inter(13, .medium)).foregroundStyle(.white).lineLimit(1)
                        Text(c.remote == nil ? t("Hesapta silinmiş") : (c.isCard ? t("İki tarafta da değişti") : t("Kayıt sürümleri çakışıyor")))
                            .font(RealFont.inter(12)).foregroundStyle(Color(argb: 0xFFFFD27A))
                    }
                    Spacer()
                    Image(systemName: openConflicts.contains(c.id) ? "chevron.up" : "chevron.down").font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color(argb: 0xFF9A9AA4))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if openConflicts.contains(c.id) {
            Text(c.remote == nil ? t("Başka bir cihazda silindi ama bu iPhone'da değişmişti. Ne olacağını sen seç.")
                                 : t("İki tarafta da değişti; hiçbiri ezilmedi. Karşılaştırıp seç."))
                .font(RealFont.inter(12)).foregroundStyle(Color(argb: 0xFF8A8A93)).fixedSize(horizontal: false, vertical: true)
            Text(t("Bu iPhone'daki")).font(RealFont.inter(11, .medium)).foregroundStyle(Color(argb: 0xFF6FD6FF))
            Text(c.local).font(RealFont.inter(12)).foregroundStyle(.white.opacity(0.85)).fixedSize(horizontal: false, vertical: true)
            Text(t("Hesaptaki")).font(RealFont.inter(11, .medium)).foregroundStyle(Color(argb: 0xFF6FD6FF))
            Text(c.remote ?? t("Silinmiş kayıt")).font(RealFont.inter(12)).foregroundStyle(.white.opacity(0.85)).fixedSize(horizontal: false, vertical: true)
            if let chosen = pendingChoice, chosen.0 == c.id {
                Text(choiceLabel(c, chosen.1)).font(RealFont.inter(12)).foregroundStyle(Color(argb: 0xFFFFD27A)).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 14) {
                    Button(t("Onayla")) {
                        let (id, choice) = chosen
                        pendingChoice = nil
                        act { await cloud.resolve(id, choice, store, life) }
                    }
                    Button(t("Vazgeç")) { pendingChoice = nil }
                }
                .font(RealFont.inter(13, .medium)).foregroundStyle(.white).disabled(syncing)
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    if c.isCard && c.remote == nil { Button(t("Hesaba geri yükle")) { pendingChoice = (c.id, .keepAsNewCard) } }
                    if c.remote != nil { Button(t("Bu iPhone'dakini koru")) { pendingChoice = (c.id, .keepLocal) } }
                    Button(c.remote == nil ? t("Silmeyi uygula (bu iPhone'dan da kaldır)") : t("Hesaptakini kullan")) { pendingChoice = (c.id, .useAccount) }
                    if c.isCard && c.remote != nil { Button(t("Yeni kart olarak sakla")) { pendingChoice = (c.id, .keepAsNewCard) } }
                }
                .font(RealFont.inter(13, .medium)).foregroundStyle(.white).disabled(syncing)
            }
            }
        }
        .padding(10).frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.white.opacity(0.05)))
    }

    @ViewBuilder private func issueRow(_ issue: RealCloudSync.Issue) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(issue.title).font(RealFont.inter(13, .medium)).foregroundStyle(.white).lineLimit(1)
            Text(issue.reason).font(RealFont.inter(12)).foregroundStyle(Color(argb: 0xFFA4A4AD)).fixedSize(horizontal: false, vertical: true)
            Text(issue.hasAccountCopy ? t("Bu iPhone'daki sürüm korunuyor. Kartı düzenlersen kendiliğinden tekrar gönderilir.")
                                      : t("Bu kayıt hesabına hiç ulaşmadı; bu iPhone'daki sürüm korunuyor."))
                .font(RealFont.inter(12)).foregroundStyle(Color(argb: 0xFF8A8A93)).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 14) {
                Button(t("Tekrar dene")) { syncNow() }
                if issue.hasAccountCopy { Button(t("Hesaptakini kullan")) { act { await cloud.useAccount(forRefused: issue.id, store, life) } } }
            }
            .font(RealFont.inter(13, .medium)).foregroundStyle(.white).disabled(syncing)
        }
        .padding(10).frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.white.opacity(0.05)))
    }

    private func measureLocal() async {
        let dir = AttachmentStorage.directory
        let bytes = await Task.detached { () -> Int64 in
            let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.fileSizeKey])) ?? []
            return files.reduce(Int64(0)) { $0 + Int64((try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
        }.value
        localSize = ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
    @State private var deleting: String?
    @State private var deleteError: String?
    @State private var askDeletePassword = false
    @State private var deletePassword = ""

    /// AccountManagementSheet "Veri ve silme": Google sign-in again (the server wants a fresh one), start the account
    /// erasure, follow it to the end, then delete the Firebase account. Cards on this iPhone stay.
    private func deleteAccount(password: String? = nil) {
        // An e-mail account confirms with its password instead of Google.
        if RealAuth.shared.usesPassword && password == nil { deletePassword = ""; askDeletePassword = true; return }
        deleteError = nil
        deleting = password != nil ? t("Şifre doğrulanıyor…") : (RealAuth.shared.usesApple ? t("Apple ile doğrulanıyor…") : t("Google ile doğrulanıyor…"))
        Task {
            do {
                if let password { try await RealAuth.shared.reauthenticateWithPassword(password) }
                else if RealAuth.shared.usesApple { try await RealAuth.shared.reauthenticateWithApple() }
                else { try await RealAuth.shared.reauthenticateWithGoogle() }
                deleting = t("Bulut verileri siliniyor…")
                let op = UUID().uuidString.lowercased()
                var r = try await RealBackend.post("/api/account/v1/erasure",
                    ["operationId": op, "mode": "ACCOUNT", "confirmation": "DELETE_ACCOUNT", "deleteOwnedBoards": true], timeout: 60)
                let operation = ((r["erasure"] as? [String: Any])?["operationId"] as? String) ?? op
                for _ in 0..<40 {
                    if ((r["erasure"] as? [String: Any])?["phase"] as? String) == "COMPLETE" { break }
                    try await Task.sleep(for: .seconds(2))
                    r = try await RealBackend.post("/api/account/v1/erasure/continue", ["operationId": operation], timeout: 60)
                }
                guard ((r["erasure"] as? [String: Any])?["phase"] as? String) == "COMPLETE" else {
                    throw CalendarCardPublisher.Failure(errorDescription: t("Silme sürüyor. Birazdan yeniden dene; işlem kaldığı yerden devam eder."))
                }
                deleting = t("Hesap siliniyor…")
                RealCloudSync.shared.reset()
                try await RealAuth.shared.deleteFirebaseUser()
                deleting = nil
                onSignOut()
            } catch {
                deleting = nil
                deleteError = (error as? LocalizedError)?.errorDescription ?? RealBackend.message(for: error)
            }
        }
    }

    var body: some View {
        ScrollView {
        VStack(alignment: .leading, spacing: 14) {
            Capsule().fill(Color(argb: 0xFF666669)).frame(width: 34, height: 3).frame(maxWidth: .infinity)
            Text(t("Hesapları yönet")).font(RealFont.inter(26, .semibold)).foregroundStyle(.white)
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 14) {
                    ProfileAvatar(name: auth.account?.displayName ?? "REAL", size: 48)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(auth.account?.displayName ?? t("REAL hesabı")).font(RealFont.inter(17, .medium)).foregroundStyle(.white).lineLimit(1)
                        if let email = auth.account?.email { Text(email).font(RealFont.inter(13)).foregroundStyle(Color(argb: 0xFFA4A4AD)).lineLimit(1) }
                    }
                }
                HStack(spacing: 10) {
                    Text(t("Ortak kategorilerde ve paylaşımlarda bu ad görünür.")).font(RealFont.inter(13)).foregroundStyle(Color(argb: 0xFFA4A4AD))
                    Spacer(minLength: 8)
                    Button(t("Adını değiştir"), action: onEditName)
                        .font(RealFont.inter(13, .medium)).foregroundStyle(.white)
                        .padding(.horizontal, 12).padding(.vertical, 7).background(Capsule().fill(.white.opacity(0.10)))
                }
            }
            .padding(16)
            .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(.white.opacity(0.05)))
            // Eşitleme ve bu cihazdaki alan (SyncManagementPanel / LocalStoragePanel, short).
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(t("Eşitleme")).font(RealFont.inter(15, .medium)).foregroundStyle(.white)
                    Spacer()
                    Button(syncing ? t("Eşitleniyor…") : t("Şimdi eşitle")) { syncNow() }
                        .font(RealFont.inter(13, .medium)).foregroundStyle(.white).disabled(syncing)
                }
                Text(syncLine).font(RealFont.inter(13)).foregroundStyle(cloud.lastError == nil ? Color(argb: 0xFFA4A4AD) : Color(argb: 0xFFFFB4AB))
                Text(t("Kartlar, kategoriler, mood ve su kayıtları bu iPhone ile hesabın arasında iki yönlü eşitlenir. Bir kart iki tarafta da değişirse ya da hesapta silinirse hiçbiri ezilmez; ne olacağını sen seçersin."))
                    .font(RealFont.inter(12)).foregroundStyle(Color(argb: 0xFF8A8A93)).fixedSize(horizontal: false, vertical: true)
                let waiting = cloud.issues.count + cloud.conflicts.count
                if cloud.lastError == nil && cloud.lastSuccess != nil {
                    Text(waiting == 0 ? t("Bekleyen kayıt yok.") : t("{0} kayıt senin seçimini bekliyor · diğerleri eşitlendi", waiting))
                        .font(RealFont.inter(13)).foregroundStyle(waiting == 0 ? Color(argb: 0xFFA4A4AD) : Color(argb: 0xFFFFD27A))
                }
                heldDeletionsBox
                deletedElsewhereBox
                if waiting > 0 {
                    Button(showIssues ? t("Ayrıntıları gizle") : t("Sorunları ve sürümleri göster")) { withAnimation(.snappy) { showIssues.toggle() } }
                        .font(RealFont.inter(13, .medium)).foregroundStyle(.white)
                    if showIssues {
                        // Cards the account deleted while they changed here: one button for all of them.
                        let deletedCards = cloud.conflicts.filter { $0.isCard && $0.remote == nil }
                        if deletedCards.count > 1 {
                            VStack(alignment: .leading, spacing: 6) {
                                Text(t("Hesapta silinmiş {0} kart", deletedCards.count)).font(RealFont.inter(13, .medium)).foregroundStyle(.white)
                                Text(t("Bu kartlar bu iPhone'da duruyor ama hesabında silinmiş görünüyor. Geri yüklersen her biri hesaba yeni bir kart olarak gönderilir; bu iPhone'da hiçbir şey kaybolmaz."))
                                    .font(RealFont.inter(12)).foregroundStyle(Color(argb: 0xFF8A8A93)).fixedSize(horizontal: false, vertical: true)
                                HStack(spacing: 14) {
                                    if bulkConfirm {
                                        Button(t("Onayla: {0} kartı geri yükle", deletedCards.count)) {
                                            bulkConfirm = false
                                            let ids = deletedCards.map(\.id)
                                            act { for id in ids { await cloud.resolve(id, .keepAsNewCard, store, life) } }
                                        }
                                        Button(t("Vazgeç")) { bulkConfirm = false }
                                    } else {
                                        Button(t("Hepsini hesaba geri yükle")) { bulkConfirm = true }
                                    }
                                }
                                .font(RealFont.inter(13, .medium)).foregroundStyle(.white).disabled(syncing)
                            }
                            .padding(10).frame(maxWidth: .infinity, alignment: .leading)
                            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.white.opacity(0.05)))
                        }
                        ForEach(Array((deletedCards + cloud.conflicts.filter { !($0.isCard && $0.remote == nil) }).prefix(issueLimit))) { conflict in conflictRow(conflict) }
                        ForEach(cloud.issues.prefix(issueLimit)) { issue in issueRow(issue) }
                        HStack {
                            if max(cloud.issues.count, cloud.conflicts.count) > issueLimit { Button(t("Daha fazla göster")) { issueLimit += 10 } }
                            Spacer()
                            if !cloud.issues.isEmpty { Button(syncing ? t("Deneniyor…") : t("Hepsini tekrar dene")) { syncNow() }.disabled(syncing) }
                        }
                        .font(RealFont.inter(13, .medium)).foregroundStyle(.white)
                    }
                }
                Text(t("Bu cihazdaki dosyalar: {0}", localSize)).font(RealFont.inter(13)).foregroundStyle(Color(argb: 0xFFA4A4AD))
            }
            .padding(16)
            .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(.white.opacity(0.05)))
            CloudUsagePanel(data: cloudData)
            CloudDataPanel(data: cloudData)
            Button(action: onRestore) {
                Text(t("Kartları hesaptan yeniden yükle")).font(RealFont.inter(15)).foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 48).background(Capsule().fill(.white.opacity(0.08)))
            }
            .buttonStyle(.plain).disabled(cloud.paused)
            Button(action: onSignOut) {
                Text(t("Hesaptan çık")).font(RealFont.inter(15)).foregroundStyle(Color(argb: 0xFFFFB4AB))
                    .frame(maxWidth: .infinity, minHeight: 48).background(Capsule().fill(.white.opacity(0.05)))
            }
            .buttonStyle(.plain)
            Button { confirmDelete = true } label: {
                Text(deleting ?? t("Hesabı sil")).font(RealFont.inter(14)).foregroundStyle(Color(argb: 0xFFFF8A80))
                    .frame(maxWidth: .infinity, minHeight: 40)
            }
            .buttonStyle(.plain).disabled(deleting != nil)
            if let deleteError { Text(deleteError).font(RealFont.inter(13)).foregroundStyle(Color(argb: 0xFFFFB4AB)) }
        }
        .padding(22)
        }
        .scrollBounceBehavior(.basedOnSize)
        .presentationDetents([.height(600), .large])
        .task { await measureLocal() }
        .confirmationDialog(t("Hesabın ve buluttaki tüm verilerin kalıcı olarak silinsin mi?"), isPresented: $confirmDelete, titleVisibility: .visible) {
            Button(t("Hesabı kalıcı olarak sil"), role: .destructive) { deleteAccount() }
            Button(t("Vazgeç"), role: .cancel) {}
        } message: {
            Text(t("Buluttaki kartların, dosyaların, paylaşım linklerin ve sahibi olduğun panolar silinir. Bu iPhone'daki kartlar kalır. Geri alınamaz."))
        }
        .alert(t("Şifreni yaz"), isPresented: $askDeletePassword) {
            SecureField(t("Şifre"), text: $deletePassword)
            Button(t("Sil"), role: .destructive) { deleteAccount(password: deletePassword) }
            Button(t("Vazgeç"), role: .cancel) { deletePassword = "" }
        } message: { Text(t("Hesabı silmek için e-posta hesabının şifresiyle doğrula.")) }
        .presentationBackground(Color(argb: 0xFF111113))
    }
}

import SwiftUI
import Contacts
import ContactsUI
import MessageUI

/// CardShareClient.kt: a read-only web link of a card (24 h), sending it to someone in Kişilerim or by e-mail, taking a
/// shared card into this account, and receiving cards others sent. The server snapshots this account's cloud copy of
/// the card, so the card is synced first.
@MainActor
enum CardShareClient {
    struct Options {
        var attachments = true, location = false, voice = false, journal = false
        /// Only when a subset of the card's blocks was picked.
        var selectedIds: [String]? = nil

        /// Everything the card has goes along (CardShareDialog's options from its content).
        static func of(_ card: ReminderItem) -> Options {
            Options(attachments: card.attachments.contains { $0.type != .textSnippet } || !(card.cardStack?.cards.isEmpty ?? true),
                    location: card.location != nil,
                    voice: !card.voiceRecordings.isEmpty,
                    journal: card.journal != nil || card.mood != nil)
        }
    }
    struct Link: Identifiable { let id: String; let url: URL }
    /// One of this account's open share links (Paylaşım ayarları).
    struct OpenLink: Identifiable { let id: String; let title: String; let calendar: Bool }

    struct Failure: LocalizedError { let errorDescription: String? }

    private static func message(_ error: Error, path: String) -> Failure {
        guard let f = error as? RealBackend.Failure else { return Failure(errorDescription: RealBackend.message(for: error)) }
        switch (f.status, f.code ?? "") {
        case (423, _): return Failure(errorDescription: t("Bulut verileri silindi veya siliniyor; bu hesabın paylaşımı kapalı."))
        case (401, _): return Failure(errorDescription: t("Kartı paylaşmak için yeniden giriş yap."))
        case (404, _) where path.hasSuffix("/shares") || path.hasSuffix("/inbox") || path.hasSuffix("/profile"):
            return Failure(errorDescription: t("Paylaşım şu an kullanılamıyor. Lütfen daha sonra tekrar dene."))
        case (404, _): return Failure(errorDescription: t("Bu paylaşılan kart artık mevcut değil."))
        case (_, "SYNC_CARD_FIRST"): return Failure(errorDescription: t("Bu kartın eşitlemesi henüz bitmedi. Lütfen tekrar dene."))
        case (_, let c) where c.contains("STORAGE_LIMIT"): return Failure(errorDescription: t("Bu kartı kopyalamak için bulut depolama alanı yetersiz."))
        case (429, _): return Failure(errorDescription: t("Günlük paylaşım sınırına ulaşıldı. Lütfen yarın tekrar dene."))
        case (503, _), (_, "SHARING_NOT_ENABLED"): return Failure(errorDescription: t("Paylaşım şu an kullanılamıyor. Lütfen daha sonra tekrar dene."))
        default: return Failure(errorDescription: t("Paylaşım tamamlanamadı. Lütfen tekrar dene."))
        }
    }

    private static func post(_ path: String, _ body: [String: Any]) async throws -> [String: Any] {
        guard RealAuth.shared.account != nil else { throw Failure(errorDescription: t("Kartı paylaşmak için REAL hesabınla giriş yap.")) }
        do { return try await RealBackend.post(path, body, timeout: 60) } catch { throw message(error, path: path) }
    }

    static func isShareId(_ s: String) -> Bool { s.range(of: "^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$", options: .regularExpression) != nil }

    /// [requestId] stays the same for one sheet, so a retry after a dropped answer gets the same share back.
    static func create(_ card: ReminderItem, options: Options, store: ReminderStore, life: LifeStore,
                       requestId: String = UUID().uuidString.lowercased()) async throws -> Link {
        await RealCloudSync.shared.runFully(store, life)
        var opts: [String: Any] = ["includeAttachments": options.attachments, "includeLocation": options.location,
                                   "includeVoice": options.voice, "includeJournal": options.journal]
        if let ids = options.selectedIds { opts["selectedIds"] = ids }
        let r = try await post("/api/share/v1/shares", ["id": requestId, "cardKey": String(card.id), "options": opts])
        guard r["id"] as? String == requestId, let s = r["url"] as? String, let url = URL(string: s),
              url.scheme == "https", url.host == RealDeepLinks.shareHost, url.path == "/s/\(requestId)"
        else { throw Failure(errorDescription: t("Paylaşım linki doğrulanamadı. Lütfen tekrar dene.")) }
        return Link(id: requestId, url: url)
    }

    /// This account's open links (GET shares).
    static func openLinks() async throws -> [OpenLink] {
        guard RealAuth.shared.account != nil else { return [] }
        let path = "/api/share/v1/shares"
        do {
            let data = try await RealBackend.request(path, timeout: 30)
            let json = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
            return (json["shares"] as? [[String: Any]] ?? []).compactMap { o in
                guard let id = o["id"] as? String else { return nil }
                return OpenLink(id: id, title: o["title"] as? String ?? "", calendar: o["calendar"] as? Bool ?? false)
            }
        } catch { throw message(error, path: path) }
    }

    /// "Gelen kartlara izin ver": read with nil, set with a value; returns what the server keeps.
    static func receiveEnabled(_ value: Bool? = nil) async throws -> Bool {
        var body: [String: Any] = [:]
        if let value { body["receiveEnabled"] = value }
        let r = try await post("/api/share/v1/profile", body)
        return r["receiveEnabled"] as? Bool ?? true
    }

    static func sendToConnection(_ shareId: String, uid: String) async throws {
        _ = try await post("/api/share/v1/shares/\(shareId)/send-connection", ["recipientUid": uid])
    }

    static func sendToEmail(_ shareId: String, email: String) async throws {
        _ = try await post("/api/share/v1/shares/\(shareId)/send", ["email": email.trimmingCharacters(in: .whitespaces)])
    }

    static func revoke(_ shareId: String) async throws {
        guard RealAuth.shared.account != nil else { return }
        do { _ = try await RealBackend.request("/api/share/v1/shares/\(shareId)", method: "DELETE", body: Data("{}".utf8)) }
        catch { throw message(error, path: "/api/share/v1/shares/\(shareId)") }
    }

    /// Takes a shared card into this account; it then arrives with the cloud sync.
    static func claim(_ shareId: String, store: ReminderStore, life: LifeStore) async throws {
        _ = try await post("/api/share/v1/shares/\(shareId)/claim", [:])
        await RealCloudSync.shared.runFully(store, life)
    }

    /// Cards others sent to this account (needs "Gelen kartlara izin ver"; on by default on the server).
    static func receive(store: ReminderStore, life: LifeStore) async {
        guard RealAuth.shared.account != nil else { return }
        _ = try? await RealBackend.post("/api/share/v1/profile", [:], timeout: 20)
        guard let r = try? await RealBackend.post("/api/share/v1/inbox", [:], timeout: 30),
              let delivered = (r["delivered"] as? NSNumber)?.intValue, delivered > 0 else { return }
        let before = Set(store.reminders.map(\.id))
        await RealCloudSync.shared.runFully(store, life)
        // The cards that just came in breathe red until opened ("yeni", like a shared category's new card).
        for r in store.reminders.filter({ !before.contains($0.id) }).sorted(by: { $0.createdAt > $1.createdAt }).prefix(delivered) {
            CardNews.shared.add(r.id, category: r.customCategoryId)
        }
        RealToast.shared.show(delivered == 1 ? t("Sana bir kart gönderildi") : t("Sana {0} kart gönderildi", delivered))
    }
}

/// "Kartı paylaş" (CardShareDialog.kt) on REAL's sheet surface: what is shared under the title, then REAL kullanıcısına
/// gönder and Bağlantı paylaş (each opens in place, one at a time), Metin olarak paylaş, and Paylaşım ayarları (open
/// links, incoming cards) as a second page. Without a display name the sender form comes first.
/// Presented with realOverlay (the surface draws its own scrim, handle and entrance).
struct CardShareSheet: View {
    let card: ReminderItem
    @Environment(\.dismiss) private var dismiss
    @Environment(ReminderStore.self) private var store
    @Environment(LifeStore.self) private var life
    @State private var auth = RealAuth.shared
    @State private var people = RealConnections.shared
    /// One share per sheet: the same id is sent on every try.
    @State private var requestId = UUID().uuidString.lowercased()
    @State private var link: CardShareClient.Link?
    @State private var busy = false
    @State private var message: String?
    @State private var isError = false
    @State private var sent: Set<String> = []
    /// The person being sent to right now: the paper plane flies while it goes, the check lands once it is through.
    @State private var sending: String?
    @State private var glow: Double = 0
    private enum Section { case person, link }
    @State private var open: Section?
    @State private var settings = false
    @State private var openLinks: [CardShareClient.OpenLink] = []
    @State private var loadingLinks = false
    @State private var receive: Bool?
    @State private var name = ""
    @FocusState private var nameFocused: Bool

    private let ink = Color(argb: 0xFFF3F1F4)
    private let muted = Color(argb: 0xFF9B9BA4)
    private let red = Color(argb: 0xFFFF8A80)
    private let group = RoundedRectangle(cornerRadius: 22, style: .continuous)
    private let groupFill = Color.white.opacity(0.06)
    /// Emphasized easing (the sheet's own curve).
    private static let emphasized = Animation.timingCurve(0.16, 1, 0.3, 1, duration: 0.22)

    /// The card's first non-empty line, at most 140 characters.
    private var subject: String {
        let line = card.shareText.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.first { !$0.isEmpty } ?? ""
        return line.count > 140 ? String(line.prefix(140)) + "…" : line
    }

    private var needsName: Bool {
        guard let a = auth.account else { return false }
        return (a.displayName ?? "").trimmingCharacters(in: .whitespaces).isEmpty
    }

    private var title: String {
        needsName ? t("Gönderen bilgisi") : settings ? t("Paylaşım ayarları") : t("Kartı paylaş")
    }

    private var subtitle: String {
        needsName ? t("Paylaştığın kartlarda bu ad görünür.")
            : settings ? t("Açık paylaşım linklerini yönet ve gelen kartları kontrol et.") : subject
    }

    var body: some View {
        RealSheetSurface(onDismiss: { dismiss() }, title: title, description: subtitle, locked: busy, glow: glow) { entered, close in
            ZStack(alignment: .top) {
                if auth.account == nil {
                    signedOut(entered).transition(.sheetPage)
                } else if needsName {
                    nameForm(entered).transition(.sheetPage)
                } else if settings {
                    settingsPage(entered).transition(.sheetPage)
                } else {
                    mainPage(entered).transition(.sheetPage)
                }
            }
            footer(entered, close)
        }
        .task { await people.refresh() }
    }

    // MARK: Pages

    private func mainPage(_ entered: Bool) -> some View {
        VStack(spacing: 0) {
            VStack(spacing: 0) {
                row(icon: "person", title: t("REAL kullanıcısına gönder"), subtitle: t("Kartın bağımsız bir kopyası iletilir"),
                    expanded: open == .person) { toggle(.person) }
                if open == .person { personPicker.transition(.expandBody) }
                divider
                row(icon: "square.and.arrow.up", title: t("Bağlantı paylaş"), subtitle: t("WhatsApp, e-posta ve daha fazlası"),
                    expanded: open == .link) { toggle(.link) }
                if open == .link { linkPanel.transition(.expandBody) }
                divider
                textRow
            }
            .background(group.fill(groupFill))
            .clipShape(group)
            .padding(.top, 22)
            .sheetStagger(entered, 0.15)
            VStack(spacing: 0) {
                row(icon: "gearshape", title: t("Paylaşım ayarları"), subtitle: t("Açık linkler ve gelen kartlar"), expanded: nil) {
                    showSettings(true)
                }
            }
            .background(group.fill(groupFill))
            .padding(.top, 10)
            .sheetStagger(entered, 0.22)
        }
    }

    private func settingsPage(_ entered: Bool) -> some View {
        let active = openLinks.filter { !$0.calendar && $0.id != link?.id }
        let calendar = openLinks.filter(\.calendar)
        return VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(t("Aktif paylaşım linkleri")).font(RealFont.inter(16, .semibold)).foregroundStyle(ink)
                Spacer()
                if loadingLinks { ProgressView().tint(.white).controlSize(.small) }
            }
            .padding(.top, 22)
            VStack(spacing: 8) {
                if active.isEmpty && !loadingLinks {
                    Text(t("Şu an aktif paylaşım linkin yok.")).font(RealFont.inter(14)).foregroundStyle(muted)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                ForEach(active) { l in
                    linkCard(l.title) {
                        Button { close(l.id) } label: {
                            Text(t("Paylaşımı durdur")).font(RealFont.inter(12.5, .semibold)).foregroundStyle(red)
                                .padding(.horizontal, 12).frame(height: 30)
                                .background(Capsule().fill(red.opacity(0.14)))
                        }
                        .buttonStyle(PressScaleStyle(scale: 0.96)).disabled(busy)
                    }
                    .transition(.opacity)
                }
            }
            .padding(.top, 12)
            if !calendar.isEmpty {
                Text(t("Takvime bağlı")).font(RealFont.inter(16, .semibold)).foregroundStyle(ink).padding(.top, 20)
                Text(t("Bu kartlar telefon takviminden açılabilsin diye paylaşılıyor. Kapatmak için: Ayarlar › Takvim bağlantısı › REAL planlarını takvime gönder."))
                    .font(RealFont.inter(12.5)).foregroundStyle(muted).lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true).padding(.top, 6)
                VStack(spacing: 8) {
                    ForEach(calendar) { l in linkCard(l.title) { EmptyView() } }
                }
                .padding(.top, 12)
            }
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(t("Gelen kartlara izin ver")).font(RealFont.inter(16)).foregroundStyle(ink)
                    Text(t("Kapalıyken kimse sana doğrudan kart gönderemez.")).font(RealFont.inter(12.5)).foregroundStyle(muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Toggle("", isOn: Binding(get: { receive ?? true }, set: { setReceive($0) }))
                    .labelsHidden().tint(Color(argb: 0xFF3B82F6)).disabled(receive == nil || busy)
            }
            .padding(.horizontal, 18).padding(.vertical, 12)
            .background(group.fill(groupFill))
            .padding(.top, 12)
        }
        .animation(Self.emphasized, value: openLinks.map(\.id))
        // The back gesture: a swipe from the left edge returns to the main page.
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 20).onEnded { v in
            if v.startLocation.x < 44 && v.translation.width > 70 && abs(v.translation.height) < 60 { showSettings(false) }
        })
    }

    private func nameForm(_ entered: Bool) -> some View {
        VStack(spacing: 0) {
            TextField(t("Adın"), text: $name)
                .font(RealFont.inter(16)).foregroundStyle(.white).tint(.white)
                .textContentType(.name).submitLabel(.done).focused($nameFocused)
                .onSubmit { saveName() }
                .padding(.horizontal, 18).frame(height: 52)
                .background(group.fill(groupFill))
                .padding(.top, 22)
                .sheetStagger(entered, 0.15)
            pill(t("Kaydet")) { saveName() }
                .disabled(busy || name.trimmingCharacters(in: .whitespaces).isEmpty)
                .padding(.top, 12)
                .sheetStagger(entered, 0.22)
        }
        .onAppear { nameFocused = true }
    }

    private func signedOut(_ entered: Bool) -> some View {
        VStack(spacing: 0) {
            SignInRequiredPrompt(reason: .share).padding(.top, 22).sheetStagger(entered, 0.15)
            VStack(spacing: 0) { textRow }.background(group.fill(groupFill)).padding(.top, 10).sheetStagger(entered, 0.22)
        }
    }

    // MARK: Pieces

    private var divider: some View { Rectangle().fill(.white.opacity(0.09)).frame(height: 0.5).padding(.leading, 64) }

    /// Round grey icon, title and grey subtitle, ">" on the right; an expandable row turns its ">" to 90° when open.
    private func row(icon: String, title: String, subtitle: String, expanded: Bool?, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: icon).font(.system(size: 15, weight: .medium)).foregroundStyle(Color(argb: 0xFFD2D2DA))
                    .frame(width: 36, height: 36).background(Circle().fill(.white.opacity(0.08)))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(RealFont.inter(16)).foregroundStyle(ink)
                    Text(subtitle).font(RealFont.inter(12.5)).foregroundStyle(muted)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Color(argb: 0xFF75757F))
                    .rotationEffect(.degrees(expanded == true ? 90 : 0))
                    .animation(.easeInOut(duration: 0.2), value: expanded)
            }
            .padding(.horizontal, 14).padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(busy)
    }

    private var textRow: some View {
        row(icon: "doc.text", title: t("Metin olarak paylaş"), subtitle: t("İnternetsiz de çalışır"), expanded: nil) {
            SystemShare.present([card.shareText])
        }
    }

    private func linkCard<Trailing: View>(_ title: String, @ViewBuilder trailing: () -> Trailing) -> some View {
        HStack(spacing: 12) {
            Text(title.isEmpty ? t("Adsız kart") : title).font(RealFont.inter(15)).foregroundStyle(ink).lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            trailing()
        }
        .padding(.leading, 16).padding(.trailing, 10).frame(minHeight: 50)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(groupFill))
    }

    private func pill(_ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label).font(RealFont.inter(15, .semibold)).foregroundStyle(.black)
                .frame(maxWidth: .infinity).frame(height: 54).background(Capsule().fill(.white))
        }
        .buttonStyle(PressScaleStyle(scale: 0.97))
    }

    private var personPicker: some View {
        ScrollView {
            VStack(spacing: 0) {
                if people.people.isEmpty {
                    Text(people.loading ? t("Yükleniyor…") : t("Kişilerim boş.")).font(RealFont.inter(14)).foregroundStyle(muted)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 8)
                }
                ForEach(people.people) { p in
                    HStack(spacing: 12) {
                        ConnectionAvatar(name: p.name, key: p.uid, size: 32, pictureVersion: p.pictureVersion)
                        Text(p.name).font(RealFont.inter(15)).foregroundStyle(ink).lineLimit(1)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        if sent.contains(p.uid) || sending == p.uid {
                            // SendCheckMark as on Android's people picker.
                            SendCheckMark(done: sent.contains(p.uid))
                                .frame(width: 36, height: 36)
                                .transition(.scale.combined(with: .opacity))
                                .accessibilityLabel(sent.contains(p.uid) ? t("Gönderildi") : t("Gönder"))
                        } else {
                            Button(t("Gönder")) { send(to: p.uid) }
                                .font(RealFont.inter(13, .semibold)).foregroundStyle(.black)
                                .padding(.horizontal, 14).frame(height: 30).background(Capsule().fill(.white))
                                .buttonStyle(.plain).disabled(busy)
                        }
                    }
                    .padding(.vertical, 6)
                }
            }
            .padding(.leading, 64).padding(.trailing, 14).padding(.bottom, 10)
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(maxHeight: 250)
        .fixedSize(horizontal: false, vertical: people.people.count < 5)
    }

    private var linkPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(t("Bağlantıya sahip olan herkes seçilen içeriği görüntüleyebilir. Yeni bağlantılar 24 saat geçerlidir."))
                .font(RealFont.inter(12.5)).foregroundStyle(muted).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
            if let link {
                HStack(spacing: 8) {
                    Text(link.url.absoluteString.replacingOccurrences(of: "https://", with: ""))
                        .font(RealFont.inter(13)).foregroundStyle(ink).lineLimit(1).truncationMode(.middle)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Button(t("Kopyala")) {
                        UIPasteboard.general.url = link.url
                        note(t("Link kopyalandı."))
                    }
                    .font(RealFont.inter(13, .semibold)).foregroundStyle(Color(argb: 0xFF91B9FF)).buttonStyle(.plain)
                }
                .padding(.horizontal, 14).frame(height: 40)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.white.opacity(0.06)))
            }
            pill(link == nil ? t("Bağlantı oluştur ve paylaş") : t("Bağlantıyı tekrar paylaş")) { shareLink() }
                .disabled(busy)
            HStack {
                Button(t("SMS ile gönder")) { sms() }
                    .font(RealFont.inter(13, .medium)).foregroundStyle(muted).buttonStyle(.plain).disabled(busy)
                Spacer()
                if let link {
                    Button(t("Bu linki kapat")) { close(link.id) }
                        .font(RealFont.inter(13, .medium)).foregroundStyle(red).buttonStyle(.plain).disabled(busy)
                }
            }
            .padding(.horizontal, 4)
        }
        .padding(.leading, 64).padding(.trailing, 14).padding(.bottom, 14)
    }

    private func footer(_ entered: Bool, _ close: @escaping (@escaping () -> Void) -> Void) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                if busy { ProgressView().tint(.white).controlSize(.small) }
                if let message {
                    Text(message).font(RealFont.inter(13))
                        .foregroundStyle(isError ? Color(argb: 0xFFFFB4AB) : muted)
                        .lineLimit(1).minimumScaleFactor(0.8)
                }
            }
            .frame(height: busy || message != nil ? 22 : 0)
            .padding(.top, busy || message != nil ? 12 : 0)
            Button {
                if settings { showSettings(false) } else { close {} }
            } label: {
                ZStack {
                    Text(settings ? t("Geri") : t("Kapat")).id(settings).transition(.sheetPage)
                }
                .font(RealFont.inter(14, .semibold)).foregroundStyle(muted)
                .frame(maxWidth: .infinity).frame(height: 46).contentShape(Rectangle())
            }
            .buttonStyle(PressScaleStyle(scale: 0.97))
            .disabled(busy)
            .padding(.top, 6)
        }
        .sheetStagger(entered, 0.28)
    }

    // MARK: Actions

    private func toggle(_ section: Section) {
        message = nil
        let closing = open == section
        // Opening: height 220 ms; closing: shrink 180 ms (the body's own fade is in .expandBody).
        withAnimation(.timingCurve(0.16, 1, 0.3, 1, duration: closing ? 0.18 : 0.22)) { open = closing ? nil : section }
    }

    private func showSettings(_ on: Bool) {
        guard settings != on, !busy else { return }
        message = nil
        withAnimation(.easeInOut(duration: 0.18)) { settings = on }
        if on { Task { await loadSettings() } }
    }

    private func note(_ text: String) { message = text; isError = false }

    private func fail(_ error: Error) {
        message = (error as? LocalizedError)?.errorDescription ?? t("Paylaşım tamamlanamadı. Lütfen tekrar dene.")
        isError = true
    }

    /// The share for this sheet, made once (the card is synced first).
    private func ensureLink() async throws -> CardShareClient.Link {
        if let link { return link }
        let made = try await CardShareClient.create(card, options: .of(card), store: store, life: life, requestId: requestId)
        withAnimation(Self.emphasized) { link = made }
        return made
    }

    private func run(_ work: @escaping () async throws -> Void) {
        guard !busy else { return }
        busy = true; message = nil
        Task { @MainActor in
            do { try await work() } catch { fail(error) }
            busy = false
        }
    }

    private func send(to uid: String) {
        withAnimation(.spring(duration: 0.3)) { sending = uid }
        run {
            defer { if sending == uid { withAnimation(.spring(duration: 0.3)) { sending = nil } } }
            let l = try await ensureLink()
            try await CardShareClient.sendToConnection(l.id, uid: uid)
            _ = sent.insert(uid)
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            withAnimation(.easeOut(duration: 0.32)) { glow = 1 }
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(320))
                withAnimation(.easeOut(duration: 1.0)) { glow = 0 }
            }
        }
    }

    private func shareLink() {
        run {
            let l = try await ensureLink()
            SystemShare.present([l.url])
        }
    }

    private func sms() {
        run {
            let l = try await ensureLink()
            SMSShare.start(body: l.url.absoluteString)
        }
    }

    /// Closes a link: this sheet's own (a new one is made next time) or one from Paylaşım ayarları.
    private func close(_ id: String) {
        run {
            try await CardShareClient.revoke(id)
            if link?.id == id {
                withAnimation(Self.emphasized) { link = nil }
                sent = []
                requestId = UUID().uuidString.lowercased()
            }
            openLinks.removeAll { $0.id == id }
            note(t("Link kapatıldı."))
        }
    }

    private func loadSettings() async {
        loadingLinks = true
        do { openLinks = try await CardShareClient.openLinks() } catch { fail(error) }
        loadingLinks = false
        do { receive = try await CardShareClient.receiveEnabled() } catch { fail(error) }
    }

    private func setReceive(_ on: Bool) {
        let before = receive
        receive = on
        run {
            do { receive = try await CardShareClient.receiveEnabled(on) } catch { receive = before; throw error }
        }
    }

    private func saveName() {
        run { try await RealAuth.shared.updateDisplayName(name) }
    }
}

private extension AnyTransition {
    /// A row's body: in with fade 180 ms (the height grows with the group, 220 ms), out with fade 120 ms (shrink 180 ms).
    static var expandBody: AnyTransition {
        .asymmetric(insertion: .opacity.animation(.easeOut(duration: 0.18)), removal: .opacity.animation(.easeIn(duration: 0.12)))
    }
}

/// The system share sheet, from the top-most screen (it can be opened after an async step, unlike ShareLink).
@MainActor
enum SystemShare {
    static func present(_ items: [Any]) {
        guard let top = UIApplication.topViewController else { return }
        let vc = UIActivityViewController(activityItems: items, applicationActivities: nil)
        vc.popoverPresentationController?.sourceView = top.view
        top.present(vc, animated: true)
    }
}

/// "SMS ile gönder": pick a contact's phone number, then Messages with [body] (sms: when this device can't text).
@MainActor
enum SMSShare {
    private static var delegate: Delegate?

    static func start(body: String) {
        guard let top = UIApplication.topViewController else { return }
        let d = Delegate(body: body)
        delegate = d
        let picker = CNContactPickerViewController()
        picker.delegate = d
        picker.displayedPropertyKeys = [CNContactPhoneNumbersKey]
        picker.predicateForEnablingContact = NSPredicate(format: "phoneNumbers.@count > 0")
        picker.predicateForSelectionOfProperty = NSPredicate(format: "key == 'phoneNumbers'")
        top.present(picker, animated: true)
    }

    /// Only touched on the main thread (UIKit calls its delegates there).
    final class Delegate: NSObject, CNContactPickerDelegate, MFMessageComposeViewControllerDelegate, @unchecked Sendable {
        let body: String
        init(body: String) { self.body = body }

        func contactPicker(_ picker: CNContactPickerViewController, didSelect contactProperty: CNContactProperty) {
            guard let phone = (contactProperty.value as? CNPhoneNumber)?.stringValue else { return }
            // The picker closes itself; Messages opens once it is gone.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { self.compose(to: phone) }
        }

        func contactPickerDidCancel(_ picker: CNContactPickerViewController) { MainActor.assumeIsolated { SMSShare.delegate = nil } }

        private func compose(to phone: String) {
            MainActor.assumeIsolated {
                guard let top = UIApplication.topViewController else { return }
                if MFMessageComposeViewController.canSendText() {
                    let vc = MFMessageComposeViewController()
                    vc.recipients = [phone]
                    vc.body = body
                    vc.messageComposeDelegate = self
                    top.present(vc, animated: true)
                } else {
                    let digits = phone.filter { "+0123456789".contains($0) }
                    var c = URLComponents(); c.scheme = "sms"; c.path = digits
                    c.queryItems = [URLQueryItem(name: "body", value: body)]
                    if let url = c.url { UIApplication.shared.open(url) }
                    SMSShare.delegate = nil
                }
            }
        }

        func messageComposeViewController(_ controller: MFMessageComposeViewController, didFinishWith result: MessageComposeResult) {
            MainActor.assumeIsolated {
                controller.dismiss(animated: true)
                SMSShare.delegate = nil
            }
        }
    }
}

extension UIApplication {
    /// The screen on top, to present UIKit sheets over SwiftUI ones.
    @MainActor static var topViewController: UIViewController? {
        let scene = shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first { $0.activationState == .foregroundActive }
            ?? shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        var top = scene?.windows.first { $0.isKeyWindow }?.rootViewController ?? scene?.windows.first?.rootViewController
        while let next = top?.presentedViewController { top = next }
        return top
    }
}

/// AnnouncementCardClient.kt: REAL announcements arrive as cards through the account's sync feed; this asks the
/// server to deliver new ones (and retire expired ones), then pulls them.
@MainActor
enum AnnouncementClient {
    static func receive(store: ReminderStore, life: LifeStore) async {
        guard RealAuth.shared.account != nil,
              let r = try? await RealBackend.post("/api/announcements/v1/deliver", [:], timeout: 10) else { return }
        let changed = ((r["delivered"] as? NSNumber)?.intValue ?? 0) + ((r["retired"] as? NSNumber)?.intValue ?? 0)
        if changed > 0 { await RealCloudSync.shared.runFully(store, life) }
    }
}

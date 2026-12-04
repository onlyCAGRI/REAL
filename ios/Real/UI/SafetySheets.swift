import SwiftUI
import UserNotifications

/// REAL's danger red (ConfirmSheet's action, board "Çıkar").
private let safetyRed = Color(argb: 0xFFD93025)
private let safetyMuted = Color(argb: 0xFF9B9BA4)
private let safetyInk = Color(argb: 0xFFF3F1F4)

/// "Şikayet et" for every kind of target (MAC-HAZIRLIK 8c-1): one reason, an optional note, "Bu kişiyi de engelle"
/// (on by default) and Gönder. [onDone] runs once the report is in, with whether the person was blocked too.
struct ReportSheet: View {
    let request: ReportRequest
    var onDone: (_ blocked: Bool) -> Void = { _ in }
    @Environment(\.dismiss) private var dismiss
    @State private var id = UUID().uuidString.lowercased()
    @State private var reason: String?
    @State private var note = ""
    @State private var block = true
    @State private var busy = false
    @State private var error: String?
    @FocusState private var noteFocused: Bool

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text(t("Şikayet et")).font(RealFont.inter(28, .medium)).kerning(-0.9).foregroundStyle(safetyInk)
                Text(request.name.isEmpty ? request.target.subject : "\(request.target.subject) · \(request.name)")
                    .font(RealFont.inter(15)).foregroundStyle(safetyMuted).lineLimit(2).padding(.top, 6)

                SettingsSectionHeader(title: t("Ne oldu?").uppercased(with: I18n.locale)).padding(.leading, -4)
                VStack(spacing: 0) {
                    ForEach(Array(RealSafety.reasons.enumerated()), id: \.element.code) { index, r in
                        if index > 0 { Rectangle().fill(.white.opacity(0.09)).frame(height: 0.5).padding(.leading, 18) }
                        Button { reason = r.code; noteFocused = false } label: {
                            HStack(spacing: 12) {
                                Text(t(r.label)).font(RealFont.inter(16)).foregroundStyle(safetyInk)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                if reason == r.code { ActionIcon(.check, color: Color(argb: 0xFF3B82F6), size: 18) }
                                else { Color.clear.frame(width: 18, height: 18) }
                            }
                            .padding(.horizontal, 18).padding(.vertical, 14)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(reason == r.code ? .isSelected : [])
                    }
                }
                .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(.white.opacity(0.06)))
                .disabled(busy)

                TextField(t("İstersen kısaca anlat"), text: $note, axis: .vertical)
                    .lineLimit(2...5)
                    .font(RealFont.inter(16)).foregroundStyle(.white).tint(.white)
                    .focused($noteFocused)
                    .onChange(of: note) { _, v in if v.count > 300 { note = String(v.prefix(300)) } }
                    .padding(.horizontal, 18).padding(.vertical, 15)
                    .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(.white.opacity(0.06)))
                    .padding(.top, 12)
                    .disabled(busy)

                HStack(spacing: 12) {
                    Text(t("Bu kişiyi de engelle")).font(RealFont.inter(16)).foregroundStyle(safetyInk)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Toggle("", isOn: $block).labelsHidden().tint(Color(argb: 0xFF3B82F6))
                }
                .padding(.horizontal, 18).padding(.vertical, 12)
                .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(.white.opacity(0.06)))
                .padding(.top, 12)
                .disabled(busy)

                Text(t("REAL 24 saat içinde inceler. Kimin şikayet ettiği gösterilmez."))
                    .font(RealFont.inter(12.5)).foregroundStyle(safetyMuted).lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 6).padding(.top, 12)
                if let error {
                    Text(error).font(RealFont.inter(13)).foregroundStyle(Color(argb: 0xFFFFB4AB)).padding(.horizontal, 6).padding(.top, 8)
                }

                Button { send() } label: {
                    Text(busy ? t("Gönderiliyor…") : t("Gönder")).font(RealFont.inter(15, .semibold)).foregroundStyle(.white)
                        .frame(maxWidth: .infinity).frame(height: 54)
                        .background(Capsule().fill(safetyRed))
                }
                .buttonStyle(PressScaleStyle(scale: 0.97))
                .disabled(reason == nil || busy)
                .opacity(reason == nil ? 0.4 : 1)
                .padding(.top, 20)
                Button { dismiss() } label: {
                    Text(t("Vazgeç")).font(RealFont.inter(14, .semibold)).foregroundStyle(safetyMuted)
                        .frame(maxWidth: .infinity).frame(height: 46).contentShape(Capsule())
                }
                .buttonStyle(PressScaleStyle(scale: 0.97))
                .disabled(busy)
                .padding(.top, 4)
            }
            .padding(.horizontal, 22).padding(.top, 28).padding(.bottom, 16)
        }
        .scrollDismissesKeyboard(.interactively)
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationBackground(LiquidGlassTokens.contentColor)
        .interactiveDismissDisabled(busy)
    }

    private func send() {
        guard let reason, !busy else { return }
        busy = true; error = nil
        Task { @MainActor in
            do {
                let blocked = try await RealSafety.shared.report(request.target, reason: reason, note: note, block: block, id: id)
                RealToast.shared.show(blocked != nil ? t("Şikayetin alındı, kişi engellendi") : t("Şikayetin alındı"))
                dismiss()
                onDone(blocked != nil)
            } catch {
                self.error = (error as? LocalizedError)?.errorDescription ?? t("Gönderilemedi. İnternet bağlantını kontrol et.")
            }
            busy = false
        }
    }
}

extension View {
    /// Presents [request]'s report sheet; [onDone] runs after the report went in.
    func reportSheet(_ request: Binding<ReportRequest?>, onDone: @escaping (ReportRequest, _ blocked: Bool) -> Void = { _, _ in }) -> some View {
        sheet(item: request) { r in ReportSheet(request: r) { blocked in onDone(r, blocked) } }
    }

    /// "Engellensin mi?" (REAL's ConfirmSheet) for [request]; on Engelle the block is sent and [onBlocked] runs once
    /// the server agreed. A failure says so in a toast.
    func blockConfirm(_ request: Binding<BlockRequest?>, onBlocked: @escaping (BlockRequest) -> Void = { _ in }) -> some View {
        realOverlay(isPresented: Binding(get: { request.wrappedValue != nil }, set: { if !$0 { request.wrappedValue = nil } })) {
            if let r = request.wrappedValue {
                ConfirmSheet(title: t("Engellensin mi?"), message: r.message, confirmLabel: t("Engelle"),
                             onDismiss: { request.wrappedValue = nil }) {
                    Task { @MainActor in
                        do {
                            try await RealSafety.shared.block(r.target)
                            RealToast.shared.show(t("Engellendi"))
                            onBlocked(r)
                        } catch {
                            RealToast.shared.show((error as? LocalizedError)?.errorDescription ?? t("Engellenemedi. İnternet bağlantını kontrol et."))
                        }
                    }
                }
            }
        }
    }
}

/// "⋯" next to someone else's thing: Şikayet et, and Engelle in red.
struct SafetyMoreMenu: View {
    var tint: Color = .white.opacity(0.7)
    var size: CGFloat = 36
    let onReport: () -> Void
    let onBlock: () -> Void

    var body: some View {
        Menu {
            Button(action: onReport) { Label(t("Şikayet et"), systemImage: "flag") }
            Button(role: .destructive, action: onBlock) { Label(t("Engelle"), systemImage: "hand.raised") }
        } label: {
            RealSymbol("ellipsis", size: 17).foregroundStyle(tint)
                .frame(width: size, height: size).contentShape(Circle())
        }
        .accessibilityLabel(t("Daha fazla"))
    }
}

/// Ayarlar → Gizlilik → Engellenenler: everyone this account blocked, connections or not, each with "Engeli kaldır".
struct BlockedPeopleSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var connections = RealConnections.shared
    @State private var busy: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(t("Engellenenler")).font(RealFont.inter(28, .medium)).kerning(-0.9).foregroundStyle(safetyInk)
            Text(t("Engellediğin kişiler. Buradan engeli kaldırabilirsin.")).font(RealFont.inter(15)).foregroundStyle(safetyMuted)
                .fixedSize(horizontal: false, vertical: true).padding(.top, 6)
            ScrollView {
                if connections.blocked.isEmpty {
                    Text(connections.loading ? t("Yükleniyor…") : t("Kimseyi engellemedin."))
                        .font(RealFont.inter(15)).foregroundStyle(safetyMuted)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 18).padding(.vertical, 16)
                        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(.white.opacity(0.06)))
                } else {
                    VStack(spacing: 0) {
                        ForEach(Array(connections.blocked.enumerated()), id: \.element.uid) { index, p in
                            if index > 0 { Rectangle().fill(.white.opacity(0.09)).frame(height: 0.5).padding(.leading, 66) }
                            HStack(spacing: 12) {
                                ConnectionAvatar(name: p.name, key: p.uid, size: 36)
                                Text(p.name).font(RealFont.inter(16)).foregroundStyle(safetyInk).lineLimit(1)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                Button {
                                    busy = p.uid
                                    Task { @MainActor in
                                        if !(await connections.unblock(p.uid)) {
                                            RealToast.shared.show(t("Engel kaldırılamadı. İnternet bağlantını kontrol et."))
                                        }
                                        busy = nil
                                    }
                                } label: {
                                    Text(t("Engeli kaldır")).font(RealFont.inter(13, .medium)).foregroundStyle(.black)
                                        .padding(.horizontal, 14).padding(.vertical, 8)
                                        .background(Capsule().fill(.white))
                                }
                                .buttonStyle(PressScaleStyle(scale: 0.96))
                                .disabled(busy != nil)
                                .opacity(busy == p.uid ? 0.5 : 1)
                            }
                            .padding(.horizontal, 14).padding(.vertical, 10)
                        }
                    }
                    .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(.white.opacity(0.06)))
                }
            }
            .padding(.top, 20)
            Button { dismiss() } label: {
                Text(t("Kapat")).font(RealFont.inter(14, .semibold)).foregroundStyle(safetyMuted)
                    .frame(maxWidth: .infinity).frame(height: 46).contentShape(Capsule())
            }
            .buttonStyle(PressScaleStyle(scale: 0.97))
        }
        .padding(.horizontal, 22).padding(.top, 28).padding(.bottom, 8)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(LiquidGlassTokens.contentColor)
        .task { await connections.refresh() }
    }
}

/// A board's people (taslak panel 5): the owner takes others off with "Çıkar" and invites people from Kişilerim;
/// everyone can report or block anyone else from "⋯", turn the board's push on or off once it is shared, and at the
/// bottom the owner deletes the board, a member leaves it.
struct PanoMembersSheet: View {
    let board: PanoBoard
    @Environment(PanoStore.self) private var pano
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var connections = RealConnections.shared
    @State private var reporting: ReportRequest?
    @State private var blocking: BlockRequest?
    @State private var removing: PanoMember?
    @State private var busy: String?
    @State private var picked: Set<String> = []
    @State private var inviting = false
    @State private var inviteError: String?
    @State private var notifyBusy = false
    /// nil until read; false shows "Bildirimler kapalı · izin ver".
    @State private var notificationsAllowed: Bool?
    private enum Ending { case delete, leave }
    @State private var ending: Ending?

    private var me: String? { RealAuth.shared.account?.uid }
    /// The live board (the one passed in may be from before a sync).
    private var current: PanoBoard { pano.boards.first { $0.id == board.id } ?? board }
    private var isOwner: Bool { current.role == "OWNER" }

    var body: some View {
        // Until the board list has been read with uids, the board shows at least this account.
        let people = pano.roster[board.id].flatMap { $0.isEmpty ? nil : $0 }
            ?? me.map { [PanoMember(uid: $0, name: RealAuth.shared.account?.displayName ?? "", role: board.role)] } ?? []
        let waiting = isOwner ? (pano.invited[board.id] ?? []).filter { w in !people.contains { $0.uid == w.uid } } : []
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text(t("Kişiler")).font(RealFont.inter(28, .medium)).kerning(-0.9).foregroundStyle(safetyInk)
                Text(people.count > 1 ? t("{0} kişi", people.count) : t("Sadece sen")).font(RealFont.inter(15)).foregroundStyle(safetyMuted).padding(.top, 6)
                VStack(spacing: 0) {
                    ForEach(Array(people.enumerated()), id: \.element.uid) { index, m in
                        if index > 0 { divider(leading: 66) }
                        row(m)
                    }
                    // Invited, not joined yet: the owner sees who the invite went to.
                    ForEach(waiting) { m in
                        divider(leading: 66)
                        invitedRow(m)
                    }
                }
                .background(group)
                .padding(.top, 20)

                if isOwner && me != nil { inviteSection(people) }
                if current.shared || people.count > 1 { notifySection }
                backgroundSection

                Button { ending = isOwner ? .delete : .leave } label: {
                    Text(isOwner ? t("Panoyu sil") : t("Panodan ayrıl")).font(RealFont.inter(15, .medium)).foregroundStyle(safetyRed)
                        .frame(maxWidth: .infinity).frame(height: 50)
                        .background(group)
                }
                .buttonStyle(PressScaleStyle(scale: 0.97))
                .padding(.top, 28)

                Button { dismiss() } label: {
                    Text(t("Kapat")).font(RealFont.inter(14, .semibold)).foregroundStyle(safetyMuted)
                        .frame(maxWidth: .infinity).frame(height: 46).contentShape(Capsule())
                }
                .buttonStyle(PressScaleStyle(scale: 0.97))
                .padding(.top, 6)
            }
            .padding(.horizontal, 22).padding(.top, 28).padding(.bottom, 8)
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(LiquidGlassTokens.contentColor)
        .task { await connections.refresh() }
        .task { await readNotificationPermission() }
        .onChange(of: scenePhase) { _, phase in if phase == .active { Task { await readNotificationPermission() } } }
        .reportSheet($reporting) { _, blocked in if blocked { pano.requestSync(delay: 0) } }
        .blockConfirm($blocking) { _ in pano.requestSync(delay: 0) }
        .realOverlay(isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } })) {
            if let m = removing {
                ConfirmSheet(title: t("{0} panodan çıkarılsın mı?", m.name),
                             message: t("Bu panoyu artık göremez. İstersen sonra yeniden davet edebilirsin."),
                             confirmLabel: t("Çıkar"), onDismiss: { removing = nil }) { remove(m) }
            }
        }
        .realOverlay(isPresented: Binding(get: { ending != nil }, set: { if !$0 { ending = nil } })) {
            if ending == .delete {
                ConfirmSheet(title: t("Bu pano silinsin mi?"),
                             message: t("Her üye bulut erişimini kaybeder. Asıl REAL kartları kalır."),
                             confirmLabel: t("Panoyu sil"), onDismiss: { ending = nil }) { endBoard() }
            } else if ending == .leave {
                ConfirmSheet(title: t("Bu panodan ayrılınsın mı?"),
                             message: t("Pano listenden kalkar. Sahibi seni yeniden davet edebilir."),
                             confirmLabel: t("Panodan ayrıl"), onDismiss: { ending = nil }) { endBoard() }
            }
        }
    }

    private var group: some View { RoundedRectangle(cornerRadius: 22, style: .continuous).fill(.white.opacity(0.06)) }

    private func divider(leading: CGFloat) -> some View {
        Rectangle().fill(.white.opacity(0.09)).frame(height: 0.5).padding(.leading, leading)
    }

    private func sectionTitle(_ text: String) -> some View {
        SettingsSectionHeader(title: text.uppercased(with: I18n.locale)).padding(.leading, -4)
    }

    // MARK: Davet et

    @ViewBuilder
    private func inviteSection(_ people: [PanoMember]) -> some View {
        let blocked = Set(connections.blocked.map(\.uid))
        let invitedUids = Set((pano.invited[board.id] ?? []).map(\.uid))
        let candidates = connections.people.filter { p in !blocked.contains(p.uid) && !people.contains { $0.uid == p.uid } && !invitedUids.contains(p.uid) }
        sectionTitle(t("Davet et"))
        VStack(spacing: 0) {
            if candidates.isEmpty {
                Text(connections.loading && connections.people.isEmpty ? t("Yükleniyor…")
                     : connections.people.isEmpty ? t("Kişilerim boş.") : t("Herkes bu panoda."))
                    .font(RealFont.inter(15)).foregroundStyle(safetyMuted)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 18).padding(.vertical, 16)
            }
            ForEach(Array(candidates.enumerated()), id: \.element.uid) { index, p in
                if index > 0 { divider(leading: 62) }
                Button {
                    if picked.contains(p.uid) { picked.remove(p.uid) } else { picked.insert(p.uid) }
                    inviteError = nil
                } label: {
                    HStack(spacing: 12) {
                        ConnectionAvatar(name: p.name, key: p.uid, size: 36, pictureVersion: p.pictureVersion)
                        Text(p.name).font(RealFont.inter(16)).foregroundStyle(safetyInk).lineLimit(1)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Image(systemName: picked.contains(p.uid) ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 21)).foregroundStyle(picked.contains(p.uid) ? Color(argb: 0xFF3B82F6) : .white.opacity(0.3))
                    }
                    .padding(.horizontal, 14).padding(.vertical, 9)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(inviting)
                .accessibilityAddTraits(picked.contains(p.uid) ? .isSelected : [])
            }
        }
        .background(group)
        if let inviteError {
            Text(inviteError).font(RealFont.inter(13)).foregroundStyle(Color(argb: 0xFFFFB4AB))
                .fixedSize(horizontal: false, vertical: true).padding(.horizontal, 6).padding(.top, 8)
        }
        if !candidates.isEmpty {
            Button { invite() } label: {
                Text(inviting ? t("Gönderiliyor…") : t("Panoya davet et")).font(RealFont.inter(15, .semibold)).foregroundStyle(.black)
                    .frame(maxWidth: .infinity).frame(height: 50)
                    .background(Capsule().fill(.white))
            }
            .buttonStyle(PressScaleStyle(scale: 0.97))
            .disabled(picked.isEmpty || inviting)
            .opacity(picked.isEmpty ? 0.4 : 1)
            .padding(.top, 12)
        }
    }

    private func invite() {
        let uids = Array(picked)
        guard !uids.isEmpty, !inviting else { return }
        inviting = true; inviteError = nil
        Task { @MainActor in
            switch await pano.invite(board.id, recipientUids: uids) {
            case .sent:
                picked = []
                RealToast.shared.show(t("Davet gönderildi"))
                // The invited people move to the list as "Davet edildi".
                pano.requestSync(delay: 0)
            case .unsent:
                inviteError = t("Kişileri davet etmeden önce bu panoyu eşitle.")
            case .failed:
                inviteError = t("Davet gönderilemedi. İnternet bağlantını kontrol et.")
            }
            inviting = false
        }
    }

    // MARK: Arka plan (Android BoardLookSelector, only dotted or plain black)

    @ViewBuilder
    private var backgroundSection: some View {
        sectionTitle(t("Arka plan"))
        HStack(spacing: 10) {
            lookTile(plain: false, label: t("Noktalı"))
            lookTile(plain: true, label: t("Sade"))
        }
        .padding(12)
        .background(group)
    }

    private func lookTile(plain: Bool, label: String) -> some View {
        let on = pano.plainBoards.contains(board.id) == plain
        return Button { pano.setPlain(board.id, plain) } label: {
            VStack(spacing: 6) {
                Canvas { ctx, size in
                    ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.black))
                    guard !plain else { return }
                    let step: CGFloat = 10
                    var x = step / 2
                    while x < size.width {
                        var y = step / 2
                        while y < size.height {
                            ctx.fill(Path(ellipseIn: CGRect(x: x - 1.2, y: y - 1.2, width: 2.4, height: 2.4)), with: .color(.white.opacity(0.22)))
                            y += step
                        }
                        x += step
                    }
                }
                .frame(height: 54)
                .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                Text(label).font(RealFont.inter(12, on ? .semibold : .regular)).foregroundStyle(on ? .white : Color(argb: 0xFF9A9AA2))
                    .padding(.bottom, 2)
            }
            .padding(6)
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(on ? Color.white.opacity(0.75) : Color.white.opacity(0.12), lineWidth: on ? 1.5 : 0.8))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    // MARK: Bildirimler

    @ViewBuilder
    private var notifySection: some View {
        sectionTitle(t("Bildirimler"))
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(t("Yeni içerik")).font(RealFont.inter(16)).foregroundStyle(safetyInk)
                    Text(t("Biri bu panoya bir şey eklediğinde bana haber ver")).font(RealFont.inter(12.5)).foregroundStyle(safetyMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Toggle("", isOn: Binding(get: { pano.notifyBoards.contains(board.id) }, set: { setNotify($0) }))
                    .labelsHidden().tint(Color(argb: 0xFF3B82F6)).disabled(notifyBusy)
            }
            .padding(.horizontal, 18).padding(.vertical, 12)
            if notificationsAllowed == false {
                divider(leading: 18)
                Button {
                    Task { @MainActor in
                        await NotificationScheduler.allowFromSettings()
                        await readNotificationPermission()
                    }
                } label: {
                    Text(t("Bildirimler kapalı · izin ver")).font(RealFont.inter(14, .medium)).foregroundStyle(Color(argb: 0xFF91B9FF))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 18).padding(.vertical, 13).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .background(group)
    }

    private func setNotify(_ on: Bool) {
        notifyBusy = true
        Task { @MainActor in
            if !(await pano.setNotify(board.id, on)) {
                RealToast.shared.show(t("Kaydedilemedi. İnternet bağlantını kontrol et."))
            }
            notifyBusy = false
        }
    }

    private func readNotificationPermission() async {
        let status = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
        notificationsAllowed = [.authorized, .provisional, .ephemeral].contains(status)
    }

    // MARK: Rows

    private func row(_ m: PanoMember) -> some View {
        let isMe = m.uid == me
        return HStack(spacing: 12) {
            ConnectionAvatar(name: m.name, key: m.uid, size: 40, pictureVersion: m.pictureVersion)
            VStack(alignment: .leading, spacing: 2) {
                Text(m.name.isEmpty ? t("REAL kullanıcısı") : m.name).font(RealFont.inter(16)).foregroundStyle(safetyInk).lineLimit(1)
                Text(isMe ? "\(m.role == "OWNER" ? t("Sahibi") : t("Üye")) · \(t("sen"))" : (m.role == "OWNER" ? t("Sahibi") : t("Üye")))
                    .font(RealFont.inter(12.5)).foregroundStyle(safetyMuted)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if isOwner && !isMe && m.role != "OWNER" {
                Button { removing = m } label: {
                    Text(t("Çıkar")).font(RealFont.inter(13, .medium)).foregroundStyle(safetyRed)
                        .padding(.horizontal, 14).padding(.vertical, 8)
                        .background(Capsule().fill(.white.opacity(0.08)))
                }
                .buttonStyle(PressScaleStyle(scale: 0.96))
                .disabled(busy != nil)
                .opacity(busy == m.uid ? 0.5 : 1)
            }
            if !isMe && me != nil {
                SafetyMoreMenu(onReport: {
                    reporting = ReportRequest(target: .person(uid: m.uid, boardId: board.id), name: m.name)
                }, onBlock: {
                    blocking = BlockRequest(target: .person(uid: m.uid, boardId: board.id),
                                            message: t("{0} senin panolarından çıkar, sana kart gönderemez, seni panoya çağıramaz. İçerikleri sana gösterilmez.", m.name))
                })
            }
        }
        .padding(.leading, 14).padding(.trailing, 6).padding(.vertical, 10)
    }

    private func invitedRow(_ m: PanoMember) -> some View {
        HStack(spacing: 12) {
            ConnectionAvatar(name: m.name, key: m.uid, size: 40, pictureVersion: m.pictureVersion).opacity(0.55)
            VStack(alignment: .leading, spacing: 2) {
                Text(m.name.isEmpty ? t("REAL kullanıcısı") : m.name).font(RealFont.inter(16)).foregroundStyle(safetyInk.opacity(0.7)).lineLimit(1)
                Text(t("Davet edildi")).font(RealFont.inter(12.5)).foregroundStyle(Color(argb: 0xFF91B9FF))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.leading, 14).padding(.trailing, 6).padding(.vertical, 10)
    }

    private func remove(_ m: PanoMember) {
        busy = m.uid
        Task { @MainActor in
            if !(await pano.removeMember(board.id, uid: m.uid)) {
                RealToast.shared.show(t("Çıkarılamadı. İnternet bağlantını kontrol et."))
            }
            busy = nil
        }
    }

    /// Delete (owner) or leave (member): the same queued REMOVE_BOARD with the board's role; the board screen closes
    /// behind this sheet once the board is gone.
    private func endBoard() {
        ending = nil
        pano.deleteBoard(board.id)
        dismiss()
    }
}

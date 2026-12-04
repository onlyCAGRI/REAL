import SwiftUI
import UIKit

/// RealTips.kt: the first time someone taps something that is not obvious, a small white tip explains it.
/// Each tip shows once; Ayarlar → Geliştirici araçları can show every tip on every tap or start over.
@MainActor
@Observable
final class RealTips {
    static let shared = RealTips()

    /// Turkish text doubles as the t() key; English lives in en.json.
    struct Tip { let title: String; let body: String }
    struct Shown { let key: String; let tip: Tip; let anchor: String?; let token: Int; let onGotIt: (() -> Void)? }

    private static let tips: [String: Tip] = [
        "test": Tip(title: "Eğitim ipucu", body: "Bir şeye ilk dokunduğunda böyle kısa bir açıklama çıkar."),
        "composer_date": Tip(title: "Tarih ve saat", body: "Karta gün ve saat ver. Yazarak da olur: \"yarın 9'da\" ya da \"her cumartesi 6'da\" yaz, altta çıkan seçeneğe dokun."),
        "composer_bell": Tip(title: "Bildirim", body: "Zil açıksa kart, zamanı gelince bildirim gönderir. Tarihi olmayan kartta bildirim hemen gelir. Alarm gibi çalması için tarih ekranında saati sağa it."),
        "composer_location": Tip(title: "Konum", body: "Karta bir yer ekle. İstersen oraya varınca ya da oradan ayrılınca hatırlatır."),
        "composer_category": Tip(title: "Kategori", body: "Kartı bir kategoriye koy ya da yenisini oluştur. Kategoriler ana ekranda renkli kartlar olarak durur."),
        "composer_add": Tip(title: "Ekler", body: "Fotoğraf, kamera, ses kaydı, konum ve liste buradan eklenir."),
        "detail_edit_dock": Tip(title: "Bloklar", body: "Alttaki simgelerin her biri karta bir blok ekler. Hepsini görmek için sağa sola kaydır."),
        "detail_date": Tip(title: "Tarih ve saat", body: "Karta gün ve saat ver. Zil açıksa zamanı gelince bildirim gelir."),
        "detail_checklist": Tip(title: "Checklist", body: "Karta işaretlenebilir bir liste ekler. Her satır bir madde; biteni işaretle."),
        "detail_voice": Tip(title: "Ses kaydı", body: "Karta sesli not kaydet. Kayıt kartta durur, istediğin zaman dinlersin."),
        "detail_mood": Tip(title: "Mood", body: "O anki ruh halini karta ekle."),
        "detail_map_poster": Tip(title: "Harita posteri", body: "Kartın konumundan bir harita posteri hazırlar. Önce karta bir konum eklemen gerekir."),
        "detail_sky_poster": Tip(title: "Gökyüzü posteri", body: "Kartın yerinde ve zamanında gökyüzünün nasıl göründüğünü postere çevirir. Önce karta bir konum eklemen gerekir."),
        "detail_stack": Tip(title: "Kart yığını", body: "Üst üste duran küçük kartlar. Not, alıntı ya da fikir yazmak için."),
        "detail_stack_use": Tip(title: "Kart yığını", body: "Yazmak için öndeki karta dokun. Arkadaki karta dokunursan o öne gelir."),
        "detail_location": Tip(title: "Konum", body: "Bir yer seç. Oraya varınca ya da oradan ayrılınca REAL hatırlatır. Kartta tarih de varsa o günün hava durumu görünür."),
        "detail_share": Tip(title: "Paylaş", body: "Kartı bir REAL kullanıcısına gönder, bağlantı olarak paylaş ya da düz metin olarak yolla."),
        "detail_media": Tip(title: "Medya", body: "Şarkı, film, dizi ya da oyun ekle. Karttan tek dokunuşla açılır.")
    ]

    private static let alwaysOnKey = "real_tips_always_on"
    /// The number goes up when the tips are rewritten, so everyone meets the new ones once.
    private static func seenKey(_ key: String) -> String { "real_tips_seen2:\(key)" }

    private(set) var shown: Shown?
    /// The landing (RealTips.kt's entrance) is driven from here, not from the tip view's own task: that task did not
    /// start in the tip's window, so the card stayed half-landed (and, hidden until landed, invisible).
    private(set) var landed = true
    private(set) var shine: CGFloat = 1
    private(set) var closing = false
    /// Every tap shows its tip (development). Off: each tip once.
    private(set) var alwaysOn = RealBuild.developerTools && UserDefaults.standard.bool(forKey: alwaysOnKey)
    @ObservationIgnored var anchors: [String: CGRect] = [:]
    @ObservationIgnored private var token = 0

    func setAlwaysOn(_ on: Bool) {
        UserDefaults.standard.set(on, forKey: Self.alwaysOnKey)
        alwaysOn = on
    }

    /// Forgets which tips were seen, so each shows once more.
    func resetSeen() {
        for key in Self.tips.keys { UserDefaults.standard.removeObject(forKey: Self.seenKey(key)) }
    }

    /// An action that first explains itself: the first time, [key]'s tip shows and the action runs on "Anladım".
    static func gated(_ key: String?, _ action: @escaping () -> Void) -> () -> Void {
        guard let key else { return action }
        return { shared.gate(key, action) }
    }

    func gate(_ key: String, _ action: @escaping () -> Void) {
        if !show(key, onGotIt: action) { action() }
    }

    /// Shows [key]'s tip next to its anchor. False when it was already seen or could not open; a tip counts as seen
    /// only once it is up, so the action behind it runs at once and the tip gets another chance. [force]: even if seen.
    @discardableResult
    func show(_ key: String, onGotIt: (() -> Void)? = nil, force: Bool = false) -> Bool {
        guard let tip = Self.tips[key] else { return false }
        if !alwaysOn && !force {
            guard !UserDefaults.standard.bool(forKey: Self.seenKey(key)) else { return false }
        }
        token += 1
        closing = false
        shown = Shown(key: key, tip: tip, anchor: "tip:\(key)", token: token, onGotIt: onGotIt)
        // The keyboard's window sits above every app window: with it up, the tip's lower part (and Anladım) would be
        // under it and could not be pressed.
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        guard RealTipWindow.show() else {
            shown = nil
            return false
        }
        if UIAccessibility.isReduceMotionEnabled {
            landed = true; shine = 1
        } else {
            landed = false; shine = 0
            let landing = token
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
                guard let self, self.token == landing else { return }
                withAnimation(.spring(response: 0.55, dampingFraction: 0.62)) { self.landed = true }
                withAnimation(.linear(duration: 1)) { self.shine = 1 }
            }
        }
        UserDefaults.standard.set(true, forKey: Self.seenKey(key))
        return true
    }

    func dismiss() {
        guard shown != nil, !closing else { return }
        closing = true
        let closed = token
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(180))
            guard let self, self.closing, self.token == closed else { return }
            self.closing = false
            self.shown = nil
            RealTipWindow.hide()
        }
    }

    /// "Anladım": closes the tip and carries on with what was tapped.
    func gotIt() {
        let action = shown?.onGotIt
        dismiss()
        action?()
    }
}

/// Above the sheets and full-screen covers, like ProWindow.
@MainActor
private enum RealTipWindow {
    static var window: UIWindow?
    private static var scenes: [UIWindowScene] { UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene } }

    static func show() -> Bool {
        if window != nil { return true }
        guard let scene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first else { return false }
        let new = UIWindow(windowScene: scene)
        new.windowLevel = .alert + 1
        new.backgroundColor = .clear
        let host = UIHostingController(rootView: RealTipHost())
        host.view.backgroundColor = .clear
        new.rootViewController = host
        new.isHidden = false
        window = new
        return true
    }

    static func hide() {
        window?.isHidden = true
        window = nil
    }
}

private struct RealTipHost: View {
    private var tips: RealTips { RealTips.shared }
    private let reduceMotion = UIAccessibility.isReduceMotionEnabled
    @State private var tipHeight: CGFloat = 0

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                // A tap outside closes the tip and still carries on with what was tapped, so no press is lost.
                Color.black.opacity(0.001).onTapGesture { tips.gotIt() }
                if let current = tips.shown {
                    card(current)
                        // The screen's width, 12 pt each side.
                        .frame(width: max(0, geo.size.width - 24))
                        .padding(.horizontal, 12)
                        .offset(y: placement(current, screen: geo.size.height))
                        // RealTips.kt's entrance: fades in, grows from 86 % with a soft bounce and rises from half its
                        // height; it leaves shrinking to 94 % and sinking a little.
                        .opacity(tips.closing || !tips.landed ? 0 : 1)
                        .scaleEffect(tips.closing ? 0.94 : tips.landed ? 1 : 0.86)
                        .offset(y: tips.closing ? tipHeight / 5 : tips.landed ? 0 : (tipHeight > 0 ? tipHeight : 180) / 2)
                        .animation(.easeOut(duration: 0.17), value: tips.closing)
                }
            }
        }
        .ignoresSafeArea()
    }

    /// Below an anchor in the upper half; just above one in the lower half.
    private func placement(_ current: RealTips.Shown, screen: CGFloat) -> CGFloat {
        let insets = RealTipWindow.window?.safeAreaInsets ?? .zero
        let top = insets.top + 12
        let bottom = screen - insets.bottom - 12
        // Before the card is measured, a likely height keeps it from landing over the dock for a frame.
        let height = tipHeight > 0 ? tipHeight : 180
        let y: CGFloat
        if let anchor = current.anchor.flatMap({ RealTips.shared.anchors[$0] }) {
            y = anchor.midY < screen / 2 ? anchor.maxY + 12 : anchor.minY - height - 12
        } else {
            y = bottom - height - 96
        }
        return min(max(y, top), max(bottom - height, top))
    }

    private func card(_ current: RealTips.Shown) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                Text(t(current.tip.title)).font(RealFont.inter(18, .bold)).foregroundStyle(Color(argb: 0xFF0B0B0D))
                Text(t(current.tip.body)).font(RealFont.inter(15)).foregroundStyle(Color(argb: 0xFF3A3A42))
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button { tips.gotIt() } label: {
                Text(t("Anladım")).font(RealFont.inter(15, .semibold)).foregroundStyle(.white)
                    .padding(.horizontal, 18).padding(.vertical, 10)
                    .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color(argb: 0xFF0B0B0D)))
            }
            .buttonStyle(.plain)
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(16)
        .background(Color(argb: 0xFFF5F5F7))
        // One soft light passes over the card as it lands.
        .overlay {
            GeometryReader { box in
                let band = box.size.width * 0.6
                LinearGradient(colors: [.clear, Color(argb: 0xB33D7BFF), .clear], startPoint: .topLeading, endPoint: .bottomTrailing)
                    .frame(width: band * 2)
                    .offset(x: -band * 2 + (box.size.width + band * 2) * tips.shine)
            }
            .allowsHitTesting(false)
        }
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .background { GeometryReader { g in Color.clear.onChange(of: g.size.height, initial: true) { _, h in tipHeight = h } } }
        .shadow(color: .black.opacity(0.28), radius: 18, y: 6)
        // Taps on the tip itself do not close it; only "Anladım" or a tap outside do.
        .contentShape(Rectangle())
        .onTapGesture { }
    }
}

extension View {
    /// Where [key]'s tip appears: next to this view.
    func realTipAnchor(_ key: String?) -> some View {
        background {
            if let key {
                GeometryReader { geo in
                    Color.clear
                        .onChange(of: geo.frame(in: .global), initial: true) { _, frame in RealTips.shared.anchors["tip:\(key)"] = frame }
                        .onDisappear { RealTips.shared.anchors["tip:\(key)"] = nil }
                }
            }
        }
    }
}

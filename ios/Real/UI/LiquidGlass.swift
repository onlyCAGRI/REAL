import SwiftUI
import UIKit

/// LiquidGlassTokens.kt values.
enum LiquidGlassTokens {
    static let contentColor = Color(argb: 0xFF111113)
    // Darker than Android: iOS system glass refracts what is under it, so a light tint lets cards show through as ghosts.
    static let dockTintTop = Color(argb: 0x8C0C0C0E)
    static let dockTintBottom = Color(argb: 0xA60C0C0E)
    static let dockEdgeTop = Color(argb: 0xA6FFFFFF)
    static let dockEdgeBottom = Color(argb: 0x66FFFFFF)
    static let dockEdgeWidth: CGFloat = 0.9
    static let edgeTop = Color(argb: 0x62FFFFFF)
    static let edgeMiddle = Color(argb: 0x0AFFFFFF)
    static let edgeBottom = Color(argb: 0x2AFFFFFF)
    static let contentEdgeTop = Color(argb: 0x26FFFFFF)
    static let contentEdgeBottom = Color(argb: 0x0AFFFFFF)
    static let dockSelectedPill = Color(argb: 0x73000000)
    // Dock with "Dinamik bulanıklığı azalt": a flat grey with a quiet edge instead of glass, rim and sheen.
    static let dockSolid = Color(argb: 0xFF2E2E31)
    static let dockSolidEdge = Color(argb: 0xFF3D3D41)
    /// An open composer (Home dock, planner + sheet): the page behind dims this much ...
    static let openScrim = 0.45
    /// ... and the frosted panel sits on this dark backing under its glass: still glass, but nothing behind reads through.
    static let openBacking = Color(argb: 0xA6111113)
    /// Extra dark tint inside the open composer's frosted glass (on top of the panel glass's own 0.45).
    static let openTint = 0.2
}

enum LiquidGlassRole { case dock, chrome, sheet }

extension View {
    /// LiquidGlassSurface: the real Liquid Glass material on iOS 26, a tinted blur with the Android edge stroke before.
    /// `frosted`: the blurring glass of panels, for a dock piece that holds typed text (the open composer).
    func liquidGlass<S: InsettableShape>(_ shape: S, role: LiquidGlassRole = .dock, dim: Double = 0, frosted: Bool = false) -> some View {
        modifier(LiquidGlassSurface(shape: shape, role: role, dim: dim, frosted: frosted))
    }

    /// The one look of an open composer (Home composer, planner + sheet): frosted liquid glass with a deeper tint on a
    /// dark backing; the page behind dims by `openScrim`. Closed (`open == false`) it is the plain clear dock glass.
    /// One modifier for both states keeps the view identity, so the text field keeps its focus while the dock opens.
    func composerGlass<S: InsettableShape>(_ shape: S, open: Bool) -> some View {
        liquidGlass(shape, dim: open ? LiquidGlassTokens.openTint : 0, frosted: open)
            .background { if open { shape.fill(LiquidGlassTokens.openBacking) } }
    }

    @ViewBuilder
    fileprivate func systemOrFallbackGlass<S: InsettableShape>(_ shape: S, role: LiquidGlassRole, dim: Double, frosted: Bool) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            // Clear Liquid Glass everywhere: it takes the colour of what passes behind it. The only tint is inside the
            // glass (a light one for legibility on bright cards, a deeper one for panels full of text). Painting a
            // dark layer under the glass, as before, hid the glass and drew the band behind the dock.
            self.glassEffect(Self.clearGlass(role: role, dim: dim, frosted: frosted), in: shape)
        } else {
            fallbackGlass(shape, role: role, dim: dim)
        }
        #else
        fallbackGlass(shape, role: role, dim: dim)
        #endif
    }

    /// liquidRimBrush / liquidDockRimBrush
    static func rim(_ role: LiquidGlassRole) -> LinearGradient { liquidRim(role) }

    #if compiler(>=6.2)
    /// Dock and buttons: clear glass with a light dark tint. Panels (role .sheet) carry a lot of text, so they use the
    /// frosted glass (it blurs what is behind) with a deeper tint.
    @available(iOS 26.0, *)
    static func clearGlass(role: LiquidGlassRole, dim: Double, frosted: Bool = false) -> Glass {
        if role == .sheet || frosted { return Glass.regular.tint(.black.opacity(min(0.45 + dim, 0.85))) }
        // Not .interactive(): this glass sits inside Button labels, and interactive glass takes the touch for its own
        // press bounce, so a tap often did not reach the button (water "+" needed several presses, back buttons too).
        return Glass.clear.tint(.black.opacity(min(0.14 + dim, 0.85)))
    }
    #endif

    @ViewBuilder
    private func fallbackGlass<S: InsettableShape>(_ shape: S, role: LiquidGlassRole, dim: Double) -> some View {
            self
                .background {
                    ZStack {
                        shape.fill(.ultraThinMaterial)
                        shape.fill(LinearGradient(colors: role == .dock
                                                  ? [LiquidGlassTokens.dockTintTop, LiquidGlassTokens.dockTintBottom]
                                                  : [Color(argb: 0xB5202022), Color(argb: 0xCC0D0D0F)],
                                                  startPoint: .top, endPoint: .bottom))
                        if dim > 0 { shape.fill(Color.black.opacity(dim)) }
                    }
                }
                .overlay {
                    ZStack {
                        // Specular sheen: keeps the glass legible where blur is unavailable (e.g. software-rendered simulators).
                        shape.fill(LinearGradient(colors: [.white.opacity(0.10), .white.opacity(0.02), .clear], startPoint: .top, endPoint: .center))
                        shape.strokeBorder(Self.rim(role), lineWidth: role == .dock ? LiquidGlassTokens.dockEdgeWidth : 0.65)
                    }
                    .allowsHitTesting(false)
                }
                .shadow(color: .black.opacity(0.35), radius: 9, y: 3)
    }

    fileprivate func flatDock<S: InsettableShape>(_ shape: S, dim: Double) -> some View {
        background {
            ZStack {
                shape.fill(LiquidGlassTokens.dockSolid)
                if dim > 0 { shape.fill(Color.black.opacity(dim)) }
            }
        }
        .overlay { shape.strokeBorder(LiquidGlassTokens.dockSolidEdge, lineWidth: LiquidGlassTokens.dockEdgeWidth).allowsHitTesting(false) }
        .shadow(color: .black.opacity(0.35), radius: 9, y: 3)
    }

    /// cardContentChrome: the quiet dark surface content blocks sit on, with a faint top edge.
    func cardContentChrome(corners: CGFloat = 22) -> some View {
        let shape = RoundedRectangle(cornerRadius: corners, style: .continuous)
        return background(shape.fill(LiquidGlassTokens.contentColor))
            .overlay(shape.strokeBorder(LinearGradient(colors: [LiquidGlassTokens.contentEdgeTop, LiquidGlassTokens.contentEdgeBottom],
                                                       startPoint: .top, endPoint: .bottom), lineWidth: 0.7))
    }
}

/// LiquidGlassSurface.kt: with "Dinamik bulanıklığı azalt" the dock pieces turn flat (Android flatDock); the rest keep glass.
struct LiquidGlassSurface<S: InsettableShape>: ViewModifier {
    let shape: S
    let role: LiquidGlassRole
    let dim: Double
    var frosted = false
    @AppStorage("reduce_dynamic_blur") private var reduceDynamicBlur = false
    /// iOS Ayarlar → Erişilebilirlik → Şeffaflığı Azalt: the system glass already turns opaque; the dock goes flat too,
    /// as with the app's own switch. (The iOS 27 Liquid Glass slider needs nothing here: glassEffect follows it.)
    @Environment(\.accessibilityReduceTransparency) private var systemReduceTransparency

    func body(content: Content) -> some View {
        // The glass itself takes no touches: without this only the icon on it was tappable, and a tap beside the icon
        // went through to whatever lies below (the map under the back button zoomed in).
        if (reduceDynamicBlur || systemReduceTransparency) && role == .dock { content.flatDock(shape, dim: dim).contentShape(shape) }
        else { content.systemOrFallbackGlass(shape, role: role, dim: dim, frosted: frosted).contentShape(shape) }
    }
}

/// Shimmer band sweeping across the compact "Add to REAL" placeholder (rememberComposerShimmer).
struct ShimmerText: View {
    let text: String
    var font: Font = RealFont.inter(16)
    var base = Color(argb: 0xFF8E8E96)
    @State private var phase: CGFloat = -1

    var body: some View {
        Text(text)
            .font(font)
            .foregroundStyle(base)
            .overlay {
                GeometryReader { geo in
                    let w = geo.size.width
                    Text(text)
                        .font(font)
                        .foregroundStyle(.white)
                        .mask {
                            LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .white.opacity(0.2), location: 0.18),
                                                   .init(color: .white.opacity(0.55), location: 0.35), .init(color: .white.opacity(0.82), location: 0.5),
                                                   .init(color: .white.opacity(0.55), location: 0.65), .init(color: .white.opacity(0.2), location: 0.82),
                                                   .init(color: .clear, location: 1)],
                                           startPoint: .leading, endPoint: .trailing)
                                .frame(width: w * 0.65)
                                .offset(x: -w * 0.65 + (phase + 1) / 2 * (w * 1.65))
                        }
                }
            }
            .onAppear {
                guard !RealMotion.reduce else { return }
                withAnimation(.easeInOut(duration: 1.6).delay(2.4).repeatForever(autoreverses: false)) { phase = 1 }
            }
    }
}

/// Shared-element style navigation (Android sharedBounds): the tapped tile/card zooms into its screen and back.
struct NavNamespaceKey: EnvironmentKey { static let defaultValue: Namespace.ID? = nil }

extension EnvironmentValues {
    var navNamespace: Namespace.ID? {
        get { self[NavNamespaceKey.self] }
        set { self[NavNamespaceKey.self] = newValue }
    }
}

extension View {
    @ViewBuilder
    func zoomSource(_ id: String, in ns: Namespace.ID?) -> some View {
        if #available(iOS 18.0, *), let ns { self.matchedTransitionSource(id: id, in: ns) } else { self }
    }

    @ViewBuilder
    func zoomDestination(_ id: String, in ns: Namespace.ID?) -> some View {
        if #available(iOS 18.0, *), let ns { self.navigationTransition(.zoom(sourceID: id, in: ns)) } else { self }
    }
}


/// ReminderScreen.kt BottomFade: cards dissolve into black under the dock (height = dock + bottom gap + 46dp).
struct BottomFade: View {
    /// Hidden while the keyboard is up, so the open composer never sits in a dark band.
    @State private var keyboardUp = false
    private static let tail: CGFloat = 80

    var body: some View {
        if Self.systemGlass { Color.clear.frame(height: 0) } else { fade }
    }

    /// iOS 26 Liquid Glass: cards pass under the dock as they should, no fade.
    private static var systemGlass: Bool {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) { return true }
        #endif
        return false
    }

    private var fade: some View {
        // Tall and dark enough that cards scrolling under the dock (and the strip under it) fade into black
        // instead of showing through around the composer.
        // The dock floats above the home-indicator strip, so a background on it ends at the dock's bottom edge and
        // ignoresSafeArea cannot stretch it; a solid tail reaches past the screen edge to cover that strip too.
        // Eased stops (no visible edge where the fade starts), ending at Android's 92% black rather than solid.
        LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black.opacity(0.08), location: 0.2),
                               .init(color: .black.opacity(0.24), location: 0.4), .init(color: .black.opacity(0.48), location: 0.6),
                               .init(color: .black.opacity(0.74), location: 0.8), .init(color: .black.opacity(0.92), location: 1)],
                       startPoint: .top, endPoint: .bottom)
            .frame(height: 210)
            .frame(maxWidth: .infinity)
            .overlay(alignment: .bottom) { Color.black.opacity(0.92).frame(height: Self.tail).offset(y: Self.tail) }
            .allowsHitTesting(false)
            .opacity(keyboardUp ? 0 : 1)
            .animation(.easeOut(duration: 0.18), value: keyboardUp)
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in keyboardUp = true }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in keyboardUp = false }
    }
}

extension View {
    /// iOS 26 adds a scroll-edge dim/blur behind bottom insets; Android has none (it draws BottomFade instead).
    @ViewBuilder
    func hideBottomScrollEdgeEffect() -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            self.scrollEdgeEffectHidden(true, for: .bottom)
        } else {
            self
        }
        #else
        self
        #endif
    }
}

/// liquidRimBrush / liquidDockRimBrush
func liquidRim(_ role: LiquidGlassRole) -> LinearGradient {
    role == .dock
        ? LinearGradient(stops: [.init(color: LiquidGlassTokens.dockEdgeTop, location: 0), .init(color: Color(argb: 0x26FFFFFF), location: 0.25),
                                 .init(color: Color(argb: 0x14FFFFFF), location: 0.55), .init(color: Color(argb: 0x4DFFFFFF), location: 0.8),
                                 .init(color: LiquidGlassTokens.dockEdgeBottom, location: 1)], startPoint: .topLeading, endPoint: .bottomTrailing)
        : LinearGradient(stops: [.init(color: LiquidGlassTokens.edgeTop, location: 0), .init(color: Color(argb: 0x1AFFFFFF), location: 0.22),
                                 .init(color: LiquidGlassTokens.edgeMiddle, location: 0.52), .init(color: LiquidGlassTokens.edgeBottom, location: 0.82),
                                 .init(color: Color(argb: 0x38FFFFFF), location: 1)], startPoint: .topLeading, endPoint: .bottomTrailing)
}


/// Android's status bar is ~24dp; the Dynamic Island safe area is ~62pt, which pushed every iOS header visibly lower.
/// This lifts content 14pt into the top safe area (never closer than 48pt) on notch / Dynamic Island devices.
/// SwiftUI safe-area modifiers are ignored by NavigationStack / presented covers, so the hosting controller's
/// additionalSafeAreaInsets is adjusted instead (set, not added, so applying it twice is harmless).
struct LiftedTopSafeArea: ViewModifier {
    static let lift: CGFloat = 14
    func body(content: Content) -> some View { content.background(SafeAreaLifter(lift: Self.lift).frame(width: 0, height: 0)) }
}

private struct SafeAreaLifter: UIViewControllerRepresentable {
    let lift: CGFloat
    func makeUIViewController(context: Context) -> LifterController { LifterController(lift: lift) }
    func updateUIViewController(_ controller: LifterController, context: Context) { controller.apply() }

    final class LifterController: UIViewController {
        let lift: CGFloat
        init(lift: CGFloat) { self.lift = lift; super.init(nibName: nil, bundle: nil) }
        required init?(coder: NSCoder) { fatalError() }
        override func didMove(toParent parent: UIViewController?) { super.didMove(toParent: parent); apply() }
        override func viewWillAppear(_ animated: Bool) { super.viewWillAppear(animated); apply() }

        func apply() {
            var host: UIViewController = self
            while let p = host.parent { host = p }
            guard host !== self else { return }
            let windowTop = view.window?.safeAreaInsets.top ?? host.view.window?.safeAreaInsets.top ?? 0
            let target: CGFloat = windowTop >= 44 ? -lift : 0
            if host.additionalSafeAreaInsets.top != target { host.additionalSafeAreaInsets.top = target }
        }
    }
}

extension View {
    func liftedTopSafeArea() -> some View { modifier(LiftedTopSafeArea()) }
}

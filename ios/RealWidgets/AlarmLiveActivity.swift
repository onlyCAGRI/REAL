import ActivityKit
import AlarmKit
import AppIntents
import SwiftUI
import WidgetKit

/// The snoozed alarm on the Lock Screen and in the Dynamic Island (AlarmKit shows it after "Ertele", on the system
/// alarm or on REAL's own alarm page): the card, when it rings again, a countdown in the alarm orange and a bar that
/// runs out. "Şimdi kapat" ends it; tapping anywhere else opens the card in REAL.
@available(iOS 26.0, *)
struct AlarmLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: AlarmAttributes<RealAlarmMetadata>.self) { context in
            AlarmLockScreenView(context: context)
                .activityBackgroundTint(Color.black.opacity(0.78))
                .activitySystemActionForegroundColor(.white)
                .widgetURL(AlarmSnooze.cardURL(context.attributes))
        } dynamicIsland: { context in
            let snooze = AlarmSnooze(context: context)
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    VStack(alignment: .leading, spacing: 2) {
                        Label(snooze.s("Ertelendi", "Snoozed"), systemImage: "zzz")
                            .font(.system(size: 12, weight: .medium)).foregroundStyle(AlarmSnooze.tone)
                        Text(snooze.title).font(.system(size: 16, weight: .semibold)).lineLimit(1)
                    }
                    .padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    snooze.timer(size: 28).padding(.trailing, 4)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 10) {
                        snooze.bar
                        snooze.buttons
                    }
                    .padding(.horizontal, 4)
                }
            } compactLeading: {
                Image(systemName: "zzz").foregroundStyle(AlarmSnooze.tone)
            } compactTrailing: {
                snooze.timer(size: 14).frame(maxWidth: 46)
            } minimal: {
                Image(systemName: "zzz").foregroundStyle(AlarmSnooze.tone)
            }
            .keylineTint(AlarmSnooze.tone)
            .widgetURL(AlarmSnooze.cardURL(context.attributes))
        }
    }
}

@available(iOS 26.0, *)
private struct AlarmLockScreenView: View {
    let context: ActivityViewContext<AlarmAttributes<RealAlarmMetadata>>

    var body: some View {
        let snooze = AlarmSnooze(context: context)
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Text("REAL").font(.system(size: 13, weight: .heavy)).foregroundStyle(.white)
                Text("· " + snooze.s("Ertelendi", "Snoozed")).font(.system(size: 13)).foregroundStyle(AlarmSnooze.muted)
                Spacer()
                if let fire = snooze.fireDate {
                    Text(fire, style: .time).font(.system(size: 13)).foregroundStyle(AlarmSnooze.soft)
                        .environment(\.locale, snooze.locale)
                }
            }
            HStack(alignment: .lastTextBaseline) {
                Text(snooze.title).font(.system(size: 19, weight: .semibold)).foregroundStyle(.white).lineLimit(2)
                Spacer(minLength: 8)
                snooze.timer(size: 30)
            }
            snooze.bar
            snooze.buttons
        }
        .padding(16)
    }
}

/// What the views read from the alarm's state and metadata, and the pieces they share.
@available(iOS 26.0, *)
private struct AlarmSnooze {
    static let tone = Color(.sRGB, red: 1, green: 0x8A / 255.0, blue: 0x5B / 255.0)      // alarmGlowTone
    static let soft = Color(.sRGB, red: 1, green: 0xB0 / 255.0, blue: 0x8F / 255.0)
    static let muted = Color(.sRGB, red: 0xA4 / 255.0, green: 0xA4 / 255.0, blue: 0xAD / 255.0)

    let context: ActivityViewContext<AlarmAttributes<RealAlarmMetadata>>

    var english: Bool { context.attributes.metadata?.english ?? false }
    var locale: Locale { Locale(identifier: english ? "en_US" : "tr_TR") }
    func s(_ tr: String, _ en: String) -> String { english ? en : tr }
    var title: String { context.attributes.metadata?.title ?? "Alarm" }

    private var countdown: AlarmPresentationState.Mode.Countdown? {
        if case .countdown(let c) = context.state.mode { return c }
        return nil
    }
    var fireDate: Date? { countdown?.fireDate }

    @ViewBuilder func timer(size: CGFloat) -> some View {
        if let fire = fireDate {
            Text(timerInterval: Date.now...max(Date.now, fire), countsDown: true)
                .font(.system(size: size, weight: .bold)).monospacedDigit()
                .foregroundStyle(Self.tone).multilineTextAlignment(.trailing)
        } else {
            Image(systemName: "alarm.fill").font(.system(size: size * 0.8)).foregroundStyle(Self.tone)
        }
    }

    @ViewBuilder var bar: some View {
        if let c = countdown {
            let start = c.fireDate.addingTimeInterval(-c.totalCountdownDuration)
            ProgressView(timerInterval: start...max(start, c.fireDate), countsDown: true, label: { EmptyView() }, currentValueLabel: { EmptyView() })
                .progressViewStyle(.linear).tint(Self.tone)
        }
    }

    var buttons: some View {
        HStack(spacing: 8) {
            Button(intent: StopRealAlarmIntent(alarmId: context.state.alarmID.uuidString)) {
                Text(s("Şimdi kapat", "Stop now")).font(.system(size: 14, weight: .semibold))
                    .frame(maxWidth: .infinity).frame(height: 38)
                    .background(Color.white.opacity(0.12), in: Capsule())
            }
            .buttonStyle(.plain)
            if let url = Self.cardURL(context.attributes) {
                Link(destination: url) {
                    Text(s("REAL'de aç", "Open in REAL")).font(.system(size: 14, weight: .semibold))
                        .frame(maxWidth: .infinity).frame(height: 38)
                        .background(Color.white.opacity(0.12), in: Capsule())
                }
            }
        }
        .foregroundStyle(.white)
    }

    /// The card in REAL, the same link the home-screen widgets open cards with.
    static func cardURL(_ attributes: AlarmAttributes<RealAlarmMetadata>) -> URL? {
        attributes.metadata.flatMap { URL(string: "real://widget/card/\($0.reminderId)") }
    }
}

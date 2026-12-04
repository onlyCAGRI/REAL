import SwiftUI
import UIKit

// AlarmScreen.kt on iOS: the ringing alarm built from REAL's own pieces. The time, the card itself with a light in the
// alarm orange that wraps it and breathes like a card's check light, a snooze pill (tap = Settings length; hold and
// slide = pick one) and slide to stop. Stopping calms the light and offers to complete the card.

private let cardFill = Color(argb: 0xFF141416)
private let cardLine = Color(argb: 0xFF222225)
private let glassFill = Color.white.opacity(0.08)
private let glassLine = Color.white.opacity(0.14)
private let muted = Color(argb: 0xFFA4A4AD)
private let toneInk = Color(argb: 0xFF2A1206)
/// Lengths the snooze ruler offers (press and hold Ertele, slide, let go).
private let snoozeSteps = [5, 10, 15, 20, 30, 45, 60]

private func minutesLabel(_ m: Int) -> String { m < 60 ? t("{0} dk", m) : t("1 saat") }

private func clock(_ date: Date) -> String {
    let f = DateFormatter(); f.locale = I18n.locale; f.dateFormat = I18n.isEnglish ? "h:mm" : "HH:mm"
    return f.string(from: date)
}

/// A value from (millisecond, value) points over a repeating `period`, straight lines between them, 0 outside.
private func keyframes(_ t: TimeInterval, period: Double, _ points: [(Double, Double)]) -> Double {
    let x = t.truncatingRemainder(dividingBy: period) * 1000
    guard let first = points.first, x > first.0 else { return 0 }
    for i in 1..<points.count where x <= points[i].0 {
        let (t0, v0) = points[i - 1], (t1, v1) = points[i]
        return v0 + (v1 - v0) * (x - t0) / (t1 - t0)
    }
    return 0
}

/// The card's check light rhythm: 1.4 s up, 1.4 s down.
private func breath(_ t: TimeInterval) -> Double { (1 - cos(t * .pi / 1.4)) / 2 }

struct AlarmScreen: View {
    let alarm: RingingAlarm
    var onComplete: () -> Void = {}

    @State private var slide: CGFloat = 0
    @State private var stopped = false
    @State private var completed = false
    @State private var holding = false
    /// How much the page still rings once stopped: 1 → 0 over 0.6 s.
    @State private var calm: Double = 1

    var body: some View {
        let time = clock(alarm.at.date)
        let glow = stopped ? calm : Double(1 - slide)
        let ringing = !stopped && slide < 0.05
        VStack(spacing: 0) {
            Spacer().frame(height: 48)
            BellLabel(ringing: ringing)
            Text(time).font(RealFont.inter(88, .bold)).monospacedDigit().tracking(-3).foregroundStyle(.white)
                .lineLimit(1).minimumScaleFactor(0.6).padding(.top, 4)
                .accessibilityLabel(t("Alarm {0}", time))
            Text(day).font(RealFont.inter(15)).foregroundStyle(.white.opacity(0.6))
            Spacer(minLength: 24)
            AlarmCardView(alarm: alarm, time: time, glow: glow, ringing: ringing, completed: completed)
            Spacer(minLength: 28)
            if !stopped {
                SnoozePill(defaultMinutes: RealAlarmSettings.snoozeMinutes, holding: $holding) { minutes in
                    let at = AlarmCenter.shared.snooze(minutes: minutes)
                    RealToast.shared.show(t("{0}'da tekrar çalacak", clock(at)))
                }
                SlideToStop(slide: $slide) { stop() }
                    .opacity(holding ? 0.35 : 1)
                    .padding(.top, 10)
            } else {
                Text(completed ? t("Kart tamamlandı") : t("Alarm kapandı")).font(RealFont.inter(14)).foregroundStyle(.white)
                    .padding(.bottom, 14)
                HStack(spacing: 10) {
                    PillButton(label: t("Tamamla"), filled: true) {
                        guard !completed else { return }
                        completed = true
                        onComplete()
                        Task { @MainActor in try? await Task.sleep(for: .milliseconds(900)); AlarmCenter.shared.stop() }
                    }
                    PillButton(label: t("Kapat"), filled: false) { AlarmCenter.shared.stop() }
                }
            }
            Spacer().frame(height: 18)
        }
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black.ignoresSafeArea())
        // Stopped and left alone: the page goes away by itself.
        .task(id: stopped) {
            guard stopped else { return }
            try? await Task.sleep(for: .seconds(60))
            if !Task.isCancelled { AlarmCenter.shared.stop() }
        }
        // Leaving the page mid-slide must not leave a still-ringing alarm turned down.
        .onDisappear { AlarmCenter.shared.slide(0) }
    }

    private var day: String {
        let f = DateFormatter(); f.locale = I18n.locale; f.dateFormat = "EEEE, d MMMM"
        return f.string(from: alarm.at.date).capitalized(with: I18n.locale)
    }

    private func stop() {
        calm = Double(1 - slide)
        stopped = true
        AlarmCenter.shared.silence()
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        withAnimation(.easeOut(duration: 0.6)) { calm = 0 }
    }
}

/// The bell and "Alarm"; the bell swings now and then while ringing.
private struct BellLabel: View {
    let ringing: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(paused: !ringing || reduceMotion)) { timeline in
            let now = timeline.date.timeIntervalSinceReferenceDate
            let swing = ringing && !reduceMotion
                ? keyframes(now, period: 2.4, [(1488, 0), (1584, -18), (1728, 16), (1872, -10), (2016, 0)]) : 0
            HStack(spacing: 6) {
                RealSymbol("bell", size: 15).rotationEffect(.degrees(swing), anchor: .top)
                Text(t("Alarm")).font(RealFont.inter(15, .medium))
            }
            .foregroundStyle(.white.opacity(0.75))
        }
    }
}

/// The card as the list shows it, with the alarm light wrapping it: a tight glow and a wide soft one, both breathing.
private struct AlarmCardView: View {
    let alarm: RingingAlarm
    let time: String
    let glow: Double
    let ringing: Bool
    let completed: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(paused: reduceMotion || glow <= 0.005)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            let b = reduceMotion ? 0.5 : breath(t)
            let a = (0.12 + 0.43 * b) * glow
            let shake = ringing && !reduceMotion
                ? keyframes(t, period: 2.4, [(1488, 0), (1584, -1.4), (1680, 1.4), (1776, -1), (1872, 0.8), (1968, 0)]) : 0
            card
                .background {
                    GeometryReader { g in
                        let w = g.size.width, h = g.size.height
                        ZStack {
                            RoundedRectangle(cornerRadius: 40, style: .continuous).fill(alarmGlowTone.opacity(min(1, a)))
                                .frame(width: w * (1.06 + 0.14 * b), height: h * (1.12 + 0.3 * b)).blur(radius: 26)
                            RoundedRectangle(cornerRadius: 28, style: .continuous).fill(alarmGlowTone.opacity(min(1, a * 1.3)))
                                .frame(width: w * (1.01 + 0.03 * b), height: h * (1.01 + 0.03 * b)).blur(radius: 9)
                        }
                        .frame(width: w, height: h)
                    }
                    .accessibilityHidden(true)
                }
                .rotationEffect(.degrees(shake))
        }
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(alarm.title).font(RealFont.inter(19, .semibold)).lineLimit(3)
                .foregroundStyle(completed ? Color(argb: 0xFF808089) : Color(argb: 0xFFF3F3F5))
                .strikethrough(completed)
            HStack(spacing: 4) {
                RealSymbol("bell", size: 14)
                Text(time).font(RealFont.inter(13))
                if !alarm.subtitle.isEmpty && alarm.subtitle != "Alarm" {
                    Text(alarm.subtitle).font(RealFont.inter(13)).foregroundStyle(Color(argb: 0xFFA5A5B0)).lineLimit(1)
                        .padding(.leading, 8)
                }
            }
            .foregroundStyle(Color(argb: 0xFFFFB08F))
            .padding(.top, 10)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 18).padding(.top, 16).padding(.bottom, 15)
        .background(cardFill, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(cardLine, lineWidth: 1))
    }
}

/// Ertele. A tap snoozes for the length picked in Settings. Press and hold: the pill turns into a glass track with the
/// lengths, a small pill follows the finger on springs (stretching as it moves, bouncing on each step), and letting go
/// snoozes for that length. Dragging well above or below cancels.
private struct SnoozePill: View {
    let defaultMinutes: Int
    @Binding var holding: Bool
    let onSnooze: (Int) -> Void

    @State private var cancel = false
    @State private var sel = 1
    @State private var cx: CGFloat = 0
    @State private var w: CGFloat = 0
    @State private var open: Double = 0
    @State private var stretch: CGFloat = 0
    @State private var bump = 0
    @State private var pressed = false
    @State private var holdTask: Task<Void, Never>?
    private let small: CGFloat = 84
    private let height: CGFloat = 52

    private var defaultIndex: Int { snoozeSteps.firstIndex(of: defaultMinutes) ?? 1 }

    var body: some View {
        VStack(spacing: 0) {
            Text(holding && !cancel ? t("{0}'da tekrar çalacak", clock(Date().addingTimeInterval(Double(snoozeSteps[sel] * 60)))) : " ")
                .font(RealFont.inter(13)).foregroundStyle(muted).frame(height: 26)
            GeometryReader { g in
                let full = g.size.width
                let pw = max(40, w + stretch)
                let inset = 5 * open
                ZStack(alignment: .leading) {
                    Capsule().fill(glassFill).overlay(Capsule().strokeBorder(glassLine, lineWidth: 1)).opacity(open)
                    HStack(spacing: 0) {
                        ForEach(Array(snoozeSteps.enumerated()), id: \.offset) { i, m in
                            Text(m < 60 ? "\(m)" : t("1s")).font(RealFont.inter(13, .semibold)).foregroundStyle(Color(argb: 0xFF8A8A93))
                                .frame(maxWidth: .infinity).opacity(holding && i == sel ? 0 : 1)
                        }
                    }
                    .opacity(open)
                    Text(label).font(RealFont.inter(16, .semibold)).foregroundStyle(toneInk).lineLimit(1).fixedSize()
                        .frame(width: pw, height: height - inset * 2)
                        .background {
                            Capsule().fill(alarmGlowTone)
                                .keyframeAnimator(initialValue: 1.0, trigger: bump) { content, v in
                                    content.scaleEffect(x: v, y: 1)
                                } keyframes: { _ in
                                    CubicKeyframe(1.2, duration: 0.05)
                                    SpringKeyframe(1.0, duration: 0.45, spring: Spring(response: 0.3, dampingRatio: 0.35))
                                }
                        }
                        .offset(x: cx - pw / 2)
                }
                .frame(height: height)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { changed($0, full) }
                        .onEnded { _ in ended(full) }
                )
                .onAppear { if !holding { cx = full / 2; w = full } }
                .onChange(of: full) { _, f in if !holding { cx = f / 2; w = f } }
            }
            .frame(height: height)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(t("Ertele. Basılı tutup kaydırarak süre seç"))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { onSnooze(defaultMinutes) }
    }

    private var label: String {
        if !holding { return t("Ertele") }
        return cancel ? t("Vazgeç") : minutesLabel(snoozeSteps[sel])
    }

    private func slot(_ i: Int, _ full: CGFloat) -> CGFloat { (CGFloat(i) + 0.5) / CGFloat(snoozeSteps.count) * full }

    private func changed(_ v: DragGesture.Value, _ full: CGFloat) {
        if !pressed {
            pressed = true
            withAnimation(.spring(response: 0.25, dampingFraction: 0.8)) { w = full - 8 }
            holdTask = Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(300))
                if !Task.isCancelled, pressed, !holding { enter(full) }
            }
            return
        }
        if !holding {
            guard hypot(v.translation.width, v.translation.height) > 12 else { return }
            holdTask?.cancel()
            enter(full)
        }
        let p = v.location
        let away = p.y < -70 || p.y > height + 50
        if away != cancel { cancel = away; bump += 1 }
        guard !away else { return }
        withAnimation(.spring(response: 0.25, dampingFraction: 0.7)) {
            cx = min(max(p.x, 42), full - 42)
            stretch = min(26, abs(v.velocity.width) * 0.03)
        }
        pick(min(snoozeSteps.count - 1, max(0, Int(p.x / full * CGFloat(snoozeSteps.count)))))
    }

    /// Holding: the ruler opens on the default length.
    private func enter(_ full: CGFloat) {
        holding = true
        cancel = false
        sel = defaultIndex
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        withAnimation(.spring(response: 0.35, dampingFraction: 0.6)) {
            open = 1
            w = small
            cx = slot(sel, full)
        }
    }

    private func pick(_ i: Int) {
        guard i != sel else { return }
        sel = i
        bump += 1
        UISelectionFeedbackGenerator().selectionChanged()
    }

    private func ended(_ full: CGFloat) {
        holdTask?.cancel()
        pressed = false
        guard holding else {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { w = full }
            onSnooze(defaultMinutes)
            return
        }
        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { stretch = 0 }
        if !cancel {
            let minutes = snoozeSteps[sel]
            withAnimation(.spring(response: 0.25, dampingFraction: 0.7)) { cx = slot(sel, full) }
            Task { @MainActor in try? await Task.sleep(for: .milliseconds(120)); onSnooze(minutes) }
        } else {
            holding = false
            cancel = false
            withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                open = 0
                w = full
                cx = full / 2
            }
        }
    }
}

/// Slide the knob to the end to stop; the sound fades with it and comes back if the knob springs back.
private struct SlideToStop: View {
    @Binding var slide: CGFloat
    let onStop: () -> Void
    @State private var ramp: Task<Void, Never>?

    var body: some View {
        GeometryReader { geo in
            let knob: CGFloat = 50
            let travel = max(1, geo.size.width - knob - 10)
            ZStack(alignment: .leading) {
                Capsule().fill(glassFill).overlay(Capsule().strokeBorder(glassLine, lineWidth: 1))
                Text(t("Kaydır, durdur")).font(RealFont.inter(15)).foregroundStyle(muted.opacity(Double(1 - slide)))
                    .frame(maxWidth: .infinity).padding(.leading, 40)
                Circle().fill(Color(argb: 0xFFF4F4F6)).frame(width: knob, height: knob)
                    .overlay(RoundedRectangle(cornerRadius: 3, style: .continuous).fill(Color(argb: 0xFF111111)).frame(width: 14, height: 14))
                    .offset(x: 5 + slide * travel)
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { v in
                                ramp?.cancel()
                                slide = min(1, max(0, v.translation.width / travel))
                                AlarmCenter.shared.slide(slide)
                            }
                            .onEnded { _ in
                                if slide > 0.85 {
                                    withAnimation(.easeOut(duration: 0.12)) { slide = 1 }
                                    onStop()
                                } else {
                                    springBack()
                                }
                            }
                    )
            }
        }
        .frame(height: 60)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(t("Kaydırarak alarmı durdur"))
        .accessibilityAction { onStop() }
    }

    /// Back to the start on a spring; the volume follows the knob up in small steps.
    private func springBack() {
        let from = slide
        withAnimation(.spring(response: 0.35, dampingFraction: 0.5)) { slide = 0 }
        ramp?.cancel()
        ramp = Task { @MainActor in
            for step in 1...10 {
                try? await Task.sleep(nanoseconds: 22_000_000)
                if Task.isCancelled { return }
                AlarmCenter.shared.slide(from * (1 - CGFloat(step) / 10))
            }
        }
    }
}

private struct PillButton: View {
    let label: String
    let filled: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(label).font(RealFont.inter(15, .semibold)).foregroundStyle(filled ? Color(argb: 0xFF111111) : .white)
                .frame(maxWidth: .infinity).frame(height: 52)
                .background(filled ? Color(argb: 0xFFF4F4F6) : glassFill, in: Capsule())
                .overlay { if !filled { Capsule().strokeBorder(glassLine, lineWidth: 1) } }
        }
        .buttonStyle(.plain)
    }
}

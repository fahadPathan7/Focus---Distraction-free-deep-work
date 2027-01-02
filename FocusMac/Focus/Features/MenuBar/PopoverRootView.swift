import SwiftUI

struct PopoverRootView: View {
    @Environment(SessionEngine.self) private var engine
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            Group {
                switch engine.phase {
                case .idle: IdleView()
                case .focusing(let run): FocusingView(run: run)
                case .onBreak(let breakRun): BreakView(breakRun: breakRun)
                }
            }
            .transition(.opacity)

            if let undo = engine.undo {
                UndoToast(info: undo)
                    .padding([.horizontal, .bottom], Spacing.m)
                    .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
            }

            // Kept off the running-session screen so it stays calm.
            if engine.focusRun == nil {
                Divider()
                DailyGoalsSection()
            }

            Divider()
            PopoverFooter()
        }
        .frame(width: 320)
        .animation(Motion.standard, value: engine.phase.kind)
        .animation(Motion.quick, value: engine.undo != nil)
    }
}

// MARK: - Shared pieces

struct PopoverFooter: View {
    @Environment(AppRouter.self) private var router

    var body: some View {
        HStack(spacing: Spacing.xs) {
            footerButton("Stats", "chart.bar.xaxis", help: "Stats (⌘S)") { router.openStats() }
                .keyboardShortcut("s", modifiers: .command)
            footerButton("Settings", "gearshape", help: "Settings (⌘,)") { router.openSettings(.general) }
                .keyboardShortcut(",", modifiers: .command)
            Spacer()
            footerButton("Quit Focus", "power", help: "Quit Focus (⌘Q)") { router.quit() }
                .keyboardShortcut("q", modifiers: .command)
        }
        .padding(.horizontal, Spacing.s)
        .padding(.vertical, Spacing.xs)
    }

    private func footerButton(_ title: String, _ image: String, help: String,
                              action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: image)
                .font(.body)
                .frame(width: 28, height: 24)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .handCursor()
        .foregroundStyle(.secondary)
        .help(help)
        .accessibilityLabel(title)
    }
}

/// Observe inside this small view so a tick does not rebuild the topic picker or controls.
struct CountdownContent<Content: View>: View {
    @Environment(PopoverClock.self) private var clock
    @ViewBuilder var content: (Date) -> Content

    var body: some View { content(clock.date) }
}

/// Today's progress toward the daily goal, plus the streak.
struct TodaySummaryRow: View {
    @Environment(HistoryStore.self) private var store
    @Environment(Preferences.self) private var prefs
    @Environment(SessionEngine.self) private var engine
    @State private var glow = false

    var body: some View {
        if engine.isActivelyFocusing {
            CountdownContent { summary(at: $0) }
        } else {
            // Only the study-day boundary can change the totals as time passes.
            TimelineView(.everyMinute) { summary(at: $0.date) }
        }
    }

    private func summary(at date: Date) -> some View {
        let day = StudyDay.of(date)
        // A session running across 4 AM still belongs to the day it started in.
        let running = engine.focusRun.flatMap { StudyDay.of($0.startedAt) == day ? $0.focused(at: date) : nil }
        let focus = store.focusSeconds(onDay: day) + (running ?? 0)
        let goal = prefs.targetSeconds(on: day)
        let reached = goal > 0 && focus >= goal
        return HStack(spacing: Spacing.m) {
            ProgressRing(progress: goal > 0 ? focus / goal : 0, lineWidth: 4)
                .frame(width: 30, height: 30)
                .shadow(color: Color.focusTint.opacity(glow ? 0.7 : 0), radius: glow ? 8 : 0)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: Spacing.s) {
                    Text(reached ? "Daily target met"
                         : prefs.goalHistory.isRest(day) ? "Today · rest day"
                         : prefs.goalHistory.isOverridden(day) ? "Today · target changed" : "Today")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    StreakBadge(days: streak(at: date).current)
                }
                // What you did stands out; the target is lighter and says what it is.
                HStack(alignment: .firstTextBaseline, spacing: Spacing.xs) {
                    Text(Fmt.duration(focus)).font(.callout.weight(.semibold))
                    Text("of \(Fmt.duration(goal)) target").font(.caption).foregroundStyle(.secondary)
                }
                .monospacedDigit()
                .contentTransition(.numericText())
            }
            Spacer()
            TodayTargetStepper()
        }
        .accessibilityElement(children: .contain)
        .onChange(of: reached, initial: true) { _, isReached in
            celebrateIfNeeded(isReached, day: day)
        }
    }

    private func streak(at date: Date) -> StreakInfo {
        StatsCalculator(calendar: .current, goalSeconds: prefs.targetSeconds(), goalHistory: prefs.goalHistory)
            .streak(dayTotals: store.dayTotals, today: date)
    }

    private func celebrateIfNeeded(_ reached: Bool, day: Date) {
        guard reached else { return }
        if let last = prefs.goalCelebratedDay, Calendar.current.isDate(last, inSameDayAs: day) { return }
        prefs.goalCelebratedDay = day
        withAnimation(.easeInOut(duration: 0.8)) { glow = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) {
            withAnimation(.easeInOut(duration: 1.2)) { glow = false }
        }
    }
}

struct StreakBadge: View {
    var days: Int
    /// What the streak counts; the focus target's by default.
    var help: String?
    /// "3 days" instead of "3-day streak", for a row that's crowded already.
    var compact = false

    var body: some View {
        if days > 0 {
            Label(compact ? "\(days) days" : "\(days)-day streak", systemImage: "flame.fill")
                .font(.caption2.weight(.medium))
                .foregroundStyle(Color.orange)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Color.orange.opacity(0.14), in: Capsule())
                .symbolRenderingMode(.hierarchical)
                .fixedSize()
                .help(help ?? "Streak: \(days) day\(days == 1 ? "" : "s") in a row meeting your goal")
                .accessibilityLabel("Streak, \(days) days")
        }
    }
}

struct UndoToast: View {
    @Environment(SessionEngine.self) private var engine
    var info: UndoInfo

    var body: some View {
        HStack(spacing: Spacing.s) {
            Text(message)
                .font(.callout)
                .foregroundStyle(.primary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: Spacing.s)
            Button("Undo") { engine.undoStop() }
                .keyboardShortcut("z", modifiers: .command)
                .buttonStyle(.glass)
                .handCursor()
        }
        .padding(.horizontal, Spacing.m)
        .padding(.vertical, Spacing.s)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var message: String {
        if info.completedEarly {
            return "Finished early: \(Fmt.duration(info.focusedSeconds)) counts as complete."
        }
        return info.recorded
            ? "Wrapped up: \(Fmt.duration(info.focusedSeconds)) still counts."
            : "Session stopped. Under 5 minutes isn't saved."
    }
}

/// Large timer inside a ring, used by the focusing and break screens.
struct TimerDial: View {
    var remaining: Double
    var progress: Double
    var caption: String
    var tint: Color
    var dimmed = false
    var endsAt: Date? = nil

    var body: some View {
        ZStack {
            ProgressRing(progress: progress, lineWidth: 6, tint: dimmed ? .secondary : tint)
            VStack(spacing: 2) {
                Text(Fmt.timer(remaining))
                    .font(.timerLarge)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .contentTransition(.numericText(countsDown: true))
                    .animation(Motion.quick, value: Fmt.timer(remaining))
                    .opacity(dimmed ? 0.55 : 1)
                Text(caption)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                if !dimmed, let endsAt {
                    Text("Ends at \(endsAt.formatted(date: .omitted, time: .shortened))")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.tertiary)
                        .padding(.top, 1)
                }
            }
            .frame(width: 156)
        }
        .frame(width: 196, height: 196)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(Fmt.spoken(remaining)) left")
    }
}

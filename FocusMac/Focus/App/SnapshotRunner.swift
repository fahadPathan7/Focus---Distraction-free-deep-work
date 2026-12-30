#if DEBUG
import AppKit
import SwiftUI

/// Debug-only: renders every screen with sample data to PNGs, in light and dark mode.
///
///     Focus.app/Contents/MacOS/Focus --snapshots /path/to/folder
///
/// Uses an in-memory store and a separate defaults suite, so real data is never touched.
enum SnapshotRunner {
    private final class MemoryState: EngineStateStoring {
        func load() -> PersistedEngineState? { nil }
        func save(_ state: PersistedEngineState?) {}
    }

    private struct Job {
        var name: String
        var size: CGSize?
        var prepare: () -> Void = {}
        var view: () -> AnyView
    }

    private static var environment: AppEnvironment?
    private static var windows: [NSWindow] = []

    static func run(into directory: URL) {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let suite = "com.personal.Focus.snapshots"
        guard let defaults = UserDefaults(suiteName: suite),
              let container = try? Persistence.makeContainer(inMemory: true) else { exit(1) }
        defaults.removePersistentDomain(forName: suite)

        let env = AppEnvironment(container: container, prefs: Preferences(defaults: defaults), stateStore: MemoryState())
        environment = env
        let subjects = seed(env)
        let engine = env.engine
        let now = Date()
        let math = subjects[0]
        env.prefs.weeklyTopics.set(math, minutes: 300, on: StudyDay.today)
        env.prefs.weeklyTopics.set(subjects[2], minutes: 120, on: StudyDay.today)

        func run(_ minutesAgo: Double, paused: Bool = false) -> FocusRun {
            let start = now.addingTimeInterval(-minutesAgo * 60)
            return FocusRun(sessionID: UUID(), subjectID: math, plannedSeconds: 2700, startedAt: start,
                            runningSince: paused ? nil : start, accumulated: paused ? minutesAgo * 60 : 0)
        }

        let finished = run(45)
        let pending = PendingRating(sessionID: finished.sessionID, subjectID: math, focusedSeconds: 2700, continuedSlips: 1, completed: true, resumable: finished)
        var jobs: [Job] = [
            Job(name: "popover-topic-choices") {
                AnyView(env.inject(FocusingView(run: run(12.75), showsTopicChoices: true)).frame(width: 320))
            },
            Job(name: "popover-idle", prepare: { engine.debugSet(phase: .idle) }) { AnyView(env.inject(PopoverRootView())) },
            Job(name: "popover-picked", prepare: { env.prefs.lastSessionMinutes = 30; env.prefs.lastBreakMinutes = Preferences.noBreak }) { AnyView(env.inject(PopoverRootView())) },
            Job(name: "popover-focusing", prepare: { engine.debugSet(phase: .focusing(run(12.75))) }) { AnyView(env.inject(PopoverRootView())) },
            Job(name: "popover-paused", prepare: { engine.debugSet(phase: .focusing(run(30, paused: true))) }) { AnyView(env.inject(PopoverRootView())) },
            Job(name: "popover-break", prepare: {
                engine.debugSet(phase: .onBreak(BreakRun(startedAt: now.addingTimeInterval(-150), endsAt: now.addingTimeInterval(450))))
            }) { AnyView(env.inject(PopoverRootView())) },
            Job(name: "popover-undo", prepare: {
                engine.debugSet(phase: .idle, undo: UndoInfo(run: run(18), recorded: true, focusedSeconds: 1080,
                                                            expiresAt: now.addingTimeInterval(60)))
            }) { AnyView(env.inject(PopoverRootView())) },
            Job(name: "rating", prepare: { engine.debugSet(phase: .idle, pendingRating: pending) }) {
                AnyView(RatingView(pending: pending, subjectName: "Math", breakMinutes: 10, engine: engine) { _, _ in })
            },
            Job(name: "break-over") {
                AnyView(BreakOverView(store: env.store, subjectID: math, focusOptions: [20, 30, 45, 50, 60], breakOptions: [5, 10, 15, 20, 30],
                                      minutes: 50, breakMinutes: 10, onStart: { _, _, _ in }, onLater: {}).environment(engine))
            },
            Job(name: "warning") {
                AnyView(WarningView(appName: "WhatsApp", subtitle: "32 min left · Math", onGoBack: {}, onContinue: {}, onPurpose: {}))
            },
            Job(name: "chart-tooltip", size: CGSize(width: 700, height: 300)) {
                let calc = StatsCalculator(calendar: .current, goalSeconds: 3 * 3600)
                let week = calc.interval(.weekOfYear, containing: .now)
                let series = calc.series(in: week, days: calc.dayMap(env.store.snapshots))
                return AnyView(env.inject(DailyBarsChart(series: series, interval: week, selected: .now).padding()))
            },
            Job(name: "month-tooltip", size: CGSize(width: 700, height: 240)) {
                let calc = StatsCalculator(calendar: .current, goalSeconds: 3 * 3600)
                let days = calc.dayMap(env.store.snapshots)
                let year = calc.interval(.year, containing: .now)
                let months = (0..<12).compactMap { Calendar.current.date(byAdding: .month, value: $0, to: year.start) }
                    .map { month in
                        (month: month, seconds: calc.series(in: calc.interval(.month, containing: month), days: days)
                            .map(\.focusSeconds).reduce(0, +))
                    }
                return AnyView(MonthlyChart(months: months, summary: {
                    calc.summary(in: calc.interval(.month, containing: $0), days: days, today: .now)
                }, selected: .now).padding())
            },
            Job(name: "score-expanded", size: CGSize(width: 740, height: 760)) {
                let today = env.store.snapshots
                    .filter { Calendar.current.isDateInToday($0.startedAt) }
                    .sorted { $0.startedAt > $1.startedAt }
                let breakdown = Scoring.dayBreakdown(sessions: today.map(\.scored), slips: 2)!
                return AnyView(ScoreBreakdownView(breakdown: breakdown, sessions: today,
                                                  expanded: Set(ScoreBreakdownView.Part.allCases)).padding())
            },
            Job(name: "popover-goals-ticked", prepare: {
                engine.debugSet(phase: .idle)
                // Ticks only what isn't ticked: prepare runs again before the dark render.
                for habit in env.prefs.habitBook.habits(on: .now).prefix(3) where !env.prefs.habitBook.isDone(habit, on: .now) {
                    env.prefs.habitBook.toggle(habit.id, on: .now)
                }
            }) { AnyView(env.inject(PopoverRootView())) },
            Job(name: "popover-goals-oneoff", prepare: {
                engine.debugSet(phase: .idle)
                var book = HabitBook.starter(on: .now)
                book.addOneOff("Call the dentist", on: .now)
                for habit in book.standing.prefix(3) { book.toggle(habit.id, on: .now) }
                env.prefs.habitBook = book
            }) { AnyView(env.inject(PopoverRootView())) },
            Job(name: "popover-goals-streak", prepare: {
                engine.debugSet(phase: .idle)
                // Three perfect days behind a fourth that's under way.
                let today = StudyDay.today
                guard let first = Calendar.current.date(byAdding: .day, value: -3, to: today) else { return }
                var book = HabitBook.starter(on: first)
                for offset in 1...3 {
                    guard let day = Calendar.current.date(byAdding: .day, value: offset, to: first) else { continue }
                    for habit in book.standing { book.toggle(habit.id, on: day, now: day) }
                }
                for habit in book.standing.prefix(4) { book.toggle(habit.id, on: today) }
                env.prefs.habitBook = book
            }) { AnyView(env.inject(PopoverRootView())) },
            Job(name: "popover-goals-done", prepare: {
                engine.debugSet(phase: .idle)
                for habit in env.prefs.habitBook.standing where !env.prefs.habitBook.isDone(habit, on: .now) {
                    env.prefs.habitBook.toggle(habit.id, on: .now)
                }
            }) { AnyView(env.inject(PopoverRootView())) },
            Job(name: "popover-goals-long", prepare: {
                engine.debugSet(phase: .idle)
                var book = HabitBook.starter(on: .now)
                for name in ["Journal", "Stretch", "Drink water", "Tidy desk"] { book.add(name, on: .now) }
                book.addOneOff("Call the dentist", on: .now)
                env.prefs.habitBook = book
            }) { AnyView(env.inject(PopoverRootView())) },
            Job(name: "popover-goals-none", prepare: {
                engine.debugSet(phase: .idle)
                // No goal applies today.
                var book = HabitBook.starter(on: .now)
                let weekday = Calendar.current.component(.weekday, from: .now)
                for habit in book.standing { book.setWeekdays(Set(Habit.allWeekdays).subtracting([weekday]), for: habit.id, on: .now) }
                env.prefs.habitBook = book
            }) { AnyView(env.inject(PopoverRootView())) },
            Job(name: "stats-goals-empty", size: CGSize(width: 1000, height: 760), prepare: {
                env.prefs.habitBook = HabitBook()
            }) { AnyView(env.inject(StatsView(initialSection: .goals))) },
            Job(name: "goal-colours", size: CGSize(width: 760, height: 900), prepare: {
                let calendar = Calendar.current
                let today = calendar.startOfDay(for: .now)
                guard let first = calendar.date(byAdding: .day, value: -4, to: today) else { return }
                var book = HabitBook.starter(on: first)
                // One for weekdays only, and one for a single day: the grid shows both.
                if let exercise = book.standing.first(where: { $0.name == "Exercise 10 minutes" }) {
                    book.setWeekdays([2, 3, 4, 5, 6], for: exercise.id, on: first)
                }
                if let second = calendar.date(byAdding: .day, value: 2, to: first) { book.addOneOff("Call the dentist", on: second) }
                for (offset, count) in [5, 4, 3, 0].enumerated() {
                    guard let day = calendar.date(byAdding: .day, value: offset, to: first) else { continue }
                    for habit in book.standing.prefix(count) { book.toggle(habit.id, on: day, now: day) }
                }
                env.prefs.habitBook = book
            }) { AnyView(env.inject(StatsView(initialSection: .goals))) },
            Job(name: "records-tall", size: CGSize(width: 980, height: 1300)) {
                AnyView(env.inject(StatsView(initialSection: .records)))
            },
            Job(name: "today-tall", size: CGSize(width: 980, height: 1050)) {
                AnyView(env.inject(StatsView(initialSection: .today)))
            },
            Job(name: "records-goals", size: CGSize(width: 980, height: 800)) {
                AnyView(env.inject(StatsView(initialSection: .records, recordsTab: .goals)))
            },
            Job(name: "year-tall", size: CGSize(width: 980, height: 1250)) {
                AnyView(env.inject(StatsView(initialSection: .year)))
            },
            Job(name: "long-topics", size: CGSize(width: 520, height: 900)) {
                let names = ["Organic Chemistry Revision and Practice", "International Economics Coursework Notes",
                             "Mathematics", "WWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWW", "Academic",
                             "Software Engineering Interview Prep", "Reading", "Thesis Literature Review Chapter Two"]
                let colors: [Color] = [.pink, .blue, .green, .orange, .purple, .red, .teal, .indigo]
                return AnyView(VStack(spacing: 20) {
                    ForEach([2, 5, 8], id: \.self) { count in
                        SubjectBarChart(items: (0..<count).map { (id: UUID(), name: names[$0], color: colors[$0], seconds: Double(9 - $0) * 3600) })
                    }
                }.padding())
            },
            Job(name: "onboarding") { AnyView(env.inject(OnboardingView {})) },
        ]
        for section in StatsSection.allCases {
            jobs.append(Job(name: "stats-\(section.rawValue)", size: CGSize(width: 1000, height: 760)) {
                AnyView(env.inject(StatsView(initialSection: section)))
            })
        }
        for tab in SettingsTab.allCases {
            jobs.append(Job(name: "settings-\(tab.title.lowercased())") { AnyView(env.inject(tab.view.frame(width: 560))) })
        }
        // Last: it adds a goal for today only, which the Goals tab then lists.
        jobs.append(Job(name: "settings-goals-oneoff", prepare: {
            env.prefs.habitBook.addOneOff("Call the dentist", on: .now)
        }) { AnyView(env.inject(SettingsTab.goals.view.frame(width: 560))) })

        // Menu bar icons, on a dark menu-bar-like strip next to a 16-pt reference square.
        let strip = NSImage(size: NSSize(width: 110, height: 24))
        strip.lockFocus()
        NSColor(white: 0.2, alpha: 1).setFill()
        NSRect(x: 0, y: 0, width: 110, height: 24).fill()
        NSColor(white: 0.45, alpha: 1).setFill()
        NSRect(x: 6, y: 4, width: 16, height: 16).frame()
        for (i, image) in [StatusItemController.renderRing(fraction: nil, badge: false),
                           StatusItemController.renderRing(fraction: 0.65, badge: false),
                           StatusItemController.renderRing(fraction: nil, badge: true)].enumerated() {
            let tinted = NSImage(size: image.size, flipped: false) { rect in
                image.draw(in: rect)
                NSColor.white.set()
                rect.fill(using: .sourceAtop)
                return true
            }
            tinted.draw(in: NSRect(x: 32 + CGFloat(i) * 26, y: 3, width: 18, height: 18))
        }
        strip.unlockFocus()
        if let tiff = strip.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) {
            try? rep.representation(using: .png, properties: [:])?.write(to: directory.appending(path: "menubar-icons.png"))
        }

        var queue: [(Job, NSAppearance.Name)] = []
        for job in jobs { for appearance in [NSAppearance.Name.aqua, .darkAqua] { queue.append((job, appearance)) } }
        if let selection = ProcessInfo.processInfo.environment["FOCUS_SNAPSHOT_NAMES"] {
            let names = selection.components(separatedBy: ",")
            queue = queue.filter { names.contains($0.0.name) }
        }
        renderNext(queue[...], into: directory)
    }

    private static func renderNext(_ queue: ArraySlice<(Job, NSAppearance.Name)>, into directory: URL) {
        guard let (job, appearanceName) = queue.first else {
            print("Snapshots written to \(directory.path)")
            exit(0)
        }
        job.prepare()
        let host = NSHostingView(rootView: job.view().background(Color(nsColor: .windowBackgroundColor)))
        let size = job.size ?? host.fittingSize
        let window = NSWindow(contentRect: CGRect(origin: CGPoint(x: -30_000, y: -30_000), size: size),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: appearanceName)
        window.contentView = host
        window.orderFrontRegardless()
        windows.append(window)

        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
            if job.size == nil { window.setContentSize(host.fittingSize) }
            host.layoutSubtreeIfNeeded()
            if let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
                host.cacheDisplay(in: host.bounds, to: rep)
                let suffix = appearanceName == .darkAqua ? "dark" : "light"
                let url = directory.appending(path: "\(job.name)-\(suffix).png")
                try? rep.representation(using: .png, properties: [:])?.write(to: url)
            }
            window.orderOut(nil)
            renderNext(queue.dropFirst(), into: directory)
        }
    }

    /// About five months of realistic, deterministic history.
    private static func seed(_ env: AppEnvironment) -> [UUID] {
        let store = env.store
        let ids = [("Math", SubjectColor.blue), ("English", .green), ("Coding", .purple),
                   ("Physics", .orange), ("Organic Chemistry Revision", .pink)]
            .compactMap { store.addSubject(name: $0.0, color: $0.1)?.id }
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        var seed: UInt64 = 42
        func next(_ n: Int) -> Int {
            seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Int((seed >> 33) % UInt64(n))
        }

        func add(day: Date, hour: Int, minutes: Int, subject: UUID, rating: Int?, slips: Int, completed: Bool = true, pauses: [Double] = []) {
            let start = day.addingTimeInterval(Double(hour * 3600))
            let focused = Double(minutes * 60)
            let id = UUID()
            let slipDrafts = (0..<slips).map { _ in
                SlipDraft(at: start.addingTimeInterval(600), kind: .website, target: "reddit.com", continued: true)
            }
            store.record(FinishedSession(id: id, subjectID: subject, startedAt: start, endedAt: start.addingTimeInterval(focused),
                                         plannedMinutes: completed ? minutes : 45, focusedSeconds: focused,
                                         completed: completed, slips: slipDrafts, pauseOffsets: pauses))
            if let rating { store.setRating(rating, sessionID: id) }
        }

        for offset in stride(from: 150, through: 1, by: -1) {
            guard next(100) > 22, let day = calendar.date(byAdding: .day, value: -offset, to: today) else { continue }
            let count = 1 + next(5) + (offset < 30 ? 1 : 0)
            for i in 0..<count {
                add(day: day, hour: 9 + i * 1 + next(2), minutes: [25, 35, 45, 45][next(4)],
                    subject: ids[next(ids.count - 1)], rating: next(6) == 0 ? nil : 2 + next(4), slips: next(5) == 0 ? 1 : 0)
            }
        }
        add(day: today, hour: 8, minutes: 45, subject: ids[0], rating: 4, slips: 0)
        add(day: today, hour: 9, minutes: 45, subject: ids[2], rating: 5, slips: 1, pauses: [20 * 60])
        add(day: today, hour: 10, minutes: 18, subject: ids[1], rating: 2, slips: 1, completed: false)
        return ids
    }
}
#endif

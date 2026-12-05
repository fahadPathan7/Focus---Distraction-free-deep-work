import Foundation
import Testing
@testable import Focus

@Suite("Scoring")
struct ScoringTests {
    func sessions(_ list: [(Double, Int?)]) -> [ScoredSession] {
        list.map { ScoredSession(seconds: $0.0 * 60, rating: $0.1) }
    }

    @Test func perfectDay() {
        let day = sessions(Array(repeating: (48, 5), count: 5)) // 4h
        #expect(Scoring.dayScore(sessions: day, slips: 0) == 100)
    }

    @Test func longerSessionsScoreHigherForTheSameTime() {
        #expect(Scoring.dayScore(sessions: sessions([(30, 5), (30, 5), (30, 4)]), slips: 0) == 66)
        #expect(Scoring.dayScore(sessions: sessions([(40, 5), (40, 5), (10, 4)]), slips: 0) == 71)
    }

    @Test(arguments: [(0, 10.0), (4, 6.0), (10, 0.0), (11, -3.0), (13, -9.0)])
    func slipPoints(slips: Int, expected: Double) {
        #expect(Scoring.dayBreakdown(sessions: sessions([(45, 5)]), slips: slips)?.distractionPoints == expected)
    }

    @Test func unratedSessionsCountAsThree() {
        #expect(Scoring.dayBreakdown(sessions: sessions([(45, nil)]), slips: 0)?.ratingPoints == 18)
    }

    @Test(arguments: [([Double](), 20.0), ([2400.0], 16.0), ([1200.0], 10.1), ([900.0, 1800.0], 6.7)])
    func pausesLowerDeepFocus(offsets: [Double], expected: Double) {
        let session = SessionSnapshot(id: UUID(), subjectID: nil, startedAt: .now, endedAt: .now, plannedMinutes: 45,
                                      focusedSeconds: 2700, completed: true, rating: 5, continuedSlips: 0,
                                      pauseOffsets: offsets)
        let points = Scoring.dayBreakdown(sessions: [session.scored], slips: 0)?.deepPoints ?? 0
        #expect((points * 10).rounded() / 10 == expected)
    }

    @Test func emptyDayScoresZero() {
        #expect(Scoring.dayScore(sessions: [], slips: 0) == 0)
    }

    @Test func manySlipsNeverGoNegative() {
        #expect(Scoring.dayScore(sessions: sessions([(5, 1)]), slips: 60) == 0)
    }

    @Test func weekdayDefaultsAndSingleDayChangesKeepThePast() {
        let calendar = Calendar.testing
        func day(_ d: Int) -> Date { date(2026, 12, d, calendar: calendar) }
        var history = GoalHistory(minutes: 120)
        // Dec 5 2026 is a Saturday (weekday 7).
        history.setDefault(300, weekday: 7, from: day(5), calendar: calendar)
        #expect(history.minutes(on: day(5), calendar: calendar) == 300)
        #expect(history.minutes(on: day(12), calendar: calendar) == 300)
        #expect(history.minutes(on: date(2026, 11, 28, calendar: calendar), calendar: calendar) == 120)
        #expect(history.minutes(on: day(6), calendar: calendar) == 120)

        history.setTarget(30, on: day(6), calendar: calendar)
        #expect(history.minutes(on: day(6), calendar: calendar) == 30)
        #expect(history.minutes(on: day(13), calendar: calendar) == 120)
        history.setTarget(120, on: day(6), calendar: calendar) // back to the usual
        #expect(!history.isOverridden(day(6), calendar: calendar))
    }

    @Test func readsTheEarlierSingleTargetFormat() throws {
        let old = Data(#"{"entries":{"0000-00-00":120,"2026-12-05":240}}"#.utf8)
        let history = try JSONDecoder().decode(GoalHistory.self, from: old)
        let calendar = Calendar.testing
        #expect(history.minutes(on: date(2026, 12, 1, calendar: calendar), calendar: calendar) == 120)
        #expect(history.minutes(on: date(2026, 12, 7, calendar: calendar), calendar: calendar) == 240)
        let again = try JSONDecoder().decode(GoalHistory.self, from: JSONEncoder().encode(history))
        #expect(again == history)
    }
}

@Suite("Stats & streaks")
struct StatsTests {
    let calendar = Calendar.testing

    func snapshot(_ start: Date, minutes: Double, rating: Int? = nil, slips: Int = 0, subject: UUID? = nil) -> SessionSnapshot {
        SessionSnapshot(id: UUID(), subjectID: subject, startedAt: start,
                        endedAt: start.addingTimeInterval(minutes * 60), plannedMinutes: Int(minutes),
                        focusedSeconds: minutes * 60, completed: true, rating: rating, continuedSlips: slips)
    }

    @Test func sessionCountsForTheDayItStarted() {
        let calc = StatsCalculator(calendar: calendar, goalSeconds: 3600)
        let lateNight = snapshot(date(2026, 12, 1, 23, 40, calendar: calendar), minutes: 45)
        let days = calc.dayMap([lateNight])
        #expect(days[calendar.startOfDay(for: date(2026, 12, 1, calendar: calendar))]?.focusSeconds == 2700)
        #expect(days[calendar.startOfDay(for: date(2026, 12, 2, calendar: calendar))] == nil)
    }

    @Test func seriesFillsEmptyDays() {
        let calc = StatsCalculator(calendar: calendar, goalSeconds: 3600)
        let week = calc.interval(.weekOfYear, containing: date(2026, 12, 2, calendar: calendar))
        let series = calc.series(in: week, days: [:])
        #expect(series.count == 7)
        #expect(calendar.component(.weekday, from: series[0].day) == 2) // Monday first
    }

    @Test func weekSeriesAcrossDaylightSavingChange() {
        let calc = StatsCalculator(calendar: calendar, goalSeconds: 3600)
        // US DST ends Sunday Nov 1, 2026.
        let week = calc.interval(.weekOfYear, containing: date(2026, 10, 28, calendar: calendar))
        #expect(calc.series(in: week, days: [:]).count == 7)
    }

    @Test func periodScoreOnlyCountsDaysUpToToday() {
        let calc = StatsCalculator(calendar: calendar, goalSeconds: 3600)
        let monday = date(2026, 11, 30, 9, calendar: calendar)
        let days = calc.dayMap([snapshot(monday, minutes: 60, rating: 5)])
        let week = calc.interval(.weekOfYear, containing: monday)
        let summary = calc.summary(in: week, days: days, today: monday)
        #expect(summary.score == 70)
        #expect(summary.focusSeconds == 3600)
        #expect(summary.activeDays == 1)
    }

    @Test func periodScoreIgnoresDaysBeforeFirstUse() {
        let calc = StatsCalculator(calendar: calendar, goalSeconds: 3600)
        let firstUse = date(2026, 12, 10, 9, calendar: calendar)
        let days = calc.dayMap([snapshot(firstUse, minutes: 60, rating: 5)])
        let month = calc.interval(.month, containing: firstUse)
        #expect(calc.summary(in: month, days: days, today: firstUse).score == 70)
        // A missed day after starting still counts as zero.
        let nextDay = date(2026, 12, 11, 9, calendar: calendar)
        #expect(calc.summary(in: month, days: days, today: nextDay).score == 35)
    }

    @Test func perDayAveragesDivideByEveryCountedDay() {
        let calc = StatsCalculator(calendar: calendar, goalSeconds: 3600)
        let first = date(2026, 12, 1, 9, calendar: calendar)
        let third = date(2026, 12, 3, 9, calendar: calendar)
        let days = calc.dayMap([snapshot(first, minutes: 60, rating: 5), snapshot(third, minutes: 30, rating: 4)])
        let summary = calc.summary(in: calc.interval(.month, containing: first), days: days, today: third)
        #expect(summary.countedDays == 3)
        #expect(summary.focusSecondsPerDay == 1800) // 90 min over 3 days
        #expect(summary.ratingPerDay == 3) // (5 + 0 + 4) / 3
    }

    @Test func streakCountsConsecutiveGoalDays() {
        let calc = StatsCalculator(calendar: calendar, goalSeconds: 3600)
        let today = date(2026, 12, 5, calendar: calendar)
        var totals: [Date: Double] = [:]
        for offset in 1...3 { // yesterday and the two days before
            let day = calendar.startOfDay(for: calendar.date(byAdding: .day, value: -offset, to: today) ?? today)
            totals[day] = 3600
        }
        // Today not met yet: streak still counts from yesterday.
        #expect(calc.streak(dayTotals: totals, today: today).current == 3)
        totals[calendar.startOfDay(for: today)] = 4000
        #expect(calc.streak(dayTotals: totals, today: today).current == 4)
    }

    @Test func streakBreaksOnAGapAndKeepsBest() {
        let calc = StatsCalculator(calendar: calendar, goalSeconds: 3600)
        let today = date(2026, 12, 10, calendar: calendar)
        var totals: [Date: Double] = [:]
        for day in [1, 2, 3, 4, 5, 8, 9] {
            totals[calendar.startOfDay(for: date(2026, 12, day, calendar: calendar))] = 3600
        }
        totals[calendar.startOfDay(for: date(2026, 12, 6, calendar: calendar))] = 1200 // below goal
        let streak = calc.streak(dayTotals: totals, today: today)
        #expect(streak.current == 2)
        #expect(streak.best == 5)
    }
}

@Suite("Domains & bridge")
struct DomainTests {
    @Test(arguments: [
        ("https://www.Facebook.com/feed?x=1", "facebook.com"),
        ("reddit.com", "reddit.com"),
        ("  m.youtube.com:443  ", "m.youtube.com"),
        ("x.com.", "x.com"),
    ])
    func normalizes(input: String, expected: String) {
        #expect(DomainRules.normalize(input) == expected)
    }

    @Test(arguments: ["", "not a site", "localhost", "exa mple.com"])
    func rejectsJunk(input: String) {
        #expect(DomainRules.normalize(input) == nil)
    }

    @Test func matchesSubdomainsButNotLookalikes() {
        #expect(DomainRules.host("www.facebook.com", matches: "facebook.com"))
        #expect(DomainRules.host("m.facebook.com", matches: "facebook.com"))
        #expect(!DomainRules.host("notfacebook.com", matches: "facebook.com"))
        #expect(!DomainRules.host("facebook.com.evil.io", matches: "facebook.com"))
    }

    @Test func parsesHTTPRequests() throws {
        let raw = "POST /slip HTTP/1.1\r\nHost: 127.0.0.1:47823\r\nContent-Length: 2\r\nOrigin: chrome-extension://abc\r\n\r\n{}"
        let request = try #require(HTTPRequest.parse(Data(raw.utf8)))
        #expect(request.method == "POST")
        #expect(request.path == "/slip")
        #expect(request.body == Data("{}".utf8))
        #expect(request.isAllowed)
    }

    @Test func waitsForTheFullBody() {
        let raw = "POST /slip HTTP/1.1\r\nContent-Length: 10\r\n\r\n{}"
        #expect(HTTPRequest.parse(Data(raw.utf8)) == nil)
    }

    @Test func refusesWebPagesAndRebinding() throws {
        let page = "GET /status HTTP/1.1\r\nHost: 127.0.0.1:47823\r\nOrigin: https://evil.example\r\n\r\n"
        #expect(try #require(HTTPRequest.parse(Data(page.utf8))).isAllowed == false)
        let rebinding = "GET /status HTTP/1.1\r\nHost: evil.example:47823\r\n\r\n"
        #expect(try #require(HTTPRequest.parse(Data(rebinding.utf8))).isAllowed == false)
    }
}

@Suite("Preferences")
struct PreferencesTests {
    @Test(arguments: [(5, 15), (15, 15), (47, 47), (90, 90), (120, 90)])
    func sessionLengthIsClamped(input: Int, expected: Int) {
        #expect(Preferences.clampSession(input) == expected)
    }

    private func withDefaults(_ body: (UserDefaults) throws -> Void) throws {
        let suite = "focus.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        try body(defaults)
    }

    @Test func standardBoxesAndDefaults() throws {
        try withDefaults { defaults in
            let prefs = Preferences(defaults: defaults)
            #expect(prefs.focusPresets == [20, 30, 45, 50, 60])
            #expect(prefs.defaultSessionMinutes == 50)
            #expect(prefs.breakPresets == [5, 10, 15, 20, 30])
            #expect(prefs.defaultBreakMinutes == 10)
            #expect(prefs.lastBreakMinutes == 10)
        }
    }

    @Test func editedBoxesAndDefaultSurviveReload() throws {
        try withDefaults { defaults in
            let prefs = Preferences(defaults: defaults)
            prefs.focusPresets[0] = 25
            prefs.defaultFocusIndex = 0
            prefs.defaultBreakIndex = 2
            prefs.lastSessionMinutes = 30
            let reloaded = Preferences(defaults: defaults)
            #expect(reloaded.focusPresets == [25, 30, 45, 50, 60])
            #expect(reloaded.defaultSessionMinutes == 25)
            #expect(reloaded.defaultBreakMinutes == 15)
        }
    }

    @Test func storedValuesOutsideRangeAreClampedOnLoad() throws {
        try withDefaults { defaults in
            defaults.set(120, forKey: "pref.lastSessionMinutes")
            defaults.set([5, 30, 45, 50, 200], forKey: "pref.focusPresets")
            defaults.set([1, 10, 99], forKey: "pref.breakPresets")
            defaults.set(9, forKey: "pref.defaultFocusIndex") // invalid → standard
            let prefs = Preferences(defaults: defaults)
            #expect(prefs.lastSessionMinutes == 90)
            #expect(prefs.focusPresets == [15, 30, 45, 50, 90])
            #expect(prefs.breakPresets == [5, 10, 30, 20, 30]) // three saved boxes gain 20 and 30
            #expect(prefs.defaultSessionMinutes == 50)
        }
    }

    @Test func olderSingleDefaultsPickTheMatchingBox() throws {
        try withDefaults { defaults in
            defaults.set(30, forKey: "pref.defaultSessionMinutes")
            defaults.set(15, forKey: "pref.breakMinutes")
            let prefs = Preferences(defaults: defaults)
            #expect(prefs.defaultSessionMinutes == 30)
            #expect(prefs.defaultBreakMinutes == 15)
        }
    }

    @Test func noBreakChoiceSurvivesReload() throws {
        try withDefaults { defaults in
            Preferences(defaults: defaults).lastBreakMinutes = Preferences.noBreak
            #expect(Preferences(defaults: defaults).lastBreakMinutes == Preferences.noBreak)
        }
    }

    @Test func menuShowsEachLengthOnceInOrder() {
        #expect(Preferences.menuOptions([20, 30, 45, 50, 60]) == [20, 30, 45, 50, 60])
        #expect(Preferences.menuOptions([60, 30, 30, 45, 20]) == [20, 30, 45, 60])
    }

    @Test(arguments: [(50, 5, 55), (50, -5, 45), (47, 5, 50), (47, -5, 45), (88, 2, 90),
                      (90, 5, 90), (15, -5, 15), (17, -5, 15)])
    func stepsSnapToFives(value: Int, delta: Int, expected: Int) {
        #expect(Preferences.stepped(value, by: delta, in: Preferences.sessionRange) == expected)
    }

    @Test func breakSnapsWithinItsRange() {
        #expect(Preferences.stepped(10, by: -5, in: Preferences.breakRange) == 5)
        #expect(Preferences.stepped(5, by: -5, in: Preferences.breakRange) == 5)
        #expect(Preferences.stepped(7, by: 5, in: Preferences.breakRange) == 10)
    }
}

@Suite("Formatting")
struct FormattingTests {
    @Test func timer() {
        #expect(Fmt.timer(2700) == "45:00")
        #expect(Fmt.timer(0.2) == "00:01")
        #expect(Fmt.timer(0) == "00:00")
        #expect(Fmt.timer(3723) == "1:02:03")
    }

    @Test func duration() {
        #expect(Fmt.duration(7800) == "2h 10m")
        #expect(Fmt.duration(2700) == "45m")
        #expect(Fmt.duration(10800) == "3h")
    }

    @Test func spoken() {
        #expect(Fmt.spoken(1934) == "32 minutes 14 seconds")
    }
}

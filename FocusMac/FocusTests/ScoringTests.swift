import AppKit
import Foundation
import SwiftUI
import Testing
@testable import Focus

@Suite("Scoring")
struct ScoringTests {
    func sessions(_ list: [(Double, Int?)]) -> [ScoredSession] {
        list.map { ScoredSession(seconds: $0.0 * 60, rating: $0.1) }
    }

    @Test func fixedDurationAndDepthCurves() {
        for (minutes, points) in [(0.0,0.0),(15,3.5),(30,7),(60,14),(90,20),(120,26),(135,28.5),
                                  (150,31),(180,36),(210,40),(240,44),(270,47),(300,50),(360,50)] {
            #expect(Scoring.durationPoints(minutes * 60) == points)
        }
        for (minutes, points) in [(0.0,0.0),(5,2),(10,5),(15,8),(20,11),(21,11.6),(25,14),
                                  (30,16),(40,19),(45,20),(90,20)] {
            #expect(Scoring.stretchPoints(minutes * 60) == points)
        }
    }

    @Test func qualityScalesOnlyOnceAndCapsAtTwoHours() throws {
        for (minutes, expected) in [(20.0,11.5),(30,18.5),(60,39),(120,76),(240,94),(300,100),(360,100)] {
            let day = try #require(Scoring.dayBreakdown(sessions: sessions([(minutes,5)]), slips: 0))
            #expect(day.total == expected)
            #expect(day.multiplier == min(minutes / 120, 1))
        }
        #expect(Scoring.dayScore(sessions: sessions([(30,5),(30,5)]), slips: 0) == 37)
        #expect(Scoring.dayScore(sessions: sessions([(20,5),(20,5),(20,5)]), slips: 0) == 34.5)
    }

    @Test func completionAndQualityWeightActualMinutes() throws {
        let partial = ScoredSession(seconds: 900, rating: 1, plannedSeconds: 1800)
        let extended = ScoredSession(seconds: 2700, rating: 5, plannedSeconds: 2700)
        let result = try #require(Scoring.dayBreakdown(sessions: [partial, extended], slips: 0))
        #expect(result.completionPoints == 4)
        #expect(result.ratingPoints == 11.25)
        #expect(result.deepPoints == 17)
        #expect(result.total == 35.13)
        #expect(Scoring.dayBreakdown(sessions: [partial], slips: 0)?.ratingPoints == 0)
    }

    @Test func targetChangesProgressButNeverScore() throws {
        let cal = Calendar.testing
        let a = date(2026,12,7,10,calendar: cal)
        let b = date(2026,12,8,10,calendar: cal)
        var targets = GoalHistory(minutes: 120)
        targets.setTarget(60, on: b, calendar: cal)
        let calc = StatsCalculator(calendar: cal, goalSeconds: 7200, goalHistory: targets)
        let rows = [a,b].map { start in
            SessionSnapshot(id: UUID(), subjectID: nil, startedAt: start, endedAt: start.addingTimeInterval(3600),
                            plannedMinutes: 60, focusedSeconds: 3600, completed: true, rating: 5, continuedSlips: 0)
        }
        let days = calc.dayMap(rows)
        let first = try #require(days[cal.startOfDay(for: a)])
        let second = try #require(days[cal.startOfDay(for: b)])
        #expect(!first.goalMet && second.goalMet)
        #expect(first.score == 39 && second.score == first.score)
    }

    @Test func slipPointsUseRateAndStayBounded() {
        let hour = sessions([(60,5)])
        #expect(Scoring.dayBreakdown(sessions: hour, slips: 1)?.distractionPoints == 5)
        #expect(Scoring.dayBreakdown(sessions: hour + hour, slips: 2)?.distractionPoints == 5)
        #expect(Scoring.dayBreakdown(sessions: hour, slips: 50)!.distractionPoints > 0)
    }

    @Test func unratedSessionsCountAsThree() {
        #expect(Scoring.dayBreakdown(sessions: sessions([(60, nil)]), slips: 0)?.ratingPoints == 7.5)
    }

    @Test func pausesLowerContinuity() {
        let split = ScoredSession(seconds: 2700, rating: 5, stretches: [1350,1350], plannedSeconds: 2700)
        #expect(split.continuity == 0.5)
        #expect(Scoring.dayBreakdown(sessions: [split,split], slips: 0)?.deepPoints == 12.5)
    }

    @Test func emptyDayScoresZero() {
        #expect(Scoring.dayScore(sessions: [], slips: 0) == 0)
    }

    @Test func manySlipsNeverGoNegative() {
        #expect(Scoring.dayScore(sessions: sessions([(5, 1)]), slips: 60) >= 0)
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
        #expect(summary.score == 39)
        #expect(summary.focusSeconds == 3600)
        #expect(summary.activeDays == 1)
    }

    @Test func periodScoreIgnoresDaysBeforeFirstUse() {
        let calc = StatsCalculator(calendar: calendar, goalSeconds: 3600)
        let firstUse = date(2026, 12, 10, 9, calendar: calendar)
        let days = calc.dayMap([snapshot(firstUse, minutes: 60, rating: 5)])
        let month = calc.interval(.month, containing: firstUse)
        #expect(calc.summary(in: month, days: days, today: firstUse).score == 39)
        // A missed day after starting still counts as zero.
        let nextDay = date(2026, 12, 11, 9, calendar: calendar)
        #expect(calc.summary(in: month, days: days, today: nextDay).score == 19.5)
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

    // MARK: Handling requests

    private let token = "secret"
    private static let offline = BridgeStatus(inSession: false, active: false, distractingSites: [], continuedTargets: [])

    private func request(_ text: String) throws -> HTTPRequest { try #require(HTTPRequest.parse(Data(text.utf8))) }

    @Test func bridgeAnswersTheExtensionWithItsToken() throws {
        let status = BridgeStatus(inSession: true, active: true, remainingSeconds: 600, subject: "Math",
                                  distractingSites: ["reddit.com"], continuedTargets: [])
        let get = try request("GET /status HTTP/1.1\r\nHost: 127.0.0.1:47823\r\nX-Focus-Token: secret\r\n\r\n")
        let answer = Bridge.answer(to: get, token: token, status: { status }, record: { _ in
            Issue.record("A status read records nothing")
        })
        #expect(answer.status == 200 && answer.isContact)
        #expect(try JSONDecoder().decode(BridgeStatus.self, from: answer.body) == status)
    }

    @Test func bridgeRefusesEverythingElse() throws {
        for text in [
            // Another extension, or a tool, without the token.
            "GET /status HTTP/1.1\r\nHost: 127.0.0.1:47823\r\nOrigin: chrome-extension://other\r\n\r\n",
            // A guess.
            "GET /status HTTP/1.1\r\nHost: 127.0.0.1:47823\r\nX-Focus-Token: guessed\r\n\r\n",
            // A web page that got hold of the token.
            "GET /status HTTP/1.1\r\nHost: 127.0.0.1:47823\r\nOrigin: https://evil.example\r\nX-Focus-Token: secret\r\n\r\n",
            // DNS rebinding.
            "GET /status HTTP/1.0\r\nHost: evil.example:47823\r\nX-Focus-Token: secret\r\n\r\n",
        ] {
            let answer = Bridge.answer(to: try request(text), token: token, status: { Self.offline }, record: { _ in })
            #expect(answer.status == 403 && !answer.isContact)
        }
        // With no token of its own, the bridge lets nobody through rather than everybody.
        let bare = try request("GET /status HTTP/1.0\r\nHost: 127.0.0.1:47823\r\n\r\n")
        #expect(Bridge.answer(to: bare, token: "", status: { Self.offline }, record: { _ in }).status == 403)
    }

    /// Posts `json` as the extension would, and says what came back and what was recorded.
    private func post(_ json: String, token headerToken: String = "secret") throws -> (BridgeAnswer, [BridgeSlip]) {
        var recorded: [BridgeSlip] = []
        let request = try self.request("POST /slip HTTP/1.1\r\nHost: 127.0.0.1:47823\r\nX-Focus-Token: \(headerToken)"
            + "\r\nContent-Length: \(json.utf8.count)\r\n\r\n\(json)")
        let answer = Bridge.answer(to: request, token: token, status: { Self.offline }, record: { recorded.append($0) })
        return (answer, recorded)
    }

    @Test func bridgeRecordsOnlyRealSlips() throws {
        let slip = try post(#"{"kind":"website","target":"reddit.com","continued":true}"#)
        #expect(slip.0.status == 204 && slip.0.isContact)
        #expect(slip.1 == [BridgeSlip(kind: .website, target: "reddit.com", continued: true)])

        // Apps are the Mac app's own to warn about, a long target can't be a domain, and junk isn't a slip.
        let tooLong = String(repeating: "a", count: 250) + ".com"
        for json in [#"{"kind":"app","target":"com.hnc.Discord","continued":true}"#,
                     #"{"kind":"website","target":"\#(tooLong)","continued":true}"#,
                     #"{"kind":"telegram","target":"x.com","continued":true}"#,
                     "not json"] {
            let answer = try post(json)
            #expect(answer.0.status == 400 && answer.0.isContact && answer.1.isEmpty)
        }
        // Without the token a slip is refused outright, not recorded.
        #expect(try post(#"{"kind":"website","target":"reddit.com","continued":true}"#, token: "wrong").1.isEmpty)
    }

    @Test func bridgeHasNoOtherPaths() throws {
        let get = try request("GET /slips HTTP/1.1\r\nHost: 127.0.0.1:47823\r\nX-Focus-Token: secret\r\n\r\n")
        let answer = Bridge.answer(to: get, token: token, status: { Self.offline }, record: { _ in })
        #expect(answer.status == 404 && answer.isContact)
    }

    @Test func installedCopyGetsItsTokenAsAScript() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        try ExtensionInstaller.writeToken(#"abc"def"#, to: folder)

        let text = try String(contentsOf: folder.appending(path: ExtensionInstaller.tokenFile), encoding: .utf8)
        #expect(text == "globalThis.FocusToken = \"abc\\\"def\";\n")
    }
}

@Suite("Shortcuts")
struct ShortcutTests {
    private func key(_ characters: String, code: UInt16, _ flags: NSEvent.ModifierFlags) -> NSEvent? {
        NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0,
                         context: nil, characters: characters, charactersIgnoringModifiers: characters,
                         isARepeat: false, keyCode: code)
    }

    @Test func aShortcutNeedsTwoModifiers() throws {
        // Each of these is a key other apps rely on, and a hotkey takes it over everywhere.
        #expect(HotKeyCenter.combo(from: try #require(key("q", code: 12, .command))) == nil)
        #expect(HotKeyCenter.combo(from: try #require(key("f", code: 3, .option))) == nil)
        #expect(HotKeyCenter.combo(from: try #require(key("c", code: 8, .control))) == nil)
        #expect(HotKeyCenter.combo(from: try #require(key("f", code: 3, []))) == nil)
    }

    @Test func twoModifiersMakeAShortcut() throws {
        #expect(HotKeyCenter.combo(from: try #require(key("f", code: 3, [.command, .option]))) == .standard)
        let withShift = HotKeyCenter.combo(from: try #require(key("c", code: 8, [.control, .shift, .command])))
        #expect(withShift?.display == "⌃⇧⌘C")
    }
}

@Suite("Popover")
struct PopoverTests {
    /// The menu keeps its views when it closes, so a goal half added in it resets itself on this.
    @Test func closingIsAnnounced() {
        nonisolated final class Flag: @unchecked Sendable { var posted = false }
        let flag = Flag()
        let token = NotificationCenter.default.addObserver(forName: .popoverDidClose, object: nil, queue: nil) { _ in
            flag.posted = true
        }
        defer { NotificationCenter.default.removeObserver(token) }

        PopoverController(rootView: EmptyView(), clock: PopoverClock()).popoverDidClose(Notification(name: NSPopover.didCloseNotification))

        #expect(flag.posted)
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

    @Test func standardBoxesAndFirstPicks() throws {
        try withDefaults { defaults in
            let prefs = Preferences(defaults: defaults)
            #expect(prefs.focusPresets == [20, 30, 45, 50, 60])
            #expect(prefs.breakPresets == [5, 10, 15, 20, 30])
            #expect(prefs.lastSessionMinutes == 50 && !prefs.lastLengthIsCustom)
            #expect(prefs.lastBreakMinutes == 10)
        }
    }

    @Test func editedBoxesAndPicksSurviveReload() throws {
        try withDefaults { defaults in
            let prefs = Preferences(defaults: defaults)
            prefs.focusPresets[0] = 25
            prefs.lastSessionMinutes = 35
            prefs.lastLengthIsCustom = true
            prefs.lastBreakMinutes = 15
            prefs.goalsExpanded = false
            let reloaded = Preferences(defaults: defaults)
            #expect(reloaded.focusPresets == [25, 30, 45, 50, 60])
            #expect(reloaded.lastSessionMinutes == 35 && reloaded.lastLengthIsCustom)
            #expect(reloaded.lastBreakMinutes == 15)
            #expect(!reloaded.goalsExpanded)
        }
    }

    @Test func storedValuesOutsideRangeAreClampedOnLoad() throws {
        try withDefaults { defaults in
            defaults.set(120, forKey: "pref.lastSessionMinutes")
            defaults.set([5, 30, 45, 50, 200], forKey: "pref.focusPresets")
            defaults.set([1, 10, 99], forKey: "pref.breakPresets")
            let prefs = Preferences(defaults: defaults)
            #expect(prefs.lastSessionMinutes == 90)
            #expect(prefs.focusPresets == [15, 30, 45, 50, 90])
            #expect(prefs.breakPresets == [5, 10, 30, 20, 30]) // three saved boxes gain 20 and 30
        }
    }

    @Test func editedBoxSelectsTheNearestLength() {
        #expect(Preferences.nearest(45, in: [20, 30, 40, 50, 60]) == 40)
        #expect(Preferences.nearest(30, in: [20, 30, 45]) == 30)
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

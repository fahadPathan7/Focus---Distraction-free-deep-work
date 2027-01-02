# AGENTS.md

Guidance for AI coding agents working on **Focus** — a personal, local-only **macOS 26+** study timer and progress tracker paired with a Chromium (Edge / Chrome) Manifest V3 extension.

---

## 1. Core Principles
- **macOS-only, zero dependencies:** Native Swift 6 + SwiftUI + AppKit (`NSStatusItem`, `NSPopover`, `NSPanel`, `SwiftData`, `Swift Charts`, `AVAudioEngine`, `NWListener`, `UserNotifications`, `ServiceManagement`, Carbon hotkey). Do not add third-party packages.
- **Calm, native, kind:** No red guilt banners, no hard blocking, no cloud/accounts. All data stays locally on the Mac (`~/Library/Application Support/Focus/` and `UserDefaults`).
- **Keep `readme.md` user-facing:** `readme.md` is a concise end-user guide only. Keep architecture and engineering notes here.

---

## 2. Repository Layout

```
Focus/
├── FocusMac/
│   ├── project.yml                  # XcodeGen spec (source of truth for Focus.xcodeproj)
│   ├── Focus/
│   │   ├── App/                     # Entry point, AppEnvironment (composition root),
│   │   │                            # StatusItemController, PopoverController, FloatingPanel,
│   │   │                            # WindowCoordinator, SystemServices, SnapshotRunner
│   │   ├── Bridge/                  # LocalServer (127.0.0.1:47823 HTTP bridge + token auth)
│   │   ├── DesignSystem/            # Tokens (Spacing, Radius, Motion, SubjectColor, Fmt) & Components
│   │   ├── Distraction/             # AppWatcher (NSWorkspace + WarningView), IdleMonitor (10+ min away)
│   │   ├── Engine/                  # SessionEngine, EngineTypes, Alerts (notifications/chimes),
│   │   │                            # AmbientSoundPlayer (AVAudioEngine: Brown Noise, Soft Rain, 40 Hz Gamma)
│   │   ├── Features/
│   │   │   ├── MenuBar/             # PopoverRootView, IdleView, SessionViews, DailyGoalsList
│   │   │   ├── Onboarding/          # 3-step welcome flow
│   │   │   ├── Rating/              # RatingPanel, BreakCountdownPanel, BreakOverPanel
│   │   │   ├── Settings/            # SettingsView, GoalSettingsView
│   │   │   └── Stats/               # StatsView, StatsModel, StatsSections, StatsCharts,
│   │   │                            # GoalsStatsView, RecordsView, InsightsView,
│   │   │                            # ScoreBreakdownView, WeeklyTopicCard
│   │   ├── Models/                  # Models (SwiftData FocusSchemaV1..V5), HistoryStore,
│   │   │                            # Preferences, Habits, AutoBackup / StoreRestore
│   │   ├── Scoring/                 # Scoring (0–100 day score, GoalHistory, streaks, DomainRules),
│   │   │                            # StudyInsights (weekly targets, hourly quality, distraction report)
│   │   └── Resources/               # AppIcon asset catalog, bundled focus-end/break-end WAV chimes
│   └── FocusTests/                  # Swift Testing suites (in-memory store + FakeClock)
├── extension/                       # Edge / Chrome MV3 extension (bundled into Focus.app)
│   ├── background.js                # 127.0.0.1:47823 client, 3s cache, request dedup, tab return
│   ├── token.js                     # Empty in repo; filled with per-install token when synced
│   ├── shared/                      # domain.js, messaging.js, overlay.js (closed Shadow DOM)
│   ├── warn.js                      # Distracting website soft-warning script
│   ├── youtube.js / youtube.css     # YouTube Study Mode
│   └── popup.html / popup.js        # Toolbar status popup
├── extension-tests/                 # Node `node:test` suites for domain, warn, background
├── scripts/
│   ├── install.sh                   # Release build + install to /Applications/Focus.app + launch
│   ├── make_icons.swift             # Regenerates app + extension icons
│   └── make_sounds.py               # Regenerates chime WAV files
├── docs/images/                     # Clean sample screenshots referenced by readme.md
└── Installers/
    └── Focus-macOS-1.0.0.dmg        # Ready-to-share macOS disk image
```

---

## 3. Architecture & Key Invariants

### Concurrency & Safety
- `project.yml` enables **Swift 6**, `SWIFT_DEFAULT_ACTOR_ISOLATION: MainActor`, and `SWIFT_STRICT_CONCURRENCY: complete`.
- Pure value types, scoring/habit logic, and schema enums must be explicitly `nonisolated` + `Sendable` so they work off the main actor and in tests.
- Real-time audio rendering (`AmbientSoundPlayer`) runs on a non-main audio thread: keep render-thread state in a `nonisolated` `@unchecked Sendable` type protected by `os_unfair_lock`, and build `AVAudioSourceNode` in a `nonisolated static` helper.
- Never use force unwraps (`!`), `try!`, or `fatalError` in app code. Log errors with `Log` (`os.Logger`) and fail gracefully.

### State Machine (`SessionEngine`)
- `SessionEngine` is the single source of truth for session state (`idle → focusing ⇄ paused → onBreak → idle`, plus `pendingRating`, `undo`, and `lastCompletedBreak`). Views only render it.
- All timing is date-derived (`endsAt - now`), never tick-counted, so sleep/wake and App Nap stay accurate.
- Inject `AppClock`, `SessionRecorder`, `EngineNotifying`, and `EngineStateStoring` so engine transitions remain 100% deterministic in tests.
- Key rules:
  - Sessions stopped before **5 minutes** aren't saved; stopped sessions get a **5-second Undo** window.
  - Pauses of **≥ 60 seconds** record a pause offset (breaking deep-focus stretches).
  - Focus extensions: `+5 / +10 / +15 min` within 60s of natural completion (capped at **15m** total).
  - Break extensions: `+5 / +10 min` during a break or on **Break's Over** (capped at **10m** total per break cycle).
  - **Study day resets at 4:00 AM** (`StudyDay.of(_:)`): sessions, targets, scores, streaks, and daily goals follow this boundary.

### Persistence & Migrations (`Models.swift`, `HistoryStore.swift`, `AutoBackup.swift`)
- SwiftData uses `VersionedSchema` + `FocusMigrationPlan` (currently **`FocusSchemaV5`**).
- **Never edit a released schema version (`V1`–`V5`) in place.** For any schema change, add `FocusSchemaV6`, append a migration stage, update the `typealias`es, and add a migration test in `HistoryStoreTests.swift`.
- User settings, daily goals (`HabitBook`), weekday targets (`GoalHistory`), and weekly topic targets (`WeeklyTargets`) live in `UserDefaults` (`Preferences`) and are backed up weekly alongside `Focus.store` via `AutoBackup`.

### Floating Panels & Multi-Display Support
- Use `FloatingPanel` / `FloatingPanelGroup` (non-activating `NSPanel`) so panels appear across all connected displays without stealing keyboard focus until hovered/clicked.
- Keep `RatingView` `1`–`5` shortcuts disabled while its text field (`Where did you leave off?`) has focus so typing numbers in notes doesn't accidentally submit a rating.

### Browser Extension & Local Bridge (`LocalServer.swift`, `extension/`)
- Bridge listens strictly on `http://127.0.0.1:47823`, enforcing loopback `Host`, extension-only `Origin`, and per-install `X-Focus-Token`.
- Domain matching logic in `Scoring.swift` (`DomainRules`) must stay in sync with `extension/shared/domain.js`.
- Warning card styling in `extension/shared/overlay.js` (closed Shadow DOM) should stay visually aligned with `WarningView` in `AppWatcher.swift`.
- Never commit a real token into `extension/token.js` (it must stay `globalThis.FocusToken = "";`).

---

## 4. Build, Test & Release Workflows

### Regenerate Xcode Project (required after adding/removing `.swift` files)
```bash
cd FocusMac && xcodegen generate
```

### Run Unit Tests
```bash
# Swift Testing suite (FocusMac)
cd FocusMac && xcodebuild -project Focus.xcodeproj -scheme Focus \
  -destination 'platform=macOS' -derivedDataPath build/DerivedData test

# Browser extension tests
node --test extension-tests/*.test.js
```

### Build & Install to `/Applications/Focus.app`
```bash
./scripts/install.sh
```
*(Wait before running `./scripts/install.sh` if the user might be in an active study session unless they asked to install.)*

### Refresh the Distributable macOS DMG (`Installers/Focus-macOS-1.0.0.dmg`)
```bash
rm -rf /tmp/focus-dmg-staging && mkdir -p /tmp/focus-dmg-staging \
  && cp -R /Applications/Focus.app /tmp/focus-dmg-staging/Focus.app \
  && ln -s /Applications /tmp/focus-dmg-staging/Applications \
  && rm -f Installers/Focus-macOS-1.0.0.dmg \
  && hdiutil create -volname "Focus" -srcfolder /tmp/focus-dmg-staging -ov -format UDZO Installers/Focus-macOS-1.0.0.dmg \
  && rm -rf /tmp/focus-dmg-staging
```

### Render Debug Visual Snapshots (uses isolated in-memory data)
```bash
FocusMac/build/DerivedData/Build/Products/Debug/Focus.app/Contents/MacOS/Focus --snapshots ~/Desktop/focus-snapshots
```

---

## 5. Privacy & Hygiene Rules
- Never commit personal study data, `Focus.store`, `.csv` exports, or personal desktop screenshots (use sample data only for `docs/images/`).
- Tests must always use `Persistence.makeContainer(inMemory: true)` and a temporary `UserDefaults(suiteName:)` cleaned up via `defer { removePersistentDomain(forName:) }`.
- Keep changes focused and minimal; verify all Swift and extension tests pass before finishing.

# Focus

A personal macOS menu bar app for focused study sessions (e.g. 45 min focus / 10 min break), with gentle distraction warnings, a YouTube "study mode", and daily, weekly, monthly and yearly progress tracking.

Personal use only. All data stays on this Mac.

**Quality bar:** it should feel like an app Apple made: calm, fast, polished, and reliable enough to trust with every study session.

---

## 1. What we are building

Two pieces that work together:

| Piece | Tech | Job |
|---|---|---|
| **Focus.app** (main) | Swift 6 + SwiftUI, **macOS 26+** | Menu bar timer, sessions, topics, ratings, stats, app-distraction warnings, local data |
| **Focus Edge extension** | Chromium Manifest V3 (works in Microsoft Edge and Chrome) | YouTube study mode, website-distraction warnings, reports slips to Focus.app |

They talk over a tiny local HTTP server that Focus.app runs on `127.0.0.1` (localhost only, never exposed to the network).

### Tech choices
- **AppKit `NSStatusItem` + `NSPopover`** for the menu bar item and popover; **`NSWindow` / `NSPanel`** hosting SwiftUI views for Stats, Settings, onboarding and floating panels (so the app stays out of the Dock except while a window is open).
- **Observation (`@Observable`)** for state; one `SessionEngine` is the single source of truth.
- **SwiftData** with a versioned schema (`VersionedSchema` + migration plan from day one).
- **Swift Charts** for charts; the heatmap is a custom SwiftUI grid.
- **UserNotifications** for session-end and break-end alerts.
- **NSWorkspace notifications** to detect a distracting Mac app coming to the front.
- **Network framework (`NWListener`)** for the localhost bridge.
- **ServiceManagement (`SMAppService`)** for "Launch at login".
- **Dependencies:** none. The global hotkey uses Carbon's `RegisterEventHotKey` directly.
- App sandbox **off** (personal app, not for the App Store).

---

## 2. Requirements (decided)

### Sessions
- When starting, the user **picks the length and the break** each time from rows of buttons in the popover: **Length** shows the five focus boxes (shortest first, duplicates once) + **Custom** (**15–90 min**); **Break** shows the five break boxes + **None** (for your last session: no break starts and no "Break's over" panel appears). **The popover remembers your last pick** (topic, length, custom length and break) as soon as you click it. Starting from a break defaults to the length and break you just used.
- **Settings → General → Lengths:** five editable focus boxes (initially **20 / 30 / 45 / 50 / 60**) and five break boxes (initially **5 / 10 / 15 / 20 / 30**, range **5–30**). Their ▲/▼ move them in **5-minute steps**, landing on multiples of 5 (47 → 50 → 55). There is no default box. The custom-length stepper uses the same steps.
- The user **picks a topic** from their own editable list before starting. The last topic is preselected, and the Start button shows the selected topic.
- Choose a topic from the menu on the running timer to correct it immediately. Sessions with previously saved topic segments still show those segments.
- **Stopping early is allowed freely** (one click, no confirmation). A 5-second **"Session stopped · Undo"** toast protects against misclicks. The session is saved as **incomplete**. Sessions stopped before 5 minutes of focus aren't saved.
- Pause/resume is available. Paused time is not counted as focus time. A pause of **1 minute or more** (including time the app was closed mid-session) breaks the unbroken stretch and can lower deep focus points.

### Breaks
- **Gentle reminder**: notification + soft chime when a focus session ends and when the break ends, plus a floating panel each time (notifications are easy to miss):
  - Session end → the rating panel, headed "Session complete · your 10-min break has started".
  - Break end → a "Break's over" panel with a **Next topic** picker and **Length** and **Break after** buttons (preselected to what you just used), **Start Focus** (Return) and **Not Now** (Esc). It stays until you choose; it stacks below an unanswered rating panel and closes by itself if you start a session another way.
- The user starts the next session themselves. "Skip break" is available.

### Session intentions and extensions
- Choose **Add intention** before starting, including from the break and break-end panels. The optional 30-character note appears during focus and in the session list. A new session starts with a blank intention.
- During the first 60 seconds after natural completion, choose **+5**, **+10** or **+15 min** in the rating panel. The total extension allowance is 15 minutes. Rating, skipping, starting another session or stopping manually closes the offer.
- Continuing cancels the break, excludes the time spent deciding and keeps the original session, topic history, intention, pauses and responses. The full original break starts after the extended session ends.

### After each session
- A small panel asks for a **focus rating 1–5**. One click or key (1–5). Esc skips (rating left empty).
- Also asked after a session stopped early, once the 5-second undo window has passed.

### Distractions: soft warning (no hard blocking)
- **Distracting Mac apps** (user-editable list, e.g. WhatsApp, Discord, Messages, Telegram): when one comes to the front during a focus session (or is already in front when a session starts or resumes), a calm floating panel appears: *"You're in a focus session · 32 min left"* with **Go back** (default), **I need this** and **Continue anyway**. Continue records a **slip**. **I need this** is for when you have a real reason (a PDF you need, say): it lets you through and is **not** a slip. Today's session list notes it ("1 needed for study"). Go back returns to the previous app.
- **Distracting websites** (user-editable list, e.g. facebook.com, instagram.com, x.com, reddit.com): the Edge extension shows the same panel on the page. Continue records a slip; I need this doesn't. **Go back** switches to the tab you were on before (never to an earlier page in the same tab, which could be one more warning, hundreds of times); with no such tab it opens a new one and leaves the site's tab as it was. Matches the domain and all its subdomains.
- After you choose **Continue anyway** or **I need this** for an app or site, it won't warn again that session, so you are never nagged in a loop. (If you chose Go back, it reminds you again next time.)
- Outside focus sessions nothing is warned or recorded.

### YouTube study mode (Edge extension)
Only during a focus session:
- Watching a video (opened by link or search) **works normally**.
- **Hidden:** home feed, Shorts (shelf and `/shorts` pages), sidebar recommendations, end-screen suggestions, autoplay-next, comments.
- The YouTube home page shows a calm placeholder: *"Study mode · search for what you need."*
- Opening `/shorts/...` shows the soft-warning panel (Continue = slip).
- Outside sessions YouTube looks normal.

### Daily goal
- A goal in **hours per day** (default 3 h), editable anytime.
- The menu bar popover shows a **progress ring** for today.

### Scoring ("how good am I doing")
**Day score (0–100)** uses the same fixed scale for every study day. It is calculated from saved sessions, including earlier history. Daily and weekly targets only affect progress tracking.

| Part | Points | Rule |
|---|---:|---|
| Focus duration | 50 | Successive hours earn 14, 12, 10, 8 and 6 points. Partial hours earn proportional credit. Time beyond five hours adds no duration points. |
| Deep focus | 20 | Uninterrupted stretches of 0, 5, 10, 15, 20, 25, 30, 40 and 45 minutes earn 0, 2, 5, 8, 11, 14, 16, 19 and 20 points respectively. Interpolate between levels, cap at 20 and average by stretch duration. |
| Rating | 15 | Subtract 1 from the minute-weighted rating and multiply by 3.75. Unrated minutes use 3/5. |
| Distraction-free | 10 | 10 divided by one plus slips per focused hour |
| Completion | 5 | 5 times total focus divided by total planned time across saved sessions, including extensions and early stops, capped at 5 |

- Add the last four rows for the quality subtotal. Multiply it by the fraction of two focused hours reached, up to 100%. Add duration points and round only the final score.
- The total is kept within 0–100. A day without sessions scores 0.
- **Week, month and year score** = average of the day scores. Days with no sessions count as 0, except days before you first used the app.
- Focus time includes incomplete sessions (time actually spent focusing).
- A **study day resets at 4 AM**: a session belongs to the study day it **started** in, so one begun at 11:45 PM or 1 AM counts for the evening's day. Targets, scores and streaks follow it. Weeks start on the **system locale's first weekday**.

### Daily target
- A **flag** (met / not met), separate from the score.
- Settings → General has a default for **each weekday** (30 min – 12 h, 30-minute steps). Today's target can be changed on its own from the menu bar popover or the Today tab.
- Each day keeps its own target: changing a weekday default applies from today and never rewrites past days.
- Hovering a day in Week, Month or Year shows its target, focus time, score and average rating.
- **Streak:** consecutive days whose target was met. Today doesn't break it until the day is over.
- **History colours:** green = target met, red = studied but not met, grey = no study.

### Daily goals
- A checklist of things to do every day, separate from the focus score. Starts with: slept before 1 AM last night, woke up before 8 AM, exercise 10 minutes, pray at least once, meditate 10 minutes, study at least 1h. **You tick every goal yourself**; goals never read focus time. Ticking takes one click; unticking takes two (the row asks "Click again to untick" for 3 seconds).
- Tick them in the menu bar popover (shown when no session is running; the list folds away and stays folded or open until you change it). More than six goals: the list scrolls, and the footer stays in reach.
- Sleep is ticked the morning after and counts for the day you tick it.
- A day's goals **close at 4 AM**, like the study day: past days are final and read-only. Adding, renaming or removing a goal applies from today only.
- **Goals by weekday:** each goal has seven day chips in Settings → Goals, in the system's week order. A goal applies only on its ticked days; new goals start with every day on, and one always stays on. Changing the days applies from today, and earlier days keep their own.
- **A goal for today only:** the `+` in the popover's Daily goals header opens a field ("A goal for today only"; Return or the + adds, Esc or the ✕ closes without adding). It counts for today alone and sits after the standing goals under **ONLY THIS DAY**, in the popover and in Stats → Goals, each with an **×** in its row that takes it off again the same day; afterwards it stays on that day's record. Settings → Goals lists today's with remove buttons too.
- A day's percentage is done ÷ goals that applied that day. A day with no goals is left out of averages, perfect weeks and streaks, and gets no reminder.
- **Streak:** the Daily goals header shows a badge for the days in a row with every goal ticked. Today doesn't break it until it's over; rest days and days without goals are skipped. When the last goal is ticked the header says **All done**, with the same one-time glow the target ring gets.
- Settings → Goals: add, rename, pick the days, reorder and remove. Adding or removing never changes earlier days.
- **Goals are measured only in percentages** (the number of goals can differ between days). A week, month or year is the average of its days' percentages. No per-goal statistics, so renaming a goal never mixes two meanings.
- Stats → Goals: today, this week, the month's average with its number of perfect (100%) days, the year's average, and a month calendar (click a day to see it; green = 100%, orange = more than half, red = half or fewer on a closed day, grey = today below that or untracked; "–" on a day with no goals). With no goals at all it shows a short note and a button to Settings → Goals.
- One evening reminder (default 10 PM, can be changed or turned off), only if something is unticked.
- Stored in the app's settings (UserDefaults); "Reset all data" clears the ticks. The weekly backup keeps a copy (§5, Automatic backups) and Settings → Data exports them as CSV.

### Weekly targets and insights
- Set optional weekly targets under **Settings → Topics** in 30-minute steps. Step down to None to disable a target. Changes apply from the current study week onward. Weekly targets do not change the day score. Hover over a topic before starting to see saved progress.
- **Stats → Week** shows weekly topic progress. Each topic contributes up to its own target to the progress total. The summary compares the current week with saved sessions through the same local time last week. Earlier weeks use full weeks.
- **Stats → Insights** covers 7, 30 or 90 study days or all history. Sessions split at local hour boundaries. Exact pause lengths are stored for new sessions. Legacy sessions with unknown pause lengths use estimates. Recommendations need 60 focused minutes across two dates with at least 30 minutes from two or more rated sessions.
- Hourly scores use a separate 10-point scale. Each hour earns up to 4 points for minute-weighted rating, 2 for continuity, 1 for the share of minutes in completed sessions, 1 divided by one plus slips per hour, and 2 for average time in that hour per active date (full credit at 45 minutes).
- The distraction report groups recorded responses by app or site. A slip means Continue anyway. Repeat visits after an allowance are not tracked. Rates use total focused hours. The weekly chart includes empty weeks and clips each week to the selected date range.

### Stats window
- A fixed **980 × 700** window (like Settings, not resizable); longer pages scroll.
- **Rest days:** the Today page has a **Rest day** switch for the current day only (past days stay as they were). A rest day is left out of targets met, score and rating averages, goal percentages and perfect-day counts; streaks (focus and goals) skip over it instead of breaking, and it shows grey in charts and calendars.
- **Today:** click a session’s topic to correct it. The page also shows a ring with focus time vs that day's target and a met / not met flag; beside it, day score, average rating, slips, pauses (1 minute or longer), longest unbroken stretch and session count; each session with its pauses and slips; and the score breakdown, where clicking a row shows its calculation.
- **Cards (week, month, year):** focus time, targets met, score, average rating.
- **Week, Month and Year summary:** focus time sits in a large tinted panel (with the daily average and the change from the period before), beside four cards in two rows. Week and Month: targets met, average score (of the days), average rating, total slips; the panel says "Total focus time". Year: targets met, average score, average rating, best streak.
- **Week and month charts:** focus hours per day, coloured by target, with each day's target marked; time per topic. The average rating is shown in the cards and in each day's hover details.
- **Focus per month (Year tab):** hovering a month shows per-day averages (focus time, score, rating: sum of the days ÷ number of days, from first use up to today, days off counting as zero) and targets met.
- **Time per topic:** a bar chart on Today, Week, Month and Year (each topic's time, with the total) and, for all time, on Records → Focus. There is no separate Topics page.
- **Yearly heatmap:** GitHub-style grid, coloured by target; darker = more focus time.
- **Records and reports:** two tabs, **Focus** and **Goals**, each with its own cards and two tables: "this week vs last week" and "this month vs last month". Focus: best day, best week, longest and current target streak. Daily goals: perfect days, perfect weeks (every day that had goals at 100%), longest and current streak of 100% days. The tables cover focus (time, targets, score, sessions, slips, top topic, plus a daily average in the month table) and goals (average percentage, perfect days).

### Data
- Local only (SwiftData store in Application Support). No account, no cloud.
- Settings: topics, distracting apps, distracting websites, focus and break length boxes, per-weekday targets, daily goals, sounds, launch at login, global shortcut.
- Exports (Settings → Data): **Export Sessions CSV…** and **Export Goals CSV…**, one row per day with goals (date, done, total, percent, the goals ticked, the ones missed).

---

## 3. Design system ("native and calm")

### Principles
1. **Calm.** Nothing shouts. No red alerts, no guilt language, no badges begging for attention.
2. **Glanceable.** The menu bar answers "how long is left?" in a quarter of a second.
3. **One step to start.** Open the popover, press Return: the session starts with the last topic and length.
4. **Native.** Standard macOS controls, materials, fonts and behaviors. If macOS has a built-in way, use it.
5. **Kind.** Incomplete sessions and low scores are shown neutrally. The app encourages; it never scolds.

### Visual language
- **Materials:** use the system Liquid Glass and materials of macOS 26 (standard controls adopt them automatically; use `.glassEffect` and materials for custom surfaces). Never paint flat opaque backgrounds over them.
- **Light and dark mode:** both fully supported and checked. Only semantic colors (`.primary`, `.secondary`, `Color(nsColor: .windowBackgroundColor)`, …). No hard-coded black or white.
- **Colors:**
  - Focus state = **system accent color** (follows the user's macOS setting).
  - Break state = **system green**.
  - Paused = `.secondary`.
  - Warnings = **system orange**, used softly (an icon tint, never a full red background).
  - Topics pick from a **curated palette of 8 colors** (blue, indigo, purple, pink, orange, yellow, green, teal), using the system versions so they adapt to light and dark mode.
- **Typography:** SF Pro (system font) everywhere.
  - Timer: **SF Pro Rounded**, `.monospacedDigit()` so digits never jitter. About 56 pt in the popover.
  - Use the system text styles (`.largeTitle`, `.title2`, `.headline`, `.body`, `.callout`, `.caption`); no random sizes.
- **Spacing:** 4-pt grid; use 4 / 8 / 12 / 16 / 24 / 32 only.
- **Shapes:** rounded rectangles with continuous corners (`RoundedRectangle(cornerRadius:style: .continuous)`); 10 pt for cards, 6 pt for chips.
- **Icons:** SF Symbols only, matching the weight of nearby text.
- **Motion:** short and soft, 0.2–0.35 s with spring or ease-in-out curves.
  - The timer uses `.contentTransition(.numericText())`.
  - Progress rings animate smoothly.
  - State changes (idle → focus → break) cross-fade.
  - Honor **Reduce Motion** (fades only) and **Reduce Transparency** (solid backgrounds).
- **Sound:** two soft, distinct chimes (focus ended / break ended), quiet by default, with an on/off toggle. Never use the system alert sound.
- **Copy tone:** short, warm, plain. Examples: "Nice work. 45 minutes of Math." · "Break's over. Ready when you are." · "Stopped early: 18 min still counts."

### App icon
Simple and calm: a soft rounded ring (partly filled) on a gradient using the accent color, following the macOS 26 icon style (light, dark and tinted variants via Icon Composer).

---

## 4. Screens

### 4.1 Menu bar item
| State | Shows |
|---|---|
| Idle | Small ring symbol only |
| Focus | Ring that fills as time passes + `32:14` (monospaced) |
| Paused | Pause symbol + `32:14` dimmed |
| Break | `cup.and.saucer` symbol + `07:42` in green |
| Waiting for rating | Small dot badge on the ring |

The width stays stable (monospaced digits), so nothing jumps in the menu bar.

### 4.2 Popover (320 pt wide, glass)
**Idle**
- Topic chips (color dot + name); a `+` chip adds a topic inline.
- Length buttons (the five editable focus boxes + **Custom**, 15–90 min) and Break buttons (the five break boxes + **None**).
- A large, prominent **Start Focus** button showing the topic (Return key).
- Today row: small target ring + "2h 10m of 3h target" + streak badge + today-only target stepper.
- Daily goals header: "DAILY GOALS" with a chevron (folds the list), the goals streak badge, the percentage or "All done", and a `+` that adds a goal for today only. While that field is open the `+` steps aside for two icon buttons: ✕ to cancel, + to add.
- Foldable Daily goals checklist (shown when no session is running): standing goals first, then **ONLY THIS DAY**, each with an × to remove it.
- Footer: Stats · Settings · Quit (icons with tooltips).

**Focusing**
- A topic button with a color dot and chevron at the top.
- Big timer with a thin circular progress ring around it.
- Buttons: **Pause** (Space) · **Stop** (⌘.).
- Today's goal ring (small) at the bottom.

**Break**
- "Break · 07:42" in green, with one rotating gentle suggestion ("Stand up and stretch", "Drink some water", "Look at something far away").
- **Next topic** picker, a Start button showing that topic, and **Skip Break**.

**After daily goal is reached:** a one-time soft glow on the goal ring and the line "Daily goal reached." No confetti, no popups.

### 4.3 Rating panel
- A small floating glass panel near the top-center of the screen, appearing with a soft fade.
- Title: "How focused were you?" Subtitle: "45 min · Math · 1 slip".
- Five large, evenly spaced options: 1 Scattered · 2 · 3 Okay · 4 · 5 Deep focus. Hover highlights; keys 1–5 select.
- "Skip" (Esc) in small secondary text.

### 4.4 Soft-warning panel (Mac apps)
- A non-activating floating panel (`NSPanel`), centered, glass background.
- Orange `hourglass` symbol, title "You're in a focus session", subtitle "32 min left · Math".
- Buttons: **Go back** (default, Return) on top; **I need this** and **Continue anyway** below it.
- It fades in, and auto-dismisses if the user switches back on their own.

### 4.5 Stats window (fixed 980 × 700; longer pages scroll)
- **Sidebar** (`NavigationSplitView`): Today · Week · Month · Year | Goals | Records · Insights (lines separate the three groups).
- **Toolbar:** period title ("Dec 1 – 7, 2026") with ‹ › arrows and a "Today" button.
- **Summary cards:** see §2 for each section's layout; deltas vs the previous period show "▲ 12%" in green or "▼ 5%" in secondary (never red).
- **Charts (Swift Charts):**
  - Focus hours per day, colored by target (green met, red not met, blue while the day is still in progress, grey for a rest day), with rounded bar tops.
  - Each day's target as a short line.
  - Hover shows a tooltip (date, target, focus time, score, rating, topics).
- **Year heatmap:** 53 columns × 7 rows of rounded squares, coloured by target status (green met, red not met, blue in progress, grey rest) in 4 intensity steps by focus hours, month labels on top, weekday labels on the side, today outlined. Hover details appear above the grid and in cell tooltips.
- **Records:** cards for best day, best week, and longest/current streak (Focus and Goals tabs), plus the weekly and monthly reports.
- **Empty states:** a friendly SF Symbol + one line ("No sessions yet this week. Your first one starts from the menu bar.").
- Charts must look good with 1 day of data and with 5 years of data.

### 4.6 Settings (toolbar tabs, animated per-tab height)
- **General:** per-weekday daily targets (30 min – 12 h, 30-min steps), five editable focus lengths and five break lengths (5-min steps), sounds toggle, launch at login, global shortcut (default ⌥⌘F; requires at least two of ⌘, ⌥ and ⌃).
- **Goals:** add, rename, reorder and remove daily goals; seven weekday chips per goal pick the days it applies on. Goals added from the menu for today are listed under **Only this day**, with their own remove buttons. Plus evening reminder time and toggle.
- **Topics:** reorderable list, color picker (the 8 curated colors), rename, archive (archived topics keep their history).
- **Distractions:**
  - Apps list with real app icons; "Add app…" lists running and installed apps.
  - Websites list (domain text field with validation) and "Restore Default Sites".
  - Extension connection status ("Edge extension: Connected") and "Show Extension Folder".
- **Data:** session count, "Show in Finder", "Export Sessions CSV…", "Export Goals CSV…", weekly backups status and folder link, and "Reset All Data…" (needs typing RESET to confirm).

### 4.7 First-run welcome (small window, skippable, 3 steps)
1. "Set your daily goal": stepper, default 3 h.
2. "What are you studying?": add 1–5 topics.
3. "Optional: catch distractions": pick apps, add sites, a link to the extension install steps.

Then: "You're ready. Start from the menu bar ↑" with a pointer arrow to the menu bar icon.

### 4.8 Edge extension UI
- **Warning overlay:** centered card on a blurred, dimmed page backdrop. It uses the same wording, structure and rounded style as the Mac panel and the system font stack (`-apple-system, BlinkMacSystemFont, …`). It follows the light/dark preference and lives in a Shadow DOM, so websites can't break its styling.
- **Toolbar popup:** status only: "Focus session · Math · 32 min left" / "Not in a session" / "Focus app isn't running".
- **Icon:** the same ring style as the app; filled while a session is active.

### 4.9 Keyboard
| Where | Key | Action |
|---|---|---|
| Anywhere | ⌥⌘F (configurable) | Open popover |
| Popover, idle | Return | Start focus |
| Popover, adding a goal for today | Return / Esc | Add / Cancel |
| Popover, focusing | Space / ⌘. | Pause/resume / Stop |
| Rating panel | 1–5 / Esc | Rate / Skip |
| Break's over panel | Return / Esc | Start Focus / Not Now |
| Warning panel | Return | Go back |
| Stats | ⌘1…⌘6, ←/→ | Switch section, previous/next period |

A floating panel (rating, break's over, warning) never takes the keyboard by itself, even though a rating panel reads 1–5: one appears while you may be typing elsewhere. Moving the pointer onto a panel, or clicking it, hands it the keyboard, and its keys work from then on.

### 4.10 Accessibility
- Every control has a clear VoiceOver label. The timer reads as "32 minutes 14 seconds left".
- Text contrast ≥ 4.5:1 in light and dark mode.
- Color is never the only signal (heatmap and charts have tooltips and labels; topics show their names).
- Everything works with the keyboard alone.
- Reduce Motion and Reduce Transparency are honored.

---

## 5. Quality standards

### Architecture
- **`SessionEngine`** is a state machine: `idle → focusing ⇄ paused → awaitingRating → onBreak → idle`. It is the only place where session state changes. Views just render it.
- **`Scoring`** and **`Streaks`** are pure functions with no UI or database code, so they are fully unit-testable.
- The engine takes an injected **clock** (`Clock` protocol), so tests can simulate time, sleep and midnight.
- Swift 6 strict concurrency; UI types are `@MainActor`.
- No force unwraps (`!`), no `try!`, no `fatalError` in app code. Errors are logged with `os.Logger` and handled gracefully.
- Small files and small views: when a view grows past ~150 lines, split it into subviews.

### Correctness
- **Timer accuracy:** remaining time is computed from `endsAt - now`, never by counting ticks. It stays correct through Mac sleep, app nap and CPU load.
- **Sleep and wake:** wall-clock time keeps running while the Mac sleeps (you may be reading on paper). If the session ended during sleep, completion fires on wake.
- **Crash, quit or shutdown recovery:** the active session is persisted on every state change, every 15 s, and when the app quits (shutting down included). On relaunch: "You had a session in progress (Math, 23 min). Resume / Save as incomplete." If Focus was closed for more than 30 minutes, **Save as incomplete** is the default and the message says how long it was closed. A stale "session complete" reminder from before is cancelled.
- **Automatic backups:** once a week at launch, after the history database opens cleanly, it is copied to `Application Support/Focus/Backups/auto-<date>/`, together with a `settings.json` holding the daily goals (list, days and ticks) and the targets; the newest four are kept. Copies made by hand are never touched. If the database ever fails to open, Focus offers to restore the newest weekly copy; the file it replaces is kept under `Backups/replaced-<date>/`. The copy's goals and targets are put back as well, but only where this Mac has none yet: they live outside the database, so goals that are still here are newer than any copy and stay as they are. Nothing leaves the Mac.
- **Extension updates:** once the Edge extension has been set up, the app refreshes its copy (and per-install bridge token in `token.js`) at every launch, so after an update you only reload the extension in `edge://extensions`. Pages that were already open keep the script they loaded with, so refresh them afterwards.
- **Dates:** correct across midnight, daylight-saving changes, time-zone changes, and the locale's first weekday.
- **Notifications:** scheduled when a session starts (so they fire even if the app is busy) and cancelled on pause, stop or skip.

### Performance
- About 0% CPU while idle. While running, the UI updates once per second, and only while visible.
- Memory under ~80 MB.
- The stats window opens in under 200 ms with 5 years of data (~10,000 sessions); aggregates are computed off the main thread.
- Every visible page polls `/status` every 5 s, whatever the site: a page opened before the app was running, or before its site was listed, has to notice a session later. The background worker answers from a 3 s cache and shares the request in flight, so the app gets at most one request per 3 s however many tabs are open. Hidden tabs don't poll.

### Testing
- **Unit tests (Swift Testing):**
  - SessionEngine transitions (start, pause, stop, undo, break, skip, sleep/wake, recovery).
  - Scoring formulas and edge cases.
  - Streaks (today not yet met, gaps, DST).
  - Day and week bucketing, backups and restore, bridge authentication and shortcuts.
  - Daily goals: weekday schedules (applies only on its days, changes apply from today), goals for one day only, days without goals skipped by averages, streaks and reminders, the goals CSV export, and what a restored copy brings back.
- **Visual snapshots (`--snapshots`):** debug runner renders every screen in light and dark mode with sample data (including long topic names) to PNGs without touching real data.
- **Extension tests:** domain matching (`www.`, subdomains, look-alikes such as `notfacebook.com` must *not* match), page polling (noticing a session started after load, even with the app closed or its site unlisted), and the background worker (request deduplication, caching, token header, Go back tab switching).

### Definition of done (every phase)
- [ ] Builds with **zero warnings**.
- [ ] All tests pass.
- [ ] Checked in light and dark mode, and with Reduce Motion and Reduce Transparency.
- [ ] Basic VoiceOver pass on the new screens.
- [ ] Manual checklist (below) passes for the features in the phase.
- [ ] Used for real study for at least 2 days before the next phase.

### Manual QA checklist
- Start, pause, resume, stop, and Undo; the stats reflect each correctly.
- Close the lid mid-session, open it after the end time: completion and rating appear.
- Quit the app mid-session, relaunch: the recovery prompt appears.
- A session started before 4 AM counts toward the previous day.
- Open WhatsApp mid-session: the panel appears once. "Go back" works; "Continue" logs one slip.
- YouTube in a session: video plays, feed/Shorts/recs/comments are hidden; after the session everything is back.
- A distracting site in a session: the overlay appears. With Focus.app not running: nothing happens.
- The menu bar width doesn't jump while the timer runs.
- Tick a weekday chip off in Settings → Goals: the goal leaves today's list (if it isn't ticked) and past days don't change.
- Add a goal for today from the popover's `+`: it appears under ONLY THIS DAY and counts today only. The ✕, Esc, or closing the menu, abandons the field; the × on its row removes it.
- Tick the last goal: the header says "All done" and glows once.
- Export both CSVs from Settings → Data and open them in a spreadsheet.

---

## 6. Data model

Topics are called "subject" in the code, the stored data and the bridge.

```
Subject      id, name, colorName, sortIndex, isArchived, createdAt
Session      id, subject → Subject, startedAt, endedAt,
             plannedMinutes, focusedSeconds (excludes pauses),
             completed (Bool), rating (Int? 1–5), pauseData (JSON offsets of long pauses), slips → [Slip]
Slip         id, session → Session, at, kindRaw (app | website | youtubeShorts; a `needed.` prefix
             marks "I need this"), target (bundle id or domain), continued (Bool)
```
Settings live in the app's UserDefaults, not the store: session lengths, per-weekday targets (with dated changes and rest days), the daily goals and their ticks (each goal with the weekdays it applies on, dated from the day that changed; or the one day it is for), distracting apps and sites, the bridge token, and the active session state for crash recovery.
Only slips where the user chose **Continue** count toward scores. "Go back" is stored but not penalized. "I need this" is stored as a note (`kindRaw` begins `needed.`, `continued` false), never counted as a slip; the session also remembers not to warn about that app or site again.

---

## 7. Local bridge (Focus.app ↔ Edge extension)

Focus.app listens on `http://127.0.0.1:47823` (localhost only; it rejects non-loopback `Host` headers, web page `Origin` headers, and requests without the per-install `X-Focus-Token` header written into the installed extension's `token.js`).

| Method | Path | Body / Response |
|---|---|---|
| GET | `/status` | `{ "inSession": true, "active": true, "remainingSeconds": 1920, "subject": "Math", "distractingSites": ["facebook.com", …], "continuedTargets": ["facebook.com"] }` |
| POST | `/slip` | `{ "kind": "website" \| "youtubeShorts", "target": "facebook.com", "continued": true }`; add `"purpose": true` (with `continued: false`) for "I need this", which records no slip |

- Every visible page polls `/status` every 5 s, and again when its tab becomes visible.
- If Focus.app isn't running, the extension does nothing (YouTube looks normal).

---

## 8. Project structure

```
Focus/
├── readme.md                     ← this spec
├── scripts/
│   ├── install.sh                ← build Release + install to /Applications
│   ├── make_icons.swift          ← draws the app + extension icons
│   └── make_sounds.py            ← synthesizes the two chimes
├── extension/                    ← Edge/Chrome extension (Manifest V3), bundled into the app
│   ├── manifest.json
│   ├── background.js             ← talks to the app on 127.0.0.1:47823 (with the token from token.js)
│   ├── token.js                  ← bridge token; empty in the bundle, filled in the installed copy
│   ├── shared/                   ← domain matching, messaging, overlay (Shadow DOM)
│   ├── youtube.js / youtube.css  ← study mode
│   ├── warn.js                   ← website reminders
│   ├── popup.html / popup.js     ← toolbar status
│   └── icons/
├── extension-tests/              ← node tests for domain matching, page polling and the background worker
└── FocusApp/
    ├── project.yml               ← XcodeGen spec (generates Focus.xcodeproj)
    ├── Focus/
    │   ├── App/                  ← entry point, composition root, menu bar item, popover,
    │   │                           windows, floating panels, hotkey, launch at login,
    │   │                           SnapshotRunner (debug only)
    │   ├── DesignSystem/         ← tokens (spacing, colors, type, formatting) + components
    │   ├── Models/               ← SwiftData schema (versioned), HistoryStore, Preferences
    │   ├── Engine/               ← SessionEngine state machine, types, notifications, chimes
    │   ├── Scoring/              ← scores, streaks, day/period aggregation, domain rules (pure)
    │   ├── Features/             ← MenuBar, Rating, Stats, Settings, Onboarding
    │   ├── Distraction/          ← AppWatcher + warning panel
    │   ├── Bridge/               ← LocalServer (localhost HTTP for the extension)
    │   └── Resources/            ← asset catalog (app icon), sounds
    └── FocusTests/               ← Swift Testing: engine, scoring, streaks, dates, bridge
```

---

## 9. Build status

All four phases are built: core timer, stats, app distraction warnings, Edge extension.
CSV exports are included too (Settings → Data): sessions and daily goals.

*Later, optional:* Safari extension, widgets.

---

## 10. How to run

### Install and use
```
./scripts/install.sh
```
This builds a Release version, copies it to **/Applications/Focus.app**, and opens it. Focus appears in the menu bar. The first launch shows a short welcome.

Run the same command again after changing the code.

### Install the Edge extension
1. Click the menu bar icon → **Settings** (⌘,) → **Distractions** → **Show Extension Folder**.
2. In Edge, open `edge://extensions`, turn on **Developer mode**, click **Load unpacked**, then press **⇧⌘G**, paste (the button already copied the path: `~/Library/Application Support/Focus/Edge Extension`), press Return and click **Select**. The Library folder is hidden, so browsing to it by hand doesn't work.
3. Settings → Distractions now shows "Edge extension: Connected".

### Develop
- Open `FocusApp/Focus.xcodeproj` in Xcode and press ⌘R (Debug build), or ⌘U for tests.
- After adding or removing files, regenerate the project: `cd FocusApp && xcodegen generate`.
- Tests from the terminal:
  `xcodebuild -project FocusApp/Focus.xcodeproj -scheme Focus -destination 'platform=macOS' test`
- Extension tests: `node --test extension-tests/*.test.js`
- Render every screen with sample data (light + dark) to PNGs, without touching real data:
  `FocusApp/build/DerivedData/Build/Products/Debug/Focus.app/Contents/MacOS/Focus --snapshots ~/Desktop/focus-snapshots`
- Regenerate assets: `swift scripts/make_icons.swift`, `python3 scripts/make_sounds.py`.

### Requirements
- macOS 26 or later, Xcode 26 or later, [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`).
- Your data lives in `~/Library/Application Support/Focus/`.

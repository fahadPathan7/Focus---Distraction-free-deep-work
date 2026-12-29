# Focus for Windows

Windows port of the **Focus** study timer, distraction-warning, daily-goals, and analytics app, built with **Electron + React + TypeScript**. It shares the exact same Edge/Chrome Manifest V3 extension (`../extension/`) and local HTTP bridge (`127.0.0.1:47823`) as the macOS version.

## Features (100% parity with macOS Focus)
- **System tray + Popover**: dynamic progress ring icon, hover tooltip, global shortcut (`Alt+Shift+F` by default, configurable), one-step Start Focus, length & break presets + custom stepper, session intentions, pause/resume, stop with 5-second Undo toast, crash/quit recovery.
- **Floating Panels**: non-focus-stealing always-on-top **Rating panel** (`1–5` keys, `Esc` skip, `+5m / +10m / +15m` extensions within 60s), **Break's Over panel**, and **Distraction Warning panel** (**Go Back**, **I Need This**, **Continue Anyway**).
- **Windows App Watcher**: monitors the foreground Windows app during active focus sessions via Win32 `GetForegroundWindow` and returns focus to your previous window on **Go Back**.
- **Edge / Chrome Extension**: automatically synced to `%APPDATA%\Focus\Extension` with a per-install `X-Focus-Token` in `token.js` for YouTube Study Mode and website soft warnings.
- **Daily Goals (Habits)**: weekday schedules, one-off "Only this day" goals, 2-click untick confirmation, linked focus presets, streaks, evening reminder notification, and Goals CSV export.
- **Stats & Insights (980×700)**: Today (with Rest day switch, topic correction, clickable score formula breakdown), Week (with weekly topic targets & previous-week-to-date delta), Month, Year (53×7 heatmap), Goals calendar, Records (Focus & Goals tables), and Insights (10-point hourly focus quality & distraction report).
- **Local Data & Weekly Backups**: stored locally in `%APPDATA%\Focus`, automatic weekly backups (keeps newest 4) with safe restore, plus Sessions & Goals CSV exports.

## Development & Testing

```bash
cd FocusWindows
npm install
npm test          # Run unit tests (Vitest)
npm run typecheck # Type-check main + renderer
npm run build     # Build main (tsc) + renderer (Vite)
npm start         # Run locally with Electron
```

## Packaging for Windows (.exe Installer & Portable)

You can package the Windows x64 installer (`.exe` via NSIS) and portable `.exe` from Windows (or macOS/Linux):

```bash
cd FocusWindows
npm run package:win
```

Output artifacts are written to `FocusWindows/release/`.

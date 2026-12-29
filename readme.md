# Focus

A calm, local-only study timer and progress tracker for **macOS** and **Windows**, paired with a Microsoft Edge / Chrome extension. All data stays privately on your device — no accounts, no cloud.

### Key Features
- **Menu bar / System tray timer** — pick a topic, length, optional intention, and break in one click.
- **Gentle distraction warnings** — soft reminders (never hard blocks) when opening distracting apps or websites during a session, with **Go Back**, **I Need This**, and **Continue Anyway**.
- **YouTube Study Mode** — hides the home feed, Shorts, recommendations, autoplay, and comments while you focus, while keeping direct videos and search working normally.
- **Session ratings & extensions** — rate your focus (1–5) after each session, or extend by `+5`, `+10`, or `+15` minutes right after finishing.
- **Daily goals checklist** — track daily habits with weekday schedules, one-off goals for today, streaks, and an optional evening reminder.
- **Progress, scoring & insights** — daily 0–100 focus score, per-weekday targets, rest days, weekly topic goals, yearly heatmap, best focus hours, distraction reports, and CSV exports.

---

## Walkthrough

### 1. Start a Session, Daily Goals & Active Timer
Open Focus from the menu bar (macOS) or system tray (Windows) — or press your global shortcut (`⌥⌘F` on Mac, `Alt+Shift+F` on Windows). Pick a topic, focus length, break, optional intention, and press **Return** to start. Track today's target ring and tick off your **Daily Goals** right inside the popover. During a session, switch topics on the fly, pause (`Space`), or stop early (with a 5-second **Undo** toast).

<table>
  <tr>
    <td align="center" valign="top">
      <img src="docs/images/popover-idle.png" width="270" alt="Focus Popover and Daily Goals" /><br />
      <sub><b>Ready to Focus & Daily Goals</b></sub>
    </td>
    <td align="center" valign="top">
      <img src="docs/images/popover-focusing.png" width="270" alt="Active Focus Timer" /><br />
      <sub><b>Active Focus Timer</b></sub>
    </td>
  </tr>
</table>

### 2. Ratings, Breaks & Soft Distraction Warnings
- **Session Complete:** Rate your focus (`1`–`5` or `Esc` to skip), or extend by `+5m`, `+10m`, or `+15m` within the first 60 seconds.
- **Break's Over:** Reminds you when your break ends with your last topic, length, and break preselected.
- **Distraction Warning:** Calm reminder when opening a distracting app or website — choose **Go Back**, **I Need This** (for study, not a slip), or **Continue Anyway** (logs one slip, no repeat nags).

<table>
  <tr>
    <td align="center" valign="top">
      <img src="docs/images/rating.png" width="250" alt="Session Rating Panel" /><br />
      <sub><b>Rating & Extensions</b></sub>
    </td>
    <td align="center" valign="top">
      <img src="docs/images/break-over.png" width="250" alt="Break's Over Panel" /><br />
      <sub><b>Break's Over</b></sub>
    </td>
    <td align="center" valign="top">
      <img src="docs/images/warning.png" width="250" alt="Distraction Warning Panel" /><br />
      <sub><b>Soft Distraction Warning</b></sub>
    </td>
  </tr>
</table>

### 3. Today's Summary & Day Score
Review today's focus ring, day score (0–100) with expandable formula breakdown, session list (click any topic to correct it), and a **Rest day** switch that pauses streaks and averages without breaking them.

<img src="docs/images/stats-today.png" width="720" alt="Today Statistics" />

### 4. Weekly, Monthly & Yearly Progress
Track focus hours against your daily targets, compare against the previous period, follow weekly topic goals, and view your full-year study heatmap and personal records.

<img src="docs/images/stats-week.png" width="720" alt="Weekly Statistics" />

### 5. Study Insights & Distraction Report
Discover your best focus hours on a 10-point quality scale and see which apps or websites cause the most slips over 7, 30, 90 days, or all time.

<img src="docs/images/stats-insights.png" width="720" alt="Study Insights" />

### 6. Settings & Customization
Customize per-weekday targets, focus and break length buttons, topics with weekly goals, distracting apps and websites, daily goals, sounds, startup launch, global shortcut, and CSV exports.

<img src="docs/images/settings-topics.png" width="520" alt="Settings" />

---

## Install & Setup

Download the setup file for your platform from the [`Installers/`](Installers/) folder. Both installers already bundle the Edge / Chrome extension inside them.

### macOS
1. Download and open [`Installers/Focus-macOS-1.0.0.dmg`](Installers/Focus-macOS-1.0.0.dmg).
2. Drag **Focus.app** into your **Applications** folder.
3. Open **Focus** from Applications — its ring icon will appear in your **menu bar**.

### Windows
1. Download and double-click [`Installers/Focus-Windows-Setup-1.0.0.exe`](Installers/Focus-Windows-Setup-1.0.0.exe) and complete the setup wizard.
   *(If Windows SmartScreen appears, click **More info → Run anyway**.)*
2. Launch **Focus** from the Start Menu — its ring icon will appear in your **system tray** (bottom-right taskbar).
3. *(Optional)* Open **Settings → General** and enable **Launch at Windows startup**.

### Edge / Chrome Extension (Both macOS & Windows)
1. Open **Focus → Settings → Distractions** and click **Show Extension Folder**.
2. In Microsoft Edge (or Google Chrome), go to `edge://extensions` (or `chrome://extensions`).
3. Turn on **Developer mode**, click **Load unpacked**, and select the folder that opened.
4. Return to **Settings → Distractions** — it should now show **Connected**.

---

## Run from Source

### macOS
Requires macOS 26+, Xcode 26+, and [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`).

```bash
./scripts/install.sh
```
This builds a Release version, installs it to `/Applications/Focus.app`, and launches it.

To run from Xcode instead, open `FocusMac/Focus.xcodeproj` and press `⌘R`.

### Windows
Requires [Node.js](https://nodejs.org/) (v18+).

```powershell
cd FocusWindows
npm install
npm start
```

To rebuild the Windows installer `.exe` into `FocusWindows/release/`:
```powershell
cd FocusWindows
npm run package:win
```

import {
  app,
  BrowserWindow,
  dialog,
  globalShortcut,
  ipcMain,
  Menu,
  nativeImage,
  Notification,
  powerMonitor,
  screen,
  shell,
  Tray,
} from 'electron';
import fs from 'fs';
import path from 'path';
import {
  AppStatePayload,
  BreakOverPayload,
  DistractingApp,
  GoalFocusPreset,
  SubjectColor,
  TopicTimelineData,
  WarningPayload,
} from '../shared/types';
import {
  DEFAULT_SITES,
  NO_BREAK,
  clampRange,
  SESSION_RANGE,
  BREAK_RANGE,
} from '../shared/preferences';
import {
  normalizeDomain,
  setDateTarget,
  setRestDay,
  setWeekdayTarget,
} from '../shared/scoring';
import {
  addHabit,
  addOneOffHabit,
  clearHabitTicks,
  completeLinkedGoal,
  exportHabitsCSV,
  habitProgressOn,
  habitReminderDates,
  habitsOnDate,
  moveHabit,
  removeHabit,
  renameHabit,
  setHabitFocusPreset,
  setHabitWeekdays,
  toggleHabit,
} from '../shared/habits';
import { setWeeklyTopicTarget } from '../shared/insights';
import { studyDayOf, todayStudyDay } from '../shared/studyDay';
import { fmtDuration, fmtTimer } from '../shared/format';
import {
  EngineNotifying,
  runContinuedTargets,
  runCurrentSubjectID,
  runFocusedAt,
  runIsPaused,
  runRemainingAt,
  SessionEngine,
  SystemClock,
} from './sessionEngine';
import {
  backupInfos,
  FileEngineStateStore,
  HistoryStore,
  listAutoBackups,
  PreferencesStore,
  readSettingsBackup,
  restoreStoreFromBackup,
  runAutoBackupIfDue,
} from './storage';
import { LocalServer } from './localServer';
import { syncExtensionFolder } from './extensionSync';
import { AppWatcher, listRunningWindowsApps } from './appWatcher';
import { renderTrayIconPNG, TrayVisualState } from './trayIcon';

const isDev = !app.isPackaged && Boolean(process.env.VITE_DEV_SERVER_URL || process.argv.includes('--dev'));

// Single instance lock
const gotLock = app.requestSingleInstanceLock();
if (!gotLock) {
  app.quit();
}

// Paths
const userDataDir = app.getPath('userData');
const dbPath = path.join(userDataDir, 'focus-db.json');
const prefsPath = path.join(userDataDir, 'preferences.json');
const engineStatePath = path.join(userDataDir, 'engine-state.json');
const backupsDir = path.join(userDataDir, 'Backups');
const installedExtensionDir = path.join(userDataDir, 'Extension');

function bundledExtensionDir(): string {
  if (app.isPackaged) {
    return path.join(process.resourcesPath, 'extension');
  }
  return path.resolve(__dirname, '../../../extension');
}

// Core services
let prefs!: PreferencesStore;
let store!: HistoryStore;
let engine!: SessionEngine;
let server!: LocalServer;
let watcher!: AppWatcher;
let tray: Tray | null = null;

// Windows
let popoverWin: BrowserWindow | null = null;
let statsWin: BrowserWindow | null = null;
let settingsWin: BrowserWindow | null = null;
let onboardingWin: BrowserWindow | null = null;
let ratingWin: BrowserWindow | null = null;
let breakOverWin: BrowserWindow | null = null;
let warningWin: BrowserWindow | null = null;

let currentWarning: WarningPayload | null = null;
let currentBreakOver: BreakOverPayload | null = null;
let isQuitting = false;

// Reminder timers
let focusNotifTimer: ReturnType<typeof setTimeout> | null = null;
let breakNotifTimer: ReturnType<typeof setTimeout> | null = null;
let goalReminderTimer: ReturnType<typeof setTimeout> | null = null;

function rendererURL(route: string): string {
  if (isDev) {
    const base = process.env.VITE_DEV_SERVER_URL ?? 'http://localhost:5173';
    return `${base}/#/${route}`;
  }
  const indexHtml = path.join(__dirname, '../renderer/index.html');
  return `file://${indexHtml}#/${route}`;
}

function preloadPath(): string {
  return path.join(__dirname, '../preload/index.js');
}

function createNotifier(): EngineNotifying {
  return {
    scheduleFocusEnd(at: Date, run) {
      if (focusNotifTimer) clearTimeout(focusNotifTimer);
      const delay = at.getTime() - Date.now();
      if (delay <= 0) return;
      focusNotifTimer = setTimeout(() => {
        focusNotifTimer = null;
        if (Notification.isSupported()) {
          const subject = store.subjectName(runCurrentSubjectID(run));
          new Notification({
            title: 'Session complete',
            body: `Nice work. ${fmtDuration(run.plannedSeconds)} of ${subject}.`,
            silent: true,
          }).show();
        }
      }, delay);
    },
    scheduleBreakEnd(at: Date) {
      if (breakNotifTimer) clearTimeout(breakNotifTimer);
      const delay = at.getTime() - Date.now();
      if (delay <= 0) return;
      breakNotifTimer = setTimeout(() => {
        breakNotifTimer = null;
        if (Notification.isSupported()) {
          new Notification({
            title: "Break's over",
            body: 'Ready when you are.',
            silent: true,
          }).show();
        }
      }, delay);
    },
    cancelAll() {
      if (focusNotifTimer) {
        clearTimeout(focusNotifTimer);
        focusNotifTimer = null;
      }
      if (breakNotifTimer) {
        clearTimeout(breakNotifTimer);
        breakNotifTimer = null;
      }
    },
  };
}

function scheduleGoalReminder(): void {
  if (goalReminderTimer) {
    clearTimeout(goalReminderTimer);
    goalReminderTimer = null;
  }
  if (!prefs.data.goalReminderOn) return;
  const now = new Date();
  const today = studyDayOf(now);
  const prog = habitProgressOn(prefs.data.habitBook, today);
  const todayComplete = prog.total > 0 && prog.done >= prog.total;
  const dates = habitReminderDates(
    now,
    prefs.data.goalReminderMinutes,
    todayComplete,
    7,
    (d) => habitsOnDate(prefs.data.habitBook, d).length > 0,
  );
  const next = dates[0];
  if (!next) return;
  const delay = next.getTime() - now.getTime();
  if (delay <= 0 || delay > 7 * 24 * 3600 * 1000) return;
  goalReminderTimer = setTimeout(() => {
    goalReminderTimer = null;
    const t = todayStudyDay();
    const p = habitProgressOn(prefs.data.habitBook, t);
    if (p.total > 0 && p.done < p.total && Notification.isSupported()) {
      const left = p.total - p.done;
      new Notification({
        title: 'Daily goals',
        body: `${left} goal${left === 1 ? '' : 's'} still unticked today.`,
      }).show();
    }
    scheduleGoalReminder();
  }, delay);
}

function playSound(kind: 'focus-end' | 'break-end'): void {
  if (!prefs.data.soundsOn) return;
  const target = popoverWin ?? ratingWin ?? statsWin;
  if (target && !target.isDestroyed()) {
    target.webContents.send('focus:sound', kind);
  }
}

function buildState(): AppStatePayload {
  return {
    phase: engine.phase,
    pendingRating: engine.pendingRating,
    undo: engine.undo,
    recovery: engine.recoveryInfo,
    nextIntention: engine.nextIntention,
    subjects: store.subjects,
    snapshots: store.snapshots,
    preferences: prefs.data,
    extensionConnected: server.isExtensionConnected(),
    bridgeError: server.errorMessage,
    backups: backupInfos(backupsDir),
    warning: currentWarning,
    breakOver: currentBreakOver,
    serverTimeISO: new Date().toISOString(),
  };
}

function broadcastState(): void {
  const payload = buildState();
  for (const win of BrowserWindow.getAllWindows()) {
    if (!win.isDestroyed()) {
      win.webContents.send('focus:state', payload);
    }
  }
  updateTray();
}

// MARK: - Tray

let lastTrayKey = '';

function updateTray(): void {
  if (!tray) return;
  const now = new Date();
  let visual: TrayVisualState;
  let tooltip = 'Focus';

  if (engine.phase.type === 'focusing') {
    const run = engine.phase.run;
    const rem = runRemainingAt(run, now);
    const progress = run.plannedSeconds > 0 ? runFocusedAt(run, now) / run.plannedSeconds : 0;
    const subject = store.subjectName(runCurrentSubjectID(run));
    if (runIsPaused(run)) {
      visual = { kind: 'paused', progress };
      tooltip = `Focus (Paused) · ${fmtTimer(rem)} · ${subject}`;
    } else {
      visual = { kind: 'focusing', progress };
      tooltip = `Focus · ${fmtTimer(rem)} left · ${subject}`;
    }
  } else if (engine.phase.type === 'onBreak') {
    const br = engine.phase.run;
    const total = Math.max(1, (new Date(br.endsAt).getTime() - new Date(br.startedAt).getTime()) / 1000);
    const rem = Math.max(0, (new Date(br.endsAt).getTime() - now.getTime()) / 1000);
    visual = { kind: 'onBreak', progress: Math.min(1, Math.max(0, 1 - rem / total)) };
    tooltip = `Focus · Break ${fmtTimer(rem)} left`;
  } else {
    visual = { kind: 'idle', pendingRating: engine.pendingRating !== null };
    tooltip = engine.pendingRating ? 'Focus · Rate your last session' : 'Focus · Click to start';
  }

  tray.setToolTip(tooltip);
  const bucketedKey =
    visual.kind === 'idle'
      ? `idle:${visual.pendingRating}`
      : `${visual.kind}:${Math.round(visual.progress * 36)}`;
  if (bucketedKey !== lastTrayKey) {
    lastTrayKey = bucketedKey;
    const png = renderTrayIconPNG(visual);
    const img = nativeImage.createFromBuffer(png).resize({ width: 16, height: 16 });
    tray.setImage(img);
  }
}

function createTray(): void {
  const png = renderTrayIconPNG({ kind: 'idle', pendingRating: false });
  const img = nativeImage.createFromBuffer(png).resize({ width: 16, height: 16 });
  tray = new Tray(img);
  tray.setToolTip('Focus');

  tray.on('click', () => togglePopover());
  tray.on('right-click', () => {
    const menu = Menu.buildFromTemplate([
      { label: 'Open Focus', click: () => showPopover() },
      { label: 'Statistics', click: () => openStatsWindow() },
      { label: 'Settings', click: () => openSettingsWindow() },
      { type: 'separator' },
      {
        label: 'Quit Focus',
        click: () => {
          isQuitting = true;
          app.quit();
        },
      },
    ]);
    tray?.popUpContextMenu(menu);
  });
}

// MARK: - Windows

function createPopoverWindow(): BrowserWindow {
  const win = new BrowserWindow({
    width: 340,
    height: 580,
    show: false,
    frame: false,
    resizable: false,
    skipTaskbar: true,
    alwaysOnTop: true,
    transparent: false,
    backgroundColor: '#1c1c1e',
    webPreferences: {
      preload: preloadPath(),
      contextIsolation: true,
      nodeIntegration: false,
    },
  });
  win.loadURL(rendererURL('popover'));
  win.on('blur', () => {
    if (!isDev && win.isVisible()) {
      win.hide();
    }
  });
  win.on('close', (e) => {
    if (!isQuitting) {
      e.preventDefault();
      win.hide();
    }
  });
  return win;
}

function positionPopover(win: BrowserWindow): void {
  const bounds = win.getBounds();
  const cursor = screen.getCursorScreenPoint();
  const display = screen.getDisplayNearestPoint(cursor);
  const wa = display.workArea;

  let x = wa.x + wa.width - bounds.width - 12;
  let y = process.platform === 'win32'
    ? wa.y + wa.height - bounds.height - 12
    : wa.y + 12;

  if (tray) {
    const tb = tray.getBounds();
    if (tb.width > 0 && tb.height > 0) {
      x = Math.round(tb.x + tb.width / 2 - bounds.width / 2);
      if (tb.y > wa.y + wa.height / 2) {
        y = tb.y - bounds.height - 8;
      } else {
        y = tb.y + tb.height + 8;
      }
    }
  }

  x = Math.max(wa.x + 8, Math.min(x, wa.x + wa.width - bounds.width - 8));
  y = Math.max(wa.y + 8, Math.min(y, wa.y + wa.height - bounds.height - 8));
  win.setPosition(x, y, false);
}

function showPopover(): void {
  if (!popoverWin || popoverWin.isDestroyed()) {
    popoverWin = createPopoverWindow();
  }
  positionPopover(popoverWin);
  popoverWin.show();
  popoverWin.focus();
}

function togglePopover(): void {
  if (popoverWin && !popoverWin.isDestroyed() && popoverWin.isVisible()) {
    popoverWin.hide();
  } else {
    showPopover();
  }
}

function openStatsWindow(tab?: string): void {
  if (statsWin && !statsWin.isDestroyed()) {
    statsWin.show();
    statsWin.focus();
    if (tab) statsWin.loadURL(rendererURL(`stats/${tab}`));
    return;
  }
  statsWin = new BrowserWindow({
    width: 980,
    height: 700,
    resizable: false,
    title: 'Focus — Statistics',
    backgroundColor: '#1c1c1e',
    autoHideMenuBar: true,
    webPreferences: {
      preload: preloadPath(),
      contextIsolation: true,
      nodeIntegration: false,
    },
  });
  statsWin.loadURL(rendererURL(tab ? `stats/${tab}` : 'stats'));
  statsWin.on('closed', () => {
    statsWin = null;
  });
}

function openSettingsWindow(tab?: string): void {
  if (settingsWin && !settingsWin.isDestroyed()) {
    settingsWin.show();
    settingsWin.focus();
    if (tab) settingsWin.loadURL(rendererURL(`settings/${tab}`));
    return;
  }
  settingsWin = new BrowserWindow({
    width: 680,
    height: 580,
    resizable: false,
    title: 'Focus — Settings',
    backgroundColor: '#1c1c1e',
    autoHideMenuBar: true,
    webPreferences: {
      preload: preloadPath(),
      contextIsolation: true,
      nodeIntegration: false,
    },
  });
  settingsWin.loadURL(rendererURL(tab ? `settings/${tab}` : 'settings'));
  settingsWin.on('closed', () => {
    settingsWin = null;
  });
}

function openOnboardingWindow(): void {
  if (onboardingWin && !onboardingWin.isDestroyed()) {
    onboardingWin.show();
    onboardingWin.focus();
    return;
  }
  onboardingWin = new BrowserWindow({
    width: 480,
    height: 520,
    resizable: false,
    title: 'Welcome to Focus',
    backgroundColor: '#1c1c1e',
    autoHideMenuBar: true,
    webPreferences: {
      preload: preloadPath(),
      contextIsolation: true,
      nodeIntegration: false,
    },
  });
  onboardingWin.loadURL(rendererURL('onboarding'));
  onboardingWin.on('closed', () => {
    onboardingWin = null;
  });
}

function showRatingPanel(): void {
  if (ratingWin && !ratingWin.isDestroyed()) {
    ratingWin.showInactive();
    return;
  }
  const wa = screen.getPrimaryDisplay().workArea;
  const width = 460;
  const height = 370;
  const x = Math.round(wa.x + (wa.width - width) / 2);
  const y = Math.round(wa.y + 48);

  ratingWin = new BrowserWindow({
    width,
    height,
    x,
    y,
    frame: false,
    resizable: false,
    alwaysOnTop: true,
    skipTaskbar: true,
    show: false,
    transparent: true,
    webPreferences: {
      preload: preloadPath(),
      contextIsolation: true,
      nodeIntegration: false,
    },
  });
  ratingWin.loadURL(rendererURL('rating'));
  ratingWin.once('ready-to-show', () => {
    ratingWin?.showInactive();
  });
  ratingWin.on('closed', () => {
    ratingWin = null;
  });
}

function closeRatingPanel(): void {
  if (ratingWin && !ratingWin.isDestroyed()) {
    ratingWin.close();
  }
  ratingWin = null;
}

function showBreakOverPanel(payload: BreakOverPayload): void {
  currentBreakOver = payload;
  if (breakOverWin && !breakOverWin.isDestroyed()) {
    broadcastState();
    breakOverWin.showInactive();
    return;
  }
  const wa = screen.getPrimaryDisplay().workArea;
  const width = 400;
  const height = 430;
  const x = Math.round(wa.x + (wa.width - width) / 2);
  let y = Math.round(wa.y + (wa.height - height) / 2);
  if (ratingWin && !ratingWin.isDestroyed() && ratingWin.isVisible()) {
    const rb = ratingWin.getBounds();
    y = Math.min(wa.y + wa.height - height - 16, rb.y + rb.height + 16);
  }

  breakOverWin = new BrowserWindow({
    width,
    height,
    x,
    y,
    frame: false,
    resizable: false,
    alwaysOnTop: true,
    skipTaskbar: true,
    show: false,
    transparent: true,
    webPreferences: {
      preload: preloadPath(),
      contextIsolation: true,
      nodeIntegration: false,
    },
  });
  breakOverWin.loadURL(rendererURL('break-over'));
  breakOverWin.once('ready-to-show', () => {
    breakOverWin?.showInactive();
  });
  breakOverWin.on('closed', () => {
    breakOverWin = null;
  });
  broadcastState();
}

function closeBreakOverPanel(): void {
  currentBreakOver = null;
  if (breakOverWin && !breakOverWin.isDestroyed()) {
    breakOverWin.close();
  }
  breakOverWin = null;
  broadcastState();
}

function updateWarningPanel(payload: WarningPayload | null): void {
  currentWarning = payload;
  if (!payload) {
    if (warningWin && !warningWin.isDestroyed()) {
      warningWin.close();
    }
    warningWin = null;
    broadcastState();
    return;
  }
  if (warningWin && !warningWin.isDestroyed()) {
    broadcastState();
    warningWin.showInactive();
    return;
  }
  const wa = screen.getPrimaryDisplay().workArea;
  const width = 400;
  const height = 310;
  const x = Math.round(wa.x + (wa.width - width) / 2);
  const y = Math.round(wa.y + (wa.height - height) / 2);

  warningWin = new BrowserWindow({
    width,
    height,
    x,
    y,
    frame: false,
    resizable: false,
    alwaysOnTop: true,
    skipTaskbar: true,
    show: false,
    transparent: true,
    webPreferences: {
      preload: preloadPath(),
      contextIsolation: true,
      nodeIntegration: false,
    },
  });
  warningWin.loadURL(rendererURL('warning'));
  warningWin.once('ready-to-show', () => {
    warningWin?.showInactive();
  });
  warningWin.on('closed', () => {
    warningWin = null;
  });
  broadcastState();
}

// MARK: - Global shortcut

function registerConfiguredHotKey(): { ok: boolean; error?: string } {
  globalShortcut.unregisterAll();
  if (!prefs.data.hotKeyEnabled || !prefs.data.hotKey) {
    return { ok: true };
  }
  try {
    const ok = globalShortcut.register(prefs.data.hotKey, () => {
      togglePopover();
    });
    if (!ok) {
      return { ok: false, error: 'Shortcut is already in use by another app.' };
    }
    return { ok: true };
  } catch (err) {
    return { ok: false, error: err instanceof Error ? err.message : 'Invalid shortcut.' };
  }
}

// MARK: - IPC Handlers

function registerIPC(): void {
  ipcMain.handle('focus:getState', () => buildState());

  ipcMain.handle(
    'focus:startFocus',
    (_e, subjectID: string, minutes: number, breakMinutes: number, goalID?: string | null, preset?: GoalFocusPreset | null) => {
      closeBreakOverPanel();
      prefs.update((cur) => ({
        ...cur,
        lastSubjectID: subjectID,
        lastSessionMinutes: clampRange(minutes, SESSION_RANGE),
        lastBreakMinutes:
          breakMinutes === NO_BREAK ? NO_BREAK : clampRange(breakMinutes, BREAK_RANGE),
      }));
      engine.startFocus(subjectID, minutes, goalID, preset);
    },
  );

  ipcMain.handle('focus:setNextIntention', (_e, text: string) => {
    engine.nextIntention = text;
    broadcastState();
  });

  ipcMain.handle('focus:togglePause', () => {
    engine.togglePause();
  });

  ipcMain.handle('focus:stopSession', () => {
    engine.stop();
  });

  ipcMain.handle('focus:undoStop', () => {
    engine.undoStop();
  });

  ipcMain.handle('focus:skipBreak', () => {
    engine.skipBreak();
  });

  ipcMain.handle('focus:rateSession', (_e, rating: number | null) => {
    engine.rate(rating);
    closeRatingPanel();
  });

  ipcMain.handle('focus:extendSession', (_e, sessionID: string, minutes: number) => {
    const ok = engine.extend(sessionID, minutes);
    if (ok) closeRatingPanel();
    return ok;
  });

  ipcMain.handle('focus:resolveRecovery', (_e, resume: boolean) => {
    engine.resolveRecovery(resume);
  });

  ipcMain.handle(
    'focus:correctActiveTopic',
    (_e, sessionID: string, expectedTopics: TopicTimelineData, segment: number, subjectID: string) =>
      engine.correctTopic(sessionID, expectedTopics, segment, subjectID),
  );

  ipcMain.handle(
    'focus:correctSavedTopic',
    (_e, sessionID: string, expectedTopics: TopicTimelineData, segment: number, subjectID: string) => {
      const ok = store.correctTopic(sessionID, expectedTopics, segment, subjectID);
      if (ok) broadcastState();
      return ok;
    },
  );

  ipcMain.handle('focus:setLastSelection', (_e, patch) => {
    prefs.update((cur) => ({
      ...cur,
      ...(patch.lastSubjectID !== undefined ? { lastSubjectID: patch.lastSubjectID } : {}),
      ...(patch.lastSessionMinutes !== undefined
        ? { lastSessionMinutes: clampRange(patch.lastSessionMinutes, SESSION_RANGE) }
        : {}),
      ...(patch.lastLengthIsCustom !== undefined
        ? { lastLengthIsCustom: Boolean(patch.lastLengthIsCustom) }
        : {}),
      ...(patch.lastBreakMinutes !== undefined
        ? {
            lastBreakMinutes:
              patch.lastBreakMinutes === NO_BREAK
                ? NO_BREAK
                : clampRange(patch.lastBreakMinutes, BREAK_RANGE),
          }
        : {}),
    }));
    broadcastState();
  });

  ipcMain.handle('focus:setFocusPresets', (_e, presets: number[]) => {
    prefs.update((cur) => ({
      ...cur,
      focusPresets: presets.slice(0, 5).map((v) => clampRange(v, SESSION_RANGE)),
    }));
    broadcastState();
  });

  ipcMain.handle('focus:setBreakPresets', (_e, presets: number[]) => {
    prefs.update((cur) => ({
      ...cur,
      breakPresets: presets.slice(0, 5).map((v) => clampRange(v, BREAK_RANGE)),
    }));
    broadcastState();
  });

  ipcMain.handle('focus:setWeekdayTarget', (_e, weekday: number, minutes: number) => {
    prefs.update((cur) => ({
      ...cur,
      goalHistory: setWeekdayTarget(cur.goalHistory, minutes, weekday, todayStudyDay()),
    }));
    broadcastState();
  });

  ipcMain.handle('focus:setTodayTarget', (_e, minutes: number) => {
    prefs.update((cur) => ({
      ...cur,
      goalHistory: setDateTarget(cur.goalHistory, minutes, todayStudyDay()),
    }));
    broadcastState();
  });

  ipcMain.handle('focus:setAllWeekdayTargets', (_e, minutes: number) => {
    const today = todayStudyDay();
    prefs.update((cur) => {
      let history = cur.goalHistory;
      for (let wd = 1; wd <= 7; wd++) {
        history = setWeekdayTarget(history, minutes, wd, today);
      }
      return { ...cur, goalHistory: history };
    });
    broadcastState();
  });

  ipcMain.handle('focus:setRestToday', (_e, on: boolean) => {
    prefs.update((cur) => ({
      ...cur,
      goalHistory: setRestDay(cur.goalHistory, on, todayStudyDay()),
    }));
    broadcastState();
  });

  ipcMain.handle('focus:setSoundsOn', (_e, on: boolean) => {
    prefs.update((cur) => ({ ...cur, soundsOn: on }));
    broadcastState();
  });

  ipcMain.handle('focus:setLaunchAtLogin', (_e, on: boolean) => {
    prefs.update((cur) => ({ ...cur, launchAtLogin: on }));
    if (app.isPackaged) {
      app.setLoginItemSettings({ openAtLogin: on });
    }
    broadcastState();
  });

  ipcMain.handle('focus:setHotKey', (_e, enabled: boolean, accelerator: string) => {
    const prev = { enabled: prefs.data.hotKeyEnabled, key: prefs.data.hotKey };
    prefs.update((cur) => ({ ...cur, hotKeyEnabled: enabled, hotKey: accelerator }));
    const res = registerConfiguredHotKey();
    if (!res.ok) {
      prefs.update((cur) => ({ ...cur, hotKeyEnabled: prev.enabled, hotKey: prev.key }));
      registerConfiguredHotKey();
    }
    broadcastState();
    return res;
  });

  ipcMain.handle('focus:completeOnboarding', () => {
    prefs.update((cur) => ({ ...cur, hasCompletedOnboarding: true }));
    if (onboardingWin && !onboardingWin.isDestroyed()) onboardingWin.close();
    broadcastState();
    showPopover();
  });

  ipcMain.handle('focus:markCelebrated', (_e, kind: 'goal' | 'goals', dayKey: string) => {
    prefs.update((cur) =>
      kind === 'goal'
        ? { ...cur, goalCelebratedDay: dayKey }
        : { ...cur, goalsCelebratedDay: dayKey },
    );
    broadcastState();
  });

  // Subjects
  ipcMain.handle('focus:addSubject', (_e, name: string, color?: SubjectColor) => {
    const created = store.addSubject(name, color);
    if (created && !prefs.data.lastSubjectID) {
      prefs.update((cur) => ({ ...cur, lastSubjectID: created.id }));
    }
    broadcastState();
  });

  ipcMain.handle('focus:renameSubject', (_e, id: string, name: string) => {
    store.renameSubject(id, name);
    broadcastState();
  });

  ipcMain.handle('focus:setSubjectColor', (_e, id: string, color: SubjectColor) => {
    store.setSubjectColor(id, color);
    broadcastState();
  });

  ipcMain.handle('focus:setSubjectArchived', (_e, id: string, archived: boolean) => {
    store.setSubjectArchived(id, archived);
    broadcastState();
  });

  ipcMain.handle('focus:removeSubject', (_e, id: string) => {
    store.removeSubject(id);
    broadcastState();
  });

  ipcMain.handle('focus:moveSubject', (_e, id: string, offset: number) => {
    store.moveSubject(id, offset);
    broadcastState();
  });

  ipcMain.handle('focus:setWeeklyTopicTarget', (_e, subjectID: string, minutes: number) => {
    prefs.update((cur) => ({
      ...cur,
      weeklyTopics: setWeeklyTopicTarget(cur.weeklyTopics, subjectID, minutes, todayStudyDay()),
    }));
    broadcastState();
  });

  // Habits (Daily goals)
  ipcMain.handle('focus:toggleHabit', (_e, id: string) => {
    const today = todayStudyDay();
    prefs.update((cur) => ({
      ...cur,
      habitBook: toggleHabit(cur.habitBook, id, today, today),
    }));
    scheduleGoalReminder();
    broadcastState();
  });

  ipcMain.handle('focus:addHabit', (_e, name: string) => {
    prefs.update((cur) => ({
      ...cur,
      habitBook: addHabit(cur.habitBook, name, todayStudyDay()),
    }));
    scheduleGoalReminder();
    broadcastState();
  });

  ipcMain.handle('focus:addOneOffHabit', (_e, name: string) => {
    prefs.update((cur) => ({
      ...cur,
      habitBook: addOneOffHabit(cur.habitBook, name, todayStudyDay()),
    }));
    scheduleGoalReminder();
    broadcastState();
  });

  ipcMain.handle('focus:renameHabit', (_e, id: string, name: string) => {
    prefs.update((cur) => ({
      ...cur,
      habitBook: renameHabit(cur.habitBook, id, name, todayStudyDay()),
    }));
    broadcastState();
  });

  ipcMain.handle('focus:removeHabit', (_e, id: string) => {
    prefs.update((cur) => ({
      ...cur,
      habitBook: removeHabit(cur.habitBook, id, todayStudyDay()),
    }));
    scheduleGoalReminder();
    broadcastState();
  });

  ipcMain.handle('focus:moveHabit', (_e, id: string, offset: number) => {
    prefs.update((cur) => ({
      ...cur,
      habitBook: moveHabit(cur.habitBook, id, offset),
    }));
    broadcastState();
  });

  ipcMain.handle('focus:setHabitWeekdays', (_e, id: string, weekdays: number[]) => {
    prefs.update((cur) => ({
      ...cur,
      habitBook: setHabitWeekdays(cur.habitBook, id, weekdays, todayStudyDay()),
    }));
    scheduleGoalReminder();
    broadcastState();
  });

  ipcMain.handle('focus:setHabitFocusPreset', (_e, id: string, preset: GoalFocusPreset | null) => {
    prefs.update((cur) => ({
      ...cur,
      habitBook: setHabitFocusPreset(cur.habitBook, id, preset),
    }));
    broadcastState();
  });

  ipcMain.handle('focus:setGoalsExpanded', (_e, expanded: boolean) => {
    prefs.update((cur) => ({ ...cur, goalsExpanded: expanded }));
    broadcastState();
  });

  ipcMain.handle('focus:setGoalReminder', (_e, on: boolean, minutesAfterMidnight: number) => {
    prefs.update((cur) => ({
      ...cur,
      goalReminderOn: on,
      goalReminderMinutes: minutesAfterMidnight,
    }));
    scheduleGoalReminder();
    broadcastState();
  });

  // Distractions
  ipcMain.handle('focus:addDistractingApp', (_e, item: DistractingApp) => {
    const proc = item.processName.trim().toLowerCase().replace(/\.exe$/, '');
    const name = item.name.trim() || proc;
    if (!proc) return;
    prefs.update((cur) => {
      if (cur.distractingApps.some((a) => a.processName.toLowerCase() === proc)) return cur;
      return {
        ...cur,
        distractingApps: [...cur.distractingApps, { processName: proc, name }],
      };
    });
    broadcastState();
  });

  ipcMain.handle('focus:removeDistractingApp', (_e, processName: string) => {
    const lower = processName.toLowerCase();
    prefs.update((cur) => ({
      ...cur,
      distractingApps: cur.distractingApps.filter((a) => a.processName.toLowerCase() !== lower),
    }));
    broadcastState();
  });

  ipcMain.handle('focus:listRunningApps', () => listRunningWindowsApps());

  ipcMain.handle('focus:addDistractingSite', (_e, raw: string) => {
    const domain = normalizeDomain(raw);
    if (!domain) return { ok: false, error: 'Enter a valid domain like reddit.com' };
    prefs.update((cur) => {
      if (cur.distractingSites.includes(domain)) return cur;
      return { ...cur, distractingSites: [...cur.distractingSites, domain] };
    });
    broadcastState();
    return { ok: true };
  });

  ipcMain.handle('focus:removeDistractingSite', (_e, domain: string) => {
    prefs.update((cur) => ({
      ...cur,
      distractingSites: cur.distractingSites.filter((s) => s !== domain),
    }));
    broadcastState();
  });

  ipcMain.handle('focus:restoreDefaultSites', () => {
    prefs.update((cur) => ({
      ...cur,
      distractingSites: Array.from(new Set([...cur.distractingSites, ...DEFAULT_SITES])),
    }));
    broadcastState();
  });

  // Warning & BreakOver
  ipcMain.handle('focus:respondWarning', (_e, action: 'goBack' | 'continue' | 'needThis') => {
    if (action === 'goBack') watcher.respondGoBack();
    else if (action === 'continue') watcher.respondContinue();
    else watcher.respondNeedThis();
  });

  ipcMain.handle('focus:dismissBreakOver', () => {
    closeBreakOverPanel();
  });

  ipcMain.handle(
    'focus:startFromBreakOver',
    (_e, subjectID: string, minutes: number, breakMinutes: number) => {
      closeBreakOverPanel();
      prefs.update((cur) => ({
        ...cur,
        lastSubjectID: subjectID,
        lastSessionMinutes: clampRange(minutes, SESSION_RANGE),
        lastBreakMinutes:
          breakMinutes === NO_BREAK ? NO_BREAK : clampRange(breakMinutes, BREAK_RANGE),
      }));
      engine.startFocus(subjectID, minutes);
    },
  );

  // Windows & Data
  ipcMain.handle('focus:openWindow', (_e, kind: 'stats' | 'settings' | 'onboarding', tab?: string) => {
    if (kind === 'stats') openStatsWindow(tab);
    else if (kind === 'settings') openSettingsWindow(tab);
    else openOnboardingWindow();
  });

  ipcMain.handle('focus:closeCurrentWindow', (e) => {
    const win = BrowserWindow.fromWebContents(e.sender);
    win?.close();
  });

  ipcMain.handle('focus:openDataFolder', () => {
    fs.mkdirSync(userDataDir, { recursive: true });
    shell.openPath(userDataDir);
  });

  ipcMain.handle('focus:openBackupsFolder', () => {
    fs.mkdirSync(backupsDir, { recursive: true });
    shell.openPath(backupsDir);
  });

  ipcMain.handle('focus:openExtensionFolder', () => {
    syncExtensionFolder(bundledExtensionDir(), installedExtensionDir, prefs.data.bridgeToken);
    shell.openPath(installedExtensionDir);
  });

  ipcMain.handle('focus:exportSessionsCSV', async () => {
    const res = await dialog.showSaveDialog({
      title: 'Export Sessions CSV',
      defaultPath: 'focus-sessions.csv',
      filters: [{ name: 'CSV', extensions: ['csv'] }],
    });
    if (res.canceled || !res.filePath) return false;
    fs.writeFileSync(res.filePath, store.exportSessionsCSV(), 'utf8');
    return true;
  });

  ipcMain.handle('focus:exportGoalsCSV', async () => {
    const res = await dialog.showSaveDialog({
      title: 'Export Goals CSV',
      defaultPath: 'focus-goals.csv',
      filters: [{ name: 'CSV', extensions: ['csv'] }],
    });
    if (res.canceled || !res.filePath) return false;
    fs.writeFileSync(res.filePath, exportHabitsCSV(prefs.data.habitBook, todayStudyDay()), 'utf8');
    return true;
  });

  ipcMain.handle('focus:resetAllData', () => {
    store.resetAll();
    prefs.update((cur) => ({
      ...cur,
      habitBook: clearHabitTicks(cur.habitBook),
      lastSubjectID: null,
    }));
    broadcastState();
  });

  ipcMain.handle('focus:quitApp', () => {
    isQuitting = true;
    app.quit();
  });
}

// MARK: - App bootstrap

app.whenReady().then(async () => {
  prefs = new PreferencesStore(prefsPath);
  store = new HistoryStore(dbPath);

  // Corrupt store restore offer
  if (store.loadError) {
    const backups = listAutoBackups(backupsDir);
    const newest = backups[backups.length - 1];
    if (newest) {
      const choice = await dialog.showMessageBox({
        type: 'warning',
        title: 'Focus history could not be opened',
        message: 'Your Focus history file appears damaged.',
        detail: `Restore the automatic weekly backup from ${newest.date.toLocaleString()}? The damaged file will be moved to Backups.`,
        buttons: ['Restore Backup', 'Start Empty'],
        defaultId: 0,
      });
      if (choice.response === 0) {
        try {
          restoreStoreFromBackup(newest.dir, dbPath, backupsDir);
          store.reload();
          prefs.restoreFromBackup(readSettingsBackup(newest.dir));
        } catch {
          // ignore
        }
      }
    }
  } else {
    runAutoBackupIfDue(dbPath, backupsDir, prefs.settingsForBackup);
  }

  // Sync Edge/Chrome extension copy with current bridge token
  syncExtensionFolder(bundledExtensionDir(), installedExtensionDir, prefs.data.bridgeToken);

  // SessionEngine
  const stateStore = new FileEngineStateStore(engineStatePath);
  engine = new SessionEngine(new SystemClock(), store, createNotifier(), stateStore, true);
  engine.breakMinutes = () => prefs.data.lastBreakMinutes;
  engine.onLinkedGoalCompleted = (goalID, day) => {
    prefs.update((cur) => ({
      ...cur,
      habitBook: completeLinkedGoal(cur.habitBook, goalID, day),
    }));
    scheduleGoalReminder();
  };
  engine.onEvent = (event) => {
    if (event.type === 'focusCompleted') {
      playSound('focus-end');
      showRatingPanel();
    } else if (event.type === 'ratingRequested') {
      showRatingPanel();
    } else if (event.type === 'breakEnded') {
      playSound('break-end');
      const subjectID = store.nextSubjectID(prefs.data.lastSubjectID);
      if (subjectID && !event.overdue) {
        showBreakOverPanel({
          subjectID,
          minutes: prefs.data.lastSessionMinutes,
          breakMinutes: prefs.data.lastBreakMinutes,
        });
      }
    }
  };

  watcher = new AppWatcher(engine, prefs, store, updateWarningPanel);
  engine.onTick = () => {
    watcher.sessionChanged();
    broadcastState();
  };

  // Local HTTP bridge for Edge/Chrome extension
  server = new LocalServer();
  server.expectedToken = () => prefs.data.bridgeToken;
  server.statusProvider = () => {
    const run = engine.focusRun;
    if (!run) {
      return {
        inSession: false,
        active: false,
        distractingSites: prefs.data.distractingSites,
        continuedTargets: [],
      };
    }
    return {
      inSession: true,
      active: !runIsPaused(run),
      remainingSeconds: Math.ceil(runRemainingAt(run, new Date())),
      subject: store.subjectName(runCurrentSubjectID(run)),
      distractingSites: prefs.data.distractingSites,
      continuedTargets: Array.from(runContinuedTargets(run)),
    };
  };
  server.slipHandler = (slip) => {
    if (slip.purpose) {
      engine.allowTarget(slip.target, slip.kind);
    } else {
      engine.recordSlip(slip.kind, slip.target, slip.continued);
    }
  };
  server.onContact = () => broadcastState();
  server.start();

  // Register IPC, tray, popover, hotkey
  registerIPC();
  createTray();
  popoverWin = createPopoverWindow();
  registerConfiguredHotKey();
  scheduleGoalReminder();

  // Restore persisted state (crash / quit recovery)
  const recovery = engine.restorePersistedState();
  if (recovery) {
    showPopover();
  } else if (engine.pendingRating) {
    showRatingPanel();
  }

  // Wake from sleep -> immediately tick
  powerMonitor.on('resume', () => {
    engine.tick();
  });

  if (!prefs.data.hasCompletedOnboarding && store.subjects.length === 0) {
    openOnboardingWindow();
  }

  updateTray();
});

app.on('second-instance', () => {
  showPopover();
});

app.on('before-quit', () => {
  isQuitting = true;
  engine?.persistNow();
  engine?.dispose();
  watcher?.dispose();
  server?.stop();
  globalShortcut.unregisterAll();
});

app.on('window-all-closed', () => {
  // Keep running in system tray on Windows/macOS
});

import { DistractingApp, PreferencesData } from './types';
import { createGoalHistory } from './scoring';
import { createStarterHabitBook } from './habits';
import { createWeeklyTargets } from './insights';

export const STANDARD_FOCUS_PRESETS = [20, 30, 45, 50, 60];
export const STANDARD_BREAK_PRESETS = [5, 10, 15, 20, 30];
export const STANDARD_SESSION_MINUTES = 50;
export const STANDARD_BREAK_MINUTES = 10;

export const SESSION_RANGE = { min: 15, max: 90 } as const;
export const BREAK_RANGE = { min: 5, max: 30 } as const;
export const NO_BREAK = 0;
export const LENGTH_STEP = 5;

export const DEFAULT_APPS_WINDOWS: DistractingApp[] = [
  { processName: 'whatsapp', name: 'WhatsApp' },
  { processName: 'discord', name: 'Discord' },
  { processName: 'telegram', name: 'Telegram' },
  { processName: 'slack', name: 'Slack' },
];

export const DEFAULT_SITES = [
  'facebook.com',
  'instagram.com',
  'x.com',
  'twitter.com',
  'reddit.com',
  'tiktok.com',
  'netflix.com',
];

export function menuOptions(presets: number[]): number[] {
  return Array.from(new Set(presets)).sort((a, b) => a - b);
}

export function clampRange(value: number, range: { min: number; max: number }): number {
  return Math.min(range.max, Math.max(range.min, value));
}

export function clampSession(minutes: number): number {
  return clampRange(minutes, SESSION_RANGE);
}

/** Next multiple of `step` in direction of `delta`, kept inside `range` (47 -> 50 up, 45 down). */
export function steppedLength(
  value: number,
  delta: number,
  range: { min: number; max: number },
  step: number = LENGTH_STEP,
): number {
  if (delta === 0) return value;
  const next =
    delta > 0
      ? (Math.floor(value / step) + 1) * step
      : (Math.floor((value + step - 1) / step) - 1) * step;
  return clampRange(next, range);
}

export function createDefaultPreferences(bridgeToken: string, now: Date = new Date()): PreferencesData {
  return {
    weeklyTopics: createWeeklyTargets(),
    goalHistory: createGoalHistory(180),
    focusPresets: [...STANDARD_FOCUS_PRESETS],
    breakPresets: [...STANDARD_BREAK_PRESETS],
    lastSessionMinutes: STANDARD_SESSION_MINUTES,
    lastLengthIsCustom: false,
    lastBreakMinutes: STANDARD_BREAK_MINUTES,
    lastSubjectID: null,
    soundsOn: true,
    launchAtLogin: false,
    hotKeyEnabled: true,
    hotKey: 'Alt+Shift+F',
    hasCompletedOnboarding: false,
    goalCelebratedDay: null,
    goalsCelebratedDay: null,
    distractingApps: [...DEFAULT_APPS_WINDOWS],
    distractingSites: [...DEFAULT_SITES],
    bridgeToken,
    habitBook: createStarterHabitBook(now),
    goalReminderOn: true,
    goalReminderMinutes: 22 * 60,
    goalsExpanded: true,
  };
}

/**
 * StudyDay & local date utilities.
 * A study day runs from 4:00 AM to 4:00 AM local time.
 */

export const STUDY_DAY_RESET_HOUR = 4;

/** Returns local midnight for the given Date. */
export function startOfDay(date: Date): Date {
  return new Date(date.getFullYear(), date.getMonth(), date.getDate(), 0, 0, 0, 0);
}

/** Returns local study day (as midnight Date) that `moment` belongs to. */
export function studyDayOf(moment: Date): Date {
  const day = startOfDay(moment);
  if (moment.getHours() < STUDY_DAY_RESET_HOUR) {
    day.setDate(day.getDate() - 1);
  }
  return day;
}

export function todayStudyDay(now: Date = new Date()): Date {
  return studyDayOf(now);
}

/** Formats a Date as local "yyyy-MM-dd". */
export function dateKey(date: Date): string {
  const y = String(date.getFullYear()).padStart(4, '0');
  const m = String(date.getMonth() + 1).padStart(2, '0');
  const d = String(date.getDate()).padStart(2, '0');
  return `${y}-${m}-${d}`;
}

/** Parses "yyyy-MM-dd" into a local midnight Date. */
export function parseDateKey(key: string): Date | null {
  const parts = key.split('-').map(Number);
  if (parts.length !== 3 || parts.some((n) => Number.isNaN(n))) return null;
  return new Date(parts[0], parts[1] - 1, parts[2], 0, 0, 0, 0);
}

/** Returns weekday in Swift/Calendar convention: 1 = Sunday ... 7 = Saturday. */
export function weekdayNumber(date: Date): number {
  return date.getDay() + 1;
}

export function addDays(date: Date, days: number): Date {
  const d = new Date(date.getFullYear(), date.getMonth(), date.getDate() + days, 0, 0, 0, 0);
  return d;
}

export function isSameDay(a: Date, b: Date): boolean {
  return (
    a.getFullYear() === b.getFullYear() &&
    a.getMonth() === b.getMonth() &&
    a.getDate() === b.getDate()
  );
}

/**
 * First weekday of the user's locale in JS convention (0 = Sunday, 1 = Monday, etc.).
 * Uses Intl.Locale.weekInfo when available, falling back to Monday (1) or Sunday (0).
 */
export function getFirstWeekday(localeStr?: string): number {
  try {
    const loc = new Intl.Locale(localeStr ?? Intl.DateTimeFormat().resolvedOptions().locale) as Intl.Locale & {
      weekInfo?: { firstDay: number };
      getWeekInfo?: () => { firstDay: number };
    };
    const info = typeof loc.getWeekInfo === 'function' ? loc.getWeekInfo() : loc.weekInfo;
    if (info && typeof info.firstDay === 'number') {
      // Intl weekInfo uses 1=Mon..7=Sun; convert to 0=Sun..6=Sat
      return info.firstDay % 7;
    }
  } catch {
    // fallback
  }
  return 0; // Sunday fallback
}

/** Returns ordered weekdays [1..7] starting from locale's first weekday (1=Sun..7=Sat). */
export function localeWeekdayOrder(firstWeekdayJS: number = getFirstWeekday()): number[] {
  const result: number[] = [];
  for (let i = 0; i < 7; i++) {
    result.push(((firstWeekdayJS + i) % 7) + 1);
  }
  return result;
}

export interface DateInterval {
  start: Date; // inclusive
  end: Date;   // exclusive
}

export function weekIntervalContaining(date: Date, firstWeekdayJS: number = getFirstWeekday()): DateInterval {
  const d = startOfDay(date);
  const diff = (d.getDay() - firstWeekdayJS + 7) % 7;
  const start = addDays(d, -diff);
  const end = addDays(start, 7);
  return { start, end };
}

export function monthIntervalContaining(date: Date): DateInterval {
  const start = new Date(date.getFullYear(), date.getMonth(), 1, 0, 0, 0, 0);
  const end = new Date(date.getFullYear(), date.getMonth() + 1, 1, 0, 0, 0, 0);
  return { start, end };
}

export function yearIntervalContaining(date: Date): DateInterval {
  const start = new Date(date.getFullYear(), 0, 1, 0, 0, 0, 0);
  const end = new Date(date.getFullYear() + 1, 0, 1, 0, 0, 0, 0);
  return { start, end };
}

export function dayIntervalContaining(date: Date): DateInterval {
  const start = startOfDay(date);
  return { start, end: addDays(start, 1) };
}

export const WEEKDAY_SHORT = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];
export const WEEKDAY_LETTER = ['S', 'M', 'T', 'W', 'T', 'F', 'S'];

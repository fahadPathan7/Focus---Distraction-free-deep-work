import { SubjectColor } from './types';

export const SUBJECT_COLOR_HEX: Record<SubjectColor, { light: string; dark: string; label: string }> = {
  blue: { light: '#007AFF', dark: '#0A84FF', label: 'Blue' },
  indigo: { light: '#5856D6', dark: '#5E5CE6', label: 'Indigo' },
  purple: { light: '#AF52DE', dark: '#BF5AF2', label: 'Purple' },
  pink: { light: '#FF2D55', dark: '#FF375F', label: 'Pink' },
  orange: { light: '#FF9500', dark: '#FF9F0A', label: 'Orange' },
  yellow: { light: '#E5B200', dark: '#FFD60A', label: 'Yellow' },
  green: { light: '#34C759', dark: '#30D158', label: 'Green' },
  teal: { light: '#30B0C7', dark: '#40C8E0', label: 'Teal' },
};

export function subjectColorVar(color: SubjectColor): string {
  return `var(--subject-${color})`;
}

/** "32:14", or "1:02:03" past an hour. Rounds up so it reads 45:00 at start and 00:00 at end. */
export function fmtTimer(seconds: number): string {
  const total = Math.max(0, Math.ceil(seconds));
  const h = Math.floor(total / 3600);
  const m = Math.floor((total % 3600) / 60);
  const s = total % 60;
  const pad = (n: number) => String(n).padStart(2, '0');
  return h > 0 ? `${h}:${pad(m)}:${pad(s)}` : `${pad(m)}:${pad(s)}`;
}

/** "2h 10m", "45m", "3h", "0m". */
export function fmtDuration(seconds: number): string {
  const minutes = Math.round(Math.max(0, seconds) / 60);
  const h = Math.floor(minutes / 60);
  const m = minutes % 60;
  if (h === 0) return `${m}m`;
  return m === 0 ? `${h}h` : `${h}h ${m}m`;
}

/** "32 minutes 14 seconds" for screen readers. */
export function fmtSpoken(seconds: number): string {
  const total = Math.max(0, Math.ceil(seconds));
  const h = Math.floor(total / 3600);
  const m = Math.floor((total % 3600) / 60);
  const s = total % 60;
  const parts: string[] = [];
  if (h > 0) parts.push(`${h} hour${h === 1 ? '' : 's'}`);
  if (m > 0) parts.push(`${m} minute${m === 1 ? '' : 's'}`);
  if (s > 0 || parts.length === 0) parts.push(`${s} second${s === 1 ? '' : 's'}`);
  return parts.join(' ');
}

/** "3.5" hours with at most one decimal. */
export function fmtHours(seconds: number): string {
  const h = seconds / 3600;
  return Number(h.toFixed(1)).toString();
}

export function fmtRating(value: number | null | undefined): string {
  if (value == null || Number.isNaN(value)) return '–';
  return value.toFixed(1);
}

/** Score with up to two decimal places ("56", "55.6", "55.59"). */
export function fmtScore(value: number): string {
  return Number(value.toFixed(2)).toString();
}

export function fmtMinutesOfDay(minutes: number): string {
  const h24 = Math.floor(minutes / 60) % 24;
  const m = minutes % 60;
  const period = h24 >= 12 ? 'PM' : 'AM';
  const h12 = h24 % 12 === 0 ? 12 : h24 % 12;
  return `${h12}:${String(m).padStart(2, '0')} ${period}`;
}

export const BREAK_SUGGESTIONS = [
  'Stand up and stretch',
  'Drink some water',
  'Look at something far away',
  'Take a few slow breaths',
  'Step away from the screen for a minute',
];

import { GoalFocusPreset, Habit, HabitBookData } from './types';
import {
  addDays,
  dateKey,
  DateInterval,
  getFirstWeekday,
  isSameDay,
  parseDateKey,
  startOfDay,
  STUDY_DAY_RESET_HOUR,
  studyDayOf,
  weekdayNumber,
  weekIntervalContaining,
} from './studyDay';
import { StreakInfo } from './scoring';

export const ALL_WEEKDAYS = [1, 2, 3, 4, 5, 6, 7];

export type GoalDayStatus = 'all' | 'most' | 'missed' | 'open' | 'rest';

export function goalDayStatus(
  done: number,
  total: number,
  isClosed: boolean,
  isRest: boolean = false,
): GoalDayStatus {
  if (isRest) return 'rest';
  if (total > 0 && done >= total) return 'all';
  if (done * 2 > total) return 'most';
  return isClosed && total > 0 ? 'missed' : 'open';
}

export function habitNameOn(habit: Habit, key: string): string {
  if (!habit.renames) return habit.name;
  let latest: string | undefined;
  for (const k of Object.keys(habit.renames)) {
    if (k <= key && (!latest || k > latest)) latest = k;
  }
  return latest ? habit.renames[latest] : habit.name;
}

export function habitLatestName(habit: Habit): string {
  return habitNameOn(habit, '9999-99-99');
}

export function habitWeekdaysOn(habit: Habit, key: string): number[] {
  if (!habit.schedules) return ALL_WEEKDAYS;
  let latest: string | undefined;
  for (const k of Object.keys(habit.schedules)) {
    if (k <= key && (!latest || k > latest)) latest = k;
  }
  const days = latest ? habit.schedules[latest] : undefined;
  return days && days.length > 0 ? days : ALL_WEEKDAYS;
}

export function habitAppliesOn(habit: Habit, key: string, weekday: number): boolean {
  if (habit.onlyDay) return key === habit.onlyDay;
  if (key < habit.addedDay) return false;
  if (habit.removedDay && key >= habit.removedDay) return false;
  return habitWeekdaysOn(habit, key).includes(weekday);
}

function cleanHabitName(name: string): string | null {
  const trimmed = name.trim().slice(0, 60);
  return trimmed.length > 0 ? trimmed : null;
}

function makeUUID(): string {
  if (typeof crypto !== 'undefined' && typeof crypto.randomUUID === 'function') {
    return crypto.randomUUID();
  }
  return 'xxxxxxxx-xxxx-4xxx-yxxx-xxxxxxxxxxxx'.replace(/[xy]/g, (c) => {
    const r = (Math.random() * 16) | 0;
    return (c === 'x' ? r : (r & 0x3) | 0x8).toString(16);
  });
}

export function createStarterHabitBook(onDate: Date = new Date()): HabitBookData {
  let book: HabitBookData = { habits: [], done: {} };
  const starters = [
    'Slept before 1 AM last night',
    'Woke up before 8 AM',
    'Exercise 10 minutes',
    'Pray at least once',
    'Meditate 10 minutes',
    'Study at least 1h',
  ];
  for (const name of starters) {
    book = addHabit(book, name, onDate);
  }
  return book;
}

export function habitsOnDate(book: HabitBookData, date: Date): Habit[] {
  const key = dateKey(date);
  const wd = weekdayNumber(date);
  const applying = book.habits.filter((h) => habitAppliesOn(h, key, wd));
  return [...applying.filter((h) => !h.onlyDay), ...applying.filter((h) => Boolean(h.onlyDay))];
}

export function standingHabits(book: HabitBookData): Habit[] {
  return book.habits.filter((h) => !h.removedDay && !h.onlyDay);
}

export function oneOffHabitsOnDate(book: HabitBookData, date: Date): Habit[] {
  const key = dateKey(date);
  return book.habits.filter((h) => h.onlyDay === key);
}

export function isHabitDoneOn(book: HabitBookData, habitId: string, date: Date): boolean {
  const set = book.done[dateKey(date)];
  return Boolean(set && set.includes(habitId));
}

export function habitProgressOn(book: HabitBookData, date: Date): { done: number; total: number } {
  const list = habitsOnDate(book, date);
  const doneCount = list.filter((h) => isHabitDoneOn(book, h.id, date)).length;
  return { done: doneCount, total: list.length };
}

export function toggleHabit(
  book: HabitBookData,
  id: string,
  date: Date,
  nowStudyDay: Date = studyDayOf(new Date()),
): HabitBookData {
  if (!isSameDay(date, nowStudyDay)) return book;
  if (!book.habits.some((h) => h.id === id)) return book;
  const key = dateKey(date);
  const current = new Set(book.done[key] ?? []);
  if (current.has(id)) current.delete(id);
  else current.add(id);
  const nextDone = { ...book.done };
  if (current.size === 0) delete nextDone[key];
  else nextDone[key] = Array.from(current);
  return { ...book, done: nextDone };
}

export function completeLinkedGoal(book: HabitBookData, id: string, date: Date): HabitBookData {
  const key = dateKey(date);
  const wd = weekdayNumber(date);
  const habit = book.habits.find((h) => h.id === id);
  if (!habit || !habitAppliesOn(habit, key, wd)) return book;
  const current = new Set(book.done[key] ?? []);
  current.add(id);
  return { ...book, done: { ...book.done, [key]: Array.from(current) } };
}

export function setHabitFocusPreset(
  book: HabitBookData,
  id: string,
  preset: GoalFocusPreset | null,
): HabitBookData {
  return {
    ...book,
    habits: book.habits.map((h) =>
      h.id === id && !h.onlyDay && !h.removedDay ? { ...h, focusPreset: preset } : h,
    ),
  };
}

export function addHabit(book: HabitBookData, name: string, date: Date): HabitBookData {
  const trimmed = cleanHabitName(name);
  if (!trimmed) return book;
  return {
    ...book,
    habits: [
      ...book.habits,
      {
        id: makeUUID(),
        name: trimmed,
        addedDay: dateKey(date),
      },
    ],
  };
}

export function addOneOffHabit(book: HabitBookData, name: string, date: Date): HabitBookData {
  const trimmed = cleanHabitName(name);
  if (!trimmed) return book;
  const key = dateKey(date);
  return {
    ...book,
    habits: [
      ...book.habits,
      {
        id: makeUUID(),
        name: trimmed,
        addedDay: key,
        onlyDay: key,
      },
    ],
  };
}

export function setHabitWeekdays(
  book: HabitBookData,
  id: string,
  weekdays: number[],
  date: Date,
): HabitBookData {
  const kept = Array.from(new Set(weekdays.filter((w) => w >= 1 && w <= 7))).sort((a, b) => a - b);
  if (kept.length === 0) return book;
  const key = dateKey(date);
  return {
    ...book,
    habits: book.habits.map((h) =>
      h.id === id ? { ...h, schedules: { ...(h.schedules ?? {}), [key]: kept } } : h,
    ),
  };
}

export function renameHabit(book: HabitBookData, id: string, newName: string, date: Date): HabitBookData {
  const trimmed = cleanHabitName(newName);
  if (!trimmed) return book;
  const key = dateKey(date);
  return {
    ...book,
    habits: book.habits.map((h) => {
      if (h.id !== id) return h;
      if (h.addedDay >= key) return { ...h, name: trimmed };
      return { ...h, renames: { ...(h.renames ?? {}), [key]: trimmed } };
    }),
  };
}

export function removeHabit(book: HabitBookData, id: string, date: Date): HabitBookData {
  const key = dateKey(date);
  const idx = book.habits.findIndex((h) => h.id === id);
  if (idx < 0) return book;
  const target = book.habits[idx];
  if (target.addedDay >= key) {
    const nextHabits = book.habits.filter((h) => h.id !== id);
    const nextDone: Record<string, string[]> = {};
    for (const [day, ids] of Object.entries(book.done)) {
      const filtered = ids.filter((x) => x !== id);
      if (filtered.length > 0) nextDone[day] = filtered;
    }
    return { habits: nextHabits, done: nextDone };
  }
  return {
    ...book,
    habits: book.habits.map((h) => (h.id === id ? { ...h, removedDay: key } : h)),
  };
}

export function moveHabit(book: HabitBookData, id: string, offset: number): HabitBookData {
  const standing = standingHabits(book);
  const from = standing.findIndex((h) => h.id === id);
  const to = from + offset;
  if (from < 0 || to < 0 || to >= standing.length) return book;
  const aIdx = book.habits.findIndex((h) => h.id === id);
  const bIdx = book.habits.findIndex((h) => h.id === standing[to].id);
  if (aIdx < 0 || bIdx < 0) return book;
  const next = [...book.habits];
  [next[aIdx], next[bIdx]] = [next[bIdx], next[aIdx]];
  return { ...book, habits: next };
}

export function clearHabitTicks(book: HabitBookData): HabitBookData {
  return { ...book, done: {} };
}

export function isHabitBookFresh(book: HabitBookData, asOf: Date = studyDayOf(new Date())): boolean {
  const key = dateKey(asOf);
  return Object.keys(book.done).length === 0 && book.habits.every((h) => h.addedDay >= key);
}

export function firstHabitDay(book: HabitBookData): Date | null {
  if (book.habits.length === 0) return null;
  let minKey = book.habits[0].addedDay;
  for (const h of book.habits) {
    if (h.addedDay < minKey) minKey = h.addedDay;
  }
  return parseDateKey(minKey);
}

export function trackedHabitDays(book: HabitBookData, today: Date): Date[] {
  const first = firstHabitDay(book);
  if (!first) return [];
  const end = startOfDay(today);
  const result: Date[] = [];
  let cursor = startOfDay(first);
  while (cursor <= end) {
    result.push(new Date(cursor.getTime()));
    cursor = addDays(cursor, 1);
  }
  return result;
}

export interface GoalTally {
  days: number;
  perfectDays: number;
  shares: number;
  percent: number | null;
  percentText: string;
}

export function habitPercent(done: number, total: number): number {
  return total > 0 ? Math.round((done / total) * 100) : 0;
}

export function tallyHabits(
  book: HabitBookData,
  days: Date[],
  isRest: (d: Date) => boolean = () => false,
): GoalTally {
  let count = 0;
  let perfectDays = 0;
  let shares = 0;
  for (const day of days) {
    if (isRest(day)) continue;
    const { done, total } = habitProgressOn(book, day);
    if (total <= 0) continue;
    count += 1;
    shares += done / total;
    if (done === total) perfectDays += 1;
  }
  const percent = count > 0 ? Math.round((shares / count) * 100) : null;
  return {
    days: count,
    perfectDays,
    shares,
    percent,
    percentText: percent !== null ? `${percent}%` : '–',
  };
}

export function tallyHabitsInInterval(
  book: HabitBookData,
  interval: DateInterval,
  today: Date,
  isRest: (d: Date) => boolean = () => false,
): GoalTally {
  const days = trackedHabitDays(book, today).filter(
    (d) => d >= interval.start && d < interval.end,
  );
  return tallyHabits(book, days, isRest);
}

export function perfectHabitWeeks(
  book: HabitBookData,
  today: Date,
  isRest: (d: Date) => boolean = () => false,
  firstWeekdayJS: number = getFirstWeekday(),
): number {
  const groups = new Map<string, { start: Date; end: Date; days: Date[] }>();
  for (const day of trackedHabitDays(book, today)) {
    const wk = weekIntervalContaining(day, firstWeekdayJS);
    const k = dateKey(wk.start);
    let g = groups.get(k);
    if (!g) {
      g = { start: wk.start, end: wk.end, days: [] };
      groups.set(k, g);
    }
    g.days.push(day);
  }
  let count = 0;
  for (const g of groups.values()) {
    if (g.end > today) continue;
    if (g.days.length !== 7) continue;
    const active = g.days.filter((d) => !isRest(d));
    if (active.length === 0) continue;
    const t = tallyHabits(book, active);
    if (t.perfectDays === active.length && t.days === active.length) count += 1;
  }
  return count;
}

export function perfectHabitStreak(
  book: HabitBookData,
  today: Date,
  isRest: (d: Date) => boolean = () => false,
): StreakInfo {
  const info: StreakInfo = { current: 0, best: 0 };
  let run = 0;
  for (const day of trackedHabitDays(book, today)) {
    if (isRest(day)) continue;
    const { done, total } = habitProgressOn(book, day);
    if (total <= 0) continue;
    if (done === total) {
      run += 1;
      info.best = Math.max(info.best, run);
    } else if (!isSameDay(day, today)) {
      run = 0;
    }
  }
  info.current = run;
  return info;
}

export function habitReminderDates(
  now: Date,
  minutesAfterMidnight: number,
  todayComplete: boolean,
  days: number = 7,
  hasGoals: (d: Date) => boolean = () => true,
): Date[] {
  const today = studyDayOf(now);
  const calendarDaysLater = minutesAfterMidnight < STUDY_DAY_RESET_HOUR * 60 ? 1 : 0;
  const result: Date[] = [];
  for (let offset = 0; offset < days; offset++) {
    if (offset === 0 && todayComplete) continue;
    const sDay = addDays(today, offset);
    if (!hasGoals(sDay)) continue;
    const calDay = addDays(sDay, calendarDaysLater);
    const time = new Date(
      calDay.getFullYear(),
      calDay.getMonth(),
      calDay.getDate(),
      Math.floor(minutesAfterMidnight / 60),
      minutesAfterMidnight % 60,
      0,
      0,
    );
    if (time > now) result.push(time);
  }
  return result;
}

export function exportHabitsCSV(book: HabitBookData, today: Date): string {
  const lines = ['date,done,total,percent,ticked,missed'];
  for (const day of trackedHabitDays(book, today)) {
    const list = habitsOnDate(book, day);
    if (list.length === 0) continue;
    const key = dateKey(day);
    const ticked = list.filter((h) => isHabitDoneOn(book, h.id, day));
    const tickedSet = new Set(ticked.map((h) => h.id));
    const missed = list.filter((h) => !tickedSet.has(h.id));
    const pct = habitPercent(ticked.length, list.length);
    const csvNames = (arr: Habit[]) =>
      '"' +
      arr.map((h) => habitNameOn(h, key).replace(/"/g, '""')).join('; ') +
      '"';
    lines.push(`${key},${ticked.length},${list.length},${pct},${csvNames(ticked)},${csvNames(missed)}`);
  }
  return lines.join('\n') + '\n';
}

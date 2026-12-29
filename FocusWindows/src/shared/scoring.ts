import {
  GoalHistoryData,
  SessionSnapshot,
  TopicChange,
  TopicTimelineData,
} from './types';
import {
  addDays,
  dateKey,
  DateInterval,
  dayIntervalContaining,
  getFirstWeekday,
  monthIntervalContaining,
  parseDateKey,
  startOfDay,
  studyDayOf,
  weekdayNumber,
  weekIntervalContaining,
  yearIntervalContaining,
} from './studyDay';

// MARK: - TopicTimeline

export class TopicTimeline {
  initialSubjectID: string | null;
  changes: TopicChange[];

  constructor(initialSubjectID: string | null, changes: TopicChange[] = []) {
    this.initialSubjectID = initialSubjectID;
    this.changes = changes.map((c) => ({ ...c }));
  }

  get latestSubjectID(): string | null {
    return this.changes.length > 0
      ? this.changes[this.changes.length - 1].subjectID
      : this.initialSubjectID;
  }

  get subjectIDs(): (string | null)[] {
    return [this.initialSubjectID, ...this.changes.map((c) => c.subjectID)];
  }

  bounds(segment: number, focused: number): [number, number] {
    const start = segment === 0 ? 0 : this.changes[segment - 1].offset;
    const end = segment === this.changes.length ? focused : this.changes[segment].offset;
    return [start, Math.max(start, end)];
  }

  correct(segment: number, subjectID: string): boolean {
    const ids = this.subjectIDs;
    if (segment < 0 || segment >= ids.length || ids[segment] === subjectID) return false;
    if (segment === 0) {
      this.initialSubjectID = subjectID;
    } else {
      this.changes[segment - 1].subjectID = subjectID;
    }
    let previous = this.initialSubjectID;
    this.changes = this.changes.filter((change) => {
      const keep = change.subjectID !== previous;
      previous = change.subjectID;
      return keep;
    });
    return true;
  }

  equals(other: TopicTimelineData): boolean {
    if (this.initialSubjectID !== other.initialSubjectID) return false;
    if (this.changes.length !== other.changes.length) return false;
    for (let i = 0; i < this.changes.length; i++) {
      if (
        this.changes[i].offset !== other.changes[i].offset ||
        this.changes[i].subjectID !== other.changes[i].subjectID
      ) {
        return false;
      }
    }
    return true;
  }

  toData(): TopicTimelineData {
    return {
      initialSubjectID: this.initialSubjectID,
      changes: this.changes.map((c) => ({ ...c })),
    };
  }
}

// MARK: - Session helpers

export function sessionStretches(s: SessionSnapshot): number[] {
  const validOffsets = s.pauseOffsets
    .filter((o) => o > 0 && o < s.focusedSeconds)
    .sort((a, b) => a - b);
  const cuts = [0, ...validOffsets, s.focusedSeconds];
  const stretches: number[] = [];
  for (let i = 1; i < cuts.length; i++) {
    const len = cuts[i] - cuts[i - 1];
    if (len > 0) stretches.push(len);
  }
  return stretches;
}

export interface ScoredSession {
  seconds: number;
  rating: number | null;
  stretches?: number[];
  plannedSeconds?: number;
}

export function sessionToScored(s: SessionSnapshot): ScoredSession {
  return {
    seconds: s.focusedSeconds,
    rating: s.rating,
    stretches: sessionStretches(s),
    plannedSeconds: s.plannedMinutes * 60,
  };
}

export function sessionContinuity(s: ScoredSession): number {
  const reference = Math.max(1, Math.min(2700, s.plannedSeconds ?? s.seconds));
  const pieces = s.stretches ?? [s.seconds];
  const weighted = pieces.reduce((acc, len) => acc + len * Math.min(1, len / reference), 0);
  return Math.min(1, weighted / Math.max(s.seconds, 1));
}

// MARK: - Scoring

export const NEUTRAL_RATING = 3.0;

export const DURATION_CURVE: [number, number][] = [
  [0, 0],
  [60, 14],
  [120, 26],
  [180, 36],
  [240, 44],
  [300, 50],
];

export const STRETCH_CURVE: [number, number][] = [
  [0, 0],
  [5, 2],
  [10, 5],
  [15, 8],
  [20, 11],
  [25, 14],
  [30, 16],
  [40, 19],
  [45, 20],
];

function interpolate(seconds: number, curve: [number, number][]): number {
  const minutes = Math.max(0, seconds) / 60;
  let prev: [number, number] = [0, 0];
  for (let i = 1; i < curve.length; i++) {
    const [limit, points] = curve[i];
    if (minutes <= limit) {
      return prev[1] + ((points - prev[1]) * (minutes - prev[0])) / (limit - prev[0]);
    }
    prev = [limit, points];
  }
  return prev[1];
}

export function durationPoints(seconds: number): number {
  return interpolate(seconds, DURATION_CURVE);
}

export function stretchPoints(seconds: number): number {
  return interpolate(seconds, STRETCH_CURVE);
}

export interface DayBreakdown {
  focusSeconds: number;
  plannedSeconds: number;
  averageRating: number;
  deepPoints: number;
  slips: number;
  timePoints: number;
  ratingPoints: number;
  slipRate: number;
  distractionPoints: number;
  completion: number;
  completionPoints: number;
  quality: number;
  multiplier: number;
  total: number;
}

export function computeDayBreakdown(sessions: ScoredSession[], slips: number): DayBreakdown | null {
  const total = sessions.reduce((acc, s) => acc + s.seconds, 0);
  if (total <= 0) return null;
  const planned = sessions.reduce((acc, s) => acc + (s.plannedSeconds ?? s.seconds), 0);
  const effectivePlanned = planned > 0 ? planned : total;
  const ratingSum = sessions.reduce(
    (acc, s) => acc + (s.rating != null ? s.rating : NEUTRAL_RATING) * s.seconds,
    0,
  );
  const deepSum = sessions.reduce((sum, s) => {
    const pieces = s.stretches ?? [s.seconds];
    return pieces.reduce((acc, len) => acc + len * stretchPoints(len), sum);
  }, 0);

  const averageRating = ratingSum / total;
  const deepPoints = deepSum / total;
  const timePoints = durationPoints(total);
  const ratingPoints = (15 * (averageRating - 1)) / 4;
  const slipRate = (slips * 3600) / total;
  const distractionPoints = 10 / (1 + slipRate);
  const completion = Math.min(1, total / effectivePlanned);
  const completionPoints = 5 * completion;
  const quality = deepPoints + ratingPoints + distractionPoints + completionPoints;
  const multiplier = Math.min(1, total / 7200);
  const rawTotal = timePoints + quality * multiplier;
  const roundedTotal = Math.min(100, Math.max(0, Math.round(rawTotal * 100) / 100));

  return {
    focusSeconds: total,
    plannedSeconds: effectivePlanned,
    averageRating,
    deepPoints,
    slips,
    timePoints,
    ratingPoints,
    slipRate,
    distractionPoints,
    completion,
    completionPoints,
    quality,
    multiplier,
    total: roundedTotal,
  };
}

export function computeDayScore(sessions: ScoredSession[], slips: number): number {
  return computeDayBreakdown(sessions, slips)?.total ?? 0;
}

// MARK: - GoalHistory

export const GOAL_HISTORY_RANGE = { min: 30, max: 720 } as const;
export const GOAL_HISTORY_STEP = 30;
const BEGINNING_KEY = '0000-00-00';

export function createGoalHistory(minutes: number = 180): GoalHistoryData {
  return {
    weekly: { [BEGINNING_KEY]: Array(7).fill(minutes) },
    overrides: {},
    rest: [],
  };
}

function weekTargetsForKey(data: GoalHistoryData, key: string): number[] {
  const keys = Object.keys(data.weekly).sort();
  let latest: string | undefined;
  for (const k of keys) {
    if (k <= key) latest = k;
  }
  const chosen = latest ?? keys[0];
  return chosen ? data.weekly[chosen] : Array(7).fill(0);
}

export function defaultTargetMinutes(data: GoalHistoryData, weekday: number, asOf: Date): number {
  const week = weekTargetsForKey(data, dateKey(asOf));
  const idx = weekday - 1;
  return idx >= 0 && idx < week.length ? week[idx] : 0;
}

export function targetMinutesOn(data: GoalHistoryData, date: Date): number {
  const key = dateKey(date);
  if (data.overrides[key] !== undefined) return data.overrides[key];
  return defaultTargetMinutes(data, weekdayNumber(date), date);
}

export function isRestDay(data: GoalHistoryData, date: Date): boolean {
  return data.rest.includes(dateKey(date));
}

export function setRestDay(data: GoalHistoryData, on: boolean, date: Date): GoalHistoryData {
  const key = dateKey(date);
  const restSet = new Set(data.rest);
  if (on) restSet.add(key);
  else restSet.delete(key);
  return { ...data, rest: Array.from(restSet).sort() };
}

export function setWeekdayTarget(
  data: GoalHistoryData,
  minutes: number,
  weekday: number,
  fromDate: Date,
): GoalHistoryData {
  const clamped = Math.min(GOAL_HISTORY_RANGE.max, Math.max(GOAL_HISTORY_RANGE.min, minutes));
  const key = dateKey(fromDate);
  const week = [...weekTargetsForKey(data, key)];
  const idx = weekday - 1;
  if (idx < 0 || idx >= week.length) return data;
  week[idx] = clamped;
  return {
    ...data,
    weekly: { ...data.weekly, [key]: week },
  };
}

export function setDateTarget(
  data: GoalHistoryData,
  minutes: number,
  date: Date,
): GoalHistoryData {
  const clamped = Math.min(GOAL_HISTORY_RANGE.max, Math.max(GOAL_HISTORY_RANGE.min, minutes));
  const key = dateKey(date);
  const usual = defaultTargetMinutes(data, weekdayNumber(date), date);
  const overrides = { ...data.overrides };
  if (clamped === usual) {
    delete overrides[key];
  } else {
    overrides[key] = clamped;
  }
  return { ...data, overrides };
}

export function isGoalHistoryFresh(data: GoalHistoryData): boolean {
  return Object.keys(data.weekly).length === 1 && Object.keys(data.overrides).length === 0 && data.rest.length === 0;
}

// MARK: - DayStats & PeriodSummary & Streaks

export interface DayStats {
  dayKey: string;
  day: Date;
  focusSeconds: number;
  sessionCount: number;
  completedCount: number;
  sessions: ScoredSession[];
  goalSeconds: number;
  slips: number;
  bySubject: Record<string, number>; // '__none__' for null
  score: number;
  isRest: boolean;
  goalMet: boolean;
  averageRating: number | null;
}

export const NO_SUBJECT_KEY = '__none__';

export function weightedRating(sessions: ScoredSession[]): number | null {
  const rated = sessions.filter((s) => s.rating != null);
  const seconds = rated.reduce((acc, s) => acc + s.seconds, 0);
  if (seconds <= 0) return null;
  const sum = rated.reduce((acc, s) => acc + (s.rating ?? 0) * s.seconds, 0);
  return sum / seconds;
}

export interface PeriodSummary {
  focusSeconds: number;
  sessions: number;
  slips: number;
  score: number;
  averageRating: number | null;
  activeDays: number;
  targetsMet: number;
  countedDays: number;
  focusSecondsPerDay: number;
  ratingPerDay: number | null;
  bySubject: Record<string, number>;
}

export interface StreakInfo {
  current: number;
  best: number;
}

export class StatsCalculator {
  readonly goalSecondsDefault: number;
  readonly goalHistory?: GoalHistoryData;
  readonly firstWeekdayJS: number;

  constructor(
    goalSeconds: number,
    goalHistory?: GoalHistoryData,
    firstWeekdayJS: number = getFirstWeekday(),
  ) {
    this.goalSecondsDefault = goalSeconds;
    this.goalHistory = goalHistory;
    this.firstWeekdayJS = firstWeekdayJS;
  }

  goalSeconds(onDay: Date): number {
    if (this.goalHistory) {
      return targetMinutesOn(this.goalHistory, onDay) * 60;
    }
    return this.goalSecondsDefault;
  }

  isRest(onDay: Date): boolean {
    return this.goalHistory ? isRestDay(this.goalHistory, onDay) : false;
  }

  dayMap(snapshots: SessionSnapshot[]): Map<string, DayStats> {
    const map = new Map<string, DayStats>();
    for (const s of snapshots) {
      const day = studyDayOf(new Date(s.startedAt));
      const key = dateKey(day);
      let stats = map.get(key);
      if (!stats) {
        const gs = this.goalSeconds(day);
        stats = {
          dayKey: key,
          day,
          focusSeconds: 0,
          sessionCount: 0,
          completedCount: 0,
          sessions: [],
          goalSeconds: gs,
          slips: 0,
          bySubject: {},
          score: 0,
          isRest: this.isRest(day),
          goalMet: false,
          averageRating: null,
        };
        map.set(key, stats);
      }
      stats.focusSeconds += s.focusedSeconds;
      stats.sessionCount += 1;
      stats.completedCount += s.completed ? 1 : 0;
      stats.sessions.push(sessionToScored(s));
      stats.slips += s.continuedSlips;
      const timeline = new TopicTimeline(s.subjectID, s.topicChanges);
      timeline.subjectIDs.forEach((topic, index) => {
        const [start, end] = timeline.bounds(index, s.focusedSeconds);
        const seconds = end - start;
        if (seconds > 0) {
          const k = topic ?? NO_SUBJECT_KEY;
          stats!.bySubject[k] = (stats!.bySubject[k] ?? 0) + seconds;
        }
      });
    }
    for (const stats of map.values()) {
      stats.score = computeDayScore(stats.sessions, stats.slips);
      stats.goalMet =
        stats.goalSeconds > 0
          ? stats.focusSeconds >= stats.goalSeconds
          : stats.focusSeconds > 0;
      stats.averageRating = weightedRating(stats.sessions);
    }
    return map;
  }

  series(interval: DateInterval, days: Map<string, DayStats>): DayStats[] {
    const result: DayStats[] = [];
    let day = startOfDay(interval.start);
    while (day < interval.end) {
      const key = dateKey(day);
      const existing = days.get(key);
      if (existing) {
        result.push({ ...existing, isRest: this.isRest(day) });
      } else {
        const gs = this.goalSeconds(day);
        result.push({
          dayKey: key,
          day: new Date(day.getTime()),
          focusSeconds: 0,
          sessionCount: 0,
          completedCount: 0,
          sessions: [],
          goalSeconds: gs,
          slips: 0,
          bySubject: {},
          score: 0,
          isRest: this.isRest(day),
          goalMet: false,
          averageRating: null,
        });
      }
      day = addDays(day, 1);
    }
    return result;
  }

  summary(interval: DateInterval, days: Map<string, DayStats>, today: Date): PeriodSummary {
    const todayStart = studyDayOf(today);
    const todayKey = dateKey(todayStart);
    const keys = Array.from(days.keys()).sort();
    const firstKey = keys.length > 0 ? keys[0] : todayKey;

    const all = this.series(interval, days);
    const summary: PeriodSummary = {
      focusSeconds: 0,
      sessions: 0,
      slips: 0,
      score: 0,
      averageRating: null,
      activeDays: 0,
      targetsMet: 0,
      countedDays: 0,
      focusSecondsPerDay: 0,
      ratingPerDay: null,
      bySubject: {},
    };
    const allSessions: ScoredSession[] = [];
    for (const d of all) {
      summary.focusSeconds += d.focusSeconds;
      summary.sessions += d.sessionCount;
      summary.slips += d.slips;
      if (d.sessionCount > 0) summary.activeDays += 1;
      allSessions.push(...d.sessions);
      for (const [k, v] of Object.entries(d.bySubject)) {
        summary.bySubject[k] = (summary.bySubject[k] ?? 0) + v;
      }
    }

    const scoredDays = all.filter(
      (d) => d.dayKey <= todayKey && d.dayKey >= firstKey && !d.isRest,
    );
    summary.countedDays = scoredDays.length;
    if (scoredDays.length > 0) {
      const scoreAvg =
        scoredDays.reduce((acc, d) => acc + d.score, 0) / scoredDays.length;
      summary.score = Math.round(scoreAvg * 100) / 100;
      summary.focusSecondsPerDay =
        scoredDays.reduce((acc, d) => acc + d.focusSeconds, 0) / scoredDays.length;
    }
    const ratingDays = scoredDays.filter(
      (d) => d.sessionCount === 0 || d.averageRating != null,
    );
    if (scoredDays.some((d) => d.averageRating != null) && ratingDays.length > 0) {
      summary.ratingPerDay =
        ratingDays.reduce((acc, d) => acc + (d.averageRating ?? 0), 0) /
        ratingDays.length;
    }
    summary.targetsMet = scoredDays.filter(
      (d) => d.sessionCount > 0 && d.goalMet,
    ).length;
    summary.averageRating = weightedRating(allSessions);
    return summary;
  }

  goalMet(seconds: number, onDay: Date): boolean {
    const goal = this.goalSeconds(onDay);
    return goal > 0 ? seconds >= goal : seconds > 0;
  }

  streak(dayTotals: Map<string, number>, today: Date): StreakInfo {
    const metKeys = new Set<string>();
    for (const [key, secs] of dayTotals.entries()) {
      const d = parseDateKey(key);
      if (d && this.goalMet(secs, d)) {
        metKeys.add(key);
      }
    }

    const info: StreakInfo = { current: 0, best: 0 };
    const todayStart = studyDayOf(today);
    const todayKey = dateKey(todayStart);

    let cursor =
      metKeys.has(todayKey) || this.isRest(todayStart)
        ? todayStart
        : addDays(todayStart, -1);

    let safety = 0;
    while ((metKeys.has(dateKey(cursor)) || this.isRest(cursor)) && safety < 5000) {
      if (metKeys.has(dateKey(cursor))) info.current += 1;
      cursor = addDays(cursor, -1);
      safety++;
    }

    const connects = (a: Date, b: Date): boolean => {
      let day = addDays(a, 1);
      while (day < b) {
        if (!this.isRest(day)) return false;
        day = addDays(day, 1);
      }
      return true;
    };

    const sortedMet = Array.from(metKeys)
      .sort()
      .map((k) => parseDateKey(k)!)
      .filter(Boolean);

    let run = 0;
    let previous: Date | null = null;
    for (const day of sortedMet) {
      if (previous && connects(previous, day)) {
        run += 1;
      } else {
        run = 1;
      }
      info.best = Math.max(info.best, run);
      previous = day;
    }
    info.best = Math.max(info.best, info.current);
    return info;
  }

  interval(kind: 'day' | 'week' | 'month' | 'year', date: Date): DateInterval {
    switch (kind) {
      case 'day':
        return dayIntervalContaining(date);
      case 'week':
        return weekIntervalContaining(date, this.firstWeekdayJS);
      case 'month':
        return monthIntervalContaining(date);
      case 'year':
        return yearIntervalContaining(date);
    }
  }
}

// MARK: - DomainRules (mirrors extension/shared/domain.js)

export function normalizeDomain(input: string): string | null {
  let s = input.trim().toLowerCase();
  const schemeIdx = s.indexOf('://');
  if (schemeIdx >= 0) s = s.slice(schemeIdx + 3);
  const cutMatch = s.search(/[/?#]/);
  if (cutMatch >= 0) s = s.slice(0, cutMatch);
  const colonIdx = s.lastIndexOf(':');
  if (colonIdx >= 0) s = s.slice(0, colonIdx);
  if (s.startsWith('www.')) s = s.slice(4);
  while (s.endsWith('.')) s = s.slice(0, -1);
  if (!s.includes('.') || s.startsWith('.') || s.length > 253) return null;
  if (!/^[a-z0-9.-]+$/.test(s)) return null;
  return s;
}

export function hostMatchesDomain(host: string, domain: string): boolean {
  const h = normalizeDomain(host);
  const d = normalizeDomain(domain);
  if (!h || !d) return false;
  return h === d || h.endsWith('.' + d);
}

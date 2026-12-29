import { FocusGap, SessionSnapshot, SlipKind, WeeklyTargetsData } from './types';
import {
  addDays,
  dateKey,
  DateInterval,
  getFirstWeekday,
  startOfDay,
  STUDY_DAY_RESET_HOUR,
  studyDayOf,
  weekIntervalContaining,
} from './studyDay';
import {
  DayStats,
  NEUTRAL_RATING,
  PeriodSummary,
  sessionContinuity,
  sessionToScored,
  StatsCalculator,
} from './scoring';

// MARK: - WeeklyTargets

export function createWeeklyTargets(): WeeklyTargetsData {
  return { changes: {} };
}

export function isWeeklyTargetsEmpty(data: WeeklyTargetsData): boolean {
  return Object.keys(data.changes).length === 0;
}

export function setWeeklyTopicTarget(
  data: WeeklyTargetsData,
  subjectID: string,
  minutes: number,
  onDay: Date,
  firstWeekdayJS: number = getFirstWeekday(),
): WeeklyTargetsData {
  const wk = dateKey(weekIntervalContaining(onDay, firstWeekdayJS).start);
  const clamped = Math.min(7 * 24 * 60, Math.max(0, minutes));
  return {
    changes: {
      ...data.changes,
      [wk]: {
        ...(data.changes[wk] ?? {}),
        [subjectID]: clamped,
      },
    },
  };
}

export function weeklyTopicMinutes(
  data: WeeklyTargetsData,
  subjectID: string,
  onDay: Date,
  firstWeekdayJS: number = getFirstWeekday(),
): number {
  const wk = dateKey(weekIntervalContaining(onDay, firstWeekdayJS).start);
  const keys = Object.keys(data.changes)
    .filter((k) => k <= wk && data.changes[k]?.[subjectID] !== undefined)
    .sort();
  if (keys.length === 0) return 0;
  return data.changes[keys[keys.length - 1]][subjectID] ?? 0;
}

export function weeklyTopicSecondsMap(
  data: WeeklyTargetsData,
  onDay: Date,
  firstWeekdayJS: number = getFirstWeekday(),
): Record<string, number> {
  const wk = dateKey(weekIntervalContaining(onDay, firstWeekdayJS).start);
  const result: Record<string, number> = {};
  for (const key of Object.keys(data.changes).sort()) {
    if (key > wk) break;
    for (const [id, val] of Object.entries(data.changes[key] ?? {})) {
      if (val > 0) result[id] = val * 60;
      else delete result[id];
    }
  }
  return result;
}

export function weeklyTopicProgress(
  sessions: SessionSnapshot[],
  onDay: Date,
  firstWeekdayJS: number = getFirstWeekday(),
): Record<string, number> {
  const calc = new StatsCalculator(0, undefined, firstWeekdayJS);
  const week = calc.interval('week', onDay);
  const rows = sessions.filter((s) => studyDayOf(new Date(s.startedAt)) >= week.start);
  return calc.summary(week, calc.dayMap(rows), onDay).bySubject;
}

// MARK: - FocusHour (Hourly Insights)

export interface FocusHourBucket {
  id: number; // 0..23
  count: number;
  rated: number;
  seconds: number;
  slips: number;
  estimated: boolean;
  days: number;
  rating: number | null;
  completion: number;
  continuity: number;
  dailyMinutes: number;
  eligible: boolean;
  quality: number;
}

export function computeFocusHourBuckets(sessions: SessionSnapshot[]): FocusHourBucket[] {
  interface MutableBucket {
    id: number;
    count: number;
    rated: number;
    seconds: number;
    slips: number;
    estimated: boolean;
    dates: Set<string>;
    ratedSeconds: number;
    ratingSum: number;
    completedSeconds: number;
    continuitySeconds: number;
  }

  const hours = new Map<number, MutableBucket>();

  for (const row of sessions) {
    if (row.focusedSeconds <= 0) continue;
    const touched = new Set<number>();
    const continuity = sessionContinuity(sessionToScored(row));
    const startedMs = new Date(row.startedAt).getTime();
    const endedMs = new Date(row.endedAt).getTime();
    const elapsed = (endedMs - startedMs) / 1000;
    const estimated = !row.gaps && elapsed > row.focusedSeconds + 0.01;

    const cuts = row.pauseOffsets
      .filter((o) => o > 0 && o < row.focusedSeconds)
      .sort((a, b) => a - b);
    const gapLength = Math.max(0, elapsed - row.focusedSeconds) / Math.max(1, cuts.length);
    const gaps: FocusGap[] = row.gaps ?? cuts.map((o) => ({ offset: o, duration: gapLength }));
    const scale = estimated && cuts.length === 0 ? elapsed / row.focusedSeconds : 1;

    let startMs = startedMs;
    let offset = 0;

    for (const gap of [...gaps, { offset: row.focusedSeconds, duration: 0 }]) {
      const stop = Math.min(row.focusedSeconds, Math.max(offset, gap.offset));
      const endMs = startMs + (stop - offset) * scale * 1000;
      while (startMs < endMs) {
        const startDate = new Date(startMs);
        const hour = startDate.getHours();
        const boundaryDate = new Date(
          startDate.getFullYear(),
          startDate.getMonth(),
          startDate.getDate(),
          hour + 1,
          0,
          0,
          0,
        );
        const boundaryMs = boundaryDate.getTime();
        const nextMs = boundaryMs > startMs ? Math.min(boundaryMs, endMs) : endMs;
        const seconds = (nextMs - startMs) / 1000 / scale;

        let bucket = hours.get(hour);
        if (!bucket) {
          bucket = {
            id: hour,
            count: 0,
            rated: 0,
            seconds: 0,
            slips: 0,
            estimated: false,
            dates: new Set<string>(),
            ratedSeconds: 0,
            ratingSum: 0,
            completedSeconds: 0,
            continuitySeconds: 0,
          };
          hours.set(hour, bucket);
        }

        const first = !touched.has(hour);
        if (first) {
          touched.add(hour);
          bucket.count += 1;
        }
        bucket.seconds += seconds;
        bucket.dates.add(dateKey(startOfDay(startDate)));
        bucket.estimated = bucket.estimated || estimated;
        bucket.continuitySeconds += seconds * continuity;
        if (row.completed) bucket.completedSeconds += seconds;
        if (row.rating != null) {
          if (first) bucket.rated += 1;
          bucket.ratedSeconds += seconds;
          bucket.ratingSum += row.rating * seconds;
        }
        startMs = nextMs;
      }
      startMs = endMs + gap.duration * 1000;
      offset = stop;
    }

    for (const slip of row.responses) {
      if (slip.continued && slip.needed !== true) {
        const hour = new Date(slip.at).getHours();
        if (touched.has(hour)) {
          const b = hours.get(hour);
          if (b) b.slips += 1;
        }
      }
    }
  }

  return Array.from(hours.values())
    .sort((a, b) => a.id - b.id)
    .map((b) => {
      const days = b.dates.size;
      const rating = b.ratedSeconds > 0 ? b.ratingSum / b.ratedSeconds : null;
      const completion = b.completedSeconds / b.seconds;
      const continuity = b.continuitySeconds / b.seconds;
      const dailyMinutes = b.seconds / 60 / Math.max(1, days);
      const eligible =
        b.seconds >= 3600 && b.ratedSeconds >= 1800 && days >= 2 && b.rated >= 2;
      const weightedRating =
        (b.ratingSum + (b.seconds - b.ratedSeconds) * NEUTRAL_RATING) / b.seconds;
      const performance =
        completion + 2 * continuity + 1 / (1 + (b.slips * 3600) / b.seconds);
      const quality =
        (4 * weightedRating) / 5 + performance + 2 * Math.min(1, dailyMinutes / 45);
      return {
        id: b.id,
        count: b.count,
        rated: b.rated,
        seconds: b.seconds,
        slips: b.slips,
        estimated: b.estimated,
        days,
        rating,
        completion,
        continuity,
        dailyMinutes,
        eligible,
        quality,
      };
    });
}

// MARK: - DistractionReport

export type ResponseFilter = 'all' | 'apps' | 'sites';

export interface DistractionSource {
  id: string;
  kind: SlipKind;
  target: string;
  count: number;
}

export interface DistractionWeek {
  weekStart: Date;
  weekKey: string;
  count: number;
}

export interface DistractionReport {
  sources: DistractionSource[];
  weeks: DistractionWeek[];
  needed: number;
  returned: number;
  slips: number;
  rate: number | null;
}

export function computeDistractionReport(
  rows: SessionSnapshot[],
  filter: ResponseFilter,
  start: Date,
  throughToday: Date,
  firstWeekdayJS: number = getFirstWeekday(),
): DistractionReport {
  const weekOf = (d: Date) => weekIntervalContaining(d, firstWeekdayJS).start;
  const counts = new Map<string, number>();
  const bySource = new Map<string, DistractionSource>();
  let needed = 0;
  let returned = 0;
  let slips = 0;

  for (const row of rows) {
    if (!row.responses || row.responses.length === 0) continue;
    const wkKey = dateKey(weekOf(studyDayOf(new Date(row.startedAt))));
    for (const event of row.responses) {
      if (filter === 'apps' && event.kind !== 'app') continue;
      if (filter === 'sites' && event.kind === 'app') continue;
      if (event.needed === true) {
        needed += 1;
        continue;
      }
      if (!event.continued) {
        returned += 1;
        continue;
      }
      slips += 1;
      counts.set(wkKey, (counts.get(wkKey) ?? 0) + 1);
      const id = `${event.kind}:${event.target}`;
      const existing = bySource.get(id);
      if (existing) existing.count += 1;
      else bySource.set(id, { id, kind: event.kind, target: event.target, count: 1 });
    }
  }

  const seconds = rows.reduce((acc, r) => acc + r.focusedSeconds, 0);
  const rate = seconds > 0 ? (slips * 3600) / seconds : null;
  const sources = Array.from(bySource.values()).sort((a, b) =>
    a.count === b.count ? a.id.localeCompare(b.id) : b.count - a.count,
  );

  const weeks: DistractionWeek[] = [];
  let cursor = weekOf(start);
  const endBound = startOfDay(throughToday);
  let safety = 0;
  while (cursor <= endBound && safety < 600) {
    const k = dateKey(cursor);
    weeks.push({ weekStart: new Date(cursor.getTime()), weekKey: k, count: counts.get(k) ?? 0 });
    cursor = addDays(cursor, 7);
    safety++;
  }

  return { sources, weeks, needed, returned, slips, rate };
}

export function filterSessionsDuring(
  sessions: SessionSnapshot[],
  interval: DateInterval,
): SessionSnapshot[] {
  const boundary = (day: Date) =>
    new Date(day.getFullYear(), day.getMonth(), day.getDate(), STUDY_DAY_RESET_HOUR, 0, 0, 0);
  const startMs = boundary(interval.start).getTime();
  const endMs = boundary(interval.end).getTime();
  return sessions.filter((s) => {
    const t = new Date(s.startedAt).getTime();
    return t >= startMs && t < endMs;
  });
}

export function previousWeekToDateSummary(
  calc: StatsCalculator,
  sessions: SessionSnapshot[],
  now: Date,
): PeriodSummary {
  const cutoff = new Date(now.getTime() - 7 * 24 * 3600 * 1000);
  const day = studyDayOf(cutoff);
  const week = calc.interval('week', day);
  const end = addDays(day, 1);
  const window: DateInterval = { start: week.start, end };
  const rows = filterSessionsDuring(sessions, window).filter(
    (s) => new Date(s.endedAt).getTime() <= cutoff.getTime(),
  );
  const days = calc.dayMap(rows);
  if (sessions.length > 0) {
    const firstDay = studyDayOf(new Date(sessions[0].startedAt));
    if (firstDay < week.start) {
      const k = dateKey(firstDay);
      if (!days.has(k)) {
        const empty: DayStats = {
          dayKey: k,
          day: firstDay,
          focusSeconds: 0,
          sessionCount: 0,
          completedCount: 0,
          sessions: [],
          goalSeconds: calc.goalSeconds(firstDay),
          slips: 0,
          bySubject: {},
          score: 0,
          isRest: calc.isRest(firstDay),
          goalMet: false,
          averageRating: null,
        };
        days.set(k, empty);
      }
    }
  }
  return calc.summary(window, days, cutoff);
}

import { describe, expect, it } from 'vitest';
import {
  computeDayBreakdown,
  computeDayScore,
  createGoalHistory,
  durationPoints,
  hostMatchesDomain,
  normalizeDomain,
  setDateTarget,
  setRestDay,
  setWeekdayTarget,
  StatsCalculator,
  stretchPoints,
  targetMinutesOn,
} from '../src/shared/scoring';
import { dateKey, studyDayOf } from '../src/shared/studyDay';
import { steppedLength, SESSION_RANGE } from '../src/shared/preferences';

describe('Scoring & StudyDay', () => {
  it('computes graduated duration curve points accurately', () => {
    expect(durationPoints(0)).toBe(0);
    expect(durationPoints(60 * 60)).toBeCloseTo(14, 5);
    expect(durationPoints(120 * 60)).toBeCloseTo(26, 5);
    expect(durationPoints(180 * 60)).toBeCloseTo(36, 5);
    expect(durationPoints(240 * 60)).toBeCloseTo(44, 5);
    expect(durationPoints(300 * 60)).toBeCloseTo(50, 5);
    expect(durationPoints(400 * 60)).toBeCloseTo(50, 5); // capped at 5h
  });

  it('computes stretch curve points accurately', () => {
    expect(stretchPoints(0)).toBe(0);
    expect(stretchPoints(5 * 60)).toBeCloseTo(2, 5);
    expect(stretchPoints(20 * 60)).toBeCloseTo(11, 5);
    expect(stretchPoints(45 * 60)).toBeCloseTo(20, 5);
    expect(stretchPoints(60 * 60)).toBeCloseTo(20, 5);
  });

  it('scores a perfect 5-hour day at 100', () => {
    const score = computeDayScore(
      [
        { seconds: 5 * 3600, rating: 5, stretches: [5 * 3600], plannedSeconds: 5 * 3600 },
      ],
      0,
    );
    expect(score).toBe(100);
  });

  it('applies quality multiplier below 2 hours and neutral rating 3 for unrated sessions', () => {
    const bd = computeDayBreakdown(
      [{ seconds: 3600, rating: null, stretches: [3600], plannedSeconds: 3600 }],
      0,
    );
    expect(bd).not.toBeNull();
    expect(bd!.multiplier).toBeCloseTo(0.5, 5);
    expect(bd!.averageRating).toBeCloseTo(3, 5);
    expect(bd!.ratingPoints).toBeCloseTo(7.5, 5);
    expect(bd!.total).toBeCloseTo(14 + (20 + 7.5 + 10 + 5) * 0.5, 2);
  });

  it('resets study day at 4 AM', () => {
    const lateNight = new Date(2026, 11, 10, 2, 30, 0);
    const earlyMorning = new Date(2026, 11, 10, 4, 0, 0);
    expect(dateKey(studyDayOf(lateNight))).toBe('2026-12-09');
    expect(dateKey(studyDayOf(earlyMorning))).toBe('2026-12-10');
  });

  it('handles GoalHistory weekday versioning, single-day overrides, and rest days', () => {
    const d1 = new Date(2026, 11, 7); // Monday (weekday 2)
    const d2 = new Date(2026, 11, 14); // Next Monday
    let h = createGoalHistory(180);
    h = setWeekdayTarget(h, 240, 2, d2);
    expect(targetMinutesOn(h, d1)).toBe(180);
    expect(targetMinutesOn(h, d2)).toBe(240);

    h = setDateTarget(h, 120, d2);
    expect(targetMinutesOn(h, d2)).toBe(120);

    h = setRestDay(h, true, d2);
    const calc = new StatsCalculator(180 * 60, h);
    expect(calc.isRest(d2)).toBe(true);
  });

  it('preserves streak across rest days and before today ends', () => {
    let h = createGoalHistory(60);
    const d1 = new Date(2026, 11, 10);
    const d2 = new Date(2026, 11, 11);
    const d3 = new Date(2026, 11, 12);
    h = setRestDay(h, true, d2);
    const calc = new StatsCalculator(60 * 60, h);
    const totals = new Map<string, number>([
      [dateKey(d1), 3600],
    ]);
    // d3 (today) hasn't met target yet, d2 is rest, d1 met -> streak is 1
    const st = calc.streak(totals, new Date(2026, 11, 12, 12, 0, 0));
    expect(st.current).toBe(1);
    expect(st.best).toBe(1);
  });

  it('normalizes and matches domains without matching look-alikes', () => {
    expect(normalizeDomain('https://www.Facebook.com/path?x=1')).toBe('facebook.com');
    expect(hostMatchesDomain('m.facebook.com', 'facebook.com')).toBe(true);
    expect(hostMatchesDomain('notfacebook.com', 'facebook.com')).toBe(false);
    expect(normalizeDomain('not a domain')).toBeNull();
  });

  it('steps lengths in 5-minute multiples', () => {
    expect(steppedLength(47, 1, SESSION_RANGE)).toBe(50);
    expect(steppedLength(47, -1, SESSION_RANGE)).toBe(45);
    expect(steppedLength(50, 1, SESSION_RANGE)).toBe(55);
  });
});

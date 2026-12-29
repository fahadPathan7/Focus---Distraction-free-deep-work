import React, { useEffect, useMemo, useState } from 'react';
import {
  Activity,
  Award,
  Calendar,
  CalendarDays,
  CalendarRange,
  CheckCircle2,
  ChevronLeft,
  ChevronRight,
  Clock,
  Sparkles,
  X,
} from 'lucide-react';
import { AppStatePayload } from '../../shared/types';
import {
  computeDayBreakdown,
  DayStats,
  NO_SUBJECT_KEY,
  StatsCalculator,
  targetMinutesOn,
  TopicTimeline,
} from '../../shared/scoring';
import {
  goalDayStatus,
  habitNameOn,
  habitPercent,
  habitProgressOn,
  habitsOnDate,
  isHabitDoneOn,
  perfectHabitStreak,
  perfectHabitWeeks,
  tallyHabitsInInterval,
} from '../../shared/habits';
import {
  computeDistractionReport,
  computeFocusHourBuckets,
  filterSessionsDuring,
  previousWeekToDateSummary,
  ResponseFilter,
  weeklyTopicSecondsMap,
} from '../../shared/insights';
import {
  addDays,
  dateKey,
  monthIntervalContaining,
  studyDayOf,
  WEEKDAY_LETTER,
  weekIntervalContaining,
  yearIntervalContaining,
} from '../../shared/studyDay';
import {
  fmtDuration,
  fmtHours,
  fmtRating,
  fmtScore,
  subjectColorVar,
} from '../../shared/format';
import { ProgressRing } from '../components/ProgressRing';
import { FocusBarChart, TopicBars, YearHeatmap } from '../components/Charts';

type StatsTab = 'today' | 'week' | 'month' | 'year' | 'goals' | 'records' | 'insights';

const TABS: StatsTab[] = ['today', 'week', 'month', 'year', 'goals', 'records', 'insights'];

interface Props {
  state: AppStatePayload;
  now: Date;
  initialTab?: string;
}

export const StatsView: React.FC<Props> = ({ state, now, initialTab }) => {
  const [tab, setTab] = useState<StatsTab>(
    TABS.includes(initialTab as StatsTab) ? (initialTab as StatsTab) : 'today',
  );
  const [offset, setOffset] = useState(0); // 0 = current period, -1 = previous, etc.
  const [expandedFormula, setExpandedFormula] = useState<string | null>(null);
  const [selectedGoalDay, setSelectedGoalDay] = useState<string | null>(null);
  const [recordsSub, setRecordsSub] = useState<'focus' | 'goals'>('focus');
  const [insightsRange, setInsightsRange] = useState<7 | 30 | 90 | 0>(30);
  const [distractionFilter, setDistractionFilter] = useState<ResponseFilter>('all');

  const { snapshots, subjects, preferences } = state;
  const activeSubjects = useMemo(
    () => subjects.filter((s) => !s.isArchived).sort((a, b) => a.sortIndex - b.sortIndex),
    [subjects],
  );

  const today = useMemo(() => studyDayOf(now), [dateKey(studyDayOf(now))]);
  const todayKey = dateKey(today);

  const calc = useMemo(
    () => new StatsCalculator(180 * 60, preferences.goalHistory),
    [preferences.goalHistory],
  );
  const daysMap = useMemo(() => calc.dayMap(snapshots), [calc, snapshots]);
  const dayTotals = useMemo(() => {
    const m = new Map<string, number>();
    for (const [k, d] of daysMap.entries()) m.set(k, d.focusSeconds);
    return m;
  }, [daysMap]);

  // Keyboard shortcuts: Ctrl+1..7, ArrowLeft/Right
  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      if ((e.ctrlKey || e.metaKey) && e.key >= '1' && e.key <= '7') {
        e.preventDefault();
        setTab(TABS[Number(e.key) - 1]);
        setOffset(0);
      } else if (e.key === 'ArrowLeft' && ['today', 'week', 'month', 'year', 'goals'].includes(tab)) {
        setOffset((o) => o - 1);
      } else if (e.key === 'ArrowRight' && offset < 0) {
        setOffset((o) => Math.min(0, o + 1));
      }
    };
    window.addEventListener('keydown', onKey);
    return () => window.removeEventListener('keydown', onKey);
  }, [tab, offset]);

  // Anchor date for current tab + offset
  const anchorDate = useMemo(() => {
    if (tab === 'today') return addDays(today, offset);
    if (tab === 'week') return addDays(today, offset * 7);
    if (tab === 'month' || tab === 'goals') {
      return new Date(today.getFullYear(), today.getMonth() + offset, 1);
    }
    if (tab === 'year') {
      return new Date(today.getFullYear() + offset, 0, 1);
    }
    return today;
  }, [tab, offset, today]);

  const periodTitle = useMemo(() => {
    if (tab === 'today') {
      return offset === 0
        ? 'Today'
        : anchorDate.toLocaleDateString(undefined, { weekday: 'short', month: 'short', day: 'numeric', year: 'numeric' });
    }
    if (tab === 'week') {
      const wk = calc.interval('week', anchorDate);
      const endInc = addDays(wk.end, -1);
      return `${wk.start.toLocaleDateString(undefined, { month: 'short', day: 'numeric' })} – ${endInc.toLocaleDateString(undefined, { month: 'short', day: 'numeric', year: 'numeric' })}`;
    }
    if (tab === 'month' || tab === 'goals') {
      return anchorDate.toLocaleDateString(undefined, { month: 'long', year: 'numeric' });
    }
    if (tab === 'year') return String(anchorDate.getFullYear());
    if (tab === 'records') return 'Records & Reports';
    return 'Study Insights';
  }, [tab, offset, anchorDate, calc]);

  const subjectName = (id: string | null | undefined) =>
    subjects.find((s) => s.id === id)?.name ?? 'No topic';

  const navItem = (id: StatsTab, label: string, Icon: React.FC<{ size?: number }>) => (
    <button
      key={id}
      onClick={() => {
        setTab(id);
        setOffset(0);
      }}
      style={{
        display: 'flex',
        alignItems: 'center',
        gap: 8,
        padding: '7px 10px',
        borderRadius: 8,
        width: '100%',
        textAlign: 'left',
        fontWeight: tab === id ? 600 : 500,
        background: tab === id ? 'var(--accent-soft)' : 'transparent',
        color: tab === id ? 'var(--accent)' : 'var(--text)',
      }}
    >
      <Icon size={15} />
      <span>{label}</span>
    </button>
  );

  return (
    <div style={{ display: 'flex', height: '100%', width: '100%', overflow: 'hidden' }}>
      {/* Sidebar */}
      <aside
        style={{
          width: 184,
          borderRight: '1px solid var(--border)',
          padding: '14px 10px',
          display: 'flex',
          flexDirection: 'column',
          gap: 4,
          background: 'var(--bg-card)',
        }}
      >
        {navItem('today', 'Today', Clock)}
        {navItem('week', 'Week', CalendarDays)}
        {navItem('month', 'Month', Calendar)}
        {navItem('year', 'Year', CalendarRange)}
        <div className="divider" style={{ margin: '6px 0' }} />
        {navItem('goals', 'Goals', CheckCircle2)}
        <div className="divider" style={{ margin: '6px 0' }} />
        {navItem('records', 'Records', Award)}
        {navItem('insights', 'Insights', Sparkles)}
      </aside>

      {/* Main Content */}
      <main style={{ flex: 1, display: 'flex', flexDirection: 'column', overflow: 'hidden' }}>
        {/* Toolbar */}
        <header
          style={{
            display: 'flex',
            alignItems: 'center',
            justifyContent: 'space-between',
            padding: '12px 20px',
            borderBottom: '1px solid var(--border)',
          }}
        >
          <h1 style={{ fontSize: 16, fontWeight: 600 }}>{periodTitle}</h1>
          {['today', 'week', 'month', 'year', 'goals'].includes(tab) && (
            <div style={{ display: 'flex', alignItems: 'center', gap: 4 }}>
              <button className="btn-icon" onClick={() => setOffset((o) => o - 1)} title="Previous (←)">
                <ChevronLeft size={16} />
              </button>
              <button
                className="btn-secondary"
                style={{ padding: '4px 10px', fontSize: 12 }}
                disabled={offset === 0}
                onClick={() => setOffset(0)}
              >
                Today
              </button>
              <button
                className="btn-icon"
                disabled={offset >= 0}
                onClick={() => setOffset((o) => Math.min(0, o + 1))}
                title="Next (→)"
              >
                <ChevronRight size={16} />
              </button>
            </div>
          )}
        </header>

        {/* Scrollable body */}
        <div style={{ flex: 1, overflowY: 'auto', padding: 20, display: 'flex', flexDirection: 'column', gap: 16 }}>
          {/* TODAY */}
          {tab === 'today' && (() => {
            const key = dateKey(anchorDate);
            const dayInterval = calc.interval('day', anchorDate);
            const daySessions = filterSessionsDuring(snapshots, dayInterval);
            const stats: DayStats = daysMap.get(key) ?? {
              dayKey: key,
              day: anchorDate,
              focusSeconds: 0,
              sessionCount: 0,
              completedCount: 0,
              sessions: [],
              goalSeconds: targetMinutesOn(preferences.goalHistory, anchorDate) * 60,
              slips: 0,
              bySubject: {},
              score: 0,
              isRest: calc.isRest(anchorDate),
              goalMet: false,
              averageRating: null,
            };
            const breakdown = computeDayBreakdown(stats.sessions, stats.slips);
            const pauseCount = daySessions.reduce((a, s) => a + s.pauseOffsets.length, 0);
            const longestStretch = daySessions.reduce((best, s) => {
              const cuts = [0, ...s.pauseOffsets.filter((o) => o > 0 && o < s.focusedSeconds).sort((a, b) => a - b), s.focusedSeconds];
              for (let i = 1; i < cuts.length; i++) best = Math.max(best, cuts[i] - cuts[i - 1]);
              return best;
            }, 0);
            const isToday = key === todayKey;

            return (
              <>
                <div style={{ display: 'grid', gridTemplateColumns: '240px 1fr', gap: 14 }}>
                  <div className="card" style={{ display: 'flex', flexDirection: 'column', alignItems: 'center', gap: 10, padding: 18 }}>
                    <ProgressRing
                      progress={stats.goalSeconds > 0 ? stats.focusSeconds / stats.goalSeconds : 0}
                      size={128}
                      strokeWidth={9}
                      color={stats.isRest ? 'var(--text-tertiary)' : stats.goalMet ? 'var(--green)' : 'var(--accent)'}
                    >
                      <div className="tabular" style={{ fontSize: 20, fontWeight: 600 }}>
                        {fmtDuration(stats.focusSeconds)}
                      </div>
                      <div className="tabular" style={{ fontSize: 11, color: 'var(--text-secondary)' }}>
                        of {fmtDuration(stats.goalSeconds)}
                      </div>
                    </ProgressRing>
                    <span
                      className="pill"
                      style={{
                        background: stats.isRest
                          ? 'var(--bg-subtle)'
                          : stats.goalMet
                            ? 'var(--green-soft)'
                            : 'var(--bg-subtle)',
                        color: stats.isRest
                          ? 'var(--text-secondary)'
                          : stats.goalMet
                            ? 'var(--green)'
                            : 'var(--text-secondary)',
                      }}
                    >
                      {stats.isRest ? 'Rest day' : stats.goalMet ? 'Target met' : 'Target not met'}
                    </span>

                    {isToday && (
                      <label style={{ display: 'flex', alignItems: 'center', gap: 8, fontSize: 12, marginTop: 4, cursor: 'pointer' }}>
                        <span>Rest day</span>
                        <button
                          className={`switch ${stats.isRest ? 'on' : ''}`}
                          onClick={() => window.focusAPI.setRestToday(!stats.isRest)}
                          aria-label="Toggle rest day"
                        />
                      </label>
                    )}
                  </div>

                  <div style={{ display: 'grid', gridTemplateColumns: 'repeat(3, 1fr)', gap: 10 }}>
                    <MetricCard label="Day score" value={fmtScore(stats.score)} sub="out of 100" />
                    <MetricCard label="Avg rating" value={fmtRating(stats.averageRating)} sub="out of 5" />
                    <MetricCard label="Slips" value={String(stats.slips)} sub="distractions" />
                    <MetricCard label="Pauses" value={String(pauseCount)} sub="≥ 1 min" />
                    <MetricCard label="Longest stretch" value={fmtDuration(longestStretch)} sub="unbroken" />
                    <MetricCard label="Sessions" value={String(stats.sessionCount)} sub={`${stats.completedCount} complete`} />
                  </div>
                </div>

                {/* Score breakdown */}
                {breakdown && (
                  <div className="card" style={{ display: 'flex', flexDirection: 'column', gap: 8 }}>
                    <div className="section-label">Score breakdown (click any row for formula)</div>
                    {[
                      {
                        key: 'duration',
                        label: 'Focus duration',
                        val: `${fmtScore(breakdown.timePoints)} / 50`,
                        detail: `Graduated hourly credit (14, 12, 10, 8, 6 pts/hr) for ${fmtDuration(breakdown.focusSeconds)}.`,
                      },
                      {
                        key: 'deep',
                        label: 'Deep focus',
                        val: `${fmtScore(breakdown.deepPoints)} / 20`,
                        detail: 'Weighted average of unbroken stretch points (0–45 min curve).',
                      },
                      {
                        key: 'rating',
                        label: 'Rating',
                        val: `${fmtScore(breakdown.ratingPoints)} / 15`,
                        detail: `15 × (${breakdown.averageRating.toFixed(2)} − 1) / 4 (unrated minutes count as 3/5).`,
                      },
                      {
                        key: 'distraction',
                        label: 'Distraction-free',
                        val: `${fmtScore(breakdown.distractionPoints)} / 10`,
                        detail: `10 / (1 + ${breakdown.slipRate.toFixed(2)} slips/hr).`,
                      },
                      {
                        key: 'completion',
                        label: 'Completion',
                        val: `${fmtScore(breakdown.completionPoints)} / 5`,
                        detail: `5 × min(1, ${fmtDuration(breakdown.focusSeconds)} / ${fmtDuration(breakdown.plannedSeconds)}).`,
                      },
                    ].map((row) => (
                      <div key={row.key}>
                        <button
                          style={{
                            display: 'flex',
                            justifyContent: 'space-between',
                            width: '100%',
                            padding: '5px 6px',
                            borderRadius: 6,
                            background: expandedFormula === row.key ? 'var(--bg-subtle)' : 'transparent',
                          }}
                          onClick={() => setExpandedFormula(expandedFormula === row.key ? null : row.key)}
                        >
                          <span>{row.label}</span>
                          <span className="tabular" style={{ fontWeight: 600 }}>{row.val}</span>
                        </button>
                        {expandedFormula === row.key && (
                          <div style={{ fontSize: 11, color: 'var(--text-secondary)', padding: '2px 6px 6px' }}>
                            {row.detail}
                          </div>
                        )}
                      </div>
                    ))}
                    <div className="divider" />
                    <div style={{ display: 'flex', justifyContent: 'space-between', fontSize: 12, color: 'var(--text-secondary)' }}>
                      <span>Quality multiplier ({Math.round(breakdown.multiplier * 100)}% of 2h)</span>
                      <span className="tabular" style={{ fontWeight: 700, color: 'var(--text)' }}>
                        Total: {fmtScore(breakdown.total)}
                      </span>
                    </div>
                  </div>
                )}

                {/* Sessions list */}
                <div className="card" style={{ display: 'flex', flexDirection: 'column', gap: 8 }}>
                  <div className="section-label">Sessions</div>
                  {daySessions.length === 0 ? (
                    <div style={{ color: 'var(--text-secondary)', fontSize: 12, padding: '8px 0' }}>
                      No sessions recorded for this day.
                    </div>
                  ) : (
                    daySessions.map((s) => {
                      const tl = new TopicTimeline(s.subjectID, s.topicChanges);
                      const startStr = new Date(s.startedAt).toLocaleTimeString(undefined, { hour: '2-digit', minute: '2-digit' });
                      const endStr = new Date(s.endedAt).toLocaleTimeString(undefined, { hour: '2-digit', minute: '2-digit' });
                      return (
                        <div
                          key={s.id}
                          style={{
                            display: 'flex',
                            alignItems: 'center',
                            justifyContent: 'space-between',
                            padding: '8px 10px',
                            borderRadius: 8,
                            background: 'var(--bg-subtle)',
                            gap: 10,
                          }}
                        >
                          <div style={{ display: 'flex', flexDirection: 'column', gap: 2 }}>
                            <div style={{ display: 'flex', alignItems: 'center', gap: 8 }}>
                              <select
                                value={tl.initialSubjectID ?? ''}
                                onChange={(e) =>
                                  window.focusAPI.correctSavedTopic(s.id, tl.toData(), 0, e.target.value)
                                }
                                style={{ fontWeight: 600, fontSize: 12, padding: '2px 6px' }}
                              >
                                {activeSubjects.map((sub) => (
                                  <option key={sub.id} value={sub.id}>
                                    {sub.name}
                                  </option>
                                ))}
                              </select>
                              <span className="tabular" style={{ fontSize: 11, color: 'var(--text-secondary)' }}>
                                {startStr} – {endStr}
                              </span>
                              {!s.completed && <span className="pill">Incomplete</span>}
                            </div>
                            {s.intention && (
                              <div style={{ fontSize: 11, color: 'var(--text-secondary)' }}>
                                Intention: {s.intention}
                              </div>
                            )}
                          </div>
                          <div style={{ display: 'flex', alignItems: 'center', gap: 8, fontSize: 12 }} className="tabular">
                            <span style={{ fontWeight: 600 }}>{fmtDuration(s.focusedSeconds)}</span>
                            {s.rating != null && <span className="pill">{s.rating}/5</span>}
                            {s.continuedSlips > 0 && (
                              <span className="pill" style={{ color: 'var(--orange)', background: 'var(--orange-soft)' }}>
                                {s.continuedSlips} slip{s.continuedSlips === 1 ? '' : 's'}
                              </span>
                            )}
                            {s.neededCount > 0 && (
                              <span className="pill">{s.neededCount} needed for study</span>
                            )}
                            {s.pauseOffsets.length > 0 && (
                              <span className="pill">{s.pauseOffsets.length} pause{s.pauseOffsets.length === 1 ? '' : 's'}</span>
                            )}
                          </div>
                        </div>
                      );
                    })
                  )}
                </div>

                <div className="card">
                  <div className="section-label" style={{ marginBottom: 8 }}>Time per topic</div>
                  <TopicBars bySubject={stats.bySubject} subjects={subjects} />
                </div>
              </>
            );
          })()}

          {/* WEEK / MONTH / YEAR */}
          {(tab === 'week' || tab === 'month' || tab === 'year') && (() => {
            const interval = calc.interval(tab, anchorDate);
            const series = calc.series(interval, daysMap);
            const sum = calc.summary(interval, daysMap, now);
            const prevSummary =
              tab === 'week' && offset === 0
                ? previousWeekToDateSummary(calc, snapshots, now)
                : calc.summary(
                    tab === 'week'
                      ? calc.interval('week', addDays(anchorDate, -7))
                      : tab === 'month'
                        ? monthIntervalContaining(new Date(anchorDate.getFullYear(), anchorDate.getMonth() - 1, 1))
                        : yearIntervalContaining(new Date(anchorDate.getFullYear() - 1, 0, 1)),
                    daysMap,
                    now,
                  );

            const deltaPct =
              prevSummary.focusSeconds > 0
                ? Math.round(((sum.focusSeconds - prevSummary.focusSeconds) / prevSummary.focusSeconds) * 100)
                : null;

            const streak = calc.streak(dayTotals, now);
            const weeklyTargets = tab === 'week' ? weeklyTopicSecondsMap(preferences.weeklyTopics, anchorDate) : {};

            return (
              <>
                <div style={{ display: 'grid', gridTemplateColumns: '240px 1fr', gap: 14 }}>
                  <div
                    className="card"
                    style={{
                      background: 'var(--accent-soft)',
                      borderColor: 'var(--accent)',
                      display: 'flex',
                      flexDirection: 'column',
                      justifyContent: 'center',
                      gap: 6,
                      padding: 18,
                    }}
                  >
                    <div className="section-label" style={{ color: 'var(--accent)' }}>Total focus time</div>
                    <div className="tabular" style={{ fontSize: 30, fontWeight: 700 }}>
                      {fmtDuration(sum.focusSeconds)}
                    </div>
                    <div className="tabular" style={{ fontSize: 12, color: 'var(--text-secondary)' }}>
                      {fmtDuration(sum.focusSecondsPerDay)} / day avg
                    </div>
                    {deltaPct !== null && (
                      <div
                        className="tabular"
                        style={{
                          fontSize: 12,
                          fontWeight: 600,
                          color: deltaPct >= 0 ? 'var(--green)' : 'var(--text-secondary)',
                        }}
                      >
                        {deltaPct >= 0 ? `▲ ${deltaPct}%` : `▼ ${Math.abs(deltaPct)}%`} vs previous
                      </div>
                    )}
                  </div>

                  <div style={{ display: 'grid', gridTemplateColumns: '1fr 1fr', gap: 10 }}>
                    <MetricCard label="Targets met" value={`${sum.targetsMet} / ${sum.countedDays}`} />
                    <MetricCard label="Average score" value={fmtScore(sum.score)} sub="out of 100" />
                    <MetricCard label="Average rating" value={fmtRating(sum.averageRating)} sub="out of 5" />
                    {tab === 'year' ? (
                      <MetricCard label="Best streak" value={`${streak.best}d`} sub={`Current ${streak.current}d`} />
                    ) : (
                      <MetricCard label="Total slips" value={String(sum.slips)} sub={`${sum.sessions} sessions`} />
                    )}
                  </div>
                </div>

                {tab === 'year' ? (
                  <div className="card">
                    <div className="section-label" style={{ marginBottom: 10 }}>Year heatmap</div>
                    <YearHeatmap
                      year={anchorDate.getFullYear()}
                      daysMap={daysMap}
                      todayKey={todayKey}
                      isRest={(d) => calc.isRest(d)}
                    />
                  </div>
                ) : (
                  <div className="card">
                    <div className="section-label" style={{ marginBottom: 8 }}>Focus hours per day</div>
                    <FocusBarChart days={series} todayKey={todayKey} />
                  </div>
                )}

                {tab === 'week' && Object.keys(weeklyTargets).length > 0 && (
                  <div className="card" style={{ display: 'flex', flexDirection: 'column', gap: 8 }}>
                    <div className="section-label">Weekly topic targets</div>
                    {Object.entries(weeklyTargets).map(([sid, targetSec]) => {
                      const doneSec = sum.bySubject[sid] ?? 0;
                      const pct = Math.min(100, (doneSec / targetSec) * 100);
                      const sub = subjects.find((s) => s.id === sid);
                      return (
                        <div key={sid} style={{ display: 'flex', flexDirection: 'column', gap: 4 }}>
                          <div style={{ display: 'flex', justifyContent: 'space-between', fontSize: 12 }}>
                            <span style={{ display: 'inline-flex', alignItems: 'center', gap: 6 }}>
                              <span className="dot" style={{ background: sub ? subjectColorVar(sub.color) : 'var(--accent)' }} />
                              <span>{sub?.name ?? 'Topic'}</span>
                            </span>
                            <span className="tabular" style={{ color: 'var(--text-secondary)' }}>
                              {fmtDuration(doneSec)} / {fmtDuration(targetSec)} ({Math.round(pct)}%)
                            </span>
                          </div>
                          <div style={{ height: 7, background: 'var(--bg-subtle)', borderRadius: 99, overflow: 'hidden' }}>
                            <div
                              style={{
                                width: `${pct}%`,
                                height: '100%',
                                background: pct >= 100 ? 'var(--green)' : sub ? subjectColorVar(sub.color) : 'var(--accent)',
                                borderRadius: 99,
                              }}
                            />
                          </div>
                        </div>
                      );
                    })}
                  </div>
                )}

                <div className="card">
                  <div className="section-label" style={{ marginBottom: 8 }}>Time per topic</div>
                  <TopicBars bySubject={sum.bySubject} subjects={subjects} />
                </div>
              </>
            );
          })()}

          {/* GOALS */}
          {tab === 'goals' && (() => {
            const book = preferences.habitBook;
            const todayProg = habitProgressOn(book, today);
            const weekTally = tallyHabitsInInterval(book, weekIntervalContaining(today), today, (d) => calc.isRest(d));
            const monthInt = monthIntervalContaining(anchorDate);
            const monthTally = tallyHabitsInInterval(book, monthInt, today, (d) => calc.isRest(d));
            const yearTally = tallyHabitsInInterval(book, yearIntervalContaining(anchorDate), today, (d) => calc.isRest(d));

            // Calendar grid for anchorDate's month
            const firstOfMonth = new Date(anchorDate.getFullYear(), anchorDate.getMonth(), 1);
            const startPad = firstOfMonth.getDay();
            const daysInMonth = new Date(anchorDate.getFullYear(), anchorDate.getMonth() + 1, 0).getDate();
            const calCells: (Date | null)[] = Array(startPad).fill(null);
            for (let d = 1; d <= daysInMonth; d++) {
              calCells.push(new Date(anchorDate.getFullYear(), anchorDate.getMonth(), d));
            }

            const inspectedDate = selectedGoalDay
              ? calCells.find((d) => d && dateKey(d) === selectedGoalDay) ?? today
              : today;
            const inspectedKey = dateKey(inspectedDate);
            const inspectedHabits = habitsOnDate(book, inspectedDate);

            return (
              <>
                <div style={{ display: 'grid', gridTemplateColumns: 'repeat(4, 1fr)', gap: 10 }}>
                  <MetricCard
                    label="Today"
                    value={todayProg.total > 0 ? `${habitPercent(todayProg.done, todayProg.total)}%` : '–'}
                    sub={`${todayProg.done}/${todayProg.total}`}
                  />
                  <MetricCard label="This week" value={weekTally.percentText} sub={`${weekTally.perfectDays} perfect`} />
                  <MetricCard label="Month avg" value={monthTally.percentText} sub={`${monthTally.perfectDays} perfect days`} />
                  <MetricCard label="Year avg" value={yearTally.percentText} sub={`${yearTally.days} days`} />
                </div>

                <div style={{ display: 'grid', gridTemplateColumns: '1fr 260px', gap: 14 }}>
                  <div className="card">
                    <div style={{ display: 'grid', gridTemplateColumns: 'repeat(7, 1fr)', gap: 6, marginBottom: 8, textAlign: 'center' }}>
                      {WEEKDAY_LETTER.map((l, i) => (
                        <div key={i} style={{ fontSize: 11, fontWeight: 600, color: 'var(--text-secondary)' }}>
                          {l}
                        </div>
                      ))}
                    </div>
                    <div style={{ display: 'grid', gridTemplateColumns: 'repeat(7, 1fr)', gap: 6 }}>
                      {calCells.map((d, idx) => {
                        if (!d) return <div key={`empty-${idx}`} />;
                        const k = dateKey(d);
                        const prog = habitProgressOn(book, d);
                        const isClosed = k < todayKey;
                        const status = goalDayStatus(prog.done, prog.total, isClosed, calc.isRest(d));
                        const bg =
                          status === 'all'
                            ? 'var(--green-soft)'
                            : status === 'most'
                              ? 'var(--orange-soft)'
                              : status === 'missed'
                                ? 'var(--red-soft)'
                                : 'var(--bg-subtle)';
                        const color =
                          status === 'all'
                            ? 'var(--green)'
                            : status === 'most'
                              ? 'var(--orange)'
                              : status === 'missed'
                                ? 'var(--red)'
                                : 'var(--text-secondary)';
                        const selected = k === inspectedKey;

                        return (
                          <button
                            key={k}
                            onClick={() => setSelectedGoalDay(k)}
                            style={{
                              height: 46,
                              borderRadius: 8,
                              background: bg,
                              border: selected ? '1.5px solid var(--accent)' : '1px solid transparent',
                              display: 'flex',
                              flexDirection: 'column',
                              alignItems: 'center',
                              justifyContent: 'center',
                              gap: 2,
                            }}
                          >
                            <span className="tabular" style={{ fontSize: 12, fontWeight: 600 }}>
                              {d.getDate()}
                            </span>
                            <span className="tabular" style={{ fontSize: 10, color }}>
                              {prog.total === 0 ? '–' : `${habitPercent(prog.done, prog.total)}%`}
                            </span>
                          </button>
                        );
                      })}
                    </div>
                  </div>

                  <div className="card" style={{ display: 'flex', flexDirection: 'column', gap: 8 }}>
                    <div className="section-label">
                      {inspectedDate.toLocaleDateString(undefined, { weekday: 'short', month: 'short', day: 'numeric' })}
                    </div>
                    {inspectedHabits.length === 0 ? (
                      <div style={{ fontSize: 12, color: 'var(--text-secondary)' }}>No goals scheduled.</div>
                    ) : (
                      inspectedHabits.map((h) => {
                        const done = isHabitDoneOn(book, h.id, inspectedDate);
                        return (
                          <div
                            key={h.id}
                            style={{
                              display: 'flex',
                              alignItems: 'center',
                              justifyContent: 'space-between',
                              fontSize: 12,
                              gap: 6,
                            }}
                          >
                            <span
                              style={{
                                color: done ? 'var(--green)' : 'var(--text-secondary)',
                                textDecoration: done ? 'none' : 'none',
                              }}
                            >
                              {done ? '✓' : '○'} {habitNameOn(h, inspectedKey)}
                            </span>
                            {h.onlyDay && inspectedKey === todayKey && (
                              <button
                                className="btn-icon"
                                style={{ width: 20, height: 20 }}
                                onClick={() => window.focusAPI.removeHabit(h.id)}
                              >
                                <X size={11} />
                              </button>
                            )}
                          </div>
                        );
                      })
                    )}
                  </div>
                </div>
              </>
            );
          })()}

          {/* RECORDS */}
          {tab === 'records' && (() => {
            const streak = calc.streak(dayTotals, now);
            const bestDay = Array.from(daysMap.values()).sort((a, b) => b.focusSeconds - a.focusSeconds)[0];

            // Best week
            const weekTotals = new Map<string, number>();
            for (const d of daysMap.values()) {
              const wk = dateKey(calc.interval('week', d.day).start);
              weekTotals.set(wk, (weekTotals.get(wk) ?? 0) + d.focusSeconds);
            }
            const bestWeekSec = Math.max(0, ...Array.from(weekTotals.values()));

            const thisWeek = calc.summary(calc.interval('week', today), daysMap, now);
            const lastWeek = calc.summary(calc.interval('week', addDays(today, -7)), daysMap, now);
            const thisMonth = calc.summary(monthIntervalContaining(today), daysMap, now);
            const lastMonth = calc.summary(
              monthIntervalContaining(new Date(today.getFullYear(), today.getMonth() - 1, 1)),
              daysMap,
              now,
            );

            const allBySubject: Record<string, number> = {};
            for (const d of daysMap.values()) {
              for (const [k, v] of Object.entries(d.bySubject)) {
                allBySubject[k] = (allBySubject[k] ?? 0) + v;
              }
            }

            const gStreak = perfectHabitStreak(preferences.habitBook, today, (d) => calc.isRest(d));
            const gPerfectWeeks = perfectHabitWeeks(preferences.habitBook, today, (d) => calc.isRest(d));
            const gThisWeek = tallyHabitsInInterval(preferences.habitBook, calc.interval('week', today), today, (d) => calc.isRest(d));
            const gLastWeek = tallyHabitsInInterval(preferences.habitBook, calc.interval('week', addDays(today, -7)), today, (d) => calc.isRest(d));
            const gThisMonth = tallyHabitsInInterval(preferences.habitBook, monthIntervalContaining(today), today, (d) => calc.isRest(d));
            const gLastMonth = tallyHabitsInInterval(
              preferences.habitBook,
              monthIntervalContaining(new Date(today.getFullYear(), today.getMonth() - 1, 1)),
              today,
              (d) => calc.isRest(d),
            );
            const gAll = tallyHabitsInInterval(
              preferences.habitBook,
              { start: new Date(2000, 0, 1), end: addDays(today, 1) },
              today,
              (d) => calc.isRest(d),
            );

            const topTopicOf = (bySub: Record<string, number>) => {
              const best = Object.entries(bySub).sort((a, b) => b[1] - a[1])[0];
              if (!best) return '–';
              return best[0] === NO_SUBJECT_KEY ? 'No topic' : subjectName(best[0]);
            };

            return (
              <>
                <div style={{ display: 'flex', gap: 6 }}>
                  <button
                    className={`chip ${recordsSub === 'focus' ? 'active' : ''}`}
                    onClick={() => setRecordsSub('focus')}
                  >
                    Focus
                  </button>
                  <button
                    className={`chip ${recordsSub === 'goals' ? 'active' : ''}`}
                    onClick={() => setRecordsSub('goals')}
                  >
                    Goals
                  </button>
                </div>

                {recordsSub === 'focus' ? (
                  <>
                    <div style={{ display: 'grid', gridTemplateColumns: 'repeat(4, 1fr)', gap: 10 }}>
                      <MetricCard label="Best day" value={bestDay ? fmtDuration(bestDay.focusSeconds) : '0m'} />
                      <MetricCard label="Best week" value={fmtDuration(bestWeekSec)} />
                      <MetricCard label="Longest streak" value={`${streak.best}d`} />
                      <MetricCard label="Current streak" value={`${streak.current}d`} />
                    </div>

                    <CompareTable
                      title="This week vs Last week"
                      rows={[
                        ['Focus time', fmtDuration(thisWeek.focusSeconds), fmtDuration(lastWeek.focusSeconds)],
                        ['Targets met', `${thisWeek.targetsMet}/${thisWeek.countedDays}`, `${lastWeek.targetsMet}/${lastWeek.countedDays}`],
                        ['Score', fmtScore(thisWeek.score), fmtScore(lastWeek.score)],
                        ['Sessions', String(thisWeek.sessions), String(lastWeek.sessions)],
                        ['Slips', String(thisWeek.slips), String(lastWeek.slips)],
                        ['Top topic', topTopicOf(thisWeek.bySubject), topTopicOf(lastWeek.bySubject)],
                      ]}
                    />

                    <CompareTable
                      title="This month vs Last month"
                      rows={[
                        ['Focus time', fmtDuration(thisMonth.focusSeconds), fmtDuration(lastMonth.focusSeconds)],
                        ['Daily average', fmtDuration(thisMonth.focusSecondsPerDay), fmtDuration(lastMonth.focusSecondsPerDay)],
                        ['Targets met', `${thisMonth.targetsMet}/${thisMonth.countedDays}`, `${lastMonth.targetsMet}/${lastMonth.countedDays}`],
                        ['Score', fmtScore(thisMonth.score), fmtScore(lastMonth.score)],
                        ['Sessions', String(thisMonth.sessions), String(lastMonth.sessions)],
                        ['Slips', String(thisMonth.slips), String(lastMonth.slips)],
                        ['Top topic', topTopicOf(thisMonth.bySubject), topTopicOf(lastMonth.bySubject)],
                      ]}
                    />

                    <div className="card">
                      <div className="section-label" style={{ marginBottom: 8 }}>All-time by topic</div>
                      <TopicBars bySubject={allBySubject} subjects={subjects} />
                    </div>
                  </>
                ) : (
                  <>
                    <div style={{ display: 'grid', gridTemplateColumns: 'repeat(4, 1fr)', gap: 10 }}>
                      <MetricCard label="Perfect days" value={String(gAll.perfectDays)} />
                      <MetricCard label="Perfect weeks" value={String(gPerfectWeeks)} />
                      <MetricCard label="Longest streak" value={`${gStreak.best}d`} />
                      <MetricCard label="Current streak" value={`${gStreak.current}d`} />
                    </div>

                    <CompareTable
                      title="This week vs Last week"
                      rows={[
                        ['Average completion', gThisWeek.percentText, gLastWeek.percentText],
                        ['Perfect days', String(gThisWeek.perfectDays), String(gLastWeek.perfectDays)],
                      ]}
                    />

                    <CompareTable
                      title="This month vs Last month"
                      rows={[
                        ['Average completion', gThisMonth.percentText, gLastMonth.percentText],
                        ['Perfect days', String(gThisMonth.perfectDays), String(gLastMonth.perfectDays)],
                      ]}
                    />
                  </>
                )}
              </>
            );
          })()}

          {/* INSIGHTS */}
          {tab === 'insights' && (() => {
            const start = insightsRange === 0
              ? (snapshots[0] ? studyDayOf(new Date(snapshots[0].startedAt)) : today)
              : addDays(today, -(insightsRange - 1));
            const rows = filterSessionsDuring(snapshots, { start, end: addDays(today, 1) });
            const buckets = computeFocusHourBuckets(rows);
            const eligible = buckets.filter((b) => b.eligible).sort((a, b) => b.quality - a.quality);
            const report = computeDistractionReport(rows, distractionFilter, start, today);

            return (
              <>
                <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center' }}>
                  <div style={{ display: 'flex', gap: 6 }}>
                    {([7, 30, 90, 0] as const).map((r) => (
                      <button
                        key={r}
                        className={`chip ${insightsRange === r ? 'active' : ''}`}
                        onClick={() => setInsightsRange(r)}
                      >
                        {r === 0 ? 'All history' : `${r} days`}
                      </button>
                    ))}
                  </div>
                </div>

                {/* Best hours */}
                <div className="card" style={{ display: 'flex', flexDirection: 'column', gap: 10 }}>
                  <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between' }}>
                    <span className="section-label">Best focus hours (10-point scale)</span>
                    {eligible.length > 0 && (
                      <span className="pill" style={{ background: 'var(--green-soft)', color: 'var(--green)' }}>
                        Peak: {eligible[0].id}:00 ({eligible[0].quality.toFixed(1)}/10)
                      </span>
                    )}
                  </div>
                  {buckets.length === 0 ? (
                    <div style={{ fontSize: 12, color: 'var(--text-secondary)' }}>
                      Not enough session history in this range yet.
                    </div>
                  ) : (
                    <div style={{ display: 'grid', gridTemplateColumns: 'repeat(24, 1fr)', gap: 3, alignItems: 'end', height: 120, paddingBottom: 18, position: 'relative' }}>
                      {Array.from({ length: 24 }).map((_, h) => {
                        const b = buckets.find((x) => x.id === h);
                        const pct = b ? Math.min(100, (b.quality / 10) * 100) : 0;
                        return (
                          <div
                            key={h}
                            title={
                              b
                                ? `${h}:00 — Score ${b.quality.toFixed(1)}/10 · ${fmtDuration(b.seconds)} across ${b.days}d`
                                : `${h}:00 — No data`
                            }
                            style={{ height: '100%', display: 'flex', flexDirection: 'column', justifyContent: 'flex-end', alignItems: 'center', position: 'relative' }}
                          >
                            <div
                              style={{
                                width: '100%',
                                height: `${b ? Math.max(8, pct) : 2}%`,
                                borderRadius: '4px 4px 1px 1px',
                                background: b?.eligible ? 'var(--accent)' : b ? 'var(--text-tertiary)' : 'var(--bg-subtle)',
                              }}
                            />
                            {h % 4 === 0 && (
                              <span className="tabular" style={{ position: 'absolute', bottom: -16, fontSize: 9, color: 'var(--text-secondary)' }}>
                                {h}
                              </span>
                            )}
                          </div>
                        );
                      })}
                    </div>
                  )}
                </div>

                {/* Distraction report */}
                <div className="card" style={{ display: 'flex', flexDirection: 'column', gap: 10 }}>
                  <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center' }}>
                    <span className="section-label">Distraction report</span>
                    <div style={{ display: 'flex', gap: 5 }}>
                      {(['all', 'apps', 'sites'] as const).map((f) => (
                        <button
                          key={f}
                          className={`chip ${distractionFilter === f ? 'active' : ''}`}
                          onClick={() => setDistractionFilter(f)}
                        >
                          {f === 'all' ? 'All' : f === 'apps' ? 'Apps' : 'Websites'}
                        </button>
                      ))}
                    </div>
                  </div>

                  <div style={{ display: 'grid', gridTemplateColumns: 'repeat(4, 1fr)', gap: 8 }}>
                    <MetricCard label="Slips" value={String(report.slips)} />
                    <MetricCard label="Went back" value={String(report.returned)} />
                    <MetricCard label="Needed" value={String(report.needed)} />
                    <MetricCard
                      label="Slip rate"
                      value={report.rate !== null ? `${report.rate.toFixed(2)}/h` : '–'}
                    />
                  </div>

                  {report.sources.length > 0 && (
                    <div style={{ display: 'flex', flexDirection: 'column', gap: 5 }}>
                      {report.sources.slice(0, 8).map((src) => (
                        <div key={src.id} style={{ display: 'flex', justifyContent: 'space-between', fontSize: 12 }}>
                          <span>
                            {src.target}{' '}
                            <span style={{ color: 'var(--text-tertiary)', fontSize: 11 }}>({src.kind})</span>
                          </span>
                          <span className="tabular" style={{ fontWeight: 600 }}>
                            {src.count} slip{src.count === 1 ? '' : 's'}
                          </span>
                        </div>
                      ))}
                    </div>
                  )}
                </div>
              </>
            );
          })()}
        </div>
      </main>
    </div>
  );
};

const MetricCard: React.FC<{ label: string; value: string; sub?: string }> = ({ label, value, sub }) => (
  <div className="card" style={{ display: 'flex', flexDirection: 'column', gap: 4 }}>
    <span style={{ fontSize: 11, color: 'var(--text-secondary)' }}>{label}</span>
    <span className="tabular" style={{ fontSize: 22, fontWeight: 600 }}>{value}</span>
    {sub && <span style={{ fontSize: 11, color: 'var(--text-tertiary)' }}>{sub}</span>}
  </div>
);

const CompareTable: React.FC<{ title: string; rows: [string, string, string][] }> = ({ title, rows }) => (
  <div className="card" style={{ display: 'flex', flexDirection: 'column', gap: 8 }}>
    <div className="section-label">{title}</div>
    <table style={{ width: '100%', borderCollapse: 'collapse', fontSize: 12 }}>
      <thead>
        <tr style={{ color: 'var(--text-secondary)', textAlign: 'left', borderBottom: '1px solid var(--border)' }}>
          <th style={{ padding: '4px 0', fontWeight: 500 }}>Metric</th>
          <th style={{ padding: '4px 0', fontWeight: 500 }}>Current</th>
          <th style={{ padding: '4px 0', fontWeight: 500 }}>Previous</th>
        </tr>
      </thead>
      <tbody>
        {rows.map(([label, curr, prev]) => (
          <tr key={label} style={{ borderBottom: '1px solid var(--border)' }}>
            <td style={{ padding: '6px 0', color: 'var(--text-secondary)' }}>{label}</td>
            <td className="tabular" style={{ padding: '6px 0', fontWeight: 600 }}>{curr}</td>
            <td className="tabular" style={{ padding: '6px 0', color: 'var(--text-secondary)' }}>{prev}</td>
          </tr>
        ))}
      </tbody>
    </table>
  </div>
);

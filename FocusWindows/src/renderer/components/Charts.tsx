import React, { useState } from 'react';
import { SubjectInfo } from '../../shared/types';
import { DayStats, NO_SUBJECT_KEY } from '../../shared/scoring';
import { fmtDuration, fmtHours, fmtRating, fmtScore, subjectColorVar } from '../../shared/format';
import { dateKey, WEEKDAY_SHORT } from '../../shared/studyDay';

// MARK: - Focus Bar Chart (Week / Month)

interface FocusBarChartProps {
  days: DayStats[];
  todayKey: string;
  height?: number;
}

export const FocusBarChart: React.FC<FocusBarChartProps> = ({ days, todayKey, height = 190 }) => {
  const [hovered, setHovered] = useState<DayStats | null>(null);
  const maxSec = Math.max(
    3600,
    ...days.map((d) => Math.max(d.focusSeconds, d.goalSeconds)),
  );

  const barColor = (d: DayStats) => {
    if (d.isRest) return 'var(--text-tertiary)';
    if (d.focusSeconds <= 0) return 'var(--bg-subtle)';
    if (d.goalMet) return 'var(--green)';
    if (d.dayKey === todayKey) return 'var(--accent)';
    return 'var(--red)';
  };

  return (
    <div style={{ display: 'flex', flexDirection: 'column', gap: 8 }}>
      <div style={{ minHeight: 20, fontSize: 11, color: 'var(--text-secondary)' }} className="tabular">
        {hovered ? (
          <span>
            <strong>{hovered.day.toLocaleDateString(undefined, { weekday: 'short', month: 'short', day: 'numeric' })}</strong>
            {' · '}Focus {fmtDuration(hovered.focusSeconds)} / Target {fmtDuration(hovered.goalSeconds)}
            {' · '}Score {fmtScore(hovered.score)}
            {' · '}Rating {fmtRating(hovered.averageRating)}
            {hovered.isRest ? ' · Rest day' : ''}
          </span>
        ) : (
          <span>Hover a day for details</span>
        )}
      </div>

      <div
        style={{
          display: 'grid',
          gridTemplateColumns: `repeat(${days.length}, minmax(0, 1fr))`,
          gap: days.length > 14 ? 3 : 8,
          alignItems: 'end',
          height,
          paddingBottom: 22,
          position: 'relative',
        }}
      >
        {days.map((d) => {
          const pct = Math.min(100, (d.focusSeconds / maxSec) * 100);
          const targetPct = Math.min(100, (d.goalSeconds / maxSec) * 100);
          const label =
            days.length <= 7
              ? WEEKDAY_SHORT[d.day.getDay()]
              : d.day.getDate() % 5 === 0 || d.day.getDate() === 1
                ? String(d.day.getDate())
                : '';

          return (
            <div
              key={d.dayKey}
              onMouseEnter={() => setHovered(d)}
              onMouseLeave={() => setHovered(null)}
              style={{
                height: '100%',
                display: 'flex',
                flexDirection: 'column',
                justifyContent: 'flex-end',
                alignItems: 'center',
                position: 'relative',
              }}
            >
              {/* Target line */}
              {d.goalSeconds > 0 && !d.isRest && (
                <div
                  style={{
                    position: 'absolute',
                    left: 0,
                    right: 0,
                    bottom: `${targetPct}%`,
                    height: 2,
                    background: 'var(--text-tertiary)',
                    opacity: 0.45,
                    borderRadius: 2,
                    pointerEvents: 'none',
                  }}
                />
              )}
              <div
                style={{
                  width: '100%',
                  maxWidth: 36,
                  height: `${Math.max(d.focusSeconds > 0 ? 4 : 2, pct)}%`,
                  background: barColor(d),
                  borderRadius: '6px 6px 2px 2px',
                  transition: 'height 0.25s ease',
                  opacity: hovered && hovered.dayKey !== d.dayKey ? 0.65 : 1,
                }}
              />
              <span
                className="tabular"
                style={{
                  position: 'absolute',
                  bottom: -18,
                  fontSize: 10,
                  color: d.dayKey === todayKey ? 'var(--accent)' : 'var(--text-secondary)',
                  fontWeight: d.dayKey === todayKey ? 700 : 400,
                }}
              >
                {label}
              </span>
            </div>
          );
        })}
      </div>
    </div>
  );
};

// MARK: - Topic Bar Chart

interface TopicBarsProps {
  bySubject: Record<string, number>;
  subjects: SubjectInfo[];
}

export const TopicBars: React.FC<TopicBarsProps> = ({ bySubject, subjects }) => {
  const entries = Object.entries(bySubject)
    .filter(([, sec]) => sec > 0)
    .sort((a, b) => b[1] - a[1]);

  if (entries.length === 0) {
    return (
      <div style={{ fontSize: 12, color: 'var(--text-secondary)', padding: '8px 0' }}>
        No topic time recorded in this period.
      </div>
    );
  }

  const total = entries.reduce((acc, [, s]) => acc + s, 0);
  const max = entries[0][1];

  return (
    <div style={{ display: 'flex', flexDirection: 'column', gap: 8 }}>
      {entries.map(([id, sec]) => {
        const subj = id === NO_SUBJECT_KEY ? undefined : subjects.find((s) => s.id === id);
        const name = subj?.name ?? 'No topic';
        const color = subj ? subjectColorVar(subj.color) : 'var(--text-secondary)';
        const pct = max > 0 ? (sec / max) * 100 : 0;
        const share = total > 0 ? Math.round((sec / total) * 100) : 0;

        return (
          <div key={id} style={{ display: 'flex', flexDirection: 'column', gap: 3 }}>
            <div style={{ display: 'flex', justifyContent: 'space-between', fontSize: 12 }}>
              <span style={{ display: 'inline-flex', alignItems: 'center', gap: 6 }}>
                <span className="dot" style={{ background: color }} />
                <span>{name}</span>
              </span>
              <span className="tabular" style={{ color: 'var(--text-secondary)' }}>
                {fmtDuration(sec)} ({share}%)
              </span>
            </div>
            <div style={{ height: 7, background: 'var(--bg-subtle)', borderRadius: 99, overflow: 'hidden' }}>
              <div
                style={{
                  width: `${pct}%`,
                  height: '100%',
                  background: color,
                  borderRadius: 99,
                  transition: 'width 0.25s ease',
                }}
              />
            </div>
          </div>
        );
      })}
    </div>
  );
};

// MARK: - Year Heatmap (53 columns x 7 rows)

interface YearHeatmapProps {
  year: number;
  daysMap: Map<string, DayStats>;
  todayKey: string;
  isRest: (d: Date) => boolean;
}

export const YearHeatmap: React.FC<YearHeatmapProps> = ({ year, daysMap, todayKey, isRest }) => {
  const [hovered, setHovered] = useState<{ date: Date; stats?: DayStats; rest: boolean } | null>(null);

  const jan1 = new Date(year, 0, 1);
  const startOffset = jan1.getDay(); // 0=Sun
  const cells: ({ date: Date; key: string; stats?: DayStats; rest: boolean } | null)[] = [];
  for (let i = 0; i < startOffset; i++) cells.push(null);

  const cursor = new Date(year, 0, 1);
  while (cursor.getFullYear() === year) {
    const d = new Date(cursor.getTime());
    const k = dateKey(d);
    cells.push({ date: d, key: k, stats: daysMap.get(k), rest: isRest(d) });
    cursor.setDate(cursor.getDate() + 1);
  }

  const weeks: (typeof cells)[] = [];
  for (let i = 0; i < cells.length; i += 7) {
    weeks.push(cells.slice(i, i + 7));
  }

  const cellColor = (cell: NonNullable<(typeof cells)[number]>) => {
    if (cell.rest) return 'rgba(142, 142, 147, 0.35)';
    const s = cell.stats;
    if (!s || s.focusSeconds <= 0) return 'var(--bg-subtle)';
    const hours = s.focusSeconds / 3600;
    const step = hours >= 4 ? 1 : hours >= 2.5 ? 0.78 : hours >= 1 ? 0.56 : 0.35;
    if (s.goalMet) return `rgba(52, 199, 89, ${step})`;
    if (cell.key === todayKey) return `rgba(10, 132, 255, ${step})`;
    return `rgba(255, 69, 58, ${step})`;
  };

  return (
    <div style={{ display: 'flex', flexDirection: 'column', gap: 8 }}>
      <div style={{ minHeight: 18, fontSize: 11, color: 'var(--text-secondary)' }} className="tabular">
        {hovered ? (
          <span>
            <strong>{hovered.date.toLocaleDateString(undefined, { weekday: 'short', month: 'short', day: 'numeric', year: 'numeric' })}</strong>
            {hovered.rest
              ? ' · Rest day'
              : hovered.stats && hovered.stats.focusSeconds > 0
                ? ` · ${fmtHours(hovered.stats.focusSeconds)}h · Score ${fmtScore(hovered.stats.score)} · Rating ${fmtRating(hovered.stats.averageRating)}`
                : ' · No study'}
          </span>
        ) : (
          <span>Hover any square to inspect a day</span>
        )}
      </div>

      <div style={{ display: 'flex', gap: 3, overflowX: 'auto', paddingBottom: 4 }}>
        {weeks.map((wk, wi) => (
          <div key={wi} style={{ display: 'flex', flexDirection: 'column', gap: 3 }}>
            {Array.from({ length: 7 }).map((_, di) => {
              const cell = wk[di];
              if (!cell) {
                return <div key={di} style={{ width: 11, height: 11 }} />;
              }
              const isToday = cell.key === todayKey;
              return (
                <div
                  key={cell.key}
                  onMouseEnter={() => setHovered({ date: cell.date, stats: cell.stats, rest: cell.rest })}
                  onMouseLeave={() => setHovered(null)}
                  style={{
                    width: 11,
                    height: 11,
                    borderRadius: 2.5,
                    background: cellColor(cell),
                    outline: isToday ? '1.5px solid var(--text)' : 'none',
                  }}
                />
              );
            })}
          </div>
        ))}
      </div>
    </div>
  );
};

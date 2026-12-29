import React, { useEffect, useMemo } from 'react';
import { BookOpen, Check, Clock, Coffee, ShieldCheck, Square, Target, Undo2 } from 'lucide-react';
import { AppStatePayload } from '../../shared/types';
import { fmtDuration } from '../../shared/format';

interface Props {
  state: AppStatePayload;
  now: Date;
}

const LABELS: Record<number, string> = {
  1: 'Scattered',
  2: 'Drifting',
  3: 'Steady',
  4: 'Focused',
  5: 'Deep focus',
};

export const RatingPanelView: React.FC<Props> = ({ state, now }) => {
  const { pendingRating, subjects, phase } = state;

  useEffect(() => {
    document.body.classList.add('transparent-bg');
    return () => document.body.classList.remove('transparent-bg');
  }, []);

  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      if (e.key >= '1' && e.key <= '5') {
        e.preventDefault();
        window.focusAPI.rateSession(Number(e.key));
      } else if (e.key === 'Escape') {
        e.preventDefault();
        window.focusAPI.rateSession(null);
      }
    };
    window.addEventListener('keydown', onKey);
    return () => window.removeEventListener('keydown', onKey);
  }, []);

  const extensionOptions = useMemo(() => {
    if (!pendingRating?.completed || !pendingRating.resumable) return [];
    const run = pendingRating.resumable;
    if (!run.runningSince) return [];
    const endMs =
      new Date(run.runningSince).getTime() + (run.plannedSeconds - run.accumulated) * 1000;
    const elapsed = (now.getTime() - endMs) / 1000;
    if (elapsed < 0 || elapsed >= 60) return [];
    const already = run.extendedMinutes ?? 0;
    return [5, 10, 15].filter((m) => m + already <= 15);
  }, [pendingRating, now]);

  if (!pendingRating) return null;

  const subjectName =
    subjects.find((s) => s.id === pendingRating.subjectID)?.name ?? 'Focus';
  const breakMinutes =
    phase.type === 'onBreak'
      ? Math.round(
          (new Date(phase.run.endsAt).getTime() - new Date(phase.run.startedAt).getTime()) / 60000,
        )
      : null;

  const headerTint = pendingRating.completed ? 'var(--green)' : 'var(--text-secondary)';
  const headerBg = pendingRating.completed ? 'var(--green-soft)' : 'var(--bg-subtle)';

  return (
    <div className="floating-panel" style={{ display: 'flex', flexDirection: 'column', gap: 16 }}>
      {/* Header */}
      <div style={{ display: 'flex', flexDirection: 'column', alignItems: 'center', gap: 10 }}>
        <div
          style={{
            width: 44,
            height: 44,
            borderRadius: 99,
            background: headerBg,
            color: headerTint,
            display: 'flex',
            alignItems: 'center',
            justifyContent: 'center',
          }}
        >
          {pendingRating.completed ? <Check size={20} strokeWidth={2.5} /> : <Square size={16} />}
        </div>

        <div style={{ fontSize: 16, fontWeight: 600 }}>
          {pendingRating.completed ? 'Session complete' : 'Session stopped'}
        </div>

        <div style={{ display: 'flex', flexWrap: 'wrap', justifyContent: 'center', gap: 6 }}>
          <span className="pill" style={{ background: 'var(--accent-soft)', color: 'var(--accent)' }}>
            <Clock size={11} /> {fmtDuration(pendingRating.focusedSeconds)}
          </span>
          <span className="pill">
            <BookOpen size={11} /> {subjectName}
          </span>
          <span
            className="pill"
            style={{
              background: pendingRating.continuedSlips === 0 ? 'var(--green-soft)' : 'var(--orange-soft)',
              color: pendingRating.continuedSlips === 0 ? 'var(--green)' : 'var(--orange)',
            }}
          >
            {pendingRating.continuedSlips === 0 ? (
              <>
                <ShieldCheck size={11} /> No slips
              </>
            ) : (
              <>
                <Undo2 size={11} /> {pendingRating.continuedSlips}{' '}
                {pendingRating.continuedSlips === 1 ? 'slip' : 'slips'}
              </>
            )}
          </span>
        </div>

        {breakMinutes && breakMinutes > 0 && (
          <span className="pill" style={{ background: 'var(--green-soft)', color: 'var(--green)' }}>
            <Coffee size={11} /> {breakMinutes}-min break started
          </span>
        )}
      </div>

      {pendingRating.intention && (
        <div
          className="card"
          style={{
            display: 'flex',
            alignItems: 'center',
            justifyContent: 'center',
            gap: 6,
            padding: '7px 10px',
            fontSize: 12,
          }}
        >
          <Target size={12} color="var(--text-secondary)" />
          <span>{pendingRating.intention}</span>
        </div>
      )}

      {/* Rating buttons */}
      <div style={{ display: 'flex', flexDirection: 'column', gap: 8 }}>
        <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center' }}>
          <span style={{ fontWeight: 600, fontSize: 12 }}>How focused were you?</span>
          <span style={{ fontSize: 11, color: 'var(--text-tertiary)' }}>Press 1–5</span>
        </div>
        <div style={{ display: 'grid', gridTemplateColumns: 'repeat(5, 1fr)', gap: 6 }}>
          {[1, 2, 3, 4, 5].map((val) => (
            <button
              key={val}
              className="card"
              style={{
                display: 'flex',
                flexDirection: 'column',
                alignItems: 'center',
                justifyContent: 'center',
                height: 64,
                gap: 3,
                padding: 4,
              }}
              onClick={() => window.focusAPI.rateSession(val)}
            >
              <span className="tabular" style={{ fontSize: 21, fontWeight: 600 }}>
                {val}
              </span>
              <span style={{ fontSize: 10, color: 'var(--text-secondary)' }}>{LABELS[val]}</span>
            </button>
          ))}
        </div>
      </div>

      {/* Footer: extensions + skip */}
      <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between', borderTop: '1px solid var(--border)', paddingTop: 10 }}>
        <div style={{ display: 'flex', alignItems: 'center', gap: 6 }}>
          {extensionOptions.length > 0 && (
            <>
              <span style={{ fontSize: 11, color: 'var(--text-secondary)' }}>Keep going</span>
              {extensionOptions.map((mins) => (
                <button
                  key={mins}
                  className="chip tabular"
                  onClick={() => window.focusAPI.extendSession(pendingRating.sessionID, mins)}
                >
                  +{mins}m
                </button>
              ))}
            </>
          )}
        </div>
        <button
          style={{ fontSize: 12, color: 'var(--text-secondary)' }}
          onClick={() => window.focusAPI.rateSession(null)}
        >
          Skip (Esc)
        </button>
      </div>
    </div>
  );
};

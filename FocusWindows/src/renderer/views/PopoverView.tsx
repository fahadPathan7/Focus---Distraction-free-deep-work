import React, { useEffect, useMemo, useState } from 'react';
import {
  BarChart3,
  Check,
  ChevronDown,
  ChevronRight,
  Coffee,
  Flame,
  Minus,
  Pause,
  Play,
  Plus,
  Power,
  RotateCcw,
  Settings,
  SkipForward,
  Square,
  Target,
  X,
} from 'lucide-react';
import { AppStatePayload, SubjectInfo } from '../../shared/types';
import {
  BREAK_SUGGESTIONS,
  fmtDuration,
  fmtSpoken,
  fmtTimer,
  subjectColorVar,
} from '../../shared/format';
import {
  menuOptions,
  NO_BREAK,
  SESSION_RANGE,
  steppedLength,
} from '../../shared/preferences';
import {
  GOAL_HISTORY_RANGE,
  GOAL_HISTORY_STEP,
  StatsCalculator,
  targetMinutesOn,
  TopicTimeline,
} from '../../shared/scoring';
import {
  habitNameOn,
  habitPercent,
  habitProgressOn,
  habitsOnDate,
  isHabitDoneOn,
  perfectHabitStreak,
} from '../../shared/habits';
import { weeklyTopicMinutes, weeklyTopicProgress } from '../../shared/insights';
import { dateKey, studyDayOf } from '../../shared/studyDay';
import { ProgressRing } from '../components/ProgressRing';

interface Props {
  state: AppStatePayload;
  now: Date;
}

export const PopoverView: React.FC<Props> = ({ state, now }) => {
  const { phase, preferences, subjects, snapshots, undo, recovery, nextIntention } = state;
  const activeSubjects = useMemo(
    () => subjects.filter((s) => !s.isArchived).sort((a, b) => a.sortIndex - b.sortIndex),
    [subjects],
  );

  const today = useMemo(() => studyDayOf(now), [dateKey(studyDayOf(now))]);
  const todayKey = dateKey(today);

  const selectedSubjectID = useMemo(() => {
    if (preferences.lastSubjectID && activeSubjects.some((s) => s.id === preferences.lastSubjectID)) {
      return preferences.lastSubjectID;
    }
    return activeSubjects[0]?.id ?? null;
  }, [preferences.lastSubjectID, activeSubjects]);

  const selectedSubject = activeSubjects.find((s) => s.id === selectedSubjectID) ?? null;

  // Inline add topic
  const [addingTopic, setAddingTopic] = useState(false);
  const [newTopicName, setNewTopicName] = useState('');

  // Inline intention
  const [editingIntention, setEditingIntention] = useState(false);

  // Inline one-off goal
  const [addingOneOff, setAddingOneOff] = useState(false);
  const [oneOffText, setOneOffText] = useState('');

  // 2-click untick confirmation
  const [confirmUntickID, setConfirmUntickID] = useState<string | null>(null);
  useEffect(() => {
    if (!confirmUntickID) return;
    const t = setTimeout(() => setConfirmUntickID(null), 3000);
    return () => clearTimeout(t);
  }, [confirmUntickID]);

  // Break suggestion index
  const [suggestionIdx] = useState(() => Math.floor(Math.random() * BREAK_SUGGESTIONS.length));

  // Today focus metrics
  const calc = useMemo(
    () => new StatsCalculator(180 * 60, preferences.goalHistory),
    [preferences.goalHistory],
  );
  const dayTotals = useMemo(() => {
    const map = new Map<string, number>();
    for (const s of snapshots) {
      const k = dateKey(studyDayOf(new Date(s.startedAt)));
      map.set(k, (map.get(k) ?? 0) + s.focusedSeconds);
    }
    return map;
  }, [snapshots]);

  const todayFocusSeconds = dayTotals.get(todayKey) ?? 0;
  const todayTargetMinutes = targetMinutesOn(preferences.goalHistory, today);
  const todayTargetSeconds = todayTargetMinutes * 60;
  const todayProgress = todayTargetSeconds > 0 ? todayFocusSeconds / todayTargetSeconds : 0;
  const focusStreak = useMemo(() => calc.streak(dayTotals, now), [calc, dayTotals, todayKey]);

  const weeklyProg = useMemo(() => weeklyTopicProgress(snapshots, today), [snapshots, todayKey]);

  // Daily goals metrics
  const todayHabits = useMemo(() => habitsOnDate(preferences.habitBook, today), [preferences.habitBook, todayKey]);
  const standingToday = todayHabits.filter((h) => !h.onlyDay);
  const oneOffToday = todayHabits.filter((h) => Boolean(h.onlyDay));
  const goalsProgress = useMemo(() => habitProgressOn(preferences.habitBook, today), [preferences.habitBook, todayKey]);
  const goalsAllDone = goalsProgress.total > 0 && goalsProgress.done >= goalsProgress.total;
  const goalsStreak = useMemo(
    () => perfectHabitStreak(preferences.habitBook, today, (d) => calc.isRest(d)),
    [preferences.habitBook, todayKey, calc],
  );

  // One-time celebration glow
  const [glowRing, setGlowRing] = useState(false);
  const [glowGoals, setGlowGoals] = useState(false);
  useEffect(() => {
    if (todayFocusSeconds >= todayTargetSeconds && todayTargetSeconds > 0 && preferences.goalCelebratedDay !== todayKey) {
      setGlowRing(true);
      window.focusAPI.markCelebrated('goal', todayKey);
    }
  }, [todayFocusSeconds, todayTargetSeconds, preferences.goalCelebratedDay, todayKey]);

  useEffect(() => {
    if (goalsAllDone && preferences.goalsCelebratedDay !== todayKey) {
      setGlowGoals(true);
      window.focusAPI.markCelebrated('goals', todayKey);
    }
  }, [goalsAllDone, preferences.goalsCelebratedDay, todayKey]);

  const focusOptions = useMemo(() => menuOptions(preferences.focusPresets), [preferences.focusPresets]);
  const breakOptions = useMemo(() => menuOptions(preferences.breakPresets), [preferences.breakPresets]);

  const handleStart = () => {
    if (!selectedSubjectID) return;
    window.focusAPI.startFocus(
      selectedSubjectID,
      preferences.lastSessionMinutes,
      preferences.lastBreakMinutes,
    );
  };

  // Keyboard shortcuts
  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      const target = e.target as HTMLElement | null;
      if (target && (target.tagName === 'INPUT' || target.tagName === 'TEXTAREA' || target.tagName === 'SELECT')) {
        return;
      }
      if (phase.type === 'idle' && !recovery && e.key === 'Enter') {
        e.preventDefault();
        handleStart();
      } else if (phase.type === 'focusing') {
        if (e.code === 'Space') {
          e.preventDefault();
          window.focusAPI.togglePause();
        } else if ((e.ctrlKey || e.metaKey) && e.key === '.') {
          e.preventDefault();
          window.focusAPI.stopSession();
        }
      }
    };
    window.addEventListener('keydown', onKey);
    return () => window.removeEventListener('keydown', onKey);
  }, [phase.type, recovery, selectedSubjectID, preferences.lastSessionMinutes, preferences.lastBreakMinutes]);

  const handleAddTopic = async () => {
    const trimmed = newTopicName.trim();
    if (!trimmed) return;
    await window.focusAPI.addSubject(trimmed);
    setNewTopicName('');
    setAddingTopic(false);
  };

  const handleAddOneOff = async () => {
    const trimmed = oneOffText.trim();
    if (!trimmed) return;
    await window.focusAPI.addOneOffHabit(trimmed);
    setOneOffText('');
    setAddingOneOff(false);
  };

  const handleHabitClick = (habitID: string, isDone: boolean) => {
    if (!isDone) {
      setConfirmUntickID(null);
      window.focusAPI.toggleHabit(habitID);
      return;
    }
    if (confirmUntickID === habitID) {
      setConfirmUntickID(null);
      window.focusAPI.toggleHabit(habitID);
    } else {
      setConfirmUntickID(habitID);
    }
  };

  const subjectById = (id: string | null | undefined): SubjectInfo | undefined =>
    subjects.find((s) => s.id === id);

  // Recovery prompt
  if (recovery) {
    const subj = subjectById(recovery.subjectID);
    const closedMin = Math.round((now.getTime() - new Date(recovery.savedAt).getTime()) / 60000);
    const longClosed = !recovery.isPaused && closedMin > 30;
    return (
      <div style={{ padding: 16, display: 'flex', flexDirection: 'column', gap: 14, height: '100%' }}>
        <div className="section-label">Session interrupted</div>
        <div className="card" style={{ display: 'flex', flexDirection: 'column', gap: 10 }}>
          <div style={{ fontWeight: 600, fontSize: 14 }}>
            You had a session in progress
          </div>
          <div style={{ color: 'var(--text-secondary)', fontSize: 12 }}>
            {subj?.name ?? 'Focus'} · {fmtDuration(recovery.focusedSeconds)} focused
            {closedMin >= 1 ? ` · closed ${fmtDuration(closedMin * 60)} ago` : ''}
          </div>
          <div style={{ display: 'flex', gap: 8, marginTop: 6 }}>
            <button
              className={longClosed ? 'btn-secondary' : 'btn-primary'}
              style={{ flex: 1 }}
              onClick={() => window.focusAPI.resolveRecovery(true)}
            >
              Resume
            </button>
            <button
              className={longClosed ? 'btn-primary' : 'btn-secondary'}
              style={{ flex: 1 }}
              onClick={() => window.focusAPI.resolveRecovery(false)}
            >
              Save as incomplete
            </button>
          </div>
        </div>
      </div>
    );
  }

  return (
    <div style={{ display: 'flex', flexDirection: 'column', height: '100%', padding: '12px 14px 10px' }}>
      {/* Main scrollable content */}
      <div style={{ flex: 1, overflowY: 'auto', display: 'flex', flexDirection: 'column', gap: 12, paddingRight: 2 }}>
        {/* Undo Toast */}
        {undo && (
          <div
            className="card"
            style={{
              display: 'flex',
              alignItems: 'center',
              justifyContent: 'space-between',
              padding: '8px 10px',
              background: 'var(--orange-soft)',
              borderColor: 'var(--orange)',
            }}
          >
            <span style={{ fontSize: 12 }}>
              Session stopped ({fmtDuration(undo.focusedSeconds)})
            </span>
            <button
              className="chip active"
              style={{ padding: '3px 8px' }}
              onClick={() => window.focusAPI.undoStop()}
            >
              <RotateCcw size={12} /> Undo
            </button>
          </div>
        )}

        {/* FOCUSING VIEW */}
        {phase.type === 'focusing' && (() => {
          const run = phase.run;
          const isPaused = run.runningSince === null;
          const running = run.runningSince
            ? Math.max(0, (now.getTime() - new Date(run.runningSince).getTime()) / 1000)
            : 0;
          const focused = Math.min(run.plannedSeconds, run.accumulated + running);
          const remaining = Math.max(0, run.plannedSeconds - focused);
          const progress = run.plannedSeconds > 0 ? focused / run.plannedSeconds : 0;
          const tl = new TopicTimeline(run.subjectID, run.topicChanges ?? []);
          const currentSubj = subjectById(tl.latestSubjectID);

          return (
            <div style={{ display: 'flex', flexDirection: 'column', alignItems: 'center', gap: 14, paddingTop: 6 }}>
              {/* Topic switcher */}
              <div style={{ display: 'flex', alignItems: 'center', gap: 6 }}>
                {currentSubj && (
                  <span className="dot" style={{ background: subjectColorVar(currentSubj.color) }} />
                )}
                <select
                  aria-label="Current topic"
                  value={tl.latestSubjectID ?? ''}
                  onChange={(e) => {
                    const seg = tl.subjectIDs.length - 1;
                    window.focusAPI.correctActiveTopic(run.sessionID, tl.toData(), seg, e.target.value);
                  }}
                  style={{ fontWeight: 600, background: 'var(--bg-subtle)', padding: '4px 8px' }}
                >
                  {activeSubjects.map((s) => (
                    <option key={s.id} value={s.id}>
                      {s.name}
                    </option>
                  ))}
                </select>
              </div>

              {run.intention && (
                <div
                  className="pill"
                  style={{ maxWidth: '100%', overflow: 'hidden', textOverflow: 'ellipsis' }}
                >
                  <Target size={11} /> {run.intention}
                </div>
              )}

              <ProgressRing
                progress={progress}
                size={186}
                strokeWidth={8}
                color={isPaused ? 'var(--text-secondary)' : 'var(--accent)'}
              >
                <div
                  className="tabular"
                  aria-label={`${fmtSpoken(remaining)} left`}
                  style={{
                    fontSize: 42,
                    fontWeight: 500,
                    letterSpacing: '-0.02em',
                    color: isPaused ? 'var(--text-secondary)' : 'var(--text)',
                  }}
                >
                  {fmtTimer(remaining)}
                </div>
                <div style={{ fontSize: 11, color: 'var(--text-secondary)', marginTop: 2 }}>
                  {isPaused ? 'Paused' : 'Focusing'}
                </div>
              </ProgressRing>

              <div style={{ display: 'flex', gap: 8, width: '100%' }}>
                <button
                  className="btn-secondary"
                  style={{ flex: 1 }}
                  onClick={() => window.focusAPI.togglePause()}
                  title="Space"
                >
                  {isPaused ? <Play size={14} /> : <Pause size={14} />}
                  {isPaused ? 'Resume' : 'Pause'}
                </button>
                <button
                  className="btn-secondary"
                  style={{ flex: 1 }}
                  onClick={() => window.focusAPI.stopSession()}
                  title="Ctrl+."
                >
                  <Square size={13} /> Stop
                </button>
              </div>
            </div>
          );
        })()}

        {/* BREAK VIEW */}
        {phase.type === 'onBreak' && (() => {
          const br = phase.run;
          const total = Math.max(1, (new Date(br.endsAt).getTime() - new Date(br.startedAt).getTime()) / 1000);
          const rem = Math.max(0, (new Date(br.endsAt).getTime() - now.getTime()) / 1000);
          const prog = Math.min(1, Math.max(0, 1 - rem / total));

          return (
            <div style={{ display: 'flex', flexDirection: 'column', alignItems: 'center', gap: 14, paddingTop: 6 }}>
              <div className="pill" style={{ background: 'var(--green-soft)', color: 'var(--green)' }}>
                <Coffee size={12} /> Break · {fmtTimer(rem)}
              </div>

              <ProgressRing progress={prog} size={156} strokeWidth={7} color="var(--green)">
                <div className="tabular" style={{ fontSize: 36, fontWeight: 500, color: 'var(--green)' }}>
                  {fmtTimer(rem)}
                </div>
              </ProgressRing>

              <div style={{ fontSize: 12, color: 'var(--text-secondary)', textAlign: 'center' }}>
                {BREAK_SUGGESTIONS[suggestionIdx]}
              </div>

              {/* Next topic & intention */}
              <div style={{ width: '100%', display: 'flex', flexDirection: 'column', gap: 8 }}>
                <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between' }}>
                  <span className="section-label">Next topic</span>
                  <select
                    value={selectedSubjectID ?? ''}
                    onChange={(e) => window.focusAPI.setLastSelection({ lastSubjectID: e.target.value })}
                  >
                    {activeSubjects.map((s) => (
                      <option key={s.id} value={s.id}>
                        {s.name}
                      </option>
                    ))}
                  </select>
                </div>

                <input
                  type="text"
                  maxLength={30}
                  placeholder="Add intention (optional)"
                  value={nextIntention}
                  onChange={(e) => window.focusAPI.setNextIntention(e.target.value)}
                />

                <button className="btn-primary" disabled={!selectedSubjectID} onClick={handleStart}>
                  <Play size={14} /> Start {selectedSubject?.name ?? 'Focus'}
                </button>
                <button className="btn-secondary" onClick={() => window.focusAPI.skipBreak()}>
                  <SkipForward size={14} /> Skip Break
                </button>
              </div>
            </div>
          );
        })()}

        {/* IDLE VIEW */}
        {phase.type === 'idle' && (
          <>
            {/* Topics */}
            <div style={{ display: 'flex', flexDirection: 'column', gap: 6 }}>
              <div className="section-label">Topic</div>
              <div style={{ display: 'flex', flexWrap: 'wrap', gap: 5 }}>
                {activeSubjects.map((s) => {
                  const targetMin = weeklyTopicMinutes(preferences.weeklyTopics, s.id, today);
                  const doneSec = weeklyProg[s.id] ?? 0;
                  const title =
                    targetMin > 0
                      ? `${s.name} — ${fmtDuration(doneSec)} of ${fmtDuration(targetMin * 60)} this week`
                      : s.name;
                  return (
                    <button
                      key={s.id}
                      className={`chip ${s.id === selectedSubjectID ? 'active' : ''}`}
                      title={title}
                      onClick={() => window.focusAPI.setLastSelection({ lastSubjectID: s.id })}
                    >
                      <span className="dot" style={{ background: subjectColorVar(s.color) }} />
                      <span>{s.name}</span>
                    </button>
                  );
                })}
                {addingTopic ? (
                  <div style={{ display: 'flex', gap: 4, alignItems: 'center' }}>
                    <input
                      autoFocus
                      value={newTopicName}
                      placeholder="Topic name"
                      maxLength={40}
                      style={{ width: 110, padding: '3px 6px', fontSize: 12 }}
                      onChange={(e) => setNewTopicName(e.target.value)}
                      onKeyDown={(e) => {
                        if (e.key === 'Enter') handleAddTopic();
                        if (e.key === 'Escape') {
                          setAddingTopic(false);
                          setNewTopicName('');
                        }
                      }}
                    />
                    <button className="btn-icon" onClick={handleAddTopic} aria-label="Add topic">
                      <Check size={13} />
                    </button>
                    <button
                      className="btn-icon"
                      onClick={() => {
                        setAddingTopic(false);
                        setNewTopicName('');
                      }}
                      aria-label="Cancel"
                    >
                      <X size={13} />
                    </button>
                  </div>
                ) : (
                  <button
                    className="chip"
                    onClick={() => setAddingTopic(true)}
                    title="Add topic"
                    aria-label="Add topic"
                  >
                    <Plus size={12} />
                  </button>
                )}
              </div>
            </div>

            {/* Length */}
            <div style={{ display: 'flex', flexDirection: 'column', gap: 6 }}>
              <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center' }}>
                <span className="section-label">Length</span>
                <span className="tabular" style={{ fontSize: 11, color: 'var(--text-secondary)' }}>
                  {preferences.lastSessionMinutes} min
                </span>
              </div>
              <div style={{ display: 'flex', flexWrap: 'wrap', gap: 5 }}>
                {focusOptions.map((mins) => {
                  const active = !preferences.lastLengthIsCustom && preferences.lastSessionMinutes === mins;
                  return (
                    <button
                      key={mins}
                      className={`chip tabular ${active ? 'active' : ''}`}
                      onClick={() =>
                        window.focusAPI.setLastSelection({
                          lastSessionMinutes: mins,
                          lastLengthIsCustom: false,
                        })
                      }
                    >
                      {mins}m
                    </button>
                  );
                })}
                <button
                  className={`chip ${preferences.lastLengthIsCustom ? 'active' : ''}`}
                  onClick={() =>
                    window.focusAPI.setLastSelection({ lastLengthIsCustom: true })
                  }
                >
                  Custom
                </button>
              </div>
              {preferences.lastLengthIsCustom && (
                <div style={{ display: 'flex', alignItems: 'center', gap: 8, marginTop: 2 }}>
                  <button
                    className="btn-icon"
                    onClick={() =>
                      window.focusAPI.setLastSelection({
                        lastSessionMinutes: steppedLength(preferences.lastSessionMinutes, -1, SESSION_RANGE),
                      })
                    }
                  >
                    <Minus size={13} />
                  </button>
                  <span className="tabular" style={{ fontWeight: 600 }}>
                    {preferences.lastSessionMinutes} min
                  </span>
                  <button
                    className="btn-icon"
                    onClick={() =>
                      window.focusAPI.setLastSelection({
                        lastSessionMinutes: steppedLength(preferences.lastSessionMinutes, 1, SESSION_RANGE),
                      })
                    }
                  >
                    <Plus size={13} />
                  </button>
                </div>
              )}
            </div>

            {/* Break */}
            <div style={{ display: 'flex', flexDirection: 'column', gap: 6 }}>
              <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center' }}>
                <span className="section-label">Break</span>
                <span className="tabular" style={{ fontSize: 11, color: 'var(--text-secondary)' }}>
                  {preferences.lastBreakMinutes === NO_BREAK ? 'None' : `${preferences.lastBreakMinutes} min`}
                </span>
              </div>
              <div style={{ display: 'flex', flexWrap: 'wrap', gap: 5 }}>
                {breakOptions.map((mins) => (
                  <button
                    key={mins}
                    className={`chip tabular ${preferences.lastBreakMinutes === mins ? 'active' : ''}`}
                    onClick={() => window.focusAPI.setLastSelection({ lastBreakMinutes: mins })}
                  >
                    {mins}m
                  </button>
                ))}
                <button
                  className={`chip ${preferences.lastBreakMinutes === NO_BREAK ? 'active' : ''}`}
                  onClick={() => window.focusAPI.setLastSelection({ lastBreakMinutes: NO_BREAK })}
                >
                  None
                </button>
              </div>
            </div>

            {/* Intention */}
            <div>
              {editingIntention || nextIntention ? (
                <div style={{ display: 'flex', alignItems: 'center', gap: 6 }}>
                  <input
                    autoFocus={editingIntention}
                    type="text"
                    maxLength={30}
                    placeholder="Session intention (30 chars)"
                    value={nextIntention}
                    style={{ flex: 1, fontSize: 12 }}
                    onChange={(e) => window.focusAPI.setNextIntention(e.target.value)}
                    onKeyDown={(e) => {
                      if (e.key === 'Enter') handleStart();
                      if (e.key === 'Escape') {
                        setEditingIntention(false);
                        window.focusAPI.setNextIntention('');
                      }
                    }}
                  />
                  <button
                    className="btn-icon"
                    onClick={() => {
                      setEditingIntention(false);
                      window.focusAPI.setNextIntention('');
                    }}
                    aria-label="Clear intention"
                  >
                    <X size={13} />
                  </button>
                </div>
              ) : (
                <button
                  style={{ fontSize: 12, color: 'var(--text-secondary)', display: 'inline-flex', alignItems: 'center', gap: 5 }}
                  onClick={() => setEditingIntention(true)}
                >
                  <Target size={12} /> Add intention
                </button>
              )}
            </div>

            {/* Primary Start button */}
            <button
              className="btn-primary"
              style={{ width: '100%', padding: '10px 14px', fontSize: 13 }}
              disabled={!selectedSubjectID}
              onClick={handleStart}
            >
              <Play size={14} /> Start {selectedSubject?.name ?? 'Focus'}
            </button>
          </>
        )}

        <div className="divider" />

        {/* Today target row */}
        <div style={{ display: 'flex', alignItems: 'center', gap: 10 }}>
          <ProgressRing
            progress={todayProgress}
            size={36}
            strokeWidth={4}
            color={todayFocusSeconds >= todayTargetSeconds ? 'var(--green)' : 'var(--accent)'}
            className={glowRing ? 'glow-once' : ''}
          />
          <div style={{ flex: 1, minWidth: 0 }}>
            <div style={{ fontWeight: 600, fontSize: 12 }} className="tabular">
              {fmtDuration(todayFocusSeconds)} of {fmtDuration(todayTargetSeconds)}
            </div>
            <div style={{ fontSize: 11, color: 'var(--text-secondary)', display: 'flex', alignItems: 'center', gap: 6 }}>
              {todayFocusSeconds >= todayTargetSeconds && todayTargetSeconds > 0 ? (
                <span style={{ color: 'var(--green)', fontWeight: 500 }}>Daily goal reached.</span>
              ) : (
                <span>Today's target</span>
              )}
              {focusStreak.current > 0 && (
                <span className="pill" style={{ padding: '1px 6px', color: 'var(--orange)', background: 'var(--orange-soft)' }}>
                  <Flame size={10} /> {focusStreak.current}d
                </span>
              )}
            </div>
          </div>
          {phase.type === 'idle' && (
            <div style={{ display: 'flex', alignItems: 'center', gap: 2 }}>
              <button
                className="btn-icon"
                title="Decrease today's target"
                disabled={todayTargetMinutes <= GOAL_HISTORY_RANGE.min}
                onClick={() =>
                  window.focusAPI.setTodayTarget(todayTargetMinutes - GOAL_HISTORY_STEP)
                }
              >
                <Minus size={12} />
              </button>
              <button
                className="btn-icon"
                title="Increase today's target"
                disabled={todayTargetMinutes >= GOAL_HISTORY_RANGE.max}
                onClick={() =>
                  window.focusAPI.setTodayTarget(todayTargetMinutes + GOAL_HISTORY_STEP)
                }
              >
                <Plus size={12} />
              </button>
            </div>
          )}
        </div>

        {/* Daily goals checklist (shown when idle) */}
        {phase.type === 'idle' && (
          <>
            <div className="divider" />
            <div style={{ display: 'flex', flexDirection: 'column', gap: 6 }}>
              <div style={{ display: 'flex', alignItems: 'center', gap: 6 }}>
                <button
                  style={{ display: 'inline-flex', alignItems: 'center', gap: 4, flex: 1 }}
                  onClick={() => window.focusAPI.setGoalsExpanded(!preferences.goalsExpanded)}
                >
                  {preferences.goalsExpanded ? <ChevronDown size={13} /> : <ChevronRight size={13} />}
                  <span className="section-label">Daily goals</span>
                  {goalsStreak.current > 0 && (
                    <span className="pill" style={{ padding: '1px 5px', color: 'var(--green)', background: 'var(--green-soft)' }}>
                      {goalsStreak.current}d
                    </span>
                  )}
                </button>
                <span
                  className={`tabular ${glowGoals ? 'glow-once' : ''}`}
                  style={{
                    fontSize: 11,
                    fontWeight: 600,
                    color: goalsAllDone ? 'var(--green)' : 'var(--text-secondary)',
                    borderRadius: 99,
                    padding: '1px 6px',
                  }}
                >
                  {goalsProgress.total === 0
                    ? 'None'
                    : goalsAllDone
                      ? 'All done'
                      : `${habitPercent(goalsProgress.done, goalsProgress.total)}%`}
                </span>
                {addingOneOff ? (
                  <>
                    <button
                      className="btn-icon"
                      onClick={() => {
                        setAddingOneOff(false);
                        setOneOffText('');
                      }}
                      aria-label="Cancel"
                    >
                      <X size={13} />
                    </button>
                    <button className="btn-icon" onClick={handleAddOneOff} aria-label="Add goal">
                      <Plus size={13} />
                    </button>
                  </>
                ) : (
                  <button
                    className="btn-icon"
                    title="Add a goal for today only"
                    onClick={() => {
                      setAddingOneOff(true);
                      if (!preferences.goalsExpanded) window.focusAPI.setGoalsExpanded(true);
                    }}
                  >
                    <Plus size={13} />
                  </button>
                )}
              </div>

              {addingOneOff && (
                <input
                  autoFocus
                  type="text"
                  maxLength={60}
                  placeholder="A goal for today only"
                  value={oneOffText}
                  onChange={(e) => setOneOffText(e.target.value)}
                  onKeyDown={(e) => {
                    if (e.key === 'Enter') handleAddOneOff();
                    if (e.key === 'Escape') {
                      setAddingOneOff(false);
                      setOneOffText('');
                    }
                  }}
                />
              )}

              {preferences.goalsExpanded && (
                <div style={{ display: 'flex', flexDirection: 'column', gap: 4, maxHeight: 165, overflowY: 'auto' }}>
                  {standingToday.map((h) => {
                    const done = isHabitDoneOn(preferences.habitBook, h.id, today);
                    const confirming = confirmUntickID === h.id;
                    return (
                      <div
                        key={h.id}
                        style={{
                          display: 'flex',
                          alignItems: 'center',
                          gap: 8,
                          padding: '4px 6px',
                          borderRadius: 6,
                          background: confirming ? 'var(--orange-soft)' : 'transparent',
                        }}
                      >
                        <button
                          style={{
                            display: 'flex',
                            alignItems: 'center',
                            gap: 8,
                            flex: 1,
                            textAlign: 'left',
                            minWidth: 0,
                          }}
                          onClick={() => handleHabitClick(h.id, done)}
                        >
                          <span
                            style={{
                              width: 16,
                              height: 16,
                              borderRadius: 5,
                              border: `1.5px solid ${done ? 'var(--green)' : 'var(--border-strong)'}`,
                              background: done ? 'var(--green)' : 'transparent',
                              display: 'inline-flex',
                              alignItems: 'center',
                              justifyContent: 'center',
                              color: '#fff',
                              flexShrink: 0,
                            }}
                          >
                            {done && <Check size={11} strokeWidth={3} />}
                          </span>
                          <span
                            style={{
                              fontSize: 12,
                              textDecoration: done && !confirming ? 'line-through' : 'none',
                              color: confirming
                                ? 'var(--orange)'
                                : done
                                  ? 'var(--text-secondary)'
                                  : 'var(--text)',
                              overflow: 'hidden',
                              textOverflow: 'ellipsis',
                              whiteSpace: 'nowrap',
                            }}
                          >
                            {confirming ? 'Click again to untick' : habitNameOn(h, todayKey)}
                          </span>
                        </button>
                        {h.focusPreset && !done && (
                          <button
                            className="btn-icon"
                            title={`Start ${h.focusPreset.minutes}m focus session for this goal`}
                            onClick={() =>
                              window.focusAPI.startFocus(
                                h.focusPreset!.subjectID,
                                h.focusPreset!.minutes,
                                h.focusPreset!.breakMinutes,
                                h.id,
                                h.focusPreset,
                              )
                            }
                          >
                            <Play size={11} />
                          </button>
                        )}
                      </div>
                    );
                  })}

                  {oneOffToday.length > 0 && (
                    <>
                      <div className="section-label" style={{ fontSize: 10, marginTop: 4, paddingLeft: 6 }}>
                        Only this day
                      </div>
                      {oneOffToday.map((h) => {
                        const done = isHabitDoneOn(preferences.habitBook, h.id, today);
                        const confirming = confirmUntickID === h.id;
                        return (
                          <div
                            key={h.id}
                            style={{
                              display: 'flex',
                              alignItems: 'center',
                              gap: 8,
                              padding: '4px 6px',
                              borderRadius: 6,
                              background: confirming ? 'var(--orange-soft)' : 'transparent',
                            }}
                          >
                            <button
                              style={{ display: 'flex', alignItems: 'center', gap: 8, flex: 1, textAlign: 'left', minWidth: 0 }}
                              onClick={() => handleHabitClick(h.id, done)}
                            >
                              <span
                                style={{
                                  width: 16,
                                  height: 16,
                                  borderRadius: 5,
                                  border: `1.5px solid ${done ? 'var(--green)' : 'var(--border-strong)'}`,
                                  background: done ? 'var(--green)' : 'transparent',
                                  display: 'inline-flex',
                                  alignItems: 'center',
                                  justifyContent: 'center',
                                  color: '#fff',
                                  flexShrink: 0,
                                }}
                              >
                                {done && <Check size={11} strokeWidth={3} />}
                              </span>
                              <span
                                style={{
                                  fontSize: 12,
                                  textDecoration: done && !confirming ? 'line-through' : 'none',
                                  color: confirming
                                    ? 'var(--orange)'
                                    : done
                                      ? 'var(--text-secondary)'
                                      : 'var(--text)',
                                  overflow: 'hidden',
                                  textOverflow: 'ellipsis',
                                  whiteSpace: 'nowrap',
                                }}
                              >
                                {confirming ? 'Click again to untick' : habitNameOn(h, todayKey)}
                              </span>
                            </button>
                            <button
                              className="btn-icon"
                              style={{ width: 20, height: 20 }}
                              title="Remove goal"
                              onClick={() => window.focusAPI.removeHabit(h.id)}
                            >
                              <X size={11} />
                            </button>
                          </div>
                        );
                      })}
                    </>
                  )}
                </div>
              )}
            </div>
          </>
        )}
      </div>

      {/* Footer */}
      <div
        style={{
          display: 'flex',
          alignItems: 'center',
          justifyContent: 'space-between',
          borderTop: '1px solid var(--border)',
          paddingTop: 8,
          marginTop: 8,
        }}
      >
        <div style={{ display: 'flex', gap: 4 }}>
          <button
            className="btn-icon"
            title="Statistics"
            onClick={() => window.focusAPI.openWindow('stats')}
          >
            <BarChart3 size={15} />
          </button>
          <button
            className="btn-icon"
            title="Settings"
            onClick={() => window.focusAPI.openWindow('settings')}
          >
            <Settings size={15} />
          </button>
        </div>
        <button
          className="btn-icon"
          title="Quit Focus"
          onClick={() => window.focusAPI.quitApp()}
        >
          <Power size={15} />
        </button>
      </div>
    </div>
  );
};

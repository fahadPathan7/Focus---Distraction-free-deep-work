import React, { useEffect, useMemo, useState } from 'react';
import {
  Archive,
  ArrowDown,
  ArrowUp,
  BookOpen,
  CheckSquare,
  Database,
  Download,
  FolderOpen,
  Minus,
  Plus,
  RotateCcw,
  ShieldAlert,
  Sliders,
  Trash2,
} from 'lucide-react';
import { AppStatePayload, RunningProcessInfo, SUBJECT_COLORS, SubjectColor } from '../../shared/types';
import {
  BREAK_RANGE,
  SESSION_RANGE,
  steppedLength,
} from '../../shared/preferences';
import {
  defaultTargetMinutes,
  GOAL_HISTORY_RANGE,
  GOAL_HISTORY_STEP,
} from '../../shared/scoring';
import {
  habitLatestName,
  habitWeekdaysOn,
  oneOffHabitsOnDate,
  standingHabits,
} from '../../shared/habits';
import { weeklyTopicMinutes } from '../../shared/insights';
import {
  dateKey,
  localeWeekdayOrder,
  studyDayOf,
  WEEKDAY_LETTER,
  WEEKDAY_SHORT,
} from '../../shared/studyDay';
import { fmtDuration, fmtMinutesOfDay, subjectColorVar } from '../../shared/format';

type SettingsTab = 'general' | 'goals' | 'topics' | 'distractions' | 'data';

interface Props {
  state: AppStatePayload;
  now: Date;
  initialTab?: string;
}

export const SettingsView: React.FC<Props> = ({ state, now, initialTab }) => {
  const [tab, setTab] = useState<SettingsTab>(
    (['general', 'goals', 'topics', 'distractions', 'data'].includes(initialTab ?? '')
      ? initialTab
      : 'general') as SettingsTab,
  );

  const { preferences, subjects, snapshots, extensionConnected, bridgeError, backups } = state;
  const today = useMemo(() => studyDayOf(now), [dateKey(studyDayOf(now))]);
  const todayKey = dateKey(today);
  const weekdayOrder = useMemo(() => localeWeekdayOrder(), []);

  // General state
  const [hotKeyInput, setHotKeyInput] = useState(preferences.hotKey);
  const [hotKeyError, setHotKeyError] = useState<string | null>(null);

  // Goals state
  const [newGoalName, setNewGoalName] = useState('');

  // Topics state
  const [newTopicName, setNewTopicName] = useState('');

  // Distractions state
  const [newSite, setNewSite] = useState('');
  const [siteError, setSiteError] = useState<string | null>(null);
  const [runningApps, setRunningApps] = useState<RunningProcessInfo[]>([]);
  const [manualProc, setManualProc] = useState('');
  const [manualAppName, setManualAppName] = useState('');

  // Data reset state
  const [resetting, setResetting] = useState(false);
  const [resetConfirm, setResetConfirm] = useState('');

  useEffect(() => {
    if (tab === 'distractions') {
      window.focusAPI.listRunningApps().then(setRunningApps);
    }
  }, [tab]);

  const standing = useMemo(() => standingHabits(preferences.habitBook), [preferences.habitBook]);
  const oneOffs = useMemo(() => oneOffHabitsOnDate(preferences.habitBook, today), [preferences.habitBook, todayKey]);
  const activeSubjects = useMemo(
    () => subjects.filter((s) => !s.isArchived).sort((a, b) => a.sortIndex - b.sortIndex),
    [subjects],
  );
  const archivedSubjects = useMemo(() => subjects.filter((s) => s.isArchived), [subjects]);

  const tabBtn = (id: SettingsTab, label: string, Icon: React.FC<{ size?: number }>) => (
    <button
      key={id}
      onClick={() => setTab(id)}
      style={{
        display: 'flex',
        flexDirection: 'column',
        alignItems: 'center',
        gap: 3,
        padding: '6px 14px',
        borderRadius: 8,
        fontSize: 11,
        fontWeight: tab === id ? 600 : 500,
        background: tab === id ? 'var(--accent-soft)' : 'transparent',
        color: tab === id ? 'var(--accent)' : 'var(--text-secondary)',
      }}
    >
      <Icon size={16} />
      <span>{label}</span>
    </button>
  );

  return (
    <div style={{ display: 'flex', flexDirection: 'column', height: '100%' }}>
      {/* Top toolbar tabs */}
      <nav
        style={{
          display: 'flex',
          justifyContent: 'center',
          gap: 6,
          padding: '10px 16px',
          borderBottom: '1px solid var(--border)',
          background: 'var(--bg-card)',
        }}
      >
        {tabBtn('general', 'General', Sliders)}
        {tabBtn('goals', 'Goals', CheckSquare)}
        {tabBtn('topics', 'Topics', BookOpen)}
        {tabBtn('distractions', 'Distractions', ShieldAlert)}
        {tabBtn('data', 'Data', Database)}
      </nav>

      {/* Body */}
      <div style={{ flex: 1, overflowY: 'auto', padding: 18, display: 'flex', flexDirection: 'column', gap: 14 }}>
        {/* GENERAL */}
        {tab === 'general' && (
          <>
            <div className="card" style={{ display: 'flex', flexDirection: 'column', gap: 10 }}>
              <div className="section-label">Daily targets by weekday</div>
              <div style={{ display: 'grid', gridTemplateColumns: 'repeat(7, 1fr)', gap: 6 }}>
                {weekdayOrder.map((wd) => {
                  const mins = defaultTargetMinutes(preferences.goalHistory, wd, today);
                  return (
                    <div
                      key={wd}
                      style={{
                        display: 'flex',
                        flexDirection: 'column',
                        alignItems: 'center',
                        gap: 4,
                        padding: 6,
                        borderRadius: 8,
                        background: 'var(--bg-subtle)',
                      }}
                    >
                      <span style={{ fontSize: 11, fontWeight: 600, color: 'var(--text-secondary)' }}>
                        {WEEKDAY_SHORT[wd - 1]}
                      </span>
                      <span className="tabular" style={{ fontSize: 12, fontWeight: 600 }}>
                        {fmtDuration(mins * 60)}
                      </span>
                      <div style={{ display: 'flex', gap: 2 }}>
                        <button
                          className="btn-icon"
                          style={{ width: 22, height: 22 }}
                          disabled={mins <= GOAL_HISTORY_RANGE.min}
                          onClick={() => window.focusAPI.setWeekdayTarget(wd, mins - GOAL_HISTORY_STEP)}
                        >
                          <Minus size={11} />
                        </button>
                        <button
                          className="btn-icon"
                          style={{ width: 22, height: 22 }}
                          disabled={mins >= GOAL_HISTORY_RANGE.max}
                          onClick={() => window.focusAPI.setWeekdayTarget(wd, mins + GOAL_HISTORY_STEP)}
                        >
                          <Plus size={11} />
                        </button>
                      </div>
                    </div>
                  );
                })}
              </div>
            </div>

            <div className="card" style={{ display: 'flex', flexDirection: 'column', gap: 12 }}>
              <div className="section-label">Focus lengths (15–90 min)</div>
              <div style={{ display: 'grid', gridTemplateColumns: 'repeat(5, 1fr)', gap: 8 }}>
                {preferences.focusPresets.map((val, idx) => (
                  <div
                    key={idx}
                    style={{
                      display: 'flex',
                      alignItems: 'center',
                      justifyContent: 'space-between',
                      padding: '4px 6px',
                      borderRadius: 8,
                      background: 'var(--bg-subtle)',
                    }}
                  >
                    <button
                      className="btn-icon"
                      style={{ width: 22, height: 22 }}
                      onClick={() => {
                        const next = [...preferences.focusPresets];
                        next[idx] = steppedLength(val, -1, SESSION_RANGE);
                        window.focusAPI.setFocusPresets(next);
                      }}
                    >
                      <Minus size={11} />
                    </button>
                    <span className="tabular" style={{ fontWeight: 600 }}>{val}m</span>
                    <button
                      className="btn-icon"
                      style={{ width: 22, height: 22 }}
                      onClick={() => {
                        const next = [...preferences.focusPresets];
                        next[idx] = steppedLength(val, 1, SESSION_RANGE);
                        window.focusAPI.setFocusPresets(next);
                      }}
                    >
                      <Plus size={11} />
                    </button>
                  </div>
                ))}
              </div>

              <div className="section-label">Break lengths (5–30 min)</div>
              <div style={{ display: 'grid', gridTemplateColumns: 'repeat(5, 1fr)', gap: 8 }}>
                {preferences.breakPresets.map((val, idx) => (
                  <div
                    key={idx}
                    style={{
                      display: 'flex',
                      alignItems: 'center',
                      justifyContent: 'space-between',
                      padding: '4px 6px',
                      borderRadius: 8,
                      background: 'var(--bg-subtle)',
                    }}
                  >
                    <button
                      className="btn-icon"
                      style={{ width: 22, height: 22 }}
                      onClick={() => {
                        const next = [...preferences.breakPresets];
                        next[idx] = steppedLength(val, -1, BREAK_RANGE);
                        window.focusAPI.setBreakPresets(next);
                      }}
                    >
                      <Minus size={11} />
                    </button>
                    <span className="tabular" style={{ fontWeight: 600 }}>{val}m</span>
                    <button
                      className="btn-icon"
                      style={{ width: 22, height: 22 }}
                      onClick={() => {
                        const next = [...preferences.breakPresets];
                        next[idx] = steppedLength(val, 1, BREAK_RANGE);
                        window.focusAPI.setBreakPresets(next);
                      }}
                    >
                      <Plus size={11} />
                    </button>
                  </div>
                ))}
              </div>
            </div>

            <div className="card" style={{ display: 'flex', flexDirection: 'column', gap: 12 }}>
              <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center' }}>
                <div>
                  <div style={{ fontWeight: 500 }}>Chime sounds</div>
                  <div style={{ fontSize: 11, color: 'var(--text-secondary)' }}>Soft chime at session end and break end</div>
                </div>
                <button
                  className={`switch ${preferences.soundsOn ? 'on' : ''}`}
                  onClick={() => window.focusAPI.setSoundsOn(!preferences.soundsOn)}
                />
              </div>

              <div className="divider" />

              <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center' }}>
                <div>
                  <div style={{ fontWeight: 500 }}>Launch at Windows startup</div>
                  <div style={{ fontSize: 11, color: 'var(--text-secondary)' }}>Start Focus quietly in the system tray</div>
                </div>
                <button
                  className={`switch ${preferences.launchAtLogin ? 'on' : ''}`}
                  onClick={() => window.focusAPI.setLaunchAtLogin(!preferences.launchAtLogin)}
                />
              </div>

              <div className="divider" />

              <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', gap: 10 }}>
                <div>
                  <div style={{ fontWeight: 500 }}>Global shortcut</div>
                  <div style={{ fontSize: 11, color: 'var(--text-secondary)' }}>Open Focus from anywhere (e.g. Alt+Shift+F)</div>
                </div>
                <div style={{ display: 'flex', alignItems: 'center', gap: 6 }}>
                  <input
                    value={hotKeyInput}
                    style={{ width: 130, fontSize: 12 }}
                    onChange={(e) => setHotKeyInput(e.target.value)}
                  />
                  <button
                    className="btn-secondary"
                    style={{ padding: '4px 10px', fontSize: 12 }}
                    onClick={async () => {
                      const res = await window.focusAPI.setHotKey(preferences.hotKeyEnabled, hotKeyInput.trim());
                      setHotKeyError(res.ok ? null : res.error ?? 'Failed to register');
                    }}
                  >
                    Apply
                  </button>
                  <button
                    className={`switch ${preferences.hotKeyEnabled ? 'on' : ''}`}
                    onClick={() => window.focusAPI.setHotKey(!preferences.hotKeyEnabled, preferences.hotKey)}
                  />
                </div>
              </div>
              {hotKeyError && <div style={{ fontSize: 11, color: 'var(--red)' }}>{hotKeyError}</div>}
            </div>
          </>
        )}

        {/* GOALS */}
        {tab === 'goals' && (
          <>
            <div className="card" style={{ display: 'flex', flexDirection: 'column', gap: 10 }}>
              <div className="section-label">Standing daily goals</div>
              <div style={{ display: 'flex', gap: 6 }}>
                <input
                  style={{ flex: 1 }}
                  placeholder="Add a daily goal..."
                  maxLength={60}
                  value={newGoalName}
                  onChange={(e) => setNewGoalName(e.target.value)}
                  onKeyDown={(e) => {
                    if (e.key === 'Enter' && newGoalName.trim()) {
                      window.focusAPI.addHabit(newGoalName.trim());
                      setNewGoalName('');
                    }
                  }}
                />
                <button
                  className="btn-primary"
                  disabled={!newGoalName.trim()}
                  onClick={() => {
                    window.focusAPI.addHabit(newGoalName.trim());
                    setNewGoalName('');
                  }}
                >
                  <Plus size={14} /> Add
                </button>
              </div>

              {standing.map((h, idx) => {
                const days = habitWeekdaysOn(h, todayKey);
                return (
                  <div
                    key={h.id}
                    style={{
                      display: 'flex',
                      flexDirection: 'column',
                      gap: 6,
                      padding: 8,
                      borderRadius: 8,
                      background: 'var(--bg-subtle)',
                    }}
                  >
                    <div style={{ display: 'flex', alignItems: 'center', gap: 6 }}>
                      <input
                        style={{ flex: 1, background: 'transparent', borderColor: 'transparent', fontWeight: 500 }}
                        defaultValue={habitLatestName(h)}
                        onBlur={(e) => {
                          if (e.target.value.trim() && e.target.value.trim() !== habitLatestName(h)) {
                            window.focusAPI.renameHabit(h.id, e.target.value.trim());
                          }
                        }}
                      />
                      <button className="btn-icon" disabled={idx === 0} onClick={() => window.focusAPI.moveHabit(h.id, -1)}>
                        <ArrowUp size={13} />
                      </button>
                      <button className="btn-icon" disabled={idx === standing.length - 1} onClick={() => window.focusAPI.moveHabit(h.id, 1)}>
                        <ArrowDown size={13} />
                      </button>
                      <button className="btn-icon" onClick={() => window.focusAPI.removeHabit(h.id)} title="Remove">
                        <Trash2 size={13} />
                      </button>
                    </div>
                    <div style={{ display: 'flex', gap: 4 }}>
                      {weekdayOrder.map((wd) => {
                        const on = days.includes(wd);
                        return (
                          <button
                            key={wd}
                            className={`chip ${on ? 'active' : ''}`}
                            style={{ padding: '2px 7px', fontSize: 11 }}
                            onClick={() => {
                              const next = on ? days.filter((d) => d !== wd) : [...days, wd];
                              if (next.length > 0) window.focusAPI.setHabitWeekdays(h.id, next);
                            }}
                          >
                            {WEEKDAY_LETTER[wd - 1]}
                          </button>
                        );
                      })}
                    </div>
                  </div>
                );
              })}

              {oneOffs.length > 0 && (
                <>
                  <div className="section-label" style={{ marginTop: 6 }}>Only this day</div>
                  {oneOffs.map((h) => (
                    <div
                      key={h.id}
                      style={{
                        display: 'flex',
                        alignItems: 'center',
                        justifyContent: 'space-between',
                        padding: '6px 8px',
                        borderRadius: 8,
                        background: 'var(--bg-subtle)',
                      }}
                    >
                      <span>{h.name}</span>
                      <button className="btn-icon" onClick={() => window.focusAPI.removeHabit(h.id)}>
                        <Trash2 size={13} />
                      </button>
                    </div>
                  ))}
                </>
              )}
            </div>

            <div className="card" style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center' }}>
              <div>
                <div style={{ fontWeight: 500 }}>Evening reminder</div>
                <div style={{ fontSize: 11, color: 'var(--text-secondary)' }}>
                  Notify at {fmtMinutesOfDay(preferences.goalReminderMinutes)} if any goal is unticked
                </div>
              </div>
              <div style={{ display: 'flex', alignItems: 'center', gap: 8 }}>
                <input
                  type="time"
                  value={`${String(Math.floor(preferences.goalReminderMinutes / 60)).padStart(2, '0')}:${String(preferences.goalReminderMinutes % 60).padStart(2, '0')}`}
                  onChange={(e) => {
                    const [h, m] = e.target.value.split(':').map(Number);
                    if (!Number.isNaN(h) && !Number.isNaN(m)) {
                      window.focusAPI.setGoalReminder(preferences.goalReminderOn, h * 60 + m);
                    }
                  }}
                />
                <button
                  className={`switch ${preferences.goalReminderOn ? 'on' : ''}`}
                  onClick={() =>
                    window.focusAPI.setGoalReminder(!preferences.goalReminderOn, preferences.goalReminderMinutes)
                  }
                />
              </div>
            </div>
          </>
        )}

        {/* TOPICS */}
        {tab === 'topics' && (
          <div className="card" style={{ display: 'flex', flexDirection: 'column', gap: 10 }}>
            <div className="section-label">Study topics & weekly targets</div>
            <div style={{ display: 'flex', gap: 6 }}>
              <input
                style={{ flex: 1 }}
                placeholder="New topic name..."
                maxLength={40}
                value={newTopicName}
                onChange={(e) => setNewTopicName(e.target.value)}
                onKeyDown={(e) => {
                  if (e.key === 'Enter' && newTopicName.trim()) {
                    window.focusAPI.addSubject(newTopicName.trim());
                    setNewTopicName('');
                  }
                }}
              />
              <button
                className="btn-primary"
                disabled={!newTopicName.trim()}
                onClick={() => {
                  window.focusAPI.addSubject(newTopicName.trim());
                  setNewTopicName('');
                }}
              >
                <Plus size={14} /> Add
              </button>
            </div>

            {activeSubjects.map((s, idx) => {
              const wkTarget = weeklyTopicMinutes(preferences.weeklyTopics, s.id, today);
              return (
                <div
                  key={s.id}
                  style={{
                    display: 'flex',
                    alignItems: 'center',
                    gap: 8,
                    padding: 8,
                    borderRadius: 8,
                    background: 'var(--bg-subtle)',
                  }}
                >
                  <select
                    aria-label="Topic color"
                    value={s.color}
                    onChange={(e) => window.focusAPI.setSubjectColor(s.id, e.target.value as SubjectColor)}
                    style={{ width: 78, fontSize: 11 }}
                  >
                    {SUBJECT_COLORS.map((c) => (
                      <option key={c} value={c}>
                        {c}
                      </option>
                    ))}
                  </select>
                  <span className="dot" style={{ background: subjectColorVar(s.color) }} />
                  <input
                    style={{ flex: 1, background: 'transparent', borderColor: 'transparent', fontWeight: 500 }}
                    defaultValue={s.name}
                    onBlur={(e) => {
                      if (e.target.value.trim() && e.target.value.trim() !== s.name) {
                        window.focusAPI.renameSubject(s.id, e.target.value.trim());
                      }
                    }}
                  />
                  <div style={{ display: 'flex', alignItems: 'center', gap: 3 }} title="Weekly target (30m steps)">
                    <button
                      className="btn-icon"
                      style={{ width: 22, height: 22 }}
                      disabled={wkTarget <= 0}
                      onClick={() => window.focusAPI.setWeeklyTopicTarget(s.id, Math.max(0, wkTarget - 30))}
                    >
                      <Minus size={11} />
                    </button>
                    <span className="tabular" style={{ fontSize: 11, minWidth: 44, textAlign: 'center', color: 'var(--text-secondary)' }}>
                      {wkTarget === 0 ? 'No goal' : fmtDuration(wkTarget * 60)}
                    </span>
                    <button
                      className="btn-icon"
                      style={{ width: 22, height: 22 }}
                      onClick={() => window.focusAPI.setWeeklyTopicTarget(s.id, wkTarget + 30)}
                    >
                      <Plus size={11} />
                    </button>
                  </div>
                  <button className="btn-icon" disabled={idx === 0} onClick={() => window.focusAPI.moveSubject(s.id, -1)}>
                    <ArrowUp size={13} />
                  </button>
                  <button className="btn-icon" disabled={idx === activeSubjects.length - 1} onClick={() => window.focusAPI.moveSubject(s.id, 1)}>
                    <ArrowDown size={13} />
                  </button>
                  <button className="btn-icon" title="Archive or remove" onClick={() => window.focusAPI.removeSubject(s.id)}>
                    <Archive size={13} />
                  </button>
                </div>
              );
            })}

            {archivedSubjects.length > 0 && (
              <>
                <div className="section-label" style={{ marginTop: 8 }}>Archived</div>
                {archivedSubjects.map((s) => (
                  <div
                    key={s.id}
                    style={{
                      display: 'flex',
                      alignItems: 'center',
                      justifyContent: 'space-between',
                      padding: '6px 8px',
                      borderRadius: 8,
                      background: 'var(--bg-subtle)',
                      opacity: 0.7,
                    }}
                  >
                    <span style={{ display: 'inline-flex', alignItems: 'center', gap: 6 }}>
                      <span className="dot" style={{ background: subjectColorVar(s.color) }} />
                      {s.name}
                    </span>
                    <button
                      className="chip"
                      onClick={() => window.focusAPI.setSubjectArchived(s.id, false)}
                    >
                      Restore
                    </button>
                  </div>
                ))}
              </>
            )}
          </div>
        )}

        {/* DISTRACTIONS */}
        {tab === 'distractions' && (
          <>
            <div className="card" style={{ display: 'flex', flexDirection: 'column', gap: 10 }}>
              <div className="section-label">Distracting Windows apps</div>
              <div style={{ display: 'flex', flexWrap: 'wrap', gap: 6 }}>
                {preferences.distractingApps.map((a) => (
                  <span key={a.processName} className="chip" style={{ gap: 6 }}>
                    <span>{a.name}</span>
                    <span style={{ fontSize: 10, color: 'var(--text-tertiary)' }}>({a.processName}.exe)</span>
                    <button onClick={() => window.focusAPI.removeDistractingApp(a.processName)} aria-label={`Remove ${a.name}`}>
                      <Trash2 size={11} />
                    </button>
                  </span>
                ))}
              </div>

              {runningApps.length > 0 && (
                <div style={{ display: 'flex', flexDirection: 'column', gap: 5 }}>
                  <div style={{ fontSize: 11, color: 'var(--text-secondary)' }}>Quick-add from running apps:</div>
                  <div style={{ display: 'flex', flexWrap: 'wrap', gap: 5 }}>
                    {runningApps
                      .filter((r) => !preferences.distractingApps.some((a) => a.processName === r.processName))
                      .slice(0, 10)
                      .map((r) => (
                        <button
                          key={r.processName}
                          className="chip"
                          onClick={() => window.focusAPI.addDistractingApp(r)}
                        >
                          <Plus size={11} /> {r.name}
                        </button>
                      ))}
                  </div>
                </div>
              )}

              <div style={{ display: 'flex', gap: 6 }}>
                <input
                  placeholder="Process name (e.g. discord)"
                  value={manualProc}
                  onChange={(e) => setManualProc(e.target.value)}
                  style={{ flex: 1 }}
                />
                <input
                  placeholder="Display name (e.g. Discord)"
                  value={manualAppName}
                  onChange={(e) => setManualAppName(e.target.value)}
                  style={{ flex: 1 }}
                />
                <button
                  className="btn-secondary"
                  disabled={!manualProc.trim()}
                  onClick={() => {
                    window.focusAPI.addDistractingApp({
                      processName: manualProc.trim(),
                      name: manualAppName.trim() || manualProc.trim(),
                    });
                    setManualProc('');
                    setManualAppName('');
                  }}
                >
                  Add
                </button>
              </div>
            </div>

            <div className="card" style={{ display: 'flex', flexDirection: 'column', gap: 10 }}>
              <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center' }}>
                <span className="section-label">Distracting websites</span>
                <button className="chip" onClick={() => window.focusAPI.restoreDefaultSites()}>
                  <RotateCcw size={11} /> Restore Default Sites
                </button>
              </div>
              <div style={{ display: 'flex', gap: 6 }}>
                <input
                  style={{ flex: 1 }}
                  placeholder="e.g. reddit.com"
                  value={newSite}
                  onChange={(e) => setNewSite(e.target.value)}
                  onKeyDown={async (e) => {
                    if (e.key === 'Enter' && newSite.trim()) {
                      const res = await window.focusAPI.addDistractingSite(newSite);
                      if (res.ok) {
                        setNewSite('');
                        setSiteError(null);
                      } else {
                        setSiteError(res.error ?? 'Invalid domain');
                      }
                    }
                  }}
                />
                <button
                  className="btn-primary"
                  onClick={async () => {
                    const res = await window.focusAPI.addDistractingSite(newSite);
                    if (res.ok) {
                      setNewSite('');
                      setSiteError(null);
                    } else {
                      setSiteError(res.error ?? 'Invalid domain');
                    }
                  }}
                >
                  Add
                </button>
              </div>
              {siteError && <div style={{ fontSize: 11, color: 'var(--red)' }}>{siteError}</div>}
              <div style={{ display: 'flex', flexWrap: 'wrap', gap: 6 }}>
                {preferences.distractingSites.map((domain) => (
                  <span key={domain} className="chip">
                    {domain}
                    <button onClick={() => window.focusAPI.removeDistractingSite(domain)}>
                      <Trash2 size={11} />
                    </button>
                  </span>
                ))}
              </div>
            </div>

            <div className="card" style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center' }}>
              <div>
                <div style={{ fontWeight: 500 }}>
                  Edge / Chrome extension:{' '}
                  <span style={{ color: extensionConnected ? 'var(--green)' : 'var(--text-secondary)' }}>
                    {extensionConnected ? 'Connected' : 'Not connected'}
                  </span>
                </div>
                <div style={{ fontSize: 11, color: 'var(--text-secondary)' }}>
                  {bridgeError ?? 'Load unpacked from the Extension folder in edge://extensions or chrome://extensions'}
                </div>
              </div>
              <button className="btn-secondary" onClick={() => window.focusAPI.openExtensionFolder()}>
                <FolderOpen size={14} /> Show Extension Folder
              </button>
            </div>
          </>
        )}

        {/* DATA */}
        {tab === 'data' && (
          <>
            <div className="card" style={{ display: 'flex', flexDirection: 'column', gap: 10 }}>
              <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center' }}>
                <div>
                  <div style={{ fontWeight: 600 }}>{snapshots.length} saved sessions</div>
                  <div style={{ fontSize: 11, color: 'var(--text-secondary)' }}>All data stays locally on this PC.</div>
                </div>
                <button className="btn-secondary" onClick={() => window.focusAPI.openDataFolder()}>
                  <FolderOpen size={14} /> Show in Explorer
                </button>
              </div>

              <div className="divider" />

              <div style={{ display: 'flex', gap: 8 }}>
                <button className="btn-secondary" style={{ flex: 1 }} onClick={() => window.focusAPI.exportSessionsCSV()}>
                  <Download size={14} /> Export Sessions CSV…
                </button>
                <button className="btn-secondary" style={{ flex: 1 }} onClick={() => window.focusAPI.exportGoalsCSV()}>
                  <Download size={14} /> Export Goals CSV…
                </button>
              </div>

              <div className="divider" />

              <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center' }}>
                <div>
                  <div style={{ fontWeight: 500 }}>Automatic weekly backups</div>
                  <div style={{ fontSize: 11, color: 'var(--text-secondary)' }}>
                    {backups.length === 0
                      ? 'First backup will be created automatically'
                      : `${backups.length} backup${backups.length === 1 ? '' : 's'} · latest ${new Date(backups[backups.length - 1].dateISO).toLocaleDateString()}`}
                  </div>
                </div>
                <button className="btn-secondary" onClick={() => window.focusAPI.openBackupsFolder()}>
                  <FolderOpen size={14} /> Open Backups
                </button>
              </div>
            </div>

            <div className="card" style={{ display: 'flex', flexDirection: 'column', gap: 10, borderColor: 'var(--red-soft)' }}>
              <div style={{ fontWeight: 600, color: 'var(--red)' }}>Reset All Data</div>
              <div style={{ fontSize: 12, color: 'var(--text-secondary)' }}>
                Clears all saved sessions, topics, and daily goal ticks. This cannot be undone.
              </div>
              {resetting ? (
                <div style={{ display: 'flex', gap: 8, alignItems: 'center' }}>
                  <input
                    placeholder="Type RESET to confirm"
                    value={resetConfirm}
                    onChange={(e) => setResetConfirm(e.target.value)}
                    style={{ flex: 1 }}
                  />
                  <button
                    className="btn-danger"
                    disabled={resetConfirm !== 'RESET'}
                    onClick={async () => {
                      await window.focusAPI.resetAllData();
                      setResetting(false);
                      setResetConfirm('');
                    }}
                  >
                    Confirm Reset
                  </button>
                  <button className="btn-secondary" onClick={() => { setResetting(false); setResetConfirm(''); }}>
                    Cancel
                  </button>
                </div>
              ) : (
                <div>
                  <button className="btn-danger" onClick={() => setResetting(true)}>
                    Reset All Data…
                  </button>
                </div>
              )}
            </div>
          </>
        )}
      </div>
    </div>
  );
};

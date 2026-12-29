import React, { useEffect, useMemo, useState } from 'react';
import { Bell, Play } from 'lucide-react';
import { AppStatePayload } from '../../shared/types';
import { menuOptions, NO_BREAK } from '../../shared/preferences';
import { subjectColorVar } from '../../shared/format';

interface Props {
  state: AppStatePayload;
}

export const BreakOverPanelView: React.FC<Props> = ({ state }) => {
  const { breakOver, subjects, preferences, nextIntention } = state;
  const activeSubjects = useMemo(
    () => subjects.filter((s) => !s.isArchived).sort((a, b) => a.sortIndex - b.sortIndex),
    [subjects],
  );

  const [subjectID, setSubjectID] = useState<string>(
    breakOver?.subjectID ?? activeSubjects[0]?.id ?? '',
  );
  const [minutes, setMinutes] = useState<number>(breakOver?.minutes ?? preferences.lastSessionMinutes);
  const [breakMinutes, setBreakMinutes] = useState<number>(
    breakOver?.breakMinutes ?? preferences.lastBreakMinutes,
  );

  useEffect(() => {
    document.body.classList.add('transparent-bg');
    return () => document.body.classList.remove('transparent-bg');
  }, []);

  useEffect(() => {
    if (breakOver) {
      setSubjectID(breakOver.subjectID);
      setMinutes(breakOver.minutes);
      setBreakMinutes(breakOver.breakMinutes);
    }
  }, [breakOver?.subjectID, breakOver?.minutes, breakOver?.breakMinutes]);

  const focusOptions = useMemo(
    () => menuOptions([...preferences.focusPresets, minutes]),
    [preferences.focusPresets, minutes],
  );
  const breakOptions = useMemo(
    () =>
      breakMinutes === NO_BREAK
        ? menuOptions(preferences.breakPresets)
        : menuOptions([...preferences.breakPresets, breakMinutes]),
    [preferences.breakPresets, breakMinutes],
  );

  const start = () => {
    if (!subjectID) return;
    window.focusAPI.startFromBreakOver(subjectID, minutes, breakMinutes);
  };

  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      if (e.key === 'Escape') {
        e.preventDefault();
        window.focusAPI.dismissBreakOver();
      } else if (e.key === 'Enter' && (e.target as HTMLElement)?.tagName !== 'SELECT') {
        e.preventDefault();
        start();
      }
    };
    window.addEventListener('keydown', onKey);
    return () => window.removeEventListener('keydown', onKey);
  }, [subjectID, minutes, breakMinutes]);

  const selected = activeSubjects.find((s) => s.id === subjectID);

  return (
    <div className="floating-panel" style={{ display: 'flex', flexDirection: 'column', gap: 14 }}>
      <div style={{ display: 'flex', flexDirection: 'column', alignItems: 'center', gap: 8 }}>
        <div
          style={{
            width: 44,
            height: 44,
            borderRadius: 99,
            background: 'var(--accent-soft)',
            color: 'var(--accent)',
            display: 'flex',
            alignItems: 'center',
            justifyContent: 'center',
          }}
        >
          <Bell size={20} />
        </div>
        <div style={{ fontSize: 16, fontWeight: 600 }}>Break's over</div>
        <div className="pill tabular">
          {selected && <span className="dot" style={{ background: subjectColorVar(selected.color) }} />}
          <span>{selected?.name ?? 'Focus'}</span>
          <span>·</span>
          <span>{minutes}m focus</span>
          <span>·</span>
          <span>{breakMinutes === NO_BREAK ? 'No break' : `${breakMinutes}m break`}</span>
        </div>
      </div>

      <div className="card" style={{ display: 'flex', flexDirection: 'column', gap: 10 }}>
        <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center' }}>
          <span className="section-label">Topic</span>
          <select value={subjectID} onChange={(e) => setSubjectID(e.target.value)}>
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

        <div style={{ display: 'flex', flexDirection: 'column', gap: 5 }}>
          <span className="section-label">Length</span>
          <div style={{ display: 'flex', flexWrap: 'wrap', gap: 5 }}>
            {focusOptions.map((m) => (
              <button
                key={m}
                className={`chip tabular ${minutes === m ? 'active' : ''}`}
                onClick={() => setMinutes(m)}
              >
                {m}m
              </button>
            ))}
          </div>
        </div>

        <div style={{ display: 'flex', flexDirection: 'column', gap: 5 }}>
          <span className="section-label">Break after</span>
          <div style={{ display: 'flex', flexWrap: 'wrap', gap: 5 }}>
            {breakOptions.map((m) => (
              <button
                key={m}
                className={`chip tabular ${breakMinutes === m ? 'active' : ''}`}
                onClick={() => setBreakMinutes(m)}
              >
                {m}m
              </button>
            ))}
            <button
              className={`chip ${breakMinutes === NO_BREAK ? 'active' : ''}`}
              onClick={() => setBreakMinutes(NO_BREAK)}
            >
              None
            </button>
          </div>
        </div>
      </div>

      <div style={{ display: 'flex', gap: 8 }}>
        <button
          className="btn-secondary"
          style={{ flex: 1 }}
          onClick={() => window.focusAPI.dismissBreakOver()}
        >
          Not Now
        </button>
        <button className="btn-primary" style={{ flex: 1 }} disabled={!subjectID} onClick={start}>
          <Play size={13} /> Start {selected?.name ?? 'Focus'}
        </button>
      </div>
    </div>
  );
};

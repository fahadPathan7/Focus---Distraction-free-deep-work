import React, { useState } from 'react';
import { ArrowRight, Check, FolderOpen, Minus, Plus } from 'lucide-react';
import { AppStatePayload } from '../../shared/types';
import { GOAL_HISTORY_RANGE, GOAL_HISTORY_STEP } from '../../shared/scoring';
import { fmtDuration, subjectColorVar } from '../../shared/format';

interface Props {
  state: AppStatePayload;
}

export const OnboardingView: React.FC<Props> = ({ state }) => {
  const [step, setStep] = useState(0);
  const [goalMinutes, setGoalMinutes] = useState(180);
  const [topicInput, setTopicInput] = useState('');
  const [siteInput, setSiteInput] = useState('');

  const { subjects, preferences } = state;

  const handleAddTopic = async () => {
    if (!topicInput.trim()) return;
    await window.focusAPI.addSubject(topicInput.trim());
    setTopicInput('');
  };

  return (
    <div style={{ display: 'flex', flexDirection: 'column', height: '100%', padding: 24, justifyContent: 'space-between' }}>
      <div style={{ display: 'flex', flexDirection: 'column', gap: 16 }}>
        <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center' }}>
          <span className="pill">Step {step + 1} of 3</span>
          <button
            style={{ fontSize: 12, color: 'var(--text-secondary)' }}
            onClick={() => window.focusAPI.completeOnboarding()}
          >
            Skip
          </button>
        </div>

        {step === 0 && (
          <div style={{ display: 'flex', flexDirection: 'column', gap: 14, paddingTop: 12 }}>
            <h1 style={{ fontSize: 22, fontWeight: 700 }}>Set your daily goal</h1>
            <p style={{ color: 'var(--text-secondary)' }}>
              How many hours of focused study are you aiming for each day? You can customize individual weekdays anytime in Settings.
            </p>
            <div className="card" style={{ display: 'flex', alignItems: 'center', justifyContent: 'center', gap: 20, padding: 24 }}>
              <button
                className="btn-secondary"
                disabled={goalMinutes <= GOAL_HISTORY_RANGE.min}
                onClick={() => setGoalMinutes((m) => Math.max(GOAL_HISTORY_RANGE.min, m - GOAL_HISTORY_STEP))}
              >
                <Minus size={16} />
              </button>
              <span className="tabular" style={{ fontSize: 32, fontWeight: 700, minWidth: 110, textAlign: 'center' }}>
                {fmtDuration(goalMinutes * 60)}
              </span>
              <button
                className="btn-secondary"
                disabled={goalMinutes >= GOAL_HISTORY_RANGE.max}
                onClick={() => setGoalMinutes((m) => Math.min(GOAL_HISTORY_RANGE.max, m + GOAL_HISTORY_STEP))}
              >
                <Plus size={16} />
              </button>
            </div>
          </div>
        )}

        {step === 1 && (
          <div style={{ display: 'flex', flexDirection: 'column', gap: 12, paddingTop: 12 }}>
            <h1 style={{ fontSize: 22, fontWeight: 700 }}>What are you studying?</h1>
            <p style={{ color: 'var(--text-secondary)' }}>
              Add 1 to 5 topics so you can start a session in one click.
            </p>
            <div style={{ display: 'flex', gap: 6 }}>
              <input
                autoFocus
                style={{ flex: 1 }}
                placeholder="e.g. Math, Physics, Coding"
                value={topicInput}
                onChange={(e) => setTopicInput(e.target.value)}
                onKeyDown={(e) => {
                  if (e.key === 'Enter') handleAddTopic();
                }}
              />
              <button className="btn-primary" onClick={handleAddTopic}>
                Add
              </button>
            </div>
            <div style={{ display: 'flex', flexWrap: 'wrap', gap: 6 }}>
              {subjects.map((s) => (
                <span key={s.id} className="chip">
                  <span className="dot" style={{ background: subjectColorVar(s.color) }} />
                  {s.name}
                </span>
              ))}
            </div>
          </div>
        )}

        {step === 2 && (
          <div style={{ display: 'flex', flexDirection: 'column', gap: 12, paddingTop: 12 }}>
            <h1 style={{ fontSize: 22, fontWeight: 700 }}>Optional: catch distractions</h1>
            <p style={{ color: 'var(--text-secondary)' }}>
              During a focus session, Focus gently warns you if you open a distracting Windows app or website — never hard blocking.
            </p>
            <div className="card" style={{ display: 'flex', flexDirection: 'column', gap: 8 }}>
              <div className="section-label">Websites ({preferences.distractingSites.length})</div>
              <div style={{ display: 'flex', gap: 6 }}>
                <input
                  style={{ flex: 1 }}
                  placeholder="Add a domain (e.g. youtube.com)"
                  value={siteInput}
                  onChange={(e) => setSiteInput(e.target.value)}
                  onKeyDown={async (e) => {
                    if (e.key === 'Enter' && siteInput.trim()) {
                      const res = await window.focusAPI.addDistractingSite(siteInput);
                      if (res.ok) setSiteInput('');
                    }
                  }}
                />
                <button
                  className="btn-secondary"
                  onClick={async () => {
                    const res = await window.focusAPI.addDistractingSite(siteInput);
                    if (res.ok) setSiteInput('');
                  }}
                >
                  Add
                </button>
              </div>
              <button
                className="btn-secondary"
                onClick={() => window.focusAPI.openExtensionFolder()}
              >
                <FolderOpen size={14} /> Open Edge / Chrome Extension Folder
              </button>
            </div>
            <div style={{ fontSize: 12, color: 'var(--text-secondary)' }}>
              You're ready. Start from the system tray icon anytime.
            </div>
          </div>
        )}
      </div>

      <div style={{ display: 'flex', justifyContent: 'space-between' }}>
        <button
          className="btn-secondary"
          disabled={step === 0}
          onClick={() => setStep((s) => Math.max(0, s - 1))}
        >
          Back
        </button>
        {step < 2 ? (
          <button
            className="btn-primary"
            onClick={async () => {
              if (step === 0) await window.focusAPI.setAllWeekdayTargets(goalMinutes);
              setStep((s) => s + 1);
            }}
          >
            Continue <ArrowRight size={14} />
          </button>
        ) : (
          <button
            className="btn-primary"
            onClick={() => window.focusAPI.completeOnboarding()}
          >
            <Check size={14} /> Get Started
          </button>
        )}
      </div>
    </div>
  );
};

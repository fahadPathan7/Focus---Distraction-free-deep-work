import React, { useEffect } from 'react';
import { Hourglass } from 'lucide-react';
import { AppStatePayload } from '../../shared/types';

interface Props {
  state: AppStatePayload;
}

export const WarningPanelView: React.FC<Props> = ({ state }) => {
  const { warning } = state;

  useEffect(() => {
    document.body.classList.add('transparent-bg');
    return () => document.body.classList.remove('transparent-bg');
  }, []);

  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      if (e.key === 'Enter') {
        e.preventDefault();
        window.focusAPI.respondWarning('goBack');
      }
    };
    window.addEventListener('keydown', onKey);
    return () => window.removeEventListener('keydown', onKey);
  }, []);

  if (!warning) return null;

  return (
    <div
      className="floating-panel"
      style={{ display: 'flex', flexDirection: 'column', alignItems: 'center', gap: 14, textAlign: 'center' }}
    >
      <div
        style={{
          width: 46,
          height: 46,
          borderRadius: 99,
          background: 'var(--orange-soft)',
          color: 'var(--orange)',
          display: 'flex',
          alignItems: 'center',
          justifyContent: 'center',
        }}
      >
        <Hourglass size={22} />
      </div>

      <div style={{ display: 'flex', flexDirection: 'column', gap: 4 }}>
        <div style={{ fontSize: 16, fontWeight: 600 }}>You're in a focus session</div>
        <div className="tabular" style={{ fontSize: 12, color: 'var(--text-secondary)' }}>
          {warning.subtitle}
        </div>
        <div style={{ fontSize: 12, color: 'var(--text-secondary)', marginTop: 2 }}>
          {warning.appName} can wait until your break.
        </div>
      </div>

      <div style={{ display: 'flex', flexDirection: 'column', gap: 8, width: '100%' }}>
        <button
          className="btn-primary"
          style={{ width: '100%', padding: '9px 14px' }}
          onClick={() => window.focusAPI.respondWarning('goBack')}
        >
          Go Back
        </button>
        <div style={{ display: 'grid', gridTemplateColumns: '1fr 1fr', gap: 8 }}>
          <button
            className="btn-secondary"
            style={{ flexDirection: 'column', gap: 1, padding: '7px 8px' }}
            onClick={() => window.focusAPI.respondWarning('needThis')}
          >
            <span style={{ fontSize: 12, fontWeight: 600 }}>I Need This</span>
            <span style={{ fontSize: 10, color: 'var(--text-secondary)' }}>For study, not a slip</span>
          </button>
          <button
            className="btn-secondary"
            style={{ flexDirection: 'column', gap: 1, padding: '7px 8px' }}
            onClick={() => window.focusAPI.respondWarning('continue')}
          >
            <span style={{ fontSize: 12, fontWeight: 600 }}>Continue Anyway</span>
            <span style={{ fontSize: 10, color: 'var(--text-secondary)' }}>Counts as a slip</span>
          </button>
        </div>
      </div>
    </div>
  );
};

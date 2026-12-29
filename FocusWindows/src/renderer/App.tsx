import React, { useEffect, useState } from 'react';
import { useAppState } from './useAppState';
import { PopoverView } from './views/PopoverView';
import { RatingPanelView } from './views/RatingPanelView';
import { BreakOverPanelView } from './views/BreakOverPanelView';
import { WarningPanelView } from './views/WarningPanelView';
import { StatsView } from './views/StatsView';
import { SettingsView } from './views/SettingsView';
import { OnboardingView } from './views/OnboardingView';

function parseHash(): { route: string; sub?: string } {
  const raw = window.location.hash.replace(/^#\/?/, '');
  const [route = 'popover', sub] = raw.split('/');
  return { route, sub };
}

export default function App() {
  const { state, now } = useAppState();
  const [loc, setLoc] = useState(parseHash);

  useEffect(() => {
    const onHash = () => setLoc(parseHash());
    window.addEventListener('hashchange', onHash);
    return () => window.removeEventListener('hashchange', onHash);
  }, []);

  if (!state) {
    return (
      <div
        style={{
          height: '100%',
          display: 'flex',
          alignItems: 'center',
          justifyContent: 'center',
          color: 'var(--text-secondary)',
          fontSize: 12,
        }}
      >
        Loading…
      </div>
    );
  }

  switch (loc.route) {
    case 'rating':
      return <RatingPanelView state={state} now={now} />;
    case 'break-over':
      return <BreakOverPanelView state={state} />;
    case 'warning':
      return <WarningPanelView state={state} />;
    case 'stats':
      return <StatsView state={state} now={now} initialTab={loc.sub} />;
    case 'settings':
      return <SettingsView state={state} now={now} initialTab={loc.sub} />;
    case 'onboarding':
      return <OnboardingView state={state} />;
    case 'popover':
    default:
      return <PopoverView state={state} now={now} />;
  }
}

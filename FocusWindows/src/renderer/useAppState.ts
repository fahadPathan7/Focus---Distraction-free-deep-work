import React, { useEffect, useState } from 'react';
import { AppStatePayload } from '../shared/types';
import type { FocusAPI } from '../preload/index';

declare global {
  interface Window {
    focusAPI: FocusAPI;
  }
}

export function useAppState(): { state: AppStatePayload | null; now: Date } {
  const [state, setState] = useState<AppStatePayload | null>(null);
  const [now, setNow] = useState<Date>(() => new Date());

  useEffect(() => {
    let mounted = true;
    window.focusAPI.getState().then((initial) => {
      if (mounted) setState(initial);
    });
    const unsub = window.focusAPI.onStateChange((next) => {
      if (mounted) {
        setState(next);
        setNow(new Date());
      }
    });
    const unsubSound = window.focusAPI.onPlaySound((kind) => {
      playChime(kind);
    });
    return () => {
      mounted = false;
      unsub();
      unsubSound();
    };
  }, []);

  // Tick local display clock once per second only while focusing or on break
  useEffect(() => {
    if (!state) return;
    if (state.phase.type === 'idle' && !state.undo && !state.pendingRating?.resumable) return;
    const id = setInterval(() => setNow(new Date()), 500);
    return () => clearInterval(id);
  }, [state?.phase.type, Boolean(state?.undo), Boolean(state?.pendingRating?.resumable)]);

  return { state, now };
}

/** Synthesizes a soft, calm chime using Web Audio (matches macOS chimes, zero file-path issues). */
function playChime(kind: 'focus-end' | 'break-end'): void {
  try {
    const AudioCtx = window.AudioContext || (window as unknown as { webkitAudioContext: typeof AudioContext }).webkitAudioContext;
    if (!AudioCtx) return;
    const ctx = new AudioCtx();
    const notes = kind === 'focus-end' ? [523.25, 659.25, 783.99] : [587.33, 440.0];
    notes.forEach((freq, i) => {
      const osc = ctx.createOscillator();
      const gain = ctx.createGain();
      osc.type = 'sine';
      osc.frequency.value = freq;
      const start = ctx.currentTime + i * 0.16;
      gain.gain.setValueAtTime(0.0001, start);
      gain.gain.exponentialRampToValueAtTime(0.12, start + 0.03);
      gain.gain.exponentialRampToValueAtTime(0.0001, start + 0.65);
      osc.connect(gain);
      gain.connect(ctx.destination);
      osc.start(start);
      osc.stop(start + 0.7);
    });
  } catch {
    // ignore audio errors
  }
}

import { describe, expect, it } from 'vitest';
import {
  AppClock,
  EngineEvent,
  EngineNotifying,
  EngineStateStoring,
  SessionEngine,
  SessionRecorder,
} from '../src/main/sessionEngine';
import { FinishedSession, PersistedEngineState, TopicTimelineData } from '../src/shared/types';

class FakeClock implements AppClock {
  current: Date;
  constructor(iso: string) {
    this.current = new Date(iso);
  }
  now(): Date {
    return new Date(this.current.getTime());
  }
  advance(seconds: number): void {
    this.current = new Date(this.current.getTime() + seconds * 1000);
  }
}

class MemoryRecorder implements SessionRecorder {
  recorded: FinishedSession[] = [];
  ratings = new Map<string, number>();

  record(session: FinishedSession): void {
    this.recorded.push(session);
  }
  reopenSession(id: string): TopicTimelineData | null {
    const idx = this.recorded.findIndex((s) => s.id === id);
    if (idx < 0) return null;
    const [removed] = this.recorded.splice(idx, 1);
    return { initialSubjectID: removed.subjectID, changes: removed.topicChanges };
  }
  deleteSession(id: string): void {
    this.recorded = this.recorded.filter((s) => s.id !== id);
  }
  setRating(rating: number, sessionID: string): void {
    this.ratings.set(sessionID, rating);
  }
}

class MemoryStateStore implements EngineStateStoring {
  state: PersistedEngineState | null = null;
  load(): PersistedEngineState | null {
    return this.state;
  }
  save(state: PersistedEngineState | null): void {
    this.state = state;
  }
}

const noopNotifier: EngineNotifying = {
  scheduleFocusEnd: () => {},
  scheduleBreakEnd: () => {},
  cancelAll: () => {},
};

describe('SessionEngine', () => {
  it('completes a focus session, enters break, and allows extension within 60s', () => {
    const clock = new FakeClock('2026-12-10T10:00:00.000Z');
    const recorder = new MemoryRecorder();
    const stateStore = new MemoryStateStore();
    const events: EngineEvent[] = [];
    const engine = new SessionEngine(clock, recorder, noopNotifier, stateStore, false);
    engine.breakMinutes = () => 10;
    engine.onEvent = (e) => events.push(e);

    engine.nextIntention = 'Chapter 4 exercises';
    engine.startFocus('subj-1', 25);
    expect(engine.phase.type).toBe('focusing');
    expect(engine.nextIntention).toBe('');

    clock.advance(25 * 60);
    engine.tick();

    expect(recorder.recorded.length).toBe(1);
    expect(recorder.recorded[0].completed).toBe(true);
    expect(recorder.recorded[0].intention).toBe('Chapter 4 exercises');
    expect(engine.phase.type).toBe('onBreak');
    expect(engine.pendingRating).not.toBeNull();
    expect(events.some((e) => e.type === 'focusCompleted')).toBe(true);

    // Extend by +10m within 60s
    clock.advance(20);
    const sid = engine.pendingRating!.sessionID;
    expect(engine.extensionOptions(sid, clock.now())).toEqual([5, 10, 15]);
    expect(engine.extend(sid, 10)).toBe(true);
    expect(engine.phase.type).toBe('focusing');
    expect(recorder.recorded.length).toBe(0); // reopened

    clock.advance(10 * 60);
    engine.tick();
    expect(recorder.recorded.length).toBe(1);
    expect(recorder.recorded[0].plannedMinutes).toBe(35);
    expect(engine.phase.type).toBe('onBreak');
  });

  it('handles pause, long pause interruption, stop, undo, and rating', () => {
    const clock = new FakeClock('2026-12-10T10:00:00.000Z');
    const recorder = new MemoryRecorder();
    const stateStore = new MemoryStateStore();
    const engine = new SessionEngine(clock, recorder, noopNotifier, stateStore, false);

    engine.startFocus('subj-1', 30);
    clock.advance(10 * 60);
    engine.pause();
    clock.advance(90); // >= 60s pause
    engine.resume();

    expect(engine.focusRun?.pauseOffsets).toEqual([600]);

    engine.stop();
    expect(engine.phase.type).toBe('idle');
    expect(engine.undo).not.toBeNull();
    expect(recorder.recorded.length).toBe(1);

    // Undo restores the session and removes the saved record
    engine.undoStop();
    expect(engine.phase.type).toBe('focusing');
    expect(recorder.recorded.length).toBe(0);

    // Stop again and let undo window expire
    engine.stop();
    clock.advance(6);
    engine.tick();
    expect(engine.undo).toBeNull();
    expect(engine.pendingRating).not.toBeNull();

    engine.rate(4);
    expect(engine.pendingRating).toBeNull();
    expect(recorder.ratings.get(recorder.recorded[0].id)).toBe(4);
  });

  it('recovers an interrupted session across relaunch', () => {
    const clock = new FakeClock('2026-12-10T10:00:00.000Z');
    const recorder = new MemoryRecorder();
    const stateStore = new MemoryStateStore();
    const engine1 = new SessionEngine(clock, recorder, noopNotifier, stateStore, false);

    engine1.startFocus('subj-1', 45);
    clock.advance(15 * 60);
    engine1.persistNow();

    // Relaunch 5 minutes later
    clock.advance(5 * 60);
    const engine2 = new SessionEngine(clock, recorder, noopNotifier, stateStore, false);
    const rec = engine2.restorePersistedState();
    expect(rec).not.toBeNull();
    expect(rec!.focusedSeconds).toBeCloseTo(15 * 60, 1);

    engine2.resolveRecovery(true);
    expect(engine2.phase.type).toBe('focusing');
    expect(engine2.focusRun?.pauseOffsets).toEqual([15 * 60]);
  });
});

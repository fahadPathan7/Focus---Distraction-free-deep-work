import crypto from 'crypto';
import {
  BreakRun,
  EnginePhase,
  FinishedSession,
  FocusRun,
  GoalFocusPreset,
  PendingRating,
  PersistedEngineState,
  RecoveryInfo,
  SlipKind,
  TopicTimelineData,
  UndoInfo,
} from '../shared/types';
import { TopicTimeline } from '../shared/scoring';
import { studyDayOf } from '../shared/studyDay';

export const PAUSE_ALLOWANCE_SECONDS = 60;
export const MINIMUM_SAVED_SECONDS = 5 * 60;
export const UNDO_WINDOW_SECONDS = 5;
export const OVERDUE_THRESHOLD_SECONDS = 60;
export const EXTENSION_WINDOW_SECONDS = 60;
export const INTENTION_LIMIT = 30;

export interface AppClock {
  now(): Date;
}

export class SystemClock implements AppClock {
  now(): Date {
    return new Date();
  }
}

export interface SessionRecorder {
  record(session: FinishedSession): void;
  reopenSession(id: string): TopicTimelineData | null;
  deleteSession(id: string): void;
  setRating(rating: number, sessionID: string): void;
}

export interface EngineNotifying {
  scheduleFocusEnd(at: Date, run: FocusRun): void;
  scheduleBreakEnd(at: Date): void;
  cancelAll(): void;
}

export interface EngineStateStoring {
  load(): PersistedEngineState | null;
  save(state: PersistedEngineState | null): void;
}

export type EngineEvent =
  | { type: 'focusCompleted'; pending: PendingRating }
  | { type: 'ratingRequested'; pending: PendingRating }
  | { type: 'breakEnded'; overdue: boolean }
  | { type: 'stopped' };

// Helper functions on FocusRun
export function runIsPaused(run: FocusRun): boolean {
  return run.runningSince === null;
}

export function runFocusedAt(run: FocusRun, now: Date): number {
  const running = run.runningSince
    ? Math.max(0, (now.getTime() - new Date(run.runningSince).getTime()) / 1000)
    : 0;
  return Math.min(run.plannedSeconds, run.accumulated + running);
}

export function runRemainingAt(run: FocusRun, now: Date): number {
  return Math.max(0, run.plannedSeconds - runFocusedAt(run, now));
}

export function runEndsAt(run: FocusRun): Date | null {
  if (!run.runningSince) return null;
  return new Date(new Date(run.runningSince).getTime() + (run.plannedSeconds - run.accumulated) * 1000);
}

export function runCurrentSubjectID(run: FocusRun): string {
  const tl = new TopicTimeline(run.subjectID, run.topicChanges ?? []);
  return tl.latestSubjectID ?? run.subjectID;
}

export function runContinuedTargets(run: FocusRun): Set<string> {
  return new Set(
    run.slips.filter((s) => s.continued || s.needed === true).map((s) => s.target),
  );
}

function noteInterruption(run: FocusRun, from: Date, to: Date, atFocused: number): void {
  const duration = (to.getTime() - from.getTime()) / 1000;
  if (duration > 0) {
    if (!run.gaps) run.gaps = [];
    run.gaps.push({ offset: atFocused, duration });
  }
  if (duration >= PAUSE_ALLOWANCE_SECONDS && atFocused > 0) {
    run.pauseOffsets = [...(run.pauseOffsets ?? []), atFocused];
  }
}

function toFinishedSession(run: FocusRun, endedAt: Date, focused: number, completed: boolean): FinishedSession {
  const changes = (run.topicChanges ?? []).filter((c) => c.offset < focused);
  return {
    id: run.sessionID,
    subjectID: run.subjectID,
    startedAt: run.startedAt,
    endedAt: endedAt.toISOString(),
    plannedMinutes: Math.round(run.plannedSeconds / 60),
    focusedSeconds: focused,
    completed,
    slips: run.slips,
    pauseOffsets: run.pauseOffsets ?? [],
    topicChanges: changes,
    intention: run.intention ?? null,
    gaps: run.gaps,
  };
}

export class SessionEngine {
  phase: EnginePhase = { type: 'idle' };
  pendingRating: PendingRating | null = null;
  undo: UndoInfo | null = null;
  private intentionDraft = '';

  breakMinutes: () => number = () => 10;
  onEvent?: (event: EngineEvent) => void;
  onLinkedGoalCompleted?: (goalID: string, studyDay: Date) => void;
  onTick?: () => void;

  private readonly clock: AppClock;
  private readonly recorder: SessionRecorder;
  private readonly notifier: EngineNotifying;
  private readonly stateStore: EngineStateStoring;
  private readonly autoTick: boolean;
  private timer: ReturnType<typeof setTimeout> | null = null;
  private lastPersistMs = 0;
  private recovering: { run: FocusRun; savedAt: Date } | null = null;

  constructor(
    clock: AppClock,
    recorder: SessionRecorder,
    notifier: EngineNotifying,
    stateStore: EngineStateStoring,
    autoTick: boolean = true,
  ) {
    this.clock = clock;
    this.recorder = recorder;
    this.notifier = notifier;
    this.stateStore = stateStore;
    this.autoTick = autoTick;
  }

  get nextIntention(): string {
    return this.intentionDraft;
  }

  set nextIntention(val: string) {
    this.intentionDraft = val.slice(0, INTENTION_LIMIT).replace(/[\r\n]+/g, ' ');
  }

  get focusRun(): FocusRun | null {
    return this.phase.type === 'focusing' ? this.phase.run : null;
  }

  get breakRun(): BreakRun | null {
    return this.phase.type === 'onBreak' ? this.phase.run : null;
  }

  get isActivelyFocusing(): boolean {
    return this.focusRun !== null && !runIsPaused(this.focusRun);
  }

  get recoveryInfo(): RecoveryInfo | null {
    if (!this.recovering) return null;
    const { run, savedAt } = this.recovering;
    return {
      subjectID: runCurrentSubjectID(run),
      focusedSeconds: runFocusedAt(run, savedAt),
      plannedSeconds: run.plannedSeconds,
      isPaused: runIsPaused(run),
      savedAt: savedAt.toISOString(),
    };
  }

  hasContinued(target: string): boolean {
    return this.focusRun ? runContinuedTargets(this.focusRun).has(target) : false;
  }

  startFocus(
    subjectID: string,
    minutes: number,
    goalID?: string | null,
    preset?: GoalFocusPreset | null,
  ): void {
    this.finalizeUndo();
    if (this.pendingRating) this.pendingRating.resumable = null;
    const now = this.clock.now();
    const rawIntention = (preset?.intention ?? this.nextIntention).trim();
    if (!preset) this.nextIntention = '';
    const run: FocusRun = {
      sessionID: crypto.randomUUID(),
      subjectID,
      plannedSeconds: Math.max(1, minutes) * 60,
      startedAt: now.toISOString(),
      runningSince: now.toISOString(),
      accumulated: 0,
      slips: [],
      intention: rawIntention.length > 0 ? rawIntention : null,
      gaps: [],
      originalBreak: preset ? preset.breakMinutes : null,
      linkedGoalID: goalID ?? null,
    };
    this.notifier.cancelAll();
    this.phase = { type: 'focusing', run };
    const end = runEndsAt(run);
    if (end) this.notifier.scheduleFocusEnd(end, run);
    this.changed();
  }

  correctTopic(
    sessionID: string,
    expectedTopics: TopicTimelineData,
    segment: number,
    subjectID: string,
  ): boolean {
    const run = this.focusRun;
    if (!run || run.sessionID !== sessionID) return false;
    const tl = new TopicTimeline(run.subjectID, run.topicChanges ?? []);
    if (!tl.equals(expectedTopics)) return false;
    if (runFocusedAt(run, this.clock.now()) >= run.plannedSeconds) return false;
    if (!tl.correct(segment, subjectID) || !tl.initialSubjectID) return false;
    const updated: FocusRun = {
      ...run,
      subjectID: tl.initialSubjectID,
      topicChanges: tl.changes,
    };
    this.phase = { type: 'focusing', run: updated };
    const end = runEndsAt(updated);
    if (end) this.notifier.scheduleFocusEnd(end, updated);
    this.changed();
    return true;
  }

  pause(): void {
    const run = this.focusRun;
    if (!run || runIsPaused(run)) return;
    const now = this.clock.now();
    const updated: FocusRun = {
      ...run,
      accumulated: runFocusedAt(run, now),
      runningSince: null,
      pausedAt: now.toISOString(),
    };
    this.phase = { type: 'focusing', run: updated };
    this.notifier.cancelAll();
    this.changed();
  }

  resume(): void {
    const run = this.focusRun;
    if (!run || !runIsPaused(run)) return;
    const now = this.clock.now();
    const updated: FocusRun = {
      ...run,
      gaps: run.gaps ? [...run.gaps] : [],
      pauseOffsets: run.pauseOffsets ? [...run.pauseOffsets] : [],
    };
    if (updated.pausedAt) {
      noteInterruption(updated, new Date(updated.pausedAt), now, updated.accumulated);
    }
    updated.pausedAt = null;
    updated.runningSince = now.toISOString();
    this.phase = { type: 'focusing', run: updated };
    const end = runEndsAt(updated);
    if (end) this.notifier.scheduleFocusEnd(end, updated);
    this.changed();
  }

  togglePause(): void {
    const run = this.focusRun;
    if (!run) return;
    if (runIsPaused(run)) this.resume();
    else this.pause();
  }

  stop(): void {
    const run = this.focusRun;
    if (!run) return;
    this.finalizeUndo();
    const now = this.clock.now();
    const focused = runFocusedAt(run, now);
    this.notifier.cancelAll();
    const shouldRecord = focused >= MINIMUM_SAVED_SECONDS;
    if (shouldRecord) {
      this.recorder.record(toFinishedSession(run, now, focused, false));
    }
    this.undo = {
      run,
      recorded: shouldRecord,
      focusedSeconds: focused,
      expiresAt: new Date(now.getTime() + UNDO_WINDOW_SECONDS * 1000).toISOString(),
    };
    this.phase = { type: 'idle' };
    this.onEvent?.({ type: 'stopped' });
    this.changed();
  }

  undoStop(): void {
    const info = this.undo;
    if (!info) return;
    this.undo = null;
    if (info.recorded) {
      this.recorder.deleteSession(info.run.sessionID);
    }
    this.phase = { type: 'focusing', run: info.run };
    const end = runEndsAt(info.run);
    if (end) this.notifier.scheduleFocusEnd(end, info.run);
    this.changed();
    this.tick();
  }

  skipBreak(): void {
    if (!this.breakRun) return;
    this.notifier.cancelAll();
    this.phase = { type: 'idle' };
    this.changed();
  }

  extensionOptions(sessionID: string, at: Date = this.clock.now()): number[] {
    const pending = this.pendingRating;
    if (
      !pending ||
      !pending.completed ||
      pending.sessionID !== sessionID ||
      !pending.resumable ||
      pending.resumable.sessionID !== sessionID ||
      this.focusRun !== null ||
      this.undo !== null
    ) {
      return [];
    }
    const end = runEndsAt(pending.resumable);
    if (!end) return [];
    const elapsed = (at.getTime() - end.getTime()) / 1000;
    if (elapsed < 0 || elapsed >= EXTENSION_WINDOW_SECONDS) return [];
    const already = pending.resumable.extendedMinutes ?? 0;
    return [5, 10, 15].filter((m) => m + already <= 15);
  }

  extend(sessionID: string, minutes: number): boolean {
    const now = this.clock.now();
    if (!this.extensionOptions(sessionID, now).includes(minutes)) return false;
    const resumable = this.pendingRating?.resumable;
    if (!resumable) return false;
    const end = runEndsAt(resumable);
    if (!end) return false;
    const topics = this.recorder.reopenSession(sessionID);
    if (!topics) return false;

    const updated: FocusRun = {
      ...resumable,
      subjectID: topics.initialSubjectID ?? resumable.subjectID,
      topicChanges: topics.changes,
      accumulated: resumable.plannedSeconds,
      gaps: resumable.gaps ? [...resumable.gaps] : [],
      pauseOffsets: resumable.pauseOffsets ? [...resumable.pauseOffsets] : [],
    };
    noteInterruption(updated, end, now, updated.accumulated);
    updated.extendedMinutes = (updated.extendedMinutes ?? 0) + minutes;
    updated.plannedSeconds += minutes * 60;
    updated.runningSince = now.toISOString();

    this.pendingRating = null;
    this.phase = { type: 'focusing', run: updated };
    this.changed();
    this.notifier.cancelAll();
    const newEnd = runEndsAt(updated);
    if (newEnd) this.notifier.scheduleFocusEnd(newEnd, updated);
    return true;
  }

  rate(rating: number | null): void {
    const pending = this.pendingRating;
    if (!pending) return;
    if (rating !== null) {
      this.recorder.setRating(Math.min(5, Math.max(1, rating)), pending.sessionID);
    }
    this.pendingRating = null;
    this.changed();
  }

  recordSlip(kind: SlipKind, target: string, continued: boolean): void {
    const run = this.focusRun;
    if (!run) return;
    const updated: FocusRun = {
      ...run,
      slips: [
        ...run.slips,
        {
          id: crypto.randomUUID(),
          at: this.clock.now().toISOString(),
          kind,
          target,
          continued,
        },
      ],
    };
    this.phase = { type: 'focusing', run: updated };
    this.changed();
  }

  allowTarget(target: string, kind: SlipKind): void {
    const run = this.focusRun;
    if (!run) return;
    const updated: FocusRun = {
      ...run,
      slips: [
        ...run.slips,
        {
          id: crypto.randomUUID(),
          at: this.clock.now().toISOString(),
          kind,
          target,
          continued: false,
          needed: true,
        },
      ],
    };
    this.phase = { type: 'focusing', run: updated };
    this.changed();
  }

  tick(): void {
    const now = this.clock.now();
    if (this.undo && now.getTime() >= new Date(this.undo.expiresAt).getTime()) {
      this.finalizeUndo();
    }

    if (this.phase.type === 'focusing') {
      const run = this.phase.run;
      if (!runIsPaused(run) && runRemainingAt(run, now) <= 0) {
        this.completeFocus(run, now);
        return;
      }
    } else if (this.phase.type === 'onBreak') {
      const br = this.phase.run;
      const endsMs = new Date(br.endsAt).getTime();
      if (now.getTime() >= endsMs) {
        this.phase = { type: 'idle' };
        const overdue = (now.getTime() - endsMs) / 1000 > OVERDUE_THRESHOLD_SECONDS;
        this.onEvent?.({ type: 'breakEnded', overdue });
        this.changed();
        return;
      }
    }

    if (this.isActivelyFocusing && now.getTime() - this.lastPersistMs >= 15_000) {
      this.persistNow();
    }
    this.onTick?.();
    this.updateTimer();
  }

  private completeFocus(run: FocusRun, now: Date): void {
    const endedAt = runEndsAt(run) ?? now;
    this.recorder.record(toFinishedSession(run, endedAt, run.plannedSeconds, true));
    if (run.linkedGoalID) {
      this.onLinkedGoalCompleted?.(run.linkedGoalID, studyDayOf(new Date(run.startedAt)));
    }
    const minutes = run.originalBreak !== null && run.originalBreak !== undefined
      ? run.originalBreak
      : Math.max(0, this.breakMinutes());
    const candidate: FocusRun = { ...run, originalBreak: minutes };
    const eligible =
      (run.extendedMinutes ?? 0) < 15 &&
      (now.getTime() - endedAt.getTime()) / 1000 < EXTENSION_WINDOW_SECONDS;
    const pending: PendingRating = {
      sessionID: run.sessionID,
      subjectID: run.subjectID,
      focusedSeconds: run.plannedSeconds,
      continuedSlips: run.slips.filter((s) => s.continued).length,
      completed: true,
      resumable: eligible ? candidate : null,
      intention: run.intention ?? null,
    };
    const breakEnd = new Date(endedAt.getTime() + minutes * 60 * 1000);
    if (minutes > 0 && breakEnd > now) {
      this.phase = {
        type: 'onBreak',
        run: { startedAt: endedAt.toISOString(), endsAt: breakEnd.toISOString() },
      };
      this.notifier.scheduleBreakEnd(breakEnd);
    } else {
      this.phase = { type: 'idle' };
    }
    this.pendingRating = pending;
    this.onEvent?.({ type: 'focusCompleted', pending });
    this.changed();
  }

  private finalizeUndo(): void {
    const info = this.undo;
    if (!info) return;
    this.undo = null;
    if (!info.recorded) return;
    const pending: PendingRating = {
      sessionID: info.run.sessionID,
      subjectID: info.run.subjectID,
      focusedSeconds: info.focusedSeconds,
      continuedSlips: info.run.slips.filter((s) => s.continued).length,
      completed: false,
      intention: info.run.intention ?? null,
    };
    this.pendingRating = pending;
    this.persistNow();
    this.onEvent?.({ type: 'ratingRequested', pending });
  }

  private changed(): void {
    this.persistNow();
    this.onTick?.();
    this.updateTimer();
  }

  nextTickDate(at: Date): Date | null {
    if (this.undo) return new Date(this.undo.expiresAt);
    const end = this.focusRun
      ? runEndsAt(this.focusRun)
      : this.breakRun
        ? new Date(this.breakRun.endsAt)
        : null;
    if (!end) return null;
    const seconds = (end.getTime() - at.getTime()) / 1000;
    const nextSeconds = Math.max(0, Math.ceil(seconds) - 1);
    return new Date(end.getTime() - nextSeconds * 1000);
  }

  private updateTimer(): void {
    if (!this.autoTick) return;
    if (this.timer) {
      clearTimeout(this.timer);
      this.timer = null;
    }
    const next = this.nextTickDate(this.clock.now());
    if (!next) return;
    const delay = Math.max(20, next.getTime() - this.clock.now().getTime());
    this.timer = setTimeout(() => {
      this.timer = null;
      this.tick();
    }, delay);
  }

  dispose(): void {
    if (this.timer) {
      clearTimeout(this.timer);
      this.timer = null;
    }
  }

  persistNow(): void {
    const now = this.clock.now();
    this.lastPersistMs = now.getTime();
    if (this.phase.type === 'idle' && this.pendingRating === null) {
      this.stateStore.save(null);
    } else {
      this.stateStore.save({
        phase: this.phase,
        pendingRating: this.pendingRating,
        savedAt: now.toISOString(),
      });
    }
  }

  restorePersistedState(): RecoveryInfo | null {
    const state = this.stateStore.load();
    if (!state) return null;
    this.pendingRating = state.pendingRating;
    if (state.phase.type === 'idle') {
      this.changed();
      return null;
    }
    if (state.phase.type === 'onBreak') {
      const endsAt = new Date(state.phase.run.endsAt);
      if (endsAt > this.clock.now()) {
        this.phase = state.phase;
        this.notifier.scheduleBreakEnd(endsAt);
      }
      this.changed();
      return null;
    }
    // Focusing
    this.notifier.cancelAll();
    const savedAt = new Date(state.savedAt);
    this.recovering = { run: state.phase.run, savedAt };
    return this.recoveryInfo;
  }

  resolveRecovery(resume: boolean): void {
    if (!this.recovering) return;
    const { run, savedAt } = this.recovering;
    this.recovering = null;
    const focused = runFocusedAt(run, savedAt);
    if (resume) {
      const restored: FocusRun = {
        ...run,
        accumulated: focused,
        gaps: run.gaps ? [...run.gaps] : [],
        pauseOffsets: run.pauseOffsets ? [...run.pauseOffsets] : [],
      };
      if (!runIsPaused(run)) {
        noteInterruption(restored, savedAt, this.clock.now(), focused);
      }
      restored.runningSince = runIsPaused(run) ? null : this.clock.now().toISOString();
      this.phase = { type: 'focusing', run: restored };
      const end = runEndsAt(restored);
      if (end) this.notifier.scheduleFocusEnd(end, restored);
    } else {
      if (focused >= MINIMUM_SAVED_SECONDS) {
        this.recorder.record(toFinishedSession(run, savedAt, focused, false));
      }
      this.phase = { type: 'idle' };
    }
    this.changed();
    this.tick();
  }
}

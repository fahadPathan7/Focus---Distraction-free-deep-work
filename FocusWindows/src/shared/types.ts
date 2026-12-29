export type SubjectColor =
  | 'blue'
  | 'indigo'
  | 'purple'
  | 'pink'
  | 'orange'
  | 'yellow'
  | 'green'
  | 'teal';

export const SUBJECT_COLORS: SubjectColor[] = [
  'blue',
  'indigo',
  'purple',
  'pink',
  'orange',
  'yellow',
  'green',
  'teal',
];

export interface SubjectInfo {
  id: string;
  name: string;
  color: SubjectColor;
  sortIndex: number;
  isArchived: boolean;
  createdAt: string; // ISO string
}

export type SlipKind = 'app' | 'website' | 'youtubeShorts';

export interface TopicChange {
  offset: number; // focused seconds
  subjectID: string;
}

export interface TopicTimelineData {
  initialSubjectID: string | null;
  changes: TopicChange[];
}

export interface SlipDraft {
  id: string;
  at: string; // ISO string
  kind: SlipKind;
  target: string;
  continued: boolean;
  /** "I need this": allowed for study, so it isn't a slip. */
  needed?: boolean;
}

export interface FocusGap {
  offset: number;
  duration: number;
}

export interface SessionSnapshot {
  id: string;
  subjectID: string | null;
  startedAt: string; // ISO string
  endedAt: string; // ISO string
  plannedMinutes: number;
  focusedSeconds: number;
  completed: boolean;
  rating: number | null;
  continuedSlips: number;
  pauseOffsets: number[];
  neededCount: number;
  topicChanges: TopicChange[];
  intention?: string | null;
  responses: SlipDraft[];
  gaps?: FocusGap[] | null;
}

export interface FocusRun {
  sessionID: string;
  subjectID: string;
  plannedSeconds: number;
  startedAt: string;
  /** ISO start of current running segment; null while paused. */
  runningSince: string | null;
  /** Focused seconds before current segment. */
  accumulated: number;
  slips: SlipDraft[];
  pausedAt?: string | null;
  pauseOffsets?: number[];
  topicChanges?: TopicChange[];
  intention?: string | null;
  linkedGoalID?: string | null;
  extendedMinutes?: number;
  originalBreak?: number | null;
  gaps?: FocusGap[];
}

export interface BreakRun {
  startedAt: string;
  endsAt: string;
}

export type EnginePhase =
  | { type: 'idle' }
  | { type: 'focusing'; run: FocusRun }
  | { type: 'onBreak'; run: BreakRun };

export interface PendingRating {
  sessionID: string;
  subjectID: string;
  focusedSeconds: number;
  continuedSlips: number;
  completed: boolean;
  resumable?: FocusRun | null;
  intention?: string | null;
}

export interface UndoInfo {
  run: FocusRun;
  recorded: boolean;
  focusedSeconds: number;
  expiresAt: string;
}

export interface FinishedSession {
  id: string;
  subjectID: string;
  startedAt: string;
  endedAt: string;
  plannedMinutes: number;
  focusedSeconds: number;
  completed: boolean;
  slips: SlipDraft[];
  pauseOffsets: number[];
  topicChanges: TopicChange[];
  intention?: string | null;
  gaps?: FocusGap[];
}

export interface PersistedEngineState {
  phase: EnginePhase;
  pendingRating: PendingRating | null;
  savedAt: string;
}

export interface RecoveryInfo {
  subjectID: string;
  focusedSeconds: number;
  plannedSeconds: number;
  isPaused: boolean;
  savedAt: string;
}

export interface DistractingApp {
  /** On Windows, lowercase process name without .exe (e.g. "whatsapp", "discord"). */
  processName: string;
  name: string;
}

export interface GoalFocusPreset {
  subjectID: string;
  minutes: number;
  breakMinutes: number;
  intention: string;
}

export interface Habit {
  id: string;
  name: string;
  /** "yyyy-MM-dd" of the first day it applies. */
  addedDay: string;
  /** First day it no longer applies. */
  removedDay?: string | null;
  /** The one day this goal is for, when added from the menu for that day only. */
  onlyDay?: string | null;
  /** "yyyy-MM-dd" -> name from that day on. */
  renames?: Record<string, string>;
  /** "yyyy-MM-dd" -> weekdays (1 = Sunday ... 7 = Saturday) from that day on. */
  schedules?: Record<string, number[]>;
  focusPreset?: GoalFocusPreset | null;
}

export interface HabitBookData {
  habits: Habit[];
  /** "yyyy-MM-dd" -> list of habit IDs ticked that day. */
  done: Record<string, string[]>;
}

export interface GoalHistoryData {
  /** "yyyy-MM-dd" -> 7 targets in minutes (index 0 = Sunday) from that day on. */
  weekly: Record<string, number[]>;
  /** "yyyy-MM-dd" -> target for that date only. */
  overrides: Record<string, number>;
  /** "yyyy-MM-dd" list of days marked as rest. */
  rest: string[];
}

export interface WeeklyTargetsData {
  /** "yyyy-MM-dd" (week start) -> subjectID -> target minutes */
  changes: Record<string, Record<string, number>>;
}

export interface SettingsBackup {
  goals: HabitBookData;
  targets: GoalHistoryData;
  weeklyTopics?: WeeklyTargetsData;
}

export interface PreferencesData {
  weeklyTopics: WeeklyTargetsData;
  goalHistory: GoalHistoryData;
  focusPresets: number[];
  breakPresets: number[];
  lastSessionMinutes: number;
  lastLengthIsCustom: boolean;
  lastBreakMinutes: number;
  lastSubjectID: string | null;
  soundsOn: boolean;
  launchAtLogin: boolean;
  hotKeyEnabled: boolean;
  /** Electron accelerator string, e.g. "Alt+Shift+F" or "CommandOrControl+Alt+F". */
  hotKey: string;
  hasCompletedOnboarding: boolean;
  goalCelebratedDay: string | null;
  goalsCelebratedDay: string | null;
  distractingApps: DistractingApp[];
  distractingSites: string[];
  bridgeToken: string;
  habitBook: HabitBookData;
  goalReminderOn: boolean;
  /** Minutes after midnight, default 22 * 60 (10 PM). */
  goalReminderMinutes: number;
  goalsExpanded: boolean;
}

export interface BridgeStatus {
  inSession: boolean;
  active: boolean;
  remainingSeconds?: number;
  subject?: string;
  distractingSites: string[];
  continuedTargets: string[];
}

export interface BridgeSlip {
  kind: SlipKind;
  target: string;
  continued: boolean;
  purpose?: boolean;
}

export interface WarningPayload {
  target: string;
  appName: string;
  subtitle: string;
}

export interface BreakOverPayload {
  subjectID: string;
  minutes: number;
  breakMinutes: number;
}

export interface BackupInfo {
  folderName: string;
  dateISO: string;
}

export interface AppStatePayload {
  phase: EnginePhase;
  pendingRating: PendingRating | null;
  undo: UndoInfo | null;
  recovery: RecoveryInfo | null;
  nextIntention: string;
  subjects: SubjectInfo[];
  snapshots: SessionSnapshot[];
  preferences: PreferencesData;
  extensionConnected: boolean;
  bridgeError: string | null;
  backups: BackupInfo[];
  warning: WarningPayload | null;
  breakOver: BreakOverPayload | null;
  serverTimeISO: string;
}

export interface RunningProcessInfo {
  processName: string;
  name: string;
}

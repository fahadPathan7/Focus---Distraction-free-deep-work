import { contextBridge, ipcRenderer } from 'electron';
import {
  AppStatePayload,
  DistractingApp,
  GoalFocusPreset,
  RunningProcessInfo,
  SubjectColor,
  TopicTimelineData,
} from '../shared/types';

export interface FocusAPI {
  getState(): Promise<AppStatePayload>;
  onStateChange(cb: (state: AppStatePayload) => void): () => void;
  onPlaySound(cb: (kind: 'focus-end' | 'break-end') => void): () => void;

  // Session actions
  startFocus(subjectID: string, minutes: number, breakMinutes: number, goalID?: string | null, preset?: GoalFocusPreset | null): Promise<void>;
  setNextIntention(text: string): Promise<void>;
  togglePause(): Promise<void>;
  stopSession(): Promise<void>;
  undoStop(): Promise<void>;
  skipBreak(): Promise<void>;
  rateSession(rating: number | null): Promise<void>;
  extendSession(sessionID: string, minutes: number): Promise<boolean>;
  resolveRecovery(resume: boolean): Promise<void>;
  correctActiveTopic(sessionID: string, expectedTopics: TopicTimelineData, segment: number, subjectID: string): Promise<boolean>;
  correctSavedTopic(sessionID: string, expectedTopics: TopicTimelineData, segment: number, subjectID: string): Promise<boolean>;

  // Popover pickers & preferences
  setLastSelection(patch: {
    lastSubjectID?: string | null;
    lastSessionMinutes?: number;
    lastLengthIsCustom?: boolean;
    lastBreakMinutes?: number;
  }): Promise<void>;
  setFocusPresets(presets: number[]): Promise<void>;
  setBreakPresets(presets: number[]): Promise<void>;
  setWeekdayTarget(weekday: number, minutes: number): Promise<void>;
  setTodayTarget(minutes: number): Promise<void>;
  setAllWeekdayTargets(minutes: number): Promise<void>;
  setRestToday(on: boolean): Promise<void>;
  setSoundsOn(on: boolean): Promise<void>;
  setLaunchAtLogin(on: boolean): Promise<void>;
  setHotKey(enabled: boolean, accelerator: string): Promise<{ ok: boolean; error?: string }>;
  completeOnboarding(): Promise<void>;
  markCelebrated(kind: 'goal' | 'goals', dayKey: string): Promise<void>;

  // Subjects
  addSubject(name: string, color?: SubjectColor): Promise<void>;
  renameSubject(id: string, name: string): Promise<void>;
  setSubjectColor(id: string, color: SubjectColor): Promise<void>;
  setSubjectArchived(id: string, archived: boolean): Promise<void>;
  removeSubject(id: string): Promise<void>;
  moveSubject(id: string, offset: number): Promise<void>;
  setWeeklyTopicTarget(subjectID: string, minutes: number): Promise<void>;

  // Daily goals (habits)
  toggleHabit(id: string): Promise<void>;
  addHabit(name: string): Promise<void>;
  addOneOffHabit(name: string): Promise<void>;
  renameHabit(id: string, name: string): Promise<void>;
  removeHabit(id: string): Promise<void>;
  moveHabit(id: string, offset: number): Promise<void>;
  setHabitWeekdays(id: string, weekdays: number[]): Promise<void>;
  setHabitFocusPreset(id: string, preset: GoalFocusPreset | null): Promise<void>;
  setGoalsExpanded(expanded: boolean): Promise<void>;
  setGoalReminder(on: boolean, minutesAfterMidnight: number): Promise<void>;

  // Distractions
  addDistractingApp(app: DistractingApp): Promise<void>;
  removeDistractingApp(processName: string): Promise<void>;
  listRunningApps(): Promise<RunningProcessInfo[]>;
  addDistractingSite(domain: string): Promise<{ ok: boolean; error?: string }>;
  removeDistractingSite(domain: string): Promise<void>;
  restoreDefaultSites(): Promise<void>;

  // Warning & BreakOver responses
  respondWarning(action: 'goBack' | 'continue' | 'needThis'): Promise<void>;
  dismissBreakOver(): Promise<void>;
  startFromBreakOver(subjectID: string, minutes: number, breakMinutes: number): Promise<void>;

  // Data & Windows
  openWindow(kind: 'stats' | 'settings' | 'onboarding', tab?: string): Promise<void>;
  closeCurrentWindow(): Promise<void>;
  openDataFolder(): Promise<void>;
  openBackupsFolder(): Promise<void>;
  openExtensionFolder(): Promise<void>;
  exportSessionsCSV(): Promise<boolean>;
  exportGoalsCSV(): Promise<boolean>;
  resetAllData(): Promise<void>;
  quitApp(): Promise<void>;
}

const api: FocusAPI = {
  getState: () => ipcRenderer.invoke('focus:getState'),
  onStateChange: (cb) => {
    const listener = (_e: Electron.IpcRendererEvent, state: AppStatePayload) => cb(state);
    ipcRenderer.on('focus:state', listener);
    return () => ipcRenderer.removeListener('focus:state', listener);
  },
  onPlaySound: (cb) => {
    const listener = (_e: Electron.IpcRendererEvent, kind: 'focus-end' | 'break-end') => cb(kind);
    ipcRenderer.on('focus:sound', listener);
    return () => ipcRenderer.removeListener('focus:sound', listener);
  },

  startFocus: (subjectID, minutes, breakMinutes, goalID, preset) =>
    ipcRenderer.invoke('focus:startFocus', subjectID, minutes, breakMinutes, goalID, preset),
  setNextIntention: (text) => ipcRenderer.invoke('focus:setNextIntention', text),
  togglePause: () => ipcRenderer.invoke('focus:togglePause'),
  stopSession: () => ipcRenderer.invoke('focus:stopSession'),
  undoStop: () => ipcRenderer.invoke('focus:undoStop'),
  skipBreak: () => ipcRenderer.invoke('focus:skipBreak'),
  rateSession: (rating) => ipcRenderer.invoke('focus:rateSession', rating),
  extendSession: (sessionID, minutes) => ipcRenderer.invoke('focus:extendSession', sessionID, minutes),
  resolveRecovery: (resume) => ipcRenderer.invoke('focus:resolveRecovery', resume),
  correctActiveTopic: (sessionID, expectedTopics, segment, subjectID) =>
    ipcRenderer.invoke('focus:correctActiveTopic', sessionID, expectedTopics, segment, subjectID),
  correctSavedTopic: (sessionID, expectedTopics, segment, subjectID) =>
    ipcRenderer.invoke('focus:correctSavedTopic', sessionID, expectedTopics, segment, subjectID),

  setLastSelection: (patch) => ipcRenderer.invoke('focus:setLastSelection', patch),
  setFocusPresets: (presets) => ipcRenderer.invoke('focus:setFocusPresets', presets),
  setBreakPresets: (presets) => ipcRenderer.invoke('focus:setBreakPresets', presets),
  setWeekdayTarget: (weekday, minutes) => ipcRenderer.invoke('focus:setWeekdayTarget', weekday, minutes),
  setTodayTarget: (minutes) => ipcRenderer.invoke('focus:setTodayTarget', minutes),
  setAllWeekdayTargets: (minutes) => ipcRenderer.invoke('focus:setAllWeekdayTargets', minutes),
  setRestToday: (on) => ipcRenderer.invoke('focus:setRestToday', on),
  setSoundsOn: (on) => ipcRenderer.invoke('focus:setSoundsOn', on),
  setLaunchAtLogin: (on) => ipcRenderer.invoke('focus:setLaunchAtLogin', on),
  setHotKey: (enabled, accelerator) => ipcRenderer.invoke('focus:setHotKey', enabled, accelerator),
  completeOnboarding: () => ipcRenderer.invoke('focus:completeOnboarding'),
  markCelebrated: (kind, dayKey) => ipcRenderer.invoke('focus:markCelebrated', kind, dayKey),

  addSubject: (name, color) => ipcRenderer.invoke('focus:addSubject', name, color),
  renameSubject: (id, name) => ipcRenderer.invoke('focus:renameSubject', id, name),
  setSubjectColor: (id, color) => ipcRenderer.invoke('focus:setSubjectColor', id, color),
  setSubjectArchived: (id, archived) => ipcRenderer.invoke('focus:setSubjectArchived', id, archived),
  removeSubject: (id) => ipcRenderer.invoke('focus:removeSubject', id),
  moveSubject: (id, offset) => ipcRenderer.invoke('focus:moveSubject', id, offset),
  setWeeklyTopicTarget: (subjectID, minutes) => ipcRenderer.invoke('focus:setWeeklyTopicTarget', subjectID, minutes),

  toggleHabit: (id) => ipcRenderer.invoke('focus:toggleHabit', id),
  addHabit: (name) => ipcRenderer.invoke('focus:addHabit', name),
  addOneOffHabit: (name) => ipcRenderer.invoke('focus:addOneOffHabit', name),
  renameHabit: (id, name) => ipcRenderer.invoke('focus:renameHabit', id, name),
  removeHabit: (id) => ipcRenderer.invoke('focus:removeHabit', id),
  moveHabit: (id, offset) => ipcRenderer.invoke('focus:moveHabit', id, offset),
  setHabitWeekdays: (id, weekdays) => ipcRenderer.invoke('focus:setHabitWeekdays', id, weekdays),
  setHabitFocusPreset: (id, preset) => ipcRenderer.invoke('focus:setHabitFocusPreset', id, preset),
  setGoalsExpanded: (expanded) => ipcRenderer.invoke('focus:setGoalsExpanded', expanded),
  setGoalReminder: (on, minutesAfterMidnight) => ipcRenderer.invoke('focus:setGoalReminder', on, minutesAfterMidnight),

  addDistractingApp: (app) => ipcRenderer.invoke('focus:addDistractingApp', app),
  removeDistractingApp: (processName) => ipcRenderer.invoke('focus:removeDistractingApp', processName),
  listRunningApps: () => ipcRenderer.invoke('focus:listRunningApps'),
  addDistractingSite: (domain) => ipcRenderer.invoke('focus:addDistractingSite', domain),
  removeDistractingSite: (domain) => ipcRenderer.invoke('focus:removeDistractingSite', domain),
  restoreDefaultSites: () => ipcRenderer.invoke('focus:restoreDefaultSites'),

  respondWarning: (action) => ipcRenderer.invoke('focus:respondWarning', action),
  dismissBreakOver: () => ipcRenderer.invoke('focus:dismissBreakOver'),
  startFromBreakOver: (subjectID, minutes, breakMinutes) =>
    ipcRenderer.invoke('focus:startFromBreakOver', subjectID, minutes, breakMinutes),

  openWindow: (kind, tab) => ipcRenderer.invoke('focus:openWindow', kind, tab),
  closeCurrentWindow: () => ipcRenderer.invoke('focus:closeCurrentWindow'),
  openDataFolder: () => ipcRenderer.invoke('focus:openDataFolder'),
  openBackupsFolder: () => ipcRenderer.invoke('focus:openBackupsFolder'),
  openExtensionFolder: () => ipcRenderer.invoke('focus:openExtensionFolder'),
  exportSessionsCSV: () => ipcRenderer.invoke('focus:exportSessionsCSV'),
  exportGoalsCSV: () => ipcRenderer.invoke('focus:exportGoalsCSV'),
  resetAllData: () => ipcRenderer.invoke('focus:resetAllData'),
  quitApp: () => ipcRenderer.invoke('focus:quitApp'),
};

contextBridge.exposeInMainWorld('focusAPI', api);

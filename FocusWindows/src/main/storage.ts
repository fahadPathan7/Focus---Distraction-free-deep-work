import crypto from 'crypto';
import fs from 'fs';
import path from 'path';
import {
  BackupInfo,
  FinishedSession,
  PersistedEngineState,
  PreferencesData,
  SessionSnapshot,
  SettingsBackup,
  SUBJECT_COLORS,
  SubjectColor,
  SubjectInfo,
  TopicTimelineData,
} from '../shared/types';
import {
  createDefaultPreferences,
  NO_BREAK,
  SESSION_RANGE,
  BREAK_RANGE,
  clampRange,
} from '../shared/preferences';
import {
  isGoalHistoryFresh,
  TopicTimeline,
} from '../shared/scoring';
import { isHabitBookFresh } from '../shared/habits';
import { isWeeklyTargetsEmpty } from '../shared/insights';
import { dateKey, startOfDay, studyDayOf } from '../shared/studyDay';
import { EngineStateStoring, SessionRecorder } from './sessionEngine';

function atomicWriteJSON(filePath: string, data: unknown): void {
  fs.mkdirSync(path.dirname(filePath), { recursive: true });
  const tmp = `${filePath}.tmp-${process.pid}-${Date.now()}`;
  fs.writeFileSync(tmp, JSON.stringify(data, null, 2), 'utf8');
  fs.renameSync(tmp, filePath);
}

// MARK: - HistoryStore (local JSON store with atomic writes)

interface DatabaseFileV1 {
  version: number;
  subjects: SubjectInfo[];
  sessions: SessionSnapshot[];
}

export class HistoryStore implements SessionRecorder {
  readonly filePath: string;
  subjects: SubjectInfo[] = [];
  snapshots: SessionSnapshot[] = [];
  dayTotals: Map<string, number> = new Map();
  revision = 0;
  loadError: string | null = null;

  constructor(filePath: string) {
    this.filePath = filePath;
    this.reload();
  }

  get activeSubjects(): SubjectInfo[] {
    return this.subjects
      .filter((s) => !s.isArchived)
      .sort((a, b) => a.sortIndex - b.sortIndex);
  }

  nextSubjectID(preferring?: string | null): string | null {
    const active = this.activeSubjects;
    if (preferring && active.some((s) => s.id === preferring)) return preferring;
    return active[0]?.id ?? null;
  }

  subject(id: string | null | undefined): SubjectInfo | undefined {
    if (!id) return undefined;
    return this.subjects.find((s) => s.id === id);
  }

  subjectName(id: string | null | undefined): string {
    return this.subject(id)?.name ?? 'No topic';
  }

  focusSeconds(onDay: Date): number {
    return this.dayTotals.get(dateKey(startOfDay(onDay))) ?? 0;
  }

  reload(): boolean {
    this.loadError = null;
    if (!fs.existsSync(this.filePath)) {
      this.subjects = [];
      this.snapshots = [];
      this.dayTotals = new Map();
      this.revision += 1;
      return true;
    }
    try {
      const raw = fs.readFileSync(this.filePath, 'utf8');
      const parsed = JSON.parse(raw) as DatabaseFileV1;
      this.subjects = Array.isArray(parsed.subjects)
        ? [...parsed.subjects].sort((a, b) => a.sortIndex - b.sortIndex)
        : [];
      this.snapshots = Array.isArray(parsed.sessions)
        ? [...parsed.sessions].sort(
            (a, b) => new Date(a.startedAt).getTime() - new Date(b.startedAt).getTime(),
          )
        : [];
      this.rebuildDayTotals();
      this.revision += 1;
      return true;
    } catch (err) {
      this.loadError = err instanceof Error ? err.message : String(err);
      return false;
    }
  }

  private rebuildDayTotals(): void {
    const totals = new Map<string, number>();
    for (const s of this.snapshots) {
      const k = dateKey(studyDayOf(new Date(s.startedAt)));
      totals.set(k, (totals.get(k) ?? 0) + s.focusedSeconds);
    }
    this.dayTotals = totals;
  }

  private save(): boolean {
    try {
      const payload: DatabaseFileV1 = {
        version: 4,
        subjects: this.subjects,
        sessions: this.snapshots,
      };
      atomicWriteJSON(this.filePath, payload);
      return true;
    } catch {
      this.reload();
      return false;
    }
  }

  private insertSnapshot(snap: SessionSnapshot): void {
    const existingIdx = this.snapshots.findIndex((s) => s.id === snap.id);
    if (existingIdx >= 0) this.removeAt(existingIdx);
    const t = new Date(snap.startedAt).getTime();
    let idx = this.snapshots.findIndex((s) => new Date(s.startedAt).getTime() > t);
    if (idx < 0) idx = this.snapshots.length;
    this.snapshots.splice(idx, 0, snap);
    const k = dateKey(studyDayOf(new Date(snap.startedAt)));
    this.dayTotals.set(k, (this.dayTotals.get(k) ?? 0) + snap.focusedSeconds);
    this.revision += 1;
  }

  private removeAt(index: number): void {
    const [removed] = this.snapshots.splice(index, 1);
    const k = dateKey(studyDayOf(new Date(removed.startedAt)));
    const left = (this.dayTotals.get(k) ?? 0) - removed.focusedSeconds;
    if (left > 0.001) this.dayTotals.set(k, left);
    else this.dayTotals.delete(k);
  }

  // MARK: - SessionRecorder

  record(s: FinishedSession): void {
    const snap: SessionSnapshot = {
      id: s.id,
      subjectID: s.subjectID,
      startedAt: s.startedAt,
      endedAt: s.endedAt,
      plannedMinutes: s.plannedMinutes,
      focusedSeconds: s.focusedSeconds,
      completed: s.completed,
      rating: null,
      continuedSlips: s.slips.filter((sl) => sl.continued).length,
      pauseOffsets: [...s.pauseOffsets],
      neededCount: s.slips.filter((sl) => sl.needed === true).length,
      topicChanges: [...s.topicChanges],
      intention: s.intention ?? null,
      responses: [...s.slips].sort((a, b) => a.id.localeCompare(b.id)),
      gaps: s.gaps ? [...s.gaps] : null,
    };
    this.insertSnapshot(snap);
    this.save();
  }

  reopenSession(id: string): TopicTimelineData | null {
    const idx = this.snapshots.findIndex((s) => s.id === id);
    if (idx < 0) return null;
    const snap = this.snapshots[idx];
    if (!snap.completed || snap.rating !== null) return null;
    const topics: TopicTimelineData = {
      initialSubjectID: snap.subjectID,
      changes: snap.topicChanges.map((c) => ({ ...c })),
    };
    this.removeAt(idx);
    this.revision += 1;
    if (!this.save()) return null;
    return topics;
  }

  deleteSession(id: string): void {
    const idx = this.snapshots.findIndex((s) => s.id === id);
    if (idx < 0) return;
    this.removeAt(idx);
    this.revision += 1;
    this.save();
  }

  setRating(rating: number, sessionID: string): void {
    const idx = this.snapshots.findIndex((s) => s.id === sessionID);
    if (idx < 0) return;
    this.snapshots[idx] = { ...this.snapshots[idx], rating };
    this.revision += 1;
    this.save();
  }

  correctTopic(
    sessionID: string,
    expectedTopics: TopicTimelineData,
    segment: number,
    subjectID: string,
  ): boolean {
    const idx = this.snapshots.findIndex((s) => s.id === sessionID);
    if (idx < 0 || !this.subject(subjectID)) return false;
    const snap = this.snapshots[idx];
    const tl = new TopicTimeline(snap.subjectID, snap.topicChanges);
    if (!tl.equals(expectedTopics)) return false;
    if (!tl.correct(segment, subjectID)) return false;
    this.snapshots[idx] = {
      ...snap,
      subjectID: tl.initialSubjectID,
      topicChanges: tl.changes,
    };
    this.revision += 1;
    return this.save();
  }

  // MARK: - Subjects

  addSubject(name: string, color?: SubjectColor): SubjectInfo | null {
    const trimmed = name.trim();
    if (!trimmed) return null;
    const existing = this.activeSubjects.find(
      (s) => s.name.toLowerCase() === trimmed.toLowerCase(),
    );
    if (existing) return existing;
    const used = new Set(this.activeSubjects.map((s) => s.color));
    const pick =
      color ??
      SUBJECT_COLORS.find((c) => !used.has(c)) ??
      SUBJECT_COLORS[this.subjects.length % SUBJECT_COLORS.length];
    const maxSort = this.subjects.reduce((m, s) => Math.max(m, s.sortIndex), -1);
    const created: SubjectInfo = {
      id: crypto.randomUUID(),
      name: trimmed.slice(0, 40),
      color: pick,
      sortIndex: maxSort + 1,
      isArchived: false,
      createdAt: new Date().toISOString(),
    };
    this.subjects.push(created);
    this.revision += 1;
    this.save();
    return created;
  }

  renameSubject(id: string, name: string): void {
    const trimmed = name.trim();
    if (!trimmed) return;
    const idx = this.subjects.findIndex((s) => s.id === id);
    if (idx < 0) return;
    this.subjects[idx] = { ...this.subjects[idx], name: trimmed.slice(0, 40) };
    this.revision += 1;
    this.save();
  }

  setSubjectColor(id: string, color: SubjectColor): void {
    const idx = this.subjects.findIndex((s) => s.id === id);
    if (idx < 0) return;
    this.subjects[idx] = { ...this.subjects[idx], color };
    this.revision += 1;
    this.save();
  }

  setSubjectArchived(id: string, archived: boolean): void {
    const idx = this.subjects.findIndex((s) => s.id === id);
    if (idx < 0) return;
    this.subjects[idx] = { ...this.subjects[idx], isArchived: archived };
    this.revision += 1;
    this.save();
  }

  removeSubject(id: string): void {
    const hasSessions = this.snapshots.some(
      (s) => s.subjectID === id || s.topicChanges.some((c) => c.subjectID === id),
    );
    if (hasSessions) {
      this.setSubjectArchived(id, true);
    } else {
      this.subjects = this.subjects.filter((s) => s.id !== id);
      this.revision += 1;
      this.save();
    }
  }

  moveSubject(id: string, offset: number): void {
    const active = this.activeSubjects;
    const from = active.findIndex((s) => s.id === id);
    const to = from + offset;
    if (from < 0 || to < 0 || to >= active.length) return;
    const ordered = [...active];
    [ordered[from], ordered[to]] = [ordered[to], ordered[from]];
    ordered.forEach((item, index) => {
      const idx = this.subjects.findIndex((s) => s.id === item.id);
      if (idx >= 0) this.subjects[idx] = { ...this.subjects[idx], sortIndex: index };
    });
    this.subjects.sort((a, b) => a.sortIndex - b.sortIndex);
    this.revision += 1;
    this.save();
  }

  // MARK: - CSV & Reset

  exportSessionsCSV(): string {
    const lines = [
      'date,start,end,topic,planned_min,focused_min,completed,rating,slips,pauses,topic_breakdown',
    ];
    const pad = (n: number) => String(n).padStart(2, '0');
    const fmtTime = (d: Date) =>
      `${pad(d.getHours())}:${pad(d.getMinutes())}:${pad(d.getSeconds())}`;
    const csvField = (text: string) => `"${text.replace(/"/g, '""')}"`;

    for (const s of this.snapshots) {
      const start = new Date(s.startedAt);
      const end = new Date(s.endedAt);
      const tl = new TopicTimeline(s.subjectID, s.topicChanges);
      const topicNames = tl.subjectIDs.map((id) => this.subjectName(id)).join(' → ');
      const breakdown = tl.subjectIDs
        .map((id, idx) => {
          const [a, b] = tl.bounds(idx, s.focusedSeconds);
          const mins = ((b - a) / 60).toFixed(2);
          return `${this.subjectName(id)} (${mins} min)`;
        })
        .join(' → ');

      lines.push(
        [
          dateKey(start),
          fmtTime(start),
          fmtTime(end),
          csvField(topicNames),
          String(s.plannedMinutes),
          (s.focusedSeconds / 60).toFixed(1),
          s.completed ? 'yes' : 'no',
          s.rating != null ? String(s.rating) : '',
          String(s.continuedSlips),
          String(s.pauseOffsets.length),
          csvField(breakdown),
        ].join(','),
      );
    }
    return lines.join('\n') + '\n';
  }

  resetAll(): void {
    this.subjects = [];
    this.snapshots = [];
    this.dayTotals = new Map();
    this.revision += 1;
    this.save();
  }
}

// MARK: - PreferencesStore

export class PreferencesStore {
  readonly filePath: string;
  data: PreferencesData;

  constructor(filePath: string) {
    this.filePath = filePath;
    this.data = this.load();
  }

  private load(): PreferencesData {
    const token = crypto.randomUUID().replace(/-/g, '') + crypto.randomUUID().replace(/-/g, '');
    const defaults = createDefaultPreferences(token);
    if (!fs.existsSync(this.filePath)) {
      atomicWriteJSON(this.filePath, defaults);
      return defaults;
    }
    try {
      const raw = JSON.parse(fs.readFileSync(this.filePath, 'utf8')) as Partial<PreferencesData>;
      const merged: PreferencesData = {
        ...defaults,
        ...raw,
        bridgeToken: raw.bridgeToken || defaults.bridgeToken,
        focusPresets:
          Array.isArray(raw.focusPresets) && raw.focusPresets.length > 0
            ? raw.focusPresets.slice(0, 5).map((v) => clampRange(v, SESSION_RANGE))
            : defaults.focusPresets,
        breakPresets:
          Array.isArray(raw.breakPresets) && raw.breakPresets.length > 0
            ? raw.breakPresets.slice(0, 5).map((v) => clampRange(v, BREAK_RANGE))
            : defaults.breakPresets,
        lastSessionMinutes: clampRange(
          raw.lastSessionMinutes ?? defaults.lastSessionMinutes,
          SESSION_RANGE,
        ),
        lastBreakMinutes:
          raw.lastBreakMinutes === NO_BREAK
            ? NO_BREAK
            : clampRange(raw.lastBreakMinutes ?? defaults.lastBreakMinutes, BREAK_RANGE),
      };
      if (!raw.bridgeToken) atomicWriteJSON(this.filePath, merged);
      return merged;
    } catch {
      return defaults;
    }
  }

  update(updater: (current: PreferencesData) => PreferencesData): void {
    this.data = updater(this.data);
    atomicWriteJSON(this.filePath, this.data);
  }

  get settingsForBackup(): SettingsBackup {
    return {
      goals: this.data.habitBook,
      targets: this.data.goalHistory,
      weeklyTopics: this.data.weeklyTopics,
    };
  }

  restoreFromBackup(backup: SettingsBackup | null, now: Date = new Date()): void {
    if (!backup) return;
    this.update((cur) => {
      const next = { ...cur };
      if (isHabitBookFresh(cur.habitBook, studyDayOf(now))) {
        next.habitBook = backup.goals;
      }
      if (isWeeklyTargetsEmpty(cur.weeklyTopics) && backup.weeklyTopics) {
        next.weeklyTopics = backup.weeklyTopics;
      }
      if (isGoalHistoryFresh(cur.goalHistory)) {
        next.goalHistory = backup.targets;
      }
      return next;
    });
  }

  isDistractingApp(processName: string): boolean {
    const lower = processName.toLowerCase().replace(/\.exe$/, '');
    return this.data.distractingApps.some((a) => a.processName.toLowerCase() === lower);
  }
}

// MARK: - FileEngineStateStore

export class FileEngineStateStore implements EngineStateStoring {
  readonly filePath: string;
  constructor(filePath: string) {
    this.filePath = filePath;
  }

  load(): PersistedEngineState | null {
    if (!fs.existsSync(this.filePath)) return null;
    try {
      return JSON.parse(fs.readFileSync(this.filePath, 'utf8')) as PersistedEngineState;
    } catch {
      return null;
    }
  }

  save(state: PersistedEngineState | null): void {
    if (!state) {
      if (fs.existsSync(this.filePath)) {
        try {
          fs.unlinkSync(this.filePath);
        } catch {
          // ignore
        }
      }
      return;
    }
    atomicWriteJSON(this.filePath, state);
  }
}

// MARK: - AutoBackup & StoreRestore

export const AUTO_BACKUP_PREFIX = 'auto-';
export const AUTO_BACKUP_INTERVAL_MS = 7 * 24 * 3600 * 1000;
export const AUTO_BACKUP_KEEP = 4;
export const AUTO_BACKUP_SETTINGS_FILE = 'settings.json';
export const REPLACED_PREFIX = 'replaced-';

function formatStamp(d: Date): string {
  const p = (n: number, len = 2) => String(n).padStart(len, '0');
  return `${p(d.getFullYear(), 4)}${p(d.getMonth() + 1)}${p(d.getDate())}-${p(d.getHours())}${p(d.getMinutes())}${p(d.getSeconds())}`;
}

function parseStamp(s: string): Date | null {
  const m = /^(\d{4})(\d{2})(\d{2})-(\d{2})(\d{2})(\d{2})$/.exec(s);
  if (!m) return null;
  return new Date(
    Number(m[1]),
    Number(m[2]) - 1,
    Number(m[3]),
    Number(m[4]),
    Number(m[5]),
    Number(m[6]),
  );
}

export function listAutoBackups(backupsDir: string): { dir: string; folderName: string; date: Date }[] {
  if (!fs.existsSync(backupsDir)) return [];
  const entries = fs.readdirSync(backupsDir);
  const result: { dir: string; folderName: string; date: Date }[] = [];
  for (const name of entries) {
    if (!name.startsWith(AUTO_BACKUP_PREFIX)) continue;
    const d = parseStamp(name.slice(AUTO_BACKUP_PREFIX.length));
    if (!d) continue;
    result.push({ dir: path.join(backupsDir, name), folderName: name, date: d });
  }
  return result.sort((a, b) => a.date.getTime() - b.date.getTime());
}

export function backupInfos(backupsDir: string): BackupInfo[] {
  return listAutoBackups(backupsDir).map((b) => ({
    folderName: b.folderName,
    dateISO: b.date.toISOString(),
  }));
}

export function runAutoBackupIfDue(
  storePath: string,
  backupsDir: string,
  settings?: SettingsBackup,
  now: Date = new Date(),
): string | null {
  if (!fs.existsSync(storePath)) return null;
  const existing = listAutoBackups(backupsDir);
  const newest = existing[existing.length - 1];
  if (newest && now.getTime() - newest.date.getTime() < AUTO_BACKUP_INTERVAL_MS) {
    return null;
  }
  const dest = path.join(backupsDir, `${AUTO_BACKUP_PREFIX}${formatStamp(now)}`);
  try {
    fs.mkdirSync(dest, { recursive: true });
    fs.copyFileSync(storePath, path.join(dest, path.basename(storePath)));
    if (settings) {
      atomicWriteJSON(path.join(dest, AUTO_BACKUP_SETTINGS_FILE), settings);
    }
  } catch {
    try {
      fs.rmSync(dest, { recursive: true, force: true });
    } catch {
      // ignore
    }
    return null;
  }
  const all = listAutoBackups(backupsDir);
  const toDelete = all.slice(0, Math.max(0, all.length - AUTO_BACKUP_KEEP));
  for (const old of toDelete) {
    try {
      fs.rmSync(old.dir, { recursive: true, force: true });
    } catch {
      // ignore
    }
  }
  return dest;
}

export function readSettingsBackup(backupDir: string): SettingsBackup | null {
  const file = path.join(backupDir, AUTO_BACKUP_SETTINGS_FILE);
  if (!fs.existsSync(file)) return null;
  try {
    return JSON.parse(fs.readFileSync(file, 'utf8')) as SettingsBackup;
  } catch {
    return null;
  }
}

export function restoreStoreFromBackup(
  backupDir: string,
  storePath: string,
  backupsDir: string,
  now: Date = new Date(),
): string {
  const baseName = path.basename(storePath);
  const sourceFile = path.join(backupDir, baseName);
  if (!fs.existsSync(sourceFile)) {
    throw new Error('Backup store file not found');
  }
  let replacedDir = path.join(backupsDir, `${REPLACED_PREFIX}${formatStamp(now)}`);
  let count = 2;
  while (fs.existsSync(replacedDir)) {
    replacedDir = path.join(backupsDir, `${REPLACED_PREFIX}${formatStamp(now)}-${count}`);
    count++;
  }
  fs.mkdirSync(replacedDir, { recursive: true });
  try {
    if (fs.existsSync(storePath)) {
      fs.renameSync(storePath, path.join(replacedDir, baseName));
    }
    fs.copyFileSync(sourceFile, storePath);
  } catch (err) {
    const orig = path.join(replacedDir, baseName);
    if (fs.existsSync(orig)) {
      try {
        fs.renameSync(orig, storePath);
      } catch {
        // ignore
      }
    }
    throw err;
  }
  return replacedDir;
}

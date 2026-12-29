import { describe, expect, it } from 'vitest';
import fs from 'fs';
import os from 'os';
import path from 'path';
import {
  addHabit,
  addOneOffHabit,
  exportHabitsCSV,
  habitProgressOn,
  habitsOnDate,
  perfectHabitStreak,
  setHabitWeekdays,
  toggleHabit,
} from '../src/shared/habits';
import {
  computeDistractionReport,
  computeFocusHourBuckets,
  createWeeklyTargets,
  setWeeklyTopicTarget,
  weeklyTopicMinutes,
} from '../src/shared/insights';
import { answerBridgeRequest, BRIDGE_PORT } from '../src/main/localServer';
import {
  HistoryStore,
  listAutoBackups,
  restoreStoreFromBackup,
  runAutoBackupIfDue,
} from '../src/main/storage';
import { renderTrayIconPNG } from '../src/main/trayIcon';
import { SessionSnapshot } from '../src/shared/types';

describe('Habits, Insights, Storage, Backup & Bridge', () => {
  it('supports weekday schedules, one-off goals, streaks, and CSV export', () => {
    const mon = new Date(2026, 11, 7); // Monday (weekday 2)
    const tue = new Date(2026, 11, 8); // Tuesday (weekday 3)
    let book = { habits: [], done: {} };
    book = addHabit(book, 'Read 20m', mon);
    const id = book.habits[0].id;
    book = setHabitWeekdays(book, id, [2], mon); // Mondays only
    book = addOneOffHabit(book, 'Submit lab report', mon);

    expect(habitsOnDate(book, mon).length).toBe(2);
    expect(habitsOnDate(book, tue).length).toBe(0);

    // Tick both on Monday
    for (const h of habitsOnDate(book, mon)) {
      book = toggleHabit(book, h.id, mon, mon);
    }
    expect(habitProgressOn(book, mon)).toEqual({ done: 2, total: 2 });
    expect(perfectHabitStreak(book, tue).current).toBe(1);

    const csv = exportHabitsCSV(book, tue);
    expect(csv).toContain('2026-12-07,2,2,100');
    expect(csv).not.toContain('2026-12-08');
  });

  it('computes hourly insights and distraction reports', () => {
    const snap: SessionSnapshot = {
      id: 's1',
      subjectID: 'sub1',
      startedAt: new Date(2026, 11, 10, 9, 30, 0).toISOString(),
      endedAt: new Date(2026, 11, 10, 10, 30, 0).toISOString(),
      plannedMinutes: 60,
      focusedSeconds: 3600,
      completed: true,
      rating: 5,
      continuedSlips: 1,
      pauseOffsets: [],
      neededCount: 1,
      topicChanges: [],
      responses: [
        { id: 'r1', at: new Date(2026, 11, 10, 9, 45, 0).toISOString(), kind: 'website', target: 'reddit.com', continued: true },
        { id: 'r2', at: new Date(2026, 11, 10, 10, 10, 0).toISOString(), kind: 'app', target: 'whatsapp', continued: false, needed: true },
      ],
      gaps: [],
    };
    const buckets = computeFocusHourBuckets([snap]);
    expect(buckets.map((b) => b.id)).toEqual([9, 10]);
    expect(buckets[0].seconds).toBeCloseTo(1800, 1);
    expect(buckets[0].slips).toBe(1);

    const report = computeDistractionReport([snap], 'all', new Date(2026, 11, 7), new Date(2026, 11, 10));
    expect(report.slips).toBe(1);
    expect(report.needed).toBe(1);
    expect(report.sources[0].target).toBe('reddit.com');

    let wt = createWeeklyTargets();
    wt = setWeeklyTopicTarget(wt, 'sub1', 180, new Date(2026, 11, 10));
    expect(weeklyTopicMinutes(wt, 'sub1', new Date(2026, 11, 10))).toBe(180);
  });

  it('enforces bridge token, host, and origin security', () => {
    const status = () => ({
      inSession: true,
      active: true,
      remainingSeconds: 600,
      subject: 'Math',
      distractingSites: ['reddit.com'],
      continuedTargets: [],
    });
    const recorded: unknown[] = [];
    const baseHeaders = {
      host: `127.0.0.1:${BRIDGE_PORT}`,
      'x-focus-token': 'secret-token',
    };

    // Valid status
    const ok = answerBridgeRequest({ method: 'GET', path: '/status', headers: baseHeaders, body: '' }, 'secret-token', status, (s) => recorded.push(s));
    expect(ok.status).toBe(200);
    expect(ok.isContact).toBe(true);

    // Wrong token
    const badToken = answerBridgeRequest({ method: 'GET', path: '/status', headers: { ...baseHeaders, 'x-focus-token': 'wrong' }, body: '' }, 'secret-token', status, () => {});
    expect(badToken.status).toBe(403);

    // Web page Origin rejected
    const badOrigin = answerBridgeRequest({ method: 'GET', path: '/status', headers: { ...baseHeaders, origin: 'https://evil.com' }, body: '' }, 'secret-token', status, () => {});
    expect(badOrigin.status).toBe(403);

    // Valid slip
    const slip = answerBridgeRequest(
      {
        method: 'POST',
        path: '/slip',
        headers: baseHeaders,
        body: JSON.stringify({ kind: 'website', target: 'reddit.com', continued: true }),
      },
      'secret-token',
      status,
      (s) => recorded.push(s),
    );
    expect(slip.status).toBe(204);
    expect(recorded.length).toBe(1);
  });

  it('creates weekly backups and restores safely', () => {
    const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'focus-win-test-'));
    try {
      const dbFile = path.join(tmp, 'focus-db.json');
      const backupsDir = path.join(tmp, 'Backups');
      const store = new HistoryStore(dbFile);
      const sub = store.addSubject('Physics')!;
      store.record({
        id: 'sess-1',
        subjectID: sub.id,
        startedAt: new Date(2026, 11, 10, 9, 0, 0).toISOString(),
        endedAt: new Date(2026, 11, 10, 9, 45, 0).toISOString(),
        plannedMinutes: 45,
        focusedSeconds: 2700,
        completed: true,
        slips: [],
        pauseOffsets: [],
        topicChanges: [],
      });

      const backupDir = runAutoBackupIfDue(dbFile, backupsDir, undefined, new Date(2026, 11, 10, 12, 0, 0));
      expect(backupDir).not.toBeNull();
      expect(listAutoBackups(backupsDir).length).toBe(1);

      // Corrupt store and restore
      fs.writeFileSync(dbFile, '{corrupt', 'utf8');
      const damaged = new HistoryStore(dbFile);
      expect(damaged.loadError).not.toBeNull();

      restoreStoreFromBackup(backupDir!, dbFile, backupsDir);
      const restored = new HistoryStore(dbFile);
      expect(restored.loadError).toBeNull();
      expect(restored.snapshots.length).toBe(1);
    } finally {
      fs.rmSync(tmp, { recursive: true, force: true });
    }
  });

  it('renders valid PNG buffers for tray icons', () => {
    const png = renderTrayIconPNG({ kind: 'focusing', progress: 0.65 });
    // PNG magic bytes: 89 50 4E 47
    expect(png[0]).toBe(0x89);
    expect(png[1]).toBe(0x50);
    expect(png[2]).toBe(0x4e);
    expect(png[3]).toBe(0x47);
  });
});

import { execFile, spawn, ChildProcessWithoutNullStreams } from 'child_process';
import { RunningProcessInfo, WarningPayload } from '../shared/types';
import { runCurrentSubjectID, runRemainingAt, SessionEngine } from './sessionEngine';
import { HistoryStore, PreferencesStore } from './storage';

interface ForegroundWindowInfo {
  hwnd: string;
  processName: string;
  title: string;
}

/**
 * Watches the foreground Windows application during an active focus session.
 * Uses a single lightweight PowerShell process on win32 polling GetForegroundWindow
 * every 500ms only when a focus session is active, and supports switching back to the
 * previous calm window ("Go Back") or activating the distracting window.
 */
export class AppWatcher {
  private readonly engine: SessionEngine;
  private readonly prefs: PreferencesStore;
  private readonly store: HistoryStore;
  private readonly onWarningChange: (payload: WarningPayload | null) => void;

  private lastCalmWindow: ForegroundWindowInfo | null = null;
  private currentWarnedTarget: string | null = null;
  private currentWarnedHwnd: string | null = null;
  private wasFocusing = false;
  private watcherProc: ChildProcessWithoutNullStreams | null = null;
  private stdoutBuffer = '';

  constructor(
    engine: SessionEngine,
    prefs: PreferencesStore,
    store: HistoryStore,
    onWarningChange: (payload: WarningPayload | null) => void,
  ) {
    this.engine = engine;
    this.prefs = prefs;
    this.store = store;
    this.onWarningChange = onWarningChange;
  }

  get currentTarget(): string | null {
    return this.currentWarnedTarget;
  }

  sessionChanged(): void {
    const focusing = this.engine.isActivelyFocusing;
    if (focusing && !this.wasFocusing) {
      this.startWatching();
    } else if (!focusing && this.wasFocusing) {
      this.stopWatching();
      this.dismissWarning();
    }
    this.wasFocusing = focusing;
  }

  private startWatching(): void {
    if (process.platform !== 'win32') return;
    if (this.watcherProc) return;

    const psScript = `
Add-Type @"
using System;
using System.Runtime.InteropServices;
using System.Text;
public class FocusWin32 {
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr hWnd, out uint lpdwProcessId);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern int GetWindowText(IntPtr hWnd, StringBuilder lpString, int nMaxCount);
}
"@
$lastHwnd = [IntPtr]::Zero
while ($true) {
  try {
    $hwnd = [FocusWin32]::GetForegroundWindow()
    if ($hwnd -ne [IntPtr]::Zero -and $hwnd -ne $lastHwnd) {
      $lastHwnd = $hwnd
      $pidOut = 0
      [void][FocusWin32]::GetWindowThreadProcessId($hwnd, [ref]$pidOut)
      if ($pidOut -gt 0) {
        $proc = Get-Process -Id $pidOut -ErrorAction SilentlyContinue
        if ($proc) {
          $sb = New-Object System.Text.StringBuilder 256
          [void][FocusWin32]::GetWindowText($hwnd, $sb, $sb.Capacity)
          $obj = @{ hwnd = $hwnd.ToInt64().ToString(); processName = $proc.ProcessName; title = $sb.ToString() }
          Write-Output ($obj | ConvertTo-Json -Compress)
        }
      }
    }
  } catch {}
  Start-Sleep -Milliseconds 500
}
`;
    try {
      const proc = spawn('powershell.exe', [
        '-NoProfile',
        '-NonInteractive',
        '-WindowStyle',
        'Hidden',
        '-Command',
        psScript,
      ]);
      this.watcherProc = proc;
      proc.stdout.on('data', (chunk: Buffer) => {
        this.stdoutBuffer += chunk.toString('utf8');
        const lines = this.stdoutBuffer.split(/\r?\n/);
        this.stdoutBuffer = lines.pop() ?? '';
        for (const line of lines) {
          const trimmed = line.trim();
          if (!trimmed.startsWith('{')) continue;
          try {
            const info = JSON.parse(trimmed) as ForegroundWindowInfo;
            this.handleActivated(info);
          } catch {
            // ignore malformed line
          }
        }
      });
      proc.on('exit', () => {
        if (this.watcherProc === proc) this.watcherProc = null;
      });
    } catch {
      this.watcherProc = null;
    }
  }

  private stopWatching(): void {
    if (this.watcherProc) {
      try {
        this.watcherProc.kill();
      } catch {
        // ignore
      }
      this.watcherProc = null;
      this.stdoutBuffer = '';
    }
  }

  private handleActivated(info: ForegroundWindowInfo): void {
    const procLower = info.processName.toLowerCase().replace(/\.exe$/, '');
    // Ignore Focus itself (Electron / Focus)
    if (procLower === 'focus' || procLower === 'electron') return;

    if (!this.prefs.isDistractingApp(procLower)) {
      // User switched away on their own -> counts as going back.
      if (this.currentWarnedTarget) {
        this.engine.recordSlip('app', this.currentWarnedTarget, false);
        this.dismissWarning();
      }
      this.lastCalmWindow = info;
      return;
    }

    this.warn(info, procLower);
  }

  private warn(info: ForegroundWindowInfo, procLower: string): void {
    const run = this.engine.focusRun;
    if (
      !this.engine.isActivelyFocusing ||
      !run ||
      this.engine.hasContinued(procLower) ||
      this.currentWarnedTarget === procLower
    ) {
      return;
    }
    const configured = this.prefs.data.distractingApps.find(
      (a) => a.processName.toLowerCase() === procLower,
    );
    const appName = configured?.name ?? info.processName;
    const minsLeft = Math.ceil(runRemainingAt(run, new Date()) / 60);
    const subjectName = this.store.subjectName(runCurrentSubjectID(run));
    this.currentWarnedTarget = procLower;
    this.currentWarnedHwnd = info.hwnd;
    this.onWarningChange({
      target: procLower,
      appName,
      subtitle: `${minsLeft} min left · ${subjectName}`,
    });
  }

  respondGoBack(): void {
    const target = this.currentWarnedTarget;
    const warnedHwnd = this.currentWarnedHwnd;
    this.dismissWarning();
    if (!target) return;
    this.engine.recordSlip('app', target, false);
    if (process.platform === 'win32') {
      if (this.lastCalmWindow?.hwnd) {
        this.focusWindowsHwnd(this.lastCalmWindow.hwnd);
      } else if (warnedHwnd) {
        this.minimizeWindowsHwnd(warnedHwnd);
      }
    }
  }

  respondContinue(): void {
    const target = this.currentWarnedTarget;
    const hwnd = this.currentWarnedHwnd;
    this.dismissWarning();
    if (!target) return;
    this.engine.recordSlip('app', target, true);
    if (process.platform === 'win32' && hwnd) {
      this.focusWindowsHwnd(hwnd);
    }
  }

  respondNeedThis(): void {
    const target = this.currentWarnedTarget;
    const hwnd = this.currentWarnedHwnd;
    this.dismissWarning();
    if (!target) return;
    this.engine.allowTarget(target, 'app');
    if (process.platform === 'win32' && hwnd) {
      this.focusWindowsHwnd(hwnd);
    }
  }

  dismissWarning(): void {
    if (this.currentWarnedTarget !== null) {
      this.currentWarnedTarget = null;
      this.currentWarnedHwnd = null;
      this.onWarningChange(null);
    }
  }

  dispose(): void {
    this.stopWatching();
  }

  private focusWindowsHwnd(hwnd: string): void {
    const cmd = `Add-Type -MemberDefinition '[DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr hWnd); [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);' -Name W32 -Namespace Focus; $h = [IntPtr]::new(${hwnd}); [Focus.W32]::ShowWindow($h, 9) | Out-Null; [Focus.W32]::SetForegroundWindow($h) | Out-Null`;
    execFile('powershell.exe', ['-NoProfile', '-WindowStyle', 'Hidden', '-Command', cmd], () => {});
  }

  private minimizeWindowsHwnd(hwnd: string): void {
    const cmd = `Add-Type -MemberDefinition '[DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);' -Name W32M -Namespace Focus; [Focus.W32M]::ShowWindow([IntPtr]::new(${hwnd}), 6) | Out-Null`;
    execFile('powershell.exe', ['-NoProfile', '-WindowStyle', 'Hidden', '-Command', cmd], () => {});
  }
}

/** Lists currently running GUI apps on Windows (for Settings -> Distractions -> Add App). */
export function listRunningWindowsApps(): Promise<RunningProcessInfo[]> {
  return new Promise((resolve) => {
    if (process.platform !== 'win32') {
      resolve([
        { processName: 'whatsapp', name: 'WhatsApp' },
        { processName: 'discord', name: 'Discord' },
        { processName: 'telegram', name: 'Telegram' },
        { processName: 'slack', name: 'Slack' },
        { processName: 'spotify', name: 'Spotify' },
        { processName: 'steam', name: 'Steam' },
      ]);
      return;
    }
    const cmd = `Get-Process | Where-Object { $_.MainWindowHandle -ne 0 } | Select-Object -Property ProcessName, Description | Sort-Object ProcessName -Unique | ConvertTo-Json -Compress`;
    execFile(
      'powershell.exe',
      ['-NoProfile', '-WindowStyle', 'Hidden', '-Command', cmd],
      { timeout: 5000 },
      (err, stdout) => {
        if (err || !stdout.trim()) {
          resolve([]);
          return;
        }
        try {
          const parsed = JSON.parse(stdout) as
            | { ProcessName: string; Description?: string }
            | { ProcessName: string; Description?: string }[];
          const list = Array.isArray(parsed) ? parsed : [parsed];
          const result: RunningProcessInfo[] = list
            .filter((p) => p.ProcessName && p.ProcessName.toLowerCase() !== 'focus')
            .map((p) => ({
              processName: p.ProcessName.toLowerCase(),
              name: (p.Description && p.Description.trim()) || p.ProcessName,
            }));
          resolve(result);
        } catch {
          resolve([]);
        }
      },
    );
  });
}

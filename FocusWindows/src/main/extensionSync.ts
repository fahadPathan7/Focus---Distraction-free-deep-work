import fs from 'fs';
import path from 'path';

/**
 * Copies the bundled Edge/Chrome extension into the user's app data folder and writes
 * the per-install bridge token into `token.js`, matching macOS Focus behavior.
 */
export function syncExtensionFolder(
  sourceExtensionDir: string,
  targetExtensionDir: string,
  bridgeToken: string,
): boolean {
  if (!fs.existsSync(sourceExtensionDir)) return false;
  try {
    fs.mkdirSync(targetExtensionDir, { recursive: true });
    copyDirRecursive(sourceExtensionDir, targetExtensionDir);
    const tokenContent =
      `// Written automatically by Focus at launch.\n` +
      `globalThis.FocusToken = ${JSON.stringify(bridgeToken)};\n`;
    fs.writeFileSync(path.join(targetExtensionDir, 'token.js'), tokenContent, 'utf8');
    return true;
  } catch {
    return false;
  }
}

function copyDirRecursive(src: string, dest: string): void {
  fs.mkdirSync(dest, { recursive: true });
  for (const entry of fs.readdirSync(src, { withFileTypes: true })) {
    const srcPath = path.join(src, entry.name);
    const destPath = path.join(dest, entry.name);
    if (entry.isDirectory()) {
      copyDirRecursive(srcPath, destPath);
    } else if (entry.isFile()) {
      fs.copyFileSync(srcPath, destPath);
    }
  }
}

import zlib from 'zlib';

/**
 * Generates crisp 32x32 RGBA PNG buffers for the Windows system tray icon:
 * - idle: calm ring (with optional small dot badge when waiting for rating)
 * - focusing: ring filling clockwise with accent blue
 * - paused: dimmed ring with pause bars
 * - onBreak: green ring
 */

export type TrayVisualState =
  | { kind: 'idle'; pendingRating: boolean }
  | { kind: 'focusing'; progress: number }
  | { kind: 'paused'; progress: number }
  | { kind: 'onBreak'; progress: number };

function crc32(buf: Buffer): number {
  let c = 0xffffffff;
  for (let i = 0; i < buf.length; i++) {
    c ^= buf[i];
    for (let k = 0; k < 8; k++) {
      c = (c >>> 1) ^ (0xedb88320 & -(c & 1));
    }
  }
  return (c ^ 0xffffffff) >>> 0;
}

function pngChunk(type: string, data: Buffer): Buffer {
  const len = Buffer.alloc(4);
  len.writeUInt32BE(data.length, 0);
  const typeBuf = Buffer.from(type, 'ascii');
  const crcBuf = Buffer.alloc(4);
  crcBuf.writeUInt32BE(crc32(Buffer.concat([typeBuf, data])), 0);
  return Buffer.concat([len, typeBuf, data, crcBuf]);
}

function encodePNG(width: number, height: number, rgba: Uint8Array): Buffer {
  const signature = Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]);
  const ihdr = Buffer.alloc(13);
  ihdr.writeUInt32BE(width, 0);
  ihdr.writeUInt32BE(height, 4);
  ihdr[8] = 8; // bit depth
  ihdr[9] = 6; // RGBA
  ihdr[10] = 0;
  ihdr[11] = 0;
  ihdr[12] = 0;

  const stride = width * 4;
  const raw = Buffer.alloc((stride + 1) * height);
  for (let y = 0; y < height; y++) {
    raw[y * (stride + 1)] = 0; // filter None
    raw.set(rgba.subarray(y * stride, (y + 1) * stride), y * (stride + 1) + 1);
  }
  const compressed = zlib.deflateSync(raw);
  return Buffer.concat([
    signature,
    pngChunk('IHDR', ihdr),
    pngChunk('IDAT', compressed),
    pngChunk('IEND', Buffer.alloc(0)),
  ]);
}

function blendPixel(
  rgba: Uint8Array,
  width: number,
  x: number,
  y: number,
  r: number,
  g: number,
  b: number,
  a: number,
): void {
  if (x < 0 || y < 0 || x >= width || y >= width || a <= 0) return;
  const idx = (y * width + x) * 4;
  const srcA = Math.min(1, Math.max(0, a));
  const dstA = rgba[idx + 3] / 255;
  const outA = srcA + dstA * (1 - srcA);
  if (outA <= 0) return;
  rgba[idx] = Math.round((r * srcA + rgba[idx] * dstA * (1 - srcA)) / outA);
  rgba[idx + 1] = Math.round((g * srcA + rgba[idx + 1] * dstA * (1 - srcA)) / outA);
  rgba[idx + 2] = Math.round((b * srcA + rgba[idx + 2] * dstA * (1 - srcA)) / outA);
  rgba[idx + 3] = Math.round(outA * 255);
}

export function renderTrayIconPNG(state: TrayVisualState): Buffer {
  const size = 32;
  const rgba = new Uint8Array(size * size * 4);
  const cx = size / 2;
  const cy = size / 2;
  const outerR = 12.5;
  const innerR = 8.5;

  const trackColor: [number, number, number, number] =
    state.kind === 'idle'
      ? [210, 214, 222, 0.9]
      : state.kind === 'paused'
        ? [160, 165, 175, 0.55]
        : [160, 165, 175, 0.35];

  const fillColor: [number, number, number] =
    state.kind === 'onBreak'
      ? [48, 209, 88]
      : state.kind === 'paused'
        ? [160, 165, 175]
        : [10, 132, 255];

  const progress = state.kind === 'idle' ? 0 : Math.min(1, Math.max(0, state.progress));

  for (let y = 0; y < size; y++) {
    for (let x = 0; x < size; x++) {
      const dx = x + 0.5 - cx;
      const dy = y + 0.5 - cy;
      const dist = Math.hypot(dx, dy);
      const outerCov = Math.min(1, Math.max(0, outerR + 0.6 - dist));
      const innerCov = Math.min(1, Math.max(0, dist - (innerR - 0.6)));
      const ringCov = outerCov * innerCov;
      if (ringCov > 0) {
        // Angle clockwise from 12 o'clock [0..1)
        let angle = Math.atan2(dy, dx) + Math.PI / 2;
        if (angle < 0) angle += Math.PI * 2;
        const frac = angle / (Math.PI * 2);

        if (progress > 0 && frac <= progress) {
          blendPixel(rgba, size, x, y, fillColor[0], fillColor[1], fillColor[2], ringCov);
        } else {
          blendPixel(
            rgba,
            size,
            x,
            y,
            trackColor[0],
            trackColor[1],
            trackColor[2],
            ringCov * trackColor[3],
          );
        }
      }

      // Pause bars inside ring
      if (state.kind === 'paused') {
        const inY = y >= 11 && y <= 20;
        const inLeft = x >= 12 && x <= 14;
        const inRight = x >= 17 && x <= 19;
        if (inY && (inLeft || inRight)) {
          blendPixel(rgba, size, x, y, 220, 224, 232, 0.95);
        }
      }

      // Waiting-for-rating badge dot in top-right
      if (state.kind === 'idle' && state.pendingRating) {
        const bDist = Math.hypot(x + 0.5 - 25, y + 0.5 - 7);
        const bCov = Math.min(1, Math.max(0, 4.2 - bDist));
        if (bCov > 0) {
          blendPixel(rgba, size, x, y, 255, 159, 10, bCov);
        }
      }
    }
  }

  return encodePNG(size, size, rgba);
}

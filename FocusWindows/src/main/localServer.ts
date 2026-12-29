import http from 'http';
import { BridgeSlip, BridgeStatus } from '../shared/types';

export const BRIDGE_PORT = 47823;
const MAX_REQUEST_BYTES = 64 * 1024;

export interface BridgeRequest {
  method: string;
  path: string;
  headers: Record<string, string | undefined>;
  body: string;
}

export interface BridgeAnswer {
  status: number;
  body: string;
  isContact: boolean;
}

export function isBridgeRequestAllowed(headers: Record<string, string | undefined>): boolean {
  const host = headers['host'];
  if (
    host &&
    host !== `127.0.0.1:${BRIDGE_PORT}` &&
    host !== `localhost:${BRIDGE_PORT}`
  ) {
    return false;
  }
  const origin = headers['origin'];
  if (!origin) return true;
  return [
    'chrome-extension://',
    'extension://',
    'moz-extension://',
    'safari-web-extension://',
  ].some((prefix) => origin.startsWith(prefix));
}

export function answerBridgeRequest(
  req: BridgeRequest,
  token: string,
  getStatus: () => BridgeStatus,
  recordSlip: (slip: BridgeSlip) => void,
): BridgeAnswer {
  if (!token || req.headers['x-focus-token'] !== token || !isBridgeRequestAllowed(req.headers)) {
    return { status: 403, body: '', isContact: false };
  }

  if (req.method === 'GET' && req.path === '/status') {
    return {
      status: 200,
      body: JSON.stringify(getStatus()),
      isContact: true,
    };
  }

  if (req.method === 'POST' && req.path === '/slip') {
    try {
      const slip = JSON.parse(req.body) as BridgeSlip;
      if (
        !slip ||
        (slip.kind !== 'website' && slip.kind !== 'youtubeShorts') ||
        typeof slip.target !== 'string' ||
        slip.target.length === 0 ||
        slip.target.length > 253 ||
        typeof slip.continued !== 'boolean'
      ) {
        return { status: 400, body: '', isContact: true };
      }
      recordSlip(slip);
      return { status: 204, body: '', isContact: true };
    } catch {
      return { status: 400, body: '', isContact: true };
    }
  }

  return { status: 404, body: '', isContact: true };
}

export class LocalServer {
  private server: http.Server | null = null;
  lastContact: Date | null = null;
  errorMessage: string | null = null;

  statusProvider: () => BridgeStatus = () => ({
    inSession: false,
    active: false,
    distractingSites: [],
    continuedTargets: [],
  });
  slipHandler: (slip: BridgeSlip) => void = () => {};
  expectedToken: () => string = () => '';
  onContact?: () => void;

  isExtensionConnected(now: Date = new Date()): boolean {
    if (!this.lastContact) return false;
    return now.getTime() - this.lastContact.getTime() < 20_000;
  }

  start(): void {
    if (this.server) return;
    const server = http.createServer((req, res) => {
      let body = '';
      let size = 0;
      let aborted = false;

      req.on('data', (chunk: Buffer) => {
        size += chunk.length;
        if (size > MAX_REQUEST_BYTES) {
          aborted = true;
          res.writeHead(413);
          res.end();
          req.destroy();
          return;
        }
        body += chunk.toString('utf8');
      });

      req.on('end', () => {
        if (aborted) return;
        const headers: Record<string, string | undefined> = {};
        for (const [k, v] of Object.entries(req.headers)) {
          headers[k.toLowerCase()] = Array.isArray(v) ? v[0] : v;
        }
        const answer = answerBridgeRequest(
          {
            method: req.method ?? 'GET',
            path: (req.url ?? '/').split('?')[0],
            headers,
            body,
          },
          this.expectedToken(),
          this.statusProvider,
          this.slipHandler,
        );
        if (answer.isContact) {
          const wasConnected = this.isExtensionConnected();
          this.lastContact = new Date();
          if (!wasConnected) this.onContact?.();
        }
        res.writeHead(answer.status, {
          'Content-Type': 'application/json',
          'Cache-Control': 'no-store',
          Connection: 'close',
        });
        res.end(answer.body);
      });
    });

    server.on('error', (err) => {
      this.errorMessage = `The browser bridge couldn't start (${err.message}).`;
    });

    server.listen(BRIDGE_PORT, '127.0.0.1', () => {
      this.errorMessage = null;
    });
    this.server = server;
  }

  stop(): void {
    if (this.server) {
      this.server.close();
      this.server = null;
    }
  }
}

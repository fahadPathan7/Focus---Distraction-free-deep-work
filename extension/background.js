// Talks to the Focus Mac app on 127.0.0.1. Content scripts ask through here because
// pages themselves can't reach localhost. If the app isn't running, everything stays off.

const API = "http://127.0.0.1:47823";
const CACHE_MS = 3000;
const REQUEST_TIMEOUT_MS = 2000;

// The app writes token.js into the installed copy of this extension. Only requests carrying that
// token reach the app, so no other extension (or web page) can use the bridge.
try { importScripts("token.js"); } catch {}
const AUTH = { "X-Focus-Token": globalThis.FocusToken ?? "" };

let cache = { at: 0, status: null };
// The request being made, shared by every tab that asks meanwhile.
let inflight = null;
let lastIconState = null;
let lastTitle = null;

async function getStatus(force = false) {
  if (inflight) return inflight;
  if (!force && Date.now() - cache.at < CACHE_MS) return cache.status;
  try {
    inflight = fetchStatus();
    return await inflight;
  } finally {
    inflight = null;
  }
}

async function fetchStatus() {
  let status = null;
  try {
    const response = await fetch(`${API}/status`, {
      cache: "no-store", headers: AUTH, signal: AbortSignal.timeout(REQUEST_TIMEOUT_MS),
    });
    if (response.ok) status = await response.json();
  } catch {
    status = null; // App not running.
  }
  cache = { at: Date.now(), status };
  updateIcon(status);
  return status;
}

async function postSlip(slip) {
  try {
    const response = await fetch(`${API}/slip`, {
      method: "POST",
      signal: AbortSignal.timeout(REQUEST_TIMEOUT_MS),
      headers: { ...AUTH, "Content-Type": "application/json" },
      body: JSON.stringify(slip),
    });
    cache.at = 0; // The next status read reflects the slip.
    return response.ok;
  } catch {
    return false;
  }
}

function updateIcon(status) {
  const state = !status ? "offline" : status.inSession ? "active" : "idle";
  if (state !== lastIconState) {
    lastIconState = state;
    const variant = state === "active" ? "active" : "idle";
    chrome.action.setIcon({
      path: { 16: `icons/${variant}-16.png`, 32: `icons/${variant}-32.png` },
    });
  }
  const title = state === "active" ? `Focus session · ${status.subject ?? ""}`
    : state === "idle" ? "Focus · not in a session" : "Focus app isn't running";
  if (title !== lastTitle) {
    lastTitle = title;
    chrome.action.setTitle({ title });
  }
}

// Leaving a site: switch to the tab you were on before, never walk the page's history.
// A tab can hold hundreds of earlier pages, and every one of them would warn again.
const RECENT_KEY = "recentTabs";

async function recentTabs() {
  const stored = await chrome.storage.session.get(RECENT_KEY);
  return stored[RECENT_KEY] ?? [];
}

async function rememberTab(tabId) {
  const list = (await recentTabs()).filter((id) => id !== tabId);
  list.unshift(tabId);
  await chrome.storage.session.set({ [RECENT_KEY]: list.slice(0, 20) });
}

chrome.tabs.onActivated.addListener(({ tabId }) => rememberTab(tabId));
chrome.tabs.onRemoved.addListener(async (tabId) => {
  await chrome.storage.session.set({ [RECENT_KEY]: (await recentTabs()).filter((id) => id !== tabId) });
});

/** Asks a tab's page whether it would show a warning right now. Pages that don't answer count as fine. */
function wouldWarn(tabId) {
  return new Promise((resolve) => {
    const timer = setTimeout(() => resolve(false), 400);
    try {
      chrome.tabs.sendMessage(tabId, { type: "wouldWarn" }, (reply) => {
        void chrome.runtime.lastError;
        clearTimeout(timer);
        resolve(reply === true);
      });
    } catch {
      clearTimeout(timer);
      resolve(false);
    }
  });
}

async function leaveTab(tab) {
  for (const id of await recentTabs()) {
    if (id === tab.id) continue;
    let other;
    try { other = await chrome.tabs.get(id); } catch { continue; }
    if (await wouldWarn(id)) continue; // Another distracting tab: don't bounce between them.
    await chrome.tabs.update(id, { active: true });
    await chrome.windows.update(other.windowId, { focused: true });
    return;
  }
  // Nothing suitable: open a fresh tab and leave this one untouched.
  await chrome.tabs.create({ windowId: tab.windowId });
}

chrome.runtime.onMessage.addListener((message, sender, sendResponse) => {
  switch (message?.type) {
    case "status":
      getStatus(Boolean(message.force)).then(sendResponse);
      return true;
    case "slip":
      postSlip(message.slip).then((ok) => sendResponse({ ok }));
      return true;
    case "leaveTab":
      if (sender.tab) leaveTab(sender.tab);
      return false;
    default:
      return false;
  }
});

chrome.runtime.onStartup.addListener(() => getStatus(true));
chrome.runtime.onInstalled.addListener(() => getStatus(true));

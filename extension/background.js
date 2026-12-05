// Talks to the Focus Mac app on 127.0.0.1. Content scripts ask through here because
// pages themselves can't reach localhost. If the app isn't running, everything stays off.

const API = "http://127.0.0.1:47823";
const CACHE_MS = 3000;

let cache = { at: 0, status: null };
let lastIconState = null;

async function getStatus(force = false) {
  if (!force && Date.now() - cache.at < CACHE_MS) return cache.status;
  let status = null;
  try {
    const response = await fetch(`${API}/status`, { cache: "no-store" });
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
      headers: { "Content-Type": "application/json" },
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
  if (state === lastIconState) return;
  lastIconState = state;
  const variant = state === "active" ? "active" : "idle";
  chrome.action.setIcon({
    path: { 16: `icons/${variant}-16.png`, 32: `icons/${variant}-32.png` },
  });
  chrome.action.setTitle({
    title:
      state === "active"
        ? `Focus session · ${status.subject ?? ""}`
        : state === "idle"
          ? "Focus · not in a session"
          : "Focus app isn't running",
  });
}

chrome.runtime.onMessage.addListener((message, sender, sendResponse) => {
  switch (message?.type) {
    case "status":
      getStatus(Boolean(message.force)).then(sendResponse);
      return true;
    case "slip":
      postSlip(message.slip).then((ok) => sendResponse({ ok }));
      return true;
    case "closeTab":
      if (sender.tab?.id !== undefined) chrome.tabs.remove(sender.tab.id);
      return false;
    default:
      return false;
  }
});

chrome.runtime.onStartup.addListener(() => getStatus(true));
chrome.runtime.onInstalled.addListener(() => getStatus(true));

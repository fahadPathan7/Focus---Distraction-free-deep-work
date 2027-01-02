// Run with: node --test extension-tests/warn.test.js
// warn.js as a page runs it: real scripts, with the browser, the clock and the app replaced by fakes.
const test = require("node:test");
const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const vm = require("node:vm");

const extension = path.join(__dirname, "..", "extension");
const SESSION = { inSession: true, active: true, remainingSeconds: 1500, subject: "Math", distractingSites: ["facebook.com"], continuedTargets: [] };
const settled = () => new Promise((resolve) => setImmediate(resolve));

/** A tab on `host` that loads while the app answers `statusAtLoad` (null: the app isn't running). */
async function openTab(host, statusAtLoad) {
  const tab = { status: statusAtLoad, requests: 0, shown: 0, overlay: false, timers: [], listeners: {} };
  const window = {};
  const context = {
    window, location: { hostname: host },
    document: {
      hidden: false,
      addEventListener: (type, listener) => { (tab.listeners[type] ??= []).push(listener); },
    },
    chrome: { runtime: {
      onMessage: { addListener() {} },
      sendMessage: (message, reply) => { tab.requests++; reply(tab.status); },
    } },
    FocusOverlay: {
      show: (opts) => { tab.shown++; tab.overlay = true; tab.lastOptions = opts; },
      hide: () => { tab.overlay = false; },
      get isVisible() { return tab.overlay; },
    },
    setInterval: (callback, ms) => { tab.timers.push({ callback, ms }); },
    clearInterval() {},
  };
  context.globalThis = context;
  window.top = window;
  vm.createContext(context);
  for (const file of ["shared/domain.js", "shared/messaging.js", "warn.js"]) {
    vm.runInContext(fs.readFileSync(path.join(extension, file), "utf8"), context);
  }
  await settled();
  return {
    tab,
    /** What the app answers from now on. */
    answer: (status) => { tab.status = status; },
    /** Fires the 5-second timers once, as the browser would. */
    async tick() { for (const { callback } of tab.timers) callback(); await settled(); },
    /** Sends the tab to the background: timers keep firing, but the page is hidden. */
    goBackground: () => { context.document.hidden = true; },
    /** Brings the tab back to the front. */
    async comeBack() {
      context.document.hidden = false;
      for (const listener of tab.listeners.visibilitychange) listener();
      await settled();
    },
  };
}

test("every page checks every 5 seconds, even with the app closed", async () => {
  const { tab } = await openTab("wikipedia.org", null);
  assert.deepEqual(tab.timers.map((timer) => timer.ms), [5000]);
  assert.equal(tab.shown, 0);
});

for (const [openedWith, statusAtLoad] of [
  ["the app closed", null],
  ["its site not yet listed", { inSession: false, active: false, distractingSites: ["instagram.com"], continuedTargets: [] }],
]) {
  test(`notices a session that starts after the page loaded, with ${openedWith} at load`, async () => {
    const current = await openTab("facebook.com", statusAtLoad);
    await current.tick();
    assert.equal(current.tab.shown, 0);
    current.answer(SESSION);
    await current.tick();
    assert.equal(current.tab.shown, 1);
  });
}

test("shows once, and hides when the site is unlisted or the session ends", async () => {
  const current = await openTab("facebook.com", SESSION);
  await current.tick();
  assert.equal(current.tab.shown, 1);
  current.answer({ ...SESSION, distractingSites: [] });
  await current.tick();
  assert.equal(current.tab.overlay, false);
  current.answer(SESSION);
  await current.tick();
  assert.equal(current.tab.overlay, true);
  current.answer({ ...SESSION, active: false });
  await current.tick();
  assert.equal(current.tab.overlay, false);
});

test("waits while the tab is in the background, checks when it's back", async () => {
  const current = await openTab("facebook.com", null);
  current.goBackground();
  const before = current.tab.requests;
  current.answer(SESSION);
  await current.tick();
  assert.equal(current.tab.requests, before);
  assert.equal(current.tab.shown, 0);
  await current.comeBack();
  assert.equal(current.tab.shown, 1);
});

test("forwards strictness metadata and re-warns when a timed pass expires", async () => {
  const frictionStatus = {
    ...SESSION,
    strictness: "friction",
    waitSeconds: 10,
    canUsePurposePass: true,
    continuePassMinutes: 2,
  };
  const current = await openTab("facebook.com", frictionStatus);
  assert.equal(current.tab.shown, 1);
  assert.equal(current.tab.lastOptions.strictness, "friction");
  assert.equal(current.tab.lastOptions.waitSeconds, 10);
  assert.equal(current.tab.lastOptions.continuePassMinutes, 2);

  // User clicks Continue -> overlay hides and site is temporarily in continuedTargets
  current.tab.lastOptions.onContinue();
  current.tab.overlay = false;
  current.answer({ ...frictionStatus, continuedTargets: ["facebook.com"] });
  await current.tick();
  assert.equal(current.tab.overlay, false);

  // 2-min pass expires -> continuedTargets no longer includes facebook.com -> overlay re-appears
  current.answer(frictionStatus);
  await current.tick();
  assert.equal(current.tab.overlay, true);
  assert.equal(current.tab.shown, 2);
});

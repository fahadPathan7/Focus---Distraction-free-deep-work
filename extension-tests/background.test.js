// Run with: node --test extension-tests/background.test.js
// background.js as the browser runs it: the real script, with the browser, the clock and the app replaced by fakes.
const test = require("node:test");
const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const vm = require("node:vm");

const extension = path.join(__dirname, "..", "extension");
const SESSION = { inSession: true, active: true, remainingSeconds: 1500, subject: "Math", distractingSites: [], continuedTargets: [] };
const SLIP = { kind: "website", target: "reddit.com", continued: true };
const settle = () => new Promise((resolve) => setTimeout(resolve, 20));

/** The background worker, loaded as the browser loads it. `app` answers what the Focus app would. */
function loadBackground({ token = "", app = async () => ({ ok: true, json: async () => SESSION }) } = {}) {
  const state = {
    now: 1_000_000, requests: [], recent: [], tabs: {},
    activated: [], focused: [], created: [],
    onMessage: null, onActivated: null, onRemoved: null,
  };
  // Objects the scripts make belong to another realm, so they are copied before the tests compare them.
  const context = {
    importScripts(file) {
      vm.runInContext(fs.readFileSync(path.join(extension, file), "utf8"), context);
      context.FocusToken = token;
    },
    chrome: {
      runtime: {
        onMessage: { addListener(listener) { state.onMessage = listener; } },
        onStartup: { addListener() {} },
        onInstalled: { addListener() {} },
      },
      action: { setIcon() {}, setTitle() {} },
      tabs: {
        onActivated: { addListener(listener) { state.onActivated = listener; } },
        onRemoved: { addListener(listener) { state.onRemoved = listener; } },
        get: async (id) => { if (!state.tabs[id]) throw new Error("No such tab"); return { id, windowId: id + 100 }; },
        sendMessage: (id, _message, reply) => { reply(state.tabs[id]?.wouldWarn === true); },
        update: async (id, changes) => { state.activated.push({ id, ...changes }); },
        create: async (properties) => { state.created.push({ ...properties }); },
      },
      windows: { update: async (id, changes) => { state.focused.push({ id, ...changes }); } },
      storage: { session: {
        get: async () => ({ recentTabs: state.recent }),
        set: async (values) => { state.recent = Array.from(values.recentTabs); },
      } },
    },
    fetch: async (url, options) => {
      state.requests.push({ url, method: options?.method ?? "GET", headers: options?.headers, body: options?.body });
      return app(url, options);
    },
    Date: { now: () => state.now },
    setTimeout, clearTimeout,
  };
  vm.createContext(context);
  vm.runInContext(fs.readFileSync(path.join(extension, "background.js"), "utf8"), context);
  return {
    state,
    /** A page or the popup sends a message; resolves with the reply. */
    send: (message) => new Promise((resolve) => state.onMessage(message, {}, resolve)),
    /** A page asks to leave its tab. The background answers nothing, so wait for it to act. */
    leave: async (tabId, windowId = 1) => {
      state.onMessage({ type: "leaveTab" }, { tab: { id: tabId, windowId } }, () => {});
      await settle();
    },
  };
}

test("the bundled token file loads, and is empty until the app fills it in", () => {
  const context = vm.createContext({});
  vm.runInContext(fs.readFileSync(path.join(extension, "token.js"), "utf8"), context);
  assert.equal(context.FocusToken, "");
});

test("every request carries the token", async () => {
  const { send, state } = loadBackground({ token: "abc" });
  await send({ type: "status" });
  await send({ type: "slip", slip: SLIP });
  assert.deepEqual(state.requests.map((request) => request.headers["X-Focus-Token"]), ["abc", "abc"]);
});

test("tabs asking at once share one request", async () => {
  // After the Mac wakes, every visible tab's timer fires together.
  const { send, state } = loadBackground();
  const replies = await Promise.all(Array.from({ length: 12 }, () => send({ type: "status" })));
  assert.equal(state.requests.length, 1);
  assert.ok(replies.every((status) => status === SESSION));
});

test("answers from the cache for three seconds, then asks again", async () => {
  const { send, state } = loadBackground();
  await send({ type: "status" });
  state.now += 2_000;
  await send({ type: "status" });
  assert.equal(state.requests.length, 1);
  state.now += 4_000;
  await send({ type: "status" });
  assert.equal(state.requests.length, 2);
});

test("a slip is posted as JSON, and the next status read is fresh", async () => {
  const { send, state } = loadBackground();
  await send({ type: "status" });
  const reply = await send({ type: "slip", slip: SLIP });
  assert.equal(reply.ok, true);
  const post = state.requests[1];
  assert.equal(post.url, "http://127.0.0.1:47823/slip");
  assert.equal(post.method, "POST");
  assert.deepEqual(JSON.parse(post.body), SLIP);
  // Still inside the cache time, but the slip may have changed what the app says.
  await send({ type: "status" });
  assert.equal(state.requests.length, 3);
});

test("Go back returns to the tab you were on before, skipping tabs that would warn", async () => {
  const { leave, state } = loadBackground();
  state.recent = [5, 3, 7, 99];
  state.tabs = { 3: { wouldWarn: true }, 7: { wouldWarn: false } }; // 99 is closed.
  await leave(5);
  assert.deepEqual(state.activated, [{ id: 7, active: true }]);
  assert.deepEqual(state.focused, [{ id: 107, focused: true }]);
  assert.deepEqual(state.created, []);
});

test("Go back opens a new tab when every earlier one would warn", async () => {
  const { leave, state } = loadBackground();
  state.recent = [5, 3];
  state.tabs = { 3: { wouldWarn: true } };
  await leave(5, 2);
  assert.deepEqual(state.activated, []);
  assert.deepEqual(state.created, [{ windowId: 2 }]);
});

test("remembers the tabs you leave, newest first, and forgets closed ones", async () => {
  const { state } = loadBackground();
  for (const tabId of [1, 2, 3]) { state.onActivated({ tabId }); await settle(); }
  assert.deepEqual(state.recent, [3, 2, 1]);
  state.onRemoved(2);
  await settle();
  assert.deepEqual(state.recent, [3, 1]);
});

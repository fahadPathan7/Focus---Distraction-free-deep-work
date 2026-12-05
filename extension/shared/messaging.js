// Promise wrapper around messages to the background worker. Never throws.
(function (root) {
  function send(message) {
    return new Promise((resolve) => {
      try {
        chrome.runtime.sendMessage(message, (response) => {
          void chrome.runtime.lastError; // Extension reloaded or app offline: treat as "no status".
          resolve(response ?? null);
        });
      } catch {
        resolve(null);
      }
    });
  }

  function minutesLeft(status) {
    return Math.max(1, Math.ceil((status?.remainingSeconds ?? 0) / 60));
  }

  root.FocusMessaging = { send, minutesLeft };
})(globalThis);

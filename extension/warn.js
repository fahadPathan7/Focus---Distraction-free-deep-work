// Gentle reminder on distracting websites during an active focus session.
// Does nothing on other sites, and nothing at all if the Focus app isn't running.
(function () {
  if (window.top !== window) return;
  const { send, minutesLeft } = globalThis.FocusMessaging;
  const host = location.hostname;
  let shownFor = null;
  let pollTimer = null;

  async function check() {
    const status = await send({ type: "status" });
    const domain = status ? globalThis.FocusDomain.matchingDomain(host, status.distractingSites) : null;

    if (!status || !domain) {
      if (shownFor) { globalThis.FocusOverlay.hide(); shownFor = null; }
      if (status && !domain) stopPolling(); // Not a distracting site: stay idle.
      return;
    }

    startPolling();
    const continued = (status.continuedTargets ?? []).includes(domain);
    if (!status.active || continued) {
      if (shownFor) { globalThis.FocusOverlay.hide(); shownFor = null; }
      return;
    }
    if (shownFor === domain && globalThis.FocusOverlay.isVisible) return;

    shownFor = domain;
    globalThis.FocusOverlay.show({
      subtitle: `${minutesLeft(status)} min left · ${status.subject ?? "Focus"}`,
      note: `${domain} can wait until your break.`,
      onGoBack: () => {
        shownFor = null;
        send({ type: "slip", slip: { kind: "website", target: domain, continued: false } });
        if (history.length > 1) history.back();
        else send({ type: "closeTab" });
      },
      onContinue: () => {
        send({ type: "slip", slip: { kind: "website", target: domain, continued: true } });
      },
    });
  }

  function startPolling() {
    if (!pollTimer) pollTimer = setInterval(() => { if (!document.hidden) check(); }, 5000);
  }

  function stopPolling() {
    if (pollTimer) clearInterval(pollTimer);
    pollTimer = null;
  }

  document.addEventListener("visibilitychange", () => { if (!document.hidden) check(); });
  check();
})();

// Gentle reminder on distracting websites during an active focus session.
// Shows nothing on other sites, and nothing while the Focus app isn't running.
(function () {
  if (window.top !== window) return;
  const { send, minutesLeft } = globalThis.FocusMessaging;
  const host = location.hostname;
  let shownFor = null;

  async function check() {
    const status = await send({ type: "status" });
    const domain = status ? globalThis.FocusDomain.matchingDomain(host, status.distractingSites) : null;

    if (!status || !domain) {
      if (shownFor) { globalThis.FocusOverlay.hide(); shownFor = null; }
      return;
    }

    const continued = (status.continuedTargets ?? []).includes(domain);
    if (!status.active || continued) {
      if (shownFor) { globalThis.FocusOverlay.hide(); shownFor = null; }
      return;
    }
    if (shownFor === domain && globalThis.FocusOverlay.isVisible) return;

    shownFor = domain;
    globalThis.FocusOverlay.show({
      domain,
      subtitle: `${minutesLeft(status)} min left · ${status.subject ?? "Focus"}`,
      note: `${domain} can wait until your break.`,
      strictness: status.strictness ?? "gentle",
      waitSeconds: status.waitSeconds ?? 0,
      canUsePurposePass: status.canUsePurposePass ?? true,
      continuePassMinutes: status.continuePassMinutes ?? null,
      onGoBack: () => {
        shownFor = null;
        send({ type: "slip", slip: { kind: "website", target: domain, continued: false } });
        send({ type: "leaveTab" });
      },
      onContinue: () => {
        shownFor = null;
        send({ type: "slip", slip: { kind: "website", target: domain, continued: true } });
      },
      onPurpose: () => {
        shownFor = null;
        send({ type: "slip", slip: { kind: "website", target: domain, continued: false, purpose: true } });
      },
    });
  }

  // The background asks before sending you to another tab, so it never picks one that would warn too.
  chrome.runtime.onMessage.addListener((message, _sender, reply) => {
    if (message?.type !== "wouldWarn") return false;
    send({ type: "status" }).then((status) => {
      const domain = status ? globalThis.FocusDomain.matchingDomain(host, status.distractingSites) : null;
      reply(Boolean(domain && status.active && !(status.continuedTargets ?? []).includes(domain)));
    });
    return true;
  });

  document.addEventListener("visibilitychange", () => { if (!document.hidden) check(); });
  // Every page keeps checking, not only ones already known to be distracting: one opened while
  // the app wasn't running, or before its site was listed, would never notice a session otherwise.
  setInterval(() => { if (!document.hidden) check(); }, 5000);
  check();
})();

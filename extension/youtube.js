// YouTube study mode: during a focus session, videos play but the feed, Shorts,
// recommendations, end screens, autoplay and comments are hidden (see youtube.css).
(function () {
  if (window.top !== window) return;
  const { send, minutesLeft } = globalThis.FocusMessaging;
  const root = document.documentElement;
  const CACHE_KEY = "focusStudyMode";
  const SHORTS_TARGET = "youtube.com/shorts";
  let status = null;

  // Apply the last known state immediately, so the feed never flashes before the check.
  if (sessionStorage.getItem(CACHE_KEY) === "1") root.classList.add("focus-study-mode");

  async function refresh() {
    status = await send({ type: "status" });
    apply();
  }

  function apply() {
    const on = Boolean(status?.inSession);
    root.classList.toggle("focus-study-mode", on);
    root.classList.toggle("focus-home", on && location.pathname === "/");
    try { sessionStorage.setItem(CACHE_KEY, on ? "1" : "0"); } catch {}
    ensurePlaceholder();
    handleShorts();
  }

  function handleShorts() {
    const onShorts = location.pathname.startsWith("/shorts");
    const continued = (status?.continuedTargets ?? []).includes(SHORTS_TARGET);
    if (!onShorts || !status?.active || continued) {
      if (handleShorts.showing) { globalThis.FocusOverlay.hide(); handleShorts.showing = false; }
      return;
    }
    if (handleShorts.showing && globalThis.FocusOverlay.isVisible) return;
    handleShorts.showing = true;
    globalThis.FocusOverlay.show({
      subtitle: `${minutesLeft(status)} min left · ${status.subject ?? "Focus"}`,
      note: "Shorts can wait until your break.",
      onGoBack: () => {
        handleShorts.showing = false;
        send({ type: "slip", slip: { kind: "youtubeShorts", target: SHORTS_TARGET, continued: false } });
        // Shorts add a history entry per swipe, so going back would land on another Short.
        location.assign("/");
      },
      onContinue: () => {
        handleShorts.showing = false;
        send({ type: "slip", slip: { kind: "youtubeShorts", target: SHORTS_TARGET, continued: true } });
      },
      onPurpose: () => {
        handleShorts.showing = false;
        send({ type: "slip", slip: { kind: "youtubeShorts", target: SHORTS_TARGET, continued: false, purpose: true } });
      },
    });
  }
  handleShorts.showing = false;

  chrome.runtime.onMessage.addListener((message, _sender, reply) => {
    if (message?.type !== "wouldWarn") return false;
    reply(location.pathname.startsWith("/shorts") && Boolean(status?.active)
      && !(status?.continuedTargets ?? []).includes(SHORTS_TARGET));
    return false;
  });

  function ensurePlaceholder() {
    if (!document.body || document.getElementById("focus-study-placeholder")) return;
    const box = document.createElement("div");
    box.id = "focus-study-placeholder";
    box.setAttribute("role", "status");
    box.innerHTML = "<strong>Study mode</strong><span>Search for what you need.</span>";
    document.body.appendChild(box);
  }

  // Stop autoplay-next: cancel the countdown when a video ends.
  document.addEventListener("ended", () => {
    if (!root.classList.contains("focus-study-mode")) return;
    setTimeout(() => {
      document.querySelector(".ytp-autonav-endscreen-upnext-cancel-button")?.click();
    }, 50);
  }, true);

  // YouTube is a single-page app.
  document.addEventListener("yt-navigate-finish", apply);
  window.addEventListener("popstate", apply);
  document.addEventListener("DOMContentLoaded", apply);
  document.addEventListener("visibilitychange", () => { if (!document.hidden) refresh(); });
  setInterval(() => { if (!document.hidden) refresh(); }, 5000);
  refresh();
})();

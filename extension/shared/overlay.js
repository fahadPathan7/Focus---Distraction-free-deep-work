// The calm "You're in a focus session" card, matching the Mac app's warning panel.
// Lives in a closed Shadow DOM so the website's CSS can't change it.
(function (root) {
  const STYLE = `
    :host { all: initial; }
    .backdrop {
      position: fixed; inset: 0; z-index: 2147483647;
      display: flex; align-items: center; justify-content: center;
      background: rgba(0, 0, 0, 0.28);
      -webkit-backdrop-filter: blur(14px) saturate(1.2);
      backdrop-filter: blur(14px) saturate(1.2);
      font-family: -apple-system, BlinkMacSystemFont, "SF Pro Text", "Segoe UI", system-ui, sans-serif;
      -webkit-font-smoothing: antialiased;
      opacity: 0; transition: opacity 220ms ease;
    }
    .backdrop.visible { opacity: 1; }
    .card {
      width: 380px; box-sizing: border-box; padding: 28px 24px 24px;
      border-radius: 22px; text-align: center;
      color: rgba(0, 0, 0, 0.88);
      background: rgba(255, 255, 255, 0.78);
      -webkit-backdrop-filter: blur(30px) saturate(1.8);
      backdrop-filter: blur(30px) saturate(1.8);
      border: 0.5px solid rgba(255, 255, 255, 0.6);
      box-shadow: 0 24px 60px rgba(0, 0, 0, 0.22), 0 2px 8px rgba(0, 0, 0, 0.08);
      transform: translateY(6px) scale(0.98); transition: transform 260ms cubic-bezier(.2,.8,.2,1);
    }
    .backdrop.visible .card { transform: none; }
    .icon { width: 34px; height: 34px; margin: 0 auto 14px; color: #FF9500; }
    h1 { margin: 0 0 4px; font-size: 17px; font-weight: 600; letter-spacing: -0.01em; }
    .subtitle { margin: 0; font-size: 13px; color: rgba(0, 0, 0, 0.55); font-variant-numeric: tabular-nums; }
    .note { margin: 10px 0 0; font-size: 13px; color: rgba(0, 0, 0, 0.55); }
    .buttons { display: flex; flex-direction: column; gap: 10px; margin-top: 26px; }
    .row { display: flex; gap: 10px; }
    button {
      flex: 1; min-height: 38px; border-radius: 999px; border: none; cursor: pointer;
      font: inherit; font-size: 13px; font-weight: 500;
      transition: filter 120ms ease, transform 120ms ease;
    }
    button:active { transform: scale(0.98); }
    button:focus-visible { outline: 2px solid rgba(0, 122, 255, 0.55); outline-offset: 2px; }
    .primary:focus-visible { outline: none; box-shadow: 0 0 0 3px rgba(0, 122, 255, 0.28); }
    .secondary { display: flex; flex-direction: column; align-items: center; justify-content: center; gap: 1px; padding: 8px 6px; }
    .hint { font-size: 11px; font-weight: 400; opacity: 0.6; }
    .secondary { background: rgba(0, 0, 0, 0.07); color: rgba(0, 0, 0, 0.85); }
    .secondary:hover { filter: brightness(0.95); }
    .primary { background: #007AFF; color: white; }
    .primary:hover { filter: brightness(1.08); }
    @media (prefers-color-scheme: dark) {
      .card {
        color: rgba(255, 255, 255, 0.92);
        background: rgba(40, 40, 44, 0.78);
        border-color: rgba(255, 255, 255, 0.12);
      }
      .subtitle, .note { color: rgba(255, 255, 255, 0.6); }
      .secondary { background: rgba(255, 255, 255, 0.12); color: rgba(255, 255, 255, 0.9); }
      .primary { background: #0A84FF; }
    }
    @media (prefers-reduced-motion: reduce) {
      .backdrop, .card { transition: none; }
    }
  `;

  const HOURGLASS = `
    <svg class="icon" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.7"
         stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
      <path d="M6 3h12M6 21h12"/>
      <path d="M7 3c0 4.5 5 6 5 9s-5 4.5-5 9M17 3c0 4.5-5 6-5 9s5 4.5 5 9"/>
      <path d="M9.5 18.5h5" stroke-width="2.4"/>
    </svg>`;

  let host = null;
  let previousOverflow = "";

  function hide() {
    if (!host) return;
    const current = host;
    host = null;
    document.documentElement.style.overflow = previousOverflow;
    const backdrop = current.__backdrop;
    backdrop?.classList.remove("visible");
    setTimeout(() => current.remove(), 220);
  }

  /** options: { subtitle, note, onGoBack, onContinue, onPurpose } */
  function show(options) {
    hide();
    const element = document.createElement("focus-study-overlay");
    const shadow = element.attachShadow({ mode: "closed" });
    shadow.innerHTML = `
      <style>${STYLE}</style>
      <div class="backdrop" role="dialog" aria-modal="true" aria-labelledby="t">
        <div class="card">
          ${HOURGLASS}
          <h1 id="t">You're in a focus session</h1>
          <p class="subtitle"></p>
          <p class="note"></p>
          <div class="buttons">
            <button class="primary" data-action="back">Go back</button>
            <div class="row">
              <button class="secondary" data-action="purpose">I need this<span class="hint">For study, not a slip</span></button>
              <button class="secondary" data-action="continue">Continue anyway<span class="hint">Counts as a slip</span></button>
            </div>
          </div>
        </div>
      </div>`;
    shadow.querySelector(".subtitle").textContent = options.subtitle ?? "";
    shadow.querySelector(".note").textContent = options.note ?? "This can wait until your break.";

    const backdrop = shadow.querySelector(".backdrop");
    const back = shadow.querySelector('[data-action="back"]');
    const cont = shadow.querySelector('[data-action="continue"]');
    const purpose = shadow.querySelector('[data-action="purpose"]');
    purpose.addEventListener("click", () => { hide(); options.onPurpose?.(); });
    back.addEventListener("click", () => { hide(); options.onGoBack?.(); });
    cont.addEventListener("click", () => { hide(); options.onContinue?.(); });
    backdrop.addEventListener("keydown", (event) => {
      event.stopPropagation();
      if (event.key === "Enter" && event.target !== cont && event.target !== purpose) { event.preventDefault(); back.click(); }
      if (event.key === "Tab") { // Keep focus inside the card.
        event.preventDefault();
        const order = [back, purpose, cont];
        const step = event.shiftKey ? -1 : 1;
        const at = order.indexOf(shadow.activeElement);
        order[(at + step + order.length) % order.length].focus();
      }
    }, true);

    element.__backdrop = backdrop;
    host = element;
    previousOverflow = document.documentElement.style.overflow;
    document.documentElement.style.overflow = "hidden";
    document.documentElement.appendChild(element);
    requestAnimationFrame(() => {
      backdrop.classList.add("visible");
      back.focus({ preventScroll: true });
    });
    document.querySelectorAll("video").forEach((video) => { try { video.pause(); } catch {} });
  }

  root.FocusOverlay = { show, hide, get isVisible() { return host !== null; } };
})(globalThis);

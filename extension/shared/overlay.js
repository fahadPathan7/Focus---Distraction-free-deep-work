// The calm "You're in a focus session" card, matching the Mac app's warning panel.
// Lives in a closed Shadow DOM so the website's CSS can't change it.
(function (root) {
  const STYLE = `
    :host { all: initial; }
    .backdrop {
      position: fixed; inset: 0; z-index: 2147483647;
      display: flex; align-items: center; justify-content: center;
      background: rgba(0, 0, 0, 0.34);
      -webkit-backdrop-filter: blur(16px) saturate(1.2);
      backdrop-filter: blur(16px) saturate(1.2);
      font-family: -apple-system, BlinkMacSystemFont, "SF Pro Text", "Segoe UI", system-ui, sans-serif;
      -webkit-font-smoothing: antialiased;
      opacity: 0; transition: opacity 220ms ease;
    }
    .backdrop.visible { opacity: 1; }
    .card {
      width: 388px; box-sizing: border-box; padding: 26px 24px 22px;
      border-radius: 22px; text-align: center;
      color: rgba(0, 0, 0, 0.88);
      background: rgba(255, 255, 255, 0.84);
      -webkit-backdrop-filter: blur(32px) saturate(1.8);
      backdrop-filter: blur(32px) saturate(1.8);
      border: 1px solid rgba(0, 0, 0, 0.08);
      box-shadow: 0 24px 60px rgba(0, 0, 0, 0.22), 0 2px 8px rgba(0, 0, 0, 0.08);
      transform: translateY(6px) scale(0.98); transition: transform 260ms cubic-bezier(.2,.8,.2,1);
    }
    .backdrop.visible .card { transform: none; }
    .badge {
      width: 48px; height: 48px; margin: 0 auto 14px;
      border-radius: 999px;
      background: rgba(255, 149, 0, 0.14);
      color: #FF9500;
      display: flex; align-items: center; justify-content: center;
    }
    .icon { width: 23px; height: 23px; }
    h1 { margin: 0 0 8px; font-size: 18px; font-weight: 600; letter-spacing: -0.015em; }
    .subtitle {
      display: inline-block; margin: 0; padding: 4px 11px;
      border-radius: 999px;
      background: rgba(0, 0, 0, 0.055);
      font-size: 12px; font-weight: 500;
      color: rgba(0, 0, 0, 0.62);
      font-variant-numeric: tabular-nums;
    }
    .note { margin: 12px 0 0; font-size: 13px; color: rgba(0, 0, 0, 0.58); line-height: 1.4; }
    .buttons { display: flex; flex-direction: column; gap: 10px; margin-top: 22px; }
    .primary {
      width: 100%; height: 40px; border-radius: 11px; border: none; cursor: pointer;
      display: inline-flex; align-items: center; justify-content: center; gap: 7px;
      font: inherit; font-size: 13.5px; font-weight: 600;
      background: #007AFF; color: #ffffff;
      box-shadow: 0 1px 2px rgba(0, 122, 255, 0.25);
      transition: background 140ms ease, transform 120ms ease, opacity 140ms ease;
    }
    .primary:hover { background: #006EE6; }
    .primary:active { transform: scale(0.988); }
    .primary:focus-visible { outline: none; box-shadow: 0 0 0 3px rgba(0, 122, 255, 0.32); }
    .primary svg { width: 14px; height: 14px; }

    .divider {
      display: flex; align-items: center; gap: 10px; margin: 2px 0 0;
      font-size: 11px; font-weight: 500; color: rgba(0, 0, 0, 0.36);
    }
    .divider::before, .divider::after {
      content: ""; flex: 1; height: 1px; background: rgba(0, 0, 0, 0.08);
    }

    .row { display: grid; grid-template-columns: 1fr 1fr; gap: 8px; }
    .secondary {
      box-sizing: border-box;
      border-radius: 11px;
      border: 1px solid rgba(0, 0, 0, 0.09);
      background: rgba(0, 0, 0, 0.035);
      color: rgba(0, 0, 0, 0.86);
      padding: 9px 10px;
      cursor: pointer;
      font: inherit;
      display: flex; flex-direction: column; align-items: center; justify-content: center; gap: 2px;
      transition: background 140ms ease, border-color 140ms ease, transform 120ms ease;
    }
    .secondary:hover {
      background: rgba(0, 0, 0, 0.068);
      border-color: rgba(0, 0, 0, 0.16);
    }
    .secondary[data-action="purpose"]:hover {
      background: rgba(0, 122, 255, 0.08);
      border-color: rgba(0, 122, 255, 0.32);
    }
    .secondary[data-action="continue"]:hover {
      background: rgba(255, 149, 0, 0.09);
      border-color: rgba(255, 149, 0, 0.35);
    }
    .secondary:active { transform: scale(0.985); }
    .secondary:focus-visible { outline: 2px solid rgba(0, 122, 255, 0.55); outline-offset: 2px; }
    .sec-title {
      display: inline-flex; align-items: center; gap: 5px;
      font-size: 12.5px; font-weight: 600; letter-spacing: -0.005em;
    }
    .sec-title svg { width: 12.5px; height: 12.5px; opacity: 0.75; }
    .hint { font-size: 11px; font-weight: 400; color: rgba(0, 0, 0, 0.5); }

    @media (prefers-color-scheme: dark) {
      .card {
        color: rgba(255, 255, 255, 0.94);
        background: rgba(36, 36, 40, 0.84);
        border-color: rgba(255, 255, 255, 0.12);
        box-shadow: 0 26px 64px rgba(0, 0, 0, 0.5), 0 2px 10px rgba(0, 0, 0, 0.3);
      }
      .badge { background: rgba(255, 159, 10, 0.16); color: #FF9F0A; }
      .subtitle { background: rgba(255, 255, 255, 0.075); color: rgba(255, 255, 255, 0.68); }
      .note { color: rgba(255, 255, 255, 0.6); }
      .primary { background: #0A84FF; }
      .primary:hover { background: #1F8FFF; }
      .divider { color: rgba(255, 255, 255, 0.34); }
      .divider::before, .divider::after { background: rgba(255, 255, 255, 0.09); }
      .secondary {
        background: rgba(255, 255, 255, 0.055);
        border-color: rgba(255, 255, 255, 0.1);
        color: rgba(255, 255, 255, 0.92);
      }
      .secondary:hover {
        background: rgba(255, 255, 255, 0.1);
        border-color: rgba(255, 255, 255, 0.18);
      }
      .secondary[data-action="purpose"]:hover {
        background: rgba(10, 132, 255, 0.15);
        border-color: rgba(10, 132, 255, 0.42);
      }
      .secondary[data-action="continue"]:hover {
        background: rgba(255, 159, 10, 0.14);
        border-color: rgba(255, 159, 10, 0.42);
      }
      .hint { color: rgba(255, 255, 255, 0.52); }
    }
    @media (prefers-reduced-motion: reduce) {
      .backdrop, .card { transition: none; }
    }
  `;

  const HOURGLASS = `
    <div class="badge" aria-hidden="true">
      <svg class="icon" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9"
           stroke-linecap="round" stroke-linejoin="round">
        <path d="M6 3h12M6 21h12"/>
        <path d="M7 3c0 4.5 5 6 5 9s-5 4.5-5 9M17 3c0 4.5-5 6-5 9s5 4.5 5 9"/>
        <path d="M9.5 18.5h5" stroke-width="2.4"/>
      </svg>
    </div>`;

  const ARROW_LEFT = `
    <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2"
         stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
      <path d="M19 12H5M11 18l-6-6 6-6"/>
    </svg>`;

  const BOOK_ICON = `
    <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"
         stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
      <path d="M2 4h6a4 4 0 0 1 4 4v13a3 3 0 0 0-3-3H2z"/>
      <path d="M22 4h-6a4 4 0 0 0-4 4v13a3 3 0 0 1 3-3h7z"/>
    </svg>`;

  const FORWARD_ICON = `
    <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"
         stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
      <path d="M15 14l5-5-5-5"/>
      <path d="M4 20v-7a4 4 0 0 1 4-4h12"/>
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
            <button class="primary" data-action="back">${ARROW_LEFT}<span>Go back</span></button>
            <div class="divider">or</div>
            <div class="row">
              <button class="secondary" data-action="purpose">
                <span class="sec-title">${BOOK_ICON}<span>I need this</span></span>
                <span class="hint">For study · no slip</span>
              </button>
              <button class="secondary" data-action="continue">
                <span class="sec-title">${FORWARD_ICON}<span>Continue</span></span>
                <span class="hint">Counts as 1 slip</span>
              </button>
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

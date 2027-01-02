// The calm "You're in a focus session" card, matching the Mac app's warning panel.
// Supports Gentle, Friction (countdown + 2m pass + reason), and Strict Lock (no Continue + 1 emergency pass).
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
      width: 400px; box-sizing: border-box; padding: 26px 24px 22px;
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
    .badge.strict {
      background: rgba(0, 122, 255, 0.14);
      color: #007AFF;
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
      transition: background 140ms ease, border-color 140ms ease, transform 120ms ease, opacity 140ms ease;
    }
    .secondary:disabled { cursor: not-allowed; opacity: 0.6; }
    .secondary:not(:disabled):hover {
      background: rgba(0, 0, 0, 0.068);
      border-color: rgba(0, 0, 0, 0.16);
    }
    .secondary[data-action="purpose"]:not(:disabled):hover {
      background: rgba(0, 122, 255, 0.08);
      border-color: rgba(0, 122, 255, 0.32);
    }
    .secondary[data-action="continue"]:not(:disabled):hover {
      background: rgba(255, 149, 0, 0.09);
      border-color: rgba(255, 149, 0, 0.35);
    }
    .secondary:not(:disabled):active { transform: scale(0.985); }
    .secondary:focus-visible { outline: 2px solid rgba(0, 122, 255, 0.55); outline-offset: 2px; }
    .sec-title {
      display: inline-flex; align-items: center; gap: 5px;
      font-size: 12.5px; font-weight: 600; letter-spacing: -0.005em;
      font-variant-numeric: tabular-nums;
    }
    .sec-title svg { width: 12.5px; height: 12.5px; opacity: 0.75; }
    .hint { font-size: 11px; font-weight: 400; color: rgba(0, 0, 0, 0.5); }

    .link-btn {
      border: none; background: transparent; cursor: pointer; font: inherit;
      font-size: 12px; font-weight: 500; color: rgba(0, 0, 0, 0.54);
      display: inline-flex; align-items: center; justify-content: center; gap: 5px;
      padding: 4px 8px; border-radius: 8px; margin: 2px auto 0;
    }
    .link-btn:hover { color: rgba(0, 0, 0, 0.8); }
    .link-btn svg { width: 12px; height: 12px; }
    .locked-note { font-size: 12px; color: rgba(0, 0, 0, 0.52); margin: 4px 0 0; line-height: 1.4; }

    .reason-box { display: flex; flex-direction: column; gap: 8px; text-align: left; }
    .reason-input {
      width: 100%; box-sizing: border-box;
      border-radius: 10px; border: 1px solid rgba(0, 122, 255, 0.45);
      background: rgba(0, 0, 0, 0.045); color: inherit;
      font: inherit; font-size: 13px; padding: 8px 11px; outline: none;
    }
    .reason-actions { display: flex; align-items: center; justify-content: space-between; gap: 8px; }
    .cancel-btn {
      border: none; background: transparent; cursor: pointer; font: inherit;
      font-size: 12px; font-weight: 500; color: rgba(0, 0, 0, 0.54); padding: 4px 6px;
    }
    .submit-btn {
      border: none; border-radius: 999px; cursor: pointer; font: inherit;
      font-size: 12px; font-weight: 600; font-variant-numeric: tabular-nums;
      padding: 6px 13px; background: #007AFF; color: #ffffff;
    }
    .submit-btn:disabled {
      cursor: not-allowed; background: rgba(0, 0, 0, 0.09); color: rgba(0, 0, 0, 0.42);
    }
    .hidden { display: none !important; }

    @media (prefers-color-scheme: dark) {
      .card {
        color: rgba(255, 255, 255, 0.94);
        background: rgba(36, 36, 40, 0.84);
        border-color: rgba(255, 255, 255, 0.12);
        box-shadow: 0 26px 64px rgba(0, 0, 0, 0.5), 0 2px 10px rgba(0, 0, 0, 0.3);
      }
      .badge { background: rgba(255, 159, 10, 0.16); color: #FF9F0A; }
      .badge.strict { background: rgba(10, 132, 255, 0.18); color: #0A84FF; }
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
      .secondary:not(:disabled):hover {
        background: rgba(255, 255, 255, 0.1);
        border-color: rgba(255, 255, 255, 0.18);
      }
      .secondary[data-action="purpose"]:not(:disabled):hover {
        background: rgba(10, 132, 255, 0.15);
        border-color: rgba(10, 132, 255, 0.42);
      }
      .secondary[data-action="continue"]:not(:disabled):hover {
        background: rgba(255, 159, 10, 0.14);
        border-color: rgba(255, 159, 10, 0.42);
      }
      .hint { color: rgba(255, 255, 255, 0.52); }
      .link-btn, .cancel-btn { color: rgba(255, 255, 255, 0.58); }
      .link-btn:hover, .cancel-btn:hover { color: rgba(255, 255, 255, 0.88); }
      .locked-note { color: rgba(255, 255, 255, 0.54); }
      .reason-input { background: rgba(255, 255, 255, 0.07); border-color: rgba(10, 132, 255, 0.5); }
      .submit-btn { background: #0A84FF; }
      .submit-btn:disabled { background: rgba(255, 255, 255, 0.1); color: rgba(255, 255, 255, 0.4); }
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

  const LOCK_SHIELD = `
    <div class="badge strict" aria-hidden="true">
      <svg class="icon" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9"
           stroke-linecap="round" stroke-linejoin="round">
        <path d="M12 22s8-4 8-10V5l-8-3-8 3v7c0 6 8 10 8 10z"/>
        <rect x="9" y="11" width="6" height="5" rx="1"/>
        <path d="M10 11V9a2 2 0 1 1 4 0v2"/>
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
  let countdownTimer = null;

  function hide() {
    if (countdownTimer) { clearInterval(countdownTimer); countdownTimer = null; }
    if (!host) return;
    const current = host;
    host = null;
    document.documentElement.style.overflow = previousOverflow;
    const backdrop = current.__backdrop;
    backdrop?.classList.remove("visible");
    setTimeout(() => current.remove(), 220);
  }

  /**
   * options: { domain, subtitle, note, strictness, waitSeconds, canUsePurposePass, continuePassMinutes,
   *            onGoBack, onContinue, onPurpose }
   */
  function show(options) {
    hide();
    const strictness = options.strictness ?? "gentle";
    const waitTotal = Number(options.waitSeconds ?? (strictness === "strict" ? 15 : strictness === "friction" ? 10 : 0));
    const canUsePurposePass = options.canUsePurposePass ?? true;
    const passMinutes = options.continuePassMinutes ?? 2;
    const domain = options.domain ?? "this site";

    const element = document.createElement("focus-study-overlay");
    const shadow = element.attachShadow({ mode: "closed" });

    let extraHtml = "";
    if (strictness === "gentle") {
      extraHtml = `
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
        </div>`;
    } else if (strictness === "friction") {
      extraHtml = `
        <div class="divider">or</div>
        <div class="row" data-role="choice-row">
          <button class="secondary" data-action="purpose">
            <span class="sec-title">${BOOK_ICON}<span>I need this</span></span>
            <span class="hint">Requires short reason</span>
          </button>
          <button class="secondary" data-action="continue" ${waitTotal > 0 ? "disabled" : ""}>
            <span class="sec-title">${FORWARD_ICON}<span data-role="cont-label">${waitTotal > 0 ? `Wait ${waitTotal}s…` : "Continue"}</span></span>
            <span class="hint">${passMinutes}-min pass · 1 slip</span>
          </button>
        </div>
        <div class="reason-box hidden" data-role="reason-box">
          <input class="reason-input" type="text" placeholder="Why do you need ${domain}? (e.g. group project)" />
          <div class="reason-actions">
            <button class="cancel-btn" data-action="cancel-reason">Cancel</button>
            <button class="submit-btn" data-action="submit-reason" disabled>Allow for this session</button>
          </div>
        </div>`;
    } else {
      // Strict Lock
      extraHtml = canUsePurposePass ? `
        <button class="link-btn" data-action="open-emergency">${BOOK_ICON}<span>Need this for study? Emergency pass (1 left)</span></button>
        <div class="divider hidden" data-role="emergency-divider">or</div>
        <div class="reason-box hidden" data-role="reason-box">
          <input class="reason-input" type="text" placeholder="Why do you need ${domain}? (e.g. group project)" />
          <div class="reason-actions">
            <button class="cancel-btn" data-action="cancel-reason">Cancel</button>
            <button class="submit-btn" data-action="submit-reason" disabled>${waitTotal > 0 ? `Wait ${waitTotal}s…` : "Use emergency pass"}</button>
          </div>
        </div>`
        : `<p class="locked-note">Emergency study pass already used this session. Finish your session or wait for your break.</p>`;
    }

    shadow.innerHTML = `
      <style>${STYLE}</style>
      <div class="backdrop" role="dialog" aria-modal="true" aria-labelledby="t">
        <div class="card">
          ${strictness === "strict" ? LOCK_SHIELD : HOURGLASS}
          <h1 id="t">${strictness === "strict" ? "Strict Lock · Focus session" : "You're in a focus session"}</h1>
          <p class="subtitle"></p>
          <p class="note"></p>
          <div class="buttons">
            <button class="primary" data-action="back">${ARROW_LEFT}<span>Go back</span></button>
            ${extraHtml}
          </div>
        </div>
      </div>`;

    shadow.querySelector(".subtitle").textContent = options.subtitle ?? "";
    shadow.querySelector(".note").textContent = options.note ?? "This can wait until your break.";

    const backdrop = shadow.querySelector(".backdrop");
    const back = shadow.querySelector('[data-action="back"]');
    const cont = shadow.querySelector('[data-action="continue"]');
    const purpose = shadow.querySelector('[data-action="purpose"]');
    const choiceRow = shadow.querySelector('[data-role="choice-row"]');
    const reasonBox = shadow.querySelector('[data-role="reason-box"]');
    const reasonInput = shadow.querySelector(".reason-input");
    const cancelReason = shadow.querySelector('[data-action="cancel-reason"]');
    const submitReason = shadow.querySelector('[data-action="submit-reason"]');
    const openEmergency = shadow.querySelector('[data-action="open-emergency"]');
    const emergencyDivider = shadow.querySelector('[data-role="emergency-divider"]');
    const contLabel = shadow.querySelector('[data-role="cont-label"]');

    let remainingWait = waitTotal;

    function updateReasonSubmit() {
      if (!submitReason || !reasonInput) return;
      const hasReason = reasonInput.value.trim().length >= 2;
      const blockedByWait = strictness === "strict" && remainingWait > 0;
      submitReason.disabled = !hasReason || blockedByWait;
      if (strictness === "strict") {
        submitReason.textContent = blockedByWait ? `Wait ${remainingWait}s…` : "Use emergency pass";
      }
    }

    if (waitTotal > 0 && (strictness === "friction" || strictness === "strict")) {
      const startedAt = Date.now();
      countdownTimer = setInterval(() => {
        const elapsed = (Date.now() - startedAt) / 1000;
        remainingWait = Math.max(0, Math.ceil(waitTotal - elapsed));
        if (cont && contLabel) {
          cont.disabled = remainingWait > 0;
          contLabel.textContent = remainingWait > 0 ? `Wait ${remainingWait}s…` : "Continue";
        }
        updateReasonSubmit();
        if (remainingWait === 0 && countdownTimer) {
          clearInterval(countdownTimer);
          countdownTimer = null;
        }
      }, 250);
    }

    back.addEventListener("click", () => { hide(); options.onGoBack?.(); });

    if (cont) {
      cont.addEventListener("click", () => {
        if (cont.disabled) return;
        hide();
        options.onContinue?.();
      });
    }

    if (purpose) {
      purpose.addEventListener("click", () => {
        if (strictness === "friction" && reasonBox && choiceRow) {
          choiceRow.classList.add("hidden");
          reasonBox.classList.remove("hidden");
          reasonInput?.focus();
        } else {
          hide();
          options.onPurpose?.();
        }
      });
    }

    if (openEmergency && reasonBox) {
      openEmergency.addEventListener("click", () => {
        openEmergency.classList.add("hidden");
        emergencyDivider?.classList.remove("hidden");
        reasonBox.classList.remove("hidden");
        updateReasonSubmit();
        reasonInput?.focus();
      });
    }

    if (cancelReason && reasonBox) {
      cancelReason.addEventListener("click", () => {
        reasonBox.classList.add("hidden");
        if (reasonInput) reasonInput.value = "";
        choiceRow?.classList.remove("hidden");
        openEmergency?.classList.remove("hidden");
        emergencyDivider?.classList.add("hidden");
        updateReasonSubmit();
      });
    }

    if (reasonInput) {
      reasonInput.addEventListener("input", updateReasonSubmit);
      reasonInput.addEventListener("keydown", (event) => {
        event.stopPropagation();
        if (event.key === "Enter" && submitReason && !submitReason.disabled) {
          event.preventDefault();
          submitReason.click();
        }
      });
    }

    if (submitReason) {
      submitReason.addEventListener("click", () => {
        if (submitReason.disabled) return;
        hide();
        options.onPurpose?.();
      });
    }

    backdrop.addEventListener("keydown", (event) => {
      event.stopPropagation();
      if (event.target === reasonInput) return;
      if (event.key === "Enter" && event.target !== cont && event.target !== purpose && event.target !== openEmergency) {
        event.preventDefault();
        back.click();
      }
      if (event.key === "Tab") {
        event.preventDefault();
        const focusable = [back, purpose, cont, openEmergency, reasonInput, cancelReason, submitReason]
          .filter((el) => el && !el.disabled && !el.classList.contains("hidden") && !el.closest(".hidden"));
        if (!focusable.length) return;
        const step = event.shiftKey ? -1 : 1;
        const at = focusable.indexOf(shadow.activeElement);
        focusable[(at + step + focusable.length) % focusable.length].focus();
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

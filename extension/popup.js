// Toolbar popup: shows the current session status only.
chrome.runtime.sendMessage({ type: "status", force: true }, (status) => {
  void chrome.runtime.lastError;
  const dot = document.getElementById("dot");
  const title = document.getElementById("title");
  const detail = document.getElementById("detail");

  if (!status) {
    title.textContent = "Focus app isn't running";
    detail.textContent = "Open Focus on your Mac. Study mode turns on during sessions.";
    return;
  }
  if (status.inSession) {
    const minutes = Math.max(1, Math.ceil((status.remainingSeconds ?? 0) / 60));
    dot.className = "dot active";
    title.textContent = status.active ? "Focus session" : "Focus session · paused";
    detail.textContent = `${status.subject ?? ""} · ${minutes} min left. YouTube study mode is on.`;
    return;
  }
  dot.className = "dot idle";
  title.textContent = "Not in a session";
  detail.textContent = "Connected to Focus. Start a session from the menu bar.";
});

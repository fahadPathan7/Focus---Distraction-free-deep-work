// Domain matching shared by content scripts and tests. Mirrors DomainRules in the Mac app.
(function (root) {
  function normalizeDomain(input) {
    let s = String(input ?? "").trim().toLowerCase();
    s = s.replace(/^[a-z][a-z0-9+.-]*:\/\//, "");
    s = s.split(/[/?#]/)[0];
    s = s.replace(/:\d+$/, "");
    s = s.replace(/^www\./, "");
    s = s.replace(/\.+$/, "");
    if (!s.includes(".") || s.startsWith(".") || s.length > 253) return null;
    if (!/^[a-z0-9.-]+$/.test(s)) return null;
    return s;
  }

  /** True when `hostname` is `domain` or one of its subdomains. */
  function hostMatches(hostname, domain) {
    const h = normalizeDomain(hostname);
    const d = normalizeDomain(domain);
    if (!h || !d) return false;
    return h === d || h.endsWith("." + d);
  }

  /** The first entry in `list` that matches `hostname`, normalized; otherwise null. */
  function matchingDomain(hostname, list) {
    for (const entry of list ?? []) {
      if (hostMatches(hostname, entry)) return normalizeDomain(entry);
    }
    return null;
  }

  const api = { normalizeDomain, hostMatches, matchingDomain };
  if (typeof module === "object" && module.exports) module.exports = api;
  else root.FocusDomain = api;
})(typeof globalThis !== "undefined" ? globalThis : this);

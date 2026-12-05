// Run with: node --test extension-tests/domain.test.js
const test = require("node:test");
const assert = require("node:assert/strict");
const { normalizeDomain, hostMatches, matchingDomain } = require("../extension/shared/domain.js");

test("normalizes urls and hosts", () => {
  assert.equal(normalizeDomain("https://www.Facebook.com/feed?x=1"), "facebook.com");
  assert.equal(normalizeDomain("  m.youtube.com:443 "), "m.youtube.com");
  assert.equal(normalizeDomain("x.com."), "x.com");
});

test("rejects junk", () => {
  for (const junk of ["", "not a site", "localhost", null, undefined]) {
    assert.equal(normalizeDomain(junk), null);
  }
});

test("matches domain and subdomains only", () => {
  assert.ok(hostMatches("www.facebook.com", "facebook.com"));
  assert.ok(hostMatches("m.facebook.com", "facebook.com"));
  assert.ok(!hostMatches("notfacebook.com", "facebook.com"));
  assert.ok(!hostMatches("facebook.com.evil.io", "facebook.com"));
});

test("finds the matching entry in a list", () => {
  assert.equal(matchingDomain("old.reddit.com", ["x.com", "Reddit.com"]), "reddit.com");
  assert.equal(matchingDomain("wikipedia.org", ["x.com", "reddit.com"]), null);
  assert.equal(matchingDomain("x.com", undefined), null);
});

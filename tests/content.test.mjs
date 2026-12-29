/**
 * tests/content.test.mjs — Automated DOM tests for extension/content.js.
 *
 * How these tests work:
 * - `node:test` and `node:assert/strict` are built directly into Node.js.
 * - `jsdom` creates a real in-memory HTML/DOM environment (with full CSS
 *   selector support and a real `MutationObserver`) so we can run `content.js`
 *   against realistic Facebook HTML snapshots without launching Safari.
 *
 * Run with: `npm test`
 */

import assert from "node:assert/strict";
import fs from "node:fs";
import path from "node:path";
import test from "node:test";
import { fileURLToPath } from "node:url";
import { JSDOM } from "jsdom";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const contentScriptSource = fs.readFileSync(
  path.resolve(__dirname, "../extension/content.js"),
  "utf8"
);

/**
 * Helper that builds a JSDOM page for a given Facebook URL and HTML body,
 * executes `extension/content.js` inside that page's window context, and waits
 * for `DOMContentLoaded` (just like Safari when `run_at: "document_start"`).
 */
async function loadFacebookPage(html, url = "https://www.facebook.com/") {
  const dom = new JSDOM(`<!doctype html><html><body>${html}</body></html>`, {
    url,
    runScripts: "outside-only",
  });

  // Execute our content script inside the simulated page's window.
  dom.window.eval(contentScriptSource);

  if (dom.window.document.readyState === "loading") {
    await new Promise((resolve) => {
      dom.window.document.addEventListener("DOMContentLoaded", resolve, { once: true });
    });
  }

  return dom;
}

/**
 * Convenience helper to check whether `content.js` marked an element as hidden.
 */
function isBlocked(el) {
  return el?.getAttribute("data-fb-reels-blocked") === "true";
}

/**
 * Waits one macrotask + animation frame so MutationObserver callbacks and
 * requestAnimationFrame-throttled scans finish before we assert.
 */
async function flushObserver() {
  await new Promise((resolve) => setTimeout(resolve, 60));
}

test("hides Reels links in left sidebar and top navigation while keeping other links", async () => {
  const dom = await loadFacebookPage(`
    <header role="banner">
      <a id="top-home" href="/" aria-label="Home">Home</a>
      <a id="top-reels" href="/reels/" aria-label="Reels">Reels</a>
    </header>
    <nav role="navigation">
      <ul>
        <li id="nav-friends"><a href="/friends/">Friends</a></li>
        <li id="nav-reels"><a href="/reels/">Reels</a></li>
        <li id="nav-watch-reels"><a href="/watch/reels">Short Videos</a></li>
        <li id="nav-marketplace"><a href="/marketplace/">Marketplace</a></li>
      </ul>
    </nav>
  `);
  const { document } = dom.window;

  assert.equal(isBlocked(document.getElementById("top-reels")), true);
  assert.equal(isBlocked(document.getElementById("top-home")), false);

  // Hides the whole <li> row in the sidebar so no empty slot is left behind.
  assert.equal(isBlocked(document.getElementById("nav-reels")), true);
  assert.equal(isBlocked(document.getElementById("nav-watch-reels")), true);
  assert.equal(isBlocked(document.getElementById("nav-friends")), false);
  assert.equal(isBlocked(document.getElementById("nav-marketplace")), false);
});

test("hides the Reels tab in the Stories/Reels tray while keeping Stories", async () => {
  const dom = await loadFacebookPage(`
    <main role="main">
      <div role="tablist">
        <div id="tab-stories" role="tab">Stories</div>
        <div id="tab-reels" role="tab">Reels</div>
      </div>
    </main>
  `);
  const { document } = dom.window;

  assert.equal(isBlocked(document.getElementById("tab-reels")), true);
  assert.equal(isBlocked(document.getElementById("tab-stories")), false);
});

test("hides Reels shelves and suggested Reels posts in the News Feed", async () => {
  const dom = await loadFacebookPage(`
    <main role="main">
      <div role="feed">
        <div id="reels-shelf" data-pagelet="FeedUnit_0">
          <h3>Reels and short videos</h3>
          <a href="/reel/111111">Watch Reel</a>
        </div>
        <div id="suggested-reel-post" data-pagelet="FeedUnit_1">
          <div role="article">
            <a href="/reel/222222">Funny clip</a>
          </div>
        </div>
        <div id="normal-post" data-pagelet="FeedUnit_2">
          <div role="article">
            <span>Just got back from vacation!</span>
          </div>
        </div>
      </div>
    </main>
  `);
  const { document } = dom.window;

  assert.equal(isBlocked(document.getElementById("reels-shelf")), true);
  assert.equal(isBlocked(document.getElementById("suggested-reel-post")), true);
  assert.equal(isBlocked(document.getElementById("normal-post")), false);
});

test("does not hide a normal post that mentions 'Reels' in plain text or has a Reel link in comments", async () => {
  const dom = await loadFacebookPage(`
    <main role="main">
      <div role="feed">
        <div id="post-mentions-reels" data-pagelet="FeedUnit_0">
          <div role="article">
            <span>Reels</span>
            <p>Anyone know how to turn these off?</p>
          </div>
        </div>
        <div id="post-with-comment-reel" data-pagelet="FeedUnit_1">
          <div role="article">
            <span>Check out my new puppy!</span>
            <div aria-label="Comment by Alex">
              <a href="/reel/999999">Reminds me of this reel</a>
            </div>
            <div aria-label="Reply by Sam">
              <a href="/reels/888888">And this one</a>
            </div>
          </div>
        </div>
      </div>
    </main>
  `);
  const { document } = dom.window;

  assert.equal(isBlocked(document.getElementById("post-mentions-reels")), false);
  assert.equal(isBlocked(document.getElementById("post-with-comment-reel")), false);
});

test("never hides protected landmark containers (main, feed, navigation, body)", async () => {
  const dom = await loadFacebookPage(`
    <nav role="navigation" id="nav">
      <a href="/reels/">Reels</a>
    </nav>
    <main role="main" id="main">
      <div role="feed" id="feed">
        <a href="/reel/12345">Loose reel link</a>
      </div>
    </main>
  `);
  const { document } = dom.window;

  assert.equal(isBlocked(document.body), false);
  assert.equal(isBlocked(document.getElementById("nav")), false);
  assert.equal(isBlocked(document.getElementById("main")), false);
  assert.equal(isBlocked(document.getElementById("feed")), false);
});

test("preserves main content when the user opens a direct /reel/ URL", async () => {
  const dom = await loadFacebookPage(
    `
    <nav role="navigation">
      <ul>
        <li id="nav-reels"><a href="/reels/">Reels</a></li>
      </ul>
    </nav>
    <main role="main">
      <div role="feed">
        <div id="direct-reel-player" data-pagelet="FeedUnit_0">
          <h3>Reels</h3>
          <a href="/reel/12345">Current Reel</a>
        </div>
      </div>
    </main>
    `,
    "https://www.facebook.com/reel/12345/"
  );
  const { document } = dom.window;

  // Sidebar link is still hidden, but the direct Reel player itself stays visible.
  assert.equal(isBlocked(document.getElementById("nav-reels")), true);
  assert.equal(isBlocked(document.getElementById("direct-reel-player")), false);
});

test("hides Reels units inserted later via infinite scroll (MutationObserver)", async () => {
  const dom = await loadFacebookPage(`
    <main role="main">
      <div role="feed" id="feed">
        <div id="initial-post" data-pagelet="FeedUnit_0">
          <div role="article"><span>Initial post</span></div>
        </div>
      </div>
    </main>
  `);
  const { document } = dom.window;

  // Simulate Facebook's infinite scroll appending a new Reels shelf after load.
  const lateReelsShelf = document.createElement("div");
  lateReelsShelf.id = "late-reels-shelf";
  lateReelsShelf.setAttribute("data-pagelet", "FeedUnit_99");
  lateReelsShelf.innerHTML = `
    <h3>Reels and short videos</h3>
    <a href="/reel/777777">Late Reel</a>
  `;
  document.getElementById("feed").appendChild(lateReelsShelf);

  await flushObserver();

  assert.equal(isBlocked(document.getElementById("initial-post")), false);
  assert.equal(isBlocked(lateReelsShelf), true);
});

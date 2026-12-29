/**
 * content.js — Safari Web Extension content script for blocking Facebook Reels.
 *
 * How this works at a high level:
 * 1. Safari injects this script into every `*://*.facebook.com/*` page (configured
 *    in manifest.json). It runs in an isolated JavaScript environment, so it can
 *    read and modify the page's DOM without colliding with Facebook's own scripts.
 * 2. Facebook obfuscates its CSS class names (e.g., `x1lliihq x6ikm8r`), and they
 *    change frequently. Instead of targeting class names, this script relies on
 *    more stable signals: ARIA roles (`role="feed"`, `role="navigation"`), link
 *    URLs (`/reel/`, `/reels/`), and visible headings/labels ("Reels").
 * 3. Because Facebook is a Single-Page App (SPA) with infinite scroll, new posts
 *    and menus appear dynamically without full page reloads. We use a
 *    `MutationObserver` to watch for newly added DOM nodes and re-scan the page.
 *
 * The entire file is wrapped in an IIFE — Immediately Invoked Function Expression
 * `(() => { ... })()` — so none of our variables leak into the global scope.
 */
(() => {
  // Strict mode catches common JavaScript mistakes (like accidental globals).
  "use strict";

  // Custom HTML attributes we stamp onto elements we want hidden.
  // content.css has a rule `[data-fb-reels-blocked="true"] { display: none !important; }`
  // that actually hides the element once this attribute is set.
  const BLOCKED_ATTR = "data-fb-reels-blocked";
  // Helpful when inspecting the DOM in Safari Web Inspector to see *why* something was hidden.
  const BLOCKED_REASON_ATTR = "data-fb-reels-reason";

  // Exact lowercase text labels used to identify Reels sections, tabs, and nav items.
  // Using a Set gives O(1) lookup speed when checking many elements.
  const REELS_EXACT_LABELS = new Set([
    "reels",
    "reels and short videos",
    "create reel",
    "see more reels",
  ]);

  // Regular expression matching relative or full Facebook URLs that point to Reels,
  // e.g. "/reel/123", "/reels/", "/watch/reels", or "https://www.facebook.com/reel/123".
  const REEL_URL_PATTERN =
    /^(?:https?:\/\/(?:[\w-]+\.)?facebook\.com)?\/(?:reels?|watch\/reels)(?:\/|\?|$)/i;

  /**
   * Returns true when the browser is currently on a direct `/reel/...` or `/reels/...` URL.
   * We check this so that if someone sends you a direct link to a Reel and you open it,
   * we don't hide the video player inside `[role="main"]`.
   */
  function isDirectReelPage(pathname = window.location.pathname) {
    return /^\/(?:reel|reels)(?:\/|$)/i.test(pathname);
  }

  /**
   * Normalizes text for reliable comparison by collapsing extra whitespace,
   * trimming leading/trailing spaces, and converting to lowercase.
   */
  function normalizeText(value) {
    return (value || "").replace(/\s+/g, " ").trim().toLowerCase();
  }

  /**
   * Returns true if a link's `href` attribute points to a Facebook Reels URL.
   */
  function isReelHref(href) {
    if (!href) return false;
    return REEL_URL_PATTERN.test(href.trim());
  }

  /**
   * Safety guard: prevents us from accidentally hiding top-level page landmarks
   * (like the whole page, the entire news feed, or an entire sidebar) if Facebook
   * changes its DOM nesting in the future.
   */
  function isProtectedContainer(el) {
    // Node.ELEMENT_NODE (1) ensures we're looking at an HTML element, not text/comments.
    if (!el || el.nodeType !== Node.ELEMENT_NODE) return true;

    const tag = el.tagName;
    if (tag === "HTML" || tag === "BODY" || tag === "HEAD") return true;

    const role = el.getAttribute("role");
    if (role === "main" || role === "feed" || role === "navigation" || role === "banner") {
      return true;
    }

    // Never hide an ancestor that contains the entire feed or main content area.
    if (el.querySelector && el.querySelector('[role="feed"], [role="main"]')) {
      return true;
    }

    return false;
  }

  /**
   * Marks an element as blocked so content.css hides it.
   * Returns true if the element was newly hidden, or false if skipped/already hidden.
   */
  function hideElement(el, reason) {
    if (!el || isProtectedContainer(el)) return false;
    if (el.getAttribute(BLOCKED_ATTR) === "true") return false;
    el.setAttribute(BLOCKED_ATTR, "true");
    el.setAttribute(BLOCKED_REASON_ATTR, reason);
    return true;
  }

  /**
   * Given a Reels link/button inside a sidebar or navigation bar, walks up to its
   * enclosing list item or tab (`<li>`, `[role="listitem"]`, or `[role="tab"]`).
   * Hiding the whole wrapper avoids leaving an empty clickable gap in the menu.
   */
  function findNavContainer(el) {
    const listItem = el.closest('li, [role="listitem"], [role="tab"]');
    if (listItem && !isProtectedContainer(listItem)) {
      return listItem;
    }
    return el;
  }

  /**
   * Given an element inside the news feed (like a "Reels" heading or a `/reel/` link),
   * finds the outer feed card/shelf container that should be hidden as a single unit.
   */
  function findFeedUnitContainer(el) {
    // Strategy 1: Facebook frequently wraps each feed card in a `data-pagelet="FeedUnit_..."` div.
    const pagelet = el.closest('[data-pagelet^="FeedUnit"]');
    if (pagelet && !isProtectedContainer(pagelet)) {
      return pagelet;
    }

    // Strategy 2: Walk up to the direct child of `[role="feed"]`.
    // Each direct child of the feed container typically represents one post or shelf.
    const feed = el.closest('[role="feed"]');
    if (feed) {
      let current = el;
      while (current && current.parentElement && current.parentElement !== feed) {
        current = current.parentElement;
      }
      if (current && current.parentElement === feed && !isProtectedContainer(current)) {
        return current;
      }
    }

    // Strategy 3: Fallback to the nearest `[role="article"]` (an individual post card).
    const article = el.closest('[role="article"]');
    if (article && !isProtectedContainer(article)) {
      return article;
    }

    // Strategy 4: Fallback for a standalone Reels shelf placed inside `[role="main"]`
    // but outside `[role="feed"]`. We climb carefully and stop before any container
    // that holds multiple posts or the feed itself.
    const main = el.closest('[role="main"]');
    if (main) {
      let current = el;
      while (current && current.parentElement && current.parentElement !== main) {
        const parent = current.parentElement;
        if (
          isProtectedContainer(parent) ||
          parent.querySelectorAll('[role="article"], [role="feed"]').length > 1
        ) {
          break;
        }
        // Confirm this wrapper looks like a Reels shelf (has both a Reels heading and a reel link).
        if (current.querySelector && current.querySelector('a[href*="/reel"]')) {
          const heading = current.querySelector('h2, h3, h4, [role="heading"]');
          if (heading && REELS_EXACT_LABELS.has(normalizeText(heading.textContent))) {
            return current;
          }
        }
        current = parent;
      }
    }

    return null;
  }

  /**
   * Hides Reels entries in the top header bar, left/right sidebars, tab bars,
   * and the Stories/Reels tray at the top of the News Feed.
   */
  function hideNavigationAndSidebars(root) {
    // 1. Scan landmark containers for navigation bars, sidebars, and tab lists.
    const navScopes = root.querySelectorAll(
      '[role="navigation"], [role="banner"], [role="tablist"], [role="complementary"]'
    );

    for (const scope of navScopes) {
      // Check standard `<a>` links by URL, accessibility label, or visible text.
      const links = scope.querySelectorAll("a[href]");
      for (const link of links) {
        const href = link.getAttribute("href");
        const ariaLabel = normalizeText(link.getAttribute("aria-label"));
        const text = normalizeText(link.textContent);

        if (isReelHref(href) || REELS_EXACT_LABELS.has(ariaLabel) || text === "reels") {
          hideElement(findNavContainer(link), "nav-link");
        }
      }

      // Some Facebook nav items are rendered as divs/buttons with ARIA roles instead of `<a>`.
      const interactiveItems = scope.querySelectorAll(
        '[role="tab"], [role="menuitem"], [role="link"], [role="button"]'
      );
      for (const item of interactiveItems) {
        const ariaLabel = normalizeText(item.getAttribute("aria-label"));
        const text = normalizeText(item.textContent);
        if (REELS_EXACT_LABELS.has(ariaLabel) || text === "reels") {
          hideElement(findNavContainer(item), "nav-item");
        }
      }
    }

    // 2. Hide the "Reels" tab in the Stories/Reels tray at the top of the feed
    // (leaving the "Stories" tab untouched).
    const tabs = root.querySelectorAll('[role="tab"]');
    for (const tab of tabs) {
      const ariaLabel = normalizeText(tab.getAttribute("aria-label"));
      const text = normalizeText(tab.textContent);
      if (text === "reels" || ariaLabel === "reels") {
        hideElement(tab, "tray-tab");
      }
    }
  }

  /**
   * Hides Reels shelves/carousels and suggested Reels posts inside the News Feed.
   */
  function hideFeedReels(root) {
    // If the user explicitly opened a `/reel/...` URL, leave the main content alone.
    if (isDirectReelPage()) return;

    const main = root.querySelector('[role="main"]') || root;

    // 1. Find Reels shelves by their section heading (e.g., "Reels", "Reels and short videos").
    const headingCandidates = main.querySelectorAll(
      'h2, h3, h4, [role="heading"], [role="feed"] span'
    );
    for (const el of headingCandidates) {
      // Fast-path skip if an ancestor is already hidden.
      if (el.closest(`[${BLOCKED_ATTR}="true"]`)) continue;

      const text = normalizeText(el.textContent);
      if (!REELS_EXACT_LABELS.has(text)) continue;

      // Avoid hiding a friend's normal post that merely contains the word "Reels" in a span:
      // require either a real heading element OR a `/reel/` link inside the same feed unit.
      const isHeading =
        el.tagName === "H2" ||
        el.tagName === "H3" ||
        el.tagName === "H4" ||
        el.getAttribute("role") === "heading";

      const container = findFeedUnitContainer(el);
      if (!container) continue;

      if (isHeading || container.querySelector('a[href*="/reel/"], a[href*="/reels/"]')) {
        hideElement(container, "feed-shelf");
      }
    }

    // 2. Find individual suggested Reels posts inside `[role="feed"]` by their `/reel/` links.
    const feed = main.querySelector('[role="feed"]');
    if (feed) {
      const reelLinks = feed.querySelectorAll(
        'a[href*="/reel/"], a[href*="/reels/"], a[href^="/reel/"], a[href^="/reels/"]'
      );
      for (const link of reelLinks) {
        if (link.closest(`[${BLOCKED_ATTR}="true"]`)) continue;

        // Ignore links posted inside comments/replies so someone sharing a Reel in a
        // comment doesn't hide the entire parent post. (`i` makes the match case-insensitive.)
        if (link.closest('[aria-label*="Comment" i], [aria-label*="Reply" i]')) continue;

        const container = findFeedUnitContainer(link);
        if (container) {
          hideElement(container, "feed-reel-link");
        }
      }
    }
  }

  /**
   * Runs both navigation/sidebar and feed blocking passes over the DOM.
   */
  function scan(root = document) {
    if (!root || !root.querySelectorAll) return;
    hideNavigationAndSidebars(root);
    hideFeedReels(root);
  }

  // Throttle scans using requestAnimationFrame so rapid DOM updates during
  // scrolling only trigger at most one scan per display frame (~60fps).
  let scanScheduled = false;
  function scheduleScan() {
    if (scanScheduled) return;
    scanScheduled = true;
    const run = () => {
      scanScheduled = false;
      scan(document);
    };
    if (typeof window.requestAnimationFrame === "function") {
      window.requestAnimationFrame(run);
    } else {
      window.setTimeout(run, 50);
    }
  }

  /**
   * Performs the initial scan and attaches a MutationObserver to catch new
   * elements added dynamically by Facebook's React app.
   */
  function start() {
    scan(document);

    // MutationObserver fires whenever nodes are inserted into the document.
    const observer = new MutationObserver((mutations) => {
      for (const mutation of mutations) {
        if (mutation.addedNodes && mutation.addedNodes.length > 0) {
          scheduleScan();
          return;
        }
      }
    });

    const target = document.documentElement || document;
    observer.observe(target, {
      childList: true, // Watch direct children being added/removed
      subtree: true,   // Watch all descendants, not just top-level children
    });

    // Re-scan when navigating back/forward through browser history.
    window.addEventListener("popstate", scheduleScan);
  }

  // Because manifest.json sets `"run_at": "document_start"`, this script may run
  // before the HTML document has finished parsing. If so, wait for DOMContentLoaded.
  if (document.readyState === "loading") {
    document.addEventListener("DOMContentLoaded", start, { once: true });
  } else {
    start();
  }
})();

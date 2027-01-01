"use strict";
// Finds the keywords in this page and paints them with the browser's own
// highlight layer (CSS Custom Highlights). The page's HTML is never changed,
// so layout, copied text and saved copies of the page stay as they were.

(() => {
  const MAX_MATCHES = 5000; // per frame
  const SLICE_MS = 12; // give the page a turn after this long

  const words = (s) => new Set(s.split(" "));
  const SKIP = words("SCRIPT STYLE NOSCRIPT TEMPLATE TEXTAREA INPUT SELECT TITLE HEAD IFRAME OBJECT VIDEO AUDIO CANVAS");
  const INLINE = words("A ABBR B BDI BDO CITE CODE DATA DEL DFN EM FONT I INS KBD LABEL MARK Q S SAMP SMALL SPAN STRONG SUB SUP TIME U VAR WBR");
  const BLOCK = words(
    "HTML BODY ADDRESS ARTICLE ASIDE BLOCKQUOTE DD DETAILS DIALOG DIV DL DT FIELDSET FIGCAPTION FIGURE FOOTER FORM " +
    "H1 H2 H3 H4 H5 H6 HEADER HR LI MAIN NAV OL P PRE SECTION SUMMARY TABLE TBODY TD TFOOT TH THEAD TR UL"
  );

  let port = null;
  let compiled = [];
  let matches = []; // { range, list, color, word }
  let current = null;
  let run = 0; // raised to stop a scan that is out of date
  let observed = new Set();
  let dirty = new Set();
  let timer = 0;
  let firstDirty = 0;
  let lateHosts = [];
  const paint = new Map(); // colour -> Highlight

  const shadowOf = (el) => el.openOrClosedShadowRoot || null;

  // --- reading the page ---

  // Yields runs of text that a reader sees as one piece, with the nodes behind them.
  function* textRuns(root) {
    let raw = "";
    let pieces = [];
    const take = () => {
      const r = { raw, pieces };
      raw = "";
      pieces = [];
      return r;
    };
    function* visit(node) {
      for (let n = node.firstChild; n; n = n.nextSibling) {
        if (n.nodeType === 3) {
          if (n.data) {
            pieces.push({ at: raw.length, node: n });
            raw += n.data;
          }
          continue;
        }
        if (n.nodeType !== 1) continue;
        yield* element(n);
      }
    }
    function* element(n) {
      const tag = n.nodeName.toUpperCase();
      if (tag === "BR") { raw += " "; return; }
      if (SKIP.has(tag)) { raw += "\ufffc"; return; }
      const shadow = shadowOf(n);
      const splits = shadow || BLOCK.has(tag) || (!INLINE.has(tag) && !n.firstChild) || !isInline(n);
      if (splits && pieces.length) yield take();
      if (shadow) {
        observe(shadow);
        yield* visit(shadow);
        if (pieces.length) yield take();
      } else if (tag.includes("-")) lateHosts.push(new WeakRef(n));
      yield* visit(n);
      if (splits) yield take();
    }
    yield* root.nodeType === 1 ? element(root) : visit(root);
    yield take();
  }

  function isInline(el) {
    const d = getComputedStyle(el).display;
    return d.startsWith("inline") || d === "contents" || d === "none" || d.startsWith("ruby");
  }

  function locate(pieces, index, atEnd) {
    let lo = 0;
    let hi = pieces.length - 1;
    const pos = atEnd ? index - 1 : index;
    while (lo < hi) {
      const mid = (lo + hi + 1) >> 1;
      if (pieces[mid].at <= pos) lo = mid;
      else hi = mid - 1;
    }
    return [pieces[lo].node, index - pieces[lo].at];
  }

  async function scan(roots) {
    const mine = run;
    let until = performance.now() + SLICE_MS;
    for (const root of roots) {
      for (const { raw, pieces } of textRuns(root)) {
        for (const hit of pieces.length ? findAll(raw, compiled) : []) {
          if (matches.length >= MAX_MATCHES) return;
          const range = document.createRange();
          try {
            range.setStart(...locate(pieces, hit.start, false));
            range.setEnd(...locate(pieces, hit.end, true));
          } catch { continue; } // the page changed under us; the observer brings it back
          matches.push({ range, list: hit.list, color: hit.color, word: hit.word });
          paintFor(hit.color).add(range);
        }
        if (performance.now() > until) {
          await new Promise((r) => setTimeout(r));
          if (mine !== run) return;
          until = performance.now() + SLICE_MS;
        }
      }
    }
  }

  // --- painting ---

  function paintFor(color) {
    let h = paint.get(color);
    if (!h) {
      h = new Highlight();
      paint.set(color, h);
      CSS.highlights.set("lumen-hl-" + color, h);
    }
    return h;
  }

  function setCurrent(match) {
    current = match;
    if (match) {
      const h = new Highlight(match.range);
      h.priority = 100;
      CSS.highlights.set("lumen-hl-current", h);
    } else CSS.highlights.delete("lumen-hl-current");
  }

  function clear() {
    run++;
    clearTimeout(timer);
    timer = 0;
    dirty.clear();
    matches = [];
    lateHosts = [];
    for (const c of paint.keys()) CSS.highlights.delete("lumen-hl-" + c);
    paint.clear();
    setCurrent(null);
    observer.disconnect();
    observed = new Set();
  }

  // --- following changes ---

  const observer = new MutationObserver((records) => {
    for (const r of records) dirty.add(r.target);
    schedule();
  });

  function observe(root) {
    if (observed.has(root)) return;
    observed.add(root);
    observer.observe(root, { childList: true, characterData: true, subtree: true });
  }

  function schedule() {
    const now = performance.now();
    if (!timer) firstDirty = now;
    else if (now - firstDirty > 1000) return; // busy page: let the planned update happen
    clearTimeout(timer);
    timer = setTimeout(update, 250);
  }

  // The nearest block around a change; text never runs on past its edges.
  function blockOf(node) {
    let n = node;
    while (n.parentNode && !(n.nodeType === 1 && BLOCK.has(n.nodeName.toUpperCase()))) n = n.parentNode;
    return n;
  }

  let updating = false;
  async function update() {
    timer = 0;
    if (updating) { schedule(); return; }
    updating = true;
    const mine = run;
    try {
      const roots = new Set();
      for (const n of dirty) if (n.isConnected) roots.add(blockOf(n));
      dirty.clear();
      const within = (node, set) => {
        for (let n = node; n; n = n.parentNode || n.host) if (set.has(n)) return true;
        return false;
      };
      const top = [...roots].filter((r) => !within(r.parentNode || r.host, roots) && !inSkipped(r));
      const topSet = new Set(top);
      matches = matches.filter((m) => {
        const keep = !m.range.collapsed && m.range.startContainer.isConnected && !within(m.range.startContainer, topSet);
        if (!keep) paint.get(m.color)?.delete(m.range);
        return keep;
      });
      const was = current;
      await scan(top);
      if (mine !== run) return;
      // Keep the place in the page when the block around it was read again.
      if (was && !matches.includes(was)) {
        const again = was.range.collapsed ? null : matches.find((m) =>
          m.range.startContainer === was.range.startContainer && m.range.startOffset === was.range.startOffset);
        setCurrent(again || null);
      }
      report();
    } finally { updating = false; }
  }

  const inSkipped = (n) => {
    for (; n; n = n.parentNode) if (n.nodeType === 1 && SKIP.has(n.nodeName.toUpperCase())) return true;
    return false;
  };

  async function start(lists) {
    clear();
    compiled = compile(lists);
    if (!compiled.length) return report();
    const mine = run;
    observe(document);
    await scan([document.body || document.documentElement || document]);
    if (mine !== run) return;
    report();
    // Some custom elements get their content (shadow root) a little later, which no event announces.
    setTimeout(() => {
      if (mine !== run) return;
      for (const ref of lateHosts) {
        const el = ref.deref();
        if (el?.isConnected && shadowOf(el)) dirty.add(el);
      }
      lateHosts = [];
      if (dirty.size) schedule();
    }, 2000);
  }

  // --- counting and moving ---

  const keyOf = (m) => m.list + "\n" + m.word;

  function isVisible(m) {
    const el = m.range.startContainer.parentElement || m.range.startContainer.getRootNode().host;
    return !m.range.collapsed && !!el && el.checkVisibility({ visibilityProperty: true }) && m.range.getClientRects().length > 0;
  }

  const visible = () => (innerWidth < 2 || innerHeight < 2 ? [] : matches.filter(isVisible));

  function report() {
    const seen = visible();
    const per = {};
    for (const m of seen) per[keyOf(m)] = (per[keyOf(m)] || 0) + 1;
    port?.postMessage({ type: "count", total: seen.length, capped: matches.length >= MAX_MATCHES, per });
  }

  // Page order, also between the page and the shadow roots inside it.
  function inOrder(a, b) {
    const chain = (r) => {
      const out = [];
      for (let n = r.startContainer; n; n = n.getRootNode().host) out.unshift(n);
      return out;
    };
    const x = chain(a.range);
    const y = chain(b.range);
    let i = 0;
    while (i < x.length - 1 && i < y.length - 1 && x[i] === y[i]) i++;
    if (x[i] === y[i]) {
      if (x.length === y.length) return a.range.startOffset - b.range.startOffset;
      return x.length > y.length ? -1 : 1;
    }
    const p = x[i].compareDocumentPosition(y[i]);
    return p & 4 ? -1 : 1;
  }

  function jump({ dir, only, fresh, request }) {
    const all = visible().filter((m) => !only || keyOf(m) === only || m === current).sort(inOrder);
    const list = only ? all.filter((m) => keyOf(m) === only) : all;
    let next;
    if (!fresh && current && all.includes(current)) {
      const rest = dir > 0 ? all.slice(all.indexOf(current) + 1) : all.slice(0, all.indexOf(current)).reverse();
      next = rest.find((m) => list.includes(m));
    } else next = dir > 0 ? list[0] : list[list.length - 1];
    if (next) {
      setCurrent(next);
      reveal(next.range);
    }
    port.postMessage({ type: "jumped", request, ok: !!next, index: list.indexOf(next), total: list.length });
  }

  function reveal(range) {
    let el = range.startContainer.parentElement || range.startContainer.getRootNode().host;
    el.scrollIntoView({ block: "center", inline: "nearest", behavior: "instant" });
    // A long paragraph can still leave the match itself off screen.
    for (let n = el; n; n = n.parentElement || n.getRootNode().host) {
      const page = n === document.scrollingElement;
      if (!page && (n.scrollHeight <= n.clientHeight || !/auto|scroll/.test(getComputedStyle(n).overflowY))) continue;
      const box = page ? { top: 0, bottom: innerHeight } : n.getBoundingClientRect();
      const r = range.getBoundingClientRect();
      if (r.top < box.top || r.bottom > box.bottom) {
        n.scrollBy({ top: r.top - (box.top + box.bottom) / 2, behavior: "instant" });
      }
    }
  }

  // --- talking to the background page ---

  let tries = 0;
  function connect() {
    if (port) return;
    try { port = browser.runtime.connect({ name: "page" }); }
    catch { return; } // the add-on was removed or updated
    port.onMessage.addListener((m) => {
      if (m.type === "state") { tries = 0; start(m.lists); }
      else if (m.type === "recount") report();
      else if (m.type === "jump") jump(m);
      else if (m.type === "leave") setCurrent(null);
    });
    port.onDisconnect.addListener(() => {
      port = null;
      clear();
      // While the browser starts, a page can be ready before the add-on is.
      if (tries < 6) setTimeout(connect, 250 * 2 ** tries++);
    });
  }

  connect();
  // Coming back with the Back button can revive this page after its connection closed.
  addEventListener("pageshow", (e) => { if (e.persisted) { tries = 0; connect(); } });
})();

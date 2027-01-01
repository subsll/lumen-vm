"use strict";
// Shared by every part of the add-on: the settings format and the text matching.
// No browser calls in here, so test/match.test.js can run it in Node.

const COLORS = ["yellow", "green", "cyan", "blue", "purple", "pink", "orange", "red"];
const MAX_KEYWORD = 200;
const MAX_KEYWORDS = 5000;

const newId = () => Math.random().toString(36).slice(2, 10);

function newList(name, color) {
  return { id: newId(), name, color, on: true, wholeWord: false, exact: false, words: [] };
}

function cleanWords(words) {
  const out = new Set();
  for (const w of Array.isArray(words) ? words : []) {
    if (typeof w !== "string") continue;
    const t = w.replace(/\s+/g, " ").trim();
    if (t && t.length <= MAX_KEYWORD) out.add(t);
    if (out.size >= MAX_KEYWORDS) break;
  }
  return [...out];
}

// Accepts anything (stored settings, an imported file) and returns valid settings.
function cleanConfig(raw) {
  const c = raw && typeof raw === "object" ? raw : {};
  const ids = new Set();
  const lists = (Array.isArray(c.lists) ? c.lists : [])
    .filter((l) => l && typeof l === "object")
    .slice(0, 100)
    .map((l, i) => {
      let id = typeof l.id === "string" && l.id && !ids.has(l.id) ? l.id.slice(0, 40) : newId();
      ids.add(id);
      return {
        id,
        name: (typeof l.name === "string" && l.name.trim().slice(0, 60)) || `List ${i + 1}`,
        color: COLORS.includes(l.color) ? l.color : COLORS[i % COLORS.length],
        on: l.on !== false,
        wholeWord: l.wholeWord === true,
        exact: l.exact === true,
        words: cleanWords(l.words),
      };
    });
  if (!lists.length) lists.push(newList("Keywords", COLORS[0]));
  return {
    version: 1,
    enabled: c.enabled !== false,
    addTo: lists.some((l) => l.id === c.addTo) ? c.addTo : lists[0].id,
    paused: [...new Set((Array.isArray(c.paused) ? c.paused : []).filter((h) => typeof h === "string" && h))],
    lists,
  };
}

// --- matching ---

const SPACE = /\s/;
const IGNORED = /[\u00ad\u200b-\u200f\u2060\ufeff]/; // soft hyphens, zero-width characters
const QUOTES = { "\u2018": "'", "\u2019": "'", "\u201c": '"', "\u201d": '"', "\u2010": "-", "\u2011": "-" };

function foldChar(ch, exact) {
  if (QUOTES[ch]) return QUOTES[ch];
  if (exact) return ch;
  if (ch < "\u0080") return ch.toLowerCase();
  return ch.toLowerCase().normalize("NFD").replace(/[\u0300-\u036f]/g, "").normalize("NFC");
}

// Returns the comparable form of a text, and for each of its characters the
// start and end of the original text that it came from.
function fold(raw, exact) {
  let text = "";
  let spaced = false; // the text so far ends in a space
  const from = [];
  const to = [];
  for (let i = 0; i < raw.length; ) {
    const ch = String.fromCodePoint(raw.codePointAt(i));
    const end = i + ch.length;
    if (SPACE.test(ch)) {
      if (spaced) to[to.length - 1] = end;
      else { text += " "; from.push(i); to.push(end); }
      spaced = true;
    } else if (!IGNORED.test(ch)) {
      const f = foldChar(ch, exact);
      for (let k = 0; k < f.length; k++) { from.push(i); to.push(end); }
      text += f;
      if (f) spaced = false;
      if (!f && to.length) to[to.length - 1] = end; // a loose accent belongs to the letter before it
    }
    i = end;
  }
  return { text, from, to };
}

const wordChar = (text, i) => i >= 0 && i < text.length && /[\p{L}\p{N}_]/u.test(charAt(text, i));

// The whole character at i, also when i points at the second half of it.
function charAt(text, i) {
  const c = text.charCodeAt(i);
  if (c >= 0xdc00 && c <= 0xdfff && i > 0) return text.slice(i - 1, i + 1);
  return String.fromCodePoint(text.codePointAt(i));
}

// Turns each list that is on into a letter-by-letter tree of its keywords, so
// the time to search a page hardly grows with the number of keywords.
function compile(lists) {
  const out = [];
  for (const l of lists) {
    if (!l.on) continue;
    const tree = new Map();
    for (const w of l.words) {
      const t = fold(w, l.exact).text.trim();
      if (!t) continue;
      let at = tree;
      for (let i = 0; i < t.length; i++) {
        const c = t.charCodeAt(i);
        if (!at.has(c)) at.set(c, new Map());
        at = at.get(c);
      }
      at.word ??= w;
    }
    if (tree.size) out.push({ id: l.id, color: l.color, exact: l.exact, wholeWord: l.wholeWord, tree });
  }
  return out;
}

// Finds every match in one run of text.
function findAll(raw, compiled) {
  const hits = [];
  const folded = [null, null];
  for (const c of compiled) {
    const f = (folded[+c.exact] ||= fold(raw, c.exact));
    const { text } = f;
    for (let i = 0; i < text.length; ) {
      // Follow the tree as far as the text goes, and keep the longest keyword on the way.
      let end = 0;
      let word;
      let at = c.tree.get(text.charCodeAt(i));
      if (at && !(c.wholeWord && wordChar(text, i) && wordChar(text, i - 1))) {
        for (let k = i + 1; at; at = at.get(text.charCodeAt(k++))) {
          if (at.word === undefined) continue;
          if (c.wholeWord && wordChar(text, k - 1) && wordChar(text, k)) continue;
          end = k;
          word = at.word;
        }
      }
      if (!end) { i++; continue; }
      hits.push({ start: f.from[i], end: f.to[end - 1], list: c.id, color: c.color, word });
      i = end;
    }
  }
  return hits.sort((a, b) => a.start - b.start || a.end - b.end);
}

if (typeof module !== "undefined") module.exports = { cleanConfig, compile, findAll, fold, COLORS };

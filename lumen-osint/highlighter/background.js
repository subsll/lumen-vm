"use strict";
// Holds the settings, tells every page what to highlight, and adds up the
// matches of a page's frames for the badge and the popup.

let config = cleanConfig(null);
const tabs = new Map(); // tab id -> { url, frames: Map(frame id -> frame), at: frame id }
let nextRequest = 1;
const waiting = new Map();

const ready = browser.storage.local.get("config").then((s) => { config = cleanConfig(s.config); });

function save(change) {
  const next = structuredClone(config);
  change(next);
  config = cleanConfig(next);
  sendAll();
  return browser.storage.local.set({ config });
}

function hostOf(url) {
  try {
    const u = new URL(url);
    return u.host || u.protocol;
  } catch { return ""; }
}

const isPaused = (url) => config.paused.includes(hostOf(url));

function stateFor(tab) {
  const on = config.enabled && !isPaused(tab.url);
  return { type: "state", lists: on ? config.lists.filter((l) => l.on && l.words.length) : [] };
}

function sendAll() {
  for (const [id, tab] of tabs) {
    for (const f of tab.frames.values()) f.port.postMessage(stateFor(tab));
    changed(id);
  }
}

function summary(tabId) {
  const tab = tabs.get(tabId);
  const out = { reachable: !!tab, total: 0, capped: false, per: {} };
  for (const f of tab ? tab.frames.values() : []) {
    out.total += f.total;
    out.capped ||= f.capped;
    for (const [k, n] of Object.entries(f.per)) out.per[k] = (out.per[k] || 0) + n;
  }
  return out;
}

function changed(tabId) {
  const s = summary(tabId);
  const text = s.total ? (s.total > 999 ? "999+" : String(s.total)) : "";
  browser.browserAction.setBadgeText({ tabId, text }).catch(() => {});
  browser.runtime.sendMessage({ type: "changed", tabId }).catch(() => {}); // fails when no popup is open
}

browser.browserAction.setBadgeBackgroundColor({ color: "#ffe45c" });
browser.browserAction.setBadgeTextColor({ color: "#111" });

browser.runtime.onConnect.addListener(async (port) => {
  if (port.name !== "page" || !port.sender.tab) return;
  const tabId = port.sender.tab.id;
  const frameId = port.sender.frameId;
  const frame = { port, total: 0, capped: false, per: {} };
  let gone = false;
  port.onDisconnect.addListener(() => {
    gone = true;
    const tab = tabs.get(tabId);
    if (tab?.frames.get(frameId) !== frame) return; // a newer page already took its place
    tab.frames.delete(frameId);
    if (!tab.frames.size) tabs.delete(tabId);
    changed(tabId);
  });
  port.onMessage.addListener((m) => {
    if (m.type === "count") {
      Object.assign(frame, { total: m.total, capped: m.capped, per: m.per });
      changed(tabId);
    } else if (m.type === "jumped") {
      waiting.get(m.request)?.(m);
      waiting.delete(m.request);
    }
  });
  await ready;
  if (gone) return;
  if (!tabs.has(tabId)) tabs.set(tabId, { url: "", frames: new Map(), at: 0 });
  const tab = tabs.get(tabId);
  if (frameId === 0 || !tab.url) tab.url = port.sender.tab.url || port.sender.url;
  tab.frames.set(frameId, frame);
  port.postMessage(stateFor(tab));
});

function ask(frame, message) {
  return new Promise((resolve) => {
    const request = nextRequest++;
    waiting.set(request, resolve);
    setTimeout(() => { if (waiting.delete(request)) resolve({ ok: false }); }, 2000);
    frame.port.postMessage({ ...message, request });
  });
}

// Moves to the next or previous match, going on into the page's other frames
// and round to the start again. `only` limits it to one keyword.
async function jump(tabId, dir, only) {
  const tab = tabs.get(tabId);
  if (!tab) return null;
  const ids = [...tab.frames.keys()].sort((a, b) => a - b);
  const count = (f) => (only ? f.per[only] || 0 : f.total);
  let i = Math.max(0, ids.indexOf(tab.at));
  for (let step = 0; step <= ids.length; step++) {
    const frame = tab.frames.get(ids[i]);
    const r = frame && (await ask(frame, { type: "jump", dir, only, fresh: step > 0 }));
    if (r?.ok) {
      if (tab.at !== ids[i]) tab.frames.get(tab.at)?.port.postMessage({ type: "leave" });
      tab.at = ids[i];
      let before = 0;
      let total = 0;
      ids.forEach((id, k) => {
        const n = k === i ? r.total : count(tab.frames.get(id) || { total: 0, per: {} });
        if (k < i) before += n;
        total += n;
      });
      return { index: before + r.index + 1, total };
    }
    i = (i + dir + ids.length) % ids.length;
  }
  return null;
}

async function addWord(word, listId) {
  await ready;
  return save((c) => {
    const list = c.lists.find((l) => l.id === (listId || c.addTo)) || c.lists[0];
    list.words.push(word);
    list.on = true;
    c.addTo = list.id;
  });
}

// Requests from the popup and the settings page.
browser.runtime.onMessage.addListener(async (m, sender) => {
  if (!sender.url?.startsWith(browser.runtime.getURL(""))) return;
  await ready;
  switch (m.type) {
    case "get": {
      const tab = tabs.get(m.tabId);
      for (const f of m.recount && tab ? tab.frames.values() : []) f.port.postMessage({ type: "recount" });
      return { config, page: summary(m.tabId), host: tab ? hostOf(tab.url) : "", paused: !!tab && isPaused(tab.url) };
    }
    case "jump": return jump(m.tabId, m.dir, m.only);
    case "add": return addWord(m.word, m.list);
    case "remove":
      return save((c) => {
        const l = c.lists.find((x) => x.id === m.list);
        if (l) l.words = l.words.filter((w) => w !== m.word);
      });
    case "enable": return save((c) => { c.enabled = m.on; });
    case "pause":
      return save((c) => {
        c.paused = c.paused.filter((h) => h !== m.host);
        if (m.on) c.paused.push(m.host);
      });
    case "list": // change some fields of one list
      return save((c) => {
        const l = c.lists.find((x) => x.id === m.list);
        if (l) Object.assign(l, m.set, { id: l.id });
      });
    case "newList": return save((c) => { c.lists.push(newList(m.name, m.color)); });
    case "deleteList": return save((c) => { c.lists = c.lists.filter((l) => l.id !== m.list); });
    case "replace": return save((c) => { Object.assign(c, m.config); });
  }
});

browser.commands.onCommand.addListener(async (name) => {
  await ready;
  if (name === "toggle") return save((c) => { c.enabled = !c.enabled; });
  const [tab] = await browser.tabs.query({ active: true, currentWindow: true });
  if (tab) return jump(tab.id, name === "next" ? 1 : -1);
});

browser.menus.create({ id: "add", title: "Highlight \u201c%s\u201d on every page", contexts: ["selection"] });
browser.menus.onClicked.addListener((info) => {
  const word = (info.selectionText || "").replace(/\s+/g, " ").trim();
  if (word) addWord(word.slice(0, MAX_KEYWORD));
});

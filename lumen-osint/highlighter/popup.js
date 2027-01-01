"use strict";
const $ = (id) => document.getElementById(id);
const send = (m) => browser.runtime.sendMessage(m);
let tabId = null;
let state = null;
let place = null; // { index, total } after a jump

function el(tag, props, ...children) {
  const e = Object.assign(document.createElement(tag), props);
  e.append(...children);
  return e;
}

async function refresh(recount) {
  state = await send({ type: "get", tabId, recount });
  draw();
}

async function change(message) {
  place = null;
  await send(message);
  await refresh();
}

function draw() {
  const { config, page, host, paused } = state;
  $("enabled").checked = config.enabled;
  $("pauseRow").hidden = !page.reachable;
  $("pause").checked = paused;
  $("pauseText").textContent = `Pause on ${host}`;

  const n = page.total;
  $("count").textContent =
    !page.reachable ? "This page can\u2019t be highlighted"
    : !config.enabled ? "Highlighting is off"
    : paused ? "Paused on this site"
    : place ? `Match ${place.index} of ${place.total}`
    : page.capped ? `${n}+ matches on this page`
    : `${n || "No"} ${n === 1 ? "match" : "matches"} on this page`;
  $("prev").disabled = $("next").disabled = !n;

  const chosen = $("to").value || config.addTo;
  $("to").replaceChildren(...config.lists.map((l) => el("option", { value: l.id, textContent: l.name })));
  $("to").value = config.lists.some((l) => l.id === chosen) ? chosen : config.addTo;
  $("to").hidden = config.lists.length < 2;

  $("lists").replaceChildren(...config.lists.map(drawList));
}

function drawList(l) {
  const on = el("input", { type: "checkbox", checked: l.on });
  on.setAttribute("aria-label", `Highlight ${l.name}`);
  on.addEventListener("change", () => change({ type: "list", list: l.id, set: { on: on.checked } }));
  const words = l.words.map((w) => {
    const key = l.id + "\n" + w;
    const n = state.page.per[key] || 0;
    const go = el("button", { className: "go", disabled: !n, title: n ? `Jump to \u201c${w}\u201d` : w }, w);
    if (n) go.append(el("b", { textContent: n }));
    go.addEventListener("click", () => jump(1, key));
    const x = el("button", { className: "x", textContent: "\u00d7", title: "Remove" });
    x.setAttribute("aria-label", `Remove ${w}`);
    x.addEventListener("click", () => change({ type: "remove", list: l.id, word: w }));
    return el("span", { className: "word" }, go, x);
  });
  return el("div", { className: l.on ? "list" : "list off" },
    el("div", { className: "row" },
      el("span", { className: `dot ${l.color}` }),
      el("span", { className: "name grow", textContent: l.name }),
      on),
    el("div", { className: "words" }, ...(words.length ? words : [el("span", { className: "soft", textContent: "No keywords yet" })])));
}

async function jump(dir, only) {
  place = await send({ type: "jump", tabId, dir, only });
  draw();
}

$("prev").addEventListener("click", () => jump(-1));
$("next").addEventListener("click", () => jump(1));
$("enabled").addEventListener("change", (e) => change({ type: "enable", on: e.target.checked }));
$("pause").addEventListener("change", (e) => change({ type: "pause", host: state.host, on: e.target.checked }));
$("add").addEventListener("submit", (e) => {
  e.preventDefault();
  const word = $("word").value.trim();
  if (!word) return;
  $("word").value = "";
  change({ type: "add", word, list: $("to").value });
});
$("settings").addEventListener("click", () => { browser.runtime.openOptionsPage(); window.close(); });

browser.runtime.onMessage.addListener((m) => { if (m.type === "changed" && m.tabId === tabId) refresh(); });

(async () => {
  // ?tab=ID opens the popup as a normal page for that tab; the automated tests use it.
  const given = Number(new URLSearchParams(location.search).get("tab"));
  tabId = given || (await browser.tabs.query({ active: true, currentWindow: true }))[0].id;
  refresh(true);
})();

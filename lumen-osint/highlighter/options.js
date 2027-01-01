"use strict";
const $ = (id) => document.getElementById(id);
const send = (m) => browser.runtime.sendMessage(m);
let config = null;

function el(tag, props, ...children) {
  const e = Object.assign(document.createElement(tag), props);
  e.append(...children);
  return e;
}

async function load() {
  config = (await send({ type: "get" })).config;
  $("lists").replaceChildren(...config.lists.map(card));
  $("pausedPart").hidden = !config.paused.length;
  $("paused").replaceChildren(...config.paused.map((host) => {
    const b = el("button", { className: "link", textContent: "Resume" });
    b.setAttribute("aria-label", `Resume on ${host}`);
    b.addEventListener("click", async () => { await send({ type: "pause", host, on: false }); load(); });
    return el("div", { className: "row" }, el("span", { textContent: host }), b);
  }));
}

function card(l) {
  let timer = 0;
  let unsaved = {};
  const flush = () => {
    clearTimeout(timer);
    if (Object.keys(unsaved).length) send({ type: "list", list: l.id, set: unsaved });
    unsaved = {};
  };
  const save = (set, wait) => {
    Object.assign(unsaved, set);
    clearTimeout(timer);
    timer = setTimeout(flush, wait ? 400 : 0);
  };
  addEventListener("pagehide", flush);

  const dot = el("span", { className: `dot ${l.color}` });
  const name = el("input", { type: "text", value: l.name, maxLength: 60, className: "grow" });
  name.setAttribute("aria-label", "List name");
  name.addEventListener("input", () => save({ name: name.value }, true));

  const color = el("select", {}, ...COLORS.map((c) => el("option", { value: c, textContent: c[0].toUpperCase() + c.slice(1) })));
  color.value = l.color;
  color.setAttribute("aria-label", "Color");
  color.addEventListener("change", () => { dot.className = `dot ${color.value}`; save({ color: color.value }); });

  const words = el("textarea", { rows: 7, value: l.words.join("\n"), placeholder: "One keyword or phrase per line", spellcheck: false });
  words.setAttribute("aria-label", "Keywords, one per line");
  words.addEventListener("input", () => save({ words: words.value.split("\n") }, true));

  const check = (field, text) => {
    const box = el("input", { type: "checkbox", checked: l[field] });
    box.addEventListener("change", () => save({ [field]: box.checked }));
    return el("label", {}, box, text);
  };

  const del = el("button", { className: "link danger", textContent: "Delete list" });
  del.addEventListener("click", async () => {
    if (del.dataset.sure || !words.value.trim()) {
      unsaved = {};
      clearTimeout(timer);
      await send({ type: "deleteList", list: l.id });
      return load();
    }
    del.dataset.sure = "1";
    del.textContent = "Click again to delete";
    setTimeout(() => { delete del.dataset.sure; del.textContent = "Delete list"; }, 4000);
  });

  return el("section", { className: "card" },
    el("div", { className: "row" }, dot, name, color),
    words,
    el("div", { className: "row" },
      check("on", "Highlight this list"),
      check("wholeWord", "Whole words only"),
      check("exact", "Match case and accents"),
      el("span", { className: "grow" }),
      del));
}

$("newList").addEventListener("click", async () => {
  const used = config.lists.map((l) => l.color);
  const color = COLORS.find((c) => !used.includes(c)) || COLORS[config.lists.length % COLORS.length];
  await send({ type: "newList", name: `List ${config.lists.length + 1}`, color });
  await load();
  const last = $("lists").lastElementChild.querySelector("input");
  last.focus();
  last.select();
});

$("export").addEventListener("click", async () => {
  const { lists } = (await send({ type: "get" })).config;
  const blob = new Blob([JSON.stringify({ version: 1, lists }, null, 2) + "\n"], { type: "application/json" });
  const a = el("a", { href: URL.createObjectURL(blob), download: "highlighter-lists.json" });
  a.click();
  setTimeout(() => URL.revokeObjectURL(a.href), 60000);
});

$("import").addEventListener("click", () => $("file").click());
$("file").addEventListener("change", async () => {
  const [file] = $("file").files;
  $("file").value = "";
  if (!file) return;
  try {
    const data = JSON.parse(await file.text());
    if (!Array.isArray(data.lists) || !data.lists.length) throw new Error("no lists");
    await send({ type: "replace", config: { lists: data.lists } });
    await load();
    $("message").textContent = `Imported ${config.lists.length} ${config.lists.length === 1 ? "list" : "lists"}.`;
  } catch {
    $("message").textContent = "That file isn\u2019t a highlighter export, so nothing was changed.";
  }
});

// Pick up changes made in the popup, but never while someone is typing here.
addEventListener("focus", load);
load();

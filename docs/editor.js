// The tuning editor: scripts/config.lua and the tuning tables of data.lua as a form.
//
// The page carries a copy of each file from when the documentation was made, so it opens showing
// something. To save, open the real file from disk (Chrome and Edge can then write it in place;
// other browsers download the changed file). Only the characters of the numbers you change are
// rewritten: comments, layout and everything else stay exactly as they were.
"use strict";
(function () {
  const DATA = JSON.parse(document.getElementById("embedded").textContent);
  const $ = sel => document.querySelector(sel);
  const QUANTITY = /^\d+(\.\d+)?\s*[kMG]?[WJ]$/;

  function h(tag, attrs, ...kids) {
    const n = document.createElement(tag);
    for (const k in attrs || {}) {
      if (k === "class") n.className = attrs[k];
      else if (k.startsWith("on")) n.addEventListener(k.slice(2), attrs[k]);
      else if (attrs[k] !== undefined && attrs[k] !== false) n.setAttribute(k, attrs[k] === true ? "" : attrs[k]);
    }
    for (const kid of kids.flat(Infinity)) if (kid !== null && kid !== undefined && kid !== false) n.append(kid);
    return n;
  }

  // One of these for each file: what was loaded, where from, and the changes not yet saved.
  const files = DATA.files.map(f => ({path: f.path, base: f.path.split("/").pop(), profile: f.profile, src: f.text, origin: "copy", handle: null,
    edits: new Map(), parsed: null, error: null}));
  let cur = files[0];

  function reparse(file) {
    try { file.parsed = LuaEdit.parse(file.src); file.error = null; }
    catch (e) { file.parsed = {statements: [], functions: {}}; file.error = String(e.message || e); }
  }
  files.forEach(reparse);

  // ------------------------------------------------------------------------------- fields

  let timer = null;
  function touched() {
    clearTimeout(timer);
    timer = setTimeout(refresh, 120);
  }
  function setEdit(input, span, typed, original, path, ok) {
    const key = span.a + ":" + span.b;
    if (typed === original) cur.edits.delete(key);
    else cur.edits.set(key, {a: span.a, b: span.b, text: typed, old: original, path, ok});
    input.classList.toggle("changed", typed !== original);
    input.classList.toggle("invalid", !ok);
    input.title = ok ? (typed !== original ? `was ${original}` : "") : "not a number";
    touched();
  }
  function pending(span, original) {
    const e = cur.edits.get(span.a + ":" + span.b);
    return e ? e.text : original;
  }

  function numberField(node, path) {
    const input = h("input", {type: "text", class: "f num", inputmode: "decimal", spellcheck: "false", "aria-label": path, style: `width: calc(${Math.max(3, node.text.length + 1)}ch + 12px)`});
    input.value = pending(node, node.text);
    const check = () => setEdit(input, node, input.value.trim(), node.text, path, LuaEdit.readNumber(input.value) !== null);
    input.addEventListener("input", check);
    if (input.value !== node.text) { input.classList.add("changed"); input.classList.toggle("invalid", LuaEdit.readNumber(input.value) === null); }
    return input;
  }
  function boolField(node, path) {
    const input = h("input", {type: "checkbox", class: "f", "aria-label": path});
    const text = node.value ? "true" : "false";
    input.checked = pending(node, text) === "true";
    input.addEventListener("change", () => setEdit(input, node, input.checked ? "true" : "false", text, path, true));
    return input;
  }
  function quantityField(node, path) {      // "320kW": a string the game reads as a number
    const span = {a: node.a + 1, b: node.b - 1};
    const input = h("input", {type: "text", class: "f num", spellcheck: "false", "aria-label": path, style: `width: calc(${node.value.length + 1}ch + 12px)`});
    input.value = pending(span, node.value);
    input.addEventListener("input", () => setEdit(input, span, input.value.trim(), node.value, path, QUANTITY.test(input.value.trim())));
    if (input.value !== node.value) input.classList.add("changed");
    return input;
  }

  // ------------------------------------------------------------------------------- nodes

  const isScalar = n => ["num", "str", "bool", "name", "nil"].includes(n.k) || (n.k === "other" && n.text.length < 36);
  const isSmall = n => isScalar(n) || (n.k === "table" && n.fields.length <= 4 && n.fields.every(f => f.index !== undefined && isScalar(f.value)));
  const isFlat = n => (n.k === "table" && n.fields.length > 0 && n.fields.every(f => isSmall(f.value))) || (n.k === "call" && n.args.length > 0 && n.args.every(isSmall));
  function editable(n) {
    if (!n) return 0;
    if (n.k === "num" || n.k === "bool" || (n.k === "str" && QUANTITY.test(n.value))) return 1;
    if (n.k === "table") return n.fields.reduce((s, f) => s + editable(f.value), 0);
    if (n.k === "call") return n.args.reduce((s, x) => s + editable(x), 0);
    return 0;
  }
  const join = (path, f) => f.key !== undefined ? (/^[A-Za-z_]\w*$/.test(f.key) ? `${path}.${f.key}` : `${path}["${f.key}"]`) : `${path}[${f.index}]`;
  function label(key) {
    const nice = DATA.names[key];
    return nice ? h("span", {class: "lab"}, nice, h("small", {}, key)) : h("span", {class: "lab"}, String(key).replace(/_/g, " "));
  }

  function scalar(node, path) {
    switch (node.k) {
      case "num": return numberField(node, path);
      case "bool": return boolField(node, path);
      case "str": return QUANTITY.test(node.value) ? quantityField(node, path) : h("span", {class: "str"}, DATA.names[node.value] || node.value);
      case "nil": return h("span", {class: "ref"}, "nil");
      default: return h("code", {class: "ref"}, node.text);
    }
  }
  function small(node, path) {
    if (node.k !== "table") return scalar(node, path);
    return h("span", {class: "tuple"}, node.fields.map(f => scalar(f.value, join(path, f))));
  }

  function hintFor(path) {
    for (const hint of cur.profile.hints || []) if (new RegExp(hint.path).test(path)) return hint;
    return {};
  }

  function grid(rows, path) {       // rows: fields whose values are flat tables, calls or small tuples
    const hint = hintFor(path);
    const cols = [], seen = new Set();
    const cellsOf = f => {
      const v = f.value, out = {};
      if (v.k === "call") {
        const params = cur.parsed.functions[v.fn] || [];
        v.args.forEach((arg, i) => { out[params[i] || "#" + (i + 1)] = [arg, `${join(path, f)}.${params[i] || i + 1}`]; });
      } else if (v.k === "table") {
        for (const g of v.fields) out[g.key !== undefined ? g.key : "#" + g.index] = [g.value, join(join(path, f), g)];
      } else {
        out["#1"] = [v, join(path, f)];
      }
      return out;
    };
    const all = rows.map(f => [f, cellsOf(f)]);
    for (const [, cells] of all) for (const k in cells) if (!seen.has(k)) { seen.add(k); cols.push(k); }
    const keyed = rows.some(f => f.key !== undefined);
    const notes = rows.some(f => f.comment);
    const head = h("tr", {}, keyed ? h("th", {}, hint.row || "") : null,
      cols.map(c => h("th", {}, c.startsWith("#") ? ((hint.cols || [])[Number(c.slice(1)) - 1] || c.slice(1)) : c.replace(/_/g, " "))), notes ? h("th", {}, "") : null);
    const body = h("tbody");
    for (const [f, cells] of all) {
      if (f.doc) body.append(h("tr", {class: "group"}, h("td", {colspan: cols.length + (keyed ? 1 : 0) + (notes ? 1 : 0)}, f.doc)));
      body.append(h("tr", {}, keyed ? h("th", {scope: "row"}, label(f.key)) : null,
        cols.map(c => h("td", {}, cells[c] ? small(cells[c][0], cells[c][1]) : h("span", {class: "none"}, "–"))),
        notes ? h("td", {class: "why"}, f.comment || "") : null));
    }
    return h("div", {class: "table-scroll"}, h("table", {class: "grid"}, h("thead", {}, head), body));
  }

  function record(fields, path) {   // key, value, what it is for
    const wide = fields.length > 12 && !fields.some(f => f.comment);
    return h("div", {class: "record" + (wide ? " wide" : "")}, fields.map(f => {
      const id = join(path, f);
      return h("label", {class: "row"}, label(f.key !== undefined ? f.key : f.index), scalar(f.value, id), f.comment ? h("span", {class: "why"}, f.comment) : null);
    }));
  }

  function node(n, path) {
    if (isScalar(n)) return scalar(n, path);
    if (n.k === "call") {
      const names = n.args.filter(a => a.k === "name");
      const rest = n.args.filter(a => a.k !== "name");
      return h("div", {class: "call"},
        names.length ? h("p", {class: "why"}, `${n.fn}: takes everything in `, names.map((a, i) => [i ? ", " : "", h("code", {}, a.text)]), rest.length ? ", and adds:" : "") : null,
        rest.map((a, i) => node(a, `${path}(${i + 1})`)));
    }
    if (n.k !== "table") return code(n.a, n.b, path);
    const fields = n.fields;
    if (!fields.length) return h("code", {class: "ref"}, "{}");
    const plainOnes = fields.filter(f => isScalar(f.value));
    const complex = fields.filter(f => !isScalar(f.value));
    if (!complex.length) {
      if (fields.every(f => f.index !== undefined)) return h("span", {class: "tuple"}, fields.map(f => scalar(f.value, join(path, f))));
      return record(fields, path);
    }
    if (!plainOnes.length && complex.length >= 2 && complex.every(f => isFlat(f.value) || isSmall(f.value))) return grid(complex, path);
    const out = h("div", {class: "nest"});
    if (plainOnes.length) out.append(record(plainOnes, path));
    for (const f of complex) {
      if (!editable(f.value)) continue;
      const id = join(path, f);
      out.append(h("div", {class: "sub-block"}, h("h4", {}, f.key !== undefined ? label(f.key) : `#${f.index}`, f.comment || f.doc ? h("span", {class: "why"}, f.comment || f.doc) : null), node(f.value, id)));
    }
    return out;
  }

  function code(a, b, path) {       // source text, with each number in it as a field
    const pre = h("pre", {class: "code"});
    const {tokens} = LuaEdit.tokenize(cur.src.slice(a, b));
    let at = a;
    for (const t of tokens) {
      if (t.t !== "num") continue;
      pre.append(cur.src.slice(at, a + t.a));
      pre.append(numberField({a: a + t.a, b: a + t.b, text: t.s}, `${path} (line ${cur.src.slice(0, a + t.a).split("\n").length})`));
      at = a + t.b;
    }
    pre.append(cur.src.slice(at, b));
    return pre;
  }

  // ------------------------------------------------------------------------------- the form

  function shown(st) {
    const prof = cur.profile;
    const head = st.target || st.text;
    if (prof.only) return prof.only.some(rx => new RegExp(rx).test(head));
    if (st.kind === "assign") return editable(st.value) > 0;
    if (st.kind === "code") return (prof.code || []).some(rx => new RegExp(rx).test(st.text)) && st.nums.length > 0;
    return false;
  }

  function render() {
    const form = $("#form"), nav = $("#jump");
    form.textContent = "";
    nav.textContent = "";
    if (cur.error) {
      form.append(h("div", {class: "banner"}, h("b", {}, "This file can't be read as settings. "), cur.error));
      return;
    }
    const cards = [];
    let run = null;      // consecutive single values share a card
    const flush = () => { if (run) { cards.push(run); run = null; } };
    for (const st of cur.parsed.statements) {
      if (!shown(st)) continue;
      if (st.kind === "assign" && isScalar(st.value)) {
        if (!run || run.section !== st.section) { flush(); run = {section: st.section, title: st.target, items: []}; }
        run.items.push(st);
        if (run.items.length > 1) run.title = `${run.items[0].target} and ${run.items.length - 1} more`;
        continue;
      }
      flush();
      cards.push({section: st.section, title: st.target || st.text.split("\n")[0].slice(0, 48), st});
    }
    flush();
    let section = null;
    cards.forEach((card, i) => {
      const id = "c" + i;
      let body;
      if (card.items) {
        body = h("div", {class: "record"}, card.items.map(st => h("label", {class: "row"}, h("span", {class: "lab"}, h("code", {}, st.target)), scalar(st.value, st.target),
          h("span", {class: "why"}, st.comment || st.doc || ""))));
      } else if (card.st.kind === "assign") {
        body = node(card.st.value, card.st.target);
      } else {
        body = code(card.st.a, card.st.b, card.title);
      }
      const el = h("section", {class: "card stmt", id},
        h("h3", {}, card.items ? card.title : h("code", {}, card.title), card.st ? h("span", {class: "line"}, `line ${card.st.line}`) : null),
        card.st && card.st.doc ? h("p", {class: "why"}, card.st.doc) : null, body);
      form.append(el);
      if ((card.section || "General") !== section) {
        section = card.section || "General";
        nav.append(h("li", {class: "sec"}, section));
      }
      nav.append(h("li", {}, h("a", {href: "#" + id}, card.title)));
    });
    filter();
  }

  function filter() {
    const q = $("#find").value.trim().toLowerCase();
    for (const card of document.querySelectorAll("#form .stmt")) {
      if (!q) { card.hidden = false; for (const r of card.querySelectorAll(".row, tbody tr")) r.hidden = false; continue; }
      const rows = card.querySelectorAll(".row, tbody tr:not(.group)");
      const title = card.querySelector("h3").textContent.toLowerCase().includes(q);
      let any = title;
      for (const r of rows) {
        const hit = title || r.textContent.toLowerCase().includes(q);
        r.hidden = !hit;
        any = any || hit;
      }
      card.hidden = !any && !card.textContent.toLowerCase().includes(q);
    }
  }

  // ------------------------------------------------------------------------------- what the numbers do

  function env(text) {
    const out = {};
    try {
      for (const st of LuaEdit.parse(text).statements) if (st.kind === "assign") out[st.target] = LuaEdit.plain(st.value);
    } catch (e) { return null; }
    return out;
  }
  const money = v => "$" + (Math.abs(v) >= 100 || Number.isInteger(v) ? Math.round(v).toLocaleString("en-US") : v.toFixed(2));
  const time = t => t / 60 < 120 ? `${+(t / 60).toFixed(2)} s` : `${+(t / 3600).toFixed(2)} min`;

  function previews() {
    const box = $("#means");
    if (!cur.profile.previews) { box.hidden = true; return; }
    box.hidden = false;
    const ok = [...cur.edits.values()].every(e => e.ok);
    const C = ok ? env(LuaEdit.applyEdits(cur.src, [...cur.edits.values()])) : null;
    const out = $("#means-body");
    if (!C || C["C.ELASTICITY"] === undefined) { out.textContent = ok ? "" : "Fix the fields marked in red to see what the numbers do."; return; }
    const pick = $("#means-good");
    const goods = C["C.GOODS"] || {};
    if (!pick.options.length) for (const k in goods) pick.append(h("option", {value: k, selected: k === "coal"}, DATA.names[k] || k));
    const chart = $("#means-chart");
    priceChart(chart, {elasticity: C["C.ELASTICITY"], spread: C["C.SPREAD"], floor: C["C.PRICE_FLOOR"], ceiling: C["C.PRICE_CEILING"],
      cap: C["C.STOCK_CAP"], base: goods[pick.value] || 1, name: DATA.names[pick.value] || pick.value, width: 350});
    const W = C["C.WATER"] || {}, L = C["C.LOAN"] || {}, D = C["C.DEED"] || {}, DM = C["C.DEMURRAGE"] || {}, T = C["C.TOLL"] || {}, G = C["C.GROWTH"] || {};
    const engines = Object.entries(C["C.ENGINES"] || {}).map(([k, e]) => h("tr", {}, h("th", {scope: "row"}, DATA.names[k] || k),
      h("td", {class: "num"}, Math.round(e.tank / e.thirst).toLocaleString("en-US") + " km"), h("td", {class: "num"}, Math.round((e.tank + W.per_tender) / e.thirst).toLocaleString("en-US") + " km")));
    const facts = [
      ["A gold bar", money(C["C.GOLD_PEG"])],
      ["Town prices swing between", `${C["C.PRICE_FLOOR"]}× and ${C["C.PRICE_CEILING"]}× the usual price`],
      ["Tax on a $1,000 deed", `${money(1000 * D.tax_rate)} every ${time(D.tax_period)}: ${money(1000 * D.tax_rate * 216000 / D.tax_period)} an hour`],
      ["Interest on a $1,000 loan", `${money(1000 * L.rate)} every ${time(L.period)}: ${money(1000 * L.rate * 216000 / L.period)} an hour`],
      ["A company with no land can borrow", money(L.base_limit)],
      ["An engine, a tender and four cars left on a rival's line", `free for ${time(DM.grace)}, then ${money(DM.rate * 6 * 60)} a minute; towable after ${time(DM.tow)}`],
      [`San Francisco to New York (${Math.round(DATA.sf_ny_km).toLocaleString("en-US")} tiles) on someone else's track`, `${money(DATA.sf_ny_km * T.default)} at the default toll, ${money(DATA.sf_ny_km * T.cap)} at the cap`],
      ["Purses of a size 1 town, levels 2 up", Object.values(G.purse || {}).map(money).join(", ")],
      ["Growing a town to the top level takes", `${(G.minutes || []).reduce((s, x) => s + x, 0)} supplied minutes`],
      ["A water barrel", `${money(goods["gr-water-barrel"] || 0)} for ${W.barrel} km of water`],
    ];
    out.textContent = "";
    out.append(h("dl", {class: "figures"}, facts.map(([k, v]) => [h("dt", {}, k), h("dd", {}, v)])),
      h("h4", {}, "How far an engine goes on its water"),
      h("div", {class: "table-scroll"}, h("table", {}, h("thead", {}, h("tr", {}, h("th", {}, "Engine"), h("th", {class: "num"}, "Alone"), h("th", {class: "num"}, "With a tender"))), h("tbody", {}, engines))));
  }

  // ------------------------------------------------------------------------------- changes, saving

  function refresh() {
    const edits = [...cur.edits.values()].sort((x, y) => x.a - y.a);
    const bad = edits.filter(e => !e.ok).length;
    $("#count").textContent = edits.length ? `${edits.length} change${edits.length > 1 ? "s" : ""} not saved` + (bad ? `, ${bad} not a number` : "") : "No changes";
    $("#save").disabled = !edits.length || bad > 0 || !cur.handle;
    $("#download").disabled = !edits.length || bad > 0;
    $("#revert").disabled = !edits.length;
    const list = $("#changes");
    list.textContent = "";
    for (const e of edits) list.append(h("li", {class: e.ok ? "" : "bad"}, h("code", {}, e.path), ` ${e.old} → ${e.text}`));
    $("#changes-box").hidden = !edits.length;
    for (const tab of document.querySelectorAll("#tabs button")) {
      const f = files.find(x => x.path === tab.dataset.path);
      tab.setAttribute("aria-pressed", f === cur);
      tab.textContent = f.path + (f.edits.size ? ` (${f.edits.size})` : "");
    }
    const origin = $("#origin");
    origin.textContent = cur.origin === "disk" ? `Editing ${cur.base} on disk.` + (cur.handle ? " Save writes it in place." : " This browser can't write files: Download gives you the changed file to put in its place.")
      : DATA.public ? `Showing ${cur.path} as it is in version ${DATA.version}. Changes here stay on this page until you download the file, or open your own copy from disk and save.`
      : `Showing the copy of ${cur.path} from when these pages were made (version ${DATA.version}). Open the file from disk to save changes to it.`;
    origin.className = "origin " + cur.origin;
    previews();
  }

  function say(text, kind) {
    const el = $("#message");
    el.textContent = text;
    el.className = "banner " + (kind || "");
    el.hidden = !text;
  }

  function loaded(text, name, handle) {
    const file = files.find(f => f.base === name);
    if (!file) { say(`This page edits ${files.map(f => f.path).join(" and ")}. ${name} is not one of them.`); return; }
    const kept = text === file.src;
    const lost = kept ? 0 : file.edits.size;
    file.src = text;
    file.origin = "disk";
    file.handle = handle || null;
    if (!kept) file.edits.clear();
    reparse(file);
    cur = file;
    render();
    refresh();
    say(kept ? `Opened ${name}. It is the same as the copy shown, so your changes are kept.` : `Opened ${name}. It differs from the copy these pages were made from` +
      (lost ? `, so ${lost} unsaved change${lost > 1 ? "s were" : " was"} dropped.` : DATA.public ? ". The form now shows the file on disk." : ". The form now shows the file on disk; run python3 tools/make_docs.py to bring the pages up to date."), "ok");
  }

  async function open() {
    if (window.showOpenFilePicker) {
      let handle;
      try {
        [handle] = await window.showOpenFilePicker({types: [{description: "Lua settings", accept: {"text/plain": [".lua"]}}]});
      } catch (e) { return; }
      loaded(await (await handle.getFile()).text(), handle.name, handle);
    } else {
      $("#picker").click();
    }
  }

  function changedText() {
    const text = LuaEdit.applyEdits(cur.src, [...cur.edits.values()]);
    const before = cur.parsed.statements.length;
    const after = LuaEdit.parse(text).statements.length;     // throws if the result no longer reads as Lua
    if (after !== before) throw new Error("the change would alter the shape of the file");
    return text;
  }
  // What to do with a changed file. The public pages (site/) are read by players, who have the mod but not its tests.
  const TAKES = " A running Factorio picks up scripts/config.lua when a game is loaded; data.lua needs a restart.";
  const NEXT = DATA.public ? TAKES + " In multiplayer every player needs the same files." : " Now run tests/core/run.sh 7000 and python3 tools/make_docs.py." + TAKES;

  async function save() {
    let text;
    try { text = changedText(); } catch (e) { say("Not saved: " + e.message); return; }
    try {
      const onDisk = await (await cur.handle.getFile()).text();
      if (onDisk !== cur.src) { say(`Not saved: ${cur.base} has changed on disk since it was opened. Open it again; your changes here will be dropped.`); return; }
      const w = await cur.handle.createWritable();
      await w.write(text);
      await w.close();
    } catch (e) { say("Not saved: " + (e.message || e)); return; }
    const n = cur.edits.size;
    cur.src = text;
    cur.edits.clear();
    reparse(cur);
    render();
    refresh();
    say(`Saved ${n} change${n > 1 ? "s" : ""} to ${cur.base}.` + NEXT, "ok");
  }

  function download() {
    let text;
    try { text = changedText(); } catch (e) { say("Can't make the file: " + e.message); return; }
    const a = h("a", {href: URL.createObjectURL(new Blob([text], {type: "text/plain"})), download: cur.base});
    document.body.append(a);
    a.click();
    a.remove();
    say(`Downloaded ${cur.base} with ${cur.edits.size} change${cur.edits.size > 1 ? "s" : ""}. Put it in place of ${cur.path}.` + NEXT, "ok");
  }

  // ------------------------------------------------------------------------------- start

  const tabs = $("#tabs");
  for (const f of files) tabs.append(h("button", {type: "button", "data-path": f.path, onclick: () => { cur = f; say(""); $("#means-good").textContent = ""; render(); refresh(); }}, f.path));
  $("#open").addEventListener("click", open);
  $("#picker").addEventListener("change", async e => {
    const file = e.target.files[0];
    if (file) loaded(await file.text(), file.name, null);
    e.target.value = "";
  });
  $("#save").addEventListener("click", save);
  $("#download").addEventListener("click", download);
  $("#revert").addEventListener("click", () => { cur.edits.clear(); render(); refresh(); say(""); });
  $("#find").addEventListener("input", filter);
  $("#means-good").addEventListener("change", previews);
  window.addEventListener("beforeunload", e => { if (files.some(f => f.edits.size)) e.preventDefault(); });
  // config-editor.html#data.lua opens on that file.
  cur = files.find(f => location.hash.slice(1) === f.base) || cur;
  render();
  refresh();

  // Opened as config-editor.html#selftest the page checks itself and writes the result into the
  // page, for tools/make_docs.py to read with a headless browser.
  async function selftest() {
    const lines = [];
    let pass = true;
    const check = (name, ok, detail) => { lines.push(`${ok ? "PASS" : "FAIL"} ${name}${detail ? " " + detail : ""}`); pass = pass && ok; };
    const type = (input, text) => { input.value = text; input.dispatchEvent(new Event("input")); };
    for (const f of files) {
      cur = f;
      render();
      const fields = document.querySelectorAll("#form input.f");
      check(`${f.path}: reads as settings`, !f.error, f.error || `${f.parsed.statements.length} statements, ${fields.length} fields`);
      check(`${f.path}: unchanged when nothing is edited`, LuaEdit.applyEdits(f.src, []) === f.src);
      const first = document.querySelector("#form input.f.num");
      const was = first.value;
      type(first, "12345");
      const edit = [...f.edits.values()][0];
      const text = LuaEdit.applyEdits(f.src, [edit]);
      check(`${f.path}: an edit rewrites only its own number`, text.length === f.src.length - was.length + 5 && text.slice(0, edit.a) === f.src.slice(0, edit.a)
        && text.slice(edit.a + 5) === f.src.slice(edit.b) && LuaEdit.parse(text).statements.length === f.parsed.statements.length);
      type(first, "12 +");
      check(`${f.path}: a field that is not a number is refused`, [...f.edits.values()][0].ok === false);
      f.edits.clear();
    }
    cur = files[0];
    render();
    refresh();
    check("the price chart draws", document.querySelectorAll("#means-chart path.line").length === 2);
    lines.push(`NOTE this browser ${window.showOpenFilePicker ? "can" : "cannot"} write files in place`);
    // Saving, tried on a file in the browser's own private storage: it has the same interface
    // as a file the user picks from disk.
    try {
      const dir = await navigator.storage.getDirectory();
      const handle = await dir.getFileHandle(files[0].base, {create: true});
      const put = async text => { const w = await handle.createWritable(); await w.write(text); await w.close(); };
      const original = DATA.files[0].text;
      await put(original);
      loaded(original, files[0].base, handle);
      const peg = [...document.querySelectorAll("#form .row")].find(r => r.textContent.includes("C.GOLD_PEG")).querySelector("input");
      type(peg, "55");
      await save();
      const saved = await (await handle.getFile()).text();
      check("Save writes the file in place, changing only the edited number", saved === original.replace(/C\.GOLD_PEG = \d+/, "C.GOLD_PEG = 55") && saved !== original && cur.edits.size === 0);
      await put(saved + "\n-- changed by someone else\n");
      type([...document.querySelectorAll("#form .row")].find(r => r.textContent.includes("C.GOLD_PEG")).querySelector("input"), "60");
      await save();
      check("Save refuses when the file has changed on disk meanwhile", (await (await handle.getFile()).text()).endsWith("someone else\n") && cur.edits.size === 1);
      await dir.removeEntry(files[0].base);
    } catch (e) {
      lines.push("NOTE saving could not be tried here: " + (e.message || e));
    }
    document.body.append(h("pre", {id: "selftest", "data-result": pass ? "pass" : "fail"}, lines.join("\n")));
    return lines;
  }
  if (location.hash === "#selftest") {
    // make_docs.py serves the page itself for this and waits to be told how it went.
    const report = lines => { if (location.protocol !== "file:") fetch("selftest-result", {method: "POST", body: lines.join("\n")}); };
    selftest().then(report, e => report(["FAIL the tuning editor's self-test stopped: " + (e.message || e)]));
  }
})();

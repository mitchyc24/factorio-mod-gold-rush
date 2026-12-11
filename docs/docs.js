// Shared by every page of the Gold Rush documentation: sortable and searchable tables, the map's
// filters, and the price curve. Copied into docs/ by tools/make_docs.py.
"use strict";

// Tables ---------------------------------------------------------------------------------------
// <table class="sortable">: click a heading to sort by it. A cell may carry data-v, the value to
// sort by, where its text is not the value (money, lists).
function cellValue(td) {
  const v = td.dataset.v !== undefined ? td.dataset.v : td.textContent.trim();
  const n = parseFloat(v.replace(/[$,×]/g, ""));
  return v !== "" && !isNaN(n) && /^[-$\d.,×\s]+[a-z%/ ]*$/i.test(v) ? n : v.toLowerCase();
}
for (const table of document.querySelectorAll("table.sortable")) {
  const heads = table.tHead.rows[0].cells;
  for (let i = 0; i < heads.length; i++) {
    heads[i].tabIndex = 0;
    const sort = () => {
      const down = heads[i].getAttribute("aria-sort") === "ascending";
      for (const h of heads) h.removeAttribute("aria-sort");
      heads[i].setAttribute("aria-sort", down ? "descending" : "ascending");
      const body = table.tBodies[0];
      const rows = [...body.rows].map(r => [cellValue(r.cells[i]), r]);
      rows.sort((a, b) => (typeof a[0] === typeof b[0] ? (a[0] < b[0] ? -1 : a[0] > b[0] ? 1 : 0) : typeof a[0] === "number" ? -1 : 1) * (down ? -1 : 1));
      for (const [, r] of rows) body.appendChild(r);
    };
    heads[i].addEventListener("click", sort);
    heads[i].addEventListener("keydown", e => { if (e.key === "Enter" || e.key === " ") { e.preventDefault(); sort(); } });
  }
}
// <input type="search" data-filter="#table">: show only the rows that contain what is typed.
// <select data-filter="#table" data-col="kind">: show only rows whose data-kind is the choice.
function applyFilters(table) {
  const controls = document.querySelectorAll(`[data-filter="#${table.id}"]`);
  let shown = 0;
  for (const row of table.tBodies[0].rows) {
    let ok = true;
    for (const c of controls) {
      if (c.type === "search") ok = ok && row.textContent.toLowerCase().includes(c.value.trim().toLowerCase());
      else if (c.value) ok = ok && row.dataset[c.dataset.col] === c.value;
    }
    row.hidden = !ok;
    if (ok) shown++;
  }
  const count = document.querySelector(`[data-count="#${table.id}"]`);
  if (count) count.textContent = shown + " of " + table.tBodies[0].rows.length;
}
for (const c of document.querySelectorAll("[data-filter]")) {
  const table = document.querySelector(c.dataset.filter);
  c.addEventListener("input", () => applyFilters(table));
  applyFilters(table);
}

// The map: tick boxes that show and hide kinds of marker.
for (const box of document.querySelectorAll("[data-layer]")) {
  box.addEventListener("change", () => {
    for (const g of document.querySelectorAll(`svg [data-kind="${box.dataset.layer}"]`)) g.style.display = box.checked ? "" : "none";
  });
}

// The price curve -------------------------------------------------------------------------------
// What a town charges and pays for a good as its stock rises and falls. The same rule as
// mid_at(), E.ask() and E.bid() in scripts/economy.lua.
//   priceChart(element, {elasticity, spread, floor, ceiling, cap, base, name})
function townPrices(p, stockShare) {
  const s = Math.max(stockShare, 0.05);
  const mid = Math.min(p.ceiling, Math.max(p.floor, Math.pow(1 / s, p.elasticity))) * p.base;
  return [mid * (1 + p.spread / 2), mid * (1 - p.spread / 2)];
}
function priceChart(el, p) {
  const NS = "http://www.w3.org/2000/svg";
  // p.width narrows the drawing for a side panel, so that its lettering is not scaled down.
  const W = p.width || 680, H = W < 500 ? 250 : 300, L = 52, R = 112, T = 12, B = 34;
  const money = v => "$" + (v >= 100 ? v.toFixed(0) : v.toFixed(2));
  const make = (tag, attrs, text) => {
    const n = document.createElementNS(NS, tag);
    for (const k in attrs) n.setAttribute(k, attrs[k]);
    if (text !== undefined) n.textContent = text;
    return n;
  };
  // The y axis runs to a round figure above the dearest price, in four even steps.
  const top = p.ceiling * p.base * (1 + p.spread / 2);
  const rough = top / 4, mag = Math.pow(10, Math.floor(Math.log10(rough)));
  const step = [1, 1.5, 2, 2.5, 3, 4, 5, 7.5, 10].map(k => k * mag).find(k => k >= rough);
  const xmax = p.cap, ymax = step * 4 * 1.06;
  const X = s => L + (W - L - R) * s / xmax, Y = v => H - B - (H - T - B) * v / ymax;
  const pts = [];
  for (let i = 0; i <= 200; i++) pts.push(xmax * i / 200);
  el.textContent = "";
  const h = document.createElement("h3");
  h.textContent = `${p.name}: price against stock`;
  const sub = document.createElement("span");
  sub.className = "sub";
  sub.textContent = `Usual price ${money(p.base)}. Stock is shown as a share of what the town wants to hold.`;
  const key = document.createElement("ul");
  key.className = "key";
  for (const [cls, label] of [["s1", "Town charges"], ["s2", "Town pays"]]) {
    const li = document.createElement("li"), i = document.createElement("i");
    i.style.borderColor = `var(--series-${cls[1]})`;
    li.append(i, label);
    key.append(li);
  }
  const svg = make("svg", {viewBox: `0 0 ${W} ${H}`, role: "img", "aria-label": `Line chart of what a town charges and pays for ${p.name} as its stock changes. Values are in the table below.`});
  const ticks = 4;
  for (let i = 0; i <= ticks; i++) {
    const v = ymax / 1.06 * i / ticks;
    svg.append(make("line", {class: "grid", x1: L, x2: W - R, y1: Y(v), y2: Y(v)}));
    svg.append(make("text", {x: L - 8, y: Y(v) + 4, "text-anchor": "end"}, money(v)));
  }
  for (let s = 0; s <= xmax + 1e-9; s += W < 500 ? 0.5 : 0.25) {
    svg.append(make("text", {x: X(s), y: H - B + 16, "text-anchor": "middle"}, Math.round(s * 100) + "%"));
  }
  svg.append(make("text", {x: (L + W - R) / 2, y: H - 2, "text-anchor": "middle"}, "stock, as a share of the town's target"));
  svg.append(make("line", {class: "axis", x1: X(1), x2: X(1), y1: T, y2: H - B}));
  svg.append(make("text", {x: X(1) + 5, y: T + 10}, "target"));
  const series = [0, 1].map(k => pts.map(s => [X(s), Y(townPrices(p, s)[k])]));
  series.forEach((line, k) => {
    svg.append(make("path", {class: `line s${k + 1}`, d: "M" + line.map(q => q[0].toFixed(1) + " " + q[1].toFixed(1)).join("L")}));
  });
  // The two lines end close together, so their labels are set apart by a fixed step.
  const end = townPrices(p, xmax);
  svg.append(make("text", {class: "direct", x: W - R + 8, y: Y(end[0]) - 6}, "charges " + money(end[0])));
  svg.append(make("text", {class: "direct", x: W - R + 8, y: Y(end[1]) + 14}, "pays " + money(end[1])));
  const cross = make("line", {class: "cross", y1: T, y2: H - B, visibility: "hidden"});
  svg.append(cross);
  const tip = document.createElement("div");
  tip.className = "tip";
  const move = e => {
    const box = svg.getBoundingClientRect();
    const s = Math.min(xmax, Math.max(0, ((e.clientX - box.left) / box.width * W - L) / (W - L - R) * xmax));
    const [ask, bid] = townPrices(p, s);
    cross.setAttribute("x1", X(s));
    cross.setAttribute("x2", X(s));
    cross.setAttribute("visibility", "visible");
    tip.textContent = "";
    const head = document.createElement("div");
    head.textContent = `stock at ${Math.round(s * 100)}% of target`;
    tip.append(head);
    for (const [k, label, v] of [[1, "charges", ask], [2, "pays", bid]]) {
      const row = document.createElement("div"), i = document.createElement("i"), b = document.createElement("b");
      i.style.borderColor = `var(--series-${k})`;
      b.textContent = money(v);
      row.append(i, b, " " + label);
      tip.append(row);
    }
    tip.style.display = "block";
    const left = (X(s) / W) * box.width + svg.offsetLeft;
    tip.style.left = Math.min(left + 12, el.clientWidth - tip.offsetWidth - 6) + "px";
    tip.style.top = svg.offsetTop + 14 + "px";
  };
  svg.addEventListener("pointermove", move);
  svg.addEventListener("pointerleave", () => { tip.style.display = "none"; cross.setAttribute("visibility", "hidden"); });
  const details = document.createElement("details"), summary = document.createElement("summary");
  summary.textContent = "The same figures as a table";
  const table = document.createElement("table");
  table.innerHTML = "<thead><tr><th class=num>Stock</th><th class=num>Town charges</th><th class=num>Town pays</th></tr></thead>";
  const body = table.createTBody();
  for (const s of [0, 0.05, 0.1, 0.25, 0.5, 0.75, 1, 1.25, 1.5, 2].filter(s => s <= xmax + 1e-9)) {
    const row = body.insertRow(), [ask, bid] = townPrices(p, s);
    for (const v of [Math.round(s * 100) + "%", money(ask), money(bid)]) {
      const td = row.insertCell();
      td.className = "num";
      td.textContent = v;
    }
  }
  details.append(summary, table);
  el.append(h, sub, key, svg, tip, details);
}
for (const el of document.querySelectorAll("[data-price-chart]")) {
  const goods = JSON.parse(el.dataset.priceChart);
  const pick = document.querySelector(el.dataset.pick);
  const draw = () => priceChart(el, Object.assign({}, goods.rule, goods.goods[pick ? pick.value : Object.keys(goods.goods)[0]]));
  if (pick) pick.addEventListener("change", draw);
  draw();
}

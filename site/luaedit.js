// Reads a Lua file of settings well enough to find every number in it, say what it belongs to
// (C.STATION.idle, the price of the third parcel) and put a new number in exactly the same place,
// leaving every other character of the file as it was. Used by the tuning editor in the browser;
// also runs under node for tests (node tools/docs/static/luaedit.js file.lua).
//
// It understands assignments, table constructors, calls and arithmetic on numbers. Anything else
// (loops, function bodies) is kept as a block of code whose number literals can still be edited.
(function (root) {
  "use strict";
  const KEYWORDS = new Set(["and", "break", "do", "else", "elseif", "end", "false", "for", "function", "goto", "if", "in", "local",
    "nil", "not", "or", "repeat", "return", "then", "true", "until", "while"]);
  const OPS = ["...", "..", "==", "~=", "<=", ">=", "::", "//", "<<", ">>"];

  function tokenize(src) {
    const tokens = [], comments = [];
    let i = 0, line = 1;
    const n = src.length;
    const longBracket = at => {          // [[ or [==[ at `at`: returns the level, or -1
      if (src[at] !== "[") return -1;
      let j = at + 1;
      while (src[j] === "=") j++;
      return src[j] === "[" ? j - at - 1 : -1;
    };
    const readLong = (at, level) => {    // returns the index just past the closing bracket
      const close = "]" + "=".repeat(level) + "]";
      const end = src.indexOf(close, at);
      return end < 0 ? n : end + close.length;
    };
    while (i < n) {
      const c = src[i];
      if (c === "\n") { line++; i++; continue; }
      if (c === " " || c === "\t" || c === "\r") { i++; continue; }
      const a = i;
      if (c === "-" && src[i + 1] === "-") {
        const level = longBracket(i + 2);
        if (level >= 0) i = readLong(i + 2, level);
        else { while (i < n && src[i] !== "\n") i++; }
        const text = src.slice(a, i);
        const lineStart = src.lastIndexOf("\n", a - 1) + 1;
        comments.push({a, b: i, line, own: /^\s*$/.test(src.slice(lineStart, a)), text: text.replace(/^--+\s?/, "").trimEnd()});
        line += text.split("\n").length - 1;
        continue;
      }
      if (c === '"' || c === "'") {
        i++;
        while (i < n && src[i] !== c) { if (src[i] === "\\") i++; i++; }
        i++;
        tokens.push({t: "str", s: src.slice(a, i), a, b: i, line, value: src.slice(a + 1, i - 1)});
        continue;
      }
      if (c === "[" && longBracket(i) >= 0) {
        const level = longBracket(i);
        i = readLong(i, level);
        const s = src.slice(a, i);
        tokens.push({t: "str", s, a, b: i, line, value: s.slice(level + 2, -(level + 2))});
        line += s.split("\n").length - 1;
        continue;
      }
      let m = /^(?:0[xX][0-9a-fA-F]+|\d+\.?\d*(?:[eE][+-]?\d+)?|\.\d+(?:[eE][+-]?\d+)?)/.exec(src.slice(i, i + 40));
      if (m) {
        i += m[0].length;
        tokens.push({t: "num", s: m[0], a, b: i, line, value: Number(m[0])});
        continue;
      }
      m = /^[A-Za-z_][A-Za-z0-9_]*/.exec(src.slice(i, i + 80));
      if (m) {
        i += m[0].length;
        tokens.push({t: KEYWORDS.has(m[0]) ? "kw" : "name", s: m[0], a, b: i, line});
        continue;
      }
      const op = OPS.find(o => src.startsWith(o, i)) || c;
      i += op.length;
      tokens.push({t: "op", s: op, a, b: i, line});
    }
    return {tokens, comments};
  }

  const BIN = {"or": 1, "and": 2, "<": 3, ">": 3, "<=": 3, ">=": 3, "~=": 3, "==": 3, "..": 5, "+": 6, "-": 6, "*": 7, "/": 7, "%": 7, "^": 10};
  const ARITH = {
    "+": (x, y) => x + y, "-": (x, y) => x - y, "*": (x, y) => x * y, "/": (x, y) => x / y,
    "%": (x, y) => x - Math.floor(x / y) * y, "^": (x, y) => Math.pow(x, y),
  };

  function parse(src) {
    const {tokens, comments} = tokenize(src);
    let p = 0;
    const peek = (k = 0) => tokens[p + k];
    const next = () => tokens[p++];
    const is = (t, type, s) => t && t.t === type && (s === undefined || t.s === s);
    const expect = (type, s) => {
      const t = next();
      if (!is(t, type, s)) throw new Error(`line ${t ? t.line : "end"}: expected ${s || type}` + (t ? `, found ${t.s}` : ""));
      return t;
    };
    const text = (a, b) => src.slice(a, b);
    const numsIn = (a, b) => tokens.filter(t => t.t === "num" && t.a >= a && t.b <= b).map(t => ({k: "num", a: t.a, b: t.b, text: t.s, value: t.value}));
    const other = (a, b) => ({k: "other", a, b, text: text(a, b)});
    const num = (a, b, value) => ({k: "num", a, b, text: text(a, b), value});

    function skipBlock() {       // from a block's first keyword to its matching end
      let depth = 0, started = false;
      while (p < tokens.length) {
        const t = next();
        if (t.t === "kw") {
          if (t.s === "function" || t.s === "if" || t.s === "do" || t.s === "repeat") { depth++; started = true; }
          else if (t.s === "end") depth--;
          else if (t.s === "until") { depth--; if (depth === 0) expr(); }
        }
        if (started && depth === 0) return;
      }
    }

    function table() {
      const open = expect("op", "{");
      const fields = [];
      let index = 0, lastEnd = open.b;
      while (!is(peek(), "op", "}")) {
        const first = peek();
        if (!first) throw new Error("unfinished table");
        const field = {a: first.a};
        if (is(first, "op", "[")) {
          next();
          const k = expr();
          expect("op", "]");
          expect("op", "=");
          field.key = k.k === "str" || k.k === "num" ? String(k.value) : k.text;
          field.keyKind = k.k;
        } else if (is(first, "name") && is(peek(1), "op", "=")) {
          next(); next();
          field.key = first.s;
          field.keyKind = "name";
        } else {
          field.index = ++index;
        }
        field.value = expr();
        field.b = field.value.b;
        const line = tokens[p - 1].line;
        // Comments on lines of their own between the last field and this one head a group.
        const heads = comments.filter(c => c.own && c.a >= lastEnd && c.b <= field.a).map(c => c.text.replace(/\s*-{4,}\s*$/, ""));
        if (heads.length) field.doc = heads.join(" ");
        if (is(peek(), "op", ",") || is(peek(), "op", ";")) lastEnd = next().b; else lastEnd = field.b;
        const tail = comments.find(c => !c.own && c.line === line && c.a >= field.b && /^[\s,;]*$/.test(text(field.b, c.a)));
        if (tail) field.comment = tail.text;
        fields.push(field);
      }
      const close = next();
      return {k: "table", a: open.a, b: close.b, fields};
    }

    function args() {            // the arguments of a call, if one starts here
      const t = peek();
      if (is(t, "op", "(")) {
        next();
        const list = [];
        while (!is(peek(), "op", ")")) {
          list.push(expr());
          if (is(peek(), "op", ",")) next(); else break;
        }
        return {list, b: expect("op", ")").b};
      }
      if (is(t, "op", "{")) { const tb = table(); return {list: [tb], b: tb.b}; }
      if (is(t, "str")) { next(); return {list: [{k: "str", a: t.a, b: t.b, value: t.value}], b: t.b}; }
      return null;
    }

    function simple() {
      const t = peek();
      if (!t) throw new Error("unexpected end of file");
      if (t.t === "num") { next(); return num(t.a, t.b, t.value); }
      if (t.t === "str") { next(); return {k: "str", a: t.a, b: t.b, value: t.value}; }
      if (is(t, "kw", "true") || is(t, "kw", "false")) { next(); return {k: "bool", a: t.a, b: t.b, value: t.s === "true"}; }
      if (is(t, "kw", "nil")) { next(); return {k: "nil", a: t.a, b: t.b}; }
      if (is(t, "op", "...")) { next(); return other(t.a, t.b); }
      if (is(t, "op", "{")) return table();
      if (is(t, "kw", "function")) { skipBlock(); return other(t.a, tokens[p - 1].b); }
      let node;
      if (is(t, "op", "(")) {
        next();
        const inner = expr();
        const close = expect("op", ")");
        node = inner.k === "num" ? num(t.a, close.b, inner.value) : other(t.a, close.b);
      } else if (t.t === "name") {
        next();
        node = {k: "name", a: t.a, b: t.b, text: t.s};
      } else {
        throw new Error(`line ${t.line}: unexpected ${t.s}`);
      }
      for (;;) {
        const s = peek();
        if (is(s, "op", ".") && is(peek(1), "name")) { next(); const nm = next(); node = {k: "name", a: node.a, b: nm.b, text: text(node.a, nm.b)}; continue; }
        if (is(s, "op", "[")) { next(); expr(); const close = expect("op", "]"); node = {k: "name", a: node.a, b: close.b, text: text(node.a, close.b)}; continue; }
        if (is(s, "op", ":") && is(peek(1), "name")) {
          next(); const nm = next();
          const ar = args();
          if (!ar) throw new Error(`line ${nm.line}: expected arguments`);
          node = {k: "call", a: node.a, b: ar.b, fn: text(node.a, nm.b), args: ar.list};
          continue;
        }
        // A call's arguments begin on the same line as the function's name.
        if (s && s.line === tokens[p - 1].line) {
          const fn = text(node.a, node.b);
          const ar = (node.k === "name" || node.k === "call") ? args() : null;
          if (ar) { node = {k: "call", a: node.a, b: ar.b, fn, args: ar.list}; continue; }
        }
        return node;
      }
    }

    function expr(limit = 0) {
      const t = peek();
      let left;
      if (is(t, "op", "-") || is(t, "kw", "not") || is(t, "op", "#")) {
        next();
        const operand = expr(8);
        left = t.s === "-" && operand.k === "num" ? num(t.a, operand.b, -operand.value) : other(t.a, operand.b);
      } else {
        left = simple();
      }
      for (;;) {
        const op = peek();
        const prec = op && (op.t === "op" || op.t === "kw") ? BIN[op.s] : undefined;
        if (!prec || prec <= limit) return left;
        next();
        const right = expr(op.s === "^" || op.s === ".." ? prec - 1 : prec);
        left = left.k === "num" && right.k === "num" && ARITH[op.s] ? num(left.a, right.b, ARITH[op.s](left.value, right.value)) : other(left.a, right.b);
      }
    }

    const statements = [];
    const functions = {};
    function statement() {
      const t = peek();
      const a = t.a;
      const done = (st) => { st.a = a; st.b = tokens[p - 1].b; st.line = t.line; statements.push(st); };
      if (is(t, "op", ";")) { next(); return; }
      if (is(t, "kw", "local") && is(peek(1), "kw", "function") || is(t, "kw", "function")) {
        if (is(t, "kw", "local")) next();
        next();
        const from = peek().a;
        while (!is(peek(), "op", "(")) next();
        const name = text(from, tokens[p - 1].b);
        next();
        const params = [];
        while (!is(peek(), "op", ")")) { const q = next(); if (q.t === "name") params.push(q.s); }
        p -= 0;
        // Back to the keyword so that the body is skipped as one block.
        while (!is(tokens[p], "kw", "function")) p--;
        skipBlock();
        functions[name] = params;
        return done({kind: "func", name, params});
      }
      if (is(t, "kw", "local")) {
        next();
        const name = expect("name");
        if (is(peek(), "op", "=") && !is(peek(1), "kw", "function")) {
          next();
          const value = expr();
          if (!is(peek(), "op", ",")) return done({kind: "assign", target: name.s, local: true, value});
        }
        // several names, or no value: keep as code
        while (is(peek(), "op", ",")) { next(); next(); }
        if (is(peek(), "op", "=")) { next(); expr(); while (is(peek(), "op", ",")) { next(); expr(); } }
        return done({kind: "code"});
      }
      if (t.t === "kw" && ["for", "while", "if", "repeat", "do"].includes(t.s)) { skipBlock(); return done({kind: "code"}); }
      if (is(t, "kw", "return")) {
        next();
        const st = {kind: "return"};
        if (peek()) st.value = expr();
        return done(st);
      }
      if (is(t, "kw", "break") || is(t, "kw", "goto") || is(t, "op", "::")) { next(); return done({kind: "code"}); }
      const target = simple();
      if (is(peek(), "op", "=")) {
        next();
        const value = expr();
        return done({kind: "assign", target: text(target.a, target.b), local: false, value});
      }
      while (is(peek(), "op", ",")) { next(); expr(); }
      if (is(peek(), "op", "=")) { next(); expr(); while (is(peek(), "op", ",")) { next(); expr(); } }
      return done({kind: "code", call: target.k === "call" ? target : undefined});
    }
    while (p < tokens.length) statement();

    // What is written above each statement: the comment lines that sit directly on top of it,
    // and the heading ("-- Parcels -------") of the part of the file it is in.
    let section = "";
    let prevEnd = 0;
    for (const st of statements) {
      const above = comments.filter(c => c.own && c.a >= prevEnd && c.b <= st.a);
      const doc = [];
      let expectLine = st.line - 1;
      for (let i = above.length - 1; i >= 0; i--) {
        const c = above[i];
        const lines = c.text.split("\n").length;
        if (c.line + lines - 1 !== expectLine) break;
        doc.unshift(c);
        expectLine = c.line - 1;
      }
      for (const c of above) {
        const m = /^(.*?)\s*-{6,}\s*$/.exec(c.text);
        if (m && m[1]) section = m[1];
      }
      st.section = section;
      st.doc = doc.filter(c => !/-{6,}\s*$/.test(c.text)).map(c => c.text).join(" ");
      const lineEnd = src.indexOf("\n", st.b);
      const tail = comments.find(c => !c.own && c.a >= st.b && c.a < (lineEnd < 0 ? src.length : lineEnd));
      if (tail && st.kind === "assign" && st.value.k !== "table") st.comment = tail.text;
      st.text = text(st.a, st.b);
      if (st.kind !== "assign") st.nums = numsIn(st.a, st.b);
      prevEnd = st.b;
    }
    return {statements, functions, comments};
  }

  // A number typed into a field: digits and arithmetic, as Lua would read it. Returns the value,
  // or null if it is not a number.
  function readNumber(typed) {
    const s = String(typed).trim();
    if (!s || !/^[-+*/%^().\deExXa-fA-F\s]+$/.test(s)) return null;
    try {
      const r = parse("x = " + s);
      const st = r.statements;
      if (st.length !== 1 || st[0].kind !== "assign" || st[0].value.k !== "num" || st[0].b !== ("x = " + s).length) return null;
      return isFinite(st[0].value.value) ? st[0].value.value : null;
    } catch (e) {
      return null;
    }
  }

  // edits: [{a, b, text}] against src; they must not overlap.
  function applyEdits(src, edits) {
    let out = src;
    for (const e of [...edits].sort((x, y) => y.a - x.a)) out = out.slice(0, e.a) + e.text + out.slice(e.b);
    return out;
  }

  // The plain value of a node made only of literals: numbers, strings, true and false, tables.
  // A name or a call becomes {ref: "..."} or {call: "...", args: [...]}.
  function plain(node) {
    switch (node.k) {
      case "num": case "str": case "bool": return node.value;
      case "nil": return null;
      case "name": return {ref: node.text};
      case "call": return {call: node.fn, args: node.args.map(plain)};
      case "table": {
        if (node.fields.every(f => f.index !== undefined)) return node.fields.map(f => plain(f.value));
        const o = {};
        for (const f of node.fields) o[f.key !== undefined ? f.key : f.index] = plain(f.value);
        return o;
      }
      default: return {code: node.text};
    }
  }

  const api = {tokenize, parse, readNumber, applyEdits, plain};
  if (typeof module !== "undefined" && module.exports) {
    module.exports = api;
    if (require.main === module) {
      const fs = require("fs");
      const src = fs.readFileSync(process.argv[2], "utf8");
      const r = parse(src);
      const count = node => !node ? 0 : node.k === "num" || node.k === "bool" ? 1 : node.k === "table" ? node.fields.reduce((s, f) => s + count(f.value), 0)
        : node.k === "call" ? node.args.reduce((s, x) => s + count(x), 0) : 0;
      for (const st of r.statements) {
        const n = st.kind === "assign" ? count(st.value) : (st.nums || []).length;
        console.log(`${String(st.line).padStart(4)} ${st.kind.padEnd(6)} ${(st.target || st.name || st.text.split("\n")[0].slice(0, 40)).padEnd(28)} ${String(n).padStart(4)} editable  [${st.section}] ${st.doc.slice(0, 50)}`);
      }
    }
  } else {
    root.LuaEdit = api;
  }
})(typeof window !== "undefined" ? window : globalThis);

// formatted text box. Saved as plain text with [b] [i] [u] [c=#rrggbb] tags, never as HTML
const INK = '#14213a';
const COLOURS = [['Black', INK], ['Red', '#b3261e'], ['Blue', '#1d5fd0'], ['Green', '#18794e'], ['Orange', '#c2560c'], ['Purple', '#7b3fbf']];

function hex(c) {
  const m = /rgb\((\d+), *(\d+), *(\d+)/.exec(c || '');
  const h = m ? '#' + m.slice(1).map(n => Number(n).toString(16).padStart(2, '0')).join('') : String(c || '').toLowerCase();
  return /^#[0-9a-f]{6}$/.test(h) ? h : '';
}

function richBox(initial) {
  const box = el('div', null, 'rich');
  box.contentEditable = 'true';

  // reads the box into styled pieces; also works out where the cursor is in plain characters
  const read = () => {
    const sel = getSelection(), runs = [];
    let plain = '', from = null, to = null;
    const put = (t, s) => { if (t) { runs.push({ t, ...s }); plain += t; } };
    const mark = (node, offset, at) => {
      if (sel.anchorNode === node && sel.anchorOffset === offset) from = at;
      if (sel.focusNode === node && sel.focusOffset === offset) to = at;
    };
    const walk = (node, s) => {
      if (node.nodeType === 3) {
        if (sel.anchorNode === node) from = plain.length + sel.anchorOffset;
        if (sel.focusNode === node) to = plain.length + sel.focusOffset;
        return put(node.data, s);
      }
      if (node.nodeName === 'BR') { if (node.nextSibling) put('\n', s); return; }
      const n = { ...s };
      if (node !== box) {
        const st = node.style, tag = node.nodeName;
        if (tag === 'B' || tag === 'STRONG' || st.fontWeight === 'bold' || Number(st.fontWeight) >= 600) n.b = true;
        if (tag === 'I' || tag === 'EM' || st.fontStyle === 'italic') n.i = true;
        if (tag === 'U' || String(st.textDecoration).includes('underline')) n.u = true;
        const c = hex(st.color || node.getAttribute('color'));
        if (c) n.c = c === INK ? '' : c;
        if ((tag === 'DIV' || tag === 'P') && plain) put('\n', s);
      }
      node.childNodes.forEach((child, i) => { mark(node, i, plain.length); walk(child, n); });
      mark(node, node.childNodes.length, plain.length);
    };
    walk(box, {});
    return { runs, plain, from, to };
  };

  const write = () => {
    const merged = [];
    for (const r of read().runs) {
      const key = `${r.b ? 1 : 0}${r.i ? 1 : 0}${r.u ? 1 : 0}${r.c || ''}`, last = merged[merged.length - 1];
      if (last && last.key === key) last.t += r.t; else merged.push({ ...r, key });
    }
    return merged.map(r => {
      let t = r.t;
      for (const k of ['u', 'i', 'b']) if (r[k]) t = `[${k}]${t}[/${k}]`;
      return r.c ? `[c=${r.c}]${t}[/c]` : t;
    }).join('');
  };

  const render = markup => {
    const s = {}, out = [];
    String(markup).split(/(\[\/?[biu]\]|\[c=#[0-9a-f]{6}\]|\[\/c\])/).forEach((part, n) => {
      if (n % 2) {
        if (part.startsWith('[c=')) s.c = part.slice(3, -1);
        else if (part === '[/c]') s.c = '';
        else s[part[part.length - 2]] = part[1] !== '/';
        return;
      }
      if (!part) return;
      let node = document.createTextNode(part);
      for (const k of ['u', 'i', 'b']) if (s[k]) { const w = el(k); w.append(node); node = w; }
      if (s.c) { const w = el('font'); w.color = s.c; w.append(node); node = w; }
      out.push(node);
    });
    box.replaceChildren(...out);
  };

  // put the cursor back after someone else's typing redraws the box
  const place = (from, to) => {
    const at = n => {
      const nodes = document.createTreeWalker(box, NodeFilter.SHOW_TEXT);
      let t, last = null;
      while ((t = nodes.nextNode())) { last = t; if (n <= t.length) return [t, n]; n -= t.length; }
      return last ? [last, last.length] : [box, 0];
    };
    getSelection().setBaseAndExtent(...at(from), ...at(to));
  };

  Object.defineProperty(box, 'value', {
    get: write,
    set: v => {
      const old = read();
      render(v);
      if (document.activeElement !== box || old.from === null || old.to === null) return;
      const d = diffOf(old.plain, read().plain);
      const move = c => c <= d.s ? c : c >= d.e ? c + d.ins.length - (d.e - d.s) : d.s + d.ins.length;
      place(move(old.from), move(old.to));
    },
  });

  box.onkeydown = e => { if (e.key === 'Enter') { e.preventDefault(); document.execCommand('insertLineBreak'); } };
  box.onpaste = e => { e.preventDefault(); document.execCommand('insertText', false, e.clipboardData.getData('text/plain')); };
  box.ondrop = e => e.preventDefault();
  box.onbeforeinput = e => { if (e.inputType.startsWith('insert') && write().length >= 5990) e.preventDefault(); };
  render(initial);
  return box;
}

function toolbar(box, templates, onTemplate) {
  const bar = el('div', null, 'toolbar'), menu = el('div', null, 'picker');
  menu.hidden = true;
  const tool = (text, title, fn, cls) => {
    const b = btn(text, fn, cls); b.type = 'button'; b.title = title;
    b.onmousedown = e => e.preventDefault(); // keeps the highlighted text selected
    bar.append(b);
    return b;
  };
  const format = (cmd, value) => { box.focus(); document.execCommand('styleWithCSS', false, false); document.execCommand(cmd, false, value); };
  tool('+', 'Add template', () => { menu.hidden = !menu.hidden; }, 'primary');
  tool('B', 'Bold', () => format('bold'), 'tb');
  tool('I', 'Italic', () => format('italic'), 'ti');
  tool('U', 'Underline', () => format('underline'), 'tu');
  COLOURS.forEach(([name, c]) => { tool('', name, () => format('foreColor', c), 'swatch').style.background = c; });
  tool('Clear', 'Remove formatting', () => { format('removeFormat'); format('foreColor', INK); });
  templates.forEach(t => menu.append(btn(t.title, () => { menu.hidden = true; onTemplate(t); })));
  if (!templates.length) menu.append(el('small', 'No incident templates yet. Make one on the Templates page.'));
  return add(el('div'), bar, menu);
}

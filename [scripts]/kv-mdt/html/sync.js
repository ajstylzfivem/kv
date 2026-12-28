// shared typing: three-way merge so two people's edits are both kept
function diffOf(a, b) {
  let s = 0, t = 0;
  while (s < a.length && s < b.length && a[s] === b[s]) s++;
  while (t < a.length - s && t < b.length - s && a[a.length - 1 - t] === b[b.length - 1 - t]) t++;
  return { s, e: a.length - t, ins: b.slice(s, b.length - t) };
}
function merge(base, mine, theirs) {
  if (mine === base) return theirs;
  if (theirs === base || theirs === mine) return mine;
  const a = diffOf(base, theirs), b = diffOf(base, mine);
  const join = (x, y) => base.slice(0, x.s) + x.ins + base.slice(x.e, y.s) + y.ins + base.slice(y.e);
  if (a.e <= b.s) return join(a, b);
  if (b.e <= a.s) return join(b, a);
  return base.slice(0, Math.min(a.s, b.s)) + a.ins + b.ins + base.slice(Math.max(a.e, b.e));
}
// change a box's text without throwing the typing cursor around
function setValue(box, value) {
  if (box.value === value) return;
  if (box.isContentEditable) { box.value = value; return; } // keeps its own cursor
  if (document.activeElement !== box || box.selectionStart === null) { box.value = value; return; }
  const d = diffOf(box.value, value);
  const move = c => c <= d.s ? c : c >= d.e ? c + d.ins.length - (d.e - d.s) : d.s + d.ins.length;
  const from = move(box.selectionStart), to = move(box.selectionEnd), top = box.scrollTop;
  box.value = value;
  box.setSelectionRange(from, to);
  box.scrollTop = top;
}

// keeps one open incident in step with the database. Returns a sync() to force a save
function liveIncident(id, boxes, inc) {
  const text = ['title', 'location', 'body'];
  const base = {};
  for (const k in boxes) base[k] = String(inc[k] || '');
  let queue = Promise.resolve();
  const run = async () => {
    const res = await send('req', { action: 'incidentSync', args: { id } });
    if (!res || res.error) { if (res && boxes.body.isConnected) $('msg').textContent = res.error; return false; }
    const theirs = res.fields, next = {};
    for (const k in boxes) {
      const mine = boxes[k].value;
      next[k] = text.includes(k) ? merge(base[k], mine, theirs[k]) : (mine !== base[k] ? mine : theirs[k]);
    }
    if (!next.title) next.title = theirs.title; // never save a blank title while someone retypes it
    if (Object.keys(boxes).some(k => next[k] !== theirs[k])) {
      const w = await send('req', { action: 'incidentSync', args: { id, expect: theirs, next } });
      if (!w || w.error) { if (w && boxes.body.isConnected) $('msg').textContent = w.error; return false; }
      if (!w.saved) return false; // someone else saved first, merge again next tick
    }
    for (const k in boxes) {
      const now = boxes[k].value; // may have been typed in while we were saving
      if (k === 'title' && !now) { base[k] = next[k]; continue; }
      const seen = now === base[k] ? next[k] : text.includes(k) ? merge(base[k], now, next[k]) : now;
      base[k] = next[k];
      setValue(boxes[k], seen);
    }
    return true;
  };
  const sync = () => (queue = queue.then(run).catch(() => false));
  const tick = async () => {
    await sync(); // runs once more after the page is left, so the last words are kept
    if (boxes.body.isConnected && !$('mdt').hidden) setTimeout(tick, 1000);
  };
  setTimeout(tick, 1000);
  return sync;
}

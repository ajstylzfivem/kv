const $ = id => document.getElementById(id);
const post = (name, body = {}) => fetch(`https://${GetParentResourceName()}/${name}`, { method: 'POST', body: JSON.stringify(body) });
let timer;

function el(tag, text, cls) {
  const e = document.createElement(tag);
  if (text !== undefined) e.textContent = text;
  if (cls) e.className = cls;
  return e;
}
function btn(text, fn, cls) { const b = el('button', text, cls); b.onclick = fn; return b; }
function select(options, value) {
  const s = el('select');
  options.forEach(([v, t]) => { const o = el('option', t); o.value = v; s.append(o); });
  s.value = value;
  return s;
}
// two-step delete: first click asks, second click deletes
function confirmBtn(text, fn) {
  const b = btn(text, () => {
    if (b.dataset.sure) return fn();
    b.dataset.sure = '1';
    b.textContent = 'Click again to confirm';
    b.classList.add('danger');
    setTimeout(() => { delete b.dataset.sure; b.textContent = text; b.classList.remove('danger'); }, 3000);
  }, 'small');
  return b;
}

function setHeader(title, sub) {
  $('title').textContent = title;
  $('sub').textContent = sub || '';
}
function close() { clearTimeout(timer); $('panel').hidden = true; post('close'); }
$('close').onclick = close;
document.onkeyup = e => { if (e.key === 'Escape') close(); };

// Pictures come from html/img/<item id or vehicle model>.png
function picture(id) {
  const box = el('div', undefined, 'art');
  const file = `${id}.png`;
  box.append(el('span', 'No picture'), el('small', file));
  const img = new Image();
  img.alt = '';
  img.onload = () => box.replaceChildren(img);
  img.src = `img/${file}`;
  return box;
}

/* ---------- armoury ---------- */
function armoury(d) {
  setHeader(d.title, d.who);
  const items = Array.isArray(d.items) ? d.items : [];
  $('body').replaceChildren();
  if (!items.length) return $('body').append(el('div', 'Nothing is available to you here.', 'empty'));
  [['Standard issue', i => !i.cert], ['Needs a certification', i => i.cert]].forEach(([title, match]) => {
    const group = items.filter(match);
    if (!group.length) return;
    const grid = el('div', undefined, 'grid');
    group.forEach(i => {
      const tile = el('article', undefined, 'tile');
      const sign = btn('Sign out', () => {
        post('armoury', { id: d.id, item: i.id });
        sign.textContent = 'Signed out';
        sign.disabled = true;
        setTimeout(() => { sign.textContent = 'Sign out'; sign.disabled = false; }, 1200);
      }, 'primary');
      const note = el('p', i.cert ? (i.certLabel || 'Certified') : 'Available to all officers');
      if (i.cert) note.className = 'tag';
      tile.append(picture(i.id), el('h3', i.label), note, sign);
      grid.append(tile);
    });
    $('body').append(el('h2', `${title} (${group.length})`), grid);
  });
}

/* ---------- fingerprint scanner ---------- */
function scan(d) {
  setHeader('Fingerprint scanner', 'Reading print…');
  let ridges = '';
  for (let n = 8; n < 72; n += 7) ridges += `<path d="M${75 - n} ${105 + n * .6}V95a${n} ${n * 1.2} 0 0 1 ${n * 2} 0v${n * .4}"/>`;
  const pad = el('div', undefined, 'pad scanning');
  pad.innerHTML = `<svg viewBox="0 0 150 190">${ridges}</svg>`;
  const layout = el('div', undefined, 'scan');
  const record = el('div', undefined, 'record');
  layout.append(pad, record);
  $('body').replaceChildren(layout);

  timer = setTimeout(() => {
    pad.classList.remove('scanning');
    pad.classList.add('done');
    $('sub').textContent = d.first ? 'New print taken' : 'Match found';
    const facts = el('div', undefined, 'facts');
    [['Date of birth', d.dob], ['Reference', d.ref]].forEach(([k, v]) => { const f = el('div', k); f.append(el('b', v)); facts.append(f); });
    record.append(el('h2', d.name), facts);

    const list = el('div');
    const notes = Array.isArray(d.notes) ? d.notes : [];
    const add = n => { const x = el('div', undefined, 'note'); x.append(el('div', n.text), el('p', `${n.by}, ${n.at}`)); list.prepend(x); };
    [...notes].reverse().forEach(add);
    const input = el('input');
    input.placeholder = 'Add a note to this record and press Enter';
    input.maxLength = 200;
    input.onkeydown = e => {
      if (e.key !== 'Enter' || !input.value.trim()) return;
      post('note', { text: input.value.trim() });
      add({ text: input.value.trim(), by: 'You', at: 'just now' });
      input.value = '';
    };
    record.append(input, list);
    if (!notes.length) list.append(el('p', 'No notes on this record yet.'));

    const mins = el('input');
    mins.type = 'number'; mins.min = 1; mins.value = 10;
    mins.setAttribute('aria-label', 'Custody minutes');
    const lab = el('label', 'Custody time (minutes)');
    const bar = el('div', undefined, 'custody');
    bar.append(lab, mins, btn('Book into custody', () => { post('book', { minutes: mins.value }); close(); }, 'primary'));
    record.append(bar);
  }, 2600);
}

/* ---------- garage ---------- */
function garage(d) {
  setHeader(d.title, 'Vehicles you are authorised to take out');
  const vehicles = Array.isArray(d.vehicles) ? d.vehicles : [];
  const list = el('div', undefined, 'list');
  vehicles.forEach(v => {
    const row = el('div', undefined, 'row');
    const name = el('div', undefined, 'grow');
    name.append(el('b', v.label), el('p', v.model));
    row.append(picture(v.model), name, btn('Take out', () => { post('garage', { id: d.id, model: v.model }); close(); }, 'primary'));
    list.append(row);
  });
  $('body').replaceChildren(vehicles.length ? list : el('div', 'No vehicles are available at your rank.', 'empty'));
}

/* ---------- evidence locker ---------- */
function evidence(d) {
  setHeader(d.title, `Locker numbers run from 1 to ${d.max}`);
  const input = el('input');
  input.type = 'number'; input.min = 1; input.max = d.max; input.placeholder = '0';
  input.setAttribute('aria-label', 'Locker number');
  const err = el('div', undefined, 'err');
  const go = n => {
    n = Number(n);
    if (!Number.isInteger(n) || n < 1 || n > d.max) { err.textContent = `Enter a locker number from 1 to ${d.max}`; input.focus(); return; }
    post('evidence', { id: d.id, number: n });
    $('panel').hidden = true;
  };
  input.onkeydown = e => { if (e.key === 'Enter') go(input.value); else err.textContent = ''; };
  const open = btn('Open locker', () => go(input.value), 'primary go');
  const box = el('div', undefined, 'locker');
  box.append(input, err, open);
  $('body').replaceChildren(box);
  setTimeout(() => input.focus(), 60);
}

/* ---------- admin ---------- */
let tab = 'places';
function admin(d) {
  if (d.type === 'blips') { tab = 'blips'; d.type = undefined; }
  setHeader('Police admin', 'Changes save straight away');
  const send = data => post('admin', data);
  const tabs = el('div', undefined, 'tabs');
  [['places', 'Locations'], ['blips', 'Blips'], ['staff', 'Officers']].forEach(([key, text]) => {
    const b = btn(text, () => { tab = key; admin(d); });
    if (tab === key) b.className = 'on';
    tabs.append(b);
  });
  $('body').replaceChildren(tabs);
  const test = el('div', undefined, 'tabs');
  test.append(btn('Spawn test dummy', () => { post('dummy', {}); close(); }), btn('Remove dummy', () => post('dummy', { remove: true })));
  $('body').append(test);

  if (tab === 'blips') return blipTab(d, send);
  if (tab === 'staff') return staffTab(d, send);

  const type = select(Object.entries(d.types), d.type || 'duty');
  const name = el('input');
  name.placeholder = 'Name (optional)';
  const add = el('div', undefined, 'bar');
  add.append(type, name, btn('Add where I stand', () => send({ action: 'add', type: type.value, label: name.value }), 'primary'));
  $('body').append(add);
  let any = false;
  Object.entries(d.types).forEach(([key, title]) => {
    const points = Array.isArray(d.points[key]) ? d.points[key] : [];
    if (!points.length) return;
    any = true;
    $('body').append(el('div', `${title} (${points.length})`, 'group'));
    points.forEach(p => {
      const row = el('div', undefined, 'row');
      const label = el('div', undefined, 'grow');
      label.append(el('b', p.label));
      row.append(label,
        btn('Go to', () => send({ action: 'goto', type: key, id: p.id }), 'small'),
        btn('Move here', () => send({ action: 'move', type: key, id: p.id }), 'small'),
        confirmBtn('Delete', () => send({ action: 'delete', type: key, id: p.id })));
      $('body').append(row);
    });
  });
  if (!any) $('body').append(el('div', 'No locations yet. Stand where you want one and add it above.', 'empty'));
}

function staffTab(d, send) {
  const players = Array.isArray(d.players) ? d.players : [];
  if (!players.length) return $('body').append(el('div', 'Nobody is online.', 'empty'));
  players.forEach(p => {
    const row = el('div', undefined, 'row');
    const label = el('div', undefined, 'grow');
    label.append(el('b', `[${p.id}] ${p.name}`), el('p', p.officer ? (p.duty ? 'On duty' : 'Off duty') : 'Not an officer'));
    const rank = select(d.ranks.map((r, n) => [n, r]), p.officer ? p.officer.grade : 0);
    const unit = select(Object.entries(d.units), p.officer ? p.officer.unit : 'response');
    row.append(label, rank, unit, btn(p.officer ? 'Save' : 'Hire', () => send({ action: 'hire', id: p.id, grade: rank.value, unit: unit.value }), 'small primary'));
    if (p.officer) row.append(confirmBtn('Remove', () => send({ action: 'fire', id: p.id })));
    $('body').append(row);
  });
}

const SPRITES = [[60, 'Police station'], [357, 'Garage'], [188, 'Custody'], [110, 'Gun'], [225, 'Car'], [43, 'Helicopter'], [1, 'Dot']];
const COLOURS = [[38, 'Blue'], [29, 'Dark blue'], [3, 'Light blue'], [0, 'White'], [1, 'Red'], [2, 'Green'], [5, 'Yellow']];

// b = an existing blip, or undefined for the "new blip" form
function blipForm(b, send) {
  const v = b || { label: '', sprite: 60, colour: 38, scale: 0.8, short: true, who: 'all' };
  const box = el('div', undefined, 'blip');
  const field = (text, control) => { const l = el('label', text); l.append(control); box.append(l); return control; };
  const input = (type, value) => { const i = el('input'); i.type = type; i.value = value; return i; };

  const name = field('Name', input('text', v.label));
  const sprite = input('number', v.sprite);
  const preset = select([['', 'Custom'], ...SPRITES], SPRITES.some(s => s[0] === v.sprite) ? v.sprite : '');
  preset.onchange = () => { if (preset.value) sprite.value = preset.value; };
  sprite.oninput = () => { preset.value = SPRITES.some(s => String(s[0]) === sprite.value) ? sprite.value : ''; };
  field('Icon', preset);
  field('Icon number', sprite);
  const colours = COLOURS.some(c => c[0] === v.colour) ? COLOURS : [...COLOURS, [v.colour, `Colour ${v.colour}`]];
  const colour = field('Colour', select(colours, v.colour));
  const scale = field('Size', input('number', v.scale));
  scale.step = 0.1; scale.min = 0.4; scale.max = 2;
  const who = field('Seen by', select([['all', 'Everyone'], ['police', 'On-duty police']], v.who));
  const short = field('Minimap', select([['1', 'Only when near'], ['', 'Always']], v.short ? '1' : ''));

  const actions = el('div', undefined, 'bar');
  actions.append(btn(b ? 'Save blip' : 'Create blip here', () => send({
    action: 'blipSave', id: b && b.id, label: name.value, sprite: sprite.value,
    colour: colour.value, scale: scale.value, who: who.value, short: short.value === '1'
  }), 'primary'));
  if (b) {
    actions.append(btn('Move here', () => send({ action: 'blipMove', id: b.id }), 'small'),
      btn('Go to', () => send({ action: 'blipGoto', id: b.id }), 'small'),
      confirmBtn('Delete', () => send({ action: 'blipDelete', id: b.id })));
  }
  box.append(actions);
  return box;
}

function blipTab(d, send) {
  const fresh = el('details');
  fresh.open = !(Array.isArray(d.blips) && d.blips.length);
  fresh.append(el('summary', 'New blip'), blipForm(undefined, send));
  $('body').append(fresh);
  (Array.isArray(d.blips) ? d.blips : []).forEach(b => {
    const item = el('details');
    item.append(el('summary', b.label), blipForm(b, send));
    $('body').append(item);
  });
}

window.addEventListener('message', ({ data }) => {
  clearTimeout(timer);
  const view = ({ armoury, scan, admin, garage, evidence })[data.view];
  if (!view) return;
  $('panel').hidden = false;
  $('panel').classList.toggle('small', data.view === 'evidence');
  view(data);
});

const $ = id => document.getElementById(id);
const NAMES = { incident: 'Incidents', warrant: 'Warrants', bolo: 'BOLOs', template: 'Templates', notice: 'Notices' };
const TITLES = { home: 'Dashboard', people: 'Person search', staff: 'Staff management', certs: 'Certifications', penal: 'Penal code', vehicles: 'Vehicle search', dispatch: 'Dispatch', bodycams: 'Bodycams' };
const GROUP = { profile: 'people', incidentView: 'incident' };
let H, page, lastView;

// ---------------------------------------------------------------- helpers
function el(tag, text, cls) {
  const e = document.createElement(tag);
  if (text !== undefined && text !== null) e.textContent = text;
  if (cls) e.className = cls;
  return e;
}
const add = (parent, ...kids) => { parent.append(...kids.filter(k => k !== null && k !== undefined && k !== false)); return parent; };
function btn(text, fn, cls) { const b = el('button', text, cls); b.onclick = fn; return b; }
function eyeBtn(fn) { const b = btn('👁', fn, 'eye'); b.title = 'Open'; return b; }
function confirmBtn(text, fn, cls) {
  const b = btn(text, async () => {
    if (b.textContent === text) { b.textContent = 'Confirm: ' + text; return; }
    await fn();
  }, cls);
  return b;
}
function select(options, value) {
  const s = el('select');
  options.forEach(([v, t]) => { const o = el('option', t); o.value = v; s.append(o); });
  if (value !== undefined && value !== null) s.value = value;
  return s;
}
function input(value, placeholder, type) {
  const i = el('input'); i.value = value || ''; i.placeholder = placeholder || '';
  if (type) i.type = type;
  return i;
}
const field = (text, control) => add(el('label', text), control);
const arr = v => Array.isArray(v) ? v : [];
const badge = (text, cls) => el('span', text, 'badge ' + (cls || ''));
const money = n => `${H.currency}${Number(n || 0).toLocaleString('en-GB')}`;
const initials = n => String(n || '?').split(/\s+/).map(w => w[0]).slice(0, 2).join('').toUpperCase();
function clickable(node, fn) { node.classList.add('click'); node.onclick = e => { if (e.target.tagName !== 'BUTTON') fn(); }; return node; }
function flash(text) { const m = $('msg'); m.textContent = text; m.className = 'ok'; }

async function send(name, body) {
  const r = await fetch(`https://${GetParentResourceName()}/${name}`, { method: 'POST', body: JSON.stringify(body || {}) });
  return r.json();
}
async function req(action, args) {
  const res = await send('req', { action, args });
  $('msg').className = '';
  $('msg').textContent = res && res.error ? res.error : '';
  return res && res.error ? null : res;
}

// person search box. onPick receives { cid, name, ... }
function picker(onPick, placeholder) {
  const q = input('', placeholder || 'Search name, citizen ID or phone, then press Enter');
  const out = el('div', null, 'picker');
  q.onkeydown = async e => {
    if (e.key !== 'Enter') return;
    const rows = arr(await req('people', { q: q.value.trim() }));
    out.replaceChildren(...rows.map(p => btn(`${p.name}  ·  ${p.cid}  ·  DOB ${p.dob}`, () => { out.replaceChildren(); q.value = ''; onPick(p); })));
    if (!rows.length) out.append(el('small', q.value.trim().length < 2 ? 'Type at least 2 characters.' : 'No one found.'));
  };
  return add(el('div'), q, out);
}

// ---------------------------------------------------------------- navigation
function nav() {
  $('stashBtn').hidden = true; // only the incident page shows it
  const pages = [['home', 'Dashboard'], ['people', 'Person search'], ...(H.vehicles ? [['vehicles', 'Vehicle search']] : []), ...(H.dispatch ? [['dispatch', 'Dispatch']] : []), ...H.types.map(t => [t, NAMES[t]])];
  if (H.criminal) pages.push(['penal', 'Penal code']);
  if ((H.me.can || {}).bodycam) pages.push(['bodycams', 'Bodycams']);
  const can = H.me.can || {}, extra = [];
  if (can.publish || can.delete) extra.push(['template', 'Templates'], ['notice', 'Notices']);
  if (can.hire || can.fire || can.rank || can.certs) extra.push(['staff', 'Staff']);
  if (H.me.boss) extra.push(['certs', 'Certifications']);
  if (extra.length) pages.push(null, ...extra);
  const active = GROUP[page] || page;
  $('nav').replaceChildren(...pages.map(p => p ? btn(p[1], () => go(p[0]), p[0] === active ? 'on' : '') : el('hr')));
}

async function go(p, arg) {
  page = p; nav(); clearInterval(dispatchTimer);
  $('msg').textContent = '';
  $('view').replaceChildren();
  $('title').textContent = TITLES[p] || NAMES[p] || '';
  if (p === 'home') return home();
  if (p === 'people') return people();
  if (p === 'profile') return profile(arg);
  if (p === 'vehicles') return vehicles();
  if (p === 'dispatch') return dispatch();
  if (p === 'bodycams') return bodycams();
  if (p === 'incident') return incidents(arg);
  if (p === 'incidentView') return incidentView(arg && arg.id, arg && arg.prefill);
  if (p === 'penal') return penalPage();
  if (p === 'staff' || p === 'certs') return manage();
  records(p, arg);
}

// ---------------------------------------------------------------- dashboard
async function home() {
  const fresh = await req('home'); if (!fresh || page !== 'home') return;
  H = fresh;
  const v = $('view');
  const stats = el('div', null, 'stats');
  H.types.forEach(t => stats.append(clickable(add(el('div', null, 'card'), el('b', (H.counts || {})[t] || 0), el('span', `Open ${NAMES[t].toLowerCase()}`)), () => go(t))));
  const left = el('div'), right = el('div');

  if (H.criminal) {
    left.append(el('h3', 'Wanted'));
    arr(H.warrants).forEach(w => left.append(clickable(add(el('div', null, 'card red'), el('b', w.name || w.cid), el('br'), el('small', `${w.title} · ${w.updated}`)), () => go('profile', w.cid))));
    if (!arr(H.warrants).length) left.append(el('small', 'No open warrants.'));
    left.append(el('h3', 'Be on the lookout'));
    arr(H.bolos).forEach(b => left.append(clickable(add(el('div', null, 'card amber'), el('b', b.title), el('br'), el('small', b.updated)), () => go('bolo'))));
    if (!arr(H.bolos).length) left.append(el('small', 'No open BOLOs.'));
  }
  left.append(el('h3', 'Recent incidents'));
  arr(H.recent).forEach(i => left.append(clickable(add(el('div', null, 'card'), el('b', `#${i.id}  ${i.title}`), badge(i.status, i.status === 'Open' ? 'green' : i.status === 'Closed' ? '' : 'amber'), el('br'), el('small', `${i.category || 'Other'} · ${i.created}`)), () => go('incidentView', { id: i.id }))));
  if (!arr(H.recent).length) left.append(el('small', 'No incidents yet.'));

  right.append(el('h3', `On duty (${arr(H.duty).length})`));
  arr(H.duty).forEach(d => right.append(add(el('div', null, 'card'), d.callsign && badge(d.callsign), el('b', d.name), el('small', `  ${d.rank}`))));
  right.append(el('h3', 'My certifications'));
  const mine = add(el('div', null, 'chips'), ...arr(H.me.certs).map(c => el('span', c, 'chip static')));
  right.append(arr(H.me.certs).length ? mine : el('small', 'None yet. Ask management to award you some.'));
  v.append(stats, add(el('div', null, 'grid2'), left, right));

  // callsign setting, top right of the dashboard
  const cs = input(H.me.callsign || '', 'Callsign');
  cs.maxLength = 12;
  const saveCs = async () => {
    const r = await req('callsign', { callsign: cs.value });
    if (r) { H.me.callsign = r.callsign; cs.value = r.callsign; flash(r.callsign ? `Callsign set to ${r.callsign}` : 'Callsign cleared'); }
  };
  cs.onkeydown = e => { if (e.key === 'Enter') saveCs(); };
  v.append(add(el('div', null, 'callsign'), el('small', 'Callsign'), cs, btn('Set', saveCs, 'primary')));

  const notices = arr(await req('list', { type: 'notice' }));
  if (page !== 'home') return;
  right.append(el('h3', 'Notices'));
  notices.forEach(n => right.append(add(el('div', null, 'card'), el('b', n.title), el('p', n.body), el('small', `${n.author}, ${n.updated}`))));
  if (!notices.length) right.append(el('small', 'No notices.'));
}

// ---------------------------------------------------------------- people
function people() {
  const q = input('', 'Search name, citizen ID or phone number');
  const list = el('div');
  let timer, latest = 0;
  const load = async () => {
    const mine = ++latest;
    const rows = arr(await req('people', { q: q.value.trim() }));
    if (mine !== latest) return; // a newer search has already started
    list.replaceChildren(...rows.map(p => clickable(add(el('div', null, 'card row'),
      add(el('div'), el('b', p.name), p.wanted > 0 && badge('Wanted', 'red'), el('br'), el('small', `${p.cid} · DOB ${p.dob} · Phone ${p.phone} · ${p.gender}`)),
      eyeBtn(() => go('profile', p.cid))), () => go('profile', p.cid))));
    if (!rows.length) list.append(el('p', 'No one found.'));
  };
  q.oninput = () => { clearTimeout(timer); timer = setTimeout(load, 300); };
  $('view').append(add(el('div', null, 'bar'), q), list);
  q.focus();
  load();
}

async function profile(cid) {
  const p = await req('profile', { cid }); if (!p || page !== 'profile') return;
  $('title').textContent = p.name;
  const v = $('view');
  const wanted = arr(p.warrants).filter(w => w.status === 'Open');
  const photo = el('div', null, 'photo');
  if (/^https?:\/\//i.test(p.image || '')) { const i = el('img'); i.src = p.image; i.alt = ''; photo.append(i); } else photo.textContent = initials(p.name);

  const facts = el('div', null, 'facts');
  [['Citizen ID', p.cid], ['Date of birth', p.dob], ['Phone', p.phone], ['Gender', p.gender], ['Nationality', p.nationality], ['Occupation', p.job]]
    .forEach(([k, val]) => facts.append(add(el('div'), el('span', k), el('b', val))));

  const head = add(el('div', null, 'card'), add(el('div', null, 'profile'), photo, add(el('div'),
    add(el('div'), p.online && badge('Online', 'green'), wanted.length > 0 && badge(`Wanted (${wanted.length})`, 'red'), ...arr(p.markers).map(m => badge(m, 'amber'))), facts)));
  v.append(head);

  const role = (H.roles.find(r => r.id === 'suspect') || H.roles[0]).id;
  const actions = add(el('div', null, 'bar'), btn('New incident with this person', () => go('incidentView', { prefill: [{ cid: p.cid, name: p.name, role }] }), 'primary'));
  if (H.criminal) {
    actions.append(btn('Issue warrant', () => editor('warrant', { cid: p.cid, name: p.name, title: `Arrest warrant: ${p.name}` })));

    const marks = new Set(arr(p.markers));
    const chips = add(el('div', null, 'chips'), ...arr(H.markers).map(m => {
      const c = btn((marks.has(m) ? '✓ ' : '+ ') + m, () => { marks.has(m) ? marks.delete(m) : marks.add(m); c.textContent = (marks.has(m) ? '✓ ' : '+ ') + m; c.className = marks.has(m) ? 'chip on' : 'chip'; }, marks.has(m) ? 'chip on' : 'chip');
      return c;
    }));
    const notes = el('textarea'); notes.value = p.notes || ''; notes.style.minHeight = '80px';
    const image = input(p.image, 'Photo link (https://...)');
    v.append(el('h3', 'Markers and notes'), add(el('div', null, 'card'), chips, el('br'), field('Notes', notes), field('Photo', image),
      btn('Save profile', async () => { if (await req('profileSave', { cid: p.cid, markers: [...marks], notes: notes.value, image: image.value.trim() })) { await profile(cid); flash('Profile saved'); } }, 'primary')));
  }
  v.insertBefore(actions, head.nextSibling);

  if (H.criminal) {
    v.append(el('h3', 'Warrants'));
    arr(p.warrants).forEach(w => v.append(clickable(add(el('div', null, `card row${w.status === 'Open' ? ' red' : ''}`),
      add(el('div'), el('b', w.title), badge(w.status, w.status === 'Open' ? 'red' : ''), el('br'), el('small', `${w.author} · ${w.updated}`)),
      eyeBtn(() => editor('warrant', w))), () => editor('warrant', w))));
    if (!arr(p.warrants).length) v.append(el('small', 'No warrants.'));

    v.append(el('h3', 'Recent charges'));
    arr(p.charges).forEach(c => v.append(clickable(add(el('div', null, 'card row'),
      add(el('div'), el('b', `${c.label}${c.count > 1 ? ' ×' + c.count : ''}`), badge(c.status, c.status === 'Pending' ? 'amber' : 'green'), el('br'),
        el('small', `${money(c.fine * c.count)} · ${c.minutes * c.count} min · incident #${c.incident_id} · ${c.sentenced || c.created}${c.sentence ? ' · ' + c.sentence : ''}`))),
      () => go('incidentView', { id: c.incident_id }))));
    if (!arr(p.charges).length) v.append(el('small', 'No charges on record.'));
  }

  v.append(el('h3', 'Incidents'));
  arr(p.incidents).forEach(i => v.append(clickable(add(el('div', null, 'card'),
    el('b', `#${i.id}  ${i.title}`), badge(i.role, 'blue'), badge(i.status, i.status === 'Open' ? 'green' : i.status === 'Closed' ? '' : 'amber'), el('br'), el('small', `${i.category || 'Other'} · ${i.created}`)),
    () => go('incidentView', { id: i.id }))));
  if (!arr(p.incidents).length) v.append(el('small', 'Not on any incident.'));

  if (arr(p.vehicles).length) {
    v.append(el('h3', 'Vehicles'));
    arr(p.vehicles).forEach(c => v.append(add(el('div', null, 'card'), el('b', String(c.plate)), el('small', `  ${c.vehicle}`))));
  }
}

// ---------------------------------------------------------------- incidents
// ---------------------------------------------------------------- dispatch map
let dispatchTimer;
async function dispatch() {
  clearInterval(dispatchTimer);
  const first = await req('dispatch'); if (!first || page !== 'dispatch') return;
  const b = first.bounds;
  const world = el('div', null, 'world'), map = add(el('div', null, 'map'), world);
  const list = el('div', null, 'units');
  list.style.cssText = 'max-height:min(620px,72vh);overflow:auto';
  const src = first.map || '';
  if (src) {
    const img = new Image();
    img.onload = () => { world.style.backgroundImage = `url("${img.src}")`; world.classList.add('img'); };
    img.onerror = () => flash('Map image not found: ' + src + ' (check html/map/ and fxmanifest.lua, then restart kv-mdt)');
    img.src = /^https?:\/\//.test(src) ? src : 'map/' + encodeURIComponent(src);
  }
  let k = 1, x = 0, y = 0, units = [];
  const dots = new Map();
  // the map always covers the whole panel: no zooming out or dragging past its edges
  const kmin = () => { const [w, h] = dims(); return Math.max(map.clientWidth / w, map.clientHeight / h); };
  const clamp = () => {
    const [w, h] = dims();
    k = Math.max(kmin(), Math.min(12, k));
    x = Math.min(0, Math.max(map.clientWidth - w * k, x));
    y = Math.min(0, Math.max(map.clientHeight - h * k, y));
  };
  const apply = () => { clamp(); world.style.setProperty('--m', dims()[0] / (b.maxX - b.minX) + 'px'); world.style.transform = `translate(${x}px,${y}px) scale(${k})`; world.style.setProperty('--inv', 1 / k); };
  const ratio = (b.maxX - b.minX) / (b.maxY - b.minY); // world width / height
  const dims = () => { const w = Math.min(map.clientWidth, map.clientHeight * ratio); return [w, w / ratio]; };
  const fit = () => { const [w, h] = dims(); world.style.width = w + 'px'; world.style.height = h + 'px'; k = kmin(); x = (map.clientWidth - w * k) / 2; y = (map.clientHeight - h * k) / 2; apply(); };
  const pct = u => [(u.x - b.minX) / (b.maxX - b.minX) * 100, (1 - (u.y - b.minY) / (b.maxY - b.minY)) * 100];
  const focus = u => {
    const [w, h] = dims(), [px, py] = pct(u);
    k = Math.max(k, 3);
    x = map.clientWidth / 2 - (px / 100) * w * k;
    y = map.clientHeight / 2 - (py / 100) * h * k;
    apply();
  };
  // flashing circle for every active call: blue = police, green = ambulance (same as the in-game map circle)
  const rings = new Map(), cards = new Map();
  const drawRings = calls => {
    const seen = new Set();
    calls.forEach(c => {
      seen.add(c.id);
      let r = rings.get(c.id);
      if (!r) {
        r = el('div', null, 'call'); r.append(el('em'), el('i'), el('span')); world.append(r); rings.set(c.id, r);
        r.onclick = () => {
          if (moved) return;
          focus(c);
          const card = cards.get(c.id);
          if (card) { card.scrollIntoView({ block: 'nearest' }); card.classList.add('hl'); setTimeout(() => card.classList.remove('hl'), 1600); }
        };
      }
      const [px, py] = pct(c);
      r.style.left = px + '%'; r.style.top = py + '%';
      r.style.setProperty('--d', 300);
      r.className = `call ${c.job === 'ambulance' ? 'ambulance' : 'police'}${c.urgent ? ' urgent' : ''}${arr(c.units).length ? ' steady' : ''}`;
      r.lastChild.textContent = [c.title, c.gender].filter(Boolean).join(' · ');
      r.title = [c.title, c.gender, c.message, arr(c.units).length ? `Responding: ${c.units.join(', ')}` : 'No one responding'].filter(Boolean).join('\n');
    });
    rings.forEach((r, id) => { if (!seen.has(id)) { r.remove(); rings.delete(id); } });
  };
  const draw = () => {
    const seen = new Set();
    units.forEach(u => {
      seen.add(u.cid);
      let d = dots.get(u.cid);
      if (!d) { d = el('div', null, 'dot'); d.append(el('i'), el('span')); world.append(d); dots.set(u.cid, d); }
      const [px, py] = pct(u);
      d.style.left = px + '%'; d.style.top = py + '%';
      d.classList.toggle('me', !!u.me);
      d.lastChild.textContent = u.callsign ? `${u.callsign} · ${u.name}` : u.name;
    });
    dots.forEach((d, cid) => { if (!seen.has(cid)) { d.remove(); dots.delete(cid); } });
    list.replaceChildren(el('h3', `On duty (${units.length})`), ...units.map(u => clickable(add(el('div', null, 'card row'),
      add(el('div'), u.callsign && badge(u.callsign), el('b', u.name), el('small', `  ${u.rank}${u.vehicle ? ' · in vehicle' : ''}`))), () => focus(u))));
    if (!units.length) list.append(el('small', 'Nobody on duty.'));
  };
  const load = async data => {
    const d = data || await req('dispatch');
    if (!d || page !== 'dispatch') { clearInterval(dispatchTimer); return; }
    units = arr(d.units); draw();
    // active calls above the unit list; click one to see it on the map
    const calls = arr(d.calls);
    drawRings(calls);
    cards.clear();
    const clearHead = add(el('div', null, 'row'), el('h3', `Calls (${calls.length})`),
      calls.length ? confirmBtn('Clear all', async () => { if (await req('dispatchClear', { all: true })) { flash('All calls cleared'); load(); } }, 'danger') : null);
    list.prepend(clearHead, ...calls.map(c => {
      const card = add(el('div', null, c.urgent ? 'card red' : 'card'),
        add(el('div'), el('b', c.title), c.gender ? badge(c.gender) : null, c.urgent ? badge('Urgent', 'red') : null),
        c.message ? el('small', c.message) : null, c.message ? el('br') : null,
        el('small', [`${Math.floor(c.age / 60)} min ago`, arr(c.units).length ? `Responding: ${c.units.join(', ')}` : 'No one responding'].join('. ')),
        el('br'), btn('Clear', async () => { if (await req('dispatchClear', { id: c.id })) load(); }));
      cards.set(c.id, card);
      return clickable(card, () => focus(c));
    }));
  };
  map.onwheel = e => {
    e.preventDefault();
    const r = map.getBoundingClientRect(), mx = e.clientX - r.left, my = e.clientY - r.top;
    const nk = Math.min(12, Math.max(kmin(), k * (e.deltaY < 0 ? 1.2 : 1 / 1.2)));
    x = mx - (mx - x) * nk / k; y = my - (my - y) * nk / k; k = nk; apply();
  };
  let drag;
  let moved = false;
  map.onmousedown = e => { drag = [e.clientX - x, e.clientY - y]; moved = false; map.classList.add('grab'); };
  window.onmouseup = () => { drag = null; map.classList.remove('grab'); };
  map.onmousemove = e => { if (drag) { const nx = e.clientX - drag[0], ny = e.clientY - drag[1]; if (Math.abs(nx - x) + Math.abs(ny - y) > 2) moved = true; x = nx; y = ny; apply(); } };
  let calibrating = false;
  const status = el('small', !first.calibrated ? 'For best accuracy calibrate at 4 spots: north, south, east and west.' : (first.points || 0) < 4 ? `Calibrated from ${first.points || 1} spot${first.points > 1 ? 's' : ''}. Calibrate at 4 spread-out spots (north, south, east, west) for the best fit.` : `Map calibrated from ${first.points} spots.`);
  const toolbar = add(el('div', null, 'bar'),
    btn('Find me', () => { const me = units.find(u => u.me); if (me) focus(me); }),
    btn('Show all', fit));
  if (H.me.admin) add(toolbar,
    btn('Calibrate', () => { calibrating = true; map.classList.add('calib'); status.textContent = 'Zoom in, then click the map exactly where you are standing now.'; }),
    first.calibrated ? confirmBtn('Reset calibration', async () => { if (await req('dispatchCalibrate', { reset: true })) dispatch(); }, 'danger') : null, status);
  map.onclick = async e => {
    if (!calibrating || moved) return;
    calibrating = false; map.classList.remove('calib');
    const r = world.getBoundingClientRect();
    if (await req('dispatchCalibrate', { fx: (e.clientX - r.left) / r.width, fy: (e.clientY - r.top) / r.height })) dispatch();
  };
  $('view').replaceChildren(toolbar, add(el('div', null, 'dispatch'), map, list),
    el('small', 'Scroll to zoom, drag to move, click a unit to find them. Positions update automatically.'));
  fit(); load(first);
  { // start zoomed in on your own officers, filling the panel width
    k = Math.max(kmin(), 3);
    const me = arr(first.units).find(u => u.me) || arr(first.units)[0];
    if (me) focus(me); else apply();
  }
  dispatchTimer = setInterval(() => load(), Math.max(1000, first.refresh || 3000));
}

async function vehicles() {
  const q = input('', 'Search plate, model or owner, then press Enter');
  const list = el('div');
  const load = async () => {
    const rows = arr(await req('vehicles', { q: q.value }));
    list.replaceChildren(...rows.map(c => clickable(add(el('div', null, 'card row'),
      add(el('div'), el('b', String(c.plate)), c.wanted && badge('Owner wanted', 'red'), el('br'),
        el('small', `${c.vehicle} · Owner ${c.owner} · ${c.cid}`)),
      eyeBtn(() => go('profile', c.cid))), () => go('profile', c.cid))));
    if (!rows.length) list.append(el('p', 'Nothing found.'));
  };
  q.onkeydown = e => { if (e.key === 'Enter') load(); };
  $('view').replaceChildren(add(el('div', null, 'bar'), q, btn('Search', load, 'primary')), list);
  load();
}

async function incidents(arg) {
  const cid = arg && arg.cid;
  const q = input('', 'Search title, location, category or #number, then press Enter');
  const st = select([['', 'All'], ['Open', 'Open'], ['Active investigation', 'Active investigation'], ['Closed', 'Closed']]);
  const list = el('div');
  const load = async () => {
    const rows = arr(await req('incidents', { q: q.value, status: st.value, cid }));
    list.replaceChildren(...rows.map(i => clickable(add(el('div', null, 'card row'),
      add(el('div'), el('b', `#${i.id}  ${i.title}`), badge(i.status, i.status === 'Open' ? 'green' : i.status === 'Closed' ? '' : 'amber'), el('br'),
        el('small', `${i.category || 'Other'}${i.location ? ' · ' + i.location : ''} · ${i.people} people${H.criminal ? ' · ' + i.charges + ' charges' : ''} · ${i.author} · ${i.updated}`)),
      eyeBtn(() => go('incidentView', { id: i.id }))), () => go('incidentView', { id: i.id }))));
    if (!rows.length) list.append(el('p', 'Nothing found.'));
  };
  q.onkeydown = e => { if (e.key === 'Enter') load(); };
  st.onchange = load;
  $('view').replaceChildren(add(el('div', null, 'bar'), q, st, btn('New incident', () => go('incidentView', {}), 'primary')), list);
  load();
}

async function incidentView(id, prefill) {
  page = 'incidentView'; nav();
  const main = document.querySelector('main');
  const keep = lastView === id && id ? main.scrollTop : 0;
  const d = id ? await req('incident', { id }) : null;
  if (id && !d) return;
  if (page !== 'incidentView') return;
  lastView = id;
  const inc = d ? d.incident : {};
  const people = d ? arr(d.people) : [];
  const pending = arr(prefill).slice(); // people picked before the incident exists
  const charges = d ? arr(d.charges) : [];
  const penal = id && H.criminal ? arr(await req('penal', {})) : [];
  const templates = arr(await req('list', { type: 'template' })).filter(t => t.extra === 'incident');
  if (page !== 'incidentView') return;
  let sync = async () => true;
  const reload = async () => { await sync(); incidentView(id); };
  const v = $('view');
  $('title').textContent = id ? `Incident #${id}` : 'New incident';
  v.replaceChildren();
  if (id) {
    // little page icon, top right of the MDT: opens this incident's own stash (the MDT closes, the inventory opens beside your pockets)
    const stash = $('stashBtn');
    stash.hidden = false;
    stash.disabled = false;
    stash.onclick = async () => {
      stash.disabled = true;
      await sync();
      if (await req('incidentStash', { id })) await send('close'); else stash.disabled = false;
    };
  }

  // details
  const title = input(inc.title, 'e.g. Armed robbery at the Fleeca bank');
  const loc = input(inc.location, 'Street or area');
  const cats = [...H.categories];
  if (inc.category && !cats.includes(inc.category)) cats.push(inc.category);
  const cat = select(cats.map(c => [c, c]), inc.category || cats[0]);
  const status = select([['Open', 'Open'], ['Active investigation', 'Active investigation'], ['Closed', 'Closed']], inc.status || 'Open');
  const body = richBox(inc.body || '');
  const locks = [['', 'Not locked'], ...arr(H.lockable).map(x => [x.id, x.label])];
  if (inc.cert && !locks.some(x => x[0] === inc.cert)) locks.push([inc.cert, 'Removed certification (bosses only)']);
  const lock = select(locks, inc.cert || '');
  const form = add(el('div', null, 'card'),
    add(el('div', null, 'grid2'), field('Title', title), field('Category', cat), field('Location', loc), field('Status', status)));
  title.maxLength = 120; loc.maxLength = 120; body.maxLength = 6000;
  const lockBox = add(el('div', null, 'card'), field('Locked to certification', lock));
  form.append(el('div', 'What happened', 'editor-title'), toolbar(body, templates, x => {
    title.value = title.value || x.title;
    body.value = body.value ? `${body.value}\n\n${x.body}` : x.body;
  }), body);
  const bar = add(el('div', null, 'bar'), btn(id ? 'Save changes' : 'Create incident', async () => {
    if (id) { if (await sync()) flash('Saved'); return; }
    const res = await req('incidentSave', { id, title: title.value, category: cat.value, location: loc.value, body: body.value, status: status.value, cert: lock.value, people: id ? undefined : pending });
    if (res) { await incidentView(res.id); flash('Incident created'); }
  }, 'primary'), btn('Back', async () => { await sync(); go('incident'); }));
  if (id && H.me.can.delete) bar.append(confirmBtn('Delete incident', async () => { if (await req('incidentDelete', { id })) go('incident'); }, 'danger'));
  form.append(bar);
  v.append(form);
  if (!id) {
    // people are held here until the incident is created. Only this column redraws, so the form keeps its text
    const cols = el('div', null, 'cols'), left = el('div'), right = el('div');
    v.removeChild(form); left.append(form); add(cols, left, right); v.append(cols);
    const draw = () => {
      right.replaceChildren(lockBox, el('h3', 'People involved'));
      H.roles.filter(r => ['suspect', 'patient', 'officer', 'civilian'].includes(r.id) || pending.some(p => p.role === r.id)).forEach(r => {
        const group = pending.filter(p => p.role === r.id);
        const search = picker(p => {
          if (!pending.some(x => x.cid === p.cid && x.role === r.id)) pending.push({ cid: p.cid, name: p.name, role: r.id });
          draw();
        }, `Search ${r.label.toLowerCase()}, then press Enter`);
        search.hidden = true;
        right.append(add(el('div', null, 'row role'), add(el('div'), `${r.label}s (${group.length})`),
          btn(`+ Add ${r.label.toLowerCase()}`, () => { search.hidden = !search.hidden; if (!search.hidden) search.querySelector('input').focus(); })), search);
        if (!group.length) right.append(el('small', `No ${r.label.toLowerCase()}s added yet.`));
        group.forEach(p => right.append(add(el('div', null, 'card row'), add(el('div'), el('b', p.name || p.cid), el('small', `  ${p.cid}`)),
          btn('Remove', () => { pending.splice(pending.indexOf(p), 1); draw(); }, 'danger'))));
      });
      if (H.criminal) right.append(el('p', 'You can add charges once the incident is created.'));
    };
    draw();
    return;
  }

  sync = liveIncident(id, { title, location: loc, body, category: cat, status, cert: lock }, inc);

  // two columns: details on the left, people involved on the right
  const cols = el('div', null, 'cols'), left = el('div'), right = el('div');
  v.removeChild(form); left.append(form); add(cols, left, right); v.append(cols);

  // people
  right.append(lockBox, el('h3', 'People involved'));
  const addPerson = async (cid, role) => { if (await req('personAdd', { incident: id, cid, role })) reload(); };

  // suspects, officers and civilians always show, other roles only once someone is added
  const always = ['suspect', 'patient', 'officer', 'civilian'];
  const order = r => { const i = always.indexOf(r.id); return i < 0 ? 99 : i; };
  [...H.roles].sort((a, b) => order(a) - order(b)).forEach(r => {
    const group = people.filter(p => p.role === r.id);
    if (!group.length && !always.includes(r.id)) return;
    // the + button opens a search box right under the heading
    const panel = add(el('div', null, 'card'), picker(p => addPerson(p.cid, r.id), `Search ${r.label.toLowerCase()} by name, citizen ID or phone, then press Enter`));
    panel.hidden = true;
    if (r.id === 'officer') {
      const duty = select([['', 'Or add an officer on duty'], ...arr(H.duty).map(o => [o.cid, `${o.name} (${o.rank})`])]);
      duty.onchange = () => { if (duty.value) addPerson(duty.value, 'officer'); };
      duty.style.marginTop = '8px';
      panel.append(duty);
    }
    right.append(add(el('div', null, 'row role'), add(el('div'), `${r.label}s (${group.length})`),
      btn(`+ Add ${r.label.toLowerCase()}`, () => { panel.hidden = !panel.hidden; if (!panel.hidden) panel.querySelector('input').focus(); })), panel);
    if (!group.length) right.append(el('small', `No ${r.label.toLowerCase()}s added yet.`));
    group.forEach(p => right.append(personCard(p, charges.filter(c => c.cid === p.cid), penal, reload, id)));
  });
  people.filter(p => !H.roles.some(r => r.id === p.role)).forEach(p => right.append(personCard(p, [], penal, reload, id)));

  main.scrollTop = keep;
}

function personCard(p, mine, penal, reload, incident) {
  const card = el('div', null, 'card');
  const roleSel = select(H.roles.map(r => [r.id, r.label]), p.role);
  roleSel.onchange = async () => { if (await req('personUpdate', { id: p.id, role: roleSel.value })) reload(); else roleSel.value = p.role; };
  const status = H.criminal && p.role === 'suspect' ? (p.online ? badge(p.cuffed ? 'Online, cuffed' : 'Online', p.cuffed ? 'green' : 'amber') : badge('Offline')) : null;
  card.append(add(el('div', null, 'row'),
    add(el('div'), el('b', p.name), el('small', `  ${p.cid}`), status),
    roleSel, btn('Profile', () => go('profile', p.cid)),
    confirmBtn('Remove', async () => { if (await req('personRemove', { id: p.id })) reload(); }, 'danger')));
  if (H.criminal && p.role === 'suspect') card.append(chargesBlock(p, mine, penal, reload, incident));
  return card;
}

const chargeOpen = {}; // which suspects have the charge list open

function chargesBlock(p, mine, penal, reload, incident) {
  const box = el('div', null, 'charges');
  const key = `${incident}:${p.cid}`;
  const toggle = btn(chargeOpen[key] ? '×' : '+', () => {
    if (chargeOpen[key]) delete chargeOpen[key]; else chargeOpen[key] = { q: '', top: 0 };
    toggle.textContent = chargeOpen[key] ? '×' : '+';
    showPicker();
    if (chargeOpen[key]) panel.querySelector('input').focus({ preventScroll: true });
  }, 'primary plus');
  toggle.title = 'Add charges';
  box.append(add(el('div', null, 'row'), add(el('div'), el('b', `Charges (${mine.length})`)), toggle));
  const rows = el('div', null, 'charge-rows');
  mine.forEach(c => rows.append(add(el('div', null, 'row'),
    add(el('div'), el('span', `${c.label}${c.count > 1 ? ' ×' + c.count : ''}`), el('small', `  ${money(c.fine * c.count)} · ${c.minutes * c.count} min`),
      c.status !== 'Pending' && badge(c.status, 'green'), c.sentence && el('small', '  ' + c.sentence)),
    c.status === 'Pending' && btn('Remove', async () => { if (await req('chargeRemove', { id: c.id })) reload(); }, 'danger'))));
  if (mine.length) box.append(rows);
  if (!mine.length) box.append(el('div', 'No charges yet.'));

  // full penal code, grouped by category. Stays open after adding so several can be picked
  const panel = el('div');
  const showPicker = () => {
    const state = chargeOpen[key];
    panel.replaceChildren();
    if (!state) return;
    const filter = input(state.q, 'Search charges');
    const list = el('div', null, 'penal-list');
    const fill = () => {
      const f = filter.value.toLowerCase();
      const found = penal.filter(x => `${x.label} ${x.category}`.toLowerCase().includes(f));
      list.replaceChildren();
      [...new Set(found.map(x => x.category))].forEach(cat => {
        list.append(el('div', cat, 'role'));
        found.filter(x => x.category === cat).forEach(x => {
          const on = mine.find(c => c.status === 'Pending' && c.penal_id === x.id);
          const b = btn('', async () => {
            b.disabled = true;
            if (await req('chargeAdd', { incident, cid: p.cid, penal: x.id, count: 1 })) reload(); else b.disabled = false;
          });
          add(b, el('span', x.label + (on ? ` (added ×${on.count})` : '')),
            el('small', `${money(x.fine)} · ${x.minutes ? x.minutes + ' min' : 'fine only'}`));
          list.append(b);
        });
      });
      if (!found.length) list.append(el('small', 'No charges found.'));
    };
    filter.oninput = () => { state.q = filter.value; fill(); };
    list.onscroll = () => { state.top = list.scrollTop; };
    fill();
    panel.append(filter, list);
    requestAnimationFrame(() => { list.scrollTop = state.top; });
  };
  showPicker();
  box.append(panel);

  const pending = mine.filter(c => c.status === 'Pending');
  if (pending.length) {
    const fine = pending.reduce((n, c) => n + c.fine * c.count, 0);
    const mins = pending.reduce((n, c) => n + c.minutes * c.count, 0);
    const served = Math.min(mins, H.maxMinutes);
    const run = async mode => {
      const res = await req('sentence', { incident, cid: p.cid, mode });
      if (res) { await reload(); flash(res.message); }
    };
    const bar = el('div', null, 'bar');
    if (mins > 0) bar.append(confirmBtn(`Jail for ${served} min`, () => run('jail'), 'primary'));
    bar.append(confirmBtn(fine > 0 ? `Fine ${money(fine)} only` : 'Close charges', () => run('fine')));
    box.append(bar);
  }
  return box;
}

// ---------------------------------------------------------------- warrants, BOLOs, templates, notices
async function records(type, arg) {
  const cid = arg && arg.cid;
  const q = input('', 'Search title, text or citizen ID, then press Enter');
  const list = el('div');
  const load = async () => {
    const rows = arr(await req('list', { type, q: q.value, cid }));
    list.replaceChildren(...rows.map(r => clickable(add(el('div', null, `card row${r.status === 'Open' && type === 'warrant' ? ' red' : ''}`),
      add(el('div'), el('b', `#${r.id}  ${r.title}`), (type === 'warrant' || type === 'bolo') && badge(r.status, r.status === 'Open' ? (type === 'warrant' ? 'red' : 'amber') : ''), el('br'),
        el('small', `${r.name ? r.name + ' · ' : ''}${r.author} · ${r.updated}`)),
      eyeBtn(() => editor(type, r))), () => editor(type, r))));
    if (!rows.length) list.append(el('p', 'Nothing found.'));
  };
  q.onkeydown = e => { if (e.key === 'Enter') load(); };
  $('view').replaceChildren(add(el('div', null, 'bar'), q, btn('New', () => editor(type, {}), 'primary')), list);
  load();
}

function personField(r, required) {
  let chosen = r.cid ? { cid: r.cid, name: r.name || r.cid } : null;
  const shown = el('div');
  const render = () => {
    shown.replaceChildren();
    if (chosen) add(shown, el('b', chosen.name), el('small', `  ${chosen.cid}  `), btn('Change', () => { chosen = null; render(); }));
    else shown.append(picker(p => { chosen = p; render(); }));
  };
  render();
  return { node: add(el('div'), el('small', required ? 'Person' : 'Person (optional)'), shown, el('br')), get: () => chosen ? chosen.cid : '' };
}

async function editor(type, r) {
  const templates = type === 'template' || type === 'notice' ? [] : arr(await req('list', { type: 'template' })).filter(t => t.extra === type);
  $('title').textContent = r.id ? `${NAMES[type]} #${r.id}` : `New: ${NAMES[type]}`;
  const title = input(r.title), body = el('textarea');
  body.style.minHeight = '220px';
  body.value = r.body || '';
  const status = select([['Open', 'Open'], ['Closed', 'Closed']], r.status || 'Open');
  const kind = select(H.types.map(t => [t, NAMES[t]]), r.extra || H.types[0]);
  const person = type === 'warrant' || type === 'bolo' ? personField(r, type === 'warrant') : null;
  const v = $('view');
  v.replaceChildren();
  if (templates.length) {
    const t = select([['', 'Choose a template'], ...templates.map((x, i) => [i, x.title])]);
    t.onchange = () => {
      const x = templates[t.value]; if (!x) return;
      title.value = title.value || x.title;
      body.value = body.value ? `${body.value}\n\n${x.body}` : x.body;
    };
    v.append(field('Template', t));
  }
  v.append(field(type === 'template' ? 'Template name' : 'Title', title));
  if (type === 'template') v.append(field('Used for', kind));
  else if (person) v.append(person.node, field('Status', status));
  v.append(field('Details', body));
  const bar = add(el('div', null, 'bar'), btn('Save', async () => {
    const ok = await req('save', { id: r.id, type, title: title.value, body: body.value, cid: person ? person.get() : '', status: status.value, extra: type === 'template' ? kind.value : '' });
    if (ok) go(page === 'profile' ? 'profile' : type, page === 'profile' ? r.cid : undefined);
  }, 'primary'), btn('Back', () => go(page === 'profile' ? 'profile' : type, page === 'profile' ? r.cid : undefined)));
  if (r.id && H.me.can.delete) bar.append(confirmBtn('Delete', async () => { if (await req('delete', { id: r.id })) go(type); }, 'danger'));
  v.append(bar);
}

// ---------------------------------------------------------------- penal code
async function penalPage() {
  const q = input('', 'Search charges or categories, then press Enter');
  const list = el('div');
  const load = async () => {
    const rows = arr(await req('penal', { q: q.value }));
    list.replaceChildren();
    let cat;
    rows.forEach(r => {
      if (r.category !== cat) { cat = r.category; list.append(el('div', cat, 'role')); }
      const card = add(el('div', null, 'card row'),
        add(el('div'), el('b', r.label), r.description && el('br'), r.description && el('small', r.description)),
        el('span', `${money(r.fine)} · ${r.minutes ? r.minutes + ' min' : 'fine only'}`));
      if (H.me.can.penal) card.append(btn('Edit', () => penalEditor(r)));
      list.append(card);
    });
    if (!rows.length) list.append(el('p', 'No charges found.'));
  };
  q.onkeydown = e => { if (e.key === 'Enter') load(); };
  const bar = add(el('div', null, 'bar'), q);
  if (H.me.can.penal) bar.append(btn('New charge', () => penalEditor({}), 'primary'));
  $('view').replaceChildren(bar, list);
  load();
}

function penalEditor(r) {
  $('title').textContent = r.id ? 'Edit charge' : 'New charge';
  const label = input(r.label, 'e.g. Aggravated burglary'), category = input(r.category, 'e.g. Theft');
  const fine = input(r.fine || 0, '', 'number'), mins = input(r.minutes || 0, '', 'number');
  mins.max = H.maxMinutes; fine.min = mins.min = 0;
  const desc = input(r.description, 'Short description (optional)');
  const v = $('view');
  v.replaceChildren(field('Charge', label), field('Category', category),
    add(el('div', null, 'grid2'), field(`Fine (${H.currency})`, fine), field(`Jail minutes (0 = fine only, max ${H.maxMinutes})`, mins)), field('Description', desc));
  const bar = add(el('div', null, 'bar'), btn('Save', async () => {
    if (await req('penalSave', { id: r.id, label: label.value, category: category.value, fine: fine.value, minutes: mins.value, description: desc.value })) go('penal');
  }, 'primary'), btn('Back', () => go('penal')));
  if (r.id) bar.append(confirmBtn('Delete', async () => { if (await req('penalDelete', { id: r.id })) go('penal'); }, 'danger'));
  v.append(bar);
}

// ---------------------------------------------------------------- staff and certifications
async function manage() {
  const d = await req('staff'); if (!d || (page !== 'staff' && page !== 'certs')) return;
  const v = $('view');
  // remember where we were so ticking something doesn't jump back to the top
  const main = v.parentElement, top = main.scrollTop;
  const opened = new Set([...v.querySelectorAll('details[open]')].map(e => e.dataset.cid));
  v.replaceChildren();
  const certs = Object.entries(d.certs || {}).sort((a, b) => a[1].localeCompare(b[1]));
  const act = async (action, args) => { if (await req(action, args)) manage(); };
  const can = H.me.can;
  // non-bosses only hand out certifications without powers, and not to themselves
  const givable = target => certs.filter(([id]) => H.me.boss || (target.cid !== H.me.cid && !Object.keys((d.perms || {})[id] || {}).length));
  const chips = (held, target) => add(el('div', null, 'chips'), ...givable(target).map(([id, label]) => {
    const on = !!(held && held[id]);
    return btn((on ? '✓ ' : '+ ') + label, () => act('cert', { cert: id, on: !on, ...target }), on ? 'chip on' : 'chip');
  }));
  const ranks = H.grades.map(g => [g.level, g.name]);

  if (page === 'staff') {
    const who = select(arr(d.others).map(p => [p.cid, `[${p.id}] ${p.name}`]));
    const rank = select(ranks);
    if (can.hire) v.append(el('h3', 'Hire someone who is online'), add(el('div', null, 'bar'), who, rank,
      btn('Hire', () => who.value && act('setJob', { cid: who.value, grade: rank.value }), 'primary')));
    v.append(el('h3', `Staff (${arr(d.staff).length})`));
    arr(d.staff).forEach(p => {
      const s = select(ranks, p.grade);
      s.disabled = !can.rank;
      s.onchange = () => act('setJob', { cid: p.cid, grade: s.value });
      const fire = btn('Fire', () => {
        if (fire.textContent === 'Fire') { fire.textContent = 'Confirm fire'; return; }
        act('setJob', { cid: p.cid, grade: -1 });
      }, 'danger');
      fire.hidden = !can.fire;
      fire.disabled = !can.fire;
      const held = Object.keys(p.certs || {}).filter(k => d.certs[k]).length;
      const more = el('details'); more.hidden = !can.certs; more.dataset.cid = p.cid; more.open = opened.has(String(p.cid)); more.append(el('summary', `Certifications (${held})`), chips(p.certs, { cid: p.cid }));
      v.append(add(el('div', null, 'card'), add(el('div', null, 'row'),
        add(el('div'), el('b', p.name), el('small', `  ${p.cid}`), (p.id === undefined || p.id === null) ? badge('Offline') : badge('Online', 'green')), s, fire), more));
    });
  } else {
    const name = input('', 'New certification name');
    v.append(add(el('div', null, 'bar'), name, btn('Create', () => act('cert', { op: 'create', label: name.value }), 'primary')));
    const powers = [['hire', 'Hire'], ['fire', 'Fire'], ['rank', 'Promote and demote'], ['certs', 'Award certifications'],
      ['publish', 'Templates and notices'], ['penal', 'Edit penal code'], ['delete', 'Delete incidents and records'], ['unlock', 'Open all locked incidents'], ['bodycam', 'View live bodycams']];
    certs.forEach(([id, label]) => {
      const has = (d.perms || {})[id] || {};
      v.append(add(el('div', null, 'card'),
        add(el('div', null, 'row'), add(el('div'), el('b', label)), confirmBtn('Delete', () => act('cert', { op: 'delete', cert: id }), 'danger')),
        el('small', 'Holders can:'),
        add(el('div', null, 'chips'), ...powers.map(([perm, text]) => btn((has[perm] ? '✓ ' : '+ ') + text,
          () => act('cert', { op: 'perm', cert: id, perm, on: !has[perm] }), has[perm] ? 'chip on' : 'chip')))));
    });
  }
  main.scrollTop = top;
}

// ---------------------------------------------------------------- open / close
function close() { $('mdt').hidden = true; send('close'); }
$('close').onclick = close;
document.onkeyup = e => { if (e.key === 'Escape' && !$('mdt').hidden) close(); };
window.addEventListener('message', ({ data }) => {
  if (data.action === 'close') { $('mdt').hidden = true; return; }
  if (data.action !== 'open') return;
  H = data.home;
  $('mdt').hidden = false;
  $('mdt').classList.remove('fade');
  $('mdt').className = H.dept;
  const plate = $('plate');
  plate.replaceChildren();
  plate.classList.toggle('logo', !!H.logo);
  if (H.logo) {
    const img = el('img'); img.alt = H.title; img.src = 'logos/' + encodeURIComponent(H.logo);
    img.onerror = () => { plate.classList.remove('logo'); plate.textContent = H.title; };
    plate.append(img);
  } else plate.textContent = H.title;
  $('me').replaceChildren(el('b', H.me.name), el('br'), el('span', H.me.rank));
  go('home');
});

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

// fade the MDT out when the mouse is off it so you can see the game behind
$('mdt').addEventListener('mouseleave', () => $('mdt').classList.add('fade'));
$('mdt').addEventListener('mouseenter', () => $('mdt').classList.remove('fade'));
document.addEventListener('mouseleave', () => $('mdt').classList.add('fade'));

// ---------------------------------------------------------------- bodycams
document.body.insertAdjacentHTML('beforeend', `<div id="bc-rec" hidden><div class="bc-top"><i></i><b>Bodycam recording</b></div><div id="bc-who"></div><div class="bc-time"></div><div id="bc-viewers" hidden></div></div>
<div id="bc-view" hidden><div class="bc-tag"><div class="bc-top"><i></i><b>Live bodycam</b><span id="bc-len"></span></div><div id="bc-name"></div><div id="bc-sub"></div></div>
<div class="bc-stamp"><div class="bc-time"></div><div id="bc-street"></div></div><div class="bc-keys"><span class="bc-switch"><kbd>←</kbd><kbd>→</kbd> Switch camera </span><kbd>Backspace</kbd> Stop watching</div></div>`);
// MDT page: active cameras
async function bodycams() {
  const draw = async () => {
    const d = await req('bodycams'); if (!d || page !== 'bodycams') return;
    const list = arr(d.list);
    const mine = add(el('div', null, 'card'), add(el('div', null, 'row'),
      add(el('div'), el('b', 'My bodycam'), badge(d.mine ? 'Live' : 'Off', d.mine ? 'red' : '')),
      d.mine ? btn('View', () => send('watch', { id: d.me }), 'primary') : null,
      btn(d.mine ? 'Turn off' : 'Turn on', async () => { if (await req('bodycamToggle')) draw(); })));
    $('view').replaceChildren(mine, el('small', list.length ? `${list.length} camera(s) recording` : 'No other cameras are recording. Officers switch theirs on with /bodycam.'),
      ...list.map(o => add(el('div', null, 'card'), add(el('div', null, 'row'),
        add(el('div'), o.callsign && badge(o.callsign), el('b', ` ${o.name}`), el('small', `  ${o.rank}`), badge('Live', 'red'), o.viewers ? badge(`${o.viewers} watching`) : null),
        btn('Watch', () => send('watch', { id: o.id }), 'primary')))));
  };
  await draw();
  if (page !== 'bodycams') return;
  clearInterval(dispatchTimer);
  dispatchTimer = setInterval(() => $('mdt').hidden ? clearInterval(dispatchTimer) : draw(), 3000);
}

// on screen panels
let watchedSince = 0, watchedId;
const who = i => [i.callsign, i.name].filter(Boolean).join('  ');
window.addEventListener('message', ({ data }) => {
  if (data.action === 'bcRec') {
    $('bc-rec').hidden = !data.on;
    $('bc-viewers').hidden = true;
    if (data.on) $('bc-who').textContent = who(data.info);
  } else if (data.action === 'bcViewers') {
    $('bc-viewers').hidden = !data.n;
    $('bc-viewers').textContent = `Being viewed (${data.n})`;
  } else if (data.action === 'bcView') {
    $('bc-view').hidden = !data.on;
    if (data.on) document.querySelectorAll('.bc-switch').forEach(e => e.hidden = !!data.info.self);
    $('bc-rec').classList.toggle('away', data.on);
    if (!data.on) { watchedId = null; return; }
    if (watchedId !== data.info.id) { watchedId = data.info.id; watchedSince = Date.now(); $('bc-street').textContent = ''; }
    $('bc-name').textContent = who(data.info);
    $('bc-sub').textContent = data.info.rank;
  } else if (data.action === 'bcStreet') $('bc-street').textContent = data.street;
});
setInterval(() => {
  const stamp = new Date().toLocaleString('en-GB');
  document.querySelectorAll('.bc-time').forEach(e => e.textContent = stamp);
  if (watchedId !== null && watchedSince) {
    const s = Math.floor((Date.now() - watchedSince) / 1000);
    $('bc-len').textContent = `${String(Math.floor(s / 60)).padStart(2, '0')}:${String(s % 60).padStart(2, '0')}`;
  }
}, 500);

// wallpapers, widgets and the new Settings page. Loaded after the main script.
{
const paper = el('div', { id: 'paper' }), shade = el('div', { id: 'shade' });
const layer = el('div', { id: 'widgets' }), tray = el('div', { id: 'tray', hidden: true });
$('laptop').prepend(paper, shade);
const add = el('button', { id: 'addw', textContent: '+ Add widget' });
$('icons').after(layer, add, tray);

// ---------- animated wallpapers, drawn on a canvas so there are no files to download ----------
const rnd = i => { const x = Math.sin(i * 127.1) * 43758.5453; return x - Math.floor(x); };
const sky = (c, w, h, ...cols) => { const g = c.createLinearGradient(0, 0, 0, h); cols.forEach((k, i) => g.addColorStop(i / (cols.length - 1), k)); c.fillStyle = g; c.fillRect(0, 0, w, h); };
const dot = (c, x, y, r, col) => { c.fillStyle = col; c.beginPath(); c.arc(x, y, r, 0, 7); c.fill(); };
const sky2 = (c, w, h, top) => { const g = c.createLinearGradient(0, top, 0, h); g.addColorStop(0, '#2a1b45'); g.addColorStop(1, '#04050f'); c.fillStyle = g; c.fillRect(0, top, w, h - top); };
const stars = (c, w, h, t, n) => { for (let i = 0; i < n; i++) dot(c, rnd(i) * w, rnd(i + 99) * h, rnd(i + 7) * 1.4, `rgba(255,255,255,${.35 + .35 * Math.sin(t * 2 + i)})`); };
const scenes = {
  city: ['Night city', (c, w, h, t) => {
    const shore = h * .78;
    sky(c, w, shore, '#050920', '#1f1850', '#6b2f73', '#f08a6b'); stars(c, w, h * .45, t, 110);
    const halo = c.createRadialGradient(w * .3, h * .2, 10, w * .3, h * .2, 110); halo.addColorStop(0, '#ffe9c455'); halo.addColorStop(1, '#ffe9c400');
    c.fillStyle = halo; c.fillRect(0, 0, w, shore); dot(c, w * .3, h * .2, 30, '#ffefd0');
    const p = (t % 9) / 9; if (p < .1) { c.strokeStyle = `rgba(255,255,255,${1 - p * 10})`; c.beginPath(); const x = w * .45 + p * w * 3, y = h * .08 + p * h; c.moveTo(x, y); c.lineTo(x - 50, y - 16); c.stroke(); }
    [[.5, '#3a2560', 3, .25], [.4, '#1c1640', 40, .55], [.27, '#0a0a1c', 77, .9]].forEach(([tall, col, seed, lit]) => {
      for (let x = -10, i = seed; x < w; i++) {
        const bw = 30 + rnd(i) * 55, bh = h * tall * (.3 + rnd(i + 1) ** 2), y = shore - bh;
        c.fillStyle = col; c.fillRect(x, y, bw, bh);
        if (rnd(i + 2) > .7) { c.fillRect(x + bw * .3, y - 14, bw * .4, 14); c.fillRect(x + bw / 2, y - 38, 2, 24); if (Math.sin(t * 2 + i) > 0) dot(c, x + bw / 2 + 1, y - 39, 2, '#ff4057'); }
        for (let a = 5; a < bw - 7; a += 9) for (let k = 8; k < bh - 6; k += 11) {
          const n = i * 31 + a * 7 + k;
          if (rnd(n + Math.floor(t / 7 + rnd(n) * 9)) > .7) { c.globalAlpha = lit; c.fillStyle = rnd(n + 4) > .8 ? '#9fe0ff' : '#ffd27a'; c.fillRect(x + a, y + k, 3, 5); c.globalAlpha = 1; }
        }
        x += bw + 2 + rnd(i + 8) * 8;
      }
    });
    sky2(c, w, h, shore);
    for (let i = 0; i < 90; i++) { const y = shore + 4 + rnd(i + 3) * (h - shore), x = rnd(i) * w + Math.sin(t * 1.5 + i) * 6; c.fillStyle = ['#ffd27a55', '#ff6f9155', '#8fd3ff44'][i % 3]; c.fillRect(x, y, 8 + rnd(i + 9) * 26, 1.5); }
  }],
  synth: ['Sunset drive', (c, w, h, t) => {
    const mid = h * .6; sky(c, w, mid, '#160a3a', '#7b1f6a', '#ff7a59'); stars(c, w, mid * .5, t, 50);
    dot(c, w / 2, mid - 40, h * .2, '#ffc857');
    c.fillStyle = '#7b1f6a'; for (let i = 0; i < 5; i++) c.fillRect(0, mid - 70 + i * 16, w, 2 + i);
    c.fillStyle = '#12062b'; c.fillRect(0, mid, w, h - mid); c.strokeStyle = '#ff4fd8aa'; c.lineWidth = 1; c.beginPath();
    for (let i = -14; i <= 14; i++) { c.moveTo(w / 2 + i * 12, mid); c.lineTo(w / 2 + i * w / 8, h); }
    for (let i = 0; i < 12; i++) { const p = ((i + t * .8) % 12) / 12, y = mid + p * p * (h - mid); c.moveTo(0, y); c.lineTo(w, y); }
    c.stroke();
  }],
  aurora: ['Aurora', (c, w, h, t) => {
    sky(c, w, h, '#040a18', '#0b1d33'); stars(c, w, h, t, 130);
    ['#2bffb4', '#35c9ff', '#a96bff'].forEach((col, k) => {
      c.fillStyle = col;
      for (let x = 0; x < w; x += 6) { c.globalAlpha = .05 + .03 * Math.sin(x / 40 + t + k); const y = h * (.2 + k * .1) + Math.sin(x / 160 + t * .4 + k * 2) * 60; c.fillRect(x, y, 6, 130 + 50 * Math.sin(x / 70 - t * .6)); }
    }); c.globalAlpha = 1;
  }],
  rain: ['Rainy night', (c, w, h, t) => {
    sky(c, w, h, '#0a1420', '#1d3346');
    for (let i = 0; i < 18; i++) dot(c, rnd(i) * w, h * (.5 + rnd(i + 3) * .5), 14 + rnd(i + 5) * 26, ['#ffb34724', '#ff4f6d22', '#4fd0ff22'][i % 3]);
    c.strokeStyle = '#bfe0ff55'; c.beginPath();
    for (let i = 0; i < 220; i++) { const x = rnd(i) * w, y = (rnd(i + 50) * h + t * (500 + rnd(i + 2) * 300)) % h; c.moveTo(x, y); c.lineTo(x - 3, y + 16); }
    c.stroke();
  }],
};
const canvas = el('canvas'), ctx = canvas.getContext('2d');
let last = 0, shown = '';
function frame(ms) {
  requestAnimationFrame(frame);
  const scene = scenes[String(prefs.wall).slice(5)];
  if (!scene || $('laptop').hidden || ms - last < 33) return;
  const w = paper.clientWidth, h = paper.clientHeight, resized = canvas.width !== w || canvas.height !== h;
  if (prefs.still && !resized && shown === prefs.wall) return;
  if (resized) { canvas.width = w; canvas.height = h; }
  last = ms; shown = prefs.wall; scene[1](ctx, w, h, ms / 1000);
}
requestAnimationFrame(frame);

const isVideo = u => /\.webm(\?|$)/i.test(u);
let wallKey;
function setPaper() {
  const key = prefs.wall + prefs.fit + !!prefs.still;
  if (key === wallKey) return;
  wallKey = key; shown = ''; paper.style.background = '';
  if (prefs.wall.startsWith('live:')) return paper.replaceChildren(canvas);
  if (prefs.wall.startsWith('url:')) {
    const src = prefs.wall.slice(4);
    const media = isVideo(src) ? el('video', { src, muted: true, loop: true, autoplay: !prefs.still }) : el('img', { src, alt: '' });
    media.style.objectFit = prefs.fit || 'cover';
    media.onerror = () => { paper.replaceChildren(); paper.style.background = walls.Aurora; };
    return paper.replaceChildren(media);
  }
  paper.replaceChildren(); paper.style.background = walls[prefs.wall] || walls.Aurora;
}
if (!prefs.v2) { prefs.v2 = true; if (prefs.wall === 'Aurora') prefs.wall = 'live:city'; }

applyPrefs = () => {
  $('laptop').style.setProperty('--wall', '#08090c');
  $('laptop').style.filter = `brightness(${prefs.bright}%)`;
  document.documentElement.style.setProperty('--accent', prefs.accent || accents[0]);
  shade.style.opacity = (prefs.dim || 0) / 100;
  setPaper(); save('prefs', prefs); tick();
};

// ---------- widgets ----------
let owner, list = [], watch = { from: 0, total: 0 };
const store_ = () => save('widgets-' + owner, list);
const line = (text, cls = '') => el('div', { textContent: text, className: cls });
const hexes = () => Object.values(data.hexes || {}).filter(h => h.gang === data.gang);
const types = {
  clock: ['Clock', b => b.replaceChildren(line(new Date().toLocaleTimeString('en-GB', { hour: '2-digit', minute: '2-digit', hour12: !prefs.h24 }), 'big'), line(new Date().toLocaleDateString('en-GB', { weekday: 'long', day: 'numeric', month: 'long' })))],
  calendar: ['Calendar', b => {
    const d = new Date(), y = d.getFullYear(), m = d.getMonth(), pad = (new Date(y, m, 1).getDay() + 6) % 7;
    b.replaceChildren(line(d.toLocaleDateString('en-GB', { month: 'long', year: 'numeric' })), el('div', { className: 'cal' },
      ...['M', 'T', 'W', 'T', 'F', 'S', 'S', ...Array(pad).fill('')].map(s => el('span', { textContent: s })),
      ...Array.from({ length: new Date(y, m + 1, 0).getDate() }, (_, i) => el('span', { textContent: i + 1, className: i + 1 === d.getDate() ? 'on' : '' }))));
  }],
  note: ['Sticky note', b => { if (!b.firstChild) b.append(el('textarea', { value: load('sticky-' + owner, ''), placeholder: 'Jot something down', oninput: e => save('sticky-' + owner, e.target.value) })); }],
  mail: ['Mail', b => { const unread = mails().filter(m => !m.seen).length; b.replaceChildren(line(unread, 'big'), line(unread === 1 ? 'unread email' : 'unread emails'), btn('Open mail', () => open('mail'))); }, () => installed().includes('mail')],
  timer: ['Stopwatch', b => {
    if (!b.firstChild) b.append(line('', 'big'), el('div', { className: 'row' },
      btn('Start / stop', () => { if (watch.from) { watch.total += Date.now() - watch.from; watch.from = 0; } else watch.from = Date.now(); }),
      btn('Reset', () => watch = { from: 0, total: 0 })));
    const s = Math.floor((watch.total + (watch.from ? Date.now() - watch.from : 0)) / 1000);
    b.firstChild.textContent = `${String(Math.floor(s / 60)).padStart(2, '0')}:${String(s % 60).padStart(2, '0')}`;
  }],
  turf: ['Your territory', b => b.replaceChildren(line(hexes().filter(h => h.percent >= (data.at || 75)).length, 'big'), line(`hexes owned, ${hexes().length} active`), btn('Open map', () => open('gang'))), () => data.vpn && data.gang],
  crew: ['Gang', b => { const m = Object.values(data.members || {}); b.replaceChildren(line(`${m.filter(x => x.online).length} of ${m.length} online`), line('$' + Number(data.hq.balance).toLocaleString('en-GB'), 'big'), line(data.hq.notice || 'No notice posted')); }, () => data.vpn && data.hq],
};
const allowed = id => !types[id][2] || types[id][2]();
const place = (node, w) => { node.style.left = `clamp(0px, ${w.x}%, calc(100% - ${node.offsetWidth}px))`; node.style.top = `clamp(0px, ${w.y}%, calc(100% - ${node.offsetHeight}px))`; };

function build() {
  layer.replaceChildren();
  for (const w of list) {
    if (!types[w.id] || !allowed(w.id)) continue;
    const body = el('div'), node = el('div', { className: 'w' }, el('h4', { textContent: types[w.id][0] }), body,
      el('button', { className: 'del', textContent: '✕', title: 'Remove widget', onclick: () => { list = list.filter(x => x !== w); store_(); build(); } }));
    node.dataset.id = w.id; node.title = 'Double-click to move';
    node.ondblclick = e => { if (!e.target.closest('button,textarea')) node.title = node.classList.toggle('moving') ? 'Drag to move, double-click to lock' : 'Double-click to move'; }; types[w.id][1](body); layer.append(node); place(node, w);
    node.onpointerdown = e => {
      if (e.button || !node.classList.contains('moving') || e.target.closest('button,textarea')) return;
      const box = layer.getBoundingClientRect(), dx = e.clientX - node.offsetLeft, dy = e.clientY - node.offsetTop;
      node.setPointerCapture(e.pointerId);
      node.onpointermove = m => {
        const snap = v => Math.round(v / 10) * 10;
        w.x = Math.max(0, Math.min(snap(m.clientX - dx), box.width - node.offsetWidth)) / box.width * 100;
        w.y = Math.max(0, Math.min(snap(m.clientY - dy), box.height - node.offsetHeight)) / box.height * 100;
        place(node, w);
      };
      node.onlostpointercapture = () => { node.onpointermove = null; store_(); };
    };
  }
}
function showTray() {
  const free = Object.keys(types).filter(id => allowed(id) && !list.some(w => w.id === id));
  tray.replaceChildren(...(free.length ? free.map(id => btn(types[id][0], () => {
    const n = list.length; list.push({ id, x: 38 + (n % 2) * 8, y: 8 + (n * 11) % 55 }); store_(); build(); tray.hidden = true;
  })) : [line('All widgets are on your desktop')]), btn('Change wallpaper', () => { tray.hidden = true; open('settings'); }));
  tray.hidden = false;
}
add.onclick = () => tray.hidden ? showTray() : tray.hidden = true;
$('desk').oncontextmenu = e => { if (e.target.closest('#win,textarea,input')) return; e.preventDefault(); showTray(); };

const oldDesktop = desktop;
let access = '';
addEventListener('laptop-reset', () => { access = ''; desktop(); });
desktop = () => {
  oldDesktop(); tray.hidden = true;
  const now = [window.disk, data.id, !!data.vpn, data.gang, !!data.hq, installed().includes('mail')].join();
  if (now === access) return;
  access = now; owner = data.id;
  list = load('widgets-' + owner, [{ id: 'clock', x: 79, y: 3 }, { id: 'calendar', x: 79, y: 22 }, { id: 'note', x: 79, y: 53 }]);
  requestAnimationFrame(build);
};
setInterval(() => { if (!$('laptop').hidden) for (const n of layer.children) types[n.dataset.id][1](n.children[1]); }, 1000);

// ---------- settings ----------
apps.settings.draw = body => {
  const set = (k, v) => { prefs[k] = v; applyPrefs(); };
  const redraw = (k, v) => { set(k, v); open('settings'); };
  const card = (title, ...kids) => el('div', { className: 'card' }, el('b', { textContent: title }), ...kids);
  const row = (...kids) => el('div', { className: 'row' }, ...kids);
  const thumb = (label, value, bg) => { const t = btn('', () => redraw('wall', value), 'thumb' + (prefs.wall === value ? ' on' : '')); t.style.background = bg; t.append(el('span', { textContent: label })); return t; };
  const live = Object.entries(scenes).map(([id, [name, draw]]) => {
    const c = el('canvas', { width: 528, height: 304 }); draw(c.getContext('2d'), 528, 304, 3);
    return thumb(name, 'live:' + id, `url(${c.toDataURL()}) center/cover`);
  });
  const pics = prefs.pics || [];
  const mine = pics.map((u, i) => {
    const t = thumb(/\.(gif|webm)(\?|$)/i.test(u) ? 'Animated' : '', 'url:' + u, '#222');
    const look = isVideo(u) ? el('video', { src: u, muted: true, loop: true, autoplay: true }) : el('img', { src: u, alt: 'Your wallpaper ' + (i + 1) });
    look.style.cssText = 'position:absolute;inset:0;width:100%;height:100%;object-fit:cover';
    t.prepend(look); t.lastChild.style.position = 'relative';
    return t;
  });
  const url = el('input', { placeholder: 'Paste a GIF, WebM, Giphy or picture link', style: 'flex:1' });
  const msg = el('small', { textContent: 'You can add your own wallpapers. Paste a picture, GIF, WebM or Giphy link.' });
  const use = () => {
    let u = url.value.trim();
    // turn common share links into the file itself
    const giphy = u.match(/^https?:\/\/(?:www\.)?giphy\.com\/(?:gifs|stickers)\/(?:[^/?#]*-)?([A-Za-z0-9]+)\/?(?:[?#].*)?$/i);
    if (giphy) u = `https://media.giphy.com/media/${giphy[1]}/giphy.gif`;
    u = u.replace(/^(https?:\/\/i\.imgur\.com\/\w+)\.(gifv|mp4)$/i, '$1.gif');
    if (/\.mp4(\?|$)/i.test(u)) return msg.textContent = 'MP4 does not play on this laptop. Use a GIF or WebM link instead.';
    if (!/^https?:\/\/\S+$/i.test(u)) return msg.textContent = 'That is not a link. It needs to start with http:// or https://';
    const keep = () => { prefs.pics = [u, ...pics.filter(x => x !== u)].slice(0, 12); redraw('wall', 'url:' + u); };
    const test = el(isVideo(u) ? 'video' : 'img');
    msg.textContent = 'Loading picture…';
    test[isVideo(u) ? 'onloadeddata' : 'onload'] = keep;
    test.onerror = () => msg.textContent = 'Could not load it. Use the link to the picture itself, not the page it is on.';
    test.src = u;
  };
  const adder = el('div', { hidden: true, className: 'adder' }, msg, row(url, btn('Add wallpaper', use, 'primary')));
  const plus = btn('+', () => { adder.hidden = !adder.hidden; if (!adder.hidden) url.focus(); }, 'thumb plus');
  plus.title = 'Add a custom wallpaper';
  url.onkeydown = e => { if (e.key === 'Enter') use(); };
  const slider = (key, min, max, def) => el('input', { type: 'range', min, max, value: prefs[key] ?? def, oninput: e => set(key, +e.target.value) });
  body.append(el('div', { className: 'main' },
    card('Wallpapers', row(...live, plus, ...mine), adder,
      row(btn(prefs.still ? 'Play animation' : 'Pause animation', () => redraw('still', !prefs.still)),
        btn('Fill screen', () => set('fit', 'cover')), btn('Fit whole picture', () => set('fit', 'contain')),
        pics.includes(prefs.wall.slice(4)) ? btn('Remove current picture', () => { prefs.pics = pics.filter(x => 'url:' + x !== prefs.wall); redraw('wall', 'live:city'); }) : '')),
    card('Plain colours', row(...Object.keys(walls).map(n => thumb(n, n, walls[n])))),
    card('Accent colour', row(...accents.map(c => el('button', { title: c, style: `background:${c};width:34px;height:34px`, onclick: () => set('accent', c) })))),
    card('Brightness', slider('bright', 40, 100, 100)), card('Dim wallpaper', slider('dim', 0, 70, 0)),
    card('Clock', row(btn('24 hour', () => set('h24', true)), btn('12 hour', () => set('h24', false)))),
    card('About', el('small', { textContent: `Your email: ${address()}` }))));
};

// ---------- mail pop-up, start search, quick controls ----------
const toast = el('button', { id: 'toast', hidden: true, onclick: () => { toast.hidden = true; open('mail'); } });
const quick = el('div', { id: 'quick', hidden: true });
$('laptop').append(toast, quick);
let timer;
const oldMessage = onmessage;
onmessage = e => {
  const d = e.data;
  const known = new Set(mails().map(m => m.id));
  oldMessage(e);
  if (d.type === 'mail' && installed().includes('mail')) {
    const fresh = Object.values(d.mail || {}).find(m => !known.has(m.id) && !m.seen);
    if (fresh) { toast.textContent = 'New email. Click to read it.'; toast.hidden = false; clearTimeout(timer); timer = setTimeout(() => toast.hidden = true, 5000); }
  }
  if (!d.type || (!['vpn', 'vpnfocus', 'mail', 'live'].includes(d.type) && !d.refresh)) {
    quick.hidden = true;
  }
};
let query = '';
const builtDesktop = desktop;
desktop = () => {
  const typing = document.activeElement && document.activeElement.id === 'find';
  builtDesktop();
  const apps_ = [...$('menu').querySelectorAll('.grid .icon')];
  const filter = () => apps_.forEach(a => a.hidden = !a.textContent.toLowerCase().includes(query.toLowerCase()));
  const find = el('input', { id: 'find', value: query, placeholder: 'Search apps', autocomplete: 'off', oninput: () => { query = find.value; filter(); }, onkeydown: e => { if (e.key === 'Enter') { const hit = apps_.find(a => !a.hidden); if (hit) { query = ''; find.value = ''; filter(); hit.click(); } } } });
  $('menu').prepend(find); filter(); if (typing) find.focus();
};
$('start').addEventListener('click', () => { quick.hidden = true; if (!$('menu').hidden) $('find').focus(); });
$('clock').onclick = () => {
  if (!quick.hidden) return quick.hidden = true;
  const slide = (label, key, min, max, def) => el('label', {}, label, el('input', { type: 'range', min, max, value: prefs[key] ?? def, oninput: e => { prefs[key] = +e.target.value; applyPrefs(); } }));
  quick.replaceChildren(slide('Brightness', 'bright', 40, 100, 100), slide('Dim wallpaper', 'dim', 0, 70, 0),
    btn('Next wallpaper', () => { const all = Object.keys(scenes).map(k => 'live:' + k); prefs.wall = all[(all.indexOf(prefs.wall) + 1) % all.length]; applyPrefs(); }));
  $('menu').hidden = true; quick.hidden = false;
};

// clicking anywhere else locks the widget again
addEventListener('pointerdown', e => { for (const n of layer.children) if (!n.contains(e.target)) { n.classList.remove('moving'); n.title = 'Double-click to move'; } });
setInterval(() => { if (!$('laptop').hidden) tick(); }, 1000); // keeps the taskbar clock in step with the widget

// ---------- hold an app icon to move it ----------
const CW = 84, CH = 82;
const arrangedDesktop = desktop;
desktop = () => {
  arrangedDesktop();
  const box = $('icons'), nodes = [...box.children], ids = visible().map(v => v[0]);
  const key = 'icons-' + data.id, saved = load(key, {}), cells = {}, used = new Set();
  const cols = Math.max(1, Math.floor((box.clientWidth - 8) / CW)), rows = Math.max(1, Math.floor((box.clientHeight - 48) / CH));
  const put = (id, c, r) => { cells[id] = [c, r]; used.add(c + ',' + r); };
  ids.forEach(id => { const p = saved[id]; if (p && p[0] < cols && p[1] < rows && !used.has(p.join())) put(id, ...p); });
  ids.forEach(id => { if (cells[id]) return; let i = 0; while (used.has(Math.floor(i / rows) + ',' + i % rows)) i++; put(id, Math.floor(i / rows), i % rows); });
  const place = i => { const [c, r] = cells[ids[i]]; nodes[i].style.left = 8 + c * CW + 'px'; nodes[i].style.top = 8 + r * CH + 'px'; };
  nodes.forEach((node, i) => {
    place(i);
    let held = false;
    const launch = node.onclick;
    node.onclick = e => { if (held) return void (held = false); launch(e); };
    node.ondragstart = () => false;
    node.onpointerdown = e => {
      if (e.button) return;
      held = false;
      const x = e.clientX, y = e.clientY, left = node.offsetLeft, top = node.offsetTop;
      dragging = true; // stops a live update redrawing the icons mid-press
      const lift = () => { held = true; node.classList.add('lifted'); };
      const timer = setTimeout(lift, 200);
      const move = m => {
        if (!held) { if (Math.hypot(m.clientX - x, m.clientY - y) < 6) return; clearTimeout(timer); lift(); }
        node.style.left = left + m.clientX - x + 'px'; node.style.top = top + m.clientY - y + 'px';
      };
      const drop = () => {
        dragging = false; clearTimeout(timer); removeEventListener('pointermove', move); removeEventListener('pointerup', drop); removeEventListener('pointercancel', drop);
        if (!held) return;
        node.classList.remove('lifted');
        const clamp = (v, n) => Math.max(0, Math.min(n - 1, v));
        const to = [clamp(Math.round((node.offsetLeft - 8) / CW), cols), clamp(Math.round((node.offsetTop - 8) / CH), rows)];
        const other = ids.find(id => id !== ids[i] && cells[id].join() === to.join());
        if (other) { cells[other] = cells[ids[i]]; place(ids.indexOf(other)); } // swap places
        cells[ids[i]] = to; place(i); save(key, { ...saved, ...cells });
        setTimeout(() => held = false); // in case no click follows the release
      };
      addEventListener('pointermove', move); addEventListener('pointerup', drop); addEventListener('pointercancel', drop);
    };
  });
};

// ---------- right-click menu ----------
const popup = el('div', { id: 'ctx', hidden: true });
$('laptop').append(popup);
const hiddenKey = () => 'hidden-' + data.id;
const hiddenApps = () => load(hiddenKey(), []);
const setHidden = ids => { save(hiddenKey(), ids); desktop(); };
const holedDesktop = desktop;
desktop = () => {
  holedDesktop();
  const off = hiddenApps(), ids = visible().map(v => v[0]);
  [...$('icons').children].forEach((node, i) => node.hidden = off.includes(ids[i]));
};
const pinKey = () => 'unpinned-' + data.id;
const unpinned = () => load(pinKey(), []);
const pinItem = id => unpinned().includes(id)
  ? ['Pin to taskbar', () => { save(pinKey(), unpinned().filter(x => x !== id)); taskbar(); }]
  : ['Unpin from taskbar', () => { save(pinKey(), [...unpinned(), id]); taskbar(); }];
// pinned apps, plus whatever is open right now
taskbar = () => {
  const off = unpinned();
  $('open').replaceChildren(...visible().filter(([id]) => !off.includes(id) || app === id).map(([id, a]) => {
    const b = btn('', () => open(app === id ? null : id), app === id ? 'on' : '');
    b.title = a.name; b.dataset.id = id; b.append(tile(a)); return b;
  }));
};
function menuFor(target) {
  const listed = target.closest('[data-app]');
  if (listed) {
    const id = listed.dataset.app;
    if (!installed().includes(id)) return [];
    return [['Open ' + apps[id].name, () => open(id)],
      ['Uninstall app', () => { save('apps-' + data.id, installed().filter(x => x !== id)); desktop(); open('store'); }]];
  }
  const pinned = target.closest('#open button');
  if (pinned) return [['Open ' + apps[pinned.dataset.id].name, () => open(pinned.dataset.id)], pinItem(pinned.dataset.id)];
  if (target.closest('#task')) return [];
  const icon = target.closest('#icons > .icon, #menu .grid .icon'), widget = target.closest('.w');
  if (widget) return [['Delete widget', () => { list = list.filter(w => w.id !== widget.dataset.id); store_(); build(); }]];
  if (icon) {
    const id = visible()[[...icon.parentElement.children].indexOf(icon)][0], a = apps[id], off = hiddenApps();
    return [['Open ' + a.name, () => open(id)], pinItem(id),
      off.includes(id) ? ['Add to home screen', () => setHidden(off.filter(x => x !== id))] : ['Remove from home screen', () => setHidden([...off, id])],
      a.about && ['Uninstall app', () => { save('apps-' + data.id, installed().filter(x => x !== id)); if (app === id) open(null); desktop(); }]].filter(Boolean);
  }
  const back = visible().filter(([id]) => hiddenApps().includes(id)).map(([id, a]) => ['Put back ' + a.name, () => setHidden(hiddenApps().filter(x => x !== id))]);
  return [...back, ['Change wallpaper', () => open('settings')]];
}
$('desk').oncontextmenu = $('task').oncontextmenu = e => {
  if (e.target.closest('textarea,input') || (e.target.closest('#win') && !e.target.closest('[data-app]'))) return;
  e.preventDefault(); tray.hidden = true;
  popup.replaceChildren(...menuFor(e.target).map(([label, run]) => btn(label, () => { popup.hidden = true; run(); })));
  popup.hidden = !popup.children.length;
  const r = $('laptop').getBoundingClientRect();
  popup.style.left = Math.max(4, Math.min(e.clientX - r.left - 12, r.width - popup.offsetWidth - 30)) + 'px';
  popup.style.top = Math.max(4, Math.min(e.clientY - r.top - 12, r.height - popup.offsetHeight - 30)) + 'px';
};
addEventListener('pointerdown', e => { if (!popup.contains(e.target)) popup.hidden = true; });
addEventListener('keydown', e => { if (e.key === 'Escape') popup.hidden = true; });
}

// fade the laptop while the pointer is outside its frame (checked by position, so menus don't trigger it)
addEventListener('pointermove', e => {
  const r = $('laptop').getBoundingClientRect();
  $('laptop').classList.toggle('faded', !e.buttons && (e.clientX < r.left || e.clientX > r.right || e.clientY < r.top || e.clientY > r.bottom));
});
// always open solid, even if it was closed while faded (the open message has no type)
addEventListener('message', e => { if (!e.data.type) $('laptop').classList.remove('faded'); });

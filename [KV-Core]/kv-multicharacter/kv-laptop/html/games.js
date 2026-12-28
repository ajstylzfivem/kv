// Games app: four original arcade games. Loaded after desktop.js.
{
const W = 420, H = 420;
const box = (c, x, y, w, h, col) => { c.fillStyle = col; c.fillRect(x, y, w, h); };
const disc = (c, x, y, r, col) => { c.fillStyle = col; c.beginPath(); c.arc(x, y, r, 0, 7); c.fill(); };
const write = (c, t, x, y, size = 14, col = '#fff') => { c.fillStyle = col; c.font = `700 ${size}px Segoe UI,sans-serif`; c.textAlign = 'center'; c.textBaseline = 'middle'; c.fillText(t, x, y); };
const DIRS = { up: [0, -1], down: [0, 1], left: [-1, 0], right: [1, 0] };
const car = (c, x, y, d, col, cop, t) => {
  c.save(); c.translate(x, y); c.rotate(Math.atan2(d[1], d[0]));
  box(c, -11, -7, 22, 14, col); box(c, -2, -6, 7, 12, '#0d1526'); box(c, 9, -6, 2, 3, '#fff6bf'); box(c, 9, 3, 2, 3, '#fff6bf');
  if (cop) { const f = Math.floor(t * 6) % 2; box(c, -6, -6, 4, 6, f ? '#ff3048' : '#2f7bff'); box(c, -6, 0, 4, 6, f ? '#2f7bff' : '#ff3048'); }
  c.restore();
};

// ---------- shared effects: sound, sparks, floating text, screen shake ----------
let audio, muted = load('mute', false);
const beep = (freq, len = .08, type = 'square', slide = 1) => {
  if (muted) return;
  try {
    audio ||= new AudioContext();
    const o = audio.createOscillator(), g = audio.createGain(), now = audio.currentTime;
    o.type = type; o.frequency.setValueAtTime(freq, now); o.frequency.exponentialRampToValueAtTime(freq * slide, now + len);
    g.gain.setValueAtTime(.05, now); g.gain.exponentialRampToValueAtTime(.001, now + len);
    o.connect(g).connect(audio.destination); o.start(); o.stop(now + len);
  } catch {}
};
let fx;
const newFx = () => fx = { bits: [], words: [], shake: 0 };
const burst = (x, y, col, n = 10) => { for (let i = 0; i < n; i++) fx.bits.push({ x, y, vx: (Math.random() - .5) * 220, vy: (Math.random() - .5) * 220, life: .35 + Math.random() * .3, col }); };
const pop = (text, x, y, col = '#fff', size = 16) => fx.words.push({ text, x: Math.max(50, Math.min(W - 50, x)), y, col, size, life: .9 });
const stepFx = dt => {
  for (const b of fx.bits) { b.x += b.vx * dt; b.y += b.vy * dt; b.life -= dt; }
  for (const w of fx.words) { w.y -= 30 * dt; w.life -= dt; }
  fx.bits = fx.bits.filter(b => b.life > 0); fx.words = fx.words.filter(w => w.life > 0); fx.shake = Math.max(0, fx.shake - dt * 30);
};
const drawFx = c => {
  for (const b of fx.bits) box(c, b.x - 2, b.y - 2, 4, 4, b.col);
  for (const w of fx.words) write(c, w.text, w.x, w.y, w.size, w.col);
};
const rand = n => Math.floor(Math.random() * n);

function getaway() {
  const N = 15, S = W / N, road = (x, y) => x > 0 && y > 0 && x < 14 && y < 14 && (x % 3 === 1 || y % 3 === 1);
  let cash, me, cops, want = 'left', scared = 0, t = 0, level = 1, grace = 0, chain = 0, fuel = 1, boost = false;
  const actor = (x, y, wait = 0) => ({ x, y, d: [0, 0], p: 0, wait });
  const at = a => [a.x + a.d[0] * a.p, a.y + a.d[1] * a.p];
  // cops leave the station one after another
  const restart = () => { me = actor(7, 13); cops = [actor(1, 1), actor(13, 1, 2), actor(7, 1, 5)]; if (level > 2) cops.push(actor(7, 4, 8)); grace = 1.5; scared = 0; };
  const fill = () => { cash = new Map(); for (let y = 0; y < N; y++) for (let x = 0; x < N; x++) if (road(x, y)) cash.set(x + ',' + y, (x === 1 || x === 13) && (y === 1 || y === 13) ? 2 : 1); };
  const move = (a, dist, choose) => {
    if (!a.d[0] && !a.d[1]) choose(a);
    if (!a.d[0] && !a.d[1]) return void (a.p = 0);
    a.p += dist;
    while (a.p >= 1) { a.p -= 1; a.x += a.d[0]; a.y += a.d[1]; choose(a); if (!a.d[0] && !a.d[1]) a.p = 0; }
  };
  const drive = a => { const n = DIRS[want]; if (road(a.x + n[0], a.y + n[1])) a.d = n; else if (!road(a.x + a.d[0], a.y + a.d[1])) a.d = [0, 0]; };
  // each cop hunts differently: straight at you, ahead of you, or from the side
  const chase = i => a => {
    const lead = [0, 4, -3, 2][i], d0 = DIRS[want], tx = me.x + d0[0] * lead, ty = me.y + d0[1] * lead;
    const o = Object.values(DIRS).filter(d => road(a.x + d[0], a.y + d[1]) && !(d[0] === -a.d[0] && d[1] === -a.d[1]));
    const gap = d => Math.hypot(a.x + d[0] - (scared > 0 ? me.x : tx), a.y + d[1] - (scared > 0 ? me.y : ty));
    o.sort((p, q) => scared > 0 ? gap(q) - gap(p) : gap(p) - gap(q));
    a.d = Math.random() < .15 ? o[rand(o.length)] : o[0];
  };
  fill(); restart();
  return { score: 0, lives: 3, over: false,
    hold(k, down) { if (k === 'space') boost = down; },
    key(k) { if (DIRS[k]) { want = k; const n = DIRS[k]; if (n[0] === -me.d[0] && n[1] === -me.d[1] && me.p) { me.x += me.d[0]; me.y += me.d[1]; me.d = n; me.p = 1 - me.p; } } },
    step(dt) {
      t += dt; scared -= dt; grace -= dt;
      const nitro = boost && fuel > 0;
      if (nitro) { fuel -= dt * .45; const [bx, by] = at(me); burst((bx + .5) * S, (by + .5) * S, '#ffb020', 1); }
      move(me, dt * (nitro ? 8 : 5), drive);
      cops.forEach((c, i) => { if ((c.wait -= dt) <= 0) move(c, dt * (scared > 0 ? 2.4 : Math.min(4.8, 3.2 + level * .25)), chase(i)); });
      const [x, y] = at(me), k = Math.round(x) + ',' + Math.round(y), got = cash.get(k), px = (x + .5) * S, py = (y + .5) * S;
      if (got) {
        cash.delete(k); fuel = Math.min(1, fuel + .02); this.score += got === 2 ? 50 : 10;
        if (got === 2) { scared = Math.max(3, 8 - level); chain = 0; pop('Bribe!', px, py, '#ffe08a'); beep(220, .35, 'sawtooth', 3); } else beep(660 + (cash.size % 2) * 120, .04);
      }
      if (!cash.size) { level++; this.score += 500; fill(); restart(); pop(`Level ${level}  +500`, W / 2, H / 2, '#ffe08a', 26); beep(440, .4, 'triangle', 2); return; }
      for (let i = 0; i < cops.length; i++) {
        const [cx, cy] = at(cops[i]);
        if (cops[i].wait > 0 || Math.hypot(cx - x, cy - y) > .6) continue;
        if (scared > 0) { const win = 200 * 2 ** chain++; this.score += win; pop('+' + win, px, py, '#7fd0ff', 20); burst(px, py, '#7fd0ff', 16); beep(300, .2, 'square', 3); cops[i] = actor(7, 1, 4); continue; }
        if (grace > 0) continue;
        burst(px, py, '#ff5d5d', 30); fx.shake = 10; beep(160, .5, 'sawtooth', .3);
        if (--this.lives <= 0) this.over = true; else { restart(); pop('Busted!', W / 2, H / 2, '#ff6b6b', 30); }
        return;
      }
    },
    draw(c) {
      box(c, 0, 0, W, H, '#161b2b');
      for (let y = 0; y < N; y++) for (let x = 0; x < N; x++) if (!road(x, y)) { box(c, x * S + 2, y * S + 2, S - 4, S - 4, (x * 7 + y * 3) % 5 ? '#242c44' : '#2c3552'); if ((x + y * 2) % 3 === 0) box(c, x * S + 9, y * S + 9, 5, 5, '#ffd98a55'); }
      for (let y = 0; y < N; y++) for (let x = 0; x < N; x++) if (road(x, y)) box(c, x * S, y * S, S + 1, S + 1, '#0e111b');
      cash.forEach((v, k) => { const [x, y] = k.split(',').map(n => (+n + .5) * S); if (v === 2) { const s = 1 + Math.sin(t * 6) * .12; box(c, x - 9 * s, y - 7 * s, 18 * s, 14 * s, '#f2e6c9'); write(c, '$', x, y, 11, '#2a6b3a'); } else box(c, x - 4, y - 2, 8, 4, '#5fd17c'); });
      const px = a => at(a).map(n => (n + .5) * S);
      if (grace <= 0 || Math.floor(t * 10) % 2) car(c, ...px(me), me.d[0] || me.d[1] ? me.d : DIRS[want], '#ff9d2e');
      const flash = scared < 1.5 && Math.floor(t * 8) % 2;
      cops.forEach(k => car(c, ...px(k), k.d, scared > 0 ? flash ? '#f4f6fb' : '#3d6fd6' : '#f4f6fb', scared <= 0, t));
      box(c, S, H - 9, W - 2 * S, 5, '#ffffff22'); box(c, S, H - 9, (W - 2 * S) * Math.max(0, fuel), 5, '#ffb020');
      if (scared > 0) box(c, S, 4, (W - 2 * S) * scared / Math.max(3, 8 - level), 5, '#7fd0ff');
    } };
}

function gull() {
  let y = 200, v = 0, t = 0, dist = 0, towers = [], scroll = 0, shield = false, safe = 0;
  const flap = () => { v = -285; burst(80, y + 6, '#ffffff99', 3); beep(380, .07, 'triangle', 1.6); };
  return { score: 0, over: false,
    key(k) { if (k === 'up' || k === 'space') flap(); }, tap: flap,
    step(dt) {
      const speed = Math.min(235, 145 + this.score * 2.5), size = Math.max(108, 145 - this.score);
      t += dt; safe -= dt; v = Math.min(420, v + 850 * dt); y += v * dt; dist -= speed * dt; scroll += speed * dt;
      if (dist <= 0) {
        dist = 215;
        towers.push({ x: W, size, gap: 50 + Math.random() * (H - size - 120), sway: this.score > 9 && Math.random() < .4 ? 30 : 0, seed: Math.random() * 6, fish: Math.random() < .45, bubble: Math.random() < .12 });
      }
      for (const p of towers) {
        p.x -= speed * dt; p.top = p.gap + Math.sin(t * 2 + p.seed) * p.sway;
        if (!p.done && p.x + 56 < 90) { p.done = true; this.score++; pop('+1', 90, y - 25); beep(720, .09, 'sine', 1.3); if (Math.min(y - p.top, p.top + p.size - y) < 20) { this.score++; pop('Close call! +1', 110, y + 25, '#ffe08a'); } }
        if (p.fish && Math.hypot(p.x + 28 - 90, p.top + p.size / 2 - y) < 22) { p.fish = false; this.score += 3; pop('Tasty! +3', 100, y - 25, '#8ff0c0'); burst(90, y, '#8ff0c0'); beep(880, .15, 'square', 1.5); }
        if (p.bubble && Math.hypot(p.x + 130 - 90, p.top + p.size / 2 - y) < 22) { p.bubble = false; shield = true; pop('Shield!', 100, y - 25, '#7fd0ff'); beep(500, .25, 'sine', 2); }
        if (safe <= 0 && p.x < 100 && p.x + 56 > 80 && (y - 8 < p.top || y + 8 > p.top + p.size)) {
          if (shield) { shield = false; safe = 1.3; burst(90, y, '#7fd0ff', 20); beep(260, .2, 'square', 2); } else this.over = true;
        }
      }
      towers = towers.filter(p => p.x > -160);
      if (y > H - 26 || y < 0) this.over = true;
      if (this.over) { burst(90, y, '#fff', 30); fx.shake = 10; beep(200, .45, 'sawtooth', .3); }
    },
    draw(c) {
      const night = Math.min(1, this.score / 30);
      const g = c.createLinearGradient(0, 0, 0, H); g.addColorStop(0, '#3b3a86'); g.addColorStop(1, '#ff9e6d'); box(c, 0, 0, W, H, g);
      box(c, 0, 0, W, H, `rgba(8,10,40,${night * .6})`);
      disc(c, 320, 120 + night * 60, 34, night > .7 ? '#e8edf7' : '#ffd27a');
      for (let i = 0; i < 12; i++) { const x = ((i * 45 - scroll * .25) % 540 + 540) % 540 - 60, h = 60 + (i * 53 % 90); box(c, x, H - 20 - h, 36, h, '#4a3f7a99'); }
      for (const p of towers) {
        for (const [top, h] of [[0, p.top], [p.top + p.size, H - p.top - p.size]]) { box(c, p.x, top, 56, h, '#232544'); for (let wy = top + 8; wy < top + h - 8; wy += 16) for (let wx = 8; wx < 48; wx += 14) box(c, p.x + wx, wy, 6, 8, (wx + Math.floor(wy)) % 5 ? '#ffd98a' : '#3a3d63'); }
        box(c, p.x - 3, p.top - 6, 62, 6, '#565a8c'); box(c, p.x - 3, p.top + p.size, 62, 6, '#565a8c');
        if (p.fish) { const fx0 = p.x + 28, fy = p.top + p.size / 2 + Math.sin(t * 5) * 2; disc(c, fx0, fy, 7, '#8ff0c0'); box(c, fx0 + 5, fy - 5, 7, 10, '#8ff0c0'); disc(c, fx0 - 3, fy - 2, 1.5, '#111'); }
      }
      for (const p of towers) if (p.bubble) { const by = p.top + p.size / 2; disc(c, p.x + 130, by, 11, '#7fd0ff66'); disc(c, p.x + 126, by - 4, 3, '#fff'); }
      box(c, 0, H - 20, W, 20, '#1b5f7a');
      if (shield || safe > 0 && Math.floor(t * 10) % 2) disc(c, 90, y, 20, '#7fd0ff55');
      for (let x = -(scroll % 30); x < W; x += 30) box(c, x, H - 14, 14, 2, '#8fd3e855');
      c.save(); c.translate(90, y); c.rotate(Math.max(-.45, Math.min(.9, v / 600)));
      disc(c, 0, 0, 11, '#fff'); disc(c, 6, -3, 2, '#111'); box(c, 9, 0, 10, 4, '#ffb020');
      c.strokeStyle = '#9aa3b8'; c.lineWidth = 5; c.lineCap = 'round'; c.beginPath(); c.moveTo(-3, 0); c.lineTo(-17, Math.sin(t * 16) * 10); c.stroke(); c.restore();
    } };
}

function convoy() {
  const N = 20, S = W / N;
  let body = [[8, 10], [7, 10], [6, 10]], prev = body, d = DIRS.right, turns = [], wait = 0, t = 0, eaten = 0, boost = false, blocks = [], gold = null, crate = [14, 10];
  const same = (a, b) => a[0] === b[0] && a[1] === b[1];
  const on = (p, list) => list.some(q => same(p, q));
  // somewhere empty, and not right in front of the lead truck
  const spot = () => {
    let p, tries = 0;
    do p = [rand(N), rand(N)]; while (++tries < 500 && (on(p, body) || on(p, blocks) || same(p, crate) || gold && same(p, gold.at) || Math.abs(p[0] - body[0][0]) + Math.abs(p[1] - body[0][1]) < 5));
    return p;
  };
  const every = score => Math.max(.065, .14 - score * .0002);
  let pace = every(0);
  return { score: 0, over: false,
    hold(k, down) { if (k === 'space') boost = down; },
    // two turns are remembered, so quick corner taps are not lost
    key(k) { const n = DIRS[k], last = turns[turns.length - 1] || d; if (n && turns.length < 2 && n !== last && (n[0] !== -last[0] || n[1] !== -last[1])) turns.push(n); },
    step(dt) {
      t += dt;
      if (gold && (gold.left -= dt) <= 0) gold = null;
      if ((wait += dt * (boost ? 1.8 : 1)) < pace) return;
      wait -= pace; d = turns.shift() || d;
      const head = [body[0][0] + d[0], body[0][1] + d[1]], eat = same(head, crate), rich = gold && same(head, gold.at);
      if (head[0] < 0 || head[1] < 0 || head[0] >= N || head[1] >= N || on(head, blocks) || on(head, eat ? body : body.slice(0, -1))) {
        burst((body[0][0] + .5) * S, (body[0][1] + .5) * S, '#ffb020', 36); fx.shake = 12; beep(140, .5, 'sawtooth', .3); wait = 0; return this.over = true;
      }
      prev = body; body = [head, ...(eat ? body : body.slice(0, -1))];
      const x = (head[0] + .5) * S, y = (head[1] + .5) * S;
      if (rich) { this.score += 50; gold = null; pop('Gold! +50', x, y, '#ffe08a', 20); burst(x, y, '#ffe08a', 20); beep(700, .25, 'square', 2); }
      if (!eat) return;
      const pay = boost ? 20 : 10;
      this.score += pay; eaten++; pace = every(this.score); pop(boost ? 'Rush! +20' : '+10', x, y); burst(x, y, '#c9f5a9'); beep(520, .1, 'square', 1.6);
      crate = spot();
      if (eaten % 4 === 0) { blocks.push(spot()); pop('Roadblock ahead', W / 2, 30, '#ff8a70'); }
      if (eaten % 5 === 0) gold = { at: spot(), left: 7 };
    },
    draw(c) {
      box(c, 0, 0, W, H, '#8a6a43');
      for (let y = 0; y < N; y++) for (let x = (y % 2); x < N; x += 2) box(c, x * S, y * S, S, S, '#84653f');
      blocks.forEach(([x, y]) => { box(c, x * S + 1, y * S + 5, S - 2, S - 10, '#f4f6fb'); for (let i = 2; i < S - 6; i += 7) box(c, x * S + i, y * S + 5, 4, S - 10, '#e5484d'); });
      const step = Math.min(1, wait / pace);
      for (let i = body.length - 1; i >= 0; i--) {
        const to = body[i], from = prev[i] || prev[prev.length - 1], x = (from[0] + (to[0] - from[0]) * step) * S, y = (from[1] + (to[1] - from[1]) * step) * S;
        box(c, x + 2, y + 4, S - 2, S - 2, '#0003'); box(c, x + 1, y + 1, S - 2, S - 2, i ? ['#c8552d', '#2d7fc8', '#d9a62e'][i % 3] : '#eef1f7');
        if (!i) box(c, x + 10 + d[0] * 5 - 5, y + 10 + d[1] * 5 - 5, 10, 10, '#24304a'); else box(c, x + 5, y + 5, S - 10, 2, '#ffffff55');
      }
      const bob = Math.sin(t * 6) * 1.5;
      box(c, crate[0] * S + 2, crate[1] * S + 2 + bob, S - 4, S - 4, '#3c5a2a'); write(c, '$', (crate[0] + .5) * S, (crate[1] + .5) * S + bob, 13, '#c9f5a9');
      if (gold && (gold.left > 2 || Math.floor(t * 8) % 2)) { const [x, y] = gold.at; box(c, x * S + 1, y * S + 1, S - 2, S - 2, '#ffd24a'); write(c, '★', (x + .5) * S, (y + .5) * S, 14, '#7a4d00'); box(c, x * S, y * S - 4, S * gold.left / 7, 3, '#ffe08a'); }
    } };
}

function vault() {
  let pad = 210, balls, bricks, drops = [], level = 1, hold = 0, wide = 0, slow = 0, combo = 0, laser = 0, shots = [], reload = 0;
  const BW = 47, BH = 18, cols = ['#c98a55', '#c9d1dc', '#f6d365'];
  const power = { wide: ['W', '#4f8cff', 'Wide paddle'], multi: ['M', '#d6336c', 'Multiball'], slow: ['S', '#2ecc71', 'Slow ball'], life: ['+', '#ff5d5d', 'Extra life'], laser: ['L', '#e38b16', 'Lasers: press Space'] };
  const serve = () => { balls = [{ x: pad, y: 382, vx: 0, vy: 0 }]; drops = []; shots = []; wide = slow = combo = laser = 0; };
  // each level has its own shape; higher rows take more hits
  const shapes = [() => true, (x, y) => (x + y) % 2 === 0 || y === 0, (x, y) => x >= y / 2 && x < 8 - y / 2, x => x !== 2 && x !== 5];
  const fill = () => {
    bricks = [];
    for (let y = 0; y < 5; y++) for (let x = 0; x < 8; x++) if (shapes[(level - 1) % 4](x, y)) bricks.push({ x: 6 + x * 51, y: 46 + y * 22, hp: y === 0 ? Math.min(3, 1 + Math.ceil(level / 2)) : y < 3 && level > 1 ? 2 : 1, tnt: y > 0 && Math.random() < .07 });
  };
  const launch = () => { for (const b of balls) if (!b.vy) { const s = 270 + level * 20; b.vx = s * .45; b.vy = -s * .89; beep(500, .1); }
    if (laser > 0 && reload <= 0) { reload = .25; shots.push({ x: pad - half() + 6, y: 390 }, { x: pad + half() - 6, y: 390 }); beep(900, .06, 'sawtooth', .5); } };
  const half = () => wide > 0 ? 62 : 40;
  fill(); serve();
  return { score: 0, lives: 3, over: false,
    key(k) { if (k === 'space' || k === 'up') launch(); },
    hold(k, down) { if (k === 'left') hold = down ? -1 : hold < 0 ? 0 : hold; if (k === 'right') hold = down ? 1 : hold > 0 ? 0 : hold; },
    point(x) { pad = x; }, tap: launch,
    step(dt) {
      wide -= dt; slow -= dt; laser -= dt; reload -= dt;
      // damages a brick; TNT takes its neighbours with it
      const smash = k => {
        if (!bricks.includes(k) || --k.hp > 0) return;
        bricks.splice(bricks.indexOf(k), 1); burst(k.x + BW / 2, k.y + BH / 2, k.tnt ? '#ff7a30' : '#f6d365', k.tnt ? 26 : 8);
        if (k.tnt) { fx.shake = 8; beep(120, .3, 'sawtooth', .4); for (const o of bricks.filter(o => Math.abs(o.x - k.x) <= 52 && Math.abs(o.y - k.y) <= 23)) { this.score += 10; o.hp = 1; smash(o); } }
        if (Math.random() < .14) { const kinds = ['wide', 'multi', 'slow', 'laser', 'life']; drops.push({ x: k.x + BW / 2, y: k.y, kind: kinds[rand(Math.random() < .12 ? 5 : 4)] }); }
      };
      for (const q of shots) {
        q.y -= 520 * dt;
        const k = bricks.find(k => q.x > k.x && q.x < k.x + BW && q.y < k.y + BH && q.y > k.y - 12);
        if (k) { q.y = -1; this.score += 10; smash(k); }
      }
      shots = shots.filter(q => q.y > 0);
      pad = Math.max(half(), Math.min(W - half(), pad + hold * 420 * dt));
      const rate = slow > 0 ? .65 : 1;
      for (const b of balls) {
        if (!b.vy) { b.x = pad; continue; }
        // small sub-steps so a fast ball cannot skip through anything
        const n = Math.ceil(Math.hypot(b.vx, b.vy) * dt / 4) || 1;
        for (let s = 0; s < n; s++) {
          const ox = b.x;
          b.x += b.vx * dt * rate / n; b.y += b.vy * dt * rate / n;
          if (b.x < 6 || b.x > W - 6) { b.vx *= -1; b.x = Math.max(6, Math.min(W - 6, b.x)); }
          if (b.y < 6) { b.vy = Math.abs(b.vy); b.y = 6; }
          if (b.vy > 0 && b.y > 388 && b.y < 402 && Math.abs(b.x - pad) < half() + 6) {
            // where it lands on the paddle sets the angle, the speed stays the same
            const speed = Math.hypot(b.vx, b.vy), a = Math.max(-1, Math.min(1, (b.x - pad) / half())) * 1.1;
            b.vx = speed * Math.sin(a); b.vy = -speed * Math.cos(a); combo = 0; beep(330, .06);
          }
          const i = bricks.findIndex(k => b.x > k.x - 6 && b.x < k.x + BW + 6 && b.y > k.y - 6 && b.y < k.y + BH + 6);
          if (i < 0) continue;
          const k = bricks[i];
          if (ox <= k.x - 6 || ox >= k.x + BW + 6) b.vx *= -1; else b.vy *= -1;
          b.x = ox; b.y += b.vy * dt * rate / n;
          combo++; this.score += 10 * Math.min(combo, 5); beep(520 + combo * 40, .06);
          if (combo > 2) pop(`x${Math.min(combo, 5)}`, k.x + BW / 2, k.y, '#ffe08a');
          smash(k);
        }
      }
      for (const p of drops) {
        p.y += 110 * dt;
        if (p.y < 386 || p.y > 406 || Math.abs(p.x - pad) > half() + 10) continue;
        p.gone = true; pop(power[p.kind][2], pad, 370, power[p.kind][1]); beep(600, .2, 'triangle', 2);
        if (p.kind === 'wide') wide = 12;
        if (p.kind === 'slow') slow = 8;
        if (p.kind === 'laser') laser = 8;
        if (p.kind === 'life') this.lives++;
        if (p.kind === 'multi' && balls.length < 6) { const b = balls.find(b => b.vy); if (b) balls.push({ ...b, vx: -b.vx }, { ...b, vx: b.vx * .4 }); }
      }
      drops = drops.filter(p => !p.gone && p.y < H);
      if (!bricks.length) { level++; this.score += 250; fill(); serve(); pop(`Vault ${level}  +250`, W / 2, 230, '#ffe08a', 24); beep(440, .4, 'triangle', 2); return; }
      balls = balls.filter(b => b.y <= H);
      if (!balls.length) { fx.shake = 8; beep(180, .4, 'sawtooth', .4); if (--this.lives <= 0) this.over = true; else serve(); }
    },
    draw(c) {
      box(c, 0, 0, W, H, '#12161f');
      for (let x = 0; x < W; x += 42) box(c, x, 0, 1, H, '#ffffff08');
      for (const b of bricks) { box(c, b.x, b.y, BW, BH, cols[b.hp - 1]); box(c, b.x + 4, b.y + 4, BW - 8, 2, '#ffffff88'); box(c, b.x, b.y + BH - 3, BW, 3, '#0004'); if (b.tnt) { box(c, b.x + 8, b.y + 3, BW - 16, BH - 6, '#c0392b'); write(c, 'TNT', b.x + BW / 2, b.y + BH / 2, 10); } }
      for (const q of shots) box(c, q.x - 1.5, q.y, 3, 12, '#ffb020');
      for (const p of drops) { disc(c, p.x, p.y, 9, power[p.kind][1]); write(c, power[p.kind][0], p.x, p.y, 11); }
      box(c, pad - half(), 394, half() * 2, 10, wide > 0 ? '#4f8cff' : '#ff5d5d'); box(c, pad - half() + 4, 396, half() * 2 - 8, 2, '#ffffff66');
      for (const b of balls) disc(c, b.x, b.y, 6, slow > 0 ? '#8ff0c0' : '#fff');
      write(c, `Vault ${level}`, W / 2, 24, 13, '#ffffff77');
    } };
}

const games = {
  getaway: ['Getaway Grid', getaway, 'Grab the cash, dodge the LSPD. Bribes turn the tables.', 'Arrows or WASD to steer, hold Space for nitro', '#e38b16'],
  gull: ['Del Perro Gull', gull, 'Flap a hungry gull between the towers.', 'Space, up arrow or click to flap', '#2f7df6'],
  convoy: ['Alamo Convoy', convoy, 'Collect crates and grow your smuggling convoy.', 'Arrows or WASD to steer, hold Space to rush for double pay', '#8a6a43'],
  vault: ['Union Vault Breaker', vault, 'Smash through the gold bars.', 'Mouse or arrows to move, Space or click to launch', '#a259ff'],
};

const MEDALS = { getaway: [1500, 4000, 8000], gull: [10, 25, 50], convoy: [100, 250, 500], vault: [600, 1800, 4000] };
const medal = (id, score) => ['', 'Bronze', 'Silver', 'Gold'][MEDALS[id].filter(n => score >= n).length];
let running;
const KEYS = { ArrowUp: 'up', ArrowDown: 'down', ArrowLeft: 'left', ArrowRight: 'right', w: 'up', s: 'down', a: 'left', d: 'right', ' ': 'space', p: 'pause', m: 'mute', Enter: 'enter' };
const press = down => e => {
  const k = KEYS[e.key] || KEYS[e.key.toLowerCase()];
  if (!k || app !== 'games' || !running || $('laptop').hidden) return;
  e.preventDefault(); running.input(k, down);
};
addEventListener('keydown', press(true));
addEventListener('keyup', press(false));

function play(body, id) {
  const [name, make, about, hint, colour] = games[id];
  const key = `best-${id}-${data.id}`;
  let game, state, best = load(key, 0), last = 0, record = false, ended = 0, shown;
  const canvas = el('canvas', { width: W, height: H });
  const c = canvas.getContext('2d');
  const reset = () => { newFx(); game = make(); state = 'ready'; };
  const act = () => { if (state !== 'over') state = 'play'; else if (performance.now() - ended > 700) reset(); };
  const pause = () => { if (state === 'play') state = 'paused'; else if (state === 'paused') state = 'play'; };
  const mute = () => save('mute', muted = !muted);
  const me = running = { input(k, down) {
    if (!down) return game.hold?.(k, false);
    if (k === 'mute') return mute();
    if (k === 'pause') return pause();
    if (state !== 'play') { if (state === 'over' && k !== 'space' && k !== 'enter') return; act(); if (state !== 'play') return; }
    game.key(k); game.hold?.(k, true);
  } };
  // converts the mouse position into game pixels
  canvas.onpointermove = e => { const r = canvas.getBoundingClientRect(); game.point?.((e.clientX - r.left) * W / r.width); };
  canvas.onpointerdown = e => { act(); canvas.onpointermove(e); game.tap?.(); };

  // score bar
  const stat = label => { const value = el('b'); return [el('div', { className: 'gm-stat' }, el('small', { textContent: label }), value), value]; };
  const [scoreBox, score] = stat('Score'), [bestBox, top] = stat('Best'), [livesBox, lives] = stat('Lives');
  lives.className = 'gm-lives';
  const tool = (text, run) => { const b = btn(text, () => { b.blur(); run(); }); return b; };
  const pauseBtn = tool('Pause', pause), muteBtn = tool('Sound on', mute);
  const goal = el('small'), fill = el('b');
  const card = el('div', { className: 'gm-card' }), veil = el('div', { className: 'gm-veil' }, card);
  veil.onpointerdown = e => { if (!e.target.closest('button')) act(); };

  const overlay = () => {
    const won = medal(id, game.score);
    veil.hidden = state === 'play';
    if (state === 'ready') card.replaceChildren(el('h1', { textContent: name }), el('p', { textContent: about }), el('small', { textContent: hint }), tool('Start', act));
    if (state === 'paused') card.replaceChildren(el('h1', { textContent: 'Paused' }), tool('Resume', act), tool('Restart', () => { reset(); }));
    if (state === 'over') card.replaceChildren(el('h1', { textContent: record ? 'New best!' : 'Game over' }), el('strong', { textContent: game.score }),
      el('span', { className: 'gm-medal ' + won.toLowerCase(), textContent: won ? `${won} medal` : 'No medal yet' }), tool('Play again', act), tool('All games', () => open('games')));
    card.querySelector('button')?.classList.add('gm-go');
  };
  const hud = () => {
    score.textContent = game.score; top.textContent = Math.max(best, game.score);
    livesBox.hidden = game.lives === undefined;
    if (!livesBox.hidden) lives.textContent = '♥'.repeat(Math.max(0, game.lives)) || '0';
    const marks = MEDALS[id], next = marks.findIndex(m => Math.max(best, game.score) < m);
    goal.textContent = next < 0 ? 'Gold medal earned' : `Next: ${['Bronze', 'Silver', 'Gold'][next]} at ${marks[next]}`;
    fill.style.width = `${next < 0 ? 100 : Math.min(100, game.score / marks[next] * 100)}%`;
    pauseBtn.textContent = state === 'paused' ? 'Resume' : 'Pause';
    pauseBtn.disabled = state === 'ready' || state === 'over';
    muteBtn.textContent = muted ? 'Sound off' : 'Sound on';
    if (shown !== state) { shown = state; overlay(); }
  };
  const frame = ms => {
    if (!canvas.isConnected || running !== me) return;
    const dt = Math.min((ms - last) / 1000 || 0, .033); last = ms;
    if ($('laptop').hidden && state === 'play') state = 'paused';
    if (state === 'play') {
      game.step(dt);
      if (game.over) { state = 'over'; ended = performance.now(); record = game.score > best; if (record) { save(key, best = game.score); beep(520, .5, 'triangle', 2); } }
    }
    stepFx(state === 'paused' ? 0 : dt);
    c.save(); if (fx.shake) c.translate((Math.random() - .5) * fx.shake, (Math.random() - .5) * fx.shake);
    game.draw(c); drawFx(c); c.restore();
    hud();
    requestAnimationFrame(frame);
  };
  reset();
  const view = el('div', { className: 'gm' },
    el('div', { className: 'gm-top' }, tool('‹ Games', () => open('games')), el('h2', { textContent: name }), scoreBox, bestBox, livesBox),
    el('div', { className: 'gm-stage' }, canvas, veil),
    el('div', { className: 'gm-bottom' }, el('div', { className: 'gm-goal' }, goal, el('div', { className: 'gm-track' }, fill)), el('small', { textContent: hint }), pauseBtn, muteBtn));
  view.style.setProperty('--game', colour);
  body.append(view);
  requestAnimationFrame(frame);
}

// ---------- the arcade lobby ----------
const sky = (c, w, h, top, low) => { const g = c.createLinearGradient(0, 0, 0, h); g.addColorStop(0, top); g.addColorStop(1, low); box(c, 0, 0, w, h, g); };
// animated cover art: the action sits on the right so the title has room on the left
const art = {
  getaway(c, w, h, t) {
    sky(c, w, h, '#11162a', '#2a1d35');
    for (let x = 10; x < w; x += h * .42) for (let y = 0; y < h; y += h * .5) box(c, x, y + (y ? h * .14 : 0), h * .34, h * .34, '#ffffff0a');
    const road = h * .58; box(c, 0, road - h * .11, w, h * .22, '#07090f');
    for (let x = 0; x < w + 60; x += 60) box(c, x - (t * 180) % 60, road - 1, 28, 3, '#e8c34a88');
    c.save(); c.translate(w * .8, road); c.scale(h / 90, h / 90); car(c, 0, Math.sin(t * 9) * .4, [1, 0], '#ff9d2e'); car(c, -34, Math.sin(t * 2) * 3, [1, 0], '#f4f6fb', true, t); c.restore();
    for (let i = 0; i < 9; i++) { const x = w - ((t * 90 + i * w / 9) % w), y = h * .22 + Math.sin(t * 3 + i * 2) * h * .08; box(c, x, y, h * .1, h * .05, '#5fd17c'); }
  },
  gull(c, w, h, t) {
    sky(c, w, h, '#2d2f7a', '#ff9e6d'); disc(c, w * .72, h * .62, h * .22, '#ffd27a');
    for (let i = 0; i < 16; i++) { const bw = w / 14, x = (((i * w / 12 - t * 40) % (w * 1.3)) + w * 1.3) % (w * 1.3) - bw, bh = h * (.2 + (i * 37 % 10) / 28); box(c, x, h - bh, bw * .8, bh, '#232544'); for (let y = h - bh + 8; y < h - 6; y += 14) box(c, x + bw * .2, y, 4, 6, '#ffd98a'); }
    const x = w * .74, y = h * .36 + Math.sin(t * 3) * h * .07, r = h * .09, f = Math.sin(t * 12) * r * 1.3;
    disc(c, x, y, r, '#fff'); disc(c, x + r * .45, y - r * .25, r * .16, '#111'); box(c, x + r * .8, y, r, r * .35, '#ffb020');
    c.strokeStyle = '#c3cbdc'; c.lineWidth = r * .45; c.lineCap = 'round'; c.beginPath(); c.moveTo(x - r * .3, y); c.lineTo(x - r * 1.8, y + f); c.stroke();
  },
  convoy(c, w, h, t) {
    sky(c, w, h, '#f0a65a', '#7b5330'); disc(c, w * .85, h * .2, h * .12, '#fff1c2');
    c.fillStyle = '#5d3f2a'; c.beginPath(); c.moveTo(0, h); for (let x = 0; x <= w; x += w / 8) c.lineTo(x, h * (.5 + (x / w * 8 % 2) * .1)); c.lineTo(w, h); c.fill();
    const size = h * .13;
    for (let i = 0; i < 6; i++) { const x = w * .9 - i * size * 1.15, y = h * .68 + Math.sin(t * 4 - i * .7) * h * .04; box(c, x, y, size, size, i ? ['#c8552d', '#2d7fc8', '#d9a62e'][i % 3] : '#eef1f7'); disc(c, x + size * .25, y + size, size * .18, '#15100c'); disc(c, x + size * .75, y + size, size * .18, '#15100c'); }
  },
  vault(c, w, h, t) {
    sky(c, w, h, '#1b1230', '#0b0d14');
    for (let i = 0; i < 24; i++) { const x = w * .52 + (i % 6) * w * .075, y = h * .1 + Math.floor(i / 6) * h * .11; box(c, x, y, w * .065, h * .08, ['#f6d365', '#e8b64a', '#c9d1dc', '#c98a55'][Math.floor(i / 6)]); box(c, x + 4, y + 4, w * .065 - 8, 2, '#ffffff88'); }
    const x = w * .74 + Math.sin(t * 2) * w * .16, y = h * .55 + Math.abs(Math.sin(t * 3.3)) * h * .28;
    disc(c, x, y, h * .035, '#fff'); box(c, x - w * .06, h * .89, w * .12, h * .045, '#ff5d5d');
  },
};

let picked = 'getaway';
apps.games = { name: 'Games', about: 'Four Los Santos arcade games', colour: '#d6336c', icon: 'M7 8h10a5 5 0 014 8c-1 3-4 2-5 0H8c-1 2-4 3-5 0a5 5 0 014-8zM8 10v4M6 12h4M16 11h0M18 13h0', draw: body => {
  running = null;
  const hero = el('canvas'), info = el('div', { className: 'arc-info' }), shelf = el('div', { className: 'arc-shelf' });
  const best = id => load(`best-${id}-${data.id}`, 0);
  const select = id => {
    picked = id;
    const [name, , about, hint, colour] = games[id];
    const go = btn('Play now', () => { $('body').replaceChildren(); play($('body'), id); }, 'arc-play');
    info.replaceChildren(el('h1', { textContent: name }), el('p', { textContent: about }), el('small', { textContent: hint }),
      el('div', { className: 'row' }, go, el('div', { className: 'arc-best' }, el('small', { textContent: 'Your best' }), el('b', { textContent: best(id) }))));
    info.parentElement?.style.setProperty('--game', colour);
    for (const t of shelf.children) t.classList.toggle('on', t.dataset.id === id);
  };
  for (const [id, [name, , , , colour]] of Object.entries(games)) {
    const cover = el('canvas', { width: 440, height: 220 }); art[id](cover.getContext('2d'), 440, 220, 1.3);
    const tile = btn('', () => select(id), 'arc-tile');
    tile.dataset.id = id; tile.style.setProperty('--game', colour);
    tile.append(cover, el('b', { textContent: name }), el('small', { textContent: `Best ${best(id)}` + (medal(id, best(id)) ? ` · ${medal(id, best(id))}` : '') }));
    shelf.append(tile);
  }
  const stage = el('div', { className: 'arc-hero' }, hero, info);
  body.append(el('div', { className: 'arc' }, stage, shelf));
  select(picked);
  const frame = ms => {
    if (!hero.isConnected) return;
    if (!$('laptop').hidden) {
      const w = hero.clientWidth, h = hero.clientHeight;
      if (hero.width !== w || hero.height !== h) { hero.width = w; hero.height = h; }
      art[picked](hero.getContext('2d'), w, h, ms / 1000);
    }
    requestAnimationFrame(frame);
  };
  requestAnimationFrame(frame);
} };
}

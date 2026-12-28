'use strict';

const RES = typeof GetParentResourceName === 'function' ? GetParentResourceName() : 'kv-clothing';
const post = (name, data = {}) =>
    fetch(`https://${RES}/${name}`, { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(data) })
        .then((r) => r.json()).catch(() => null);
const $ = (s, root = document) => root.querySelector(s);
const el = (tag, cls, html) => {
    const e = document.createElement(tag);
    if (cls) e.className = cls;
    if (html != null) e.textContent = html;
    return e;
};

const SECTIONS = [['full', 'Full body'], ['head', 'Head'], ['torso', 'Torso'], ['legs', 'Legs'], ['feet', 'Feet']];

const S = {
    cats: [], cat: 0, mode: 'shop', price: 0, canCancel: true, section: 'full',
    values: {}, limits: {}, rows: {}, busy: new Set(), queued: new Map(), pose: null,
};
const app = $('#app');

/* ---------- controls ---------- */
function shown(id, v) {
    const lim = S.limits[id];
    return lim.min === -1 && v === -1 ? 'None' : String(v);
}
function paint(id) {
    const r = S.rows[id];
    if (!r) return;
    const lim = S.limits[id], v = S.values[id];
    r.max.textContent = `/ ${lim.max}`;
    if (r.sw) [...r.sw.children].forEach((b, i) => b.classList.toggle('on', i === v));
    if (document.activeElement !== r.input) r.input.value = shown(id, v);   // don't overwrite while typing
    r.row.classList.toggle('off', lim.max <= lim.min);
}
// typed number: clamp to the allowed range (type "none" or -1 where None exists)
function parseTyped(id, text) {
    const lim = S.limits[id];
    const raw = text.trim().toLowerCase();
    if (raw === 'none' && lim.min === -1) return -1;
    const n = parseInt(raw, 10);
    if (Number.isNaN(n)) return null;
    return Math.max(lim.min, Math.min(lim.max, n));
}
async function change(id, value) {
    S.values[id] = value;
    paint(id);
    if (S.busy.has(id)) { S.queued.set(id, value); return; }
    S.busy.add(id);
    let v = value;
    for (;;) {
        const res = await post('change', { id, value: v });
        (res && res.updates || []).forEach((u) => {
            if (!S.limits[u.id]) return;
            S.limits[u.id].max = u.max;
            S.values[u.id] = u.value;
            paint(u.id);
        });
        if (S.queued.has(id)) { v = S.queued.get(id); S.queued.delete(id); continue; }
        break;
    }
    S.busy.delete(id);
}
function stepSize(id) {
    // style / colour pickers always go one by one, so no clothing (addon packs included) gets skipped
    if (/^(c:\d+:[dt]|p:\d+:[dt]|h:s|o:\d+:s|e:c)$/.test(id)) return 1;
    const lim = S.limits[id];
    return lim.max - lim.min > 60 ? 5 : 1;
}
function step(id, dir) {
    const lim = S.limits[id];
    if (lim.max <= lim.min) return;
    let v = S.values[id] + dir * stepSize(id);
    if (v > lim.max) v = dir > 0 && S.values[id] < lim.max ? lim.max : lim.min;
    if (v < lim.min) v = dir < 0 && S.values[id] > lim.min ? lim.min : lim.max;
    change(id, v);
}
// click = one step, hold = keeps going
function holdStep(btn, id, dir) {
    let t1 = 0, t2 = 0;
    const stop = () => { clearTimeout(t1); clearInterval(t2); };
    btn.addEventListener('mousedown', () => {
        step(id, dir);
        t1 = setTimeout(() => { t2 = setInterval(() => step(id, dir), 90); }, 380);
    });
    ['mouseup', 'mouseleave', 'blur'].forEach((ev) => btn.addEventListener(ev, stop));
    btn.addEventListener('keydown', (e) => { if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); step(id, dir); } });
}
function makeControl(c) {
    const row = el('div', 'ctl');
    const label = el('span', 'ctl-label', c.label);
    const dec = el('button', 'arr', '‹'), inc = el('button', 'arr', '›');
    dec.type = inc.type = 'button';
    dec.setAttribute('aria-label', `Previous ${c.label}`);
    inc.setAttribute('aria-label', `Next ${c.label}`);
    const out = document.createElement('output');
    const input = document.createElement('input');
    input.type = 'text';
    input.className = 'num';
    input.inputMode = 'numeric';
    input.autocomplete = 'off';
    input.spellcheck = false;
    input.setAttribute('aria-label', `${c.label} number`);
    const max = el('span', 'max');
    out.append(input, max);

    input.addEventListener('focus', () => input.select());
    // apply while typing as long as the number is already in range (instant preview)
    input.addEventListener('input', () => {
        const lim = S.limits[c.id], n = parseInt(input.value.trim(), 10);
        if (!Number.isNaN(n) && n >= lim.min && n <= lim.max && n !== S.values[c.id]) change(c.id, n);
    });
    // leaving the box (Enter / click away) clamps and applies what was typed
    input.addEventListener('blur', () => {
        const n = parseTyped(c.id, input.value);
        if (n !== null && n !== S.values[c.id]) change(c.id, n);
        paint(c.id);
    });
    input.addEventListener('keydown', (e) => {
        e.stopPropagation();   // typing must not trigger menu shortcuts (Escape would close the menu)
        if (e.key === 'Enter') { e.preventDefault(); input.blur(); }
        else if (e.key === 'Escape') { input.value = shown(c.id, S.values[c.id]); input.blur(); }
        else if (e.key === 'ArrowUp') { e.preventDefault(); step(c.id, 1); input.select(); }
        else if (e.key === 'ArrowDown') { e.preventDefault(); step(c.id, -1); input.select(); }
    });

    holdStep(dec, c.id, -1);
    holdStep(inc, c.id, 1);
    row.append(label, dec, out, inc);
    S.rows[c.id] = { row, out, input, max };

    // optional colour palette: click a swatch to pick that colour
    if (Array.isArray(c.swatches) && c.swatches.length) {
        const sw = el('div', 'swatches');
        c.swatches.forEach((hex, i) => {
            const b = el('button', 'sw');
            b.type = 'button';
            b.style.background = `#${hex}`;
            b.title = `${c.label} ${i}`;
            b.setAttribute('aria-label', `${c.label} ${i}`);
            b.addEventListener('click', () => change(c.id, i));
            sw.append(b);
        });
        S.rows[c.id].sw = sw;
        const wrap = el('div', 'ctl-wrap');
        wrap.append(row, sw);
        paint(c.id);
        return wrap;
    }

    paint(c.id);
    return row;
}

/* ---------- categories ---------- */
function renderCats() {
    const nav = $('#cats');
    nav.innerHTML = '';
    S.cats.forEach((c, i) => {
        const b = el('button', i === S.cat ? 'on' : '', c.label);
        b.type = 'button';
        b.onclick = () => selectCat(i);
        nav.append(b);
    });
}
function renderControls() {
    const box = $('#controls');
    box.innerHTML = '';
    box.scrollTop = 0;
    S.rows = {};
    S.cats[S.cat].controls.forEach((c) => {
        if (c.title) {
            box.append(el('div', 'ctl-title', c.title));
            if (c.hint) box.append(el('div', 'ctl-hint', c.hint));
        } else {
            box.append(makeControl(c));
        }
    });
}
function setSection(name, tell) {
    S.section = name;
    document.querySelectorAll('#pills button').forEach((b) => b.classList.toggle('on', b.dataset.name === name));
    if (tell) post('section', { name });
}
function selectCat(i) {
    S.cat = i;
    renderCats();
    renderControls();
    setSection(S.cats[i].camera, true);
}

function openMenu(d) {
    S.cats = d.cats; S.cat = 0; S.mode = d.mode; S.price = d.price || 0; S.canCancel = !!d.canCancel;
    S.values = {}; S.limits = {}; S.busy.clear(); S.queued.clear();
    S.cats.forEach((c) => c.controls.forEach((x) => {
        if (x.title) return;
        S.values[x.id] = x.value;
        S.limits[x.id] = { min: x.min, max: x.max };
    }));

    $('#title').textContent = d.title;
    $('#sub').textContent = d.sub;
    $('#err').textContent = '';
    const save = $('#saveBtn');
    save.disabled = false;
    save.textContent = d.mode === 'creator' ? 'Confirm and continue' : (S.price > 0 ? `Save for $${S.price.toLocaleString('en-US')}` : 'Save');
    $('#cancelBtn').classList.toggle('hidden', !S.canCancel);
    $('footer', $('#menu')).classList.toggle('solo', !S.canCancel);

    const pills = $('#pills');
    pills.innerHTML = '';
    SECTIONS.forEach(([name, label]) => {
        const b = el('button', '', label);
        b.type = 'button'; b.dataset.name = name;
        b.onclick = () => setSection(name, true);
        pills.append(b);
    });

    renderSide(d.turns || [], d.poses || []);
    renderCats();
    renderControls();
    setSection(d.section, false);
    app.classList.remove('hidden');
}

/* ---------- side panel: rotate + poses ---------- */
function renderSide(turns, poses) {
    S.pose = null;
    const t = $('#turns'), p = $('#poses');
    t.innerHTML = '';
    p.innerHTML = '';
    turns.forEach((x) => {
        const b = el('button', '', x.label);
        b.type = 'button';
        b.onclick = () => post('turn', { deg: x.deg });
        t.append(b);
    });
    const buttons = {};
    const paintPose = () => Object.keys(buttons).forEach((id) => buttons[id].classList.toggle('on', id === S.pose));
    poses.forEach((x) => {
        const b = el('button', '', x.label);
        b.type = 'button';
        b.onclick = () => {
            S.pose = S.pose === x.id ? null : x.id;   // click the active pose again to stop it
            post('pose', { id: S.pose });
            paintPose();
        };
        buttons[x.id] = b;
        p.append(b);
    });
    const relax = el('button', 'relax', 'Relax');
    relax.type = 'button';
    relax.onclick = () => { S.pose = null; post('pose', { id: null }); paintPose(); };
    p.append(relax);
}

/* ---------- buttons ---------- */
$('#saveBtn').onclick = () => {
    const b = $('#saveBtn');
    if (b.disabled) return;
    b.disabled = true;
    b.textContent = 'Saving…';
    $('#err').textContent = '';
    post('save');
};
$('#cancelBtn').onclick = () => { if (S.canCancel) post('close'); };
window.addEventListener('keydown', (e) => {
    if (e.key === 'Escape' && S.canCancel && !app.classList.contains('hidden')) post('close');
});

/* ---------- turn around / zoom ---------- */
let dragX = null;
$('#stage').addEventListener('mousedown', (e) => (dragX = e.clientX));
window.addEventListener('mouseup', () => (dragX = null));
window.addEventListener('mousemove', (e) => {
    if (dragX === null) return;
    post('rotate', { dx: e.clientX - dragX });
    dragX = e.clientX;
});
$('#stage').addEventListener('wheel', (e) => post('zoom', { dir: Math.sign(e.deltaY) }));

/* ---------- messages from Lua ---------- */
window.addEventListener('message', ({ data: d }) => {
    switch (d.action) {
        case 'open': openMenu({ ...d, cats: d.categories }); break;
        case 'close': app.classList.add('hidden'); break;
        case 'saveFailed': {
            const b = $('#saveBtn');
            b.disabled = false;
            b.textContent = S.mode === 'creator' ? 'Confirm and continue' : (S.price > 0 ? `Save for $${S.price.toLocaleString('en-US')}` : 'Save');
            $('#err').textContent = d.text || 'Could not save.';
            break;
        }
    }
});

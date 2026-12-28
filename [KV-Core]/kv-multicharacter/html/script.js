'use strict';

const RES = typeof GetParentResourceName === 'function' ? GetParentResourceName() : 'kv-multicharacter';
const post = (name, data = {}) =>
    fetch(`https://${RES}/${name}`, { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(data) }).catch(() => {});
const $ = (s, root = document) => root.querySelector(s);
const el = (tag, cls, html) => {
    const e = document.createElement(tag);
    if (cls) e.className = cls;
    if (html != null) e.innerHTML = html;
    return e;
};
const esc = (s) => String(s ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));

const PLANE = '<svg viewBox="0 0 24 24" fill="currentColor"><path d="M21 16v-2l-8-5V3.5a1.5 1.5 0 0 0-3 0V9l-8 5v2l8-2.5V19l-2 1.5V22l3.5-1 3.5 1v-1.5L13 19v-5.5z"/></svg>';
const MONTHS = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
const NATIONS = ['British', 'American', 'Irish', 'Scottish', 'Welsh', 'Canadian', 'Australian', 'French', 'German', 'Spanish', 'Italian', 'Polish', 'Portuguese', 'Dutch', 'Swedish', 'Norwegian', 'Greek', 'Turkish', 'Brazilian', 'Mexican', 'Jamaican', 'Nigerian', 'South African', 'Indian', 'Pakistani', 'Chinese', 'Japanese', 'Korean', 'Russian', 'Ukrainian'];
const STEPS = [
    ['Passport', 'Tell us who is travelling.'],
    ['Check-in', 'Check the details before you board.'],
];

const S = { chars: [], max: 3, allowDelete: true, selected: null, armed: null, step: 0, draft: null, creating: false };
const app = $('#app'), cine = $('#cine');

/* ---------- helpers ---------- */
const money = (n) => '$' + Math.round(Number(n) || 0).toLocaleString('en-US');
function ago(ms) {
    if (!ms) return 'just now';
    const m = Math.floor((Date.now() - ms) / 60000);
    if (m < 1) return 'just now';
    if (m < 60) return `${m} min ago`;
    const h = Math.floor(m / 60);
    if (h < 24) return `${h} hr ago`;
    const d = Math.floor(h / 24);
    if (d < 30) return `${d} day${d > 1 ? 's' : ''} ago`;
    return `${Math.floor(d / 30)} mo ago`;
}
function barcode(seed, h = 28) {
    let s = 0;
    for (const ch of String(seed)) s = (s * 31 + ch.charCodeAt(0)) >>> 0;
    const rnd = () => (s = (s * 1664525 + 1013904223) >>> 0) / 4294967296;
    let x = 0, bars = '';
    while (x < 118) {
        const w = 1 + Math.floor(rnd() * 3);
        if (rnd() > 0.35) bars += `<rect x="${x}" y="0" width="${w}" height="${h}"/>`;
        x += w + 1 + Math.floor(rnd() * 2);
    }
    return `<svg viewBox="0 0 120 ${h}" preserveAspectRatio="none" fill="currentColor">${bars}</svg>`;
}
function ticket(c) {
    const third = c.third || ['Last seen', `${esc(c.location || 'Los Santos')}, ${ago(c.last)}`];
    return `<div class="ticket">
        <div class="t-main">
            <div class="t-top"><span class="logo">KV</span><span>Boarding pass</span></div>
            <div class="t-name">${esc(c.firstname)} ${esc(c.lastname)}</div>
            <dl class="t-grid">
                <div><dt>Occupation</dt><dd>${esc(c.job)}</dd></div>
                <div><dt>Cash</dt><dd>${money(c.cash)}</dd></div>
                <div><dt>${third[0]}</dt><dd>${third[1]}</dd></div>
            </dl>
        </div>
        <div class="t-perf"></div>
        <div class="t-stub"><div><div class="seat">${c.cid}A</div><div class="seat-l">Seat</div></div>${barcode(c.citizenid)}</div>
    </div>`;
}

/* ---------- character select ---------- */
function showSelect() {
    $('#create').classList.add('hidden');
    $('#select').classList.remove('hidden');
    renderSelect();
}
function renderSelect() {
    const list = $('#passes');
    list.innerHTML = '';
    S.chars.forEach((c, i) => {
        const p = el('div', 'pass' + (c.citizenid === S.selected ? ' sel' : ''), ticket(c));
        p.style.setProperty('--i', i);
        p.dataset.id = c.citizenid;
        p.onclick = () => selectChar(c.citizenid);
        list.append(p);
    });
    for (let i = S.chars.length; i < S.max; i++) {
        const s = el('button', 'slot', `<div class="plus">+</div><div><strong>Check in a new passenger</strong><span>Seat ${i + 1} of ${S.max} is free</span></div>`);
        s.style.setProperty('--i', i);
        s.onclick = startCreate;
        list.append(s);
    }
    $('#seatCount').textContent = `${S.chars.length} of ${S.max} seats taken`;
    renderActions();
}
function selectChar(id) {
    S.selected = id;
    S.armed = null;
    document.querySelectorAll('.pass').forEach((p) => p.classList.toggle('sel', p.dataset.id === id));
    post('preview', { citizenid: id });
    renderActions();
}
function renderActions() {
    const a = $('#actions');
    a.innerHTML = '';
    const c = S.chars.find((x) => x.citizenid === S.selected);
    if (!c) {
        a.append(el('p', 'hint', S.chars.length ? 'Pick a boarding pass to continue, or check in someone new.' : ''));
        return;
    }
    const play = el('button', 'btn primary', `${PLANE}<span>Continue as ${esc(c.firstname)}</span>`);
    play.onclick = () => { play.disabled = true; post('play', { citizenid: c.citizenid }); };
    a.append(play);
    if (S.allowDelete) {
        const armed = S.armed === c.citizenid;
        const del = el('button', 'btn text danger' + (armed ? ' armed' : ''), armed ? 'Click again to delete this passenger forever' : 'Delete passenger');
        del.onclick = () => {
            if (S.armed === c.citizenid) { post('delete', { citizenid: c.citizenid }); S.armed = null; S.selected = null; return; }
            S.armed = c.citizenid;
            renderActions();
            setTimeout(() => { if (S.armed === c.citizenid) { S.armed = null; renderActions(); } }, 4000);
        };
        a.append(del);
    }
}

/* ---------- character creator ---------- */
function newDraft() {
    const yr = new Date().getFullYear();
    return {
        firstname: '', lastname: '', day: 1, month: 1, year: Math.min(1995, yr - 18), gender: 0, nationality: 'British',
    };
}
let raf = 0;
function pushPreview() {
    if (raf) return;
    raf = requestAnimationFrame(() => {
        raf = 0;
        post('preview', { draft: true, gender: S.draft.gender });
    });
}
function startCreate() {
    S.draft = newDraft();
    S.step = 0;
    $('#select').classList.add('hidden');
    $('#create').classList.remove('hidden');
    renderCreate();
    pushPreview();
}
function setP(inp) {
    inp.style.setProperty('--p', ((inp.value - inp.min) / ((inp.max - inp.min) || 1)) * 100 + '%');
}
function renderPath() {
    const path = $('#path');
    path.innerHTML = '<div class="fill"></div>';
    STEPS.forEach(([name], i) => {
        const cls = i < S.step ? 'done' : i === S.step ? 'on' : '';
        path.append(el('div', `node ${cls}`, `<i>${PLANE}</i><span>${name}</span>`));
    });
    const fill = $('.fill', path);
    requestAnimationFrame(() => { fill.style.width = `calc((100% - 28px) * ${S.step / (STEPS.length - 1)})`; });
}
function renderCreate() {
    $('#stepTitle').textContent = STEPS[S.step][0];
    $('#stepSub').textContent = STEPS[S.step][1];
    $('#formError').textContent = '';
    $('#prevBtn').textContent = S.step === 0 ? 'Cancel' : 'Back';
    const next = $('#nextBtn');
    next.disabled = false;
    next.innerHTML = S.step === STEPS.length - 1 ? `${PLANE}<span>Confirm and fly</span>` : 'Next';
    renderPath();
    const body = $('#stepBody');
    body.innerHTML = '';
    body.scrollTop = 0;
    [stepPassport, stepCheckin][S.step](body);
}
function stepPassport(body) {
    const d = S.draft, yr = new Date().getFullYear();
    body.innerHTML = `
        <div class="row two">
            <label>First name<input type="text" id="fn" maxlength="16" autocomplete="off" value="${esc(d.firstname)}"></label>
            <label>Last name<input type="text" id="ln" maxlength="16" autocomplete="off" value="${esc(d.lastname)}"></label>
        </div>
        <div class="field"><span>Date of birth</span>
            <div class="row three"><select id="dd"></select><select id="mm"></select><select id="yy"></select></div>
        </div>
        <div class="field"><span>Gender</span>
            <div class="seg"><button type="button" data-g="0">Male</button><button type="button" data-g="1">Female</button></div>
        </div>
        <label>Nationality<select id="nat"></select></label>`;
    const fill = (sel, items, cur) => items.forEach(([v, t]) => {
        const o = new Option(t, v); if (String(v) === String(cur)) o.selected = true; sel.add(o);
    });
    fill($('#dd'), Array.from({ length: 31 }, (_, i) => [i + 1, i + 1]), d.day);
    fill($('#mm'), MONTHS.map((m, i) => [i + 1, m]), d.month);
    fill($('#yy'), Array.from({ length: 73 }, (_, i) => [yr - 18 - i, yr - 18 - i]), d.year);
    fill($('#nat'), NATIONS.map((n) => [n, n]), d.nationality);
    $('#fn').oninput = (e) => (d.firstname = e.target.value);
    $('#ln').oninput = (e) => (d.lastname = e.target.value);
    $('#dd').onchange = (e) => (d.day = +e.target.value);
    $('#mm').onchange = (e) => (d.month = +e.target.value);
    $('#yy').onchange = (e) => (d.year = +e.target.value);
    $('#nat').onchange = (e) => (d.nationality = e.target.value);
    const segs = body.querySelectorAll('.seg button');
    const paint = () => segs.forEach((b) => b.classList.toggle('on', +b.dataset.g === d.gender));
    segs.forEach((b) => (b.onclick = () => {
        d.gender = +b.dataset.g;
        paint();
        pushPreview();
    }));
    paint();
}
function stepCheckin(body) {
    const d = S.draft;
    const pass = el('div', 'pass static', ticket({
        firstname: d.firstname.trim(), lastname: d.lastname.trim(), cid: S.chars.length + 1,
        job: 'Civilian', cash: 500, citizenid: `${d.firstname}${d.lastname}${d.year}`,
        third: ['Arriving', 'Los Santos Intl.'],
    }));
    body.append(pass);
    body.append(el('p', 'note', `Born ${d.day} ${MONTHS[d.month - 1]} ${d.year}, ${esc(d.nationality)}. Your first flight lands at Los Santos International. Once you are on the ground you will choose how you look in the clothing menu, and you will start with a phone, ID and a few essentials.`));
}
function nextStep() {
    const d = S.draft, err = $('#formError');
    if (S.step === 0) {
        const ok = /^[\p{L}'\- ]{2,16}$/u;
        if (!ok.test(d.firstname.trim()) || !ok.test(d.lastname.trim())) { err.textContent = 'Names must be 2 to 16 letters.'; return; }
    }
    if (S.step === STEPS.length - 1) {
        const btn = $('#nextBtn');
        btn.disabled = true;
        btn.textContent = 'Checking in…';
        post('create', {
            charinfo: {
                firstname: d.firstname.trim(), lastname: d.lastname.trim(), gender: d.gender, nationality: d.nationality,
                birthdate: `${d.year}-${String(d.month).padStart(2, '0')}-${String(d.day).padStart(2, '0')}`,
            },
        });
        return;
    }
    S.step++;
    renderCreate();
}
$('#nextBtn').onclick = nextStep;
$('#prevBtn').onclick = () => {
    if (S.step === 0) return leaveCreate();
    S.step--;
    renderCreate();
};
$('#backBtn').onclick = () => leaveCreate();
function leaveCreate() {
    showSelect();
    const c = S.chars.find((x) => x.citizenid === S.selected) || S.chars[0];
    if (c) selectChar(c.citizenid);
}

/* ---------- scene drag / zoom ---------- */
let dragX = null;
$('#stage').addEventListener('mousedown', (e) => (dragX = e.clientX));
window.addEventListener('mouseup', () => (dragX = null));
window.addEventListener('mousemove', (e) => {
    if (dragX === null) return;
    post('rotate', { dx: e.clientX - dragX });
    dragX = e.clientX;
});
$('#stage').addEventListener('wheel', (e) => post('zoom', { dir: Math.sign(e.deltaY) }));

/* ---------- cinematic ---------- */
const cabin = $('#cabin'), sub = $('#subtitle'), flash = $('#flash'), loadEl = $('#loading'), welcome = $('#welcome');
const lights = $('#lights');
for (let i = 0; i < 28; i++) lights.append(document.createElement('i'));
const STAGES = [[0, 'Streaming terrain'], [30, 'Raising the skyline'], [60, 'Syncing your passenger'], [88, 'Almost on the ground'], [100, 'Ready']];
let flightRaf = 0, subTimers = [];

function say(text, ms = 3200) {
    sub.textContent = text;
    sub.classList.add('on');
    subTimers.push(setTimeout(() => sub.classList.remove('on'), ms));
}
function startFlight(duration) {
    cine.classList.add('on');
    cabin.classList.add('on');
    setTimeout(() => cabin.classList.add('open'), 150);
    const t0 = performance.now();
    const tick = (now) => {
        const t = Math.min(1, (now - t0) / duration);
        $('#alt').textContent = Math.round(4200 * Math.pow(1 - t, 1.35)).toLocaleString('en-US');
        $('#spd').textContent = Math.round(35 + 180 * Math.pow(1 - t, 0.8));
        if (t < 1) flightRaf = requestAnimationFrame(tick);
    };
    flightRaf = requestAnimationFrame(tick);
    [[0.05, 'Cabin crew, prepare for landing.'], [0.45, 'We are on final approach into Los Santos International.'], [0.8, 'Welcome to Los Santos.']]
        .forEach(([at, text]) => subTimers.push(setTimeout(() => say(text), duration * at)));
}
function stopFlight() {
    cancelAnimationFrame(flightRaf);
    subTimers.forEach(clearTimeout);
    subTimers = [];
    sub.classList.remove('on');
    cabin.classList.remove('on', 'open');
}
function setLoading(pct) {
    loadEl.classList.add('on');
    $('#pct').textContent = `${pct}%`;
    const lit = Math.round((pct / 100) * 28);
    [...lights.children].forEach((n, i) => n.classList.toggle('lit', i < lit));
    $('#stageText').textContent = [...STAGES].reverse().find(([p]) => pct >= p)[1];
}
function resetCine() {
    stopFlight();
    cine.className = '';
    flash.className = '';
    loadEl.classList.remove('on');
    welcome.classList.remove('on');
}

/* ---------- messages from Lua ---------- */
window.addEventListener('message', ({ data: d }) => {
    switch (d.action) {
        case 'open':
            resetCine();
            S.max = d.max; S.allowDelete = d.allowDelete; S.chars = d.chars; S.armed = null;
            $('#serverName').textContent = d.serverName || 'KV Roleplay';
            app.classList.remove('hidden', 'out');
            if (!S.chars.length) { S.selected = null; startCreate(); break; }
            S.selected = S.chars[0].citizenid;
            showSelect();
            break;
        case 'characters':
            S.chars = d.chars; S.selected = null; S.armed = null;
            if (!S.chars.length) startCreate(); else showSelect();
            break;
        case 'error':
            $('#formError').textContent = d.text;
            $('#nextBtn').disabled = false;
            $('#nextBtn').innerHTML = `${PLANE}<span>Confirm and fly</span>`;
            break;
        case 'cinematic': app.classList.add('out'); cine.classList.add('on'); break;
        case 'bars': cine.classList.toggle('bars', !!d.on); break;
        case 'flight': startFlight(d.duration); break;
        case 'flash': flash.classList.remove('fade'); flash.classList.add('on'); break;
        case 'flashOut': stopFlight(); flash.classList.add('fade'); flash.classList.remove('on'); break;
        case 'loading': setLoading(d.pct); break;
        case 'finish':
            loadEl.classList.remove('on');
            cine.classList.remove('bars');
            app.classList.add('hidden');
            $('h2', welcome).textContent = d.mode === 'new' ? 'Welcome to Los Santos' : `Welcome back, ${d.name}`;
            $('p', welcome).textContent = d.mode === 'new' ? 'Your flight has landed.' : 'Picking up where you left off.';
            welcome.classList.add('on');
            setTimeout(() => welcome.classList.remove('on'), 3800);
            setTimeout(resetCine, 5200);
            break;
        case 'reset': resetCine(); app.classList.add('hidden'); break;
    }
});

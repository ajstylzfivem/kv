const menu = document.getElementById('menu');
const list = document.getElementById('options');
let items = [];
let sel = 0;
let open = false;
let menuCtx = null;     // null = the hospital bed menu; 'ecg' = the ECG machine menu; 'scan' = the CT / MRI menu

function post(name, data) {
    fetch(`https://${GetParentResourceName()}/${name}`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json; charset=UTF-8' },
        body: JSON.stringify(data || {}),
    }).catch(() => {});
}

function render() {
    list.innerHTML = '';
    items.forEach((o, i) => {
        const el = document.createElement('div');
        el.className = 'opt' + (i === sel ? ' selected' : '') + (o.disabled ? ' disabled' : '');
        const label = document.createElement('span');
        label.className = 'label';
        label.textContent = o.label;
        el.appendChild(label);
        if (o.sub) {
            const sub = document.createElement('span');
            sub.className = 'sub';
            sub.textContent = o.sub;
            el.appendChild(sub);
        }
        el.addEventListener('mouseenter', () => { sel = i; highlight(); });
        el.addEventListener('click', () => choose(i));
        list.appendChild(el);
    });
}

function highlight() {
    [...list.children].forEach((el, i) => el.classList.toggle('selected', i === sel));
}

function choose(i) {
    if (!open || !items[i]) return;
    post(menuCtx === 'ecg' ? 'ecgMenuSelect' : menuCtx === 'scan' ? 'scanMenuSelect' : 'select', { id: items[i].id });
}

window.addEventListener('message', (e) => {
    const d = e.data;
    if (d.action === 'open') {
        items = d.options || [];
        sel = 0;
        open = true;
        menuCtx = d.ctx || null;
        document.getElementById('menu-title').textContent = d.title || 'Hospital bed';
        render();
        menu.classList.remove('hidden');
    } else if (d.action === 'close') {
        open = false;
        menu.classList.add('hidden');
    } else if (d.action === 'report') {
        showReport(d.report);
    } else if (d.action === 'reportClose') {
        hideReport();
    } else if (d.action === 'progress') {
        startProgress(d.duration, d.label);
    } else if (d.action === 'progressStop') {
        stopProgress();
    } else if (d.action === 'scanner') {
        openScanner(d.state);
    } else if (d.action === 'scannerUpdate') {
        setScanner(d.state);
    } else if (d.action === 'scannerRunning') {
        runScanner(d.duration);
    } else if (d.action === 'scannerClose') {
        hideScanner();
    }
});

// ---------- CT / MRI scanner console ----------
const scn = document.getElementById('scanner');
const sStart = document.getElementById('s-start');
const sRefresh = document.getElementById('s-refresh');
let scnRaf = null;
let scnRunning = false;

function setScanner(st) {
    if (!st) return;
    document.getElementById('s-kind').textContent = st.kind;
    document.getElementById('s-title').textContent = st.label;
    document.getElementById('s-blurb').textContent = st.blurb || '';
    const has = !!st.patient;
    document.getElementById('s-patient').textContent = has ? st.patient : 'Nobody is lying on the bed';
    document.getElementById('s-dot').className = 's-dot' + (has ? ' on' : '');
    sStart.disabled = !has || !!st.running || scnRunning;
    sRefresh.disabled = scnRunning;
}

function openScanner(st) {
    scnRunning = false;
    document.getElementById('s-run').classList.add('hidden');
    setScanner(st);
    scn.classList.remove('hidden');
}

function hideScanner() {
    if (scnRaf) cancelAnimationFrame(scnRaf);
    scnRaf = null;
    scnRunning = false;
    scn.classList.add('hidden');
}

function runScanner(duration) {
    scnRunning = true;
    sStart.disabled = true;
    sRefresh.disabled = true;
    const run = document.getElementById('s-run');
    const fillEl = document.getElementById('s-fill');
    const timeEl = document.getElementById('s-time');
    run.classList.remove('hidden');
    const t0 = performance.now();
    const tick = (now) => {
        const left = Math.max(0, duration - (now - t0));
        fillEl.style.width = (100 - (left / duration) * 100).toFixed(1) + '%';
        timeEl.textContent = (left / 1000).toFixed(1) + 's';
        if (left > 0 && scnRunning) scnRaf = requestAnimationFrame(tick);
    };
    scnRaf = requestAnimationFrame(tick);
}

sStart.addEventListener('click', () => { if (!sStart.disabled) post('scanStart'); });
sRefresh.addEventListener('click', () => { if (!sRefresh.disabled) post('scanRefresh'); });
document.getElementById('s-close').addEventListener('click', () => post('scanClose'));
window.addEventListener('keydown', (e) => {
    if (scn.classList.contains('hidden')) return;
    if (e.key === 'Escape') post('scanClose');
});

const bar = document.getElementById('progress');
const fill = document.getElementById('p-fill');
const ptime = document.getElementById('p-time');
let raf = null;

function startProgress(duration, label) {
    stopProgress(true);
    document.getElementById('p-label').textContent = label || 'Treating';
    const t0 = performance.now();
    bar.classList.remove('hidden');
    const tick = (now) => {
        const left = Math.max(0, duration - (now - t0));
        fill.style.width = (100 - (left / duration) * 100) + '%';
        ptime.textContent = (left / 1000).toFixed(1) + 's';
        if (left > 0) raf = requestAnimationFrame(tick);
    };
    raf = requestAnimationFrame(tick);
}

function stopProgress(keepVisible) {
    if (raf) cancelAnimationFrame(raf);
    raf = null;
    if (!keepVisible) bar.classList.add('hidden');
}

const reportEl = document.getElementById('report');
let reportOpen = false;

function showReport(r) {
    document.getElementById('r-kind').textContent = r.kind;
    document.getElementById('r-patient').textContent = r.patient || 'Patient';
    document.getElementById('r-date').textContent = `${r.label} · ${r.date}`;
    document.getElementById('r-blurb').textContent = r.blurb || '';
    document.getElementById('r-summary').textContent = r.summary;

    document.querySelectorAll('#report .region').forEach((el) => {
        const sev = (r.regions || {})[el.dataset.region] || 0;
        el.setAttribute('class', 'region' + (sev ? ' sev' + sev : ''));
    });

    const box = document.getElementById('r-findings');
    box.innerHTML = '';
    if (!r.findings || !r.findings.length) {
        const c = document.createElement('div');
        c.className = 'clear';
        c.textContent = 'No abnormality detected on this scan.';
        box.appendChild(c);
    } else {
        r.findings.forEach((f) => {
            const el = document.createElement('div');
            el.className = 'finding sev' + f.severity;
            const top = document.createElement('div');
            top.className = 'f-top';
            const name = document.createElement('span');
            name.textContent = f.regionLabel + (f.count > 1 ? ` (x${f.count})` : '');
            const sev = document.createElement('span');
            sev.className = 'f-sev';
            sev.textContent = f.severityLabel;
            top.append(name, sev);
            const title = document.createElement('div');
            title.className = 'f-title';
            title.textContent = f.title;
            const text = document.createElement('div');
            text.className = 'f-text';
            text.textContent = f.text;
            el.append(top, title, text);
            box.appendChild(el);
        });
    }
    reportOpen = true;
    reportEl.classList.remove('hidden');
}

function hideReport() {
    reportOpen = false;
    reportEl.classList.add('hidden');
}

document.getElementById('r-close').addEventListener('click', () => post('closeReport'));

window.addEventListener('keydown', (e) => {
    if (reportOpen) {
        if (e.key === 'Escape' || e.key === 'Backspace' || e.key === 'Enter') post('closeReport');
        return;
    }
    if (!open) return;
    if (e.key === 'ArrowDown') { sel = (sel + 1) % items.length; highlight(); }
    else if (e.key === 'ArrowUp') { sel = (sel - 1 + items.length) % items.length; highlight(); }
    else if (e.key === 'Enter') { choose(sel); }
    else if (e.key === 'Escape' || e.key === 'Backspace') { post(menuCtx === 'ecg' ? 'ecgMenuClose' : menuCtx === 'scan' ? 'scanMenuClose' : 'close'); }
});

(() => {
    'use strict';

    const $ = (id) => document.getElementById(id);
    const NS = 'http://www.w3.org/2000/svg';
    const root = $('treat');

    function tpost(name, data) {
        return fetch(`https://${GetParentResourceName()}/${name}`, {
            method: 'POST',
            headers: { 'Content-Type': 'application/json; charset=UTF-8' },
            body: JSON.stringify(data || {}),
        }).then((r) => r.json()).catch(() => ({ ok: false, res: 'No answer from the game.', info: 'No answer from the game.' }));
    }

    const S = { open: false, data: null, sel: null, game: null, busy: false, cache: {}, bpm: 0 };

    const SEV_COLOR = { 1: '#e0b04d', 2: '#e8803a', 3: '#e8434f' };

    // where a wound marker sits on the body diagram
    const CENTER = {
        head: [60, 22], neck: [60, 43.5], chest: [60, 73], abdomen: [60, 114], pelvis: [60, 143],
        right_arm: [26, 95], left_arm: [94, 95], right_leg: [49, 203], left_leg: [71, 203],
    };
    const VERTICAL = new Set(['right_arm', 'left_arm', 'right_leg', 'left_leg']);

    const ICON_PATH = {
        clean: '<path d="M12 3.5c3.5 4.2 6 7.2 6 10.2a6 6 0 0 1-12 0c0-3 2.5-6 6-10.2z"/>',
        burngel: '<path d="M12 3c1 3.5 5 5.5 5 10a5 5 0 0 1-10 0c0-2 1-3.2 2.2-4.2.2 1.4.9 2.2 1.8 2.6C11 9 11 6 12 3z"/>',
        extract: '<path d="M7 20L12 4M17 20L12 4M9.5 12h5"/>',
        suture: '<path d="M4 20L18 6M15 3.5a3 3 0 0 1 5.5 1.5M4 20c4-1 6-3 8-5"/>',
        gauze: '<rect x="4" y="8" width="16" height="9" rx="4.5"/><path d="M9 8v9M13 8v9"/>',
        splint: '<rect x="9.5" y="3" width="5" height="18" rx="2"/><path d="M6 8h12M6 14h12"/>',
        pill: '<rect x="3" y="9" width="18" height="6" rx="3" transform="rotate(-35 12 12)"/><path d="M9.6 8.6l4.8 6.8"/>',
        lock: '<rect x="6" y="11" width="12" height="9" rx="2"/><path d="M9 11V8a3 3 0 0 1 6 0v3"/>',
        check: '<path d="M5 12.5l4.5 4.5L19 7.5"/>',
        ecg: '<path d="M3 12h4l2.5-6 4 12 2.5-6H21"/>',
        gps: '<path d="M12 21s-6-5.6-6-10a6 6 0 0 1 12 0c0 4.4-6 10-6 10z"/><circle cx="12" cy="11" r="2.2"/>',
    };
    const icon = (name) =>
        `<svg class="ico" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round">${ICON_PATH[name] || ''}</svg>`;

    window.kvaIcon = icon;

    function h(tag, cls, text) {
        const e = document.createElement(tag);
        if (cls) e.className = cls;
        if (text !== undefined) e.textContent = text;
        return e;
    }

    // ------------------------------------------------------------------
    // toast
    // ------------------------------------------------------------------
    let toastTimer = null;
    function toast(text, kind) {
        const t = $('t-toast');
        t.textContent = text;
        t.className = kind || '';
        clearTimeout(toastTimer);
        toastTimer = setTimeout(() => t.classList.add('hidden'), 3200);
    }

    // ------------------------------------------------------------------
    // render
    // ------------------------------------------------------------------
    // only rebuild a part of the screen when its data actually changed (keeps hover / scroll steady)
    function changed(key, value) {
        const s = JSON.stringify(value);
        if (S.cache[key] === s) return false;
        S.cache[key] = s;
        return true;
    }

    const STATE_CHIP = {
        conscious: ['Conscious', 'ok'],
        critical: ['Critical', 'warn'],
        arrest: ['Cardiac arrest', 'danger'],
    };
    const BLEED = ['None', 'Light', 'Moderate', 'Heavy'];

    function renderVitals(d) {
        const v = d.vitals;
        $('t-name').textContent = d.patient.name + (d.patient.self ? ' (you)' : '');
        const [label, cls] = STATE_CHIP[v.state] || STATE_CHIP.conscious;
        const chip = $('t-state');
        chip.textContent = label;
        chip.className = 'chip ' + cls;

        const pct = Math.round(v.pct * 100);
        $('v-hp').textContent = pct + '%';
        const bar = $('v-hpbar');
        bar.style.width = pct + '%';
        bar.style.background = v.pct > 0.55 ? '#4cc980' : v.pct > 0.25 ? '#e8803a' : '#e8434f';
        $('v-bpm').textContent = v.bpm;
        $('v-bleed').textContent = BLEED[v.bleed] || 'None';
        const pn = v.pain || 0;
        $('v-pain').textContent = (pn < 10 ? 'None' : pn < 30 ? 'Mild' : pn < 60 ? 'Moderate' : 'Severe') + (v.relief ? ' (sedated)' : '');
        S.bpm = v.bpm;

        const cpr = $('t-cpr'), ecgb = $('t-ecg');
        cpr.disabled = !d.cpr.available;
        cpr.classList.toggle('alert', d.cpr.available);
        cpr.textContent = d.cpr.available
            ? (d.cpr.fails ? `Start CPR (${d.cpr.fails}/${d.cpr.max} failed)` : 'Start CPR')
            : d.cpr.needsEcg ? `CPR failed ${d.cpr.max} times` : 'Patient has a pulse';
        ecgb.classList.toggle('hidden', !d.cpr.ecgReady);
        ecgb.disabled = !d.ecg.have;
        ecgb.title = d.ecg.have ? 'Put the machine on the floor next to the patient, then walk up to it and press E.' : 'You need an ' + d.ecg.item;
        ecgb.textContent = d.ecg.have ? (d.ecg.machine ? 'Move ECG machine' : 'Place ECG machine') : 'Need: ' + d.ecg.item;
        const note = $('t-ecgnote');
        note.classList.toggle('hidden', !d.cpr.ecgReady || !d.ecg.have);
        note.textContent = d.ecg.machine
            ? 'ECG machine is ready. Walk up to it and press E.'
            : 'Put the machine on the floor next to the patient, then walk up to it and press E.';
    }

    function renderDrugs(d) {
        const box = $('t-drugs');
        box.textContent = '';
        d.drugs.forEach((g) => {
            const row = h('div', 'drug');
            row.insertAdjacentHTML('beforeend', icon('pill'));
            const txt = h('div', 'd-txt');
            txt.append(h('div', 'd-name', g.label), h('div', 'd-desc', g.desc));
            const dose = h('div', 'd-dose' + (g.given >= g.max ? ' max' : ''), `${g.given}/${g.max}`);
            const btn = h('button', 'btn', 'Give');
            btn.disabled = !g.have || S.busy;
            btn.title = g.have ? '' : 'You do not have any ' + g.item;
            btn.addEventListener('click', () => giveDrug(g));
            row.append(txt, dose, btn);
            box.appendChild(row);
        });
    }

    function selectWound(id) {
        S.sel = id;
        S.cache.wounds = null;
        S.cache.body = null;
        if (S.data) { renderWounds(S.data); renderBody(S.data); }
    }

    function renderWounds(d) {
        const box = $('t-wounds');
        const scroll = box.scrollTop;
        box.textContent = '';
        if (!d.injuries.length) {
            box.appendChild(h('div', 'empty', 'No wounds on record. The patient is clear.'));
            return;
        }
        d.injuries.forEach((w, i) => {
            const card = h('div', `wound sev${w.severity}${w.id === S.sel ? ' sel' : ''}`);
            const head = h('div', 'w-head');
            const txt = h('div', 'w-txt');
            txt.append(h('div', 'w-region', w.regionLabel + (w.count > 1 ? ` (x${w.count})` : '')), h('div', 'w-cause', w.causeLabel));
            const meta = h('div', 'w-meta');
            meta.append(h('b', '', w.severityLabel), document.createTextNode(`${w.done}/${w.total} steps`));
            head.append(h('span', 'w-num', String(i + 1)), txt, meta);
            head.addEventListener('click', () => selectWound(w.id));
            card.appendChild(head);

            if (w.id === S.sel) {
                const steps = h('div', 'steps');
                steps.appendChild(h('div', 'steps-title', 'Treat with'));
                w.steps.forEach((st, idx) => {
                    const row = h('div', 'step ' + st.state);
                    row.insertAdjacentHTML('beforeend', icon(st.state === 'done' ? 'check' : st.state === 'locked' ? 'lock' : st.icon));
                    const t = h('div', 's-txt');
                    t.append(h('div', 's-name', st.label), h('div', 's-desc', st.desc));
                    if (st.state !== 'done') t.appendChild(h('div', 's-need' + (st.have ? '' : ' miss'), 'Needs: ' + st.item));
                    row.appendChild(t);
                    if (st.state === 'next') {
                        const btn = h('button', 'btn go', 'Start');
                        btn.disabled = !st.have || S.busy;
                        btn.addEventListener('click', () => startStep(w, idx + 1));
                        row.appendChild(btn);
                    }
                    steps.appendChild(row);
                });
                card.appendChild(steps);
            }
            box.appendChild(card);
        });
        box.scrollTop = scroll;
    }

    function renderBody(d) {
        const worst = {};
        d.injuries.forEach((w) => { worst[w.region] = Math.max(worst[w.region] || 0, w.severity); });
        const selInj = d.injuries.find((w) => w.id === S.sel);
        document.querySelectorAll('#t-body .region').forEach((el) => {
            const r = el.dataset.region;
            const sev = worst[r] || 0;
            el.setAttribute('class', 'region' + (sev ? ' sev' + sev : '') + (selInj && selInj.region === r ? ' sel' : ''));
        });

        const g = $('t-markers');
        g.textContent = '';
        const perRegion = {};
        d.injuries.forEach((w) => { perRegion[w.region] = (perRegion[w.region] || 0) + 1; });
        const seen = {};

        d.injuries.forEach((w, i) => {
            const n = perRegion[w.region];
            const k = seen[w.region] = (seen[w.region] || 0) + 1;
            const [cx, cy] = CENTER[w.region] || [60, 130];
            const off = (k - (n + 1) / 2) * (VERTICAL.has(w.region) ? 14 : 11);
            const x = VERTICAL.has(w.region) ? cx : cx + off;
            const y = VERTICAL.has(w.region) ? cy + off : cy;

            const m = document.createElementNS(NS, 'g');
            m.setAttribute('class', 'mk' + (w.id === S.sel ? ' sel' : ''));
            const C = 2 * Math.PI * 7.4;
            const frac = w.total ? w.done / w.total : 0;
            m.innerHTML =
                `<circle class="halo" cx="${x}" cy="${y}" r="7" stroke="${SEV_COLOR[w.severity]}"/>` +
                `<circle class="track" cx="${x}" cy="${y}" r="7.4"/>` +
                `<circle class="ring" cx="${x}" cy="${y}" r="7.4" stroke-dasharray="${(C * frac).toFixed(2)} ${C.toFixed(2)}"/>` +
                `<circle class="dot" cx="${x}" cy="${y}" r="5.4" fill="${SEV_COLOR[w.severity]}"/>` +
                `<text x="${x}" y="${y + 0.3}">${i + 1}</text>`;
            m.addEventListener('click', (e) => { e.stopPropagation(); selectWound(w.id); });
            g.appendChild(m);
        });
    }

    function applyData(d) {
        if (!d) return;
        S.data = d;
        if (!d.injuries.some((w) => w.id === S.sel)) S.sel = d.injuries.length ? d.injuries[0].id : null;

        renderVitals(d);
        if (changed('drugs', [d.drugs, S.busy])) renderDrugs(d);
        if (changed('wounds', [d.injuries, S.sel, S.busy])) renderWounds(d);
        if (changed('body', [d.injuries, S.sel])) renderBody(d);
    }

    // click a body part: select its worst wound
    document.querySelectorAll('#t-body .region').forEach((el) => {
        el.addEventListener('click', () => {
            if (!S.data) return;
            const here = S.data.injuries.filter((w) => w.region === el.dataset.region);
            if (!here.length) return;
            const i = here.findIndex((w) => w.id === S.sel);
            selectWound(here[(i + 1) % here.length].id);   // click again to cycle through several wounds
        });
    });

    // ------------------------------------------------------------------
    // answers from the server
    // ------------------------------------------------------------------
    function handle(r) {
        if (!r || !r.ok) {
            const why = r && typeof r.res === 'string' ? r.res : r && typeof r.info === 'string' ? r.info : 'Something went wrong.';
            toast(why, 'err');
            return null;
        }
        const res = r.res;
        if (res) {
            if (res.msg) toast(res.msg, res.result === 'ok' ? 'ok' : 'err');
            if (res.data) applyData(res.data);
        }
        return res;
    }

    function setBusy(v) {
        S.busy = v;
        S.cache.drugs = null;
        S.cache.wounds = null;
        if (S.data) { renderDrugs(S.data); renderWounds(S.data); }
    }

    async function giveDrug(g) {
        if (S.busy) return;
        handle(await tpost('treatDrug', { id: g.id }));
    }

    async function startStep(w, index) {
        if (S.busy) return;
        setBusy(true);
        const r = await tpost('treatStep', { injury: w.id, index });
        if (!r.ok) { setBusy(false); handle(r); return; }

        openGame(r.info, async (success) => {
            const res = await tpost('treatStepDone', { injury: w.id, index, success });
            setBusy(false);
            handle(res);
        }, () => {
            tpost('treatStepCancel');
            setBusy(false);
        });
    }

    async function startCpr() {
        if (S.busy || !S.data || !S.data.cpr.available) return;
        setBusy(true);
        const r = await tpost('treatCprStart');
        if (!r.ok) { setBusy(false); handle(r); return; }

        openGame(r.info, async (success, extra) => {
            const res = await tpost('treatCprDone', { compressions: extra.count, accuracy: extra.accuracy });
            setBusy(false);
            handle(res);
        }, () => {
            tpost('treatCprCancel');
            setBusy(false);
        });
    }
    $('t-cpr').addEventListener('click', startCpr);
    $('t-close').addEventListener('click', () => tpost('treatClose'));

    // ------------------------------------------------------------------
    // minigame frame
    // ------------------------------------------------------------------
    const cv = $('g-canvas');
    const ctx = cv.getContext('2d');
    const W = cv.width, H = cv.height;
    const stat = (text) => { $('g-stat').textContent = text; };

    function openGame(info, onEnd, onCancel) {
        const game = GAMES[info.game];
        if (!game) { onCancel(); return; }
        $('g-title').textContent = info.label || 'Treatment';
        $('g-hint').textContent = info.hint || '';
        stat('');
        $('g-result').classList.add('hidden');
        $('game').classList.remove('hidden');
        ctx.clearRect(0, 0, W, H);

        S.game = { done: false, stop: () => {}, onEnd, onCancel };
        S.game.stop = game(info, (success, extra) => finishGame(success, extra)) || (() => {});
    }

    function finishGame(success, extra) {
        const g = S.game;
        if (!g || g.done) return;
        g.done = true;
        g.stop();
        const r = $('g-result');
        r.textContent = success ? 'Success' : 'Failed';
        r.className = success ? 'ok' : 'err';
        setTimeout(() => {
            $('game').classList.add('hidden');
            r.classList.add('hidden');
            if (S.game === g) S.game = null;
            g.onEnd(success, extra || {});
        }, 750);
    }

    function cancelGame() {
        const g = S.game;
        if (!g || g.done) return;
        g.done = true;
        g.stop();
        $('game').classList.add('hidden');
        S.game = null;
        g.onCancel();
    }

    // shared helpers for the games
    const dist = (ax, ay, bx, by) => Math.hypot(ax - bx, ay - by);
    function pointer(e) {
        const r = cv.getBoundingClientRect();
        return { x: (e.clientX - r.left) * W / r.width, y: (e.clientY - r.top) * H / r.height };
    }
    // a game gets (info, end) and returns a stop() function. listen() removes its listeners on stop.
    function makeListeners() {
        const list = [];
        return {
            on(target, type, fn) { target.addEventListener(type, fn); list.push([target, type, fn]); },
            off() { list.forEach(([t, ty, fn]) => t.removeEventListener(ty, fn)); list.length = 0; },
        };
    }
    function rr(x, y, w, h2, r) {
        ctx.beginPath();
        ctx.moveTo(x + r, y);
        ctx.arcTo(x + w, y, x + w, y + h2, r);
        ctx.arcTo(x + w, y + h2, x, y + h2, r);
        ctx.arcTo(x, y + h2, x, y, r);
        ctx.arcTo(x, y, x + w, y, r);
        ctx.closePath();
    }

    const GAMES = {};

    // ---------------- scrub: clean a wound / spread burn gel ----------------
    GAMES.scrub = (info, end) => {
        const burn = info.variant === 'burn';
        const L = makeListeners();
        const n = 5 + (info.severity || 1);
        const spots = [];
        for (let i = 0; i < n; i++) {
            spots.push({ x: 80 + Math.random() * (W - 160), y: 60 + Math.random() * (H - 120), r: 24 + Math.random() * 12, hp: 1 });
        }
        let down = false, mx = -100, my = -100, raf = 0, last = performance.now(), over = false;

        L.on(cv, 'pointerdown', (e) => { down = true; const p = pointer(e); mx = p.x; my = p.y; });
        L.on(cv, 'pointermove', (e) => { const p = pointer(e); mx = p.x; my = p.y; });
        L.on(window, 'pointerup', () => { down = false; });

        function draw() {
            const g = ctx.createLinearGradient(0, 0, W, H);
            g.addColorStop(0, burn ? '#d98c80' : '#cfa183');
            g.addColorStop(1, burn ? '#c4766b' : '#b98b70');
            ctx.fillStyle = g;
            ctx.fillRect(0, 0, W, H);

            spots.forEach((s) => {
                if (s.hp <= 0) return;
                const rg = ctx.createRadialGradient(s.x, s.y, 2, s.x, s.y, s.r);
                const a = 0.25 + 0.75 * s.hp;
                rg.addColorStop(0, burn ? `rgba(60,30,24,${a})` : `rgba(110,14,22,${a})`);
                rg.addColorStop(1, burn ? 'rgba(60,30,24,0)' : 'rgba(110,14,22,0)');
                ctx.fillStyle = rg;
                ctx.beginPath(); ctx.arc(s.x, s.y, s.r, 0, Math.PI * 2); ctx.fill();
            });

            // sponge
            if (mx > -50) {
                ctx.fillStyle = down ? 'rgba(255,255,255,0.95)' : 'rgba(255,255,255,0.7)';
                if (burn) ctx.fillStyle = down ? 'rgba(150,230,240,0.9)' : 'rgba(150,230,240,0.6)';
                ctx.beginPath(); ctx.arc(mx, my, 18, 0, Math.PI * 2); ctx.fill();
                ctx.strokeStyle = 'rgba(0,0,0,0.35)'; ctx.lineWidth = 2; ctx.stroke();
            }
        }

        function loop(now) {
            const dt = Math.min(0.05, (now - last) / 1000);
            last = now;
            if (down) spots.forEach((s) => { if (s.hp > 0 && dist(mx, my, s.x, s.y) < s.r + 14) s.hp = Math.max(0, s.hp - dt * 0.85); });
            draw();
            const left = spots.reduce((a, s) => a + s.hp, 0) / n;
            stat(Math.round((1 - left) * 100) + '%');
            if (left <= 0 && !over) { over = true; end(true); return; }
            raf = requestAnimationFrame(loop);
        }
        raf = requestAnimationFrame(loop);
        return () => { cancelAnimationFrame(raf); L.off(); };
    };

    // ---------------- wrap: gauze bandage / splint strapping ----------------
    GAMES.wrap = (info, end) => {
        const splint = info.variant === 'splint';
        const L = makeListeners();
        const cx = W / 2, K = 12;
        const pts = [];
        for (let i = 0; i < K; i++) pts.push({ x: cx + (i % 2 === 0 ? -88 : 88), y: 52 + i * ((H - 104) / (K - 1)) });
        let next = 0, down = false, mx = -100, my = -100, raf = 0, over = false;

        L.on(cv, 'pointerdown', (e) => { down = true; const p = pointer(e); mx = p.x; my = p.y; });
        L.on(cv, 'pointermove', (e) => { const p = pointer(e); mx = p.x; my = p.y; });
        L.on(window, 'pointerup', () => { down = false; });

        function draw(now) {
            ctx.fillStyle = '#1a1c22';
            ctx.fillRect(0, 0, W, H);

            // the limb
            const g = ctx.createLinearGradient(cx - 100, 0, cx + 100, 0);
            g.addColorStop(0, '#b98b70'); g.addColorStop(0.5, '#d4a98b'); g.addColorStop(1, '#b98b70');
            ctx.fillStyle = g;
            rr(cx - 100, 14, 200, H - 28, 40); ctx.fill();

            if (splint) {
                ctx.fillStyle = '#c9a56a';
                rr(cx - 26, 26, 52, H - 52, 12); ctx.fill();
                ctx.strokeStyle = 'rgba(0,0,0,0.25)'; ctx.lineWidth = 2; ctx.stroke();
            } else {
                // the wound
                ctx.fillStyle = '#7a0f1a';
                ctx.beginPath(); ctx.ellipse(cx, H / 2, 46, 14, -0.35, 0, Math.PI * 2); ctx.fill();
            }

            // bandage already wrapped
            if (next > 0) {
                ctx.lineCap = 'round'; ctx.lineJoin = 'round';
                ctx.strokeStyle = 'rgba(0,0,0,0.3)'; ctx.lineWidth = 24;
                ctx.beginPath(); ctx.moveTo(pts[0].x, pts[0].y);
                for (let i = 1; i < next; i++) ctx.lineTo(pts[i].x, pts[i].y);
                ctx.stroke();
                ctx.strokeStyle = splint ? '#8fb4d9' : '#f3efe6'; ctx.lineWidth = 20;
                ctx.beginPath(); ctx.moveTo(pts[0].x, pts[0].y);
                for (let i = 1; i < next; i++) ctx.lineTo(pts[i].x, pts[i].y);
                ctx.stroke();
            }

            // waypoints
            pts.forEach((p, i) => {
                if (i < next) return;
                const active = i === next;
                ctx.beginPath();
                ctx.arc(p.x, p.y, active ? 13 + Math.sin(now / 160) * 2.5 : 7, 0, Math.PI * 2);
                ctx.strokeStyle = active ? '#ffffff' : 'rgba(255,255,255,0.45)';
                ctx.lineWidth = active ? 3 : 2;
                ctx.stroke();
            });

            if (mx > -50) {
                ctx.fillStyle = down ? '#ffffff' : 'rgba(255,255,255,0.6)';
                ctx.beginPath(); ctx.arc(mx, my, 7, 0, Math.PI * 2); ctx.fill();
            }
        }

        function loop(now) {
            if (down && next < K && dist(mx, my, pts[next].x, pts[next].y) < 26) next++;
            draw(now);
            stat(`${next}/${K}`);
            if (next >= K && !over) { over = true; end(true); return; }
            raf = requestAnimationFrame(loop);
        }
        raf = requestAnimationFrame(loop);
        return () => { cancelAnimationFrame(raf); L.off(); };
    };

    // ---------------- suture: time the needle ----------------
    GAMES.suture = (info, end) => {
        const L = makeListeners();
        const N = 5, MAX_MISS = 3;
        const x0 = 110, x1 = W - 110, y = H / 2;
        const xs = [];
        for (let i = 0; i < N; i++) xs.push(x0 + i * ((x1 - x0) / (N - 1)));
        const R_START = 72, R_TARGET = 22, TOL = 9;
        let idx = 0, misses = 0, raf = 0, over = false, flash = 0, flashKind = '';
        let t0 = performance.now(), pause = 0;
        const duration = () => 1800 - idx * 120;
        const placed = [];

        function click() {
            if (over || pause) return;
            const now = performance.now();
            const r = R_START * (1 - (now - t0) / duration());
            if (Math.abs(r - R_TARGET) <= TOL) {
                placed.push(xs[idx]);
                idx++;
                flash = now; flashKind = 'ok';
                if (idx >= N) { over = true; end(true); return; }
                pause = now + 350;
            } else {
                misses++;
                flash = now; flashKind = 'miss';
                if (misses >= MAX_MISS) { over = true; end(false); return; }
                t0 = now;
            }
        }
        L.on(cv, 'pointerdown', click);
        L.on(window, 'keydown', (e) => { if (e.code === 'Space' && !e.repeat) { e.preventDefault(); click(); } });

        function draw(now) {
            ctx.fillStyle = '#1a1c22';
            ctx.fillRect(0, 0, W, H);

            // skin, with the wound as a gap in the middle
            ctx.fillStyle = '#c99c7f';
            ctx.fillRect(0, 0, W, H / 2 - 20);
            ctx.fillRect(0, H / 2 + 20, W, H / 2 - 20);
            ctx.fillStyle = '#6a0c16';
            ctx.beginPath();
            ctx.moveTo(60, y - 20); ctx.lineTo(W - 60, y - 20);
            ctx.quadraticCurveTo(W - 30, y, W - 60, y + 20);
            ctx.lineTo(60, y + 20);
            ctx.quadraticCurveTo(30, y, 60, y - 20);
            ctx.fill();

            // stitches
            ctx.strokeStyle = '#15171c'; ctx.lineWidth = 4; ctx.lineCap = 'round';
            placed.forEach((px) => {
                ctx.beginPath(); ctx.moveTo(px - 3, y - 34); ctx.lineTo(px + 3, y + 34); ctx.stroke();
                ctx.fillStyle = '#15171c';
                ctx.beginPath(); ctx.arc(px - 3, y - 34, 4, 0, Math.PI * 2); ctx.arc(px + 3, y + 34, 4, 0, Math.PI * 2); ctx.fill();
            });

            // active target + shrinking ring
            if (!over && idx < N) {
                const px = xs[idx];
                ctx.lineWidth = 3;
                ctx.strokeStyle = 'rgba(255,255,255,0.9)';
                ctx.beginPath(); ctx.arc(px, y, R_TARGET, 0, Math.PI * 2); ctx.stroke();
                ctx.strokeStyle = 'rgba(255,255,255,0.18)'; ctx.lineWidth = TOL * 2;
                ctx.beginPath(); ctx.arc(px, y, R_TARGET, 0, Math.PI * 2); ctx.stroke();

                if (!pause) {
                    const r = R_START * (1 - (now - t0) / duration());
                    if (r > 0) {
                        const good = Math.abs(r - R_TARGET) <= TOL;
                        ctx.lineWidth = 4;
                        ctx.strokeStyle = good ? '#6fdc9c' : '#f3f5f9';
                        ctx.beginPath(); ctx.arc(px, y, r, 0, Math.PI * 2); ctx.stroke();
                    }
                }
            }

            if (now - flash < 220) {
                ctx.fillStyle = flashKind === 'ok' ? 'rgba(76,201,128,0.18)' : 'rgba(232,67,79,0.28)';
                ctx.fillRect(0, 0, W, H);
            }
        }

        function loop(now) {
            if (pause && now >= pause) { pause = 0; t0 = now; }
            if (!pause && !over && now - t0 > duration()) {
                // the ring ran out without a click
                misses++; flash = now; flashKind = 'miss';
                if (misses >= MAX_MISS) { over = true; end(false); }
                t0 = now;
            }
            draw(now);
            stat(`Stitches ${idx}/${N}  ·  Misses ${misses}/${MAX_MISS}`);
            if (!over) raf = requestAnimationFrame(loop);
        }
        raf = requestAnimationFrame(loop);
        return () => { cancelAnimationFrame(raf); L.off(); };
    };

    // ---------------- steady: forceps along a channel ----------------
    GAMES.steady = (info, end) => {
        const L = makeListeners();
        const HW = (info.severity || 1) >= 3 ? 22 : 27;     // half width of the channel
        const pts = [];
        const phase = Math.random() * 2;
        const STEPS = 240;
        for (let i = 0; i <= STEPS; i++) {
            const t = i / STEPS;
            pts.push({ x: 56 + t * (W - 112), y: H / 2 + Math.sin(t * Math.PI * 3 + phase) * 78 * (0.55 + 0.45 * Math.sin(t * Math.PI)) });
        }
        let idx = 0, pain = 0, down = false, held = false, touching = false;
        let mx = -100, my = -100, raf = 0, last = performance.now(), over = false;

        const tremor = (now) => ({ x: Math.sin(now / 90) * 2.2, y: Math.cos(now / 110) * 2.2 });

        L.on(cv, 'pointerdown', (e) => {
            const p = pointer(e); mx = p.x; my = p.y; down = true;
            if (dist(mx, my, pts[idx].x, pts[idx].y) < 30) held = true;   // grab at the point you got to
        });
        L.on(cv, 'pointermove', (e) => { const p = pointer(e); mx = p.x; my = p.y; });
        L.on(window, 'pointerup', () => { down = false; held = false; touching = false; });

        function draw(now) {
            ctx.fillStyle = '#b7876c';
            ctx.fillRect(0, 0, W, H);

            // the channel
            ctx.lineCap = 'round'; ctx.lineJoin = 'round';
            const trace = (w, color) => {
                ctx.strokeStyle = color; ctx.lineWidth = w;
                ctx.beginPath(); ctx.moveTo(pts[0].x, pts[0].y);
                for (let i = 1; i < pts.length; i++) ctx.lineTo(pts[i].x, pts[i].y);
                ctx.stroke();
            };
            trace(HW * 2 + 10, '#7d5440');
            trace(HW * 2, '#5a0b14');
            // the part already travelled
            ctx.strokeStyle = 'rgba(111,220,156,0.35)'; ctx.lineWidth = HW * 2 - 8;
            ctx.beginPath(); ctx.moveTo(pts[0].x, pts[0].y);
            for (let i = 1; i <= idx; i++) ctx.lineTo(pts[i].x, pts[i].y);
            ctx.stroke();

            // start and the fragment
            const s = pts[0], f = pts[pts.length - 1];
            ctx.fillStyle = '#4cc980'; ctx.beginPath(); ctx.arc(s.x, s.y, 12, 0, Math.PI * 2); ctx.fill();
            ctx.fillStyle = '#9aa0ab'; ctx.beginPath(); ctx.arc(f.x, f.y, 13, 0, Math.PI * 2); ctx.fill();
            ctx.strokeStyle = '#d9dde5'; ctx.lineWidth = 2; ctx.stroke();

            // the marker where you are
            const cur = pts[idx];
            ctx.strokeStyle = '#fff'; ctx.lineWidth = 3;
            ctx.beginPath(); ctx.arc(cur.x, cur.y, 9 + Math.sin(now / 150) * 1.5, 0, Math.PI * 2); ctx.stroke();

            // forceps
            if (mx > -50) {
                const t = tremor(now), fx = mx + t.x, fy = my + t.y;
                ctx.strokeStyle = touching ? '#ff5b69' : '#e7eaf0'; ctx.lineWidth = 4;
                ctx.beginPath();
                ctx.moveTo(fx + 30, fy - 24); ctx.lineTo(fx + 3, fy - 3);
                ctx.moveTo(fx + 24, fy - 30); ctx.lineTo(fx + 1, fy - 1);
                ctx.stroke();
                ctx.fillStyle = held ? '#ffffff' : 'rgba(255,255,255,0.6)';
                ctx.beginPath(); ctx.arc(fx, fy, 5, 0, Math.PI * 2); ctx.fill();
            }

            // pain bar
            ctx.fillStyle = 'rgba(0,0,0,0.5)'; ctx.fillRect(14, H - 22, 160, 10);
            ctx.fillStyle = pain > 70 ? '#e8434f' : '#e8803a'; ctx.fillRect(14, H - 22, 160 * Math.min(1, pain / 100), 10);
            ctx.strokeStyle = 'rgba(255,255,255,0.4)'; ctx.lineWidth = 1; ctx.strokeRect(14.5, H - 21.5, 160, 10);
            ctx.fillStyle = '#fff'; ctx.font = '700 10px Segoe UI, Arial'; ctx.fillText('PAIN', 14, H - 28);
        }

        function loop(now) {
            const dt = Math.min(0.05, (now - last) / 1000);
            last = now;

            if (held) {
                const t = tremor(now), px = mx + t.x, py = my + t.y;
                let best = -1, bd = 1e9;
                for (let j = Math.max(0, idx - 4); j <= Math.min(pts.length - 1, idx + 14); j++) {
                    const d = dist(px, py, pts[j].x, pts[j].y);
                    if (d < bd) { bd = d; best = j; }
                }
                if (bd <= HW) { touching = false; if (best > idx) idx = best; }
                else { touching = true; pain += dt * 70; }
            }
            if (!touching) pain = Math.max(0, pain - dt * 10);

            draw(now);
            stat(`Progress ${Math.round(idx / STEPS * 100)}%`);
            if (pain >= 100 && !over) { over = true; end(false); return; }
            if (idx >= STEPS - 2 && !over) { over = true; end(true); return; }
            raf = requestAnimationFrame(loop);
        }
        raf = requestAnimationFrame(loop);
        return () => { cancelAnimationFrame(raf); L.off(); };
    };

    // ---------------- cpr: press in time with the beat ----------------
    GAMES.cpr = (info, end) => {
        const L = makeListeners();
        const total = info.compressions || 30;
        const period = 60000 / (info.bpm || 110);
        const start = performance.now() + period;          // first beat, one beat after the start
        let count = 0, score = 0, lastPress = 0, raf = 0, over = false;
        let pulse = 0, fb = '', fbAt = 0, fbColor = '#fff', lastBeat = -1;
        let audio = null;
        try { audio = new (window.AudioContext || window.webkitAudioContext)(); } catch (e) { audio = null; }

        function tick(freq) {
            if (!audio) return;
            try {
                const o = audio.createOscillator(), g = audio.createGain();
                o.frequency.value = freq; o.type = 'sine';
                g.gain.setValueAtTime(0.06, audio.currentTime);
                g.gain.exponentialRampToValueAtTime(0.0001, audio.currentTime + 0.09);
                o.connect(g); g.connect(audio.destination);
                o.start(); o.stop(audio.currentTime + 0.1);
            } catch (e) { /* no sound is fine */ }
        }

        function press() {
            if (over) return;
            const now = performance.now();
            if (now - lastPress < 150) return;              // no mashing
            lastPress = now;
            if (now < start - period * 0.6) return;         // too early for the first beat

            const n = Math.round((now - start) / period);
            const delta = Math.abs(now - (start + Math.max(0, n) * period));
            let s = 0;
            if (delta <= 100) { s = 1; fb = 'Perfect'; fbColor = '#6fdc9c'; }
            else if (delta <= 190) { s = 0.7; fb = 'Good'; fbColor = '#b9e07a'; }
            else if (delta <= 300) { s = 0.35; fb = 'Okay'; fbColor = '#e0b04d'; }
            else { fb = delta > 0 && now < start + Math.max(0, n) * period ? 'Too early' : 'Too late'; fbColor = '#ff8a93'; }

            score += s; count++; pulse = now; fbAt = now;
            if (count >= total) { over = true; end(true, { count, accuracy: score / count }); }
        }
        L.on(cv, 'pointerdown', press);
        L.on(window, 'keydown', (e) => { if (e.code === 'Space' && !e.repeat) { e.preventDefault(); press(); } });

        function draw(now) {
            ctx.fillStyle = '#16181d';
            ctx.fillRect(0, 0, W, H);
            const cx = W / 2, cy = H / 2 + 6;

            // approaching ring: lands on the heart exactly on the beat
            const phase = ((now - start) % period + period) % period / period;   // 0 just after a beat, 1 at the next
            const r = 128 - phase * 82;
            ctx.strokeStyle = 'rgba(255,255,255,0.8)'; ctx.lineWidth = 4;
            ctx.beginPath(); ctx.arc(cx, cy, Math.max(46, r), 0, Math.PI * 2); ctx.stroke();
            ctx.strokeStyle = 'rgba(111,220,156,0.35)'; ctx.lineWidth = 3;
            ctx.beginPath(); ctx.arc(cx, cy, 46, 0, Math.PI * 2); ctx.stroke();

            // heart
            const sc = 1 + Math.max(0, 1 - (now - pulse) / 180) * 0.22;
            ctx.save();
            ctx.translate(cx, cy); ctx.scale(sc * 2.1, sc * 2.1);
            ctx.fillStyle = '#d12f3c';
            ctx.beginPath();
            ctx.moveTo(0, 14);
            ctx.bezierCurveTo(-30, -6, -16, -26, 0, -12);
            ctx.bezierCurveTo(16, -26, 30, -6, 0, 14);
            ctx.fill();
            ctx.restore();

            // feedback + progress
            if (now - fbAt < 500) {
                ctx.globalAlpha = 1 - (now - fbAt) / 500;
                ctx.fillStyle = fbColor; ctx.font = '800 22px Segoe UI, Arial'; ctx.textAlign = 'center';
                ctx.fillText(fb, cx, cy - 92);
                ctx.globalAlpha = 1;
            }
            ctx.textAlign = 'center';
            ctx.fillStyle = 'rgba(255,255,255,0.65)'; ctx.font = '600 12px Segoe UI, Arial';
            ctx.fillText('SPACE / CLICK on the beat', cx, H - 16);

            ctx.fillStyle = 'rgba(255,255,255,0.1)'; ctx.fillRect(40, 18, W - 80, 8);
            ctx.fillStyle = '#e8434f'; ctx.fillRect(40, 18, (W - 80) * (count / total), 8);
        }

        function loop(now) {
            const beat = Math.floor((now - start) / period);
            if (beat > lastBeat && now >= start) { lastBeat = beat; tick(880); }
            draw(now);
            stat(`${count}/${total}  ·  ${count ? Math.round(score / count * 100) : 0}% accuracy`);
            if (!over) raf = requestAnimationFrame(loop);
        }
        raf = requestAnimationFrame(loop);
        return () => { cancelAnimationFrame(raf); L.off(); if (audio) { try { audio.close(); } catch (e) { /* ignore */ } } };
    };

    // ------------------------------------------------------------------
    // heart monitor
    // ------------------------------------------------------------------
    const ecgCv = $('v-ecg'), ectx = ecgCv.getContext('2d');
    const EW = ecgCv.width, EH = ecgCv.height;
    const buf = new Array(EW).fill(0);
    let ph = 0, ecgLast = 0, ecgRaf = 0;
    const bump = (p, c, w, a) => a * Math.exp(-((p - c) ** 2) / (2 * w * w));
    const wave = (p) => bump(p, 0.18, 0.03, 0.12) + bump(p, 0.30, 0.012, -0.15) + bump(p, 0.33, 0.012, 1.0) + bump(p, 0.36, 0.012, -0.3) + bump(p, 0.6, 0.05, 0.2);

    function ecgLoop(now) {
        if (!S.open) { ecgRaf = 0; return; }
        const dt = Math.min(0.15, (now - ecgLast) / 1000);
        ecgLast = now;
        const k = Math.max(1, Math.round(dt * 70));
        for (let i = 0; i < k; i++) {
            ph = (ph + S.bpm / 60 / 70) % 1;
            buf.shift();
            buf.push(S.bpm > 0 ? wave(ph) : 0);
        }
        ectx.clearRect(0, 0, EW, EH);
        ectx.strokeStyle = S.bpm > 0 ? '#6fdc9c' : '#e8434f';
        ectx.lineWidth = 1.6;
        ectx.beginPath();
        for (let x = 0; x < EW; x++) {
            const y = EH * 0.72 - buf[x] * EH * 0.6;
            if (x === 0) ectx.moveTo(x, y); else ectx.lineTo(x, y);
        }
        ectx.stroke();
        ecgRaf = requestAnimationFrame(ecgLoop);
    }

    // ------------------------------------------------------------------
    // ECG / defibrillator: connect the leads, read the rhythm, charge, shock
    // ------------------------------------------------------------------
    const ECG_LEADS = [
        { id: 'RA', name: 'Right arm',  color: '#f3f5f9', pad: [372, 100] },
        { id: 'LA', name: 'Left arm',   color: '#f2c94c', pad: [528, 100] },
        { id: 'RL', name: 'Right leg',  color: '#4cc980', pad: [392, 288] },
        { id: 'LL', name: 'Left leg',   color: '#e8434f', pad: [508, 288] },
    ];
    const MON_W = 420, MON_H = 170;
    const E = {
        open: false, phase: 'idle', info: null, rhythm: null, joules: null, shocks: 0, max: 3,
        busy: false, charging: false, charged: false, chargeTimer: 0, holdTimer: 0,
        mode: 'none', buf: new Array(MON_W).fill(0), t: 0, ph: 0, last: 0, raf: 0, flatUntil: 0,
        parts: {}, errors: 0, audio: null, whine: null,
    };
    const esvg = $('e-svg');
    const mon = $('e-monitor'), mctx = mon.getContext('2d');
    const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
    const sv = (tag, attrs) => {
        const e = document.createElementNS(NS, tag);
        Object.keys(attrs || {}).forEach((k) => e.setAttribute(k, attrs[k]));
        return e;
    };

    function emsg(text, kind) {
        const m = $('e-msg');
        m.textContent = text || '';
        m.className = 'e-msg' + (kind ? ' ' + kind : '');
    }

    // ---- sound (small synthesized beeps, no files) ----
    function actx() {
        if (!E.audio) { try { E.audio = new (window.AudioContext || window.webkitAudioContext)(); } catch (e) { E.audio = null; } }
        return E.audio;
    }
    function beep(freq, dur, vol, type) {
        const a = actx(); if (!a) return;
        try {
            const o = a.createOscillator(), g = a.createGain();
            o.type = type || 'sine'; o.frequency.value = freq;
            g.gain.setValueAtTime(vol || 0.05, a.currentTime);
            g.gain.exponentialRampToValueAtTime(0.0001, a.currentTime + dur);
            o.connect(g); g.connect(a.destination); o.start(); o.stop(a.currentTime + dur + 0.02);
        } catch (e) { /* no sound is fine */ }
    }
    function startWhine(ms) {
        const a = actx(); if (!a) return;
        try {
            const o = a.createOscillator(), g = a.createGain();
            o.type = 'sawtooth';
            o.frequency.setValueAtTime(260, a.currentTime);
            o.frequency.exponentialRampToValueAtTime(1500, a.currentTime + ms / 1000);
            g.gain.value = 0.025;
            o.connect(g); g.connect(a.destination); o.start();
            E.whine = { o, g };
        } catch (e) { E.whine = null; }
    }
    function stopWhine() {
        if (!E.whine) return;
        try { E.whine.o.stop(); } catch (e) { /* already stopped */ }
        E.whine = null;
    }

    // ---- the lead board ----
    function svgPoint(ev) {
        const p = esvg.createSVGPoint();
        p.x = ev.clientX; p.y = ev.clientY;
        const m = esvg.getScreenCTM();
        return m ? p.matrixTransform(m.inverse()) : { x: 0, y: 0 };
    }
    const wireD = (x1, y1, x2, y2) => `M${x1} ${y1} C${x1 + 110} ${y1} ${x2 - 110} ${y2} ${x2} ${y2}`;

    let drag = null;

    function connectLead(id) {
        const p = E.parts[id];
        if (!p || E.done[id]) return;
        E.done[id] = true;
        const d = wireD(p.x, p.y, p.lead.pad[0], p.lead.pad[1]);
        p.wire.setAttribute('d', d); p.shadow.setAttribute('d', d);
        p.wire.style.display = p.shadow.style.display = '';
        p.pad.setAttribute('class', 'pad done');
        p.pad.style.fill = p.lead.color + '55';
        p.pad.style.stroke = p.lead.color;
        p.plug.setAttribute('class', 'plug done');
    }

    function buildBoard() {
        esvg.textContent = '';
        E.done = {}; E.parts = {}; E.errors = 0; drag = null;

        const body = sv('g');
        body.append(
            sv('circle', { class: 'skin', cx: 450, cy: 34, r: 24 }),
            sv('rect', { class: 'skin', x: 436, y: 54, width: 28, height: 16, rx: 5 }),
            sv('path', { class: 'skin', d: 'M372 74 Q450 60 528 74 L552 304 Q450 352 348 304 Z' }),
            sv('path', { class: 'heart', d: 'M472 150 C462 130 436 140 442 162 C446 178 466 190 472 198 C478 190 498 178 502 162 C508 140 482 130 472 150 Z' })
        );
        esvg.appendChild(body);

        const padG = sv('g'), wireG = sv('g'), boxG = sv('g');
        const slots = [62, 140, 218, 296];
        const order = ECG_LEADS.slice().sort(() => Math.random() - 0.5);

        ECG_LEADS.forEach((lead) => {
            const pad = sv('circle', { class: 'pad', cx: lead.pad[0], cy: lead.pad[1], r: 18 });
            const lab = sv('text', { class: 'padlabel', x: lead.pad[0], y: lead.pad[1] + 1, 'dominant-baseline': 'central' });
            lab.textContent = lead.id;
            padG.append(pad, lab);
            E.parts[lead.id] = { lead, pad };
        });

        order.forEach((lead, i) => {
            const y = slots[i], x = 150;
            const box = sv('rect', { class: 'box', x: 18, y: y - 28, width: 104, height: 56, rx: 10 });
            const code = sv('text', { class: 'code', x: 70, y: y - 7 }); code.textContent = lead.id;
            const nm = sv('text', { class: 'name', x: 70, y: y + 15 }); nm.textContent = lead.name;
            const stub = sv('path', { d: `M122 ${y} L${x} ${y}`, stroke: lead.color, 'stroke-width': 5, 'stroke-linecap': 'round', fill: 'none' });
            const shadow = sv('path', { class: 'wire-shadow', d: '' });
            const wire = sv('path', { class: 'wire', d: '', stroke: lead.color });
            shadow.style.display = wire.style.display = 'none';
            const plug = sv('circle', { class: 'plug', cx: x, cy: y, r: 13, fill: lead.color });
            boxG.append(box, code, nm, stub);
            wireG.append(shadow, wire);
            Object.assign(E.parts[lead.id], { x, y, wire, shadow, plug });

            plug.addEventListener('pointerdown', (ev) => {
                if (E.done[lead.id] || E.phase !== 'leads' || E.busy) return;
                ev.preventDefault();
                drag = { id: lead.id };
                shadow.style.display = wire.style.display = '';
                const d = wireD(x, y, x + 1, y);
                wire.setAttribute('d', d); shadow.setAttribute('d', d);
            });
        });
        esvg.append(padG, wireG, boxG);
        // plugs last so they sit on top of the wires
        ECG_LEADS.forEach((lead) => esvg.appendChild(E.parts[lead.id].plug));
    }

    function nearestPad(pt, maxDist) {
        let best = null, bd = maxDist;
        ECG_LEADS.forEach((l) => {
            const d = dist(pt.x, pt.y, l.pad[0], l.pad[1]);
            if (d <= bd) { best = l.id; bd = d; }
        });
        return best;
    }

    window.addEventListener('pointermove', (ev) => {
        if (!drag) return;
        const p = E.parts[drag.id], pt = svgPoint(ev);
        const d = wireD(p.x, p.y, pt.x, pt.y);
        p.wire.setAttribute('d', d); p.shadow.setAttribute('d', d);
        const near = nearestPad(pt, 30);
        ECG_LEADS.forEach((l) => {
            if (!E.done[l.id]) E.parts[l.id].pad.setAttribute('class', 'pad' + (near === l.id ? ' hot' : ''));
        });
    });

    window.addEventListener('pointerup', (ev) => {
        if (!drag) return;
        const id = drag.id, p = E.parts[id];
        drag = null;
        const hit = nearestPad(svgPoint(ev), 30);
        ECG_LEADS.forEach((l) => { if (!E.done[l.id]) E.parts[l.id].pad.setAttribute('class', 'pad'); });

        if (hit === id) {
            connectLead(id);
            beep(900, 0.07, 0.05);
            emsg('');
            if (ECG_LEADS.every((l) => E.done[l.id])) leadsComplete();
            return;
        }
        // not connected: pull the wire back
        p.wire.style.display = p.shadow.style.display = 'none';
        if (hit) {
            const pad = E.parts[hit].pad;
            pad.setAttribute('class', 'pad bad');
            setTimeout(() => { if (!E.done[hit]) pad.setAttribute('class', 'pad'); }, 450);
            E.errors++;
            beep(180, 0.15, 0.06, 'square');
            emsg(`${id} does not go there. Match each lead to the pad with the same name.`, 'err');
        }
    });

    // ---- monitor ----
    const MODE_LABEL = {
        none: ['NO SIGNAL', ''], busy: ['ANALYSING…', 'busy'], vf: ['VENTRICULAR FIBRILLATION', 'vf'],
        asystole: ['ASYSTOLE · FLATLINE', 'asystole'], sinus: ['SINUS RHYTHM', 'sinus'],
    };
    const MODE_COLOR = { none: '#59606d', busy: '#7fb0ff', vf: '#ffa86b', asystole: '#ff8a93', sinus: '#6fdc9c' };

    function setMode(m) {
        E.mode = m;
        const [text, cls] = MODE_LABEL[m] || MODE_LABEL.none;
        const el = $('e-rhythm');
        el.textContent = text;
        el.className = 'e-rhythm ' + cls;
    }

    function sample() {
        const t = E.t;
        if (performance.now() < E.flatUntil) return 0;
        switch (E.mode) {
            case 'vf':
                return (Math.sin(t * 19) * 0.38 + Math.sin(t * 31 + 1.3) * 0.3 + Math.sin(t * 7.3) * 0.25 + (Math.random() - 0.5) * 0.12) * (0.65 + 0.35 * Math.sin(t * 2.1));
            case 'asystole': return (Math.random() - 0.5) * 0.03;
            case 'busy': return Math.sin(t * 40) * 0.12 + (Math.random() - 0.5) * 0.1;
            case 'sinus': {
                const prev = E.ph;
                E.ph = (E.ph + 75 / 60 / 90) % 1;
                if (E.ph < prev) beep(1000, 0.06, 0.04);
                return wave(E.ph);
            }
            default: return 0;
        }
    }

    function monLoop(now) {
        if (!E.open) { E.raf = 0; return; }
        const dt = Math.min(0.15, (now - E.last) / 1000);
        E.last = now;
        const k = Math.max(1, Math.round(dt * 90));
        for (let i = 0; i < k; i++) { E.t += 1 / 90; E.buf.shift(); E.buf.push(sample()); }

        mctx.fillStyle = '#07090c';
        mctx.fillRect(0, 0, MON_W, MON_H);
        mctx.strokeStyle = 'rgba(76, 201, 128, 0.08)';
        mctx.lineWidth = 1;
        mctx.beginPath();
        for (let x = 0; x <= MON_W; x += 21) { mctx.moveTo(x + 0.5, 0); mctx.lineTo(x + 0.5, MON_H); }
        for (let y = 0; y <= MON_H; y += 21) { mctx.moveTo(0, y + 0.5); mctx.lineTo(MON_W, y + 0.5); }
        mctx.stroke();

        mctx.strokeStyle = MODE_COLOR[E.mode] || '#59606d';
        mctx.lineWidth = 2;
        mctx.lineJoin = 'round';
        mctx.beginPath();
        for (let x = 0; x < MON_W; x++) {
            const y = MON_H * 0.58 - E.buf[x] * MON_H * 0.42;
            if (x === 0) mctx.moveTo(x, y); else mctx.lineTo(x, y);
        }
        mctx.stroke();
        E.raf = requestAnimationFrame(monLoop);
    }

    // ---- controls ----
    function setControls() {
        const ready = E.phase === 'ready';
        const shockable = ready && E.rhythm === 'vf';
        $('e-charge').disabled = !(shockable && !E.charging && !E.charged && !E.busy);
        $('e-shock').disabled = !(E.charged && !E.busy);
        $('e-shock').classList.toggle('ready', E.charged);
        $('e-recheck').classList.toggle('hidden', !(ready && E.rhythm === 'asystole'));
        $('e-recheck').disabled = E.busy;
        const locked = E.charging || E.charged || !ready;
        document.querySelectorAll('#e-energy .btn').forEach((b) => {
            b.disabled = locked;
            b.classList.toggle('on', Number(b.dataset.j) === E.joules);
        });
        $('e-stat').textContent = E.phase === 'ready' ? `Failed shocks ${E.shocks}/${E.max}` : '';

        const hint = $('e-hint');
        if (E.phase === 'leads') hint.textContent = 'Drag each lead from the left onto the pad with the same name.';
        else if (E.phase === 'analyse') hint.textContent = 'Reading the rhythm…';
        else if (E.rhythm === 'vf') hint.textContent = 'Shockable rhythm. Pick an energy, charge, then shock.';
        else if (E.rhythm === 'asystole') hint.textContent = 'Flatline: do NOT shock. Press Esc, give adrenaline, then come back and re-check.';
    }

    function resetCharge() {
        clearInterval(E.chargeTimer); clearTimeout(E.holdTimer);
        stopWhine();
        E.charging = E.charged = false;
        $('e-chargebar').style.width = '0';
        $('e-chargetxt').textContent = 'NOT CHARGED';
        document.querySelector('.e-charge').classList.remove('ready');
    }

    function buildEnergy() {
        const box = $('e-energy');
        box.textContent = '';
        (E.info.energies || []).forEach((en) => {
            const b = h('button', 'btn', en.joules + ' J');
            b.dataset.j = en.joules;
            b.addEventListener('click', () => { if (E.charging || E.charged) return; E.joules = en.joules; setControls(); });
            box.appendChild(b);
        });
        E.joules = E.info.energies && E.info.energies.length ? E.info.energies[Math.min(1, E.info.energies.length - 1)].joules : null;
    }

    async function ecall(name, data) {
        const r = await tpost(name, data);
        if (!r.ok) {
            emsg(typeof r.res === 'string' ? r.res : typeof r.info === 'string' ? r.info : 'Something went wrong.', 'err');
            return null;
        }
        const res = r.res || r.info;
        if (res && res.data) applyData(res.data);
        return res;
    }

    // ---- flow ----
    async function leadsComplete() {
        E.phase = 'analyse'; E.busy = true; setControls();
        emsg('Leads connected. Checking the signal…');
        const res = await ecall('ecgLeads');
        E.busy = false;
        if (!E.open) return;
        if (!res || res.result !== 'ok') {
            if (res && res.msg) emsg(res.msg, 'err');
            E.phase = 'leads'; buildBoard(); setControls();
            return;
        }
        analyse();
    }

    async function analyse() {
        E.phase = 'analyse'; E.busy = true; resetCharge(); setMode('busy'); setControls();
        emsg('');
        await sleep(1800);
        if (!E.open) return;
        const res = await ecall('ecgRhythm');
        E.busy = false;
        if (!E.open) return;
        if (!res || res.result !== 'ok') {
            if (res && res.msg) emsg(res.msg, 'err');
            E.phase = 'leads'; buildBoard(); setMode('none'); setControls();
            return;
        }
        E.rhythm = res.rhythm; E.shocks = res.shocks || 0; E.max = res.maxShocks || E.max;
        E.phase = 'ready';
        setMode(E.rhythm);
        beep(E.rhythm === 'vf' ? 700 : 300, 0.2, 0.05);
        setControls();
    }

    async function doCharge() {
        if (E.charging || E.charged || E.busy || !E.joules) return;
        E.busy = true; setControls();
        const res = await ecall('ecgCharge', { joules: E.joules });
        E.busy = false;
        if (!res || res.result !== 'ok') { if (res && res.msg) emsg(res.msg, 'err'); setControls(); return; }

        emsg('Charging…');
        E.charging = true; setControls();
        const ms = E.info.chargeMs || 2500, t0 = performance.now();
        startWhine(ms);
        E.chargeTimer = setInterval(() => {
            const f = Math.min(1, (performance.now() - t0) / ms);
            $('e-chargebar').style.width = (f * 100) + '%';
            $('e-chargetxt').textContent = 'CHARGING ' + Math.round(f * 100) + '%';
            if (f < 1) return;
            clearInterval(E.chargeTimer);
            stopWhine();
            E.charging = false; E.charged = true;
            $('e-chargetxt').textContent = `CHARGED ${E.joules} J`;
            document.querySelector('.e-charge').classList.add('ready');
            beep(1200, 0.25, 0.06);
            emsg('Charged. Clear the patient, then press SHOCK.', 'ok');
            E.holdTimer = setTimeout(() => {
                if (!E.charged) return;
                resetCharge();
                emsg('The charge dissipated. Charge again.', 'err');
                setControls();
            }, E.info.holdMs || 15000);
            setControls();
        }, 40);
    }

    async function doShock() {
        if (!E.open || !E.charged || E.busy) return;
        E.busy = true; E.charged = false;
        clearTimeout(E.holdTimer);
        setControls();
        const res = await ecall('ecgShock');
        E.busy = false;

        // the jolt
        const fl = $('e-flash');
        fl.classList.remove('go'); void fl.offsetWidth; fl.classList.add('go');
        beep(70, 0.3, 0.18, 'square');
        E.flatUntil = performance.now() + 800;
        resetCharge();
        if (!res) { setControls(); return; }

        emsg(res.msg || '', res.result === 'ok' ? 'ok' : 'err');
        if (res.revived) {
            E.phase = 'done';
            setTimeout(() => { if (E.open) { setMode('sinus'); beep(1000, 0.08, 0.05); } }, 850);
            setTimeout(() => closeEcg(true), 2300);
            setControls();
            return;
        }
        if (res.backToCpr) {
            E.phase = 'done';
            setTimeout(() => closeEcg(true), 1800);
            setControls();
            return;
        }
        E.shocks = res.shocks != null ? res.shocks : E.shocks;
        E.max = res.maxShocks || E.max;
        setControls();
    }

    async function openEcg() {
        if (S.busy || !S.data || !S.data.cpr.ecgReady) return;
        setBusy(true);
        const r = await tpost('ecgBegin');
        if (!r.ok) { setBusy(false); handle(r); return; }

        E.info = r.info;
        E.open = true; E.busy = false; E.rhythm = null;
        E.shocks = r.info.shocks || 0; E.max = r.info.maxShocks || 3;
        resetCharge(); buildEnergy(); buildBoard();
        E.buf.fill(0); setMode('none'); emsg('');
        $('ecg').classList.remove('hidden');
        if (!E.raf) { E.last = performance.now(); E.raf = requestAnimationFrame(monLoop); }

        if (r.info.connected) {
            ECG_LEADS.forEach((l) => connectLead(l.id));
            analyse();
        } else {
            E.phase = 'leads';
            setControls();
        }
    }

    function closeEcg(tellGame) {
        if (!E.open) return;
        E.open = false; E.phase = 'idle';
        resetCharge();
        $('ecg').classList.add('hidden');
        if (E.audio) { try { E.audio.close(); } catch (e) { /* ignore */ } E.audio = null; }
        if (tellGame) tpost('ecgClose');
        setBusy(false);
    }

    // the button puts the machine on the floor (the game closes this screen and lets you aim it);
    // the ECG screen itself opens when you press E at the machine
    async function placeEcg() {
        if (S.busy || !S.data || !S.data.cpr.ecgReady || !S.data.ecg.have) return;
        await tpost('ecgPlace');
    }
    $('t-ecg').addEventListener('click', placeEcg);
    $('e-charge').addEventListener('click', doCharge);
    $('e-shock').addEventListener('click', doShock);
    $('e-recheck').addEventListener('click', () => { if (!E.busy) analyse(); });
    window.addEventListener('keydown', (e) => {
        if (E.open && e.code === 'Space') { e.preventDefault(); doShock(); }
    });

    // ------------------------------------------------------------------
    // open / close
    // ------------------------------------------------------------------
    function openPanel(data, autoEcg) {
        S.open = true;
        S.sel = null;
        S.cache = {};
        S.busy = false;
        buf.fill(0);
        root.classList.remove('hidden');
        $('game').classList.add('hidden');
        $('t-toast').classList.add('hidden');
        applyData(data);
        if (!ecgRaf) { ecgLast = performance.now(); ecgRaf = requestAnimationFrame(ecgLoop); }
        if (autoEcg) openEcg();
    }

    function closePanel() {
        closeEcg(false);
        if (S.game) { S.game.done = true; S.game.stop(); S.game = null; }
        S.open = false;
        S.data = null;
        root.classList.add('hidden');
        $('game').classList.add('hidden');
    }

    window.addEventListener('message', (e) => {
        const m = e.data || {};
        if (m.action === 'treatOpen') openPanel(m.data, m.autoEcg === true);
        else if (m.action === 'treatUpdate') { if (S.open) applyData(m.data); }
        else if (m.action === 'treatClose') closePanel();
    });

    window.addEventListener('keydown', (e) => {
        if (!S.open) return;
        if (e.key === 'Escape') {
            e.preventDefault();
            if (E.open) closeEcg(true); else if (S.game) cancelGame(); else tpost('treatClose');
        }
    });
})();

// ---------------------------------------------------------------------------
// Equipment ped menu
// ---------------------------------------------------------------------------
(() => {
    'use strict';
    const $ = (id) => document.getElementById(id);
    const root = $('equip');
    let isOpen = false, toastTimer = null;

    function qpost(name, data) {
        return fetch(`https://${GetParentResourceName()}/${name}`, {
            method: 'POST',
            headers: { 'Content-Type': 'application/json; charset=UTF-8' },
            body: JSON.stringify(data || {}),
        }).then((r) => r.json()).catch(() => ({ ok: false, res: 'No answer from the game.' }));
    }

    function toast(text, kind) {
        const t = $('q-toast');
        t.textContent = text;
        t.className = kind || '';
        clearTimeout(toastTimer);
        toastTimer = setTimeout(() => t.classList.add('hidden'), 2800);
    }

    function build(data) {
        $('q-title').textContent = data.title || 'Medical equipment';
        const list = $('q-list');
        list.textContent = '';
        (data.items || []).forEach((it) => {
            let qty = 1;
            const row = document.createElement('div');
            row.className = 'q-item' + (it.item === 'ecg_kit' ? ' feature' : '');
            row.insertAdjacentHTML('beforeend', window.kvaIcon ? window.kvaIcon(it.icon || 'pill') : '');

            const txt = document.createElement('div');
            txt.className = 'q-txt';
            const nm = document.createElement('div'); nm.className = 'q-name'; nm.textContent = it.label;
            const ds = document.createElement('div'); ds.className = 'q-desc'; ds.textContent = it.desc || '';
            txt.append(nm, ds);

            const q = document.createElement('div');
            q.className = 'q-qty';
            const minus = document.createElement('button'); minus.className = 'btn'; minus.textContent = '-';
            const num = document.createElement('b'); num.textContent = '1';
            const plus = document.createElement('button'); plus.className = 'btn'; plus.textContent = '+';
            const max = it.max || 1;
            minus.disabled = true; plus.disabled = max <= 1;
            const sync = () => { num.textContent = String(qty); minus.disabled = qty <= 1; plus.disabled = qty >= max; };
            minus.addEventListener('click', () => { qty = Math.max(1, qty - 1); sync(); });
            plus.addEventListener('click', () => { qty = Math.min(max, qty + 1); sync(); });
            q.append(minus, num, plus);

            const take = document.createElement('button'); take.className = 'btn go'; take.textContent = 'Take';
            take.addEventListener('click', async () => {
                take.disabled = true;
                const r = await qpost('equipTake', { item: it.item, amount: qty });
                take.disabled = false;
                if (r.ok) toast((r.res && r.res.msg) || 'Taken.', 'ok');
                else toast(typeof r.res === 'string' ? r.res : 'Could not take that.', 'err');
            });

            row.append(txt, q, take);
            list.appendChild(row);
        });
    }

    window.addEventListener('message', (e) => {
        const m = e.data || {};
        if (m.action === 'equipOpen') {
            build(m.data || {});
            isOpen = true;
            $('q-toast').classList.add('hidden');
            root.classList.remove('hidden');
        } else if (m.action === 'equipClose') {
            isOpen = false;
            root.classList.add('hidden');
        }
    });

    $('q-close').addEventListener('click', () => qpost('equipClose'));
    window.addEventListener('keydown', (e) => {
        if (isOpen && (e.key === 'Escape' || e.key === 'Backspace')) { e.preventDefault(); qpost('equipClose'); }
    });
})();

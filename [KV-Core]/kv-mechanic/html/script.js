(() => {
const RES = typeof GetParentResourceName === 'function' ? GetParentResourceName() : 'kv-mechanic';
const $ = (id) => document.getElementById(id);

function post(name, data) {
    return fetch(`https://${RES}/${name}`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify(data || {}),
    }).then((r) => r.json()).catch(() => ({}));
}

let cur = '£';
let rootId = 'mods';
let stack = [];                 // [{ id, node, sel }]
let state = { cart: [], count: 0, total: 0 };
let cartMap = {};
let busy = false;
let lastHover = null;
let hoverTimer = null;
let msgTimer = null;

const money = (n) => cur + Math.floor(Number(n) || 0).toLocaleString('en-GB');
const topNode = () => stack[stack.length - 1];
const selectable = (r) => r && r.t !== 'h' && r.t !== 'info';

// same signature the Lua side uses, so a ticked line can be matched with its row
function sigOf(v) {
    if (v && typeof v === 'object') {
        if (v.idx !== undefined) return v.idx === -1 ? 'stock' : `${v.type}:${v.idx}`;
        if (v.id !== undefined) return String(v.id);
    }
    return String(v);
}

function setState(s) {
    if (!s) return;
    state = s;
    cur = s.currency || cur;
    cartMap = {};
    (s.cart || []).forEach((l) => { cartMap[l.key] = l; });
}

function flash(text, err) {
    const m = $('msg');
    m.textContent = text || '';
    m.classList.toggle('err', !!err);
    clearTimeout(msgTimer);
    if (text) msgTimer = setTimeout(() => { m.textContent = ''; }, 3200);
}

// ---------------------------------------------------------------------------------------------
// Rendering
// ---------------------------------------------------------------------------------------------
function el(tag, cls, text) {
    const e = document.createElement(tag);
    if (cls) e.className = cls;
    if (text !== undefined && text !== null) e.textContent = text;
    return e;
}

function buildRow(r, i, node) {
    if (r.t === 'h') return el('div', 'head', r.label);

    const row = el('div', 'row ' + r.t);
    const ticked = r.t === 'opt' && cartMap[r.key] && sigOf(cartMap[r.key].value) === r.sig;
    if (ticked) row.classList.add('ticked');
    if (r.accent) row.classList.add('accent');
    if (r.disabled) row.classList.add('disabled');
    if (r.stock) row.classList.add('stock');
    if (selectable(r) && i === topNode().sel) row.classList.add('sel');

    if (r.t === 'opt') row.appendChild(el('span', 'idx', String(r.idx)));
    if (r.swatch) {
        const sw = el('span', 'sw');
        sw.style.background = r.swatch;
        row.appendChild(sw);
    }

    const lab = el('div', 'lab');
    lab.appendChild(el('b', '', r.label));
    if (r.t === 'nav' && r.ins) lab.appendChild(el('small', '', 'On car: ' + r.ins));
    else if (r.sub) lab.appendChild(el('small', '', r.sub));
    if (r.t === 'nav' && r.ord) lab.appendChild(el('small', 'new', 'In order: ' + r.ord));
    row.appendChild(lab);

    const right = el('div', 'right');
    if (r.t === 'info') {
        if (r.ins !== undefined) right.appendChild(el('span', 'price' + (r.strong ? ' strong' : ''), r.ins));
    } else {
        if (r.t === 'opt' && r.onCar) right.appendChild(el('em', 'tag car', 'ON CAR'));
        if (r.price !== undefined && r.price !== null) {
            right.appendChild(el('span', 'price', r.t === 'opt' && r.price === 0 ? 'Free' : money(r.price)));
        }
        if (r.t === 'opt') right.appendChild(el('span', 'box', '\u2713'));
        if (r.t === 'nav') right.appendChild(el('span', 'chev', '\u203A'));
    }
    row.appendChild(right);

    if (selectable(r)) {
        row.addEventListener('click', () => {
            if (busy) return;
            topNode().sel = i;
            render();
            sendHover(true);
            activate();
        });
    }
    return row;
}

function renderInfo() {
    const t = topNode();
    const r = t.node.rows[t.sel];
    const box = $('info');
    let car, sel, ord;

    if (r && r.t === 'opt') {
        car = t.node.ins || '-';
        sel = `${r.idx} \u00b7 ${r.label}`;
        const l = cartMap[r.key];
        ord = l ? `${l.idx} \u00b7 ${l.opt}` : 'Nothing ticked';
    } else if (r && r.t === 'nav' && r.key) {
        car = r.ins || '-';
        sel = '-';
        ord = r.ord || 'Nothing ticked';
    } else {
        box.classList.add('hidden');
        return;
    }
    $('i-car').textContent = car;
    $('i-sel').textContent = sel;
    $('i-ord').textContent = ord;
    box.classList.remove('hidden');
}

function renderHints() {
    const t = topNode();
    const h = $('hints');
    h.textContent = '';
    const add = (k, v) => {
        const s = el('span');
        s.appendChild(el('b', '', k));
        s.appendChild(document.createTextNode(v));
        h.appendChild(s);
    };
    const r = t.node.rows[t.sel];
    add('\u2191 \u2193', 'Move');
    add('Enter', r && r.t === 'opt' ? 'Tick / untick' : r && r.t === 'act' ? 'Select' : 'Open');
    if (t.node.targets) add('\u2190 \u2192', 'Primary / Secondary');
    if (t.node.tabs) add('Q E', 'Tabs');
    add('Bksp', stack.length > 1 ? 'Back' : 'Close');
    add('Tab', 'Receipts');
    add('Esc', stack.length > 1 ? 'Back' : 'Close');
}

function render() {
    const t = topNode();
    if (!t) return;
    const n = t.node;

    $('title').textContent = n.title || '';
    $('sub').textContent = n.sub || '';
    $('crumbs').textContent = stack.map((s) => s.node.title).join('  \u203A  ');

    // tabs replace the breadcrumb and the order pill on the Paint & colours screens
    const tabsEl = $('tabs');
    tabsEl.textContent = '';
    const hasTabs = !!(n.tabs && n.tabs.length);
    tabsEl.classList.toggle('hidden', !hasTabs);
    $('crumbs').classList.toggle('hidden', hasTabs);
    $('pill').classList.toggle('hidden', hasTabs);
    if (hasTabs) {
        n.tabs.forEach((tb) => {
            const b = el('button', 'tab' + (tb.active ? ' active' : ''), tb.label);
            b.type = 'button';
            if (tb.badge) b.appendChild(el('em', '', String(tb.badge)));
            b.addEventListener('click', () => goTab(tb));
            tabsEl.appendChild(b);
        });
    }

    const pill = $('pill');
    pill.classList.toggle('has', state.count > 0);
    $('pill-label').textContent = state.count > 0 ? `Receipts \u00b7 ${state.count} item${state.count === 1 ? '' : 's'}` : 'Receipts (empty)';
    $('pill-total').textContent = state.count > 0 ? money(state.total) : '';

    const list = $('list');
    const scroll = list.scrollTop;
    list.textContent = '';
    n.rows.forEach((r, i) => list.appendChild(buildRow(r, i, n)));
    list.scrollTop = scroll;
    const selEl = list.querySelector('.row.sel');
    if (selEl) selEl.scrollIntoView({ block: 'nearest' });

    renderInfo();
    renderHints();
}

// ---------------------------------------------------------------------------------------------
// Navigation
// ---------------------------------------------------------------------------------------------
function firstSelectable(node, from) {
    for (let i = from; i < node.rows.length; i++) if (selectable(node.rows[i])) return i;
    for (let i = 0; i < from; i++) if (selectable(node.rows[i])) return i;
    return 0;
}

async function fetchNode(id, extra) {
    const res = await post('node', Object.assign({ id }, extra || {}));
    if (res.state) setState(res.state);
    return res.node;
}

async function openNode(id, extra) {
    busy = true;
    const node = await fetchNode(id, extra);
    busy = false;
    if (!node) { flash('That is not available on this vehicle.', true); return false; }
    stack.push({ id, node, sel: firstSelectable(node, 0) });
    flash('');
    render();
    sendHover(true);
    return true;
}

async function reload() {
    const t = topNode();
    if (!t) return;
    busy = true;
    const node = await fetchNode(t.id);
    busy = false;
    if (!node) { back(); return; }
    t.node = node;
    if (t.sel >= node.rows.length || !selectable(node.rows[t.sel])) t.sel = firstSelectable(node, Math.min(t.sel, node.rows.length - 1));
    render();
    sendHover(true);
}

async function back() {
    if (busy) return;
    if (stack.length <= 1) { post('close'); return; }
    post('unhover');
    lastHover = null;
    stack.pop();
    await reload();
}

function move(d) {
    const t = topNode();
    if (!t || busy) return;
    const rows = t.node.rows;
    let i = t.sel;
    for (let c = 0; c < rows.length; c++) {
        i = (i + d + rows.length) % rows.length;
        if (selectable(rows[i])) break;
    }
    t.sel = i;
    render();
    sendHover(false);
}

async function switchTarget(dir) {
    const t = topNode();
    if (!t || busy || !t.node.targets) return;
    const next = t.node.targets === 'primary' ? 'secondary' : 'primary';
    busy = true;
    const node = await fetchNode(t.id, { target: next });
    busy = false;
    if (!node) return;
    t.node = node;
    flash(`Now painting the ${next} colour.`);
    render();
    sendHover(true);
}

function sendHover(immediate) {
    clearTimeout(hoverTimer);
    const t = topNode();
    if (!t) return;
    const r = t.node.rows[t.sel];
    const run = () => {
        if (r && r.t === 'opt') {
            const sig = r.key + '|' + r.sig;
            if (sig === lastHover) return;
            lastHover = sig;
            post('hover', { key: r.key, value: r.value, cat: r.cat || t.node.cat });
        } else if (lastHover !== null) {
            lastHover = null;
            post('unhover');
        }
    };
    if (immediate) { lastHover = null; run(); }
    else hoverTimer = setTimeout(run, 70);
}

async function activate() {
    const t = topNode();
    if (!t || busy) return;
    const r = t.node.rows[t.sel];
    if (!r || !selectable(r)) return;

    if (r.t === 'nav') {
        await openNode(r.id);
    } else if (r.t === 'opt') {
        busy = true;
        const res = await post('toggle', { key: r.key, value: r.value, cat: r.cat || t.node.cat, opt: r.label, idx: r.idx });
        busy = false;
        if (res.state) setState(res.state);
        flash(res.msg || '', !res.ok);
        lastHover = null;
        await reload();
    } else if (r.t === 'act') {
        if (r.disabled) { flash('Not enough money in that account.', true); return; }
        busy = true;
        const res = await post('act', { act: r.act });
        busy = false;
        if (res.state) setState(res.state);
        if (res.msg) flash(res.msg, !res.ok);
        if (res.go) {
            stack = [];
            await openNode(rootId);
            await openNode(res.go);
            flash('Receipt printed and added to your inventory.');
        } else {
            await reload();
        }
    }
}

async function goTab(tab) {
    if (busy || !tab) return;
    if (tab.active && stack.length <= 1) return;     // already on that tab's first screen
    post('unhover');
    lastHover = null;
    const old = stack;
    stack = [];
    const ok = await openNode(tab.id, tab.target ? { target: tab.target } : undefined);
    if (!ok) { stack = old; render(); }
}

function stepTab(d) {
    const t = topNode();
    const tabs = t && t.node.tabs;
    if (!tabs || busy) return;
    const i = Math.max(0, tabs.findIndex((x) => x.active));
    goTab(tabs[(i + d + tabs.length) % tabs.length]);
}

function goOrder() {
    const t = topNode();
    if (!t || busy || t.id === 'order' || t.id.startsWith('receipt:')) return;
    openNode('order');
}

// ---------------------------------------------------------------------------------------------
// Keys + messages
// ---------------------------------------------------------------------------------------------
window.addEventListener('keydown', (e) => {
    if ($('app').classList.contains('hidden')) return;
    switch (e.key) {
        case 'ArrowUp': move(-1); break;
        case 'ArrowDown': move(1); break;
        case 'PageUp': for (let i = 0; i < 5; i++) move(-1); break;
        case 'PageDown': for (let i = 0; i < 5; i++) move(1); break;
        case 'ArrowLeft': case 'ArrowRight': switchTarget(); break;
        case 'Enter': if (!e.repeat) activate(); break;
        case 'Backspace': case 'Escape': if (!e.repeat) back(); break;
        case 'Tab': if (!e.repeat) goOrder(); break;
        case 'q': case 'Q': if (!e.repeat) stepTab(-1); break;
        case 'e': case 'E': if (!e.repeat) stepTab(1); break;
        default: return;
    }
    e.preventDefault();
});

$('pill').addEventListener('click', goOrder);

window.addEventListener('message', async (event) => {
    const d = event.data || {};
    if (d.action === 'open') {
        cur = d.currency || '£';
        rootId = d.root || 'mods';
        $('veh').textContent = d.vehicle || 'Vehicle';
        $('plate').textContent = d.plate || '';
        stack = [];
        state = { cart: [], count: 0, total: 0 };
        cartMap = {};
        lastHover = null;
        busy = false;
        $('app').classList.remove('hidden');
        await openNode(d.root || 'mods');
    } else if (d.action === 'close') {
        $('app').classList.add('hidden');
        stack = [];
        lastHover = null;
    } else if (d.action === 'progress') {
        startProgress(d.label, d.duration, d.hint);
    } else if (d.action === 'progressStop') {
        stopProgress(d.result);
    }
});

// ---- Progress bar (repair) ----
let pgTimer = null, pgHide = null;
function startProgress(label, duration, hint) {
    clearInterval(pgTimer); clearTimeout(pgHide);
    const box = $('progress'), fill = $('pg-fill');
    box.classList.remove('hidden', 'done', 'fail');
    $('pg-label').textContent = label || 'Working...';
    $('pg-hint').textContent = hint || '';
    $('pg-hint').style.display = hint ? 'block' : 'none';
    const total = Math.max(500, Number(duration) || 5000);
    const t0 = performance.now();
    const tick = () => {
        const p = Math.min(1, (performance.now() - t0) / total);
        fill.style.width = (p * 100).toFixed(1) + '%';
        $('pg-pct').textContent = Math.floor(p * 100) + '%';
        if (p >= 1) clearInterval(pgTimer);
    };
    tick();
    pgTimer = setInterval(tick, 50);
}
function stopProgress(result) {
    clearInterval(pgTimer); clearTimeout(pgHide);
    const box = $('progress');
    if (result === 'done') { box.classList.add('done'); $('pg-fill').style.width = '100%'; $('pg-pct').textContent = '100%'; }
    else if (result === 'fail') { box.classList.add('fail'); }
    pgHide = setTimeout(() => box.classList.add('hidden'), result ? 600 : 0);
}

// =============================================================================================
// TILL
// =============================================================================================
const T = {
    open: false, order: null, busy: false, canDiscount: false,
    presets: [], named: [], bossOnly: false, maxPercent: 50, allowCustom: true, allowFlat: true,
    view: 'bill', dMode: 'none', dValue: 0, dNamed: null, msgTimer: null,
    station: 'till', shopName: '', carPlate: null, needCar: false,
    active: null, at: 0, processSeconds: 30, stageTimer: null,
};
const STATION_TEXT = {
    till: {
        title: 'Till', sub: 'Put a mods receipt in the stash to see the price', note: 'Mods receipts only',
        how: 'Open the stash, drag a <b>mods receipt</b> in from your inventory, then close the inventory. It shows up here.',
    },
    booth: {
        title: 'Respray booth', sub: 'Put a respray receipt in the stash, then charge the customer', note: 'Respray receipts only',
        how: 'Open the stash, drag a <b>respray receipt</b> in, close the inventory, then charge the customer. Then add the empty <b>spray cans</b> and close the slots. After processing, collect them here and use them on the car.',
    },
};

function tillFlash(text, err) {
    const m = $('till-msg');
    m.textContent = text || '';
    m.classList.toggle('err', !!err);
    clearTimeout(T.msgTimer);
    if (text) T.msgTimer = setTimeout(() => { m.textContent = ''; }, 3600);
}

// the same rule the server uses (the server always re-checks)
function tillDiscountAmount() {
    if (!T.order || T.dMode === 'none') return { amount: 0 };
    const base = T.order.total;
    const cap = Math.floor(base * T.maxPercent / 100);
    const v = Number(T.dValue);
    if (!(v > 0)) return { amount: 0, err: 'Enter a discount above 0.' };
    if (T.dMode === 'percent' || T.dMode === 'named') {
        if (v > T.maxPercent) return { amount: 0, err: `The most you can take off is ${T.maxPercent}%.` };
        return { amount: Math.min(Math.floor(base * v / 100), cap) };
    }
    const f = Math.floor(v);
    if (f > cap) return { amount: 0, err: `The most you can take off is ${money(cap)} (${T.maxPercent}%).` };
    return { amount: f };
}

function discLabel() {
    if (T.dMode === 'named' && T.dNamed) return `${T.dNamed.name} (${T.dNamed.pct}%)`;
    if (T.dMode === 'percent') return `${T.dValue}%`;
    if (T.dMode === 'flat') return money(Math.floor(Number(T.dValue)));
    return '';
}

function tillSummary() {
    const o = T.order;
    if (!o) return null;
    const d = tillDiscountAmount();
    return { due: Math.max(0, o.total - d.amount), discount: d.amount, err: d.err, label: discLabel() };
}

function resetDiscount() {
    T.dMode = 'none'; T.dValue = 0; T.dNamed = null;
    $('dc-pct').value = ''; $('dc-flat').value = '';
}

function renderTill() {
    const o = T.order;
    const sum = tillSummary();

    // receipt slot
    $('slot').classList.toggle('full', !!o);
    $('slot-empty').classList.toggle('hidden', !!o);
    $('slot-card').classList.toggle('hidden', !o);
    $('slot-clear').classList.toggle('hidden', !o);
    $('stash-open').textContent = o ? 'Swap receipt' : 'Open receipt stash';
    $('stash-open').disabled = T.busy;
    const tx = STATION_TEXT[T.station] || STATION_TEXT.till;
    $('till-title').textContent = T.shopName ? `${tx.title} \u00b7 ${T.shopName}` : tx.title;
    $('slot-note').textContent = tx.note;
    const where = T.station === 'booth' ? 'booth' : 'till';
    $('slot-cap').textContent = `Receipt on the ${where}`;
    $('howto').innerHTML = tx.how;
    $('till-sub').textContent = o
        ? (T.station === 'booth' ? `Order #${o.id} is ready to process and charge` : `Order #${o.id} on the till`)
        : tx.sub;
    if (o) {
        const c = $('slot-card');
        c.textContent = '';
        c.appendChild(el('span', 'plate', o.plate));
        c.appendChild(el('b', '', money(o.total)));
        c.appendChild(el('small', '', `Order #${o.id} \u00b7 ${o.date}`));
    }

    // screen
    $('screen-total').textContent = money(o ? sum.due : 0);
    $('screen-sub').textContent = o
        ? (sum.discount > 0 ? `Receipt ${money(o.total)} less ${money(sum.discount)} discount` : `Order #${o.id} \u00b7 ${o.plate}`)
        : `No receipt on the ${where}`;

    // bill
    const bill = $('bill');
    bill.textContent = '';
    if (o) {
        o.lines.forEach((l) => {
            const r = el('div', 'bl');
            const lab = el('div', 'lab');
            lab.appendChild(el('b', '', l.label));
            lab.appendChild(el('small', '', l.opt));
            if (l.hex) { const sw = el('i', 'sw'); sw.style.background = l.hex; r.appendChild(sw); }
            r.appendChild(lab);
            r.appendChild(el('span', 'price', money(l.price)));
            bill.appendChild(r);
        });
        const add = (label, val, cls) => {
            const r = el('div', 'bl sum ' + (cls || ''));
            const lab = el('div', 'lab'); lab.appendChild(el('b', '', label));
            r.appendChild(lab);
            r.appendChild(el('span', 'price', val));
            bill.appendChild(r);
        };
        add('Parts', money(o.subtotal));
        if (o.labour > 0) add('Labour', money(o.labour));
        if (o.discount > 0) add('Staff discount', '-' + money(o.discount), 'minus');
        if (sum.discount > 0) add(sum.label ? `Discount \u00b7 ${sum.label}` : 'Till discount', '-' + money(sum.discount), 'minus');
        add('Total', money(sum.due), 'grand');
    }
    renderStage();

    // spray can buttons (booth only, once the receipt has been processed)
    const a = T.station === 'booth' && !o ? T.active : null;
    const waiting = !!a && a.stage === 'cans';
    $('cans-load').classList.toggle('hidden', !waiting);
    $('cans-get').classList.toggle('hidden', !(waiting && T.giveEmpty));
    $('cans-collect').classList.toggle('hidden', !(a && a.stage === 'complete' && a.pending > 0));
    $('stash-open').classList.toggle('hidden', waiting || (!!a && (a.stage === 'processing' || (a.stage === 'complete' && a.pending > 0))));
    // while an order is at the spray can steps there is nothing to pay, so hide the receipt box, total and customer
    const canStep = !!a && (a.stage === 'cans' || a.stage === 'processing');
    ['slot-cap', 'slot', 'screen', 'bill', 'cust', 'pay'].forEach((id) => $(id).classList.toggle('hidden', canStep));
    // no customer ID or charge button until a receipt has been added
    ['cust', 'pay'].forEach((id) => $(id).classList.toggle('hidden', !o || canStep));
    // cans ready: the screen shows nothing but the collect button
    const collectOnly = !!a && a.stage === 'complete' && a.pending > 0;
    $('till-body').classList.toggle('collect-only', collectOnly);
    $('till-sub').classList.toggle('hidden', collectOnly);
    // booth with no receipt: no receipt box or total, they only show on the charging screen
    const noReceipt = T.station === 'booth' && !o;
    ['slot-cap', 'slot', 'screen', 'bill'].forEach((id) => $(id).classList.toggle('hidden', canStep || noReceipt));
    $('till-body').classList.toggle('idle', noReceipt && !canStep);
    ['cans-load', 'cans-get', 'cans-collect'].forEach((id) => { $(id).disabled = T.busy; });

    // tabs (Till / Booth + Discounts) and the discounts view
    renderDiscView(o, sum, !(canStep || collectOnly || noReceipt));

    // customer + charge
    const cid = Math.floor(Number($('cust-id').value));
    const pay = $('pay');
    const warn = boothWarning();
    pay.disabled = !o || T.busy || !!sum.err || !(cid > 0) || !!warn;
    pay.textContent = !o ? 'Charge customer'
        : (cid > 0 ? `Charge ID ${cid} \u00b7 ${money(sum.due)}` : 'Type the customer\u2019s ID');
    const w = $('st-warn');
    w.classList.toggle('hidden', !warn);
    w.textContent = warn || '';
}

// ---- tabs + the Discounts view (the same screen is used by the till and the respray booth) ----
function renderDiscView(o, sum, showTabs) {
    if (!showTabs) T.view = 'bill';
    const inDisc = showTabs && T.view === 'disc';

    $('till-tabs').classList.toggle('hidden', !showTabs);
    $('tab-bill').textContent = T.station === 'booth' ? 'Booth' : 'Till';
    $('tab-bill').classList.toggle('on', !inDisc);
    $('tab-disc').classList.toggle('on', inDisc);
    const badge = $('tab-disc-badge');
    const has = !!o && !!sum && sum.discount > 0;
    badge.classList.toggle('hidden', !has);
    if (has) badge.textContent = '-' + money(sum.discount);

    // the bill and the discounts take turns in the same space
    $('disc').classList.toggle('hidden', !inDisc);
    if (inDisc) $('bill').classList.add('hidden');
    if (!inDisc) return;

    const where = T.station === 'booth' ? 'booth' : 'till';
    const note = $('disc-note');
    const locked = !!o && !T.canDiscount;
    note.classList.toggle('hidden', !!o && !locked);
    note.textContent = !o ? `Put a receipt on the ${where} first, then pick a discount.`
        : (T.bossOnly ? 'Only a boss can give discounts at this shop.' : 'You cannot give discounts here.');
    $('disc').classList.toggle('locked', !o || locked);

    $('disc-named-wrap').classList.toggle('hidden', !T.named.length);
    document.querySelectorAll('#disc-named .dcard').forEach((c) => {
        const n = T.named.find((x) => x.id === c.dataset.id);
        const over = !!n && n.pct > T.maxPercent;
        c.classList.toggle('on', T.dMode === 'named' && !!T.dNamed && T.dNamed.id === c.dataset.id);
        c.classList.toggle('over', over);
        c.title = over ? `Over this shop\u2019s ${T.maxPercent}% limit` : '';
    });
    $('disc-chips-wrap').classList.toggle('hidden', !T.presets.length);
    $('disc-custom-wrap').classList.toggle('hidden', !T.allowCustom && !T.allowFlat);
    $('dc-pct-wrap').classList.toggle('hidden', !T.allowCustom);
    $('dc-flat-wrap').classList.toggle('hidden', !T.allowFlat);
    document.querySelectorAll('#disc-chips .chip').forEach((c) => {
        c.classList.toggle('on', T.dMode === 'percent' && Number(c.dataset.v) === Number(T.dValue) && !$('dc-pct').value);
    });

    const now = $('disc-now');
    now.classList.toggle('hidden', !o);
    $('dc-clear').disabled = T.dMode === 'none';
    $('disc-now-text').textContent = T.dMode === 'none' ? 'No discount applied'
        : (sum && sum.err ? sum.err : `${sum.label}  \u00b7  -${money(sum.discount)}`);
    $('disc-now-text').classList.toggle('err', !!(sum && sum.err));
}

// booth only: the car in the booth has to be the plate on the receipt (the server checks it again)
function boothWarning() {
    if (T.station !== 'booth' || !T.order) return '';
    if (T.needCar && !T.carPlate) return 'Drive the customer\u2019s car into the booth first.';
    if (T.needCar && T.carPlate && T.carPlate.trim().toUpperCase() !== String(T.order.plate).trim().toUpperCase()) {
        return `The car in the booth is ${T.carPlate}, but this receipt is for ${T.order.plate}.`;
    }
    return '';
}

// ---- booth stage banner: READY TO PROCESS -> PROCESSING (countdown) -> COMPLETE ----
function stageLeft() {
    if (!T.active || T.active.stage !== 'processing') return 0;
    return Math.max(0, T.active.left - (Date.now() - T.at) / 1000);
}

function renderStage() {
    const box = $('stage');
    let name = '', note = '', pct = 0, key = 'ready';
    if (T.station !== 'booth' || (!T.order && T.active && T.active.stage === 'complete')) { box.classList.add('hidden'); return; }
    if (T.order) {
        name = 'READY TO PROCESS'; note = 'Charge the customer to start processing'; pct = 0; key = 'ready';
    } else if (T.active && T.active.stage === 'cans') {
        name = 'ADD SPRAY CANS'; key = 'ready';
        note = `Order #${T.active.id} \u00b7 put ${T.active.cans} empty spray can${T.active.cans === 1 ? '' : 's'} in the slots, then close`;
    } else if (T.active && T.active.stage === 'processing') {
        const left = stageLeft();
        name = 'PROCESSING'; key = 'processing';
        note = `Order #${T.active.id} \u00b7 ${T.active.plate} \u00b7 ${Math.ceil(left)}s`;
        pct = 100 * (1 - left / Math.max(1, T.processSeconds));
    } else { box.classList.add('hidden'); return; }
    box.classList.remove('hidden');
    box.dataset.stage = key;
    $('stage-name').textContent = name;
    $('stage-note').textContent = note;
    $('stage-fill').style.width = Math.max(0, Math.min(100, pct)).toFixed(1) + '%';
}

function stopStageTimer() { clearInterval(T.stageTimer); T.stageTimer = null; }

async function stageTick() {
    if (!T.open || !T.active || T.active.stage !== 'processing') return stopStageTimer();
    renderStage();
    if (stageLeft() <= 0) {
        stopStageTimer();
        const res = await post('tillRefresh');
        if (res && res.ok) { applyTillState(res); renderTill(); tillFlash('Processing complete. Collect your spray cans.'); }
    }
}

function startStageTimer() {
    stopStageTimer();
    if (T.open && T.active && T.active.stage === 'processing') T.stageTimer = setInterval(stageTick, 250);
}

function setDiscount(mode, value, named) {
    T.dMode = mode; T.dValue = value; T.dNamed = named || null;
    if (mode === 'none') { $('dc-pct').value = ''; $('dc-flat').value = ''; }
    renderTill();
}

function buildPresets() {
    const chips = $('disc-chips');
    chips.textContent = '';
    T.presets.forEach((p) => {
        const b = el('button', 'chip', p + '%');
        b.type = 'button'; b.dataset.v = p;
        b.addEventListener('click', () => {
            const same = T.dMode === 'percent' && Number(T.dValue) === p && !$('dc-pct').value;
            $('dc-pct').value = ''; $('dc-flat').value = '';
            same ? setDiscount('none', 0) : setDiscount('percent', p);
        });
        chips.appendChild(b);
    });
}

function buildNamed() {
    const box = $('disc-named');
    box.textContent = '';
    T.named.forEach((n) => {
        const b = el('button', 'dcard');
        b.type = 'button'; b.dataset.id = n.id;
        b.appendChild(el('b', '', n.name));
        b.appendChild(el('span', '', n.pct + '%'));
        b.addEventListener('click', () => {
            const same = T.dMode === 'named' && T.dNamed && T.dNamed.id === n.id;
            $('dc-pct').value = ''; $('dc-flat').value = '';
            same ? setDiscount('none', 0) : setDiscount('named', n.pct, n);
        });
        box.appendChild(b);
    });
}

// the server sent the till's state (on open, after the stash closes, after taking the receipt back)
function applyTillState(d) {
    T.station = d.station || T.station || 'till';
    if (d.shopName !== undefined) T.shopName = d.shopName || '';
    if (d.carPlate !== undefined) T.carPlate = d.carPlate || null;
    if (d.needCar !== undefined) T.needCar = !!d.needCar;
    T.processSeconds = d.processSeconds || T.processSeconds;
    T.active = d.active || null;
    T.at = Date.now();
    startStageTimer();
    T.order = d.order || null;
    T.canDiscount = !!d.canDiscount;
    T.giveEmpty = d.giveEmpty !== false;
    T.presets = d.discounts || T.presets;
    T.named = Array.isArray(d.named) ? d.named : [];
    T.bossOnly = !!d.bossOnly;
    T.maxPercent = d.maxPercent || T.maxPercent;
    T.allowCustom = d.allowCustom !== false;
    T.allowFlat = d.allowFlat !== false;
    resetDiscount();
    buildPresets();
    buildNamed();
}

function openTill(d) {
    T.open = true; T.busy = false; T.view = 'bill';
    T.carPlate = null; T.needCar = false; T.shopName = '';
    cur = d.currency || cur;
    $('dc-cur').textContent = cur;
    $('till-msg').textContent = '';
    applyTillState(d);
    $('till').classList.remove('hidden');
    renderTill();
    if (T.order) tillFlash(T.station === 'booth' ? 'Receipt on the booth. Ready to process and charge.' : 'Receipt on the till.');
}

function closeTillUi() {
    T.open = false;
    stopStageTimer();
    $('till').classList.add('hidden');
}

async function openStash() {
    if (T.busy) return;
    T.busy = true; renderTill();
    const res = await post('tillStash');
    T.busy = false;
    if (!res || !res.ok) { tillFlash((res && res.error) || 'The till did not answer.', true); return renderTill(); }
    // the client now hides the till and opens the inventory
}

async function takeBack() {
    if (T.busy) return;
    T.busy = true; renderTill();
    const res = await post('tillRemove');
    T.busy = false;
    if (!res || !res.ok) { tillFlash((res && res.error) || 'The till did not answer.', true); return renderTill(); }
    applyTillState(res);
    renderTill();
    tillFlash('Receipt given back to your inventory.');
}

async function chargeCustomer() {
    if (!T.order || T.busy) return;
    const sum = tillSummary();
    if (sum.err) return tillFlash(sum.err, true);
    const cid = Math.floor(Number($('cust-id').value));
    if (!(cid > 0)) return tillFlash('Type the customer\u2019s player ID.', true);
    T.busy = true; renderTill();
    const res = await post('tillPay', {
        customer: cid,
        discount: { mode: T.dMode, value: T.dMode === 'none' ? 0 : Number(T.dValue), id: T.dNamed ? T.dNamed.id : undefined },
    });
    T.busy = false;
    if (!res || !res.ok) {
        tillFlash((res && res.error) || 'The till did not answer.', true);
        return renderTill();
    }
    T.order = null;
    T.view = 'bill';
    resetDiscount();
    $('cust-id').value = '';
    if (res.station === 'booth' || T.station === 'booth') {
        // the receipt is used up and the order now waits for its empty spray cans
        T.active = { id: res.orderId, plate: res.plate, stage: res.stage || 'cans', left: res.left || 0, cans: res.cans || 0, used: 0, pending: res.cans || 0 };
        T.at = Date.now();
        startStageTimer();
    }
    renderTill();
    $('screen-sub').textContent = T.station === 'booth'
        ? `Charged ${res.customer} ${money(res.paid)}. Receipt processed. Now add the spray cans.`
        : `Charged ${res.customer} ${money(res.paid)}. Receipt used.`;
    tillFlash(`Payment taken: ${money(res.paid)} from ${res.customer}.`);
}

// ---- wiring ----
async function cansAction(action, done) {
    if (T.busy) return;
    T.busy = true; renderTill();
    const res = await post(action);
    T.busy = false;
    if (!res || !res.ok) { tillFlash((res && res.error) || 'The booth did not answer.', true); return renderTill(); }
    if (res.station) applyTillState(res);
    renderTill();
    if (done) tillFlash(res.msg || done);
}

(function wireTill() {
    $('cans-load').addEventListener('click', () => cansAction('cansOpen'));
    $('cans-get').addEventListener('click', () => cansAction('cansGet', 'Empty cans added to your inventory.'));
    $('cans-collect').addEventListener('click', () => cansAction('cansCollect', 'Spray cans collected.'));
    $('stash-open').addEventListener('click', openStash);
    $('slot-clear').addEventListener('click', takeBack);
    $('till-x').addEventListener('click', () => post('tillClose'));
    $('till-scrim').addEventListener('click', () => post('tillClose'));
    $('pay').addEventListener('click', chargeCustomer);
    $('dc-clear').addEventListener('click', () => setDiscount('none', 0));
    $('tab-bill').addEventListener('click', () => { T.view = 'bill'; renderTill(); });
    $('tab-disc').addEventListener('click', () => { T.view = 'disc'; renderTill(); });
    $('cust-id').addEventListener('input', renderTill);

    $('dc-pct').addEventListener('input', (e) => {
        $('dc-flat').value = '';
        const v = Number(e.target.value);
        v > 0 ? setDiscount('percent', v) : setDiscount('none', 0);
    });
    $('dc-flat').addEventListener('input', (e) => {
        $('dc-pct').value = '';
        const v = Number(e.target.value);
        v > 0 ? setDiscount('flat', v) : setDiscount('none', 0);
    });

    window.addEventListener('keydown', (e) => {
        if (!T.open) return;
        if (e.key === 'Escape') { e.preventDefault(); post('tillClose'); }
        else if (e.key === 'Enter' && !$('pay').disabled) { e.preventDefault(); chargeCustomer(); }
    });

    window.addEventListener('message', (event) => {
        const d = event.data || {};
        if (d.action === 'till:open') openTill(d);
        else if (d.action === 'till:close') closeTillUi();
    });
})();
})();

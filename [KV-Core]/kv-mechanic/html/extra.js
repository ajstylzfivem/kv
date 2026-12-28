// kv-mechanic: mechanic bag (collect spray cans) + admin panel (shops and locations)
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

function el(tag, cls, text) {
    const n = document.createElement(tag);
    if (cls) n.className = cls;
    if (text !== undefined && text !== null) n.textContent = text;
    return n;
}

function flash(node, text, err) {
    node.textContent = text || '';
    node.classList.toggle('err', !!err);
    clearTimeout(node._t);
    if (text) node._t = setTimeout(() => { node.textContent = ''; }, 3800);
}

// =============================================================================================
// MECHANIC BAG
// =============================================================================================
const B = { open: false, orders: [], at: 0, timer: null, busy: false, processTotal: 30 };

function stopBagTimer() { clearInterval(B.timer); B.timer = null; }

function bagTick() {
    if (!B.open) return stopBagTimer();
    const waiting = B.orders.filter((o) => o.stage === 'processing');
    if (!waiting.length) return stopBagTimer();
    const el0 = (Date.now() - B.at) / 1000;
    let expired = false;
    waiting.forEach((o) => {
        const left = Math.max(0, o.left - el0);
        const node = document.querySelector(`[data-left="${o.id}"]`);
        if (node) node.textContent = `Processing ${Math.ceil(left)}s`;
        if (left <= 0) expired = true;
    });
    if (expired) { stopBagTimer(); bagRefresh(); }
}

function renderBag() {
    const list = $('bag-list');
    list.textContent = '';
    if (!B.orders.length) {
        const e = el('div', 'x-empty');
        e.appendChild(el('b', '', 'Nothing to collect'));
        e.appendChild(el('small', '', 'Charge a respray receipt at the respray booth first. After it has processed, its spray cans appear here.'));
        list.appendChild(e);
        return;
    }
    B.orders.forEach((o) => {
        const card = el('div', 'bag-order stage-' + o.stage);
        const top = el('div', 'bag-top');
        top.appendChild(el('span', 'plate', o.plate));
        top.appendChild(el('b', '', `Order #${o.id}`));
        const pill = el('span', 'pill ' + o.stage, '');
        if (o.stage === 'processing') { pill.textContent = `Processing ${Math.ceil(o.left)}s`; pill.dataset.left = o.id; }
        else if (o.stage === 'complete') pill.textContent = 'Complete';
        else pill.textContent = 'Spraying';
        top.appendChild(pill);
        card.appendChild(top);

        const cans = el('div', 'bag-cans');
        o.cans.forEach((c) => {
            const row = el('div', 'bag-can ' + (c.state || 'none'));
            const sw = el('i', 'sw');
            sw.style.background = c.hex || '#9aa4b2';
            row.appendChild(sw);
            const t = el('div', 'bag-can-t');
            t.appendChild(el('b', '', c.label));
            t.appendChild(el('small', '', c.opt));
            row.appendChild(t);
            row.appendChild(el('span', 'canchip ' + (c.state === 'used' ? 'ok' : c.state === 'given' ? 'mid' : 'wait'),
                c.state === 'used' ? 'Sprayed' : c.state === 'given' ? 'In your bag' : 'To collect'));
            cans.appendChild(row);
        });
        card.appendChild(cans);

        const btn = el('button', 'primary', o.pending > 0 ? `Collect ${o.pending} spray can${o.pending > 1 ? 's' : ''}` : 'All cans collected');
        btn.type = 'button';
        btn.disabled = B.busy || o.stage === 'processing' || o.pending < 1;
        if (o.stage === 'processing') btn.textContent = 'Wait for processing to finish';
        btn.addEventListener('click', () => bagCollect(o.id));
        card.appendChild(btn);
        list.appendChild(card);
    });
}

function applyBag(d) {
    B.orders = d.orders || [];
    B.at = Date.now();
    stopBagTimer();
    if (B.orders.some((o) => o.stage === 'processing')) B.timer = setInterval(bagTick, 250);
    renderBag();
}

async function bagRefresh() {
    if (!B.open) return;
    const res = await post('bagRefresh');
    if (res && res.ok) applyBag(res);
}

async function bagCollect(id) {
    if (B.busy) return;
    B.busy = true; renderBag();
    const res = await post('bagCollect', { id });
    B.busy = false;
    if (!res || !res.ok) { flash($('bag-msg'), (res && res.error) || 'The bag did not answer.', true); renderBag(); return; }
    applyBag(res);
    flash($('bag-msg'), res.msg || 'Spray cans collected. Use them next to the car in the booth.');
}

function openBag(d) {
    B.open = true; B.busy = false;
    $('bag-sub').textContent = `${d.shop || 'Shop'} · one spray can per colour on the receipt`;
    $('bag-msg').textContent = '';
    applyBag(d);
    $('bag').classList.remove('hidden');
}
function closeBagUi() { B.open = false; stopBagTimer(); $('bag').classList.add('hidden'); }

// =============================================================================================
// ADMIN PANEL
// =============================================================================================
const A = { open: false, shops: [], kinds: [], sel: null, busy: false, defaultJob: 'mechanic' };
const KIND_HELP = {
    bay:   'Drive in here to open the mods / paint menu. Staff repair damaged cars here.',
    till:  'Staff stand here (on foot) to charge MODS receipts.',
    booth: 'Staff stand here (on foot) to process RESPRAY receipts and make the spray cans. No car needed.',
    service: 'Staff service cars here using materials from their inventory. Keep it apart from the customs bays.',
    stash: 'Shared storage. Staff of this shop walk up on foot to open it.',
    bag:   'Not used: spray cans are collected at the respray booth.',
    boss:  'The shop boss stands here to open the boss menu (staff, ranks, prices).',
    blip:  'Adds a map icon with the shop name where you stand. Bays do not add icons.',
};

function selShop() { return A.shops.find((s) => s.id === A.sel) || null; }

async function adm(payload) {
    if (A.busy) return null;
    A.busy = true;
    const res = await post('adminDo', payload);
    A.busy = false;
    if (!res || !res.ok) { flash($('adm-msg'), (res && res.error) || 'The server did not answer.', true); return null; }
    A.shops = res.shops || A.shops;
    if (res.selectShop) A.sel = res.selectShop;
    if (!selShop()) A.sel = A.shops.length ? A.shops[0].id : null;
    renderAdmin();
    flash($('adm-msg'), res.msg || 'Saved.');
    return res;
}

function renderAdmin() {
    // shop list
    const list = $('adm-shoplist');
    list.textContent = '';
    if (!A.shops.length) list.appendChild(el('div', 'x-empty small', 'No shops yet. Create one below.'));
    A.shops.forEach((s) => {
        const b = el('button', 'shopbtn' + (s.id === A.sel ? ' on' : ''));
        b.type = 'button';
        b.appendChild(el('b', '', s.name));
        const kinds = { bay: 0, service: 0, till: 0, booth: 0, bag: 0, blip: 0 };
        s.locations.forEach((l) => { kinds[l.kind] = (kinds[l.kind] || 0) + 1; });
        b.appendChild(el('small', '', `${s.jobs || A.defaultJob} · ${kinds.bay} bay · ${kinds.service} service · ${kinds.till} till · ${kinds.booth} booth · ${kinds.bag} bag · ${kinds.blip} blip`));
        b.addEventListener('click', () => { A.sel = s.id; renderAdmin(); });
        list.appendChild(b);
    });

    const main = $('adm-main');
    main.textContent = '';
    const s = selShop();
    if (!s) { main.appendChild(el('div', 'x-empty', 'Pick a shop on the left, or create a new one.')); return; }

    // shop details
    const det = el('div', 'adm-card');
    const r1 = el('div', 'adm-row');
    const name = el('input'); name.type = 'text'; name.maxLength = 60; name.value = s.name; name.placeholder = 'Shop name';
    const jobs = el('input'); jobs.type = 'text'; jobs.maxLength = 120; jobs.value = s.jobs; jobs.placeholder = 'Jobs that can work here, comma separated';
    const lab1 = el('label', 'fld'); lab1.appendChild(el('small', '', 'Shop name')); lab1.appendChild(name);
    const lab2 = el('label', 'fld'); lab2.appendChild(el('small', '', 'Jobs (comma separated)')); lab2.appendChild(jobs);
    r1.appendChild(lab1); r1.appendChild(lab2);
    const save = el('button', 'primary', 'Save shop'); save.type = 'button';
    save.addEventListener('click', () => adm({ act: 'shop:update', id: s.id, name: name.value, jobs: jobs.value }));
    const del = el('button', 'danger', 'Delete shop'); del.type = 'button';
    del.addEventListener('click', () => {
        if (del.dataset.sure === '1') return adm({ act: 'shop:delete', id: s.id });
        del.dataset.sure = '1'; del.textContent = 'Click again to delete everything in this shop';
        setTimeout(() => { del.dataset.sure = ''; del.textContent = 'Delete shop'; }, 3500);
    });
    r1.appendChild(save); r1.appendChild(del);
    det.appendChild(r1);

    const has = (k) => s.locations.some((l) => l.kind === k);
    const missing = [];
    if (!has('bay')) missing.push('a customs bay');
    if (!has('till')) missing.push('a till');
    if (!has('booth')) missing.push('a respray booth');
    if (missing.length) det.appendChild(el('div', 'adm-warn', 'This shop has no ' + missing.join(', ') + ' yet. Resprays need a booth.'));
    main.appendChild(det);

    // location groups
    A.kinds.forEach((k) => {
        const grp = el('div', 'adm-card');
        const head = el('div', 'adm-ghead');
        const dot = el('i', 'dot'); dot.style.background = `rgb(${k.colour.join(',')})`;
        if (k.kind !== 'booth') head.appendChild(dot);
        const ht = el('div', 'adm-gt');
        ht.appendChild(el('b', '', k.label + 's'));
        ht.appendChild(el('small', '', KIND_HELP[k.kind]));
        head.appendChild(ht);
        const add = el('button', 'primary small', `+ Add ${k.label.toLowerCase()} here`); add.type = 'button';
        add.addEventListener('click', async () => {
            const p = await post('adminPos');
            if (!p || p.x === undefined) return flash($('adm-msg'), 'Could not read your position.', true);
            adm({ act: 'loc:add', shopId: s.id, kind: k.kind, label: `${s.name} ${k.label}`, x: p.x, y: p.y, z: p.z, radius: k.radius });
        });
        head.appendChild(add);
        grp.appendChild(head);

        const locs = s.locations.filter((l) => l.kind === k.kind);
        if (!locs.length) grp.appendChild(el('div', 'adm-none', 'None yet'));
        locs.forEach((l) => grp.appendChild(locRow(l)));
        main.appendChild(grp);
    });
}

function numInput(val, step, w) {
    const i = el('input'); i.type = 'number'; i.step = step; i.value = val; i.style.width = w;
    return i;
}

function locRow(l) {
    const row = el('div', 'loc');
    const label = el('input', 'loc-label'); label.type = 'text'; label.maxLength = 60; label.value = l.label; label.placeholder = 'Label';
    const x = numInput(l.x.toFixed(2), '0.01', '88px');
    const y = numInput(l.y.toFixed(2), '0.01', '88px');
    const z = numInput(l.z.toFixed(2), '0.01', '74px');
    const r = numInput(l.radius, '0.1', '58px');
    const wrap = (small, node) => { const w = el('label', 'fld mini'); w.appendChild(el('small', '', small)); w.appendChild(node); return w; };
    row.appendChild(wrap('Label', label));
    row.appendChild(wrap('X', x)); row.appendChild(wrap('Y', y)); row.appendChild(wrap('Z', z)); row.appendChild(wrap('Radius', r));

    const btns = el('div', 'loc-btns');
    const here = el('button', 'ghost small', 'Move here'); here.type = 'button';
    here.addEventListener('click', async () => {
        const p = await post('adminPos');
        if (p && p.x !== undefined) { x.value = p.x.toFixed(2); y.value = p.y.toFixed(2); z.value = p.z.toFixed(2); flash($('adm-msg'), 'Coordinates set to where you stand. Press Save.'); }
    });
    const go = el('button', 'ghost small', 'Go there'); go.type = 'button';
    go.addEventListener('click', () => post('adminTp', { x: Number(x.value), y: Number(y.value), z: Number(z.value) }));
    const save = el('button', 'primary small', 'Save'); save.type = 'button';
    save.addEventListener('click', () => adm({ act: 'loc:update', id: l.id, label: label.value, x: Number(x.value), y: Number(y.value), z: Number(z.value), radius: Number(r.value) }));
    const del = el('button', 'danger small', 'Delete'); del.type = 'button';
    del.addEventListener('click', () => adm({ act: 'loc:delete', id: l.id }));
    btns.appendChild(here); btns.appendChild(go); btns.appendChild(save); btns.appendChild(del);
    row.appendChild(btns);
    return row;
}

function openAdmin(d) {
    A.open = true; A.busy = false;
    A.shops = d.shops || [];
    A.kinds = d.kinds || [];
    A.defaultJob = d.defaultJob || 'mechanic';
    if (!selShop()) A.sel = A.shops.length ? A.shops[0].id : null;
    $('adm-new-jobs').placeholder = `Job(s), e.g. ${A.defaultJob}`;
    $('adm-msg').textContent = '';
    renderAdmin();
    $('admin').classList.remove('hidden');
}
function closeAdminUi() { A.open = false; $('admin').classList.add('hidden'); }

// ---- wiring ----
$('bag-x').addEventListener('click', () => post('bagClose'));
$('bag-scrim').addEventListener('click', () => post('bagClose'));
$('adm-x').addEventListener('click', () => post('adminClose'));
$('adm-scrim').addEventListener('click', () => post('adminClose'));
$('adm-create').addEventListener('click', async () => {
    const res = await adm({ act: 'shop:create', name: $('adm-new-name').value, jobs: $('adm-new-jobs').value });
    if (res) { $('adm-new-name').value = ''; $('adm-new-jobs').value = ''; }
});

window.addEventListener('keydown', (e) => {
    if (e.key !== 'Escape') return;
    if (A.open) { e.preventDefault(); post('adminClose'); }
    else if (B.open) { e.preventDefault(); post('bagClose'); }
});

window.addEventListener('message', (event) => {
    const d = event.data || {};
    if (d.action === 'bag:open') openBag(d);
    else if (d.action === 'bag:close') closeBagUi();
    else if (d.action === 'admin:open') openAdmin(d);
    else if (d.action === 'admin:close') closeAdminUi();
});
})();

(() => {
    const ICONS = {
        ring: '<circle cx="12" cy="15" r="5.5"/><path d="M9.5 6.5L12 3l2.5 3.5L12 9.5z"/>',
        necklace: '<path d="M5 4c0 7 3 11 7 13 4-2 7-6 7-13"/><path d="M12 17l-2 2.5 2 2.5 2-2.5z"/>',
        bracelet: '<circle cx="12" cy="12" r="8"/><circle cx="12" cy="12" r="5"/>',
        engagement: '<circle cx="12" cy="16" r="5"/><path d="M8.5 6.5L12 2l3.5 4.5L12 11z"/><path d="M8.5 6.5h7"/>',
        wedding: '<circle cx="9" cy="14" r="5"/><circle cx="15" cy="14" r="5"/>',
        earrings: '<path d="M7 5v5M5 10h4l-1 5.5H6zM17 5v5M15 10h4l-1 5.5h-2z"/><circle cx="7" cy="3.6" r="1.1"/><circle cx="17" cy="3.6" r="1.1"/>',
    };

    const $ = (id) => document.getElementById(id);
    const bench = $('bench'), main = $('main'), toastEl = $('toast'), hudEl = $('hud');

    let cfg = null, data = null, snapAt = 0, tab = 'craft', bossOnly = false;
    let mode = 'bench';      // 'bench' (workshop / boss menu), 'till' (staff till) or 'pay' (customer paying an order)
    const till = { cat: 'craft', svc: { craft: {}, appraise: {}, repair: {}, gem: {} }, sales: new Set(), salePrices: {}, discount: '' };
    const craft = { kind: null, metal: null, gem: '' };
    let selRepair = null, selApp = null, toastTimer = null, busy = false;

    // The customer the staff member is working for: they type the ID, the server says who it is (name + citizen id)
    const customer = { id: '', ok: false, name: null, cid: null, status: '' };
    let lookupTimer = null;
    const custReady = () => (customer.id ? customer.ok : !cfg.requireCustomer);
    const custReset = () => { customer.id = ''; customer.ok = false; customer.name = customer.cid = null; customer.status = ''; };

    // ---------- helpers ----------
    const post = (name, body) =>
        fetch(`https://${GetParentResourceName()}/${name}`, {
            method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(body || {}),
        }).then((r) => r.json()).catch(() => ({ ok: false, error: 'No response.' }));

    function el(tag, cls, text) {
        const e = document.createElement(tag);
        if (cls) e.className = cls;
        if (text !== undefined) e.textContent = text;
        return e;
    }

    function svg(kind) {
        const s = document.createElementNS('http://www.w3.org/2000/svg', 'svg');
        s.setAttribute('viewBox', '0 0 24 24');
        s.innerHTML = ICONS[kind] || ICONS.ring;
        return s;
    }

    const money = (n) => (cfg ? cfg.currency : '$') + Number(n || 0).toLocaleString('en-GB');

    function fmtMin(m) {
        if (m < 60) return `${m} min`;
        const h = Math.floor(m / 60), r = m % 60;
        return r ? `${h}h ${r}m` : `${h}h`;
    }

    function fmtSec(s) {
        const h = Math.floor(s / 3600), m = Math.floor((s % 3600) / 60), sec = s % 60;
        if (h > 0) return `${h}h ${String(m).padStart(2, '0')}m`;
        return `${m}m ${String(sec).padStart(2, '0')}s`;
    }

    // the "Customer ID" box. `onChange` is called when the lookup result changes (so the action button can enable / disable).
    function customerField(onChange, forceRequired) {
        const required = forceRequired || cfg.requireCustomer;
        const wrap = el('div', 'custfield');
        wrap.appendChild(el('label', null, required ? 'Customer ID (required)' : 'Customer ID (optional)'));
        const input = el('input');
        input.type = 'text'; input.inputMode = 'numeric'; input.maxLength = 6; input.placeholder = 'e.g. 12'; input.autocomplete = 'off';
        input.value = customer.id;
        const status = el('div', 'custstatus');
        const paint = () => {
            status.className = 'custstatus' + (customer.ok ? ' ok' : customer.status && customer.status !== 'Checking...' ? ' bad' : '');
            status.textContent = customer.ok
                ? `For: ${customer.name} (${customer.cid})`
                : customer.status || (required ? 'Type the ID of the person this is for.' : 'Type the ID of the person this is for, or leave it empty.');
        };
        input.addEventListener('input', () => {
            input.value = input.value.replace(/\D/g, '');
            customer.id = input.value; customer.ok = false; customer.name = customer.cid = null;
            clearTimeout(lookupTimer);
            if (!customer.id) { customer.status = ''; paint(); onChange(); return; }
            customer.status = 'Checking...'; paint(); onChange();
            lookupTimer = setTimeout(async () => {
                const asked = customer.id;
                const res = await post('customer', { id: asked });
                if (customer.id !== asked) return;
                customer.ok = !!res.ok; customer.name = res.name || null; customer.cid = res.cid || null;
                customer.status = res.ok ? '' : (res.error || 'No player with that ID.');
                paint(); onChange();
            }, 350);
        });
        input.addEventListener('keydown', (e) => e.stopPropagation());
        wrap.append(input, status);
        paint();
        return wrap;
    }

    function toast(text, err) {
        toastEl.textContent = text;
        toastEl.classList.toggle('err', !!err);
        toastEl.classList.remove('hidden');
        clearTimeout(toastTimer);
        toastTimer = setTimeout(() => toastEl.classList.add('hidden'), 3200);
    }

    const title = (p) => `${p.metal} ${p.kindLabel}${p.gem ? ' · ' + p.gem : ''}`;

    function pic(p) {
        const d = el('div', 'pic');
        d.style.setProperty('--m', p.metalColor || '#c9d3e0');
        d.appendChild(svg(p.icon));
        if (p.gemColor) {
            const g = el('i', 'gdot');
            g.style.setProperty('--g', p.gemColor);
            d.appendChild(g);
        }
        return d;
    }

    function remaining(job) {
        return Math.max(0, job.remaining - Math.floor((Date.now() - snapAt) / 1000));
    }

    function take(res) {
        if (res && res.data) { data = res.data; snapAt = Date.now(); }
    }

    // ---------- chrome ----------
    // the boss menu's own tabs (Prices / Times / Discounts / Hiring) sit in the left menu, under "Boss menu"
    function renderBossSubtabs() {
        const nav = $('tabs'), anchor = $('bossTab');
        const show = mode === 'bench' && tab === 'boss' && data && (data.boss || bossOnly);
        const items = [['prices', 'Prices'], ['times', 'Times'], ['discounts', 'Discounts']];
        if (cfg && cfg.hire && data && (data.ranks || []).length) items.push(['hire', 'Hiring']);
        const sig = show ? items.map((i) => i[0]).join(',') : '';
        if (nav.dataset.subsig !== sig) {
            nav.querySelectorAll('.subtab').forEach((n) => n.remove());
            nav.dataset.subsig = sig;
            let after = anchor;
            if (show) items.forEach(([id, label]) => {
                const b = el('button', 'subtab');
                b.dataset.sub = id;
                b.appendChild(el('span', null, label));
                b.addEventListener('click', () => { bossTab = id; render(); });
                after.insertAdjacentElement('afterend', b);
                after = b;
            });
        }
        nav.querySelectorAll('.subtab').forEach((n) => n.classList.toggle('active', n.dataset.sub === bossTab));
    }

    // the till's categories (Crafting / Appraisal / Repair / Gems / Sell a piece) sit in the left menu, with how many are on the order
    function renderTillTabs() {
        const nav = $('tabs');
        const show = mode === 'till';
        const sig = show ? till.cat + '|' + TILL_CATS.map(([id]) => tillCount(id)).join(',') : '';
        if (nav.dataset.tillsig === sig) return;
        nav.dataset.tillsig = sig;
        nav.querySelectorAll('.tilltab').forEach((n) => n.remove());
        if (!show) return;
        TILL_CATS.forEach(([id, label]) => {
            const b = el('button', 'tab tilltab' + (till.cat === id ? ' active' : ''));
            b.appendChild(el('span', null, label));
            const n = tillCount(id);
            if (n > 0) b.appendChild(el('i', 'badge', String(n)));
            b.addEventListener('click', () => { till.cat = id; render(); });
            nav.appendChild(b);
        });
    }

    function renderChrome() {
        $('cash').textContent = money(data.money.cash);
        $('bank').textContent = money(data.money.bank);
        const jobs = data.jobs || [];
        const ready = jobs.filter((j) => remaining(j) <= 0).length;
        const badge = $('badge');
        badge.textContent = ready || jobs.length;
        badge.classList.toggle('hidden', jobs.length === 0);
        const titles = { bench: ['Jeweller', 'Workshop & appraisals'], till: ['Till', data.jobLabel || 'Jewellery shop'], pay: ['Payment request', 'Front desk'] };
        $('brandTitle').textContent = titles[mode][0];
        $('brandSub').textContent = titles[mode][1];
        renderBossSubtabs();
        renderTillTabs();
        document.querySelectorAll('.tab:not(.tilltab)').forEach((t) => {
            t.classList.toggle('active', t.dataset.tab === tab);
            if (mode !== 'bench') t.classList.add('hidden');   // the till and the pay screen have no tabs
            else if (t.dataset.tab === 'boss') t.classList.toggle('hidden', !data.boss);
            else t.classList.toggle('hidden', bossOnly);   // the boss office only shows the price menu
        });
    }

    function render() {
        if (!cfg || !data) return;
        renderChrome();
        main.textContent = '';
        if (mode === 'till') return renderTill();
        if (mode === 'pay') return renderPay();
        if (bossOnly) tab = 'boss';
        if (tab === 'boss' && !data.boss && !bossOnly) tab = 'craft';
        ({ craft: renderCraft, repair: renderRepair, appraise: renderAppraise, orders: renderOrders, boss: renderBoss })[tab]();
    }

    // ---------- craft ----------
    function chip(label, opts) {
        const c = el('div', 'chip' + (opts.sel ? ' sel' : ''));
        if (opts.icon) c.appendChild(svg(opts.icon));
        if (opts.color) { const d = el('i', 'dot'); d.style.setProperty('--c', opts.color); c.appendChild(d); }
        c.appendChild(document.createTextNode(label));
        if (opts.small) c.appendChild(el('small', null, opts.small));
        c.addEventListener('click', opts.onClick);
        return c;
    }

    function matRow(label, have, need) {
        const r = el('div', 'mat' + (have < need ? ' short' : ''));
        r.appendChild(el('span', null, label));
        r.appendChild(el('b', null, `${have} / ${need}`));
        return r;
    }

    function renderCraft() {
        if (!craft.kind) { craft.kind = cfg.kinds[0].id; craft.metal = cfg.metals[0].id; }
        const metal = cfg.metals.find((m) => m.id === craft.metal);
        const gem = cfg.gems.find((g) => g.id === craft.gem) || null;
        const base = ((data.times || {}).craft || {})[craft.kind] ?? cfg.kindMinutes[craft.kind] ?? 0;   // the boss's crafting time for this piece
        const minutes = base + (metal.extra || 0) + (gem ? gem.extra || 0 : 0);

        main.appendChild(el('h2', null, 'Craft jewelry'));
        main.appendChild(el('div', 'sub', 'Pick a kind, a metal and (optionally) a gem. Crafting runs in real time, even while you are away. Pieces come out unappraised.'));

        const cols = el('div', 'cols'), left = el('div', 'col-main'), right = el('div', 'col-side');
        cols.append(left, right);

        const s1 = el('div', 'step'); s1.appendChild(el('h4', null, '1. Kind'));
        const c1 = el('div', 'chips');
        cfg.kinds.forEach((k) => c1.appendChild(chip(k.label, { icon: k.icon, sel: k.id === craft.kind, onClick: () => { craft.kind = k.id; render(); } })));
        s1.appendChild(c1); left.appendChild(s1);

        const s2 = el('div', 'step'); s2.appendChild(el('h4', null, '2. Metal'));
        const c2 = el('div', 'chips');
        cfg.metals.forEach((m) => c2.appendChild(chip(m.label, { color: m.color, small: [m.extra ? `${m.extra > 0 ? '+' : ''}${m.extra} min` : '', m.power ? `${m.power > 0 ? '+' : ''}${Math.round(m.power * 100)}% power` : ''].filter(Boolean).join(' · '), sel: m.id === craft.metal, onClick: () => { craft.metal = m.id; render(); } })));
        s2.appendChild(c2); left.appendChild(s2);

        const s3 = el('div', 'step'); s3.appendChild(el('h4', null, '3. Gem (optional)'));
        const c3 = el('div', 'chips');
        c3.appendChild(chip('No gem', { sel: craft.gem === '', onClick: () => { craft.gem = ''; render(); } }));
        cfg.gems.forEach((g) => c3.appendChild(chip(g.label, { color: g.color, small: [g.extra ? `+${g.extra} min` : '', g.power ? `+${Math.round(g.power * 100)}% power` : ''].filter(Boolean).join(' · '), sel: g.id === craft.gem, onClick: () => { craft.gem = g.id; render(); } })));
        s3.appendChild(c3); left.appendChild(s3);
        left.appendChild(el('div', 'note', 'Better rings (Rusty < Silver < Gold < Platinum, and gems on top) raise the odds of a higher quality grade and push the trait % up. Everything is random: you find out the quality and the % of each trait when it is appraised.'));

        // summary
        const card = el('div', 'card');
        const kind = cfg.kinds.find((k) => k.id === craft.kind);
        card.appendChild(el('div', 'sumtitle', `${metal.label} ${kind.label}${gem ? ' · ' + gem.label : ''}`));
        const mats = el('div', 'mats');
        const needMetal = metal.amount[craft.kind] || 1;
        mats.appendChild(matRow(metal.itemLabel, data.counts[metal.item] || 0, needMetal));
        let enough = (data.counts[metal.item] || 0) >= needMetal;
        if (gem) {
            const needGem = gem.amount[craft.kind] || 1;
            mats.appendChild(matRow(gem.itemLabel, data.counts[gem.item] || 0, needGem));
            enough = enough && (data.counts[gem.item] || 0) >= needGem;
        }
        card.appendChild(mats);
        const r1 = el('div', 'row'); r1.append(el('span', null, 'Crafting time'), el('b', null, fmtMin(minutes)));
        const r2 = el('div', 'row'); r2.append(el('span', null, 'Active orders'), el('b', null, `${data.jobs.length} / ${cfg.maxJobs}`));
        const craftPrice = (data.prices.craft || {})[craft.kind] || 0;
        const gemPrice = gem ? ((data.prices.gem || {})[gem.id] || 0) : 0;
        const price = craftPrice + gemPrice;
        const r3 = el('div', 'row'); r3.append(el('span', null, cfg.chargeAtBench ? (cfg.chargeCustomer ? 'Price (customer pays)' : 'Price') : 'Price'), el('b', null, !cfg.chargeAtBench ? 'Charged at the till' : (price > 0 ? money(price) : 'Free')));
        card.append(r1, r2);
        if (gem && gemPrice > 0) {
            const rg = el('div', 'row'); rg.append(el('span', null, `${gem.label} (extra)`), el('b', null, '+' + money(gemPrice)));
            card.appendChild(rg);
        }
        card.appendChild(r3);
        const full = data.jobs.length >= cfg.maxJobs;
        const btn = el('button', 'btn primary', 'Start crafting');
        const sync = () => { btn.disabled = !enough || full || busy || !custReady(); };
        card.appendChild(customerField(sync));
        btn.addEventListener('click', async () => {
            busy = true; render();
            const res = await post('craft', { kind: craft.kind, metal: craft.metal, gem: craft.gem, customer: customer.id });
            busy = false;
            if (res.ok) { take(res); toast(res.message); custReset(); } else toast(res.error || 'Could not start.', true);
            render();
        });
        sync();
        card.appendChild(btn);
        if (full) card.appendChild(el('div', 'note', 'You have the maximum number of orders. Collect one first.'));
        else if (!enough) card.appendChild(el('div', 'note', 'You are missing some materials.'));
        right.appendChild(card);

        main.appendChild(cols);
    }

    // ---------- shared piece list ----------
    function pieceRow(p, opts) {
        const r = el('div', 'piece' + (opts.sel ? ' sel' : '') + (opts.off ? ' off' : ''));
        r.appendChild(pic(p));
        const info = el('div', 'pinfo');
        const b = el('b', null, title(p));
        if (p.worn) b.appendChild(el('span', 'worn-flag', 'worn'));
        info.appendChild(b);
        info.appendChild(el('span', null, (p.appraised ? p.grade : 'Unappraised') + (p.customer ? ` · for ${p.customer}` : '')));
        r.appendChild(info);
        if (p.appraised && cfg.grades[p.grade]) {
            const t = el('span', 'tag', p.grade);
            t.style.color = cfg.grades[p.grade];
            r.appendChild(t);
        }
        if (opts.showCond) {
            const bar = el('div', 'bar' + (p.cond < 25 ? ' low' : p.cond < 60 ? ' mid' : ''));
            const i = el('i'); i.style.width = p.cond + '%'; bar.appendChild(i);
            r.append(bar, el('span', 'pct', p.cond + '%'));
        }
        if (!opts.off) r.addEventListener('click', opts.onClick);
        return r;
    }

    // ---------- repair ----------
    function renderRepair() {
        main.appendChild(el('h2', null, 'Repair'));
        main.appendChild(el('div', 'sub', `Worn pieces lose condition. A broken piece gives no bonuses. You can repair up to ${cfg.repairSlots} pieces at once: they go in as one order and come back together.`));
        const cols = el('div', 'cols'), left = el('div', 'col-main'), right = el('div', 'col-side');
        cols.append(left, right);

        const steps = el('div', 'card');
        steps.appendChild(el('div', 'sumtitle', 'How it works'));
        [
            `1. Click "Open repair stash". The bench closes and your inventory opens with a ${cfg.repairSlots} slot stash beside it.`,
            `2. Drag up to ${cfg.repairSlots} damaged pieces into the stash.`,
            `3. Close the inventory. That starts ONE repair order and uses the materials for every piece${cfg.chargeAtBench ? ' and charges the price' : ' (payment is taken at the till, not here)'}.`,
            `4. After ${repairTimeText()} all of them are ready: collect them in one go from the Orders tab.`,
        ].forEach((t) => steps.appendChild(el('div', 'note', t)));
        left.appendChild(steps);

        const damaged = data.pieces.filter((p) => p.cond < 100 && !p.worn);
        left.appendChild(el('div', 'sub', damaged.length ? 'Damaged pieces you are carrying:' : 'None of the jewelry you are carrying needs repairing. (Take worn pieces out of the pouch first.)'));
        if (damaged.length) {
            const box = el('div', 'pieces');
            damaged.forEach((p) => box.appendChild(pieceRow(p, { showCond: true, off: true })));
            left.appendChild(box);
        }

        const card = el('div', 'card');
        card.appendChild(el('div', 'sumtitle', 'Repair stash'));
        card.appendChild(el('div', 'note', `Drag up to ${cfg.repairSlots} pieces in, then close the inventory to start. Price and materials are per piece.`));
        const mats = el('div', 'mats');
        let enough = true;
        cfg.repairMaterials.forEach((m) => {
            const have = data.counts[m.item] || 0;
            if (have < m.amount) enough = false;
            mats.appendChild(matRow(`${m.label} (per piece)`, have, m.amount));
        });
        card.appendChild(mats);
        const r1 = el('div', 'row');
        r1.append(el('span', null, 'Price (per piece)'), el('b', null, cfg.kinds.map((k) => `${k.label} ${money((data.prices.repair || {})[k.id] || 0)}`).join(' · ')));
        const r2 = el('div', 'row'); r2.append(el('span', null, 'Repair time (all pieces)'), el('b', null, repairTimeText()));
        const r3 = el('div', 'row'); r3.append(el('span', null, 'Active orders'), el('b', null, `${data.jobs.length} / ${cfg.maxJobs}`));
        card.append(r1, r2, r3);
        const canPay = true;   // the server checks who pays (the customer when an ID is typed)
        const full = data.jobs.length >= cfg.maxJobs;
        const btn = el('button', 'btn primary', 'Open repair stash');
        const sync = () => { btn.disabled = !damaged.length || !enough || !canPay || full || busy || !custReady(); };
        card.appendChild(customerField(sync));
        btn.addEventListener('click', async () => {
            busy = true; render();
            const res = await post('repair', { customer: customer.id });
            busy = false;
            if (!res.ok) { toast(res.error || 'Could not open the stash.', true); render(); } else custReset();
        });
        sync();
        card.appendChild(btn);
        if (!damaged.length) card.appendChild(el('div', 'note', 'Nothing needs repairing.'));
        else if (!enough) card.appendChild(el('div', 'note', 'You are missing materials (you need them for every piece).'));
        else if (!canPay) card.appendChild(el('div', 'note', 'You cannot afford the fee.'));
        else if (full) card.appendChild(el('div', 'note', 'You have the maximum number of orders.'));
        right.appendChild(card);
        main.appendChild(cols);
    }

    // ---------- appraise ----------
    function renderAppraise() {
        main.appendChild(el('h2', null, 'Appraise'));
        main.appendChild(el('div', 'sub', `An appraisal rolls the quality grade and the random % of each trait of a piece. It can only be done once, so there is no rerolling. Until then it gives no bonuses. You can appraise up to ${cfg.appraiseSlots} pieces at once.`));
        const cols = el('div', 'cols'), left = el('div', 'col-main'), right = el('div', 'col-side');
        cols.append(left, right);

        const steps = el('div', 'card');
        steps.appendChild(el('div', 'sumtitle', 'How it works'));
        [
            `1. Click "Open appraisal stash". The bench closes and your inventory opens with a ${cfg.appraiseSlots} slot stash beside it.`,
            `2. Drag up to ${cfg.appraiseSlots} unappraised pieces into the stash.`,
            `3. Close the inventory. That starts ONE appraisal order${cfg.chargeAtBench ? ' and charges the price of every piece' : ' (payment is taken at the till, not here)'}.`,
            `4. After ${appraiseTimeText()} (the slowest piece sets it) all of them are ready: collect them in one go from the Orders tab, already appraised.`,
        ].forEach((t) => steps.appendChild(el('div', 'note', t)));
        left.appendChild(steps);

        const waiting = data.pieces.filter((p) => !p.appraised && !p.worn);
        left.appendChild(el('div', 'sub', waiting.length ? 'Unappraised pieces you are carrying:' : 'You are not carrying any unappraised jewelry.'));
        if (waiting.length) {
            const box = el('div', 'pieces');
            waiting.forEach((p) => box.appendChild(pieceRow(p, { off: true })));
            left.appendChild(box);
        }

        const card = el('div', 'card');
        card.appendChild(el('div', 'sumtitle', 'Appraisal stash'));
        card.appendChild(el('div', 'note', `Drag up to ${cfg.appraiseSlots} pieces in, then close the inventory to start. The price is per piece.`));
        cfg.kinds.forEach((k) => {
            const pr = (data.prices.appraise || {})[k.id] || 0;
            const row = el('div', 'row'); row.append(el('span', null, `${k.label} (per piece)`), el('b', null, pr > 0 ? money(pr) : 'Free'));
            card.appendChild(row);
        });
        let r = el('div', 'row'); r.append(el('span', null, 'Takes (all pieces)'), el('b', null, appraiseTimeText()));
        card.appendChild(r);
        const full = data.jobs.length >= cfg.maxJobs;
        const btn = el('button', 'btn primary', 'Open appraisal stash');
        const sync = () => { btn.disabled = full || busy || !custReady(); };
        card.appendChild(customerField(sync));
        btn.addEventListener('click', async () => {
            busy = true; render();
            const res = await post('appraise', { customer: customer.id });
            busy = false;
            if (!res.ok) { toast(res.error || 'Could not open the stash.', true); render(); } else custReset();
        });
        sync();
        card.appendChild(btn);
        card.appendChild(el('div', 'note', !cfg.chargeAtBench ? 'Nothing is charged here. Payment is only taken at the till.' : cfg.chargeCustomer ? 'The customer pays this when you close the stash (they have to be at the counter). With no customer ID you pay it yourself.' : 'You pay this when you close the stash.'));
        if (full) card.appendChild(el('div', 'note', `You already have ${cfg.maxJobs} orders going. Collect one first.`));
        right.appendChild(card);
        main.appendChild(cols);
    }

    // ---------- orders ----------
    function renderOrders() {
        main.appendChild(el('h2', null, 'Orders'));
        main.appendChild(el('div', 'sub', 'Crafts, repairs and appraisals in progress. Collect them here when they are done: a batch of pieces is handed back all at once.'));
        if (!data.jobs.length) { main.appendChild(el('div', 'empty', 'Nothing in the workshop right now.')); return; }
        const box = el('div', 'orders');
        data.jobs.forEach((j) => {
            const left = remaining(j);
            const ready = left <= 0;
            const o = el('div', 'order' + (ready ? ' ready' : ''));
            const info = el('div', 'oi');
            // a finished appraisal says what it came out as: "Appraised: Silver Ring" + the grade (Flawed ... Flawless)
            const res = ready && j.kind === 'appraise' && Array.isArray(j.results) && j.results.length ? j.results : null;
            info.appendChild(el('b', null, res ? (res.length === 1 ? `Appraised: ${res[0].name}` : `Appraised x${res.length}`) : j.label));
            if (res) {
                res.forEach((x) => {
                    const g = el('div', 'ograde');
                    g.appendChild(el('span', null, res.length === 1 ? 'Grade: ' : `${x.name}: `));
                    const gb = el('b', null, x.grade);
                    if (cfg.grades && cfg.grades[x.grade]) gb.style.color = cfg.grades[x.grade];
                    g.appendChild(gb);
                    g.appendChild(el('span', null, ` · ${x.traits} trait${x.traits === 1 ? '' : 's'}`));
                    info.appendChild(g);
                });
            }
            if (j.customer) info.appendChild(el('div', 'ocust', `For: ${j.customer}${j.customerCid ? ' (' + j.customerCid + ')' : ''}`));
            const pb = el('div', 'pbar'), i = el('i');
            i.style.width = Math.min(100, Math.max(0, ((j.total - left) / j.total) * 100)) + '%';
            pb.appendChild(i);
            info.appendChild(pb);
            info.appendChild(el('div', 'left', ready ? 'Ready to collect' : `${fmtSec(left)} left`));
            o.appendChild(info);
            const btn = el('button', 'btn primary', 'Collect');
            btn.disabled = !ready || busy;
            btn.addEventListener('click', async () => {
                busy = true; render();
                const res = await post('collect', { id: j.id });
                busy = false;
                if (res.ok) { take(res); toast(res.message); } else toast(res.error || 'Could not collect.', true);
                render();
            });
            o.appendChild(btn);
            box.appendChild(o);
        });
        main.appendChild(box);
    }

    // ---------- boss menu ----------
    // the boss sets what their job charges per piece. Prices are per job, so another job's boss never sees or changes these.
    let bossDraft = null, timesDraft = null, bossTab = 'prices';

    // the repair time depends on the kind of piece (set by the boss): show one number, or the range when the kinds differ
    function timeText(svc, fallback) {
        const v = Object.values(((data && data.times) || {})[svc] || {});
        if (!v.length) return fmtMin(fallback);
        const lo = Math.min(...v), hi = Math.max(...v);
        return lo === hi ? fmtMin(lo) : `${fmtMin(lo)} to ${fmtMin(hi)}`;
    }
    function repairTimeText() { return timeText('repair', cfg.repairMinutes); }
    function appraiseTimeText() { return timeText('appraise', cfg.appraiseMinutes); }

    function renderBoss() {
        if (!bossDraft) bossDraft = JSON.parse(JSON.stringify(data.prices));
        main.appendChild(el('h2', null, 'Boss menu'));
        if (bossTab === 'times') return renderTimes();
        if (bossTab === 'discounts') return renderDiscounts();
        if (bossTab === 'hire') return renderHire();
        main.appendChild(el('div', 'sub', `Set what ${data.jobLabel || 'your shop'} charges for each piece. These prices only apply to ${data.jobLabel || 'your job'}: other jewellers keep their own.`));

        const card = el('div', 'card wide');
        const head = el('div', 'pricerow head');
        head.append(el('span', null, 'Piece'), el('span', null, 'Crafting'), el('span', null, 'Appraisal'), el('span', null, 'Repair'));
        card.appendChild(head);
        const inputs = [];
        cfg.kinds.forEach((k) => {
            const row = el('div', 'pricerow');
            const name = el('span', 'pname'); name.appendChild(svg(k.icon)); name.appendChild(document.createTextNode(k.label));
            row.appendChild(name);
            ['craft', 'appraise', 'repair'].forEach((service) => {
                const wrap = el('label', 'pricein');
                wrap.appendChild(el('i', null, cfg.currency));
                const input = el('input');
                input.type = 'text'; input.inputMode = 'numeric'; input.maxLength = 7; input.autocomplete = 'off';
                input.value = String((bossDraft[service] || {})[k.id] ?? 0);
                input.addEventListener('input', () => {
                    input.value = input.value.replace(/\D/g, '');
                    bossDraft[service] = bossDraft[service] || {};
                    bossDraft[service][k.id] = input.value === '' ? 0 : Math.min(cfg.priceMax, parseInt(input.value, 10));
                    if (bossDraft[service][k.id] !== Number(input.value || 0)) input.value = String(bossDraft[service][k.id]);
                });
                input.addEventListener('keydown', (e) => e.stopPropagation());
                wrap.appendChild(input);
                row.appendChild(wrap);
                inputs.push(input);
            });
            card.appendChild(row);
        });
        const ghead = el('div', 'pricerow head');
        ghead.append(el('span', null, 'Gem (extra)'), el('span', null, 'Charge'), el('span'), el('span'));
        card.appendChild(ghead);
        cfg.gems.forEach((g) => {
            const row = el('div', 'pricerow');
            const name = el('span', 'pname');
            const dot = el('i', 'gdot2'); dot.style.setProperty('--g', g.color);
            name.appendChild(dot); name.appendChild(document.createTextNode(g.label));
            row.appendChild(name);
            const wrap = el('label', 'pricein');
            wrap.appendChild(el('i', null, cfg.currency));
            const input = el('input');
            input.type = 'text'; input.inputMode = 'numeric'; input.maxLength = 7; input.autocomplete = 'off';
            input.value = String((bossDraft.gem || {})[g.id] ?? 0);
            input.addEventListener('input', () => {
                input.value = input.value.replace(/\D/g, '');
                bossDraft.gem = bossDraft.gem || {};
                bossDraft.gem[g.id] = input.value === '' ? 0 : Math.min(cfg.priceMax, parseInt(input.value, 10));
                if (bossDraft.gem[g.id] !== Number(input.value || 0)) input.value = String(bossDraft.gem[g.id]);
            });
            input.addEventListener('keydown', (e) => e.stopPropagation());
            wrap.appendChild(input);
            row.appendChild(wrap);
            inputs.push(input);
            card.appendChild(row);
        });
        card.appendChild(el('div', 'note', `Per piece, between ${money(0)} and ${money(cfg.priceMax)}. 0 = free. The gem price is added to the crafting price when a piece is made with that gem, and staff can also sell gems at the till. Repairs also use up a Polishing Cloth per piece. ${cfg.chargeAtBench ? 'The price is charged when the order starts: ' : 'These prices apply at the till; nothing is charged at the bench: '}${cfg.chargeCustomer ? 'the customer pays it and the money goes to the staff member who runs the order.' : 'the staff member pays it.'}`));

        const btn = el('button', 'btn primary', 'Save prices');
        btn.addEventListener('click', async () => {
            busy = true; btn.disabled = true;
            const res = await post('setPrices', { prices: bossDraft });
            busy = false;
            if (res.ok) { take(res); bossDraft = null; toast(res.message || 'Prices saved.'); } else toast(res.error || 'Could not save the prices.', true);
            render();
        });
        const reset = el('button', 'btn ghost', 'Undo changes');
        reset.addEventListener('click', () => { bossDraft = null; render(); });
        const bar = el('div', 'btnrow'); bar.append(btn, reset);
        card.appendChild(bar);
        main.appendChild(card);
    }

    // times: the boss sets how long crafting and repairing take for each kind of piece (minutes). New orders use them.
    function renderTimes() {
        if (!timesDraft) timesDraft = JSON.parse(JSON.stringify(data.times || { craft: {}, appraise: {}, repair: {} }));
        main.appendChild(el('div', 'sub', `Set how long ${data.jobLabel || 'your shop'} takes to craft, appraise and repair each piece. Crafting: metal and gem extras are added on top. An appraisal or repair order is ready when its slowest piece is. Changes apply to new orders only.`));
        const card = el('div', 'card wide');
        const head = el('div', 'pricerow head');
        head.append(el('span', null, 'Piece'), el('span', null, 'Crafting'), el('span', null, 'Appraisal'), el('span', null, 'Repair'));
        card.appendChild(head);
        cfg.kinds.forEach((k) => {
            const row = el('div', 'pricerow');
            const name = el('span', 'pname'); name.appendChild(svg(k.icon)); name.appendChild(document.createTextNode(k.label));
            row.appendChild(name);
            ['craft', 'appraise', 'repair'].forEach((svcName) => {
                const wrap = el('label', 'pricein');
                const input = el('input');
                input.type = 'text'; input.inputMode = 'numeric'; input.maxLength = 4; input.autocomplete = 'off';
                input.value = String((timesDraft[svcName] || {})[k.id] ?? 30);
                input.addEventListener('input', () => {
                    input.value = input.value.replace(/\D/g, '');
                    timesDraft[svcName] = timesDraft[svcName] || {};
                    timesDraft[svcName][k.id] = input.value === '' ? 0 : Math.min(cfg.timeMax || 720, parseInt(input.value, 10));
                    if (timesDraft[svcName][k.id] !== Number(input.value || 0)) input.value = String(timesDraft[svcName][k.id]);
                });
                input.addEventListener('keydown', (e) => e.stopPropagation());
                wrap.appendChild(input);
                wrap.appendChild(el('i', null, 'min'));
                row.appendChild(wrap);
            });
            card.appendChild(row);
        });
        card.appendChild(el('div', 'note', `Minutes, between ${cfg.timeMin || 1} and ${cfg.timeMax || 720}. The timers run in real time, even while players are offline.`));
        const btn = el('button', 'btn primary', 'Save times');
        btn.addEventListener('click', async () => {
            busy = true; btn.disabled = true;
            const res = await post('setTimes', { times: timesDraft });
            busy = false;
            if (res.ok) { take(res); timesDraft = null; toast(res.message || 'Times saved.'); } else toast(res.error || 'Could not save the times.', true);
            render();
        });
        const reset = el('button', 'btn ghost', 'Undo changes');
        reset.addEventListener('click', () => { timesDraft = null; render(); });
        const bar = el('div', 'btnrow'); bar.append(btn, reset);
        card.appendChild(bar);
        main.appendChild(card);
    }

    // discounts: made here, applied by staff at the till (a % off the whole order)
    function renderDiscounts() {
        const dc = el('div', 'card wide');
        dc.style.marginTop = '14px';
        dc.appendChild(el('div', 'sumtitle', 'Discounts'));
        dc.appendChild(el('div', 'note', `Staff can apply one of these at the till: a percentage off the whole order. You can have up to ${cfg.discountSlots}, each up to ${cfg.discountMax}%.`));
        const list = data.discounts || [];
        if (!list.length) dc.appendChild(el('div', 'note', 'No discounts yet.'));
        list.forEach((d) => {
            const r = el('div', 'row');
            const rm = el('button', 'mini', 'Remove');
            rm.addEventListener('click', async () => {
                const res = await post('removeDiscount', { id: d.id });
                if (res.ok) { take(res); toast(res.message || 'Discount removed.'); } else toast(res.error || 'Could not remove it.', true);
                render();
            });
            const right = el('span', 'dright'); right.append(el('b', null, `${d.percent}% off`), rm);
            r.append(el('span', null, d.label), right);
            dc.appendChild(r);
        });
        if (list.length < cfg.discountSlots) {
            const form = el('div', 'discform');
            const name = el('input'); name.type = 'text'; name.maxLength = 24; name.placeholder = 'Name, e.g. Staff friend'; name.autocomplete = 'off';
            const pct = el('input'); pct.type = 'text'; pct.inputMode = 'numeric'; pct.maxLength = 3; pct.placeholder = '%'; pct.autocomplete = 'off';
            pct.addEventListener('input', () => { pct.value = pct.value.replace(/\D/g, ''); });
            [name, pct].forEach((i) => i.addEventListener('keydown', (e) => e.stopPropagation()));
            const add = el('button', 'btn primary', 'Add discount');
            add.addEventListener('click', async () => {
                if (busy) return;
                busy = true; add.disabled = true;
                const res = await post('addDiscount', { label: name.value, percent: Number(pct.value) });
                busy = false;
                if (res.ok) { take(res); toast(res.message || 'Discount added.'); } else toast(res.error || 'Could not add it.', true);
                render();
            });
            form.append(name, pct, add);
            dc.appendChild(form);
        }
        main.appendChild(dc);
    }

    // hire: the boss types a player ID, picks a rank of THEIR job and hires. Typing the ID of someone already in the job re-ranks them.
    const hireState = { id: '', ok: false, member: false, status: '', grade: '' };
    function renderHire() {
        const ranks = data.ranks || [];
        if (!ranks.some((r) => r.key === hireState.grade)) hireState.grade = ranks[0].key;
        const box = el('div', 'card wide');
        box.style.marginTop = '14px';
        box.appendChild(el('div', 'sumtitle', 'Hire staff'));
        box.appendChild(el('div', 'note', `Type the ID of the player next to you and pick their rank at ${data.jobLabel || 'your shop'}. Someone already on your team can be given a new rank the same way.`));

        const form = el('div', 'hireform');
        const idIn = el('input'); idIn.type = 'text'; idIn.inputMode = 'numeric'; idIn.maxLength = 6; idIn.placeholder = 'Player ID'; idIn.autocomplete = 'off';
        idIn.value = hireState.id;
        const sel = el('select', 'tillselect');
        ranks.forEach((r) => sel.appendChild(new Option(`${r.name} (${money(r.payment)})`, r.key)));
        sel.value = hireState.grade;
        sel.addEventListener('change', () => { hireState.grade = sel.value; });
        const status = el('div', 'custstatus');
        const btn = el('button', 'btn primary', 'Hire');
        const paint = () => {
            status.className = 'custstatus' + (hireState.ok ? ' ok' : hireState.status && hireState.status !== 'Checking...' ? ' bad' : '');
            status.textContent = hireState.ok
                ? (hireState.member ? `${hireState.name} is on your team (${hireState.rank || 'staff'}). This changes their rank.` : `Hire ${hireState.name} (${hireState.cid})`)
                : (hireState.status || 'Type the ID of the person to hire.');
            btn.disabled = !hireState.ok;
            btn.textContent = hireState.ok && hireState.member ? 'Change rank' : 'Hire';
        };
        let timer = null;
        idIn.addEventListener('input', () => {
            idIn.value = idIn.value.replace(/\D/g, '');
            hireState.id = idIn.value; hireState.ok = false;
            clearTimeout(timer);
            if (!hireState.id) { hireState.status = ''; paint(); return; }
            hireState.status = 'Checking...'; paint();
            timer = setTimeout(async () => {
                const asked = hireState.id;
                const res = await post('hireCheck', { id: asked });
                if (hireState.id !== asked) return;
                hireState.ok = !!res.ok; hireState.name = res.name; hireState.cid = res.cid; hireState.member = !!res.member; hireState.rank = res.rank || null;
                hireState.status = res.ok ? '' : (res.error || 'No player with that ID.');
                paint();
            }, 350);
        });
        idIn.addEventListener('keydown', (e) => e.stopPropagation());
        btn.addEventListener('click', async () => {
            if (busy || !hireState.ok) return;
            busy = true; btn.disabled = true;
            const res = await post('hire', { id: hireState.id, grade: hireState.grade });
            busy = false;
            if (res.ok) { take(res); hireState.id = ''; hireState.ok = false; hireState.status = ''; toast(res.message || 'Done.'); } else toast(res.error || 'Could not hire them.', true);
            render();
        });
        form.append(idIn, sel, btn);
        box.append(form, status);
        paint();
        main.appendChild(box);
    }

    // ---------- till (staff) ----------
    const SVC = [['craft', 'Crafting'], ['appraise', 'Appraisal'], ['repair', 'Repair']];
    const TILL_CATS = [['craft', 'Crafting'], ['appraise', 'Appraisal'], ['repair', 'Repair'], ['gem', 'Gems'], ['sale', 'Sell a piece']];
    const tillCount = (cat) => (cat === 'sale' ? till.sales.size : Object.values(till.svc[cat] || {}).reduce((a, n) => a + n, 0));

    // what the staff member wants to sell a piece for: what they typed, otherwise the suggested price
    const salePriceOf = (p) => {
        const v = till.salePrices[p.serial];
        if (v === undefined || v === '') return p.price;
        const n = Math.floor(Number(v));
        return Number.isFinite(n) && n >= 0 ? Math.min(n, cfg.saleMax || n) : p.price;
    };

    function cartLines() {
        const lines = [];
        cfg.gems.forEach((g) => {
            const q = (till.svc.gem || {})[g.id] || 0;
            if (q > 0) {
                const each = (data.prices.gem || {})[g.id] || 0;
                lines.push({ text: `Gem · ${g.label}`, qty: q, each, amount: each * q });
            }
        });
        SVC.forEach(([svc, label]) => cfg.kinds.forEach((k) => {
            const q = till.svc[svc][k.id] || 0;
            if (q > 0) {
                const each = (data.prices[svc] || {})[k.id] || 0;
                lines.push({ text: `${label} · ${k.label}`, qty: q, each, amount: each * q });
            }
        }));
        data.pieces.forEach((p) => {
            if (till.sales.has(p.serial)) { const pr = salePriceOf(p); lines.push({ text: p.label, qty: 1, each: pr, amount: pr }); }
        });
        return lines;
    }

    function stepper(svc, kind) {
        const wrap = el('div', 'stepper');
        const minus = el('button', 'mini', '−'), plus = el('button', 'mini', '+');
        const val = el('span', null, String(till.svc[svc][kind] || 0));
        minus.addEventListener('click', () => { till.svc[svc][kind] = Math.max(0, (till.svc[svc][kind] || 0) - 1); render(); });
        plus.addEventListener('click', () => { till.svc[svc][kind] = Math.min(cfg.maxQty, (till.svc[svc][kind] || 0) + 1); render(); });
        wrap.append(minus, val, plus);
        return wrap;
    }

    let paintOrder = () => {};
    const salePricesToSend = () => {
        const out = {};
        data.pieces.forEach((p) => { if (till.sales.has(p.serial)) out[p.serial] = salePriceOf(p); });
        return out;
    };

    function renderTill() {
        for (const s of [...till.sales]) if (!data.pieces.some((p) => p.serial === s)) till.sales.delete(s);
        for (const s of Object.keys(till.salePrices)) if (!data.pieces.some((p) => p.serial === s)) delete till.salePrices[s];
        main.appendChild(el('h2', null, 'Till'));
        main.appendChild(el('div', 'sub', 'Pick a category on the left, build the order, type the customer\'s ID and send it. They pay it at the front desk. Charge for crafting, appraisals and repairs here; nothing is charged at the bench.'));
        const cols = el('div', 'cols'), left = el('div', 'col-main'), right = el('div', 'col-side');
        cols.append(left, right);

        SVC.forEach(([svc, label]) => {
            if (till.cat !== svc) return;
            const card = el('div', 'card');
            card.appendChild(el('div', 'sumtitle', label));
            if (svc === 'craft') card.appendChild(el('div', 'note', 'The customer pays for the piece here. Staff then craft it at the bench with the customer\'s ID, and it is already paid for.'));
            let lastGroup = null;
            cfg.kinds.forEach((k) => {
                if (k.group && k.group !== lastGroup) { card.appendChild(el('div', 'tillgroup', k.group)); lastGroup = k.group; }
                const row = el('div', 'tillrow');
                const name = el('span', 'pname'); name.appendChild(svg(k.icon)); name.appendChild(document.createTextNode(k.label));
                row.append(name, el('span', 'tprice', money((data.prices[svc] || {})[k.id] || 0)), stepper(svc, k.id));
                card.appendChild(row);
            });
            left.appendChild(card);
        });

        const gcard = el('div', 'card');
        gcard.appendChild(el('div', 'sumtitle', 'Gems (extra charge)'));
        gcard.appendChild(el('div', 'note', 'Charge for a gem set in a piece (sold at the till; nothing is charged at the bench).'));
        till.svc.gem = till.svc.gem || {};
        cfg.gems.forEach((g) => {
            const row = el('div', 'tillrow');
            const name = el('span', 'pname');
            const dot = el('i', 'gdot2'); dot.style.setProperty('--g', g.color);
            name.appendChild(dot); name.appendChild(document.createTextNode(g.label));
            row.append(name, el('span', 'tprice', money((data.prices.gem || {})[g.id] || 0)), stepper('gem', g.id));
            gcard.appendChild(row);
        });
        if (till.cat === 'gem') left.appendChild(gcard);

        const sale = el('div', 'card');
        sale.appendChild(el('div', 'sumtitle', 'Sell a piece'));
        sale.appendChild(el('div', 'note', 'Pieces from your own inventory. The customer gets the piece when they pay. Set whatever price you want to sell it for (the number shown is the suggested price).'));
        if (!data.pieces.length) sale.appendChild(el('div', 'note', 'You are not carrying any jewelry to sell.'));
        data.pieces.forEach((p) => {
            const row = el('div', 'tillrow sale');
            const info = el('div', 'saleinfo');
            info.appendChild(pic(p));
            const t = el('div', 'saletext'); t.appendChild(el('b', null, p.label)); t.appendChild(el('small', null, p.grade || 'Unappraised'));
            info.appendChild(t);
            const on = till.sales.has(p.serial);
            const btn = el('button', 'mini' + (on ? ' on' : ''), on ? 'Added' : 'Add');
            btn.addEventListener('click', () => { if (on) till.sales.delete(p.serial); else till.sales.add(p.serial); render(); });
            const pin = el('div', 'pricein salein');
            pin.appendChild(el('i', null, cfg.currency || '$'));
            const pinput = el('input');
            pinput.type = 'text'; pinput.inputMode = 'numeric'; pinput.maxLength = 8; pinput.autocomplete = 'off';
            pinput.title = `Suggested price: ${money(p.price)}`;
            pinput.value = till.salePrices[p.serial] !== undefined ? till.salePrices[p.serial] : String(p.price);
            pinput.addEventListener('input', () => {
                pinput.value = pinput.value.replace(/\D/g, '');
                till.salePrices[p.serial] = pinput.value;
                if (till.sales.has(p.serial)) paintOrder();
            });
            pinput.addEventListener('blur', () => { if (pinput.value === '') { delete till.salePrices[p.serial]; pinput.value = String(p.price); if (till.sales.has(p.serial)) paintOrder(); } });
            pin.appendChild(pinput);
            row.append(info, pin, btn);
            sale.appendChild(row);
        });
        if (till.cat === 'sale') left.appendChild(sale);

        // the order
        const card = el('div', 'card');
        card.appendChild(el('div', 'sumtitle', 'Order'));
        const linesBox = el('div');
        card.appendChild(linesBox);
        const sel = el('select', 'tillselect');
        sel.appendChild(new Option('No discount', ''));
        (data.discounts || []).forEach((d) => sel.appendChild(new Option(`${d.label} (−${d.percent}%)`, String(d.id))));
        if (till.discount && !(data.discounts || []).some((d) => String(d.id) === String(till.discount))) till.discount = '';
        sel.value = String(till.discount || '');
        sel.addEventListener('change', () => { till.discount = sel.value; render(); });
        const subVal = el('b'), discVal = el('b'), totVal = el('b');
        const rs = el('div', 'row'); rs.append(el('span', null, 'Subtotal'), subVal);
        card.appendChild(rs);
        const dl = el('div', 'custfield'); dl.append(el('label', null, 'Discount'), sel);
        card.appendChild(dl);
        const rd = el('div', 'row'); const discLabel = el('span'); rd.append(discLabel, discVal);
        card.appendChild(rd);
        const rt = el('div', 'row total'); rt.append(el('span', null, 'Total'), totVal);
        card.appendChild(rt);

        const btn = el('button', 'btn primary', 'Send pay order');
        let lines = [];
        const sync = () => { btn.disabled = !lines.length || !customer.ok || busy; };
        paintOrder = () => {
            lines = cartLines();
            linesBox.replaceChildren();
            if (!lines.length) linesBox.appendChild(el('div', 'note', 'Nothing added yet.'));
            lines.forEach((l) => {
                const r = el('div', 'row');
                r.append(el('span', null, l.qty > 1 ? `${l.text} × ${l.qty}` : l.text), el('b', null, money(l.amount)));
                linesBox.appendChild(r);
            });
            const subtotal = lines.reduce((a, l) => a + l.amount, 0);
            const d = (data.discounts || []).find((x) => String(x.id) === String(till.discount));
            const discAmt = d ? Math.round((subtotal * d.percent) / 100) : 0;
            subVal.textContent = money(subtotal);
            rd.style.display = d ? '' : 'none';
            if (d) { discLabel.textContent = `${d.label} (−${d.percent}%)`; discVal.textContent = '−' + money(discAmt); }
            totVal.textContent = money(Math.max(0, subtotal - discAmt));
            sync();
        };
        card.appendChild(customerField(sync, true));
        btn.addEventListener('click', async () => {
            busy = true; btn.disabled = true;
            const res = await post('tillSend', {
                customer: customer.id, svc: till.svc, sales: [...till.sales], salePrices: salePricesToSend(), discount: till.discount ? Number(till.discount) : null,
            });
            busy = false;
            if (res.ok) {
                take(res);
                till.svc = { craft: {}, appraise: {}, repair: {}, gem: {} }; till.sales = new Set(); till.salePrices = {}; till.discount = ''; custReset();
                toast(res.message || 'Order sent.');
            } else toast(res.error || 'Could not send the order.', true);
            render();
        });
        card.appendChild(btn);
        paintOrder();
        right.appendChild(card);

        if ((data.pending || []).length) {
            const pc = el('div', 'card');
            pc.appendChild(el('div', 'sumtitle', 'Waiting for payment'));
            data.pending.forEach((p) => {
                const r = el('div', 'row');
                const left2 = el('span', null, `${p.customer} · ${money(p.total)} · ${fmtSec(Math.max(0, p.remaining - Math.floor((Date.now() - snapAt) / 1000)))}`);
                const cancel = el('button', 'mini', 'Cancel');
                cancel.addEventListener('click', async () => {
                    const res = await post('tillCancel', { id: p.id });
                    take(res); toast(res.message || res.error || '', !res.ok); render();
                });
                r.append(left2, cancel);
                pc.appendChild(r);
            });
            right.appendChild(pc);
        }
        main.appendChild(cols);
    }

    // ---------- pay order (customer, at the front desk) ----------
    function renderPay() {
        const o = data.order;
        main.appendChild(el('h2', null, 'Payment request'));
        main.appendChild(el('div', 'sub', `From ${o.from} · ${o.job}`));
        const card = el('div', 'card wide');
        card.appendChild(el('div', 'sumtitle', 'Your order'));
        o.lines.forEach((l) => {
            const r = el('div', 'row');
            r.append(el('span', null, l.qty > 1 ? `${l.text} × ${l.qty}` : l.text), el('b', null, money(l.amount)));
            card.appendChild(r);
        });
        if (o.discount) {
            const r = el('div', 'row');
            r.append(el('span', null, `${o.discount.label} (−${o.discount.percent}%)`), el('b', null, '−' + money(o.discount.amount)));
            card.appendChild(r);
        }
        const rt = el('div', 'row total'); rt.append(el('span', null, 'Total'), el('b', null, money(o.total)));
        card.appendChild(rt);
        const timer = el('div', 'note'); timer.id = 'payTimer';
        card.appendChild(timer);
        if (o.lines.some((l) => l.svc)) card.appendChild(el('div', 'note', 'Hand your pieces to the staff member and give them your ID.'));
        if (o.lines.some((l) => l.sale)) card.appendChild(el('div', 'note', 'Make sure you have room in your inventory for the piece.'));
        const pay = el('button', 'btn primary', `Pay ${money(o.total)}`);
        const decline = el('button', 'btn ghost', 'Decline');
        pay.addEventListener('click', async () => {
            if (busy) return;
            busy = true; pay.disabled = true;
            const res = await post('orderPay');
            busy = false;
            if (res.ok) { toast(res.message || 'Paid.'); setTimeout(() => post('close'), 1600); } else { toast(res.error || 'The payment did not go through.', true); pay.disabled = false; }
        });
        decline.addEventListener('click', async () => { await post('orderDecline'); post('close'); });
        const bar = el('div', 'btnrow'); bar.append(pay, decline);
        card.appendChild(bar);
        main.appendChild(card);
        updatePayTimer();
    }

    function updatePayTimer() {
        const t = $('payTimer');
        if (!t || !data || !data.order) return;
        const left = Math.max(0, data.order.remaining - Math.floor((Date.now() - snapAt) / 1000));
        t.textContent = left > 0 ? `This request runs out in ${fmtSec(left)}.` : 'This request has run out.';
    }

    // ---------- worn squares ----------
    function renderHud(m) {
        hudEl.textContent = '';
        hudEl.style.left = `calc(50% + ${m.x}px - 10px)`;
        hudEl.style.bottom = `${m.bottom}px`;
        hudEl.style.gap = `${m.gap}px`;
        (m.items || []).forEach((it) => {
            const w = el('div', 'jwrap');
            const b = el('div', 'jbox' + (it.broken ? ' broken' : ''));
            b.style.width = b.style.height = `${m.size}px`;
            b.style.setProperty('--m', it.metal);
            b.style.setProperty('--f', it.edge || it.metal);
            b.style.setProperty('--p', it.appraised ? Math.max(0, Math.min(100, it.pct || 0)) / 100 : 0);
            if (it.edge) b.style.borderColor = it.edge;
            b.title = it.title;
            b.appendChild(el('div', 'jfill'));
            b.appendChild(svg(it.icon));
            if (it.gem) { const g = el('i', 'gdot'); g.style.setProperty('--g', it.gem); b.appendChild(g); }
            w.appendChild(b);
            w.appendChild(el('div', 'jval', it.appraised ? (it.label || `${it.pct || 0}%`) : '?'));
            hudEl.appendChild(w);
        });
    }

    // ---------- wiring ----------
    document.querySelectorAll('.tab').forEach((t) => t.addEventListener('click', () => { tab = t.dataset.tab; render(); }));
    $('closeBtn').addEventListener('click', () => post('close'));
    document.addEventListener('keydown', (e) => { if (e.key === 'Escape' && !bench.classList.contains('hidden')) post('close'); });

    setInterval(() => {
        if (bench.classList.contains('hidden') || !data) return;
        if (mode === 'bench' && tab === 'orders') render(); else renderChrome();
        if (mode === 'pay') updatePayTimer();
    }, 1000);

    window.addEventListener('message', (e) => {
        const m = e.data || {};
        if (m.action === 'open') {
            cfg = m.cfg; data = m.data; snapAt = Date.now(); mode = m.mode || 'bench'; bossOnly = mode === 'bench' && !!m.bossOnly;
            till.svc = { craft: {}, appraise: {}, repair: {}, gem: {} }; till.sales = new Set(); till.salePrices = {}; till.discount = ''; till.cat = 'craft';
            tab = bossOnly ? 'boss' : 'craft'; bossDraft = null; timesDraft = null; bossTab = 'prices'; selRepair = null; selApp = null; craft.kind = null; craft.gem = ''; busy = false; custReset();
            toastEl.classList.add('hidden');
            bench.classList.remove('hidden');
            hudEl.style.visibility = 'hidden';
            render();
        } else if (m.action === 'close') {
            bench.classList.add('hidden');
            hudEl.style.visibility = 'visible';
        } else if (m.action === 'hud') {
            renderHud(m);
        }
    });
})();

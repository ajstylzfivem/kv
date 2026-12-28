// kv-mechanic boss menu
(() => {
    let D = null, DD = null, DS = null, tab = 'Staff', q = '', pg = '', toastTimer = null;
    let sp = null;
    // own helpers: the ones in script.js / extra.js are private to those files
    const RES = typeof GetParentResourceName === 'function' ? GetParentResourceName() : 'kv-mechanic';
    const post = (name, data) => fetch(`https://${RES}/${name}`, {
        method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(data || {}),
    }).then((r) => r.json()).catch(() => ({}));
    const el = (tag, cls, text) => {
        const e = document.createElement(tag);
        if (cls) e.className = cls;
        if (text !== undefined) e.textContent = text;
        return e;
    };
    const kids = (p, ...c) => { c.flat().forEach((k) => k && p.appendChild(k)); return p; };
    const root = el('div', 'hidden'); root.id = 'boss';
    document.body.appendChild(root);

    const close = () => { root.classList.add('hidden'); post('bossClose'); };
    const initials = (n) => String(n || '?').split(/\s+/).slice(0, 2).map((w) => w[0] || '').join('').toUpperCase();
    const rankOf = (id) => D.ranks.find((r) => r.id === id);
    const fmt = (n) => Number(n).toLocaleString();

    async function send(data) {
        const res = await post('bossDo', Object.assign({ shop: D.shop }, data));
        if (res && res.ok) { D = res; DD = null; DS = null; }
        render();
        flash((res && (res.ok ? res.msg : res.error)) || '', !(res && res.ok));
    }

    function flash(text, bad) {
        const t = root.querySelector('.toast');
        if (!t) return;
        clearTimeout(toastTimer);
        if (!text) { t.className = 'toast'; return; }
        t.textContent = text;
        t.className = 'toast show' + (bad ? ' bad' : '');
        toastTimer = setTimeout(() => { t.className = 'toast'; }, 3200);
    }

    const btn = (text, cls, fn) => { const b = el('button', cls, text); b.type = 'button'; b.addEventListener('click', fn); return b; };
    const input = (type, ph, cls) => { const i = el('input', cls); i.type = type; i.placeholder = ph; return i; };
    const select = (items, value, fn) => {
        const s = el('select');
        items.forEach((x) => { const o = el('option', '', x.name); o.value = x.id; s.appendChild(o); });
        s.value = value;
        if (fn) s.addEventListener('change', () => fn(Number(s.value)));
        return s;
    };
    const stat = (num, label) => kids(el('div', 'stat'), el('b', '', num), el('span', '', label));
    const empty = (text) => el('div', 'empty', text);

    function render() {
        root.textContent = '';
        const box = el('section'); root.appendChild(box);

        // header
        const shopSel = D.shops.length > 1
            ? select(D.shops, D.shop, (id) => { D.shop = id; send({ act: 'open' }); })
            : null;
        const cur = D.shops.find((s) => s.id === D.shop);
        kids(box, kids(el('header'),
            kids(el('div', 'ttl'), el('h1', '', 'Boss menu'), el('p', '', cur ? cur.name : '')),
            shopSel, btn('×', 'x', close)));

        // quick stats
        const onlineN = D.staff.filter((s) => s.online).length;
        kids(box, kids(el('div', 'stats'),
            stat(D.staff.length, 'Staff'), stat(onlineN, 'Online'), stat(D.ranks.length, 'Ranks')));

        // tabs + search
        const tabs = el('nav');
        ['Staff', 'Ranks', 'Prices', 'Discounts', 'Service'].forEach((t) => tabs.appendChild(btn(t, 'tab' + (t === tab ? ' on' : ''), () => { tab = t; q = ''; render(); })));
        if (tab === 'Staff' || tab === 'Prices') {
            const s = input('search', tab === 'Staff' ? 'Search staff…' : 'Search prices…', 'search');
            s.value = q;
            s.addEventListener('input', () => { q = s.value; renderBody(); });
            tabs.appendChild(s);
        }
        box.appendChild(tabs);

        box.appendChild(el('div', 'bb'));
        box.appendChild(el('div', 'toast'));
        renderBody();
    }

    function renderBody() {
        const body = root.querySelector('.bb');
        body.textContent = ''; body.className = 'bb';
        const needle = q.trim().toLowerCase();

        if (tab === 'Staff') {
            // hire card
            const id = input('number', 'Player ID');
            const rk = select(D.ranks, D.ranks[0] && D.ranks[0].id);
            body.appendChild(kids(el('div', 'card hire'),
                el('h2', '', 'Hire someone'),
                kids(el('div', 'line'), id, rk, btn('Hire', 'go', () => send({ act: 'hire', player: id.value, rank: rk.value })))));

            const list = D.staff.filter((s) => !needle || String(s.name).toLowerCase().includes(needle));
            if (!list.length) body.appendChild(empty(needle ? 'Nobody matches that search.' : 'No staff yet.'));
            const ranks = [{ id: 0, name: 'No rank' }, ...D.ranks];

            list.forEach((s) => {
                const r = rankOf(s.rank_id);
                const badgeText = r ? r.name : (s.grade || 'No rank');
                const badge = el('span', 'badge' + (r && r.boss ? ' boss' : '') + (!r ? ' none' : ''), badgeText);
                const name = kids(el('div', 'nm'), el('b', '', s.name), s.you ? el('em', '', 'You') : null);
                const sub = kids(el('small', 'sub'),
                    el('i', 'dot' + (s.online ? ' on' : '')),
                    document.createTextNode(s.online ? 'Online' : 'Offline'),
                    !r && s.grade ? document.createTextNode(` · job grade: ${s.grade}`) : null);
                const left = kids(el('div', 'who'), el('div', 'av', initials(s.name)), kids(el('div', 'info'), name, sub));
                const actions = el('div', 'act');
                if (s.you) {
                    actions.appendChild(el('span', 'hint', 'Your own rank is managed elsewhere'));
                } else {
                    actions.appendChild(select(ranks, s.rank_id, (rid) => send({ act: 'rank', citizenid: s.citizenid, rank: rid })));
                    actions.appendChild(btn('Fire', 'bad', (e) => {
                        const b = e.currentTarget;
                        if (b.dataset.sure) return send({ act: 'fire', citizenid: s.citizenid });
                        b.dataset.sure = '1'; b.textContent = 'Confirm'; b.classList.add('sure');
                        setTimeout(() => { b.dataset.sure = ''; b.textContent = 'Fire'; b.classList.remove('sure'); }, 3000);
                    }));
                }
                body.appendChild(kids(el('div', 'card person'), left, badge, actions));
            });
        } else if (tab === 'Ranks') {
            const name = input('text', 'Rank name'), pos = input('number', 'Level', 'sm'), boss = input('checkbox', '');
            const lab = el('label', 'chk'); lab.appendChild(boss); lab.appendChild(document.createTextNode(' Boss'));
            body.appendChild(kids(el('div', 'card hire'),
                el('h2', '', 'New rank'),
                kids(el('div', 'line'), name, pos, lab,
                    btn('Add', 'go', () => send({ act: 'rankAdd', name: name.value, pos: pos.value, boss: boss.checked })))));
            D.ranks.forEach((r) => {
                const n = D.staff.filter((s) => s.rank_id === r.id).length;
                body.appendChild(kids(el('div', 'card person'),
                    kids(el('div', 'who'), el('div', 'av', String(r.pos)), kids(el('div', 'info'),
                        kids(el('div', 'nm'), el('b', '', r.name)),
                        el('small', 'sub', `Level ${r.pos} · ${n} ${n === 1 ? 'person' : 'people'}`))),
                    r.boss ? el('span', 'badge boss', 'Boss') : el('span'),
                    kids(el('div', 'act'), btn('Delete', 'bad', () => send({ act: 'rankDelete', rank: r.id })))));
            });
        } else if (tab === 'Service') {
            renderService(body);
        } else if (tab === 'Discounts') {
            renderDiscounts(body);
        } else {
            renderPrices(body, needle);
        }
    }

    // ---- service: which items one service uses, and how many of each ----
    function renderService(body) {
        const parts = Array.isArray(D.service) ? D.service : [];
        const part = parts.find((p) => p.id === sp) || parts[0];
        if (!part) return;
        sp = part.id;
        const current = Array.isArray(part.list) ? part.list : [];
        if (!DS) DS = current.map((m) => ({ name: m.name, label: m.label, amount: m.amount }));
        const asMap = (l) => JSON.stringify(l.map((m) => [m.name, Number(m.amount)]).sort());
        const saved = asMap(current);
        const card = el('div', 'card dsec');
        kids(card, el('h2', '', `What goes into a ${part.label.toLowerCase()} service`),
            el('small', 'sub', 'These items are taken from the inventory of the mechanic doing the service.'));
        const saveBtn = btn('Save service', 'go', () => {
            const amounts = {};
            DS.forEach((m) => { amounts[m.name] = Number(m.amount); });
            send({ act: 'service', part: sp, amounts });
        });
        const sync = () => { saveBtn.disabled = asMap(DS) === saved; };

        if (!DS.length) card.appendChild(el('div', 'empty small', 'Nothing on the service yet. Add an item below.'));
        DS.forEach((m, n) => {
            const i = input('number', ''); i.min = 1; i.max = D.serviceMax; i.step = 1; i.value = m.amount;
            i.addEventListener('input', () => { m.amount = Number(i.value); sync(); });
            card.appendChild(kids(el('div', 'jrow'), el('b', 'plain', m.label), i,
                btn('Remove', 'bad', () => { DS.splice(n, 1); renderBody(); })));
        });

        const free = D.serviceItems.filter((x) => !DS.some((m) => m.name === x.name));
        if (free.length) {
            const pick = select(free.map((x) => ({ id: x.name, name: x.label })), free[0].name);
            const amt = input('number', 'Amount', 'sm'); amt.min = 1; amt.max = D.serviceMax; amt.value = 1;
            card.appendChild(kids(el('div', 'line addrow'), pick, amt, btn('Add item', 'go', () => {
                const v = Number(amt.value), item = free.find((x) => x.name === pick.value);
                if (!Number.isInteger(v) || v < 1 || v > D.serviceMax) return flash(`Amount must be 1 to ${D.serviceMax}.`, true);
                if (DS.length >= D.serviceMaxItems) return flash(`A service can use up to ${D.serviceMaxItems} items.`, true);
                DS.push({ name: item.name, label: item.label, amount: v });
                renderBody();
            })));
        }
        sync();
        const chips = kids(el('div', 'line'), parts.map((p) => btn(p.label, 'tab' + (p.id === sp ? ' on' : ''), () => { sp = p.id; DS = null; renderBody(); })));
        chips.style.flexWrap = 'wrap';
        kids(body, chips, card, kids(el('div', 'dfoot'), btn('Reset to default', 'bad', () => send({ act: 'serviceReset', part: sp })), el('span', 'grow'), saveBtn));
    }

    // ---- prices: one card per thing in the mod / paint menus, grouped like the menus ----
    function renderPrices(body, needle) {
        body.classList.add('prices');
        const groups = [];
        D.prices.forEach((p) => { if (!groups.includes(p.group)) groups.push(p.group); });
        if (!groups.includes(pg)) pg = groups[0];

        const rail = el('div', 'rail');
        groups.forEach((g) => {
            const n = D.prices.filter((p) => p.group === g).length;
            const b = btn('', 'rg' + (!needle && g === pg ? ' on' : ''), () => { pg = g; q = ''; render(); });
            kids(b, el('span', '', g), el('em', '', String(n)));
            rail.appendChild(b);
        });

        const list = el('div', 'plist');
        const items = needle
            ? D.prices.filter((p) => p.label.toLowerCase().includes(needle) || p.group.toLowerCase().includes(needle))
            : D.prices.filter((p) => p.group === pg);

        if (!needle) {
            // bulk adjust everything in this group by a percentage
            const pct = input('number', '%', 'sm'); pct.value = 10; pct.min = -90; pct.max = 500;
            const apply = btn('Apply', 'go', () => {
                const n = Number(pct.value);
                if (!n || n < -90 || n > 500) return flash('Enter a percentage between -90 and 500.', true);
                if (!apply.dataset.sure) {
                    apply.dataset.sure = '1'; apply.textContent = 'Confirm';
                    setTimeout(() => { apply.dataset.sure = ''; apply.textContent = 'Apply'; }, 3000);
                    return;
                }
                const upd = [];
                items.forEach((p) => p.fields.forEach((f) => upd.push({ key: f.key, value: Math.max(0, Math.round(f.value * (1 + n / 100))) })));
                send({ act: 'prices', list: upd });
            });
            list.appendChild(kids(el('div', 'card bulk'),
                kids(el('div', 'info'), el('b', '', `Adjust all ${pg} prices`), el('small', 'sub', 'Raise or lower every price in this section by a percentage')),
                kids(el('div', 'act'), pct, el('span', 'pc', '%'), apply)));
        }
        if (!items.length) list.appendChild(empty('No prices match that search.'));
        items.forEach((p) => list.appendChild(priceCard(p, !!needle)));
        kids(body, rail, list);
    }

    function priceCard(p, showGroup) {
        const card = el('div', 'card pcard');
        const inputs = p.fields.map((f) => { const i = input('number', ''); i.value = f.value; i.min = 0; return i; });
        const changed = () => p.fields.filter((f, n) => Number(inputs[n].value) !== f.value);
        const custom = p.fields.some((f) => f.def !== undefined && f.def !== f.value);

        const save = btn('Save', 'go', () => {
            const upd = changed().map((f) => ({ key: f.key, value: inputs[p.fields.indexOf(f)].value }));
            if (upd.length) send({ act: 'prices', list: upd });
        });
        save.disabled = true;

        const preview = p.tiered ? el('small', 'sub') : null;
        const sync = () => {
            save.disabled = !changed().length;
            if (preview) {
                const base = Number(inputs[0].value) || 0, step = Number(inputs[1].value) || 0;
                preview.textContent = [1, 2, 3].map((l) => `Level ${l}: ${D.currency}${fmt(base + step * l)}`).join('  ·  ');
            }
        };
        inputs.forEach((i) => {
            i.addEventListener('input', sync);
            i.addEventListener('keydown', (e) => { if (e.key === 'Enter' && !save.disabled) save.click(); });
        });

        const head = kids(el('div', 'ph'), el('b', '', p.label), showGroup ? el('em', 'tag', p.group) : null, custom ? el('em', 'tag mod', 'Edited') : null);
        const fields = kids(el('div', 'pf'), p.fields.map((f, n) => kids(el('label', 'fld'),
            el('span', '', f.label), kids(el('div', 'money'), el('span', '', D.currency), inputs[n]))));
        const acts = el('div', 'act');
        if (custom) {
            acts.appendChild(btn('Reset', '', () => {
                const upd = p.fields.filter((f) => f.def !== undefined && f.def !== f.value).map((f) => ({ key: f.key, value: f.def }));
                send({ act: 'prices', list: upd });
            }));
        }
        acts.appendChild(save);
        kids(card, head, kids(el('div', 'prow'), fields, acts), preview, p.hint ? el('small', 'sub', p.hint) : null);
        sync();
        return card;
    }


    // ---- discounts: job discounts + the till's quick buttons and limits (one Save for everything) ----
    const money = (n) => `${D.currency}${fmt(Math.round(n))}`;
    const norm = (x) => JSON.stringify({
        jobs: Object.keys(x.jobs).sort().map((k) => [k, Number(x.jobs[k])]),
        presets: x.presets.map(Number).sort((a, b) => a - b),
        named: (x.named || []).map((n) => [String(n.name), Number(n.pct)]),
        maxPercent: Number(x.maxPercent), allowCustom: !!x.allowCustom, allowFlat: !!x.allowFlat, bossOnly: !!x.bossOnly,
    });
    const clone = (x) => {
        const c = JSON.parse(JSON.stringify(x));
        if (Array.isArray(c.jobs)) c.jobs = {};                 // an empty Lua table arrives as []
        if (!Array.isArray(c.presets)) c.presets = Object.values(c.presets || {});
        c.named = Array.isArray(c.named) ? c.named.map((n) => ({ name: n.name, pct: n.pct })) : Object.values(c.named || {}).map((n) => ({ name: n.name, pct: n.pct }));
        return c;
    };
    const toggle = (title, sub, key, onChange) => {
        const cb = input('checkbox', '', 'switch'); cb.checked = !!DD[key];
        cb.addEventListener('change', () => { DD[key] = cb.checked; onChange(); });
        return kids(el('label', 'tog'), kids(el('div', 'info'), el('b', '', title), el('small', 'sub', sub)), cb);
    };

    function renderDiscounts(body) {
        if (!DD) DD = clone(D.discounts);
        const base = norm(clone(D.discounts));
        const L = D.limits;
        const foot = el('div', 'dfoot');
        const saveBtn = btn('Save discounts', 'go', () => send({ act: 'discounts', disc: DD }));
        const discard = btn('Discard changes', '', () => { DD = null; renderBody(); });
        let sure = false;
        const reset = btn('Reset to defaults', 'bad', () => {
            if (!sure) { sure = true; reset.textContent = 'Confirm reset'; reset.classList.add('sure'); setTimeout(() => { sure = false; reset.textContent = 'Reset to defaults'; reset.classList.remove('sure'); }, 3000); return; }
            send({ act: 'discountsReset' });
        });
        const sync = () => {
            const dirty = norm(DD) !== base;
            saveBtn.disabled = !dirty; discard.disabled = !dirty;
        };
        kids(foot, reset, el('span', 'grow'), discard, saveBtn);

        // ---------- job discounts ----------
        const jobs = el('div', 'card dsec');
        kids(jobs, el('h2', '', 'Job discounts'),
            el('small', 'sub', `Anyone with one of these jobs gets this % off the whole order when they order at a bay. Up to ${L.job}%.`));
        const jobList = el('div', 'jlist');
        const drawJobs = () => {
            jobList.textContent = '';
            const names = Object.keys(DD.jobs).sort();
            if (!names.length) jobList.appendChild(el('div', 'empty small', 'No job discounts. Everyone pays full price.'));
            names.forEach((n) => {
                const pct = input('number', '%'); pct.min = 1; pct.max = L.job; pct.value = DD.jobs[n];
                const ex = el('small', 'ex');
                const upd = () => { const v = Number(pct.value) || 0; ex.textContent = `${money(10000)} → ${money(10000 * (1 - v / 100))}`; };
                pct.addEventListener('input', () => { DD.jobs[n] = Number(pct.value) || 0; upd(); sync(); });
                upd();
                jobList.appendChild(kids(el('div', 'jrow'), el('b', '', n), kids(el('div', 'money'), pct, el('span', '', '%')), ex,
                    btn('Remove', 'bad', () => { delete DD.jobs[n]; drawJobs(); sync(); })));
            });
        };
        const jn = input('text', 'Job name, e.g. police'), jp = input('number', '%', 'sm'); jp.min = 1; jp.max = L.job;
        const addJob = () => {
            const name = jn.value.toLowerCase().replace(/[^\w-]/g, '').slice(0, 30), v = Math.round(Number(jp.value));
            if (!name) return flash('Type a job name.', true);
            if (!(v >= 1 && v <= L.job)) return flash(`Discount must be 1 to ${L.job}%.`, true);
            if (!(name in DD.jobs) && Object.keys(DD.jobs).length >= L.jobs) return flash('Too many job discounts.', true);
            DD.jobs[name] = v; jn.value = ''; jp.value = ''; drawJobs(); sync();
        };
        jp.addEventListener('keydown', (e) => { if (e.key === 'Enter') addJob(); });
        const sugg = el('div', 'chips');
        String(D.shopJobs || '').split(/[,\s]+/).filter(Boolean).forEach((j) => {
            sugg.appendChild(btn(j, 'chip', () => { jn.value = j; jp.focus(); }));
        });
        drawJobs();
        kids(jobs, jobList, kids(el('div', 'line addrow'), jn, kids(el('div', 'money'), jp, el('span', '', '%')), btn('Add discount', 'go', addJob)),
            sugg.childNodes.length ? kids(el('div', 'sugg'), el('small', 'sub', 'This shop’s jobs:'), sugg) : null);

        // ---------- saved discounts (named: Friends, Family...) ----------
        const named = el('div', 'card dsec');
        kids(named, el('h2', '', 'Saved discounts'),
            el('small', 'sub', 'Name a discount (Friends, Family, Other crews...) and staff pick it on the Discounts tab of the till and the respray booth.'));
        const nList = el('div', 'jlist');
        const drawNamed = () => {
            nList.textContent = '';
            if (!DD.named.length) nList.appendChild(el('div', 'empty small', 'No saved discounts yet.'));
            DD.named.forEach((n, idx) => {
                const pct = input('number', '%'); pct.min = 1; pct.max = Math.min(Number(DD.maxPercent) || L.till, L.till); pct.value = n.pct;
                const ex = el('small', 'ex');
                const upd = () => { const v = Number(pct.value) || 0; ex.textContent = `${money(10000)} → ${money(10000 * (1 - v / 100))}`; };
                pct.addEventListener('input', () => { n.pct = Number(pct.value) || 0; upd(); sync(); });
                upd();
                nList.appendChild(kids(el('div', 'jrow'), el('b', 'plain', n.name), kids(el('div', 'money'), pct, el('span', '', '%')), ex,
                    btn('Remove', 'bad', () => { DD.named.splice(idx, 1); drawNamed(); sync(); })));
            });
        };
        const nn = input('text', 'Name, e.g. Friends'); nn.maxLength = L.nameLen;
        const np = input('number', '%', 'sm'); np.min = 1;
        const addNamed = () => {
            const name = nn.value.replace(/\s+/g, ' ').trim().slice(0, L.nameLen), v = Math.round(Number(np.value));
            const top = Math.min(Number(DD.maxPercent) || 0, L.till);
            if (!name) return flash('Give the discount a name.', true);
            if (!(v >= 1 && v <= top)) return flash(`A saved discount goes from 1% up to the till maximum (${top}%).`, true);
            if (DD.named.some((x) => x.name.toLowerCase() === name.toLowerCase())) return flash(`You already have a discount called ${name}.`, true);
            if (DD.named.length >= L.named) return flash(`You can save up to ${L.named} discounts.`, true);
            DD.named.push({ name, pct: v }); nn.value = ''; np.value = ''; drawNamed(); sync();
        };
        np.addEventListener('keydown', (e) => { if (e.key === 'Enter') addNamed(); });
        nn.addEventListener('keydown', (e) => { if (e.key === 'Enter') np.focus(); });
        drawNamed();
        kids(named, nList, kids(el('div', 'line addrow'), nn, kids(el('div', 'money'), np, el('span', '', '%')), btn('Add discount', 'go', addNamed)));

        // ---------- till ----------
        const till = el('div', 'card dsec');
        kids(till, el('h2', '', 'Till discounts'),
            el('small', 'sub', 'What staff can take off a bill when they charge a customer.'));

        const mx = input('number', '%'); mx.min = 1; mx.max = L.till; mx.value = DD.maxPercent;
        mx.addEventListener('input', () => { DD.maxPercent = Number(mx.value) || 0; sync(); });
        kids(till, kids(el('div', 'tog'), kids(el('div', 'info'), el('b', '', 'Maximum discount'),
            el('small', 'sub', 'No till discount, percent or flat, can take off more than this share of the bill')),
            kids(el('div', 'money'), mx, el('span', '', '%'))));

        const chips = el('div', 'chips big');
        const drawChips = () => {
            chips.textContent = '';
            DD.presets.slice().sort((a, b) => a - b).forEach((p) => {
                const c = el('span', 'chip pre'); c.appendChild(document.createTextNode(`${p}%`));
                c.appendChild(btn('×', 'cx', () => { DD.presets = DD.presets.filter((x) => x !== p); drawChips(); sync(); }));
                chips.appendChild(c);
            });
            if (!DD.presets.length) chips.appendChild(el('small', 'sub', 'No quick buttons'));
        };
        const pn = input('number', '%', 'sm'); pn.min = 1;
        const addPre = () => {
            const v = Math.round(Number(pn.value));
            if (!(v >= 1 && v <= Math.min(Number(DD.maxPercent) || 0, L.till))) return flash('Quick buttons go from 1% up to the maximum discount.', true);
            if (DD.presets.includes(v)) return flash(`${v}% is already a button.`, true);
            if (DD.presets.length >= L.presets) return flash(`You can have up to ${L.presets} quick buttons.`, true);
            DD.presets.push(v); pn.value = ''; drawChips(); sync();
        };
        pn.addEventListener('keydown', (e) => { if (e.key === 'Enter') addPre(); });
        drawChips();
        kids(till, kids(el('div', 'tog col'), kids(el('div', 'info'), el('b', '', 'Quick buttons'),
            el('small', 'sub', 'The one-tap percentages on the till')),
            chips, kids(el('div', 'line addrow'), kids(el('div', 'money'), pn, el('span', '', '%')), btn('Add button', 'go', addPre))));

        kids(till,
            toggle('Allow custom %', 'Staff can type any percentage up to the maximum', 'allowCustom', sync),
            toggle('Allow flat amount', `Staff can take off a set amount in ${D.currency}`, 'allowFlat', sync),
            toggle('Only bosses can discount', 'Other staff can still charge customers, they just cannot give any discount, saved ones included', 'bossOnly', sync));

        kids(body, jobs, named, till, foot);
        sync();
    }

    window.addEventListener('message', (e) => {
        if (e.data.action !== 'boss:open') return;
        D = e.data; DD = null; DS = null; tab = 'Staff'; q = ''; render(); root.classList.remove('hidden');
    });
    window.addEventListener('keydown', (e) => { if (e.key === 'Escape' && !root.classList.contains('hidden')) close(); });
})();

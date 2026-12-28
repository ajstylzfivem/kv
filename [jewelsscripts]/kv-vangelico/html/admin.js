(() => {
    const $ = (id) => document.getElementById(id);
    const adminEl = $('admin'), rail = $('a-rail'), main = $('a-main'), hud = $('a-hud');
    const post = (name, data) => fetch(`https://${GetParentResourceName()}/${name}`, {
        method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(data || {}),
    }).catch(() => {});

    // every store gets its own accent colour so they are easy to tell apart
    const ACCENTS = ['#3ddc97', '#f2c14e', '#7aa2ff', '#ff7ab6'];
    let stores = [], loc = null, open = false, dbl = false;   // dbl = double door mode for the next weapon registration

    // lists can arrive as objects when they are empty / sparse, so everything is forced to a real array first
    const arr = (v) => (Array.isArray(v) ? v : (v && typeof v === 'object' ? Object.values(v) : []));
    const clean = (list) => arr(list).map((s) => Object.assign({}, s, {
        missing: arr(s.missing), warnings: arr(s.warnings), frontDoors: arr(s.frontDoors), backDoors: arr(s.backDoors), glass: arr(s.glass),
        done: Number(s.done) || 0, total: Number(s.total) || 6,
    }));
    const fail = (err) => {
        const msg = (err && (err.stack || err.message)) || String(err);
        post('admin', { op: 'error', msg });
    };
    window.addEventListener('error', (e) => fail(e.error || e.message));

    const esc = (s) => String(s == null ? '' : s).replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
    const f1 = (n) => (Math.round(Number(n) * 10) / 10).toFixed(1);
    const xyz = (p) => `${f1(p.x)}, ${f1(p.y)}, ${f1(p.z)}`;
    const accent = (loc_) => ACCENTS[Math.max(0, stores.findIndex((s) => s.loc === loc_)) % ACCENTS.length];

    // ------------------------------------------------------------ rail
    function renderRail() {
        const items = stores.map((s) => `
            <button class="a-store ${s.loc === loc ? 'on' : ''} ${s.ready ? 'ready' : ''}" data-loc="${esc(s.loc)}" style="--sc:${accent(s.loc)}">
                <span class="a-sn">${esc(s.label)}</span>
                <span class="a-sm">${esc(s.mlo)}</span>
                <span class="a-num">${s.done}/${s.total}</span>
                <span class="a-prog"><i style="width:${Math.round((s.done / s.total) * 100)}%"></i></span>
            </button>`).join('');
        rail.innerHTML = `
            <div class="a-brand">
                <div class="a-tag">ADMIN SETUP</div>
                <h1>VANGELICO</h1>
                <p>Every store is set up on its own. Pick one below.</p>
            </div>
            ${items}
            <div class="a-rail-foot">ESC to close<br>/vhmenu to open again</div>`;
    }

    // ------------------------------------------------------------ cards
    function pointCard(s, key, title, hint) {
        const p = s[key];
        return `
        <section class="a-card">
            <div class="a-card-h"><h3>${title}</h3><span class="a-pill ${p ? 'ok' : 'miss'}">${p ? 'SET' : 'NOT SET'}</span></div>
            <p class="a-hint">${hint}</p>
            <div class="a-coord ${p ? '' : 'none'}">${p ? xyz(p) : 'not set yet'}</div>
            <div class="a-row">
                <button class="a-btn pri" data-op="set" data-kind="${key}">Set to my position</button>
                ${p ? `<button class="a-btn" data-op="goto" data-kind="${key}">Go</button>
                       <button class="a-btn bad" data-op="remove" data-kind="${key}" data-confirm="1">Clear</button>` : ''}
            </div>
        </section>`;
    }

    // position lists (necklace shelves, registers): stand at the spot and press Add
    function spotList(s, kind, title, hint, items, noun) {
        const rows = items.length
            ? items.map((it, i) => `
                <li><b>#${i + 1}</b><span class="a-mono">${xyz(it)}</span>
                    <button class="a-btn mini" data-op="goto" data-kind="${kind}" data-index="${i + 1}">Go</button>
                    <button class="a-btn mini bad" data-op="remove" data-kind="${kind}" data-index="${i + 1}" data-confirm="1">Remove</button>
                </li>`).join('')
            : `<li class="empty">No ${noun} registered yet</li>`;
        return `
        <section class="a-card">
            <div class="a-card-h"><h3>${title}</h3><span class="a-pill ${items.length ? 'ok' : 'miss'}">${items.length} SET</span></div>
            <p class="a-hint">${hint}</p>
            <ul class="a-list">${rows}</ul>
            <div class="a-row">
                <button class="a-btn pri" data-op="addhere" data-kind="${kind}">Add at my position</button>
                ${items.length ? `<button class="a-btn bad" data-op="clear" data-kind="${kind}" data-confirm="1">Clear all</button>` : ''}
            </div>
        </section>`;
    }

    function listCard(s, kind, title, hint, items, noun) {
        const rows = items.length
            ? items.map((it, i) => `
                <li><b>#${i + 1}</b><span class="a-mono">${xyz(it)}</span>${it.double ? '<span class="a-pill ok">DOUBLE</span>' : ''}
                    <button class="a-btn mini" data-op="goto" data-kind="${kind}" data-index="${i + 1}">Go</button>
                    <button class="a-btn mini bad" data-op="remove" data-kind="${kind}" data-index="${i + 1}" data-confirm="1">Remove</button>
                </li>`).join('')
            : `<li class="empty">No ${noun} registered yet</li>`;
        let extra = '';
        if (items.length) extra += `<button class="a-btn bad" data-op="clear" data-kind="${kind}" data-confirm="1">Clear all</button>`;
        if (kind === 'glass' && s.canRestoreGlass) extra += `<button class="a-btn" data-op="restore" data-kind="glass" data-confirm="1">Restore defaults</button>`;
        return `
        <section class="a-card">
            <div class="a-card-h"><h3>${title}</h3><span class="a-count ${items.length ? 'some' : ''}">${items.length}</span></div>
            <p class="a-hint">${hint}${kind === 'glass' && s.glassDefaults ? ' <b>These are the default cases from the config.</b>' : ''}</p>
            <ul class="a-list">${rows}</ul>
            ${kind !== 'glass' ? `<label class="a-check"><input type="checkbox" data-dbl ${dbl ? 'checked' : ''}><span><b>Double door</b> lock both leaves together</span></label>` : ''}
            <button class="a-btn pri wide" data-op="register" data-kind="${kind}">Register with weapon</button>
            ${extra ? `<div class="a-row" style="margin-top:8px">${extra}</div>` : ''}
        </section>`;
    }

    // ------------------------------------------------------------ the selected store
    function renderMain() {
        const s = stores.find((x) => x.loc === loc);
        if (!s) { main.innerHTML = ''; return; }
        main.style.setProperty('--sc', accent(s.loc));

        let status = '<span class="a-pill">IDLE</span>';
        if (s.status === 'active') status = `<span class="a-pill live">ROBBERY IN PROGRESS${s.minutes != null ? ` · RESETS IN ${s.minutes} MIN` : ''}</span>`;
        else if (s.status === 'cooldown') status = `<span class="a-pill">COOLDOWN${s.minutes != null ? ` · ${s.minutes} MIN` : ''}</span>`;

        const notes = [];
        if (s.ready) notes.push('<div class="a-note good">This store is fully set up. Doors lock and cases can be smashed.</div>');
        else notes.push(`<div class="a-note">Still missing for this store:<div class="a-chips">${s.missing.map((m) => `<span class="a-chip">${esc(m)}</span>`).join('')}</div></div>`);
        (s.warnings || []).forEach((w) => notes.push(`<div class="a-note warn">${esc(w)}</div>`));

        main.innerHTML = `
        <div class="a-head">
            <div>
                <div class="a-tag">STORE</div>
                <h2>${esc(s.label)}</h2>
                <p>${esc(s.mlo)} · ${s.done}/${s.total} parts set up</p>
            </div>
            <div class="a-actions">
                ${status}
                <button class="a-btn" data-op="teleport">Teleport here</button>
                <button class="a-btn bad" data-op="reset" data-confirm="1">Reset robbery</button>
                <button class="a-x" data-op="close" title="Close">✕</button>
            </div>
        </div>
        <div class="a-notes">${notes.join('')}</div>
        <div class="a-cols">
            <div class="a-col">
                <div class="a-col-t">PANELS &amp; SAFE · stand on the spot, then press the button</div>
                ${pointCard(s, 'center', 'Store location', 'Using a different MLO? Stand inside the store and press the button: alerts, the alarm and Teleport use this spot.')}
                ${pointCard(s, 'hackFront', 'Front door panel', 'Where the first hack prompt shows up.')}
                ${pointCard(s, 'hackBack', 'Back door panel', 'Where the harder hack for the back doors shows up.')}
                ${pointCard(s, 'safe', 'Safe', 'Where you stand to drill the safe.')}
                ${s.hasShelf ? spotList(s, 'shelf', 'Necklace shelves', 'Stand in front of each wall necklace display and press Add. Players smash it and grab the necklaces.', s.shelf || [], 'necklace shelves') : ''}
                ${s.hasTill ? spotList(s, 'till', 'Registers', 'Stand at each cash register and press Add. Players empty the till for cash.', s.till || [], 'registers') : ''}
                ${s.hasCutter ? pointCard(s, 'diamond', 'Glass cutter spot', 'Where you stand in front of the pink diamond display to cut the glass.') : ''}
            </div>
            <div class="a-col">
                <div class="a-col-t">WEAPON REGISTRATION · aim a weapon, click to add or remove</div>
                ${listCard(s, 'frontDoor', 'Front doors', 'Locked until the front panel is hacked.', s.frontDoors, 'front doors')}
                ${listCard(s, 'glass', 'Glass cases', 'The cases players smash with a weapon.', s.glass, 'cases')}
                ${listCard(s, 'backDoor', 'Back doors', 'Locked until the back panel is hacked.', s.backDoors, 'back doors')}
            </div>
        </div>`;
    }

    function render() { renderRail(); renderMain(); }

    // ------------------------------------------------------------ clicks
    adminEl.addEventListener('click', (e) => {
        const st = e.target.closest('.a-store');
        if (st) { loc = st.dataset.loc; post('admin', { op: 'select', loc }); render(); main.scrollTop = 0; return; }

        const b = e.target.closest('[data-op]');
        if (!b || !loc) return;

        // destructive buttons need a second click
        if (b.dataset.confirm === '1' && b.dataset.armed !== '1') {
            const old = b.textContent;
            b.dataset.armed = '1'; b.classList.add('armed'); b.textContent = 'Sure?';
            setTimeout(() => { if (b.isConnected) { b.dataset.armed = ''; b.classList.remove('armed'); b.textContent = old; } }, 2500);
            return;
        }
        post('admin', { op: b.dataset.op, loc, kind: b.dataset.kind, index: b.dataset.index ? Number(b.dataset.index) : undefined, double: b.dataset.op === 'register' && b.dataset.kind !== 'glass' ? dbl : undefined });
    });

    // the double door switch is shared by the front and back door cards
    adminEl.addEventListener('change', (e) => {
        if (!e.target.matches('[data-dbl]')) return;
        dbl = e.target.checked;
        adminEl.querySelectorAll('[data-dbl]').forEach((x) => { x.checked = dbl; });
    });

    window.addEventListener('keydown', (e) => {
        if (e.key === 'Escape' && open) { e.preventDefault(); post('admin', { op: 'close' }); }
    });

    // ------------------------------------------------------------ HUD while registering with a weapon
    function showHud(m) {
        hud.className = m.state || 'idle';
        hud.innerHTML = `
            <div class="a-hud-top"><span class="a-tag">SETUP MODE</span><span class="a-st">${esc(m.store)}</span></div>
            <div class="a-hud-mid"><h2>${esc(String(m.kind || '').toUpperCase())}${m.what === 'door' ? `<em class="a-dbl ${m.double ? 'on' : ''}">${m.double ? 'DOUBLE DOOR ON' : 'SINGLE DOOR'}</em>` : ''}</h2><span>${Number(m.count) || 0} registered</span></div>
            <div class="a-hud-msg">${esc(m.text)}</div>
            <div class="a-keys"><span><kbd>RMB</kbd>aim</span><span><kbd>LMB</kbd>register / remove</span>${m.what === 'door' ? '<span><kbd>Z</kbd>double door</span>' : ''}<span><kbd>X</kbd>done</span></div>`;
    }

    window.addEventListener('message', (e) => {
        const m = e.data || {};
        try {
            if (m.action === 'adminOpen') {
                stores = clean(m.stores);
                loc = stores.some((s) => s.loc === m.loc) ? m.loc : (stores[0] && stores[0].loc);
                hud.className = 'hidden';
                render();                                   // render first: if it throws, the menu is never shown half built
                open = true;
                adminEl.classList.remove('hidden');
                post('admin', { op: 'shown' });
            } else if (m.action === 'adminUpdate') {
                if (!open) return;
                stores = clean(m.stores);
                const keep = main.scrollTop;
                render(); main.scrollTop = keep;
            } else if (m.action === 'adminClose') {
                open = false; adminEl.classList.add('hidden');
            } else if (m.action === 'hud') {
                if (m.show) showHud(m); else { hud.className = 'hidden'; hud.innerHTML = ''; }
            }
        } catch (err) { fail(err); }
    });
})();

(() => {
    'use strict';

    const $ = (sel) => document.querySelector(sel);
    const RES = typeof GetParentResourceName === 'function' ? GetParentResourceName() : 'kv-inventory';

    function post(name, data) {
        return fetch(`https://${RES}/${name}`, {
            method: 'POST',
            headers: { 'Content-Type': 'application/json; charset=UTF-8' },
            body: JSON.stringify(data || {}),
        }).then((r) => r.json()).catch(() => ({}));
    }

    const DEFAULTS = { size: 78, gap: 8, accent: '#4da3ff', panel: '#111319', slot: '#1c1f28', opacity: 0, slotOpacity: 95 };
    const SWATCHES = ['#4da3ff', '#3ddc84', '#ff4d5e', '#ffb84d', '#b27cff', '#ff6fb5'];
    const HEX = /^#[0-9a-f]{6}$/i;

    const state = {
        items: [],
        slots: 41,
        loggedIn: false,
        openedAt: 0,
        maxWeight: 120000,
        settings: { ...DEFAULTS },
        lastJSON: '',
        drag: null,
        pending: null,
        ground: [],
        imagePath: `nui://${RES}/html/images/`,
        groundSlots: 30,
        groundColumns: 5,
        pendingGround: null,
        panel: null,
        pendingPanel: null,
        ctxItem: null,
        amountCtx: null,
    };

    const grid = $('#grid');
    const groundGrid = $('#ground-grid');
    const pouchGrid = $('#pouch-grid');
    const ghost = $('#ghost');
    const tooltip = $('#tooltip');
    const ctx = $('#ctx');
    const customize = $('#customize');
    const amountModal = $('#amount');

    // ------------------------------------------------------------ helpers
    // stack counts have no limit: big numbers are shortened in the small label (12.3K, 4.5M, 1.2B ...), exact numbers show in the tooltip / amount box
    function fmtAmt(n) {
        n = Number(n) || 0;
        if (n < 10000) return String(n);
        const units = [[1e15, 'Q'], [1e12, 'T'], [1e9, 'B'], [1e6, 'M'], [1e3, 'K']];
        for (const [v, u] of units) {
            if (n >= v) { const x = n / v; return (x >= 100 ? Math.floor(x) : Math.floor(x * 10) / 10) + u; }
        }
        return String(n);
    }

    function el(tag, cls, text) {
        const e = document.createElement(tag);
        if (cls) e.className = cls;
        if (text !== undefined) e.textContent = text;
        return e;
    }

    function hexToRgb(hex) {
        const n = parseInt(hex.slice(1), 16);
        return [(n >> 16) & 255, (n >> 8) & 255, n & 255];
    }

    function kg(g) {
        return (g / 1000).toFixed(g % 1000 === 0 ? 0 : 1) + ' kg';
    }

    function imageCandidates(item) {
        const base = state.imagePath.endsWith('/') ? state.imagePath : state.imagePath + '/';
        const withExt = (n) => (/\.(png|webp|jpg|jpeg|gif)$/i.test(n) ? n : n + '.png');
        const names = [];
        if (item.image) names.push(withExt(String(item.image)));
        if (item.name) names.push(withExt(String(item.name)));
        return [...new Set(names)].map((n) => base + encodeURIComponent(n));
    }

    // remember which image URLs loaded / failed so re-rendering never flickers
    const imgGood = new Map();   // item key -> url
    const imgBad = new Set();    // item keys with no image at all

    function imgKey(item) {
        return (item.image || '') + '|' + (item.name || '');
    }

    function noImageNode() {
        const n = el('div', 'noimg');
        n.appendChild(el('span', null, 'No image'));
        n.appendChild(el('span', null, 'found'));
        return n;
    }

    function iconNode(item) {
        const wrap = el('div', 'icon');
        const key = imgKey(item);
        if (imgBad.has(key)) {
            wrap.appendChild(noImageNode());
            return wrap;
        }
        const urls = imgGood.has(key) ? [imgGood.get(key)] : imageCandidates(item);
        if (!urls.length) {
            wrap.appendChild(noImageNode());
            return wrap;
        }
        const img = new Image();
        img.draggable = false;
        let i = 0;
        img.onload = () => imgGood.set(key, urls[i]);
        img.onerror = () => {
            i += 1;
            if (i < urls.length) {
                img.src = urls[i];
            } else {
                imgBad.add(key);
                imgGood.delete(key);
                img.replaceWith(noImageNode());
            }
        };
        img.src = urls[0];
        wrap.appendChild(img);
        return wrap;
    }

    function hasInfo(info) {
        return info && typeof info === 'object' && !Array.isArray(info) && Object.keys(info).length > 0;
    }

    // ------------------------------------------------------------ settings
    function sanitize(raw) {
        const s = { ...DEFAULTS };
        if (raw && typeof raw === 'object') {
            const size = Number(raw.size), gap = Number(raw.gap), op = Number(raw.opacity), sop = Number(raw.slotOpacity);
            if (Number.isFinite(size)) s.size = Math.min(120, Math.max(56, Math.round(size)));
            if (raw.opacity !== undefined && Number.isFinite(op)) s.opacity = Math.min(100, Math.max(0, Math.round(op)));
            if (raw.slotOpacity !== undefined && Number.isFinite(sop)) s.slotOpacity = Math.min(100, Math.max(0, Math.round(sop)));
            if (Number.isFinite(gap)) s.gap = Math.min(24, Math.max(0, Math.round(gap)));
            ['accent', 'panel', 'slot'].forEach((k) => {
                if (typeof raw[k] === 'string' && HEX.test(raw[k])) s[k] = raw[k].toLowerCase();
            });
        }
        return s;
    }

    function applySettings() {
        const s = state.settings;
        const root = document.documentElement.style;
        root.setProperty('--size', s.size + 'px');
        root.setProperty('--gap', s.gap + 'px');
        root.setProperty('--accent', s.accent);
        root.setProperty('--accent-rgb', hexToRgb(s.accent).join(','));
        root.setProperty('--panel-rgb', hexToRgb(s.panel).join(','));
        root.setProperty('--slot-rgb', hexToRgb(s.slot).join(','));
        root.setProperty('--panel-a', (s.opacity / 100).toFixed(2));
        root.setProperty('--slot-a', (s.slotOpacity / 100).toFixed(2));
        const [r, g, b] = hexToRgb(s.accent);
        root.setProperty('--on-accent', (0.299 * r + 0.587 * g + 0.114 * b) / 255 > 0.6 ? '#0b0d12' : '#ffffff');

        $('#c-size').value = s.size;
        $('#c-gap').value = s.gap;
        $('#o-size').textContent = s.size + ' px';
        $('#o-gap').textContent = s.gap + ' px';
        $('#c-slotop').value = s.slotOpacity;
        $('#o-slotop').textContent = s.slotOpacity + '%';
        $('#c-opacity').value = s.opacity;
        $('#o-opacity').textContent = s.opacity + '%';
        $('#c-accent').value = s.accent;
        $('#c-panel').value = s.panel;
        $('#c-slot').value = s.slot;
        document.querySelectorAll('.swatch').forEach((sw) => {
            sw.classList.toggle('sel', sw.dataset.color === s.accent);
        });
        positionCustomize();
    }

    let saveTimer = null;
    function saveSettings() {
        clearTimeout(saveTimer);
        saveTimer = setTimeout(() => post('saveSettings', state.settings), 400);
    }

    function setSetting(key, value) {
        state.settings[key] = value;
        applySettings();
        saveSettings();
    }

    function positionCustomize() {
        if (customize.classList.contains('hidden')) return;
        const pen = $('#pen').getBoundingClientRect();
        const w = customize.offsetWidth || 280;
        let left = pen.left;
        if (left + w > window.innerWidth - 10) left = window.innerWidth - w - 10;
        customize.style.left = Math.max(10, left) + 'px';
        customize.style.top = pen.bottom + 8 + 'px';
    }

    // build swatches once
    SWATCHES.forEach((c) => {
        const sw = el('button', 'swatch');
        sw.style.background = c;
        sw.dataset.color = c;
        sw.addEventListener('click', () => setSetting('accent', c));
        $('#swatches').appendChild(sw);
    });

    $('#c-size').addEventListener('input', (e) => setSetting('size', Number(e.target.value)));
    $('#c-gap').addEventListener('input', (e) => setSetting('gap', Number(e.target.value)));
    $('#c-slotop').addEventListener('input', (e) => setSetting('slotOpacity', Number(e.target.value)));
    $('#c-opacity').addEventListener('input', (e) => setSetting('opacity', Number(e.target.value)));
    $('#c-accent').addEventListener('input', (e) => setSetting('accent', e.target.value));
    $('#c-panel').addEventListener('input', (e) => setSetting('panel', e.target.value));
    $('#c-slot').addEventListener('input', (e) => setSetting('slot', e.target.value));
    $('#c-reset').addEventListener('click', () => {
        state.settings = { ...DEFAULTS };
        applySettings();
        saveSettings();
    });

    $('#pen').addEventListener('click', (e) => {
        e.stopPropagation();
        hideCtx();
        customize.classList.toggle('hidden');
        $('#pen').classList.toggle('active', !customize.classList.contains('hidden'));
        positionCustomize();
    });

    function hideCustomize() {
        customize.classList.add('hidden');
        $('#pen').classList.remove('active');
    }

    // ------------------------------------------------------------ rendering
    function render(force) {
        const json = JSON.stringify(state.items);
        if (!force && json === state.lastJSON) return;
        state.lastJSON = json;

        const bySlot = {};
        state.items.forEach((it) => { bySlot[it.slot] = it; });

        const scroll = grid.scrollTop;
        grid.textContent = '';
        let total = 0;

        for (let i = 1; i <= state.slots; i++) {
            const it = bySlot[i];
            const slot = el('div', 'slot' + (it ? ' has-item' : '') + (i <= 6 ? ' hot' : ''));
            slot.dataset.slot = i;
            if (i <= 6) slot.appendChild(el('div', 'key', String(i)));
            if (it) {
                slot.appendChild(iconNode(it));
                slot.appendChild(el('div', 'amt', fmtAmt(it.amount) + '×'));
                slot.appendChild(el('div', 'name', it.label || it.name));
                total += (Number(it.weight) || 0) * (Number(it.amount) || 0);
            }
            grid.appendChild(slot);
        }
        grid.scrollTop = scroll;

        const unlimited = !(state.maxWeight > 0);   // maxWeight 0 = no weight limit: no bar, just the weight carried
        const pct = unlimited ? 0 : Math.min(100, (total / state.maxWeight) * 100);
        const fill = $('#w-fill');
        fill.style.width = pct + '%';
        fill.classList.toggle('heavy', pct > 90);
        $('#w-text').textContent = unlimited ? `${kg(total)} / ∞` : `${kg(total)} / ${kg(state.maxWeight)}`;
    }

    function renderGround() {
        const panel = $('#ground');
        if (!state.ground.length) {
            panel.classList.add('hidden');
            groundGrid.textContent = '';
            return;
        }
        panel.classList.remove('hidden');
        groundGrid.textContent = '';
        const cols = state.groundColumns;
        document.documentElement.style.setProperty('--gcols', cols);
        const cells = Math.max(state.groundSlots, Math.ceil(state.ground.length / cols) * cols);
        for (let i = 0; i < cells; i++) {
            const it = state.ground[i];
            const slot = el('div', 'slot' + (it ? ' has-item' : ''));
            if (it) {
                slot.dataset.gid = it.id;
                slot.appendChild(iconNode(it));
                slot.appendChild(el('div', 'amt', fmtAmt(it.amount) + '×'));
                slot.appendChild(el('div', 'name', it.label || it.name));
            }
            groundGrid.appendChild(slot);
        }
    }

    function setGround(list) {
        if (state.drag && state.drag.active) {
            state.pendingGround = list;
            return;
        }
        state.ground = Array.isArray(list) ? list : [];
        renderGround();
    }

    // side panel (e.g. the jewelry pouch): one typed slot per entry, items sit in them by slot number
    function panelItem(slotNum) {
        return state.panel && state.panel.items ? state.panel.items.find((it) => Number(it.slot) === slotNum) : null;
    }

    function slotAccepts(slotNum, item) {
        const def = state.panel && state.panel.slots[slotNum - 1];
        if (!def || !item) return false;
        return !Array.isArray(def.accepts) || def.accepts.includes(item.name);
    }

    function renderPanel() {
        const panel = $('#pouch');
        pouchGrid.textContent = '';
        if (!state.panel) {
            panel.classList.add('hidden');
            return;
        }
        panel.classList.remove('hidden');
        $('#pouch-title').textContent = state.panel.title || 'Stash';
        $('#pouch-hint').textContent = state.panel.hint || '';
        document.documentElement.style.setProperty('--pcols', Math.min(8, state.panel.slots.length));
        state.panel.slots.forEach((def, idx) => {
            const n = idx + 1;
            const it = panelItem(n);
            const slot = el('div', 'slot' + (it ? ' has-item' : ''));
            slot.dataset.pslot = n;
            if (it) {
                slot.appendChild(iconNode(it));
                slot.appendChild(el('div', 'name', it.label || it.name));
            }
            pouchGrid.appendChild(slot);
        });
    }

    function setPanel(p) {
        if (state.drag && state.drag.active) {
            state.pendingPanel = { p };
            return;
        }
        state.panel = p && Array.isArray(p.slots) && p.slots.length ? p : null;
        if (state.panel && !Array.isArray(state.panel.items)) {
            state.panel.items = Object.values(state.panel.items || {});   // an empty Lua table can arrive as {}
        }
        renderPanel();
    }

    function groundItem(id) {
        return state.ground.find((g) => g.id === id);
    }

    function setItems(items, force) {
        if (state.drag && state.drag.active) {
            state.pending = { items, force };
            return;
        }
        state.items = Array.isArray(items) ? items : [];
        render(force);
    }

    function itemAt(slotNum) {
        return state.items.find((it) => it.slot === slotNum);
    }

    // mirrors the server logic so drops feel instant
    function applyMove(items, from, to) {
        const a = items.find((i) => i.slot === from);
        if (!a || from === to) return items;
        const b = items.find((i) => i.slot === to);
        if (!b) {
            a.slot = to;
        } else if (b.name === a.name && !a.unique) {
            b.amount += a.amount;
            items.splice(items.indexOf(a), 1);
        } else {
            a.slot = to;
            b.slot = from;
        }
        return items;
    }

    // ------------------------------------------------------------ tooltip
    function showTooltip(item, x, y) {
        tooltip.textContent = '';
        tooltip.appendChild(el('b', null, item.label || item.name));
        if (item.description) tooltip.appendChild(el('div', null, item.description));
        const w = Number(item.weight) || 0;
        const line = el('div');
        line.appendChild(document.createTextNode('Weight: '));
        line.appendChild(el('span', 'accent', kg(w)));
        if (item.amount > 1) line.appendChild(document.createTextNode(` each · ${kg(w * item.amount)} total`));
        tooltip.appendChild(line);
        if (item.amount >= 10000) tooltip.appendChild(el('div', null, `Amount: ${Number(item.amount).toLocaleString('en-GB')}`));
        const use = el('div');
        use.appendChild(document.createTextNode('Usable: '));
        use.appendChild(el('span', item.useable ? 'accent' : 'muted', item.useable ? 'Yes' : 'No'));
        tooltip.appendChild(use);
        if (hasInfo(item.info)) {
            Object.keys(item.info).slice(0, 6).forEach((k) => {
                const v = item.info[k];
                if (typeof v === 'object') return;
                tooltip.appendChild(el('div', null, `${k}: ${v}`));
            });
        }
        tooltip.classList.remove('hidden');
        moveTooltip(x, y);
    }

    function moveTooltip(x, y) {
        const w = tooltip.offsetWidth, h = tooltip.offsetHeight;
        let left = x + 16, top = y + 16;
        if (left + w > window.innerWidth - 8) left = x - w - 12;
        if (top + h > window.innerHeight - 8) top = y - h - 12;
        tooltip.style.left = Math.max(8, left) + 'px';
        tooltip.style.top = Math.max(8, top) + 'px';
    }

    function hideTooltip() { tooltip.classList.add('hidden'); }

    grid.addEventListener('mousemove', (e) => {
        if (state.drag || !ctx.classList.contains('hidden')) return;
        const slot = e.target.closest('.slot.has-item');
        if (!slot) return hideTooltip();
        const item = itemAt(Number(slot.dataset.slot));
        if (!item) return hideTooltip();
        if (tooltip.classList.contains('hidden') || tooltip.dataset.slot !== slot.dataset.slot) {
            tooltip.dataset.slot = slot.dataset.slot;
            showTooltip(item, e.clientX, e.clientY);
        } else {
            moveTooltip(e.clientX, e.clientY);
        }
    });
    grid.addEventListener('mouseleave', hideTooltip);

    groundGrid.addEventListener('mousemove', (e) => {
        if (state.drag) return;
        const slot = e.target.closest('.slot.has-item');
        if (!slot) return hideTooltip();
        const item = groundItem(Number(slot.dataset.gid));
        if (!item) return hideTooltip();
        const key = 'g' + slot.dataset.gid;
        if (tooltip.classList.contains('hidden') || tooltip.dataset.slot !== key) {
            tooltip.dataset.slot = key;
            showTooltip(item, e.clientX, e.clientY);
        } else {
            moveTooltip(e.clientX, e.clientY);
        }
    });
    groundGrid.addEventListener('mouseleave', hideTooltip);
    groundGrid.addEventListener('contextmenu', (e) => e.preventDefault());

    pouchGrid.addEventListener('mousemove', (e) => {
        if (state.drag) return;
        const slot = e.target.closest('.slot.has-item');
        if (!slot) return hideTooltip();
        const item = panelItem(Number(slot.dataset.pslot));
        if (!item) return hideTooltip();
        const key = 'p' + slot.dataset.pslot;
        if (tooltip.classList.contains('hidden') || tooltip.dataset.slot !== key) {
            tooltip.dataset.slot = key;
            showTooltip(item, e.clientX, e.clientY);
        } else {
            moveTooltip(e.clientX, e.clientY);
        }
    });
    pouchGrid.addEventListener('mouseleave', hideTooltip);
    pouchGrid.addEventListener('contextmenu', (e) => {
        e.preventDefault();
        // right-click = quick take out of the panel
        const slot = e.target.closest('.slot.has-item');
        if (slot) post('panelMove', { from: 'panel', slot: Number(slot.dataset.pslot), to: 'inv' });
    });
    pouchGrid.addEventListener('dblclick', (e) => {
        const slot = e.target.closest('.slot.has-item');
        if (slot) post('panelMove', { from: 'panel', slot: Number(slot.dataset.pslot), to: 'inv' });
    });

    // ------------------------------------------------------------ ctrl + click quick move
    // Ctrl + left click sends the item to the "other side": inventory -> first free side-panel slot that accepts it
    // (e.g. the Front desk), side panel -> inventory, ground -> inventory.
    function quickMove(source, item) {
        hideTooltip();
        if (source === 'inv') {
            // no side panel open: Ctrl+click drops the whole stack on the floor (same as dragging it out)
            if (!state.panel) {
                post('drop', { slot: Number(item.slot), amount: item.amount });
                return;
            }
            for (let n = 1; n <= state.panel.slots.length; n++) {
                if (!panelItem(n) && slotAccepts(n, item)) {
                    post('panelMove', { from: 'inv', slot: Number(item.slot), to: 'panel', toSlot: n });
                    return;
                }
            }
        } else if (source === 'panel') {
            post('panelMove', { from: 'panel', slot: Number(item.slot), to: 'inv' });
        } else if (source === 'ground') {
            post('pickup', { id: item.id });
        }
    }

    // ------------------------------------------------------------ drag & drop
    grid.addEventListener('mousedown', (e) => {
        if (e.button !== 0) return;
        const slotEl = e.target.closest('.slot.has-item');
        if (!slotEl) return;
        hideCtx();
        const item = itemAt(Number(slotEl.dataset.slot));
        if (!item) return;
        if (e.ctrlKey) return quickMove('inv', item);
        state.drag = { item, slotEl, startX: e.clientX, startY: e.clientY, active: false };
    });

    groundGrid.addEventListener('mousedown', (e) => {
        if (e.button !== 0) return;
        const slotEl = e.target.closest('.slot.has-item');
        if (!slotEl) return;
        hideCtx();
        const item = groundItem(Number(slotEl.dataset.gid));
        if (!item) return;
        if (e.ctrlKey) return quickMove('ground', item);
        state.drag = { item, slotEl, source: 'ground', startX: e.clientX, startY: e.clientY, active: false };
    });

    pouchGrid.addEventListener('mousedown', (e) => {
        if (e.button !== 0) return;
        const slotEl = e.target.closest('.slot.has-item');
        if (!slotEl) return;
        hideCtx();
        const item = panelItem(Number(slotEl.dataset.pslot));
        if (!item) return;
        if (e.ctrlKey) return quickMove('panel', item);
        state.drag = { item, slotEl, source: 'panel', startX: e.clientX, startY: e.clientY, active: false };
    });

    window.addEventListener('mousemove', (e) => {
        const d = state.drag;
        if (!d) return;
        if (!d.active) {
            if (Math.hypot(e.clientX - d.startX, e.clientY - d.startY) < 5) return;
            d.active = true;
            hideTooltip();
            d.slotEl.classList.add('dragging');
            ghost.textContent = '';
            const icon = iconNode(d.item);
            icon.style.cssText = 'position:static;display:grid;place-items:center;width:100%;height:100%;';
            ghost.appendChild(icon);
            ghost.appendChild(el('div', 'amt', fmtAmt(d.item.amount) + '×'));
            ghost.classList.remove('hidden');
        }
        ghost.style.left = e.clientX + 'px';
        ghost.style.top = e.clientY + 'px';

        const over = document.elementFromPoint(e.clientX, e.clientY);
        document.querySelectorAll('.slot.over, .slot.bad').forEach((s) => s.classList.remove('over', 'bad'));
        if (d.source === 'ground') {
            const target = over && over.closest ? over.closest('#grid .slot') : null;
            if (target) target.classList.add('over');
        } else {
            // inventory item -> inventory slot or panel slot; panel item -> inventory slot or another panel slot
            const target = over && over.closest ? over.closest('#grid .slot') : null;
            if (target && target !== d.slotEl && d.source !== 'panel') target.classList.add('over');
            if (target && d.source === 'panel') target.classList.add('over');
            const pt = over && over.closest ? over.closest('#pouch-grid .slot') : null;
            if (pt && pt !== d.slotEl) pt.classList.add(slotAccepts(Number(pt.dataset.pslot), d.item) ? 'over' : 'bad');
        }
    });

    window.addEventListener('mouseup', (e) => {
        const d = state.drag;
        if (!d) return;
        state.drag = null;
        ghost.classList.add('hidden');
        document.querySelectorAll('.slot.over, .slot.bad, .slot.dragging').forEach((s) => s.classList.remove('over', 'bad', 'dragging'));

        if (d.active) {
            const under = document.elementFromPoint(e.clientX, e.clientY);
            const slotEl = under && under.closest ? under.closest('#grid .slot') : null;
            const onPanel = under && under.closest ? under.closest('#panel') : null;
            const onGround = under && under.closest ? under.closest('#ground') : null;
            const pouchSlot = under && under.closest ? under.closest('#pouch-grid .slot') : null;
            const onPouch = under && under.closest ? under.closest('#pouch') : null;
            const inUi = under && under.closest ? under.closest('#customize, #ctx, #amount') : null;

            if (d.source === 'panel') {
                // pouch -> inventory (any slot or anywhere on the inventory panel) = take out; pouch -> pouch slot = move / swap
                if (slotEl || onPanel) post('panelMove', { from: 'panel', slot: Number(d.item.slot), to: 'inv' });
                else if (pouchSlot && pouchSlot !== d.slotEl) {
                    post('panelMove', { from: 'panel', slot: Number(d.item.slot), to: 'panel', toSlot: Number(pouchSlot.dataset.pslot) });
                }
            } else if (pouchSlot && d.source !== 'ground') {
                // inventory -> pouch slot (the server checks the slot kind)
                post('panelMove', { from: 'inv', slot: d.item.slot, to: 'panel', toSlot: Number(pouchSlot.dataset.pslot) });
            } else if (onPouch && d.source !== 'ground') {
                // dropped on the pouch panel but not on a slot: do nothing (never drops it on the floor)
            } else if (d.source === 'ground') {
                // ground -> inventory = pick up
                if (slotEl) post('pickup', { id: d.item.id, slot: Number(slotEl.dataset.slot) });
                else if (onPanel) post('pickup', { id: d.item.id });
            } else if (slotEl) {
                const from = d.item.slot, to = Number(slotEl.dataset.slot);
                if (from !== to) {
                    state.items = applyMove(JSON.parse(JSON.stringify(state.items)), from, to);
                    render(true);
                    post('move', { from, to });
                }
            } else if (onGround || (!onPanel && !inUi)) {
                // released on the ground panel or outside everything -> drop on the floor
                post('drop', { slot: d.item.slot, amount: d.item.amount });
            }
        }

        if (state.pending) {
            const p = state.pending;
            state.pending = null;
            setItems(p.items, p.force);
        }
        if (state.pendingGround) {
            const g = state.pendingGround;
            state.pendingGround = null;
            setGround(g);
        }
        if (state.pendingPanel) {
            const p = state.pendingPanel.p;
            state.pendingPanel = null;
            setPanel(p);
        }
    });

    // ------------------------------------------------------------ context menu
    function hideCtx() {
        ctx.classList.add('hidden');
        state.ctxItem = null;
    }

    grid.addEventListener('contextmenu', (e) => {
        e.preventDefault();
        if (state.drag && state.drag.active) return;
        const slotEl = e.target.closest('.slot.has-item');
        if (!slotEl) return hideCtx();
        const item = itemAt(Number(slotEl.dataset.slot));
        if (!item) return hideCtx();

        hideTooltip();
        hideCustomize();
        state.ctxItem = item;
        $('#ctx-title').textContent = item.label || item.name;
        $('#ctx-use').disabled = !item.useable;
        $('#ctx-use').title = item.useable ? '' : 'This item can\'t be used';
        $('#ctx-split').disabled = !!item.unique || item.amount < 2;
        ctx.classList.remove('hidden');

        const w = ctx.offsetWidth, h = ctx.offsetHeight;
        ctx.style.left = Math.min(e.clientX, window.innerWidth - w - 8) + 'px';
        ctx.style.top = Math.min(e.clientY, window.innerHeight - h - 8) + 'px';
    });

    document.addEventListener('mousedown', (e) => {
        if (!ctx.classList.contains('hidden') && !e.target.closest('#ctx')) hideCtx();
        if (!customize.classList.contains('hidden') && !e.target.closest('#customize') && !e.target.closest('#pen')) hideCustomize();
    });

    $('#ctx-use').addEventListener('click', () => {
        const item = state.ctxItem;
        hideCtx();
        if (!item) return;
        post('use', { slot: item.slot });
        if (item.shouldClose !== false) post('close');
    });

    $('#ctx-give').addEventListener('click', async () => {
        const item = state.ctxItem;
        hideCtx();
        if (!item) return;
        const res = await post('nearby');
        if (!res.ok) return;
        if (item.amount > 1) openAmount('give', item);
        else post('give', { slot: item.slot, amount: 1 });
    });

    $('#ctx-split').addEventListener('click', () => {
        const item = state.ctxItem;
        hideCtx();
        if (item && !item.unique && item.amount > 1) openAmount('split', item);
    });

    // ------------------------------------------------------------ amount modal
    const range = $('#am-range');
    const num = $('#am-num');

    function clampAmount(v) {
        const c = state.amountCtx;
        v = Math.round(Number(v));
        if (!Number.isFinite(v)) v = c.min;
        return Math.min(c.max, Math.max(c.min, v));
    }

    function setAmount(v) {
        v = clampAmount(v);
        range.value = v;
        num.value = v;
    }

    function openAmount(mode, item) {
        const split = mode === 'split';
        const min = 1;
        const max = split ? item.amount - 1 : item.amount;
        state.amountCtx = { mode, item, min, max };

        $('#am-title').textContent = (split ? 'Split ' : 'Give ') + (item.label || item.name);
        $('#am-sub').textContent = split
            ? `You have ${item.amount}. Choose how many go into a new stack.`
            : `You have ${item.amount}. Choose how many to give to the nearest player.`;
        $('#am-ok').textContent = split ? 'Split' : 'Give';
        range.min = num.min = min;
        range.max = num.max = max;
        setAmount(split ? Math.floor(item.amount / 2) : 1);
        amountModal.classList.remove('hidden');
        num.focus();
        num.select();
    }

    function closeAmount() {
        amountModal.classList.add('hidden');
        state.amountCtx = null;
    }

    range.addEventListener('input', () => setAmount(range.value));
    num.addEventListener('input', () => {
        if (num.value === '') return;
        range.value = clampAmount(num.value);
    });
    num.addEventListener('blur', () => setAmount(num.value));
    num.addEventListener('keydown', (e) => { if (e.key === 'Enter') confirmAmount(); });

    document.querySelectorAll('.chips button').forEach((b) => {
        b.addEventListener('click', () => {
            const c = state.amountCtx;
            if (!c) return;
            const q = b.dataset.q;
            setAmount(q === 'min' ? c.min : q === 'max' ? c.max : Math.max(c.min, Math.floor(c.max / 2)));
        });
    });

    function confirmAmount() {
        const c = state.amountCtx;
        if (!c) return;
        const amount = clampAmount(num.value);
        closeAmount();
        post(c.mode, { slot: c.item.slot, amount });
    }

    $('#am-ok').addEventListener('click', confirmAmount);
    $('#am-cancel').addEventListener('click', closeAmount);
    amountModal.addEventListener('mousedown', (e) => { if (e.target === amountModal) closeAmount(); });

    // ------------------------------------------------------------ open / close
    $('#close').addEventListener('click', () => post('close'));

    // TAB closes it again (the game keybind can't fire while the UI has focus)
    document.addEventListener('keydown', (e) => {
        if (e.key !== 'Tab') return;
        e.preventDefault();
        if (e.repeat || Date.now() - state.openedAt < 300) return;
        if (!amountModal.classList.contains('hidden')) return;
        post('close');
    });

    document.addEventListener('keydown', (e) => {
        if (e.key !== 'Escape') return;
        if (!amountModal.classList.contains('hidden')) return closeAmount();
        if (!ctx.classList.contains('hidden')) return hideCtx();
        if (!customize.classList.contains('hidden')) return hideCustomize();
        post('close');
    });

    function resetTransient() {
        hideCtx();
        hideCustomize();
        hideTooltip();
        closeAmount();
        ghost.classList.add('hidden');
        state.drag = null;
        state.pending = null;
        state.pendingGround = null;
        state.pendingPanel = null;
        state.ground = [];
        renderGround();
        state.panel = null;
        renderPanel();
    }

    window.addEventListener('message', (e) => {
        const d = e.data || {};
        switch (d.action) {
            case 'init':
                if (d.imagePath) state.imagePath = String(d.imagePath);
                state.loggedIn = true;
                state.slots = Number(d.slots) || 41;
                state.maxWeight = Number.isFinite(Number(d.maxWeight)) ? Number(d.maxWeight) : 120000;   // 0 = no weight limit
                state.settings = sanitize(d.settings);
                applySettings();
                state.items = Array.isArray(d.items) ? d.items : [];
                render(true);
                        break;
            case 'open':
                if (d.imagePath) state.imagePath = String(d.imagePath);
                state.groundSlots = Math.max(1, Number(d.groundSlots) || 30);
                state.groundColumns = Math.min(8, Math.max(1, Number(d.groundColumns) || 5));
                resetTransient();
                state.openedAt = Date.now();
                state.loggedIn = true;
                state.slots = Number(d.slots) || 41;
                state.maxWeight = Number.isFinite(Number(d.maxWeight)) ? Number(d.maxWeight) : 120000;   // 0 = no weight limit
                state.settings = sanitize(d.settings);
                applySettings();
                $('#app').classList.remove('hidden');
                state.items = Array.isArray(d.items) ? d.items : [];
                render(true);
                if (d.panel) setPanel(d.panel);
                        break;
            case 'panel':
                setPanel(d.panel);
                break;
            case 'items':
                setItems(d.items, !!d.force);
                break;
            case 'ground':
                setGround(d.drops);
                break;
            case 'close':
                resetTransient();
                $('#app').classList.add('hidden');
                        break;
        }
    });

    applySettings();
})();

(() => {
    'use strict';

    const $ = (s) => document.querySelector(s);
    const RES = typeof GetParentResourceName === 'function' ? GetParentResourceName() : 'kv-hud';

    function post(name, data) {
        return fetch(`https://${RES}/${name}`, {
            method: 'POST',
            headers: { 'Content-Type': 'application/json; charset=UTF-8' },
            body: JSON.stringify(data || {}),
        }).then((r) => r.json()).catch(() => ({}));
    }

    const HEX = /^#[0-9a-f]{6}$/i;
    const KEYS = ['health', 'armor', 'hunger', 'thirst', 'voice'];
    const LABELS = { health: 'Health', armor: 'Shield', hunger: 'Food', thirst: 'Water', voice: 'Voice' };

    const BUILTIN = {
        x: 50, y: 94, scale: 100, gap: 10, opacity: 100,
        style: 'square', direction: 'row', showValues: true, autoHideArmor: true,
        show: { health: true, armor: true, hunger: true, thirst: true, voice: true },
        colors: { health: '#ff4d5e', armor: '#4da3ff', hunger: '#ffb84d', thirst: '#38d6ff', voice: '#f2f4f8' },
        showSpeedo: true, showCompass: true, showStreet: true, speedUnit: 'mph', speedoColor: '#4da3ff', speedoY: 78, speedoScale: 100, compassScale: 100,
        mapMode: 'vehicle', mapShape: 'square',
        mapRing: true, mapRingColor: '#4da3ff', mapMaskColor: '#0b0d12', mapMaskOpacity: 100,
        mapNudgeX: 0, mapNudgeY: 0, mapNudgeSize: 0,
    };

    const ICONS = {
        health: '<svg viewBox="0 0 24 24"><path d="M20.8 4.6a5.5 5.5 0 0 0-7.8 0L12 5.7l-1-1.1a5.5 5.5 0 0 0-7.8 7.8l1 1.1L12 21l7.8-7.5 1-1.1a5.5 5.5 0 0 0 0-7.8z"/></svg>',
        armor: '<svg viewBox="0 0 24 24"><path d="M12 22s8-4 8-10V5l-8-3-8 3v7c0 6 8 10 8 10z"/></svg>',
        hunger: '<svg viewBox="0 0 24 24"><path d="M4 3v7a3 3 0 0 0 3 3v8"/><path d="M7 3v7"/><path d="M10 3v7a3 3 0 0 1-3 3"/><path d="M18 3c-2 1.5-3 4-3 7v3h3v8"/></svg>',
        thirst: '<svg viewBox="0 0 24 24"><path d="M12 2.7s6 6.3 6 10.8a6 6 0 0 1-12 0c0-4.5 6-10.8 6-10.8z"/></svg>',
        voice: '<svg viewBox="0 0 24 24"><rect x="9" y="2" width="6" height="12" rx="3"/><path d="M5 11a7 7 0 0 0 14 0M12 18v4"/></svg>',
    };

    // ------------------------------------------------------------ editor schema
    const SECTIONS = [
        { title: 'Layout', controls: [
            { k: 'style', t: 'select', label: 'Style', opts: [['square', 'Squares'], ['ring', 'Rings'], ['bar', 'Bars']] },
            { k: 'direction', t: 'select', label: 'Direction', opts: [['row', 'Horizontal'], ['column', 'Vertical']] },
            { k: 'scale', t: 'range', label: 'Vitals size', min: 60, max: 160, unit: '%' },
            { k: 'gap', t: 'range', label: 'Spacing', min: 0, max: 30, unit: 'px' },
            { k: 'opacity', t: 'range', label: 'Opacity', min: 20, max: 100, unit: '%' },
            { k: 'showValues', t: 'toggle', label: 'Show numbers' },
        ] },
        { title: 'Show', controls: [
            ...KEYS.map((k) => ({ k: `show.${k}`, t: 'toggle', label: LABELS[k] })),
            { k: 'autoHideArmor', t: 'toggle', label: 'Hide shield when empty' },
        ] },
        { title: 'Speedometer & compass', controls: [
            { k: 'showSpeedo', t: 'toggle', label: 'Speedometer' },
            { k: 'showCompass', t: 'toggle', label: 'Compass' },
            { k: 'showStreet', t: 'toggle', label: 'Street names' },
            { k: 'speedUnit', t: 'select', label: 'Speed unit', opts: [['mph', 'MPH'], ['kmh', 'KM/H']] },
            { k: 'speedoColor', t: 'color', label: 'Speedometer colour' },
            { k: 'speedoScale', t: 'range', label: 'Speedometer size', min: 60, max: 160, unit: '%' },
            { k: 'compassScale', t: 'range', label: 'Compass size', min: 60, max: 160, unit: '%' },
            { k: 'speedoY', t: 'range', label: 'Speedometer height', min: 40, max: 95, unit: '%' },
        ] },
        { title: 'Colours', controls: KEYS.map((k) => ({ k: `colors.${k}`, t: 'color', label: LABELS[k] })) },
        { title: 'Minimap', controls: [
            { k: 'mapMode', t: 'select', label: 'Show map', opts: [['always', 'Always'], ['vehicle', 'Only in vehicles'], ['off', 'Hidden']] },
            { k: 'mapShape', t: 'select', label: 'Shape', opts: [['square', 'Square'], ['rounded', 'Rounded'], ['circle', 'Circle']] },
            { k: 'mapRing', t: 'toggle', label: 'Border' },
            { k: 'mapRingColor', t: 'color', label: 'Border colour' },
            { k: 'mapMaskColor', t: 'color', label: 'Corner colour' },
            { k: 'mapMaskOpacity', t: 'range', label: 'Corner opacity', min: 0, max: 100, unit: '%' },
        ] },
        { title: 'Map alignment', note: 'Only needed if the circle / rounded edge is not lined up with your map.', controls: [
            { k: 'mapNudgeX', t: 'range', label: 'Move left / right', min: -60, max: 60, unit: 'px' },
            { k: 'mapNudgeY', t: 'range', label: 'Move up / down', min: -60, max: 60, unit: 'px' },
            { k: 'mapNudgeSize', t: 'range', label: 'Grow / shrink', min: -60, max: 60, unit: 'px' },
        ] },
    ];
    const ALL = SECTIONS.flatMap((s) => s.controls);

    const getPath = (o, path) => path.split('.').reduce((a, k) => (a == null ? undefined : a[k]), o);
    function setPath(o, path, v) {
        const parts = path.split('.');
        const last = parts.pop();
        parts.reduce((a, k) => a[k], o)[last] = v;
    }

    const clamp = (v, lo, hi) => Math.min(hi, Math.max(lo, v));

    function sanitize(raw, base) {
        const out = JSON.parse(JSON.stringify(base));
        if (!raw || typeof raw !== 'object') return out;
        ALL.forEach((c) => {
            const v = getPath(raw, c.k);
            if (v === undefined || v === null) return;
            if (c.t === 'range' && Number.isFinite(Number(v))) setPath(out, c.k, clamp(Math.round(Number(v)), c.min, c.max));
            else if (c.t === 'toggle' && typeof v === 'boolean') setPath(out, c.k, v);
            else if (c.t === 'color' && typeof v === 'string' && HEX.test(v)) setPath(out, c.k, v.toLowerCase());
            else if (c.t === 'select' && c.opts.some((o) => o[0] === v)) setPath(out, c.k, v);
        });
        ['x', 'y'].forEach((k) => {
            if (Number.isFinite(Number(raw[k]))) out[k] = clamp(Number(raw[k]), 0, 100);
        });
        return out;
    }

    // ------------------------------------------------------------ state
    const state = {
        defaults: sanitize(null, BUILTIN),
        settings: sanitize(null, BUILTIN),
        vals: { health: 100, armor: 0, hunger: 100, thirst: 100, voice: 50, voiceLabel: 'Normal', talking: false },
        visible: false,
        drive: { inVeh: false, speed: 0, belt: false, heading: 0, street: '', cross: '', zone: '' },
        editing: false,
        map: null,
    };

    const hud = $('#hud');
    const editor = $('#editor');
    const mapmask = $('#mapmask');
    const mapshape = $('#mapshape');
    let nodes = {};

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

    // ------------------------------------------------------------ HUD
    function positionHud() {
        const s = state.settings;
        hud.style.left = s.x + '%';
        hud.style.top = s.y + '%';
        hud.style.transform = `translate(-50%, -50%) scale(${s.scale / 100})`;
        hud.style.opacity = s.opacity / 100;
        hud.style.gap = s.gap + 'px';
        positionDrive();
    }

    function makeStat(k) {
        const s = state.settings;
        const ring = s.style === 'ring';
        const node = el('div', `stat ${s.style === 'square' ? 'square' : ring ? 'ring' : 'bar'} ${k}`);
        node.style.setProperty('--c', s.colors[k]);

        if (s.style === 'square') {
            const box = el('div', 'sq');
            box.appendChild(el('div', 'sqfill'));
            const ic = el('div', 'ic');
            ic.innerHTML = ICONS[k];
            box.appendChild(ic);
            node.appendChild(box);
            if (s.showValues) node.appendChild(el('div', 'val'));
        } else if (ring) {
            const g = el('div', 'gauge');
            g.innerHTML = '<svg class="ringsvg" viewBox="0 0 44 44"><circle class="rtrack" cx="22" cy="22" r="19"/><circle class="rprog" cx="22" cy="22" r="19"/></svg>';
            const ic = el('div', 'ic');
            ic.innerHTML = ICONS[k];
            g.appendChild(ic);
            node.appendChild(g);
            if (s.showValues) node.appendChild(el('div', 'val'));
        } else {
            const ic = el('div', 'ic');
            ic.innerHTML = ICONS[k];
            const track = el('div', 'btrack');
            track.appendChild(el('div', 'bfill'));
            node.append(ic, track);
            if (s.showValues) node.appendChild(el('div', 'val'));
        }
        return node;
    }

    function buildHud() {
        const s = state.settings;
        hud.className = `${s.direction}${state.editing ? ' editing' : ''}${hud.classList.contains('hidden') ? ' hidden' : ''}`;
        hud.textContent = '';
        nodes = {};
        KEYS.forEach((k) => {
            if (!s.show[k]) return;
            nodes[k] = makeStat(k);
            hud.appendChild(nodes[k]);
        });
        positionHud();
        applyValues();
        updateVisibility();
    }

    function applyValues() {
        const s = state.settings, v = state.vals;
        KEYS.forEach((k) => {
            const n = nodes[k];
            if (!n) return;
            const pct = clamp(Number(v[k]) || 0, 0, 100);
            n.style.setProperty('--p', (pct / 100).toFixed(3));
            const val = n.querySelector('.val');
            if (val) val.textContent = k === 'voice' ? (v.voiceLabel || '') : String(Math.round(pct));
            n.classList.toggle('talking', k === 'voice' && !!v.talking);
            n.classList.toggle('low', k === 'health' && pct > 0 && pct <= 20);
            n.style.display = (k === 'armor' && s.autoHideArmor && pct <= 0 && !state.editing) ? 'none' : '';
        });
    }

    function updateVisibility() {
        hud.classList.toggle('hidden', !(state.visible || state.editing));
        applyDrive();
        updateMask();
    }

    // ------------------------------------------------------------ minimap mask
    function updateMask() {
        const s = state.settings, m = state.map;
        const on = (state.visible || state.editing) && m && m.show && s.mapShape !== 'square';
        mapmask.classList.toggle('hidden', !on);
        if (!on) return;

        const W = window.innerWidth, H = window.innerHeight, ns = s.mapNudgeSize;
        const w = m.rect.w * W + ns, h = m.rect.h * H + ns;
        mapmask.style.left = (m.rect.x * W + s.mapNudgeX - ns / 2) + 'px';
        mapmask.style.top = (m.rect.y * H + s.mapNudgeY - ns / 2) + 'px';
        mapmask.style.width = w + 'px';
        mapmask.style.height = h + 'px';

        if (s.mapShape === 'circle') {
            const d = Math.min(w, h);
            mapshape.style.width = mapshape.style.height = d + 'px';
            mapshape.style.borderRadius = '50%';
        } else {
            mapshape.style.width = w + 'px';
            mapshape.style.height = h + 'px';
            mapshape.style.borderRadius = '18px';
        }
        const [r, g, b] = hexToRgb(s.mapMaskColor);
        mapshape.style.boxShadow = `0 0 0 200vmax rgba(${r}, ${g}, ${b}, ${s.mapMaskOpacity / 100})`;
        mapshape.style.border = s.mapRing ? `2px solid ${s.mapRingColor}` : 'none';
    }

    window.addEventListener('resize', () => { updateMask(); });

    // ------------------------------------------------------------ speedometer + compass
    const compass = $('#compass'), cstrip = $('#cstrip'), chead = $('#chead'), cstreet = $('#cstreet');
    const speedo = $('#speedo'), sbelt = $('#sbelt'), sval = $('#sval'), sunit = $('#sunit');
    const PX = 4, VIEW = 340;   // px per degree, compass width
    const CARD = ['N', 'NE', 'E', 'SE', 'S', 'SW', 'W', 'NW'];
    let cH = 0, tH = 0, cDrawn = -1;

    // three copies of 0-360 so the strip can scroll past north without a jump
    (function buildCompass() {
        let h = '';
        for (let d = 0; d <= 1080; d += 5) {
            const cls = d % 45 === 0 ? 't major' : d % 15 === 0 ? 't mid' : 't';
            h += `<div class="${cls}" style="left:${d * PX}px"></div>`;
            if (d % 45 === 0) {
                const name = CARD[(d % 360) / 45];
                h += `<div class="cl${name.length === 1 ? ' card' : ''}${name === 'N' ? ' north' : ''}" style="left:${d * PX}px">${name}</div>`;
            }
        }
        cstrip.innerHTML = h;
    })();

    function positionDrive() {
        const s = state.settings;
        speedo.style.left = '50%';
        speedo.style.top = s.speedoY + '%';
        speedo.style.transform = `translate(-50%, -50%) scale(${s.speedoScale / 100})`;
        speedo.style.opacity = s.opacity / 100;
        compass.style.transform = `translateX(-50%) scale(${s.compassScale / 100})`;
        compass.style.opacity = s.opacity / 100;
    }

    function applyDrive() {
        const s = state.settings, d = state.drive;
        const show = state.visible || state.editing;
        compass.classList.toggle('hidden', !(show && s.showCompass));
        speedo.classList.toggle('hidden', !(show && s.showSpeedo && (d.inVeh || state.editing)));

        // street + area under the compass (demo text in the editor if nothing is known yet)
        const demo = state.editing && !d.street && !d.zone;
        const street = demo ? 'Vinewood Boulevard' : d.street;
        const cross = demo ? '' : d.cross;
        const zone = demo ? 'Downtown Vinewood' : d.zone;
        const sname = street + (street && cross ? ' / ' + cross : '');
        cstreet.firstChild.textContent = sname;
        cstreet.lastChild.textContent = zone;
        cstreet.classList.toggle('hidden', !(s.showStreet && (sname || zone)));

        const kmh = s.speedUnit === 'kmh';
        const ms = d.inVeh ? d.speed : 24;                    // demo value in the editor
        const shown = ms * (kmh ? 3.6 : 2.236936);
        sval.textContent = String(Math.round(shown));
        sunit.textContent = kmh ? 'KM/H' : 'MPH';
        speedo.style.setProperty('--c', s.speedoColor);
        sbelt.classList.toggle('on', !!(d.inVeh && d.belt));
    }

    // smooth compass: ease towards the target heading along the shortest way round
    function compassFrame() {
        if (!compass.classList.contains('hidden')) {
            const diff = ((tH - cH + 540) % 360) - 180;
            cH = Math.abs(diff) > 0.02 ? (cH + diff * 0.4 + 360) % 360 : tH;
            if (cH !== cDrawn) {
                cDrawn = cH;
                cstrip.style.transform = `translateX(${VIEW / 2 - (360 + cH) * PX}px)`;
                const deg = Math.round(cH) % 360;
                chead.firstChild.textContent = CARD[Math.round(cH / 45) % 8];
                chead.lastChild.textContent = String(deg).padStart(3, '0') + '\u00b0';
            }
        }
        requestAnimationFrame(compassFrame);
    }
    requestAnimationFrame(compassFrame);


    // ------------------------------------------------------------ seatbelt sounds (generated, no audio files)
    let actx = null;
    function audio() {
        if (!actx) {
            const C = window.AudioContext || window.webkitAudioContext;
            if (!C) return null;
            actx = new C();
        }
        if (actx.state === 'suspended') actx.resume();
        return actx;
    }

    function clickSound(c, t, vol, freq, dur) {            // short burst of filtered noise = a mechanical click
        const len = Math.max(1, Math.floor(c.sampleRate * dur));
        const buf = c.createBuffer(1, len, c.sampleRate);
        const data = buf.getChannelData(0);
        for (let i = 0; i < len; i++) data[i] = (Math.random() * 2 - 1) * Math.pow(1 - i / len, 3);
        const src = c.createBufferSource();
        src.buffer = buf;
        const f = c.createBiquadFilter();
        f.type = 'bandpass';
        f.frequency.value = freq;
        f.Q.value = 1.1;
        const g = c.createGain();
        g.gain.value = vol;
        src.connect(f); f.connect(g); g.connect(c.destination);
        src.start(t);
    }

    function tone(c, t, freq, dur, vol, type) {
        const o = c.createOscillator();
        const g = c.createGain();
        o.type = type || 'sine';
        o.frequency.value = freq;
        g.gain.setValueAtTime(0.0001, t);
        g.gain.linearRampToValueAtTime(vol, t + 0.012);
        g.gain.exponentialRampToValueAtTime(0.0001, t + dur);
        o.connect(g); g.connect(c.destination);
        o.start(t);
        o.stop(t + dur + 0.05);
    }

    function playSound(name, volume) {
        const c = audio();
        if (!c) return;
        const v = clamp(Number(volume) || 0.5, 0, 1);
        const t = c.currentTime + 0.01;
        if (name === 'clip') {                              // buckle: "click-clack"
            clickSound(c, t, v * 1.3, 2600, 0.035);
            clickSound(c, t + 0.1, v * 1.6, 1500, 0.06);
            tone(c, t + 0.1, 170, 0.08, v * 0.45, 'triangle');
        } else if (name === 'warn') {                       // warning chime: ding-ding
            tone(c, t, 1046, 0.17, v * 0.5, 'sine');
            tone(c, t + 0.22, 1046, 0.17, v * 0.5, 'sine');
        }
    }

    // ------------------------------------------------------------ saving
    let saveTimer = null;
    function saveNow() {
        clearTimeout(saveTimer);
        post('save', state.settings);
    }
    function saveSoon() {
        clearTimeout(saveTimer);
        saveTimer = setTimeout(saveNow, 400);
    }

    function changed(rebuild) {
        if (rebuild) buildHud(); else { positionHud(); updateMask(); }
        saveSoon();
    }

    // ------------------------------------------------------------ editor
    const controlEls = [];

    function buildEditor() {
        const root = $('#sections');
        root.textContent = '';
        controlEls.length = 0;

        SECTIONS.forEach((sec) => {
            root.appendChild(el('div', 'sec-title', sec.title));
            if (sec.note) root.appendChild(el('div', 'sec-note', sec.note));

            sec.controls.forEach((c) => {
                const row = el('label', `ctl ${c.t}`);
                row.appendChild(el('span', null, c.label));
                let input, out;

                if (c.t === 'select') {
                    input = el('select');
                    c.opts.forEach(([v, l]) => {
                        const o = el('option', null, l);
                        o.value = v;
                        input.appendChild(o);
                    });
                } else if (c.t === 'range') {
                    out = el('output');
                    row.appendChild(out);
                    input = el('input');
                    input.type = 'range';
                    input.min = c.min;
                    input.max = c.max;
                    input.step = 1;
                } else if (c.t === 'toggle') {
                    input = el('input');
                    input.type = 'checkbox';
                } else {
                    input = el('input');
                    input.type = 'color';
                }
                row.appendChild(input);
                root.appendChild(row);

                // changes that need the HUD rebuilt (everything except the map + position)
                const rebuild = !c.k.startsWith('map') && c.k !== 'scale' && c.k !== 'opacity' && c.k !== 'gap' && c.k !== 'speedoY' && c.k !== 'speedoScale' && c.k !== 'compassScale';
                input.addEventListener('input', () => {
                    let v;
                    if (c.t === 'range') v = Number(input.value);
                    else if (c.t === 'toggle') v = input.checked;
                    else v = input.value;
                    setPath(state.settings, c.k, v);
                    if (out) out.textContent = v + (c.unit || '');
                    changed(rebuild);
                });
                controlEls.push({ c, input, out });
            });
        });
    }

    function syncEditor() {
        controlEls.forEach(({ c, input, out }) => {
            const v = getPath(state.settings, c.k);
            if (c.t === 'toggle') input.checked = !!v; else input.value = v;
            if (out) out.textContent = v + (c.unit || '');
        });
    }

    function setEditing(on) {
        state.editing = on;
        editor.classList.toggle('hidden', !on);
        if (on) syncEditor();
        buildHud();
    }

    function closeEditor() {
        if (!state.editing) return;
        saveNow();
        setEditing(false);
        post('close');
    }

    $('#done').addEventListener('click', closeEditor);
    $('#reset').addEventListener('click', () => {
        state.settings = JSON.parse(JSON.stringify(state.defaults));
        syncEditor();
        buildHud();
        saveNow();
    });
    document.addEventListener('keydown', (e) => { if (e.key === 'Escape') closeEditor(); });
    document.addEventListener('contextmenu', (e) => e.preventDefault());

    // ------------------------------------------------------------ dragging the HUD
    let drag = null;
    hud.addEventListener('mousedown', (e) => {
        if (!state.editing || e.button !== 0) return;
        e.preventDefault();
        const r = hud.getBoundingClientRect();
        drag = { dx: e.clientX - (r.left + r.width / 2), dy: e.clientY - (r.top + r.height / 2) };
    });
    window.addEventListener('mousemove', (e) => {
        if (!drag) return;
        state.settings.x = clamp(((e.clientX - drag.dx) / window.innerWidth) * 100, 0, 100);
        state.settings.y = clamp(((e.clientY - drag.dy) / window.innerHeight) * 100, 0, 100);
        positionHud();
    });
    window.addEventListener('mouseup', () => {
        if (!drag) return;
        drag = null;
        saveSoon();
    });

    // ------------------------------------------------------------ messages from the game
    window.addEventListener('message', (e) => {
        const d = e.data || {};
        switch (d.action) {
            case 'init':
                state.defaults = sanitize(d.defaults, BUILTIN);
                state.settings = sanitize(d.settings, state.defaults);
                buildHud();
                break;
            case 'update':
                state.vals = d.v || state.vals;
                if (state.visible !== !!d.visible) {
                    state.visible = !!d.visible;
                    updateVisibility();
                }
                applyValues();
                break;
            case 'drive':
                state.drive = { inVeh: !!d.inVeh, speed: Number(d.speed) || 0, belt: !!d.belt, heading: Number(d.heading) || 0,
                    street: String(d.street || ''), cross: String(d.cross || ''), zone: String(d.zone || '') };
                tH = state.drive.heading;
                applyDrive();
                break;
            case 'sound':
                playSound(d.name, d.volume);
                break;
            case 'map':
                state.map = { show: !!d.show, rect: d.rect };
                updateMask();
                break;
            case 'edit':
                setEditing(!!d.on);
                break;
        }
    });

    buildEditor();
    buildHud();
    post('ready');
})();

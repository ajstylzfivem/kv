(() => {
    'use strict';

    const NS = 'http://www.w3.org/2000/svg';
    const RES = typeof GetParentResourceName === 'function' ? GetParentResourceName() : 'kv-radial';
    const app = document.getElementById('app');
    const ring = document.getElementById('ring');

    const R_OUT = 118, R_IN = 44, GAP = 3;     // ring size and the gap between options (degrees)
    let rootItems = [];
    let current = [];
    let isOpen = false;
    const nav = { root: null, path: [], titles: [] };   // where we are inside a sub menu (root === null: main ring)

    function post(name, data) {
        return fetch(`https://${RES}/${name}`, {
            method: 'POST',
            headers: { 'Content-Type': 'application/json; charset=UTF-8' },
            body: JSON.stringify(data || {}),
        }).then((r) => r.json()).catch(() => ({}));
    }

    const ICONS = {
        bank:    '<path d="M3 10l9-6 9 6M5 10v8M9.5 10v8M14.5 10v8M19 10v8M3 20h18"/>',
        atm:     '<rect x="3" y="6" width="18" height="12" rx="2.5"/><path d="M3 10h18M7 15h3"/><path d="M15.5 14.8h1.5"/>',
        discord: '<path d="M5 5.5c2-1 4-1.5 7-1.5s5 .5 7 1.5c1.6 3 2.4 6.2 2.2 10-1.6 1.2-3.2 2-4.8 2.4l-1-1.8M5 5.5c-1.6 3-2.4 6.2-2.2 10 1.6 1.2 3.2 2 4.8 2.4l1-1.8"/><circle cx="9" cy="12" r="1.2"/><circle cx="15" cy="12" r="1.2"/>',
        trash:   '<path d="M4 7h16M9 7V4h6v3M6.5 7l1 13h9l1-13M10 11v5M14 11v5"/>',
        stop:    '<circle cx="12" cy="12" r="9"/><path d="M8.5 8.5l7 7"/>',
        dots:    '<circle cx="6" cy="12" r="1.4"/><circle cx="12" cy="12" r="1.4"/><circle cx="18" cy="12" r="1.4"/>',
        home:    '<path d="M3 11l9-7 9 7M5.5 9.5V20h13V9.5M10 20v-5.5h4V20"/>',
        car:     '<path d="M4 15l1.6-5A2 2 0 0 1 7.5 8.5h9a2 2 0 0 1 1.9 1.5L20 15M3.5 15h17v3.5h-17zM7 18.5V20M17 18.5V20"/><circle cx="7.5" cy="15" r=".6"/><circle cx="16.5" cy="15" r=".6"/>',
        user:    '<circle cx="12" cy="8" r="3.6"/><path d="M4.5 20c.7-4 3.6-6 7.5-6s6.8 2 7.5 6"/>',
        phone:   '<rect x="7" y="3" width="10" height="18" rx="2.5"/><path d="M11 18h2"/>',
        hanger:  '<path d="M12 8V7a2 2 0 1 1 2 2M12 8L3 15c-.7.6-.3 1.8.7 1.8h16.6c1 0 1.4-1.2.7-1.8l-9-7z"/>',
        hat:     '<path d="M5.5 15a6.5 6.5 0 0 1 13 0M2.5 15.5h19M12 8.5V6.5"/>',
        glasses: '<circle cx="7" cy="14" r="3.5"/><circle cx="17" cy="14" r="3.5"/><path d="M10.5 14h3M3.5 14L5 8M20.5 14L19 8"/>',
        mask:    '<path d="M4 9c0-3 3.5-5 8-5s8 2 8 5v3c0 4-3.5 8-8 8s-8-4-8-8V9z"/><path d="M8 11h2M14 11h2M9 16h6"/>',
        earpiece:'<path d="M7 11a5 5 0 0 1 10 0v2"/><rect x="4.5" y="11" width="3" height="5" rx="1.5"/><path d="M17 13v4a3 3 0 0 1-3 3h-2"/>',
        shirt:   '<path d="M4 7l4-3c.8 1.6 2 2.3 4 2.3s3.2-.7 4-2.3l4 3-2 4-2-1v10H8V10l-2 1z"/>',
        vest:    '<path d="M8 4L6 7v13h12V7l-2-3M8 4c.8 1.8 2 2.5 4 2.5S15.2 5.8 16 4M12 6.5V20"/>',
        chain:   '<path d="M5 5c0 8 3 12 7 14 4-2 7-6 7-14"/><circle cx="12" cy="20" r="1.5"/>',
        bag:     '<rect x="5" y="8" width="14" height="12" rx="2.5"/><path d="M9 8V6.5a3 3 0 0 1 6 0V8M9 13h6"/>',
        pants:   '<path d="M7 3h10l1 18h-4.5L12 9.5 10.5 21H6L7 3zM7 7h10"/>',
        shoe:    '<path d="M6 4h6v6l5 2.5c2.5 1.2 4 2 4 4V19H6V4zM6 15h15"/>',
        watch:   '<rect x="7" y="7" width="10" height="10" rx="2.5"/><path d="M9 7V3.5h6V7M9 17v3.5h6V17M12 10v2.2l1.5 1"/>',
        glove:   '<path d="M7 12V6.5a1.5 1.5 0 0 1 3 0V11M10 11V4.5a1.5 1.5 0 0 1 3 0V11M13 11V5.5a1.5 1.5 0 0 1 3 0V12M16 12V8.5a1.5 1.5 0 0 1 3 0V15c0 4-2.5 6-6 6s-5-1.5-6.5-4L4 13.5a1.5 1.5 0 0 1 2.5-1.5L7 13"/>',
        bracelet:'<circle cx="12" cy="12" r="8"/><circle cx="12" cy="12" r="5"/>',
        medic:   '<path d="M9.5 3.5h5v6h6v5h-6v6h-5v-6h-6v-5h6z"/>',
        gear:    '<circle cx="12" cy="12" r="3"/><path d="M12 3v2.5M12 18.5V21M3 12h2.5M18.5 12H21M5.6 5.6l1.8 1.8M16.6 16.6l1.8 1.8M18.4 5.6l-1.8 1.8M7.4 16.6l-1.8 1.8"/>',
    };

    const pt = (r, deg) => {
        const a = (deg - 90) * Math.PI / 180;
        return [r * Math.cos(a), r * Math.sin(a)];
    };
    const f = (n) => n.toFixed(2);

    function sectorPath(i, n) {
        if (n === 1) {
            // a single option: the whole ring
            return `M ${R_OUT} 0 A ${R_OUT} ${R_OUT} 0 1 1 ${-R_OUT} 0 A ${R_OUT} ${R_OUT} 0 1 1 ${R_OUT} 0 Z ` +
                   `M ${R_IN} 0 A ${R_IN} ${R_IN} 0 1 0 ${-R_IN} 0 A ${R_IN} ${R_IN} 0 1 0 ${R_IN} 0 Z`;
        }
        const step = 360 / n;
        const a0 = i * step + GAP / 2, a1 = (i + 1) * step - GAP / 2;
        const large = a1 - a0 > 180 ? 1 : 0;
        const o0 = pt(R_OUT, a0), o1 = pt(R_OUT, a1), i1 = pt(R_IN, a1), i0 = pt(R_IN, a0);
        return `M ${f(o0[0])} ${f(o0[1])} A ${R_OUT} ${R_OUT} 0 ${large} 1 ${f(o1[0])} ${f(o1[1])} ` +
               `L ${f(i1[0])} ${f(i1[1])} A ${R_IN} ${R_IN} 0 ${large} 0 ${f(i0[0])} ${f(i0[1])} Z`;
    }

    function svgEl(tag, attrs) {
        const e = document.createElementNS(NS, tag);
        for (const k in attrs) e.setAttribute(k, attrs[k]);
        return e;
    }

    function trim(s, max) {
        s = String(s);
        return s.length > max ? s.slice(0, max - 1) + '…' : s;
    }

    let coreText, coreHint;
    const inSub = () => nav.root !== null;

    function setCore(text, hint) {
        coreText.textContent = text;
        coreHint.textContent = hint;
    }

    function resetCore() {
        if (inSub()) {
            const title = trim(nav.titles[nav.titles.length - 1] || 'Back', 12);
            setCore(current.length ? title : 'Nothing here', 'Click to go back');
        } else {
            setCore(current.length ? 'Menu' : 'Empty', 'Release key to close');
        }
    }

    function build(items) {
        current = items;
        ring.textContent = '';
        const n = items.length;

        items.forEach((it, i) => {
            const g = svgEl('g', { class: it.off ? 'slot off' : 'slot' });
            const seg = svgEl('path', { class: 'seg', d: sectorPath(i, n) });
            g.appendChild(seg);

            const mid = n === 1 ? 0 : (i + 0.5) * (360 / n);
            const rm = (R_OUT + R_IN) / 2;
            const [x, y] = n === 1 ? [0, -rm] : pt(rm, mid);

            const icon = svgEl('svg', { class: 'ico', x: f(x - 10), y: f(y - 20), width: 20, height: 20, viewBox: '0 0 24 24' });
            icon.innerHTML = ICONS[it.icon] || ICONS.dots;
            g.appendChild(icon);

            const label = svgEl('text', { x: f(x), y: f(y + 12) });
            label.textContent = trim(it.label, 10);
            g.appendChild(label);

            if (i < 9) {
                const num = svgEl('text', { class: 'num', x: f(x), y: f(y + 23) });
                num.textContent = String(i + 1);
                g.appendChild(num);
            }

            g.addEventListener('mouseenter', () => {
                g.classList.add('hover');
                setCore(trim(it.label, 12), it.hint || (it.sub || it.branch ? 'Click to open' : 'Click to select'));
            });
            g.addEventListener('mouseleave', () => {
                g.classList.remove('hover');
                resetCore();
            });
            g.addEventListener('click', (e) => { e.stopPropagation(); activate(it); });
            ring.appendChild(g);
        });

        const core = svgEl('circle', { class: 'core', r: R_IN - 6 });
        core.addEventListener('click', (e) => { e.stopPropagation(); if (!back()) close(); });
        ring.appendChild(core);

        coreText = svgEl('text', { id: 'coreText', x: 0, y: -2 });
        coreHint = svgEl('text', { id: 'coreHint', x: 0, y: 12 });
        ring.appendChild(coreText);
        ring.appendChild(coreHint);
        resetCore();
    }

    // an answer from the game for a sub menu level
    function show(r) {
        if (!isOpen || !inSub()) return;
        build(r && Array.isArray(r.items) ? r.items : []);
    }

    function load() {
        post('children', { root: nav.root, path: nav.path }).then(show);
    }

    // one level up: out of a group, or out of the sub menu back to the main ring
    function back() {
        if (!inSub()) return false;
        if (nav.path.length) {
            nav.path.pop();
            nav.titles.pop();
            load();
        } else {
            nav.root = null;
            nav.titles = [];
            build(rootItems);
        }
        return true;
    }

    function activate(it) {
        if (!inSub()) {
            if (it.sub) {
                nav.root = it.id;
                nav.path = [];
                nav.titles = [it.label];
                load();
            } else {
                choose(it);
            }
            return;
        }
        if (it.branch) {
            nav.path.push(it.id);
            nav.titles.push(it.label);
            load();
            return;
        }
        post('childSelect', { root: nav.root, path: nav.path, id: it.id }).then(show);
    }

    function choose(it) {
        isOpen = false;
        app.classList.add('hidden');
        post('select', { id: it.id });
    }

    function resetNav() {
        nav.root = null;
        nav.path = [];
        nav.titles = [];
    }

    function close() {
        if (!isOpen) return;
        isOpen = false;
        resetNav();
        app.classList.add('hidden');
        post('close');
    }

    function open(items) {
        resetNav();
        rootItems = Array.isArray(items) ? items : [];
        build(rootItems);
        isOpen = true;
        app.classList.remove('hidden');
        // restart the bloom animation
        ring.style.animation = 'none';
        void ring.getBoundingClientRect();
        ring.style.animation = '';
    }

    app.addEventListener('click', close);
    app.addEventListener('contextmenu', (e) => { e.preventDefault(); if (!back()) close(); });

    document.addEventListener('keydown', (e) => {
        if (!isOpen) return;
        if (e.key === 'Escape') { e.preventDefault(); if (!back()) close(); return; }
        if (/^[1-9]$/.test(e.key)) {
            const it = current[Number(e.key) - 1];
            if (it) { e.preventDefault(); activate(it); }
        }
    });

    window.addEventListener('message', (e) => {
        const d = e.data || {};
        if (d.action === 'open') open(d.items);
        else if (d.action === 'close') { isOpen = false; resetNav(); app.classList.add('hidden'); }
    });
})();

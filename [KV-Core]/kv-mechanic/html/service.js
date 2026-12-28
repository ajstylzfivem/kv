// service menu: every part, its condition and what it costs
(() => {
    const RES = typeof GetParentResourceName === 'function' ? GetParentResourceName() : 'kv-mechanic';
    const post = (name, data) => fetch(`https://${RES}/${name}`, { method: 'POST', body: JSON.stringify(data || {}) }).catch(() => {});
    const make = (tag, cls, text) => {
        const n = document.createElement(tag);
        if (cls) n.className = cls;
        if (text !== undefined) n.textContent = text;
        return n;
    };
    const root = make('div', 'hidden'); root.id = 'svc';
    document.body.appendChild(root);
    const hide = () => root.classList.add('hidden');
    const close = () => { hide(); post('serviceClose'); };

    function show(d) {
        root.textContent = '';
        const box = make('section');
        const head = make('header');
        const x = make('button', 'x', '×'); x.onclick = close;
        head.append(make('h1', '', 'Service'), make('p', '', `${d.shop} · ${d.plate}`), x);
        box.appendChild(head);
        d.parts.forEach((p) => {
            const mats = Array.isArray(p.materials) ? p.materials : [];
            const level = p.health <= d.urgent ? 'bad' : p.health <= d.due ? 'warn' : 'good';
            const row = make('div', 'part ' + level);
            const bar = make('div', 'bar'); const fill = make('i'); fill.style.width = `${p.health}%`; bar.appendChild(fill);
            const list = make('div', 'mats');
            mats.forEach((m) => list.appendChild(make('span', m.have < m.amount ? 'short' : '', `${m.label} ${m.have}/${m.amount}`)));
            const go = make('button', 'go', p.needed ? 'Service' : 'OK');
            go.disabled = !p.needed;
            go.onclick = () => { hide(); post('serviceStart', { part: p.id }); };
            row.append(make('b', '', p.label), make('em', '', `${p.health}%`), bar, list, go);
            box.appendChild(row);
        });
        root.appendChild(box);
        root.classList.remove('hidden');
    }

    const light = make('div', 'hidden'); light.id = 'svclight';
    light.innerHTML = '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linejoin="round" stroke-linecap="round">'
        + '<path d="M12 3 22 20H2Z"/><path d="M12 9.5v4.5M12 17.2v.1"/></svg><span></span>';
    document.body.appendChild(light);

    window.addEventListener('message', (e) => {
        if (e.data.action === 'service:light') {
            light.querySelector('span').textContent = `${e.data.health}%`;
            light.className = e.data.level === 2 ? 'bad' : e.data.level === 1 ? '' : 'hidden';
        }
        if (e.data.action === 'service:open') show(e.data);
        if (e.data.action === 'service:close') hide();
    });
    window.addEventListener('keydown', (e) => { if (e.key === 'Escape' && !root.classList.contains('hidden')) close(); });
})();

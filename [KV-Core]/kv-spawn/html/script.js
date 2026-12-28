'use strict';

const RES = typeof GetParentResourceName === 'function' ? GetParentResourceName() : 'kv-spawn';
const post = (name, data = {}) =>
    fetch(`https://${RES}/${name}`, { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(data) }).catch(() => {});
const $ = (s) => document.querySelector(s);
const esc = (s) => String(s ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));

const S = { list: [], sel: null, locked: false, lastMove: 0 };
const app = $('#app'), listEl = $('#list'), ring = $('#ring');

function render() {
    listEl.innerHTML = '';
    S.list.forEach((s) => {
        const b = document.createElement('button');
        b.type = 'button';
        b.className = 'row' + (s.id === S.sel ? ' sel' : '');
        b.dataset.id = s.id;
        b.innerHTML = `<span class="code">${esc(s.code)}</span>
            <span class="txt"><strong>${esc(s.label)}</strong><em>${esc(s.sub)}</em></span>
            ${s.last ? '<span class="tag">Recommended</span>' : ''}`;
        b.onclick = () => choose(s.id);
        b.ondblclick = confirmSpawn;
        listEl.append(b);
    });
}

function choose(id) {
    if (S.locked || id === S.sel) return;
    S.sel = id;
    document.querySelectorAll('.row').forEach((r) => r.classList.toggle('sel', r.dataset.id === id));
    const s = S.list.find((x) => x.id === id);
    $('#ringLabel').textContent = s ? s.sub || s.label : '';
    ring.classList.remove('pop');
    void ring.offsetWidth;
    ring.classList.add('pop');
    const row = document.querySelector('.row.sel');
    if (row) row.scrollIntoView({ block: 'nearest' });
    post('select', { id });
}

function confirmSpawn() {
    if (S.locked || !S.sel) return;
    S.locked = true;
    $('#go').disabled = true;
    post('confirm', { id: S.sel });
}

$('#go').onclick = confirmSpawn;

window.addEventListener('keydown', (e) => {
    if (S.locked || !S.list.length) return;
    if (e.key === 'Enter') return confirmSpawn();
    if (e.key !== 'ArrowDown' && e.key !== 'ArrowUp') return;
    e.preventDefault();
    const now = performance.now();
    if (now - S.lastMove < 250) return;   // do not spam the camera
    S.lastMove = now;
    const i = S.list.findIndex((x) => x.id === S.sel);
    const n = (i + (e.key === 'ArrowDown' ? 1 : -1) + S.list.length) % S.list.length;
    choose(S.list[n].id);
});

window.addEventListener('message', ({ data: d }) => {
    if (d.action === 'open') {
        S.list = d.list; S.locked = false; S.sel = null;
        $('#go').disabled = false;
        app.classList.remove('hidden');
        render();
        choose(S.list[0].id);
    } else if (d.action === 'close') {
        app.classList.add('hidden');
        S.locked = false;
    }
});

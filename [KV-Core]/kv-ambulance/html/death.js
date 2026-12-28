// Death screen overlay. The client (client/death.lua) sends { action: 'death', ... } about once a second.
(() => {
    'use strict';
    const $ = (id) => document.getElementById(id);
    const root = $('death');
    const mmss = (s) => {
        s = Math.max(0, Math.floor(s));
        return String(Math.floor(s / 60)).padStart(2, '0') + ':' + String(s % 60).padStart(2, '0');
    };

    window.addEventListener('message', (e) => {
        const d = e.data || {};
        if (d.action !== 'death') return;
        if (!d.show) { root.classList.add('hidden'); return; }

        root.classList.remove('hidden');
        document.querySelector('.d-cmd').textContent = '/' + (d.command || '111');
        $('d-alerted').classList.toggle('hidden', !d.alerted);
        $('d-calltext').textContent = d.alerted ? 'Call sent. Stay where you are' : 'Type this in chat to alert the ambulance crew';

        const phase = $('d-phase'), time = $('d-time'), fill = $('d-fill'), resp = $('d-respawn');
        if (d.phase === 'done') {
            phase.textContent = 'Waiting for help';
            time.textContent = '';
            fill.style.width = '0%';
            resp.classList.toggle('hidden', !d.canRespawn);
            if (d.respawnKey) resp.querySelector('.d-key').textContent = d.respawnKey;
        } else {
            phase.textContent = d.phase === 'back' ? 'On your back' : 'On your side';
            time.textContent = mmss(d.remaining);
            fill.style.width = (d.total > 0 ? Math.max(0, Math.min(100, (d.remaining / d.total) * 100)) : 0) + '%';
            resp.classList.add('hidden');
        }
    });
})();

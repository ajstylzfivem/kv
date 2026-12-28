(() => {
    const $ = (id) => document.getElementById(id);
    const side = $('side'), grid = $('grid'), statusEl = $('status'), livesEl = $('lives'), roundEl = $('round'), timeEl = $('time'), timebar = $('timebar');
    let mode = null, cfg = null, closing = false;
    const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
    const post = (name, data) => fetch(`https://${GetParentResourceName()}/${name}`, {
        method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(data || {}),
    }).catch(() => {});

    function setLives(n, max) {
        livesEl.innerHTML = '';
        for (let i = 0; i < max; i++) { const p = document.createElement('span'); p.className = 'pip' + (i < n ? '' : ' off'); livesEl.appendChild(p); }
    }
    function setStatus(t, cls) { statusEl.textContent = t; statusEl.className = 'status' + (cls ? ' ' + cls : ''); }

    async function close(result) {
        if (closing) return;
        closing = true; mode = null;
        stopTimer(); post('drill', { held: false });
        side.classList.add('out');
        await sleep(300);
        side.classList.add('hidden'); side.classList.remove('out');
        post('done', result);
    }

    // ---------------------------------------------------------------- timer (hack: time to repeat a sequence)
    let tInt = null, tEnd = 0, tTotal = 0, tCb = null;
    function startTimer(sec, cb) {
        stopTimer();
        tTotal = sec * 1000; tEnd = Date.now() + tTotal; tCb = cb;
        tInt = setInterval(() => {
            const left = Math.max(0, tEnd - Date.now());
            timeEl.textContent = (left / 1000).toFixed(1);
            timebar.style.transform = `scaleX(${left / tTotal})`;
            timebar.classList.toggle('low', left / tTotal < 0.3);
            if (left <= 0) { stopTimer(); tCb && tCb(); }
        }, 50);
    }
    function stopTimer() { if (tInt) clearInterval(tInt); tInt = null; }
    function idleTimer() { timeEl.textContent = '--'; timebar.style.transform = 'scaleX(1)'; timebar.classList.remove('low'); }

    // ---------------------------------------------------------------- hacking game: repeat the sequence
    const hex = () => Array.from({ length: 2 }, () => '0123456789ABCDEF'[Math.floor(Math.random() * 16)]).join('');
    let nodes = [], seq = [], inputAt = 0, round = 1, lives = 0, busy = false;

    function buildGrid() {
        grid.innerHTML = ''; nodes = [];
        for (let i = 0; i < 16; i++) {
            const n = document.createElement('div');
            n.className = 'node'; n.textContent = hex();
            n.addEventListener('click', () => onNode(i));
            grid.appendChild(n); nodes.push(n);
        }
    }
    function makeSeq() {
        const len = cfg.length + cfg.growth * (round - 1);
        seq = [];
        while (seq.length < len) {
            const v = Math.floor(Math.random() * 16);
            if (seq[seq.length - 1] !== v) seq.push(v);
        }
    }
    async function flash(i, cls, ms) { nodes[i].classList.add(cls); await sleep(ms); nodes[i].classList.remove(cls); }

    async function showSeq() {
        busy = true; grid.classList.add('locked'); idleTimer(); inputAt = 0;
        setStatus('WATCH THE SIGNAL', 'warn');
        await sleep(600);
        for (const i of seq) {
            if (mode !== 'hack') return;
            await flash(i, 'lit', cfg.showMs);
            await sleep(220);
        }
        if (mode !== 'hack') return;
        setStatus('REPEAT THE SEQUENCE');
        grid.classList.remove('locked'); busy = false;
        startTimer(cfg.timeLimit, () => miss('TIME OUT'));
    }

    async function miss(text) {
        if (busy) return;
        busy = true; stopTimer(); grid.classList.add('locked');
        lives--; setLives(lives, cfg.lives);
        setStatus(text, 'bad');
        if (lives <= 0) { await sleep(800); return close({ success: false }); }
        await sleep(900);
        showSeq();
    }

    async function onNode(i) {
        if (mode !== 'hack' || busy) return;
        if (i === seq[inputAt]) {
            flash(i, 'good', 180);
            inputAt++;
            if (inputAt >= seq.length) {
                busy = true; stopTimer(); grid.classList.add('locked');
                if (round >= cfg.rounds) {
                    setStatus('ACCESS GRANTED');
                    await sleep(900);
                    return close({ success: true });
                }
                round++; roundEl.textContent = `${round}/${cfg.rounds}`;
                setStatus('NODE CRACKED');
                await sleep(700);
                makeSeq(); showSeq();
            }
        } else {
            flash(i, 'bad', 350);
            miss('WRONG NODE');
        }
    }

    function startHack(m) {
        mode = 'hack'; closing = false; cfg = m.cfg;
        $('tag').textContent = 'SECURITY BREACH'; $('title').textContent = m.title || 'PANEL'; $('sub').textContent = m.sub || '';
        $('hackgame').classList.remove('hidden'); $('drillgame').classList.add('hidden');
        round = 1; lives = cfg.lives; roundEl.textContent = `1/${cfg.rounds}`; setLives(lives, cfg.lives); idleTimer();
        buildGrid(); makeSeq();
        side.classList.remove('hidden', 'out');
        showSeq();
    }

    // ---------------------------------------------------------------- drill game: hold to drill, mind the heat
    let progress = 0, heat = 0, held = false, jammedUntil = 0, dLives = 0, raf = null, last = 0;
    const holdbtn = $('holdbtn');

    function setHeld(v) {
        if (mode !== 'drill') return;
        if (v && performance.now() < jammedUntil) v = false;
        if (v === held) return;
        held = v; holdbtn.classList.toggle('down', v); post('drill', { held: v });
    }

    function drillTick(now) {
        if (mode !== 'drill') return;
        const dt = Math.min(0.1, (now - last) / 1000); last = now;
        const jammed = now < jammedUntil;
        if (held && !jammed) {
            progress = Math.min(100, progress + cfg.rate * dt);
            heat = Math.min(100, heat + cfg.heat * dt);
        } else {
            heat = Math.max(0, heat - cfg.cool * dt);
        }
        if (heat >= 100 && !jammed) {
            // overheated: the bit jams
            dLives--; setLives(dLives, cfg.lives);
            progress = Math.max(0, progress - cfg.jamPenalty);
            jammedUntil = now + 1800; heat = 70; setHeld(false);
            holdbtn.disabled = true;
            setStatus('BIT JAMMED!', 'bad');
            if (dLives <= 0) { mode = null; setStatus('THE BIT SNAPPED', 'bad'); sleep(900).then(() => { mode = 'drill'; close({ success: false, broke: true }); }); return; }
        }
        if (jammed === false && holdbtn.disabled && now >= jammedUntil) { holdbtn.disabled = false; setStatus('Hold the button or SPACE'); }
        $('progbar').style.height = progress + '%'; $('progval').textContent = Math.floor(progress) + '%';
        $('heatbar').style.height = heat + '%'; $('heatval').textContent = Math.floor(heat) + '%';
        document.querySelector('.vbar.heat').classList.toggle('hot', heat > 75);
        if (heat > 75 && held) setStatus('TOO HOT: LET GO', 'warn');
        else if (!holdbtn.disabled && statusEl.textContent === 'TOO HOT: LET GO') setStatus('Hold the button or SPACE');
        if (progress >= 100) {
            mode = null; setStatus('SAFE OPEN');
            sleep(800).then(() => { mode = 'drill'; close({ success: true }); });
            return;
        }
        raf = requestAnimationFrame(drillTick);
    }

    function startDrill(m) {
        mode = 'drill'; closing = false; cfg = m.cfg;
        $('tag').textContent = 'HEAVY DRILL'; $('title').textContent = m.title || 'SAFE'; $('sub').textContent = m.sub || '';
        $('hackgame').classList.add('hidden'); $('drillgame').classList.remove('hidden');
        progress = 0; heat = 0; held = false; jammedUntil = 0; dLives = cfg.lives;
        roundEl.textContent = '--'; idleTimer(); setLives(dLives, cfg.lives);
        holdbtn.disabled = false; holdbtn.classList.remove('down'); setStatus('Hold the button or SPACE');
        side.classList.remove('hidden', 'out');
        last = performance.now(); raf = requestAnimationFrame(drillTick);
    }

    holdbtn.addEventListener('mousedown', () => setHeld(true));
    window.addEventListener('mouseup', () => setHeld(false));
    holdbtn.addEventListener('mouseleave', () => setHeld(false));

    window.addEventListener('keydown', (e) => {
        if (e.key === 'Escape' && mode) { e.preventDefault(); close({ success: false }); }
        if ((e.key === ' ' || e.code === 'Space') && mode === 'drill' && !e.repeat) { e.preventDefault(); setHeld(true); }
    });
    window.addEventListener('keyup', (e) => {
        if ((e.key === ' ' || e.code === 'Space') && mode === 'drill') setHeld(false);
    });

    window.addEventListener('message', (e) => {
        const m = e.data || {};
        if (m.action === 'progress') grabProgress(m);
        else if (m.action === 'hack') startHack(m);
        else if (m.action === 'drill') startDrill(m);
    });
})();


// ---- progress bar (client sends {action:'progress', show, ms, label, theme}) ----
let grabTimer = null;
function grabProgress(m) {
    const box = document.getElementById('grab');
    if (!box) return;
    if (grabTimer) { cancelAnimationFrame(grabTimer); grabTimer = null; }
    if (!m.show) { box.classList.add('hidden'); return; }
    const fill = document.getElementById('g-fill'), time = document.getElementById('g-time'), pct = document.getElementById('g-pct');
    document.getElementById('g-label').textContent = m.label || 'GRABBING JEWELRY';
    box.className = 't-' + (['gold', 'cash', 'glass'].includes(m.theme) ? m.theme : 'glass');
    const start = performance.now(), total = m.ms || 30000;
    const tick = (now) => {
        const p = Math.min(1, (now - start) / total);
        fill.style.width = (p * 100).toFixed(1) + '%';
        pct.textContent = Math.floor(p * 100) + '%';
        time.textContent = Math.max(0, Math.ceil((total - (now - start)) / 1000)) + 's';
        if (p < 1) grabTimer = requestAnimationFrame(tick);
    };
    grabTimer = requestAnimationFrame(tick);
}

// ---- haul card: what you just took, coloured by rarity ----
let haulTimer = null;
function showHaul(m) {
    const box = document.getElementById('haul'), list = document.getElementById('h-list');
    if (!box || !list) return;
    clearTimeout(haulTimer);
    document.getElementById('h-title').textContent = m.title || 'YOUR HAUL';
    document.getElementById('h-count').textContent = (m.total || 0) + ' ITEMS';
    list.innerHTML = '';
    (m.items || []).forEach((it, i) => {
        const li = document.createElement('li');
        li.className = 'r-' + (it.rarity || 'common');
        li.style.animationDelay = (0.12 + i * 0.09) + 's';
        const n = document.createElement('span'); n.className = 'n'; n.textContent = it.label;
        const q = document.createElement('span'); q.className = 'q'; q.textContent = 'x' + it.amount;
        li.appendChild(n); li.appendChild(q); list.appendChild(li);
    });
    box.classList.remove('hidden', 'out');
    void box.offsetWidth;
    haulTimer = setTimeout(() => {
        box.classList.add('out');
        setTimeout(() => box.classList.add('hidden'), 360);
    }, 6500 + (m.items ? m.items.length * 250 : 0));
}

// ---- big store banner ----
let bannerTimer = null;
function showBanner(m) {
    const box = document.getElementById('banner');
    if (!box) return;
    clearTimeout(bannerTimer);
    document.getElementById('b-top').textContent = m.top || '';
    document.getElementById('b-main').textContent = m.main || '';
    box.classList.remove('hidden', 'out');
    void box.offsetWidth;
    bannerTimer = setTimeout(() => {
        box.classList.add('out');
        setTimeout(() => box.classList.add('hidden'), 520);
    }, 2800);
}

window.addEventListener('message', (e) => {
    const m = e.data || {};
    if (m.action === 'haul') showHaul(m);
    else if (m.action === 'banner') showBanner(m);
});

(() => {
    const $ = (id) => document.getElementById(id);
    const radio = $('radio'), roster = $('roster'), dock = $('dock');
    const ttl = $('ttl'), lst = $('lst'), sk = $('sk'), led = $('led'), rxi = $('rxi');
    const rlist = $('rlist'), rchan = $('rchan'), rcount = $('rcount');

    const ROSTER_ROWS = 9;     // names shown on the right before it says "+ n more"

    let channels = [];         // [{ id, short, group }]
    let current = 0;
    let seconds = 5, rosterAlways = true, pinned = false;
    let popTx = false, popRx = true;             // does the handheld pop up when you / others talk
    let community = 0, cmin = 1, cmax = 180;     // community channel number you are on (0 = none)
    let list = [], me = 0, label = '';
    const talking = {};        // [serverId] = true
    let hideTimer = null;
    let entry = null;          // digits typed on the handheld (null = not typing)
    let flashMsg = '', flashTimer = null;
    let quietUntil = 0;        // channel changed quietly (Page Up / Down, radial): no pop-ups for a moment
    let closedAt = 0;          // when you last closed the handheld: nothing pops it back up straight away

    // scale the handheld to the screen so it never runs into the radio list (the photo is 571 px tall)
    function fit() {
        const k = Math.max(0.5, Math.min(1.3, (innerHeight - 420) / 571)) * 1.15;   // 1.15 = 15% bigger
        dock.style.transform = `scale(${k})`;
    }
    addEventListener('resize', fit);
    fit();

    const anyTalking = () => Object.keys(talking).length > 0;

    function show() {
        if (entry === null && Date.now() - closedAt < 2500) return;     // you just closed it: stay closed
        radio.classList.add('on');
        clearTimeout(hideTimer);
        if (!pinned && !anyTalking() && entry === null) hideTimer = setTimeout(() => radio.classList.remove('on'), seconds * 1000);
        refreshRoster();
    }

    // handheld screen (the green bit): the big number is what you type,
    // or - when you are not typing - the channel you are connected to.
    function renderScreen() {
        const typing = entry !== null && entry !== '';
        ttl.textContent = current > 0 && !typing ? 'Connected' : `Ch ${cmin}-${cmax}`;
        lst.innerHTML = '';
        const box = document.createElement('div');
        box.className = 'ent';
        const num = document.createElement('b');
        if (typing) num.textContent = entry;
        else if (current > 0) num.textContent = current;
        else num.textContent = '';
        box.appendChild(num);
        if (entry !== null) box.appendChild(document.createElement('i'));   // caret only while the radio is open for typing
        lst.appendChild(box);
        renderStrip();
    }

    // bottom strip + LED: who is on the air
    function nameOf(src) {
        const p = list.find((x) => x.src === src);
        return p ? p.name : 'Someone';
    }
    function renderStrip() {
        const mine = !!talking[me];
        const other = Object.keys(talking).map(Number).find((s) => s !== me);
        led.className = 'led' + (mine ? ' tx' : other !== undefined ? ' rx' : '');
        rxi.classList.toggle('on', other !== undefined);
        if (flashMsg) {
            sk.className = 'sk tx';
            sk.innerHTML = '<span></span>';
            sk.firstChild.textContent = flashMsg;
        } else {
            sk.className = 'sk act';
            sk.innerHTML = '<span data-act="join">Join</span><span data-act="back">Back</span>';
        }
    }

    // radio list ----------------------------------------------------------------------------
    function refreshRoster() {
        const visible = current !== 0 && (rosterAlways || radio.classList.contains('on'));
        roster.classList.toggle('on', visible);
        if (current === 0) return;

        rchan.textContent = label || 'Radio';
        rcount.textContent = list.length;
        rlist.innerHTML = '';
        const shown = list.slice(0, ROSTER_ROWS);
        shown.forEach((p) => {
            const li = document.createElement('li');
            li.className = (p.src === me ? 'me ' : '') + (talking[p.src] ? 'talk' : '');
            const s = document.createElement('span');
            s.textContent = p.name;
            li.appendChild(s);
            rlist.appendChild(li);
        });
        if (list.length > shown.length) {
            const li = document.createElement('li');
            li.className = 'more';
            li.textContent = `+ ${list.length - shown.length} more`;
            rlist.appendChild(li);
        }
    }

    // typing a channel ------------------------------------------------------------------
    function post(name, data) {
        if (typeof GetParentResourceName === 'undefined') return;
        fetch(`https://${GetParentResourceName()}/${name}`, {
            method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(data || {}),
        });
    }
    function flash(text) {
        flashMsg = text;
        clearTimeout(flashTimer);
        flashTimer = setTimeout(() => { flashMsg = ''; renderStrip(); }, 1500);
        renderStrip();
    }
    function typeDigit(d) {
        if (entry === null || entry.length >= 3) return;
        entry += d;
        renderScreen();
    }
    function backspace() {
        if (entry === null) return;
        entry = entry.slice(0, -1);
        renderScreen();
    }
    function submit() {
        if (entry === null) return;
        if (entry === '') { cancel(); return; }          // nothing typed: Join just closes, you stay on your channel
        const n = parseInt(entry, 10);
        if (!entry || isNaN(n) || n < cmin || n > cmax) { flash(`Use ${cmin} to ${cmax}`); return; }
        post('entrySubmit', { channel: n });
    }
    function cancel() { post('entryClose'); }

    addEventListener('keydown', (e) => {
        if (entry === null) return;
        if (/^[0-9]$/.test(e.key)) typeDigit(e.key);
        else if (e.key === 'Backspace') backspace();
        else if (e.key === 'Enter') submit();
        else if (e.key === 'Escape') cancel();
        else return;
        e.preventDefault();
    });

    // the buttons on the photo work too: call (left button) / left soft key = join, end (right button) / right soft key = back
    document.querySelector('.call').addEventListener('click', submit);
    // the red end button: leaves every radio you are on (normal + secondary) and closes the handheld
    document.querySelector('.end').addEventListener('click', () => { if (entry !== null) post('entryDisconnect'); });
    document.querySelector('.sl').addEventListener('click', submit);
    document.querySelector('.sr').addEventListener('click', () => { if (entry !== null) cancel(); });
    sk.addEventListener('click', (e) => {
        const act = e.target.dataset && e.target.dataset.act;
        if (act === 'join') submit(); else if (act === 'back') cancel();
    });

    // messages from the game ------------------------------------------------------------
    addEventListener('message', (e) => {
        const d = e.data || {};
        switch (d.action) {
            case 'state': {
                const was = current;
                channels = d.channels || [];
                current = d.current || 0;
                seconds = d.seconds || 5;
                rosterAlways = d.rosterAlways !== false;
                popTx = !!d.popTx;
                popRx = d.popRx !== false;
                community = d.community || 0;
                cmin = d.cmin || 1;
                cmax = d.cmax || 180;
                if (d.quiet) quietUntil = Date.now() + 3000;
                if (current === 0) { list = []; Object.keys(talking).forEach((k) => delete talking[k]); }
                renderScreen();
                if (current !== was) {
                    const pad = $(current > was ? 'ddn' : 'dup');     // d-pad presses the way you moved
                    pad.classList.add('hit');
                    setTimeout(() => pad.classList.remove('hit'), 120);
                    if (!d.quiet) show();          // radial-menu joins don't pop the handheld up
                }
                refreshRoster();
                break;
            }
            case 'roster':
                list = d.list || [];
                label = d.label || '';
                if (d.me) me = d.me;
                if (d.channel === 0) { list = []; label = ''; }
                refreshRoster();
                renderStrip();
                break;
            case 'talk': {
                if (d.me) me = d.src;
                if (d.on) talking[d.src] = true; else delete talking[d.src];
                renderStrip();
                refreshRoster();
                const mine = d.src === me;
                if (radio.classList.contains('on')) show();          // already on screen: keep it up / restart the timer
                else if (d.on && Date.now() >= quietUntil && (mine ? popTx : popRx)) show();     // otherwise only pop up if allowed
                break;
            }
            case 'entry':
                if (d.on) {
                    entry = '';
                    flashMsg = '';
                    clearTimeout(hideTimer);
                    radio.classList.add('on', 'entry');
                    window.focus();
                } else {
                    // closed (Join, Back, Esc): the handheld goes away completely. Use the radio again to reopen it.
                    entry = null;
                    closedAt = Date.now();
                    clearTimeout(hideTimer);
                    radio.classList.remove('entry', 'on');
                }
                renderScreen();
                refreshRoster();
                break;
            case 'pin':
                pinned = !!d.on;
                if (pinned) show(); else { clearTimeout(hideTimer); hideTimer = setTimeout(() => radio.classList.remove('on'), 300); }
                break;
        }
    });
})();

// radio sounds, generated here so no sound files are needed
let beepCtx = null;
// radio static: white noise squeezed into the narrow band a radio speaker gives
function hiss(start, length, volume) {
    const size = Math.ceil(beepCtx.sampleRate * length);
    const buffer = beepCtx.createBuffer(1, size, beepCtx.sampleRate);
    const data = buffer.getChannelData(0);
    for (let i = 0; i < size; i++) data[i] = (Math.random() * 2 - 1) * (1 - 0.6 * i / size);
    const src = beepCtx.createBufferSource(), band = beepCtx.createBiquadFilter(), gain = beepCtx.createGain();
    src.buffer = buffer;
    band.type = 'bandpass';
    band.frequency.value = 1800;
    band.Q.value = 0.8;
    gain.gain.value = volume;
    src.connect(band).connect(gain).connect(beepCtx.destination);
    src.start(beepCtx.currentTime + start);
}
window.addEventListener('message', (e) => {
    const d = e.data;
    if (!d || d.action !== 'beep' || !d.volume) return;
    // your own recording wins: html/radio_on.ogg and html/radio_off.ogg
    const clip = new Audio(d.on ? 'radio_on.ogg' : 'radio_off.ogg');
    clip.volume = Math.min(1, d.volume * 2);
    clip.play().catch(() => synth(d));
});
function synth(d) {
    beepCtx = beepCtx || new AudioContext();
    beepCtx.resume();
    if (d.on) {                 // press: click then static
        hiss(0, 0.03, d.volume * 1.4);      // button click
        hiss(0.05, 0.14, d.volume * 0.7);   // carrier opening
    } else {                    // release: squelch tail
        hiss(0, 0.18, d.volume);
    }
}

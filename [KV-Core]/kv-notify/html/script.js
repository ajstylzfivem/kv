const container = document.getElementById('notify-container');
const prompt = document.getElementById('prompt');
const promptKey = document.getElementById('prompt-key');
const promptText = document.getElementById('prompt-text');

const MAX_VISIBLE = 8;
// notifications stay on screen longer: every duration is stretched and never shorter than the minimum
const DURATION_SCALE = 1.6;
const MIN_DURATION = 7000;
const TITLES = { success: 'Success', error: 'Error', info: 'Info', warning: 'Warning' };

const svg = (inner) =>
    `<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round">${inner}</svg>`;

const ICONS = {
    success: svg('<circle cx="12" cy="12" r="9"/><path d="M8 12.5l2.7 2.7L16 9.5"/>'),
    error:   svg('<circle cx="12" cy="12" r="9"/><path d="M9 9l6 6M15 9l-6 6"/>'),
    info:    svg('<circle cx="12" cy="12" r="9"/><path d="M12 11v5M12 8h.01"/>'),
    warning: svg('<path d="M12 3.5l9.5 16.5h-19z"/><path d="M12 10v4.5M12 17.2h.01"/>'),
};

function dismiss(el) {
    if (!el || el.dataset.closing) return;
    el.dataset.closing = '1';
    el.classList.add('out');
    setTimeout(() => el.remove(), 260);
}

function notify({ text, type = 'info', duration = 5000, title }) {
    if (!ICONS[type]) type = 'info';
    duration = Math.max(MIN_DURATION, (Number(duration) || 5000) * DURATION_SCALE);

    // hospital-style toast: just the message (a title line only when the caller passed a custom one)
    const el = document.createElement('div');
    el.className = `notify ${type}`;

    if (title) {
        const t = document.createElement('div');
        t.className = 'title';
        t.textContent = title;
        el.appendChild(t);
    }

    const m = document.createElement('div');
    m.className = 'msg';
    m.textContent = text;
    el.appendChild(m);

    container.appendChild(el);

    const live = [...container.children].filter((c) => !c.dataset.closing);
    while (live.length > MAX_VISIBLE) dismiss(live.shift());

    setTimeout(() => dismiss(el), duration);
}

function showPrompt(text, key) {
    promptKey.textContent = key || 'E';
    promptText.textContent = text || '';
    prompt.classList.add('visible');
}

function hidePrompt() {
    prompt.classList.remove('visible');
}

// small "!" box that sits above the HUD (heart icon)
const alertEl = document.getElementById('alert');

function showAlert(pos) {
    if (pos) {
        alertEl.style.setProperty('--ax', `${Number(pos.shiftX) || 0}px`);
        alertEl.style.setProperty('--ab', pos.bottom || '60px');
    }
    alertEl.classList.add('visible');
}

function hideAlert() {
    alertEl.classList.remove('visible');
    hideAlertPrompt();
}

// small prompt box near the bottom centre, opened after the "!" + E (just the text)
const centerEl = document.getElementById('center-prompt');

function showAlertPrompt(text, sub, options, selected) {
    const opts = Array.isArray(options) && options.length ? options : null;
    const box = document.getElementById('center-opts');
    box.textContent = '';
    if (opts) {
        opts.forEach((o, i) => {
            const row = document.createElement('div');
            row.className = 'copt' + (i === (selected || 1) - 1 ? ' sel' : '');
            const l = document.createElement('span');
            l.textContent = o.label || '';
            row.appendChild(l);
            if (o.sub) {
                const s = document.createElement('small');
                s.textContent = o.sub;
                row.appendChild(s);
            }
            box.appendChild(row);
        });
        const hint = document.createElement('div');
        hint.className = 'chint';
        hint.textContent = '\u2191 \u2193 choose \u00b7 Enter confirm';
        box.appendChild(hint);
    }
    centerEl.classList.toggle('has-opts', !!opts);
    document.getElementById('center-text').textContent = text || '';
    document.getElementById('center-sub').textContent = sub || '';
    centerEl.classList.toggle('has-sub', !!sub && !opts);
    centerEl.classList.add('visible');
}

function hideAlertPrompt() {
    centerEl.classList.remove('visible');
}

window.addEventListener('message', (event) => {
    const d = event.data;
    if (!d || !d.action) return;
    if (d.action === 'notify') notify(d);
    else if (d.action === 'showPrompt') showPrompt(d.text, d.key);
    else if (d.action === 'hidePrompt') hidePrompt();
    else if (d.action === 'showAlert') showAlert(d.pos);
    else if (d.action === 'hideAlert') hideAlert();
    else if (d.action === 'showAlertPrompt') showAlertPrompt(d.text, d.sub, d.options, d.selected);
    else if (d.action === 'hideAlertPrompt') hideAlertPrompt();
});

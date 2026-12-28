(() => {
    'use strict';

    const $ = (s) => document.querySelector(s);
    const RES = typeof GetParentResourceName === 'function' ? GetParentResourceName() : 'kv-chat';

    function post(name, data) {
        return fetch(`https://${RES}/${name}`, {
            method: 'POST',
            headers: { 'Content-Type': 'application/json; charset=UTF-8' },
            body: JSON.stringify(data || {}),
        }).then((r) => r.json()).catch(() => ({}));
    }

    const chat = $('#chat'), log = $('#log'), input = $('#input');
    const suggest = $('#suggest'), picker = $('#picker'), ptabs = $('#ptabs'), pgrid = $('#pgrid');
    const emojiBtn = $('#emojibtn'), layer = $('#emojis');

    const cfg = { fadeAfter: 8, visibleLines: 7, maxHistory: 100 };
    let isOpen = false, pickerOpen = false, openedAt = 0;
    let commands = [], matches = [];
    const history = [];
    let histIdx = -1;

    const clamp255 = (v) => Math.max(0, Math.min(255, Math.round(Number(v) || 0)));
    function make(tag, cls, text) {
        const e = document.createElement(tag);
        if (cls) e.className = cls;
        if (text !== undefined) e.textContent = text;
        return e;
    }

    // ------------------------------------------------------------ messages
    // ^0-^9 colour codes, like the default chat
    const CODES = ['#ffffff', '#ff4444', '#44dd44', '#ffdd44', '#4488ff', '#44ddff', '#aa66ff', '#ffffff', '#ff6666', '#aaaaaa'];
    function colorize(parent, text) {
        const parts = String(text).split(/\^([0-9])/);
        if (parts[0]) parent.appendChild(document.createTextNode(parts[0]));
        for (let i = 1; i < parts.length; i += 2) {
            const s = make('span', null, parts[i + 1] || '');
            s.style.color = CODES[Number(parts[i])];
            parent.appendChild(s);
        }
    }

    function fadeOut(el) {
        if (el.classList.contains('fading')) return;
        el.classList.add('fading');
        setTimeout(() => el.classList.add('gone'), 450);
    }

    function trimVisible() {
        const live = [...log.children].filter((e) => !e.classList.contains('fading'));
        while (live.length > cfg.visibleLines) fadeOut(live.shift());
    }

    function scrollBottom() { log.scrollTop = log.scrollHeight; }

    function copyText(text) {
        try {
            const t = make('textarea');
            t.value = text;
            t.style.cssText = 'position:fixed;opacity:0;left:-999px';
            document.body.appendChild(t);
            t.select();
            document.execCommand('copy');
            t.remove();
        } catch (e) { /* ignore */ }
        try { if (navigator.clipboard) navigator.clipboard.writeText(text); } catch (e) { /* ignore */ }
        input.focus();
    }

    function addMessage(d) {
        const el = make('div', 'msg');
        const bar = make('span', 'bar');
        const body = make('div', 'body');

        if (d.kind === 'discord') {
            el.classList.add('discord');
            body.appendChild(make('div', 'dtitle', d.title || 'Join our Discord'));
            if (d.text) body.appendChild(make('div', 'dtext', d.text));
            const link = make('div', 'dlink', d.link || '');
            const hint = make('span', 'dhint', 'Click to copy');
            link.appendChild(hint);
            body.appendChild(link);
            el.addEventListener('click', () => {
                if (!isOpen) return;
                copyText(d.link || '');
                hint.textContent = 'Copied';
                setTimeout(() => { hint.textContent = 'Click to copy'; }, 1500);
            });
        } else {
            const c = Array.isArray(d.color) ? d.color : [255, 255, 255];
            bar.style.background = `rgb(${clamp255(c[0])}, ${clamp255(c[1])}, ${clamp255(c[2])})`;
            const args = Array.isArray(d.args) ? d.args : [];
            if (args.length > 1) {
                const a = make('b', 'author');
                colorize(a, args[0]);
                body.appendChild(a);
                body.appendChild(document.createTextNode(' '));
                colorize(body, args.slice(1).join(' '));
            } else {
                colorize(body, args.join(' '));
            }
        }

        el.append(bar, body);
        log.appendChild(el);
        while (log.children.length > cfg.maxHistory) log.removeChild(log.firstChild);

        setTimeout(() => fadeOut(el), (Number(d.showFor) || cfg.fadeAfter) * 1000);
        trimVisible();
        scrollBottom();
    }

    // ------------------------------------------------------------ suggestions
    function updateSuggest() {
        suggest.textContent = '';
        matches = [];
        if (!isOpen || pickerOpen) { suggest.classList.add('hidden'); return; }

        let val = input.value;
        if (val.trim() === '') { suggest.classList.add('hidden'); return; }
        if (val[0] !== '/') val = '/' + val;
        const token = val.split(' ')[0].toLowerCase();
        const hasArgs = val.includes(' ');
        matches = commands.filter((c) => (hasArgs ? c.name.toLowerCase() === token : c.name.toLowerCase().startsWith(token)));
        if (!matches.length) { suggest.classList.add('hidden'); return; }

        matches.slice(0, 7).forEach((c, i) => {
            const row = make('div', 'srow' + (i === 0 && !hasArgs ? ' sel' : ''));
            row.appendChild(make('b', null, c.name));
            const params = Array.isArray(c.params) ? c.params : [];
            if (params.length) row.appendChild(make('span', 'sparams', params.map((p) => `[${p.name}]`).join(' ')));
            if (c.help) row.appendChild(make('span', 'shelp', c.help));
            if (hasArgs) {
                params.forEach((p) => {
                    const line = make('div', 'sparam');
                    line.appendChild(make('i', null, p.name));
                    line.appendChild(document.createTextNode(p.help || ''));
                    row.appendChild(line);
                });
            }
            suggest.appendChild(row);
        });
        suggest.classList.remove('hidden');
    }

    // ------------------------------------------------------------ emoji picker
    let categories = [];

    function showCategory(i) {
        [...ptabs.children].forEach((b, n) => b.classList.toggle('on', n === i));
        pgrid.textContent = '';
        (categories[i] ? categories[i].list : []).forEach((e) => {
            const b = make('button', 'pe', e);
            b.type = 'button';
            b.addEventListener('click', () => {
                closeUi(false);
                post('emoji', { emoji: e });
            });
            pgrid.appendChild(b);
        });
    }

    function buildPicker(cats) {
        categories = Array.isArray(cats) ? cats : [];
        ptabs.textContent = '';
        categories.forEach((c, i) => {
            const b = make('button', 'ptab', c.name);
            b.type = 'button';
            b.addEventListener('click', () => showCategory(i));
            ptabs.appendChild(b);
        });
        showCategory(0);
    }

    function setPicker(on) {
        pickerOpen = on;
        picker.classList.toggle('hidden', !on);
        emojiBtn.classList.toggle('on', on);
        updateSuggest();
        if (!on) input.focus();
    }

    emojiBtn.addEventListener('click', () => setPicker(!pickerOpen));

    // ------------------------------------------------------------ open / close
    function openUi(cmds) {
        commands = Array.isArray(cmds) ? cmds : [];
        isOpen = true;
        openedAt = performance.now();
        histIdx = -1;
        chat.classList.add('open');
        input.value = '';
        setPicker(false);
        scrollBottom();
        input.focus();
        setTimeout(() => { input.focus(); input.value = ''; }, 30);
        updateSuggest();
    }

    function closeUi(notify) {
        isOpen = false;
        pickerOpen = false;
        chat.classList.remove('open');
        picker.classList.add('hidden');
        emojiBtn.classList.remove('on');
        suggest.classList.add('hidden');
        input.blur();
        trimVisible();
        if (notify) post('close');
    }

    // Only commands are ever sent: a missing leading "/" is added on submit.
    input.addEventListener('input', () => {
        if (performance.now() - openedAt < 120) input.value = '';   // swallow the key that opened the chat
        updateSuggest();
    });

    input.addEventListener('keydown', (e) => {
        if (e.key === 'Enter') {
            e.preventDefault();
            let val = input.value.trim();
            if (val !== '' && val !== '/') {
                if (val[0] !== '/') val = '/' + val;
                if (history[history.length - 1] !== val) history.push(val);
                if (history.length > 50) history.shift();
                closeUi(false);
                post('submit', { message: val });
            } else {
                closeUi(true);
            }
        } else if (e.key === 'Tab') {
            e.preventDefault();
            if (matches.length && !input.value.includes(' ')) {
                input.value = matches[0].name + ' ';
                updateSuggest();
            }
        } else if (e.key === 'ArrowUp') {
            e.preventDefault();
            if (history.length && histIdx < history.length - 1) {
                histIdx++;
                input.value = history[history.length - 1 - histIdx];
                updateSuggest();
            }
        } else if (e.key === 'ArrowDown') {
            e.preventDefault();
            if (histIdx > 0) {
                histIdx--;
                input.value = history[history.length - 1 - histIdx];
            } else {
                histIdx = -1;
                input.value = '';
            }
            updateSuggest();
        }
    });

    document.addEventListener('keydown', (e) => {
        if (!isOpen || e.key !== 'Escape') return;
        e.preventDefault();
        if (pickerOpen) setPicker(false); else closeUi(true);
    });

    document.addEventListener('contextmenu', (e) => e.preventDefault());

    // ------------------------------------------------------------ emoji above heads
    const bubbles = new Map();

    function renderEmojis(list) {
        const seen = new Set();
        list.forEach((it) => {
            seen.add(it.id);
            let o = bubbles.get(it.id);
            if (!o) {
                const n = make('div', 'eb');
                const b = make('div', 'bub');
                n.appendChild(b);
                layer.appendChild(n);
                o = { n, b, e: null };
                bubbles.set(it.id, o);
            }
            if (o.e !== it.e) {
                o.e = it.e;
                o.b.textContent = it.e;
                o.b.classList.remove('pop');
                void o.b.offsetWidth;
                o.b.classList.add('pop');
            }
            o.n.style.left = (it.x * 100) + '%';
            o.n.style.top = (it.y * 100) + '%';
            o.n.style.transform = `translate(-50%, -100%) scale(${it.s})`;
            o.n.style.opacity = it.a;
        });
        bubbles.forEach((o, id) => {
            if (!seen.has(id)) { o.n.remove(); bubbles.delete(id); }
        });
    }

    // ------------------------------------------------------------ messages from the game
    window.addEventListener('message', (e) => {
        const d = e.data || {};
        switch (d.action) {
            case 'init':
                cfg.fadeAfter = Number(d.fadeAfter) || cfg.fadeAfter;
                cfg.visibleLines = Number(d.visibleLines) || cfg.visibleLines;
                cfg.maxHistory = Number(d.maxHistory) || cfg.maxHistory;
                buildPicker(d.emojis);
                break;
            case 'open': openUi(d.commands); break;
            case 'close': closeUi(false); break;
            case 'message': addMessage(d); break;
            case 'clear': log.textContent = ''; break;
            case 'emojis': renderEmojis(Array.isArray(d.list) ? d.list : []); break;
        }
    });

    post('ready');
})();

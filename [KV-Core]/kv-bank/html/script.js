(() => {
    'use strict';

    const $ = (s) => document.querySelector(s);
    const $$ = (s) => [...document.querySelectorAll(s)];
    const RES = typeof GetParentResourceName === 'function' ? GetParentResourceName() : 'kv-bank';

    let cfg = { bankName: 'KV Bank', currency: '£', sortCode: '00-00-00', quick: [20, 50, 100, 250, 500], limits: {}, atmDeposit: true };
    let data = { name: '', first: '', account: '', sortCode: '', balance: 0, cash: 0, transactions: [], payees: [] };
    let mode = 'branch';
    let isOpen = false, busy = false;
    let cashMode = 'withdraw';
    let stFilter = 'all', stPage = 0;
    let lookupTimer = null, lookupSeq = 0, lookupState = null;
    const PAGE = 10;

    // ------------------------------------------------------------------ helpers
    function api(name, payload) {
        const call = fetch(`https://${RES}/${name}`, {
            method: 'POST',
            headers: { 'Content-Type': 'application/json; charset=UTF-8' },
            body: JSON.stringify(payload || {}),
        }).then((r) => r.json()).catch(() => ({ ok: false, error: 'Could not reach the bank.' }));
        const timeout = new Promise((res) => setTimeout(() => res({ ok: false, error: 'The bank took too long to answer. Try again.' }), 10000));
        return Promise.race([call, timeout]);
    }

    function el(tag, cls, text) {
        const e = document.createElement(tag);
        if (cls) e.className = cls;
        if (text !== undefined) e.textContent = text;
        return e;
    }

    const nf = new Intl.NumberFormat('en-GB', { minimumFractionDigits: 2, maximumFractionDigits: 2 });
    const nf0 = new Intl.NumberFormat('en-GB', { maximumFractionDigits: 0 });
    const money = (n, sign) => {
        n = Number(n) || 0;
        const s = cfg.currency + nf.format(Math.abs(n));
        if (n < 0) return '-' + s;
        return sign && n > 0 ? '+' + s : s;
    };
    const money0 = (n) => cfg.currency + nf0.format(Number(n) || 0);
    const fmtDate = (t) => new Date(t * 1000).toLocaleDateString('en-GB', { day: '2-digit', month: 'short', year: 'numeric' });
    const fmtTime = (t) => new Date(t * 1000).toLocaleTimeString('en-GB', { hour: '2-digit', minute: '2-digit' });

    let toastTimer = null;
    function toast(message, kind) {
        const t = $('#toast');
        t.textContent = message;
        t.className = kind || '';
        clearTimeout(toastTimer);
        toastTimer = setTimeout(() => t.classList.add('hidden'), 3600);
    }

    function showError(id, message) {
        const e = $(id);
        if (!message) { e.classList.add('hidden'); return; }
        e.textContent = message;
        e.classList.remove('hidden');
    }

    function setBusy(button, on, label) {
        busy = on;
        button.disabled = on;
        if (label !== undefined) button.textContent = on ? 'Please wait…' : label;
    }

    function copyText(text) {
        try {
            const t = el('textarea');
            t.value = text;
            t.style.cssText = 'position:fixed;opacity:0;left:-999px';
            document.body.appendChild(t);
            t.select();
            document.execCommand('copy');
            t.remove();
        } catch (e) { /* ignore */ }
    }

    const wholeNumber = (input) => {
        const digits = input.value.replace(/\D/g, '').slice(0, 9);
        if (digits !== input.value) input.value = digits;
        return Number(digits) || 0;
    };

    // ------------------------------------------------------------------ icons
    const ic = (inner) => `<svg viewBox="0 0 24 24">${inner}</svg>`;
    const ICON = {
        withdrawal:   ic('<path d="M12 4v12M7 11l5 5 5-5M5 20h14"/>'),
        deposit:      ic('<path d="M12 16V4M7 9l5-5 5 5M5 20h14"/>'),
        transfer_out: ic('<path d="M7 17L17 7M9 7h8v8"/>'),
        transfer_in:  ic('<path d="M17 7L7 17M15 17H7V9"/>'),
        credit:       ic('<path d="M12 5v14M5 12h14"/>'),
        debit:        ic('<path d="M5 12h14"/>'),
    };
    const iconFor = (t) => ICON[t.type] || (t.amount >= 0 ? ICON.credit : ICON.debit);

    // ------------------------------------------------------------------ views
    function show(view) {
        $$('#nav button').forEach((b) => b.classList.toggle('on', b.dataset.view === view));
        $$('.view').forEach((v) => v.classList.toggle('on', v.id === 'v-' + view));
        if (view === 'statements') renderStatements();
        if (view === 'pay') resetPay(false);
        if (view === 'cash') renderCash();
    }

    $$('#nav button').forEach((b) => b.addEventListener('click', () => show(b.dataset.view)));
    $('#seeAll').addEventListener('click', () => show('statements'));
    $$('[data-go]').forEach((b) => b.addEventListener('click', () => {
        if (b.dataset.cash) setCash(b.dataset.cash);
        show(b.dataset.go);
    }));

    // ------------------------------------------------------------------ accounts
    function cardNumber(account) {
        let h = 7;
        for (const c of account) h = (h * 31 + c.charCodeAt(0)) % 10000;
        return '•••• •••• •••• ' + String(h).padStart(4, '0');
    }

    function txRow(t) {
        const row = el('div', 'tx');
        const icon = el('div', 'tx-ic ' + (t.amount >= 0 ? 'in' : 'out'));
        icon.innerHTML = iconFor(t);
        const mid = el('div', 'tx-mid');
        mid.append(el('b', null, t.description));
        mid.append(el('span', null, (t.reference ? t.reference + ' · ' : '') + fmtDate(t.created) + ', ' + fmtTime(t.created)));
        row.append(icon, mid, el('div', 'tx-amt ' + (t.amount >= 0 ? 'in' : 'out'), money(t.amount, true)));
        return row;
    }

    function renderOverview() {
        $('#ov-balance').textContent = money(data.balance);
        $('#ov-sort').textContent = data.sortCode || cfg.sortCode;
        $('#ov-acct').textContent = data.account;
        $('#card-num').textContent = cardNumber(data.account || '');
        $('#card-name').textContent = (data.name || '').toUpperCase();
        $('#card-bank').textContent = cfg.bankName;
        $('#st-cash').textContent = money(data.cash);

        const since = Date.now() / 1000 - 30 * 86400;
        let inn = 0, out = 0;
        data.transactions.forEach((t) => {
            if (t.created < since) return;
            if (t.amount >= 0) inn += t.amount; else out += -t.amount;
        });
        $('#st-in').textContent = money(inn);
        $('#st-out').textContent = money(out);

        const list = $('#ov-recent');
        list.textContent = '';
        const recent = data.transactions.slice(0, 5);
        if (!recent.length) list.append(el('div', 'empty', 'No transactions yet.'));
        recent.forEach((t) => list.append(txRow(t)));
    }

    $('#copyDetails').addEventListener('click', () => {
        copyText(`${data.name}\nSort code: ${data.sortCode || cfg.sortCode}\nAccount number: ${data.account}`);
        toast('Account details copied.', 'ok');
    });

    // ------------------------------------------------------------------ pay
    const pName = $('#p-name'), pSort = $('#p-sort'), pAcct = $('#p-acct'), pAmount = $('#p-amount'), pRef = $('#p-ref'), pSave = $('#p-save');
    let pending = null;

    const sortOk = (s) => /^\d{2}-?\d{2}-?\d{2}$/.test(s.trim());
    function fmtSort(s) {
        const d = s.replace(/\D/g, '').slice(0, 6);
        return d.length === 6 ? `${d.slice(0, 2)}-${d.slice(2, 4)}-${d.slice(4)}` : s;
    }

    function setPayStep(n) {
        ['#pay-1', '#pay-2', '#pay-3'].forEach((id, i) => $(id).classList.toggle('hidden', i !== n - 1));
    }

    function resetPay(clear) {
        setPayStep(1);
        showError('#p-error');
        $('#pay-avail').textContent = money(data.balance);
        $('#lim-transfer').textContent = money0(cfg.limits.MaxTransfer || 0);
        if (clear) {
            [pName, pSort, pAcct, pAmount, pRef].forEach((i) => { i.value = ''; });
            pSave.checked = false;
            pSort.value = cfg.sortCode;
            hideCheck();
        } else if (!pSort.value) {
            pSort.value = cfg.sortCode;
        }
        renderPayeeChips();
    }

    function renderPayeeChips() {
        const box = $('#pay-payees');
        box.textContent = '';
        $('#pay-saved-wrap').classList.toggle('hidden', !data.payees.length);
        data.payees.forEach((p) => {
            const b = el('button', 'chip', p.name);
            b.type = 'button';
            b.addEventListener('click', () => {
                pName.value = p.name;
                pSort.value = cfg.sortCode;
                pAcct.value = p.account;
                pSave.checked = false;
                runLookup();
                pAmount.focus();
            });
            box.append(b);
        });
    }

    function hideCheck() {
        lookupState = null;
        $('#p-check').classList.add('hidden');
    }

    function showCheck(kind, text) {
        const c = $('#p-check');
        c.className = 'check ' + kind;
        c.textContent = text;
    }

    function scheduleLookup() {
        clearTimeout(lookupTimer);
        hideCheck();
        if (!sortOk(pSort.value) || pAcct.value.trim().length < 6) return;
        lookupTimer = setTimeout(runLookup, 450);
    }

    async function runLookup() {
        clearTimeout(lookupTimer);
        if (!sortOk(pSort.value) || pAcct.value.trim().length < 4) return null;
        const seq = ++lookupSeq;
        showCheck('wait', 'Checking account details…');
        const res = await api('lookup', { name: pName.value, sortCode: pSort.value, account: pAcct.value });
        if (seq !== lookupSeq) return null;
        if (!res.ok) {
            lookupState = { ok: false };
            showCheck('bad', res.error || 'We could not check these details.');
            return lookupState;
        }
        lookupState = { ok: true, match: res.match };
        if (res.match === 'full') showCheck('ok', 'Account found. The name matches the account holder.');
        else if (res.match === 'partial') showCheck('part', 'Account found. The name is a close match — check it before you pay.');
        else showCheck('bad', 'Account found, but the name does not match the account holder.');
        return lookupState;
    }

    [pSort, pAcct, pName].forEach((i) => i.addEventListener('input', scheduleLookup));
    pSort.addEventListener('blur', () => { pSort.value = fmtSort(pSort.value); });
    pAcct.addEventListener('input', () => { pAcct.value = pAcct.value.toUpperCase().replace(/[^A-Z0-9]/g, ''); });
    pAmount.addEventListener('input', () => wholeNumber(pAmount));

    $('#pay-review').addEventListener('click', async () => {
        showError('#p-error');
        const name = pName.value.trim();
        const amount = wholeNumber(pAmount);
        if (!name) return showError('#p-error', 'Enter the name of the person you are paying.');
        if (!sortOk(pSort.value)) return showError('#p-error', 'Enter a valid sort code, for example 20-45-17.');
        if (pAcct.value.trim().length < 4) return showError('#p-error', 'Enter the account number.');
        if (amount < 1) return showError('#p-error', 'Enter an amount of at least ' + cfg.currency + '1.');
        if (amount > data.balance) return showError('#p-error', 'You do not have enough money in your account.');

        const btn = $('#pay-review');
        setBusy(btn, true, 'Review payment');
        const result = await runLookup();
        setBusy(btn, false, 'Review payment');
        if (!result || !result.ok) return showError('#p-error', $('#p-check').textContent || 'We could not find that account.');

        pending = { name, sortCode: fmtSort(pSort.value), account: pAcct.value.trim(), amount, reference: pRef.value.trim(), save: pSave.checked };
        $('#rv-from').textContent = `${data.name} (current account)`;
        $('#rv-to').textContent = name;
        $('#rv-sort').textContent = pending.sortCode;
        $('#rv-acct').textContent = pending.account;
        $('#rv-ref').textContent = pending.reference || '—';
        $('#rv-amount').textContent = money(amount);
        const warn = $('#rv-warn');
        if (result.match === 'none') {
            warn.textContent = 'The name you entered does not match the account holder. Only continue if you are sure these details are right.';
            warn.classList.remove('hidden');
        } else if (result.match === 'partial') {
            warn.textContent = 'The name is only a close match to the account holder.';
            warn.classList.remove('hidden');
        } else {
            warn.classList.add('hidden');
        }
        showError('#rv-error');
        setPayStep(2);
    });

    $('#rv-back').addEventListener('click', () => setPayStep(1));

    $('#rv-confirm').addEventListener('click', async () => {
        if (busy || !pending) return;
        showError('#rv-error');
        const btn = $('#rv-confirm');
        setBusy(btn, true, 'Confirm payment');
        const res = await api('transfer', pending);
        setBusy(btn, false, 'Confirm payment');
        if (!res.ok) return showError('#rv-error', res.error || 'The payment could not be made.');

        data = res.data;
        renderAll();
        $('#ok-line').textContent = res.message || 'Your payment was sent.';
        $('#ok-balance').textContent = money(data.balance);
        setPayStep(3);
        pending = null;
    });

    $('#ok-another').addEventListener('click', () => resetPay(true));
    $('#ok-home').addEventListener('click', () => { resetPay(true); show('overview'); });

    // ------------------------------------------------------------------ cash
    const cAmount = $('#c-amount');

    function setCash(m) {
        cashMode = m;
        $$('#cash-seg button').forEach((b) => b.classList.toggle('on', b.dataset.cash === m));
        renderCash();
    }

    function renderCash() {
        const w = cashMode === 'withdraw';
        $('#cb-from-l').textContent = w ? 'Account balance' : 'Cash in hand';
        $('#cb-to-l').textContent = w ? 'Cash in hand' : 'Account balance';
        $('#cb-from').textContent = money(w ? data.balance : data.cash);
        $('#cb-to').textContent = money(w ? data.cash : data.balance);
        $('#ca-bank').textContent = money(data.balance);
        $('#ca-cash').textContent = money(data.cash);
        $('#c-label').textContent = w ? 'How much would you like to withdraw?' : 'How much would you like to pay in?';
        $('#c-confirm').textContent = w ? 'Withdraw cash' : 'Pay in cash';

        const L = cfg.limits;
        const max = w ? (mode === 'atm' ? L.ATMWithdraw : L.MaxWithdraw) : L.MaxDeposit;
        $('#c-limit').textContent = (w ? 'Withdrawal' : 'Deposit') + ' limit: ' + money0(max || 0) + ' per transaction.';

        const chips = $('#c-chips');
        chips.textContent = '';
        (cfg.quick || []).forEach((n) => {
            const b = el('button', 'chip', money0(n));
            b.type = 'button';
            b.addEventListener('click', () => { cAmount.value = String(n); cAmount.focus(); });
            chips.append(b);
        });
        const all = el('button', 'chip', w ? 'All' : 'All cash');
        all.type = 'button';
        all.addEventListener('click', () => { cAmount.value = String(Math.max(0, w ? data.balance : data.cash)); });
        chips.append(all);

        $('#cash-note').textContent = mode === 'atm'
            ? 'Take your cash when prompted. ATM withdrawals have a lower limit than the branch.'
            : 'Cash you withdraw goes straight into your pocket. Deposits are credited instantly.';
        $('#cash-seg [data-cash=deposit]').classList.toggle('hidden', mode === 'atm' && !cfg.atmDeposit);
        showError('#c-error');
    }

    $$('#cash-seg button').forEach((b) => b.addEventListener('click', () => { cAmount.value = ''; setCash(b.dataset.cash); }));
    cAmount.addEventListener('input', () => wholeNumber(cAmount));

    $('#c-confirm').addEventListener('click', async () => {
        if (busy) return;
        showError('#c-error');
        const amount = wholeNumber(cAmount);
        if (amount < 1) return showError('#c-error', 'Enter an amount of at least ' + cfg.currency + '1.');

        const btn = $('#c-confirm');
        const label = cashMode === 'withdraw' ? 'Withdraw cash' : 'Pay in cash';
        setBusy(btn, true, label);
        const res = await api(cashMode, { amount });
        setBusy(btn, false, label);
        if (!res.ok) return showError('#c-error', res.error || 'That did not work. Try again.');

        data = res.data;
        cAmount.value = '';
        renderAll();
        toast(res.message || 'Done.', 'ok');
    });

    // ------------------------------------------------------------------ statements
    function filtered() {
        const q = $('#st-search').value.trim().toLowerCase();
        return data.transactions.filter((t) => {
            if (stFilter === 'in' && t.amount < 0) return false;
            if (stFilter === 'out' && t.amount >= 0) return false;
            if (!q) return true;
            return (t.description + ' ' + (t.reference || '') + ' ' + Math.abs(t.amount)).toLowerCase().includes(q);
        });
    }

    function renderStatements() {
        const rows = filtered();
        const pages = Math.max(1, Math.ceil(rows.length / PAGE));
        if (stPage >= pages) stPage = pages - 1;
        const slice = rows.slice(stPage * PAGE, stPage * PAGE + PAGE);

        const body = $('#st-body');
        body.textContent = '';
        slice.forEach((t) => {
            const tr = el('tr');
            const d = el('td', 'date', fmtDate(t.created));
            d.append(el('span', 's', fmtTime(t.created)));
            const desc = el('td');
            desc.append(el('span', 't', t.description));
            if (t.reference) desc.append(el('span', 's', t.reference));
            tr.append(d, desc,
                el('td', 'r out', t.amount < 0 ? money(-t.amount) : ''),
                el('td', 'r in', t.amount >= 0 ? money(t.amount) : ''),
                el('td', 'r', money(t.balance)));
            body.append(tr);
        });

        $('#st-empty').classList.toggle('hidden', rows.length > 0);
        $('#st-table').classList.toggle('hidden', rows.length === 0);
        $('#st-count').textContent = rows.length
            ? `Showing ${stPage * PAGE + 1}–${stPage * PAGE + slice.length} of ${rows.length}`
            : '';
        $('#st-prev').disabled = stPage === 0;
        $('#st-next').disabled = stPage >= pages - 1;
    }

    $$('#st-filter button').forEach((b) => b.addEventListener('click', () => {
        stFilter = b.dataset.f;
        stPage = 0;
        $$('#st-filter button').forEach((x) => x.classList.toggle('on', x === b));
        renderStatements();
    }));
    $('#st-search').addEventListener('input', () => { stPage = 0; renderStatements(); });
    $('#st-prev').addEventListener('click', () => { stPage = Math.max(0, stPage - 1); renderStatements(); });
    $('#st-next').addEventListener('click', () => { stPage += 1; renderStatements(); });

    // ------------------------------------------------------------------ payees
    function renderPayees() {
        const list = $('#py-list');
        list.textContent = '';
        $('#py-empty').classList.toggle('hidden', data.payees.length > 0);
        $('#py-count').textContent = data.payees.length ? `${data.payees.length} saved` : '';

        data.payees.forEach((p) => {
            const row = el('div', 'payee');
            const initials = p.name.split(' ').map((w) => w[0] || '').join('').slice(0, 2).toUpperCase();
            const info = el('div', 'pi');
            info.append(el('b', null, p.name), el('span', null, `${cfg.sortCode} · ${p.account}`));
            const acts = el('div', 'acts');
            const pay = el('button', 'ghost sm', 'Pay');
            pay.addEventListener('click', () => {
                show('pay');
                pName.value = p.name;
                pSort.value = cfg.sortCode;
                pAcct.value = p.account;
                runLookup();
                pAmount.focus();
            });
            const del = el('button', 'ghost sm danger', 'Remove');
            del.addEventListener('click', async () => {
                if (busy) return;
                busy = true;
                const res = await api('removePayee', { id: p.id });
                busy = false;
                if (!res.ok) return toast(res.error || 'Could not remove the payee.', 'err');
                data = res.data;
                renderAll();
                toast(res.message, 'ok');
            });
            acts.append(pay, del);
            row.append(el('div', 'avatar', initials), info, acts);
            list.append(row);
        });
    }

    $('#a-sort').addEventListener('blur', (e) => { e.target.value = fmtSort(e.target.value); });
    $('#a-acct').addEventListener('input', (e) => { e.target.value = e.target.value.toUpperCase().replace(/[^A-Z0-9]/g, ''); });

    $('#a-add').addEventListener('click', async () => {
        if (busy) return;
        showError('#a-error');
        const name = $('#a-name').value.trim();
        if (!name) return showError('#a-error', 'Enter a name for this payee.');
        if (!sortOk($('#a-sort').value)) return showError('#a-error', 'Enter a valid sort code, for example 20-45-17.');
        if ($('#a-acct').value.trim().length < 4) return showError('#a-error', 'Enter the account number.');

        const btn = $('#a-add');
        setBusy(btn, true, 'Add payee');
        const res = await api('addPayee', { name, sortCode: $('#a-sort').value, account: $('#a-acct').value });
        setBusy(btn, false, 'Add payee');
        if (!res.ok) return showError('#a-error', res.error || 'Could not add this payee.');

        data = res.data;
        ['#a-name', '#a-sort', '#a-acct'].forEach((id) => { $(id).value = ''; });
        $('#a-sort').value = cfg.sortCode;
        renderAll();
        toast(res.message, 'ok');
    });

    // ------------------------------------------------------------------ open / close
    function renderAll() {
        renderOverview();
        renderPayees();
        renderPayeeChips();
        $('#pay-avail').textContent = money(data.balance);
        if ($('#v-cash').classList.contains('on')) renderCash();
        if ($('#v-statements').classList.contains('on')) renderStatements();
    }

    function greeting() {
        const h = new Date().getHours();
        const part = h < 12 ? 'Good morning' : h < 18 ? 'Good afternoon' : 'Good evening';
        return `${part}, ${data.first || 'there'}`;
    }

    function openUi(msg) {
        cfg = Object.assign(cfg, msg.cfg || {});
        data = msg.data || data;
        mode = msg.mode === 'atm' ? 'atm' : 'branch';
        isOpen = true;
        busy = false;
        cashMode = 'withdraw';
        stFilter = 'all';
        stPage = 0;
        pending = null;

        $('#app').classList.toggle('atm', mode === 'atm');
        $('#bankName').textContent = cfg.bankName;
        $('#modeTag').textContent = mode === 'atm' ? 'Cash machine' : 'Online banking';
        document.title = cfg.bankName;
        $$('.cur').forEach((c) => { c.textContent = cfg.currency; });
        $('#greet').textContent = greeting();
        $('#today').textContent = new Date().toLocaleDateString('en-GB', { weekday: 'long', day: 'numeric', month: 'long', year: 'numeric' });

        $$('#st-filter button').forEach((x) => x.classList.toggle('on', x.dataset.f === 'all'));
        $('#st-search').value = '';
        $$('#cash-seg button').forEach((b) => b.classList.toggle('on', b.dataset.cash === 'withdraw'));
        pSort.value = cfg.sortCode;
        $('#a-sort').value = cfg.sortCode;
        [pName, pAcct, pAmount, pRef, cAmount, $('#a-name'), $('#a-acct')].forEach((i) => { i.value = ''; });
        pSave.checked = false;
        hideCheck();
        setPayStep(1);
        $('#toast').classList.add('hidden');

        renderAll();
        show('overview');
        $('#app').classList.remove('hidden');
    }

    function closeUi() {
        isOpen = false;
        $('#app').classList.add('hidden');
    }

    function requestClose() {
        if (!isOpen) return;
        closeUi();
        api('close');
    }

    $('#closeBtn').addEventListener('click', requestClose);
    $('#logout').addEventListener('click', requestClose);
    document.addEventListener('keydown', (e) => {
        if (isOpen && e.key === 'Escape') { e.preventDefault(); requestClose(); }
    });
    document.addEventListener('contextmenu', (e) => e.preventDefault());

    window.addEventListener('message', (e) => {
        const d = e.data || {};
        if (d.action === 'open') openUi(d);
        else if (d.action === 'close') closeUi();
    });
})();

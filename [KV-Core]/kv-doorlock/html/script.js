(() => {
  const $ = (id) => document.getElementById(id);
  const post = (name, data) =>
    fetch(`https://${GetParentResourceName()}/${name}`, {
      method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(data || {}),
    }).then((r) => r.json()).catch(() => ({}));
  const admin = (data) => post('dlAdmin', data);

  const LOCKED = '<svg viewBox="0 0 24 24"><path d="M17 9h-1V7a4 4 0 0 0-8 0v2H7a2 2 0 0 0-2 2v8a2 2 0 0 0 2 2h10a2 2 0 0 0 2-2v-8a2 2 0 0 0-2-2Zm-7-2a2 2 0 0 1 4 0v2h-4V7Z"/></svg>';
  const OPEN = '<svg viewBox="0 0 24 24"><path d="M17 9H10V7a2 2 0 0 1 4 0 1 1 0 1 0 2 0 4 4 0 0 0-8 0v2H7a2 2 0 0 0-2 2v8a2 2 0 0 0 2 2h10a2 2 0 0 0 2-2v-8a2 2 0 0 0-2-2Z"/></svg>';
  const TYPE_LABEL = { single: 'Single', double: 'Double', sliding: 'Sliding', garage: 'Garage' };

  let doors = [], categories = [], defaults = { category: 'General', distance: 2.5 };
  let filter = 'all', query = '';
  let draft = null;

  const esc = (s) => String(s).replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
  const status = (t, bad) => { const s = $('status'); s.textContent = t || ''; s.style.color = bad ? 'var(--bad)' : ''; };

  // ------------------------------------------------------------------ list
  function access(d) {
    const parts = [];
    (d.jobs || []).forEach((j) => parts.push(`${j.name}${j.grade > 0 ? ' ' + j.grade + '+' : ''}`));
    (d.items || []).forEach((i) => parts.push(`item: ${i}`));
    (d.cids || []).forEach((c) => parts.push(`ID ${c}`));
    return parts.length ? parts.join(' · ') : 'Anyone can lock / unlock';
  }

  function renderCats() {
    const counts = {};
    doors.forEach((d) => { counts[d.category] = (counts[d.category] || 0) + 1; });
    let html = `<li data-cat="all" class="${filter === 'all' ? 'on' : ''}">All doors <span class="n">${doors.length}</span></li>`;
    categories.forEach((c) => {
      html += `<li data-cat="${esc(c)}" class="${filter === c ? 'on' : ''}"><span>${esc(c)}</span>
        <span class="n">${counts[c] || 0}</span>
        <span class="ops"><button class="mini" data-ren="${esc(c)}" title="Rename">✎</button>${c !== defaults.category ? `<button class="mini danger" data-del="${esc(c)}" title="Delete">✕</button>` : ''}</span></li>`;
    });
    $('cats').innerHTML = html;
  }

  function doorRow(d) {
    return `<div class="door" data-id="${d.id}">
      <div class="state ${d.locked ? 'locked' : 'open'}">${d.locked ? LOCKED : OPEN}</div>
      <div class="info">
        <div class="name">${esc(d.name)}</div>
        <div class="meta"><span class="badge">${TYPE_LABEL[d.type] || d.type}</span>${esc(access(d))}${d.autolock > 0 ? ` · auto-lock ${d.autolock}s` : ''}</div>
      </div>
      <div class="ops">
        <button class="sm" data-act="toggle">${d.locked ? 'Unlock' : 'Lock'}</button>
        <button class="sm" data-act="goto">Go to</button>
        <button class="sm" data-act="edit">Edit</button>
        <button class="sm danger" data-act="remove">Remove</button>
      </div></div>`;
  }

  function renderList() {
    const q = query.trim().toLowerCase();
    const shown = doors.filter((d) =>
      (filter === 'all' || d.category === filter) &&
      (!q || d.name.toLowerCase().includes(q) || d.category.toLowerCase().includes(q) || d.type.includes(q)));
    if (!shown.length) {
      $('list').innerHTML = `<div class="empty">${doors.length ? 'No doors match.' : 'No doors yet. Press <b>+ Add door</b>, then aim a pistol at a door and click it.'}</div>`;
      return;
    }
    const groups = {};
    shown.forEach((d) => { (groups[d.category] = groups[d.category] || []).push(d); });
    const order = categories.filter((c) => groups[c]).concat(Object.keys(groups).filter((c) => !categories.includes(c)));
    $('list').innerHTML = order.map((c) =>
      `<div class="group">${filter === 'all' ? `<h3>${esc(c)}</h3>` : ''}${groups[c].map(doorRow).join('')}</div>`).join('');
  }

  const render = () => { renderCats(); renderList(); };

  // ------------------------------------------------------------------ prompt
  let askDone = null;
  function ask({ title, text, value, input }) {
    return new Promise((resolve) => {
      $('askTitle').textContent = title;
      $('askText').textContent = text || '';
      $('askInput').classList.toggle('hidden', !input);
      $('askInput').value = value || '';
      $('askWrap').classList.remove('hidden');
      if (input) setTimeout(() => $('askInput').focus(), 30);
      askDone = (ok) => {
        $('askWrap').classList.add('hidden');
        askDone = null;
        resolve(ok ? (input ? $('askInput').value.trim() : true) : null);
      };
    });
  }
  $('askYes').onclick = () => askDone && askDone(true);
  $('askNo').onclick = () => askDone && askDone(false);
  $('askInput').addEventListener('keydown', (e) => { if (e.key === 'Enter') askDone && askDone(true); });

  // ------------------------------------------------------------------ form
  const need = () => (draft.type === 'double' ? 2 : 1);

  function renderForm() {
    $('formTitle').textContent = draft.id ? 'Edit door' : 'Add door';
    $('fName').value = draft.name;
    $('fCat').innerHTML = categories.map((c) => `<option ${c === draft.category ? 'selected' : ''}>${esc(c)}</option>`).join('');
    $('fDist').value = draft.distance;
    $('fAuto').value = draft.autolock;
    $('fSound').value = draft.sound;
    $('fItems').value = draft.items;
    $('fCids').value = draft.cids;
    $('fLocked').checked = draft.locked;
    document.querySelectorAll('#fType button').forEach((b) => b.classList.toggle('on', b.dataset.type === draft.type));
    renderJobs();
    renderPick();
    $('formErr').textContent = '';
  }

  function renderPick() {
    const n = draft.doors.length, want = need();
    const el = $('pickInfo');
    el.textContent = n >= want ? `✔ ${n} of ${want} picked` : `${n} of ${want} picked`;
    el.classList.toggle('ok', n >= want);
    $('btnPick').textContent = n ? 'Pick again' : 'Pick with pistol';
  }

  function renderJobs() {
    $('fJobs').innerHTML = draft.jobs.map((j, i) =>
      `<div class="jr"><input data-j="${i}" data-f="name" placeholder="job name e.g. police" value="${esc(j.name)}">
       <input data-j="${i}" data-f="grade" type="number" min="0" max="99" placeholder="min grade" value="${j.grade}">
       <button class="mini danger" data-jdel="${i}">✕</button></div>`).join('');
  }

  function openForm(door) {
    draft = door ? {
      id: door.id, name: door.name, category: door.category, type: door.type, doors: JSON.parse(JSON.stringify(door.doors)),
      distance: door.distance, autolock: door.autolock, sound: door.sound || 'click', jobs: JSON.parse(JSON.stringify(door.jobs || [])),
      items: (door.items || []).join(', '), cids: (door.cids || []).join(', '), locked: door.locked,
    } : {
      id: null, name: '', category: filter !== 'all' ? filter : defaults.category, type: 'single', doors: [],
      distance: defaults.distance, autolock: 0, sound: 'click', jobs: [], items: '', cids: '', locked: true,
    };
    $('formWrap').classList.remove('hidden');
    renderForm();
    $('fName').focus();
  }

  function readForm() {
    draft.name = $('fName').value;
    draft.category = $('fCat').value;
    draft.distance = parseFloat($('fDist').value) || defaults.distance;
    draft.autolock = parseInt($('fAuto').value, 10) || 0;
    draft.sound = $('fSound').value;
    draft.items = $('fItems').value;
    draft.cids = $('fCids').value;
    draft.locked = $('fLocked').checked;
  }

  const splitList = (s) => s.split(',').map((x) => x.trim()).filter(Boolean);

  $('fType').addEventListener('click', (e) => {
    const b = e.target.closest('button'); if (!b) return;
    readForm();
    draft.type = b.dataset.type;
    if (draft.doors.length > need()) draft.doors = draft.doors.slice(0, need());
    document.querySelectorAll('#fType button').forEach((x) => x.classList.toggle('on', x === b));
    renderPick();
  });

  $('btnJob').onclick = () => { readForm(); draft.jobs.push({ name: '', grade: 0 }); renderJobs(); };
  $('fJobs').addEventListener('input', (e) => {
    const i = e.target.dataset.j; if (i === undefined) return;
    draft.jobs[i][e.target.dataset.f] = e.target.dataset.f === 'grade' ? parseInt(e.target.value, 10) || 0 : e.target.value;
  });
  $('fJobs').addEventListener('click', (e) => {
    const b = e.target.closest('[data-jdel]'); if (!b) return;
    draft.jobs.splice(parseInt(b.dataset.jdel, 10), 1); renderJobs();
  });

  $('btnPick').onclick = () => { readForm(); post('dlPick', { count: need(), ignore: draft.id }); };
  $('btnCancel').onclick = () => { $('formWrap').classList.add('hidden'); draft = null; };

  $('btnSave').onclick = async () => {
    readForm();
    const err = $('formErr');
    if (!draft.name.trim()) return (err.textContent = 'Give the door a name.');
    if (draft.doors.length < need()) return (err.textContent = `Pick ${need()} door object${need() > 1 ? 's' : ''} first.`);
    const res = await admin({
      action: 'save',
      door: {
        id: draft.id, name: draft.name, category: draft.category, type: draft.type, doors: draft.doors,
        distance: draft.distance, autolock: draft.autolock, sound: draft.sound, locked: draft.locked,
        jobs: draft.jobs.filter((j) => j.name.trim()), items: splitList(draft.items), cids: splitList(draft.cids),
      },
    });
    if (!res.ok) return (err.textContent = res.error || 'Could not save.');
    $('formWrap').classList.add('hidden');
    draft = null;
    status('Door saved.');
  };

  // ------------------------------------------------------------------ list actions
  $('list').addEventListener('click', async (e) => {
    const b = e.target.closest('[data-act]'); if (!b) return;
    const id = parseInt(b.closest('.door').dataset.id, 10);
    const door = doors.find((d) => d.id === id); if (!door) return;
    if (b.dataset.act === 'toggle') {
      const r = await admin({ action: 'lock', id, locked: !door.locked });
      if (!r.ok) status(r.error, true);
    } else if (b.dataset.act === 'goto') {
      post('dlGoto', { id });
    } else if (b.dataset.act === 'edit') {
      openForm(door);
    } else if (b.dataset.act === 'remove') {
      const ok = await ask({ title: 'Remove door?', text: `"${door.name}" will be unlocked and deleted for good.` });
      if (!ok) return;
      const r = await admin({ action: 'delete', id });
      status(r.ok ? 'Door removed.' : r.error, !r.ok);
    }
  });

  // ------------------------------------------------------------------ categories
  $('cats').addEventListener('click', async (e) => {
    const ren = e.target.closest('[data-ren]'), del = e.target.closest('[data-del]');
    if (ren) {
      const from = ren.dataset.ren;
      const to = await ask({ title: 'Rename category', value: from, input: true });
      if (to && to !== from) {
        const r = await admin({ action: 'catRename', from, to });
        if (r.ok) { if (filter === from) filter = to; status('Category renamed.'); } else status(r.error, true);
      }
      return;
    }
    if (del) {
      const name = del.dataset.del;
      const ok = await ask({ title: 'Delete category?', text: `Doors in "${name}" move to ${defaults.category}.` });
      if (ok) {
        const r = await admin({ action: 'catDelete', name });
        if (r.ok) { if (filter === name) filter = 'all'; status('Category deleted.'); } else status(r.error, true);
      }
      return;
    }
    const li = e.target.closest('li'); if (!li) return;
    filter = li.dataset.cat; render();
  });

  $('btnCatAdd').onclick = async () => {
    const name = await ask({ title: 'New category', input: true });
    if (!name) return;
    const r = await admin({ action: 'catAdd', name });
    status(r.ok ? 'Category added.' : r.error, !r.ok);
  };

  $('btnAdd').onclick = () => openForm(null);
  $('search').addEventListener('input', (e) => { query = e.target.value; renderList(); });
  const close = () => { $('app').classList.add('hidden'); post('dlClose'); };
  $('btnClose').onclick = close;

  document.addEventListener('keydown', (e) => {
    if (e.key !== 'Escape' || $('app').classList.contains('hidden')) return;
    if (!$('askWrap').classList.contains('hidden')) return askDone && askDone(false);
    if (!$('formWrap').classList.contains('hidden')) { $('formWrap').classList.add('hidden'); draft = null; return; }
    close();
  });

  // key turning and the bolt sliding over, generated here so no sound file is needed
  const audio = new AudioContext();
  const noise = (at, length, freq, volume) => {
    const len = Math.floor(audio.sampleRate * length);
    const buf = audio.createBuffer(1, len, audio.sampleRate);
    const out = buf.getChannelData(0);
    for (let i = 0; i < len; i++) out[i] = (Math.random() * 2 - 1) * Math.pow(1 - i / len, 3);
    const src = audio.createBufferSource();
    const band = audio.createBiquadFilter();
    const gain = audio.createGain();
    src.buffer = buf;
    band.type = 'bandpass'; band.frequency.value = freq; band.Q.value = 1.5;
    gain.gain.value = volume;
    src.connect(band).connect(gain).connect(audio.destination);
    src.start(audio.currentTime + at);
  };
  const click = () => {
    audio.resume();
    noise(0.00, 0.020, 3500, 0.6);   // key catches
    noise(0.05, 0.090, 1800, 0.25);  // bolt sliding
    noise(0.15, 0.060, 700, 1.4);    // bolt clunks home
    noise(0.15, 0.015, 2800, 0.8);
  };

  // ------------------------------------------------------------------ messages from the game
  window.addEventListener('message', (e) => {
    const m = e.data || {};
    if (m.action === 'open') {
      doors = m.doors || []; categories = m.categories || []; defaults = m.defaults || defaults;
      filter = 'all'; query = ''; $('search').value = ''; status('');
      $('formWrap').classList.add('hidden'); $('askWrap').classList.add('hidden');
      $('app').classList.remove('hidden'); render();
    } else if (m.action === 'hide') {
      $('app').classList.add('hidden');
    } else if (m.action === 'picked') {
      $('app').classList.remove('hidden');
      if (draft && m.doors) { draft.doors = m.doors; renderPick(); }
      else if (!m.doors) status('Picking cancelled.');
    } else if (m.action === 'sync') {
      doors = m.doors || []; categories = m.categories || [];
      if (filter !== 'all' && !categories.includes(filter)) filter = 'all';
      render();
      if (draft) { const keep = $('fCat').value; $('fCat').innerHTML = categories.map((c) => `<option ${c === keep ? 'selected' : ''}>${esc(c)}</option>`).join(''); }
    } else if (m.action === 'state') {
      const d = doors.find((x) => x.id === m.id); if (d) { d.locked = m.locked; renderList(); }
    } else if (m.action === 'click') {
      click();
    } else if (m.action === 'icon') {
      const ic = $('lockicon');
      if (!m.show) return ic.classList.add('hidden');
      ic.classList.remove('hidden');
      ic.style.left = (m.x * 100) + 'vw'; ic.style.top = (m.y * 100) + 'vh';
      $('ic-locked').classList.toggle('hidden', !m.locked);
      $('ic-open').classList.toggle('hidden', !!m.locked);
    }
  });
})();

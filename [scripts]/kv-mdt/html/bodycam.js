// MDT page: active cameras
async function bodycams() {
  const draw = async () => {
    const d = await req('bodycams'); if (!d || page !== 'bodycams') return;
    const list = arr(d.list);
    const mine = add(el('div', null, 'card'), add(el('div', null, 'row'),
      add(el('div'), el('b', 'My bodycam'), badge(d.mine ? 'Live' : 'Off', d.mine ? 'red' : '')),
      d.mine ? btn('View', () => send('watch', { id: d.me }), 'primary') : null,
      btn(d.mine ? 'Turn off' : 'Turn on', async () => { if (await req('bodycamToggle')) draw(); })));
    $('view').replaceChildren(mine, el('small', list.length ? `${list.length} camera(s) recording` : 'No other cameras are recording. Officers switch theirs on with /bodycam.'),
      ...list.map(o => add(el('div', null, 'card'), add(el('div', null, 'row'),
        add(el('div'), o.callsign && badge(o.callsign), el('b', ` ${o.name}`), el('small', `  ${o.rank}`), badge('Live', 'red'), o.viewers ? badge(`${o.viewers} watching`) : null),
        btn('Watch', () => send('watch', { id: o.id }), 'primary')))));
  };
  await draw();
  if (page !== 'bodycams') return;
  clearInterval(dispatchTimer);
  dispatchTimer = setInterval(() => $('mdt').hidden ? clearInterval(dispatchTimer) : draw(), 3000);
}

// on screen panels
let watchedSince = 0, watchedId;
const who = i => [i.callsign, i.name].filter(Boolean).join('  ');
window.addEventListener('message', ({ data }) => {
  if (data.action === 'bcRec') {
    $('bc-rec').hidden = !data.on;
    $('bc-viewers').hidden = true;
    if (data.on) $('bc-who').textContent = who(data.info);
  } else if (data.action === 'bcViewers') {
    $('bc-viewers').hidden = !data.n;
    $('bc-viewers').textContent = `Being viewed (${data.n})`;
  } else if (data.action === 'bcView') {
    $('bc-view').hidden = !data.on;
    if (data.on) document.querySelectorAll('.bc-switch').forEach(e => e.hidden = !!data.info.self);
    $('bc-rec').classList.toggle('away', data.on);
    if (!data.on) { watchedId = null; return; }
    if (watchedId !== data.info.id) { watchedId = data.info.id; watchedSince = Date.now(); $('bc-street').textContent = ''; }
    $('bc-name').textContent = who(data.info);
    $('bc-sub').textContent = data.info.rank;
  } else if (data.action === 'bcStreet') $('bc-street').textContent = data.street;
});
setInterval(() => {
  const stamp = new Date().toLocaleString('en-GB');
  document.querySelectorAll('.bc-time').forEach(e => e.textContent = stamp);
  if (watchedId !== null && watchedSince) {
    const s = Math.floor((Date.now() - watchedSince) / 1000);
    $('bc-len').textContent = `${String(Math.floor(s / 60)).padStart(2, '0')}:${String(s % 60).padStart(2, '0')}`;
  }
}, 500);

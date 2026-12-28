// Dark Chat and Heist. Loaded last.
{
let chats = [], me = '', current = null, draft = '', draw = null;
// a hooded face in a bandana
const mask = () => el('span', { className: 'dc-mask', innerHTML: '<svg viewBox="0 0 24 24"><path d="M12 2C6 2 4 7 4 12l-1 8 4 2h10l4-2-1-8c0-5-2-10-8-10zm0 4c3 0 5 2 5 5H7c0-3 2-5 5-5zm-5 7h10l-5 7z"/></svg>' });
apps.mdt = { name: 'MDT', colour: '#1d4ed8', police: true, icon: 'M12 3l8 3v6c0 5-3.500 8-8 9-4.500-1-8-4-8-9V6z', draw: body =>
  body.append(el('div', { className: 'soon' }, tile(apps.mdt), el('h1', { textContent: 'Police MDT' }), el('p', { textContent: 'Incidents, warrants and person records' }),
    btn('Open MDT', () => { close(); post('mdt'); }))) };
apps.heist = { name: 'Heist', colour: '#b91c1c', vpn: true, icon: 'M5 11h14v10H5zM8 11V7a4 4 0 018 0v4M12 15v3', draw: body =>
  body.append(el('div', { className: 'soon' }, tile(apps.heist), el('h1', { textContent: 'Heist' }), el('p', { textContent: 'Take a contract and build your crew' }),
    btn('Open Heist Hub', () => { close(); post('heist'); }))) };

apps.chat = { name: 'Dark Chat', colour: '#161300', icon: 'M4 5h16v11H10l-5 4v-4H4zM8 10h8', draw: body => {
  const name = el('input', { placeholder: 'Name your crew', maxLength: 24 });
  const create = () => { if (name.value.trim()) { post('chatCreate', { name: name.value }); name.value = ''; } };
  name.onkeydown = e => { if (e.key === 'Enter') create(); };
  const list = el('div', { className: 'list' }), head = el('div', { className: 'dc-head' }), people = el('div', { className: 'dc-people', hidden: true });
  const log = el('div', { className: 'dc-log' }), input = el('input', { placeholder: 'Say it quietly…', maxLength: 300, value: draft, oninput: () => draft = input.value });
  const send = () => { if (input.value.trim() && current) { post('chatSend', { chat: current, body: input.value }); input.value = draft = ''; } };
  input.onkeydown = e => { if (e.key === 'Enter') send(); };
  const csn = el('input', { placeholder: 'CSN to add', maxLength: 60 });
  const add = () => { if (csn.value.trim()) { post('chatAdd', { chat: current, csn: csn.value }); csn.value = ''; } };
  csn.onkeydown = e => { if (e.key === 'Enter') add(); };
  const composer = el('div', { className: 'dc-send' }, input, btn('Send', send, 'primary'));

  draw = () => {
    if (!chats.some(c => c.id === current)) current = chats[0]?.id ?? null;
    const c = chats.find(c => c.id === current);
    list.replaceChildren(...chats.map(g => btn('# ' + g.name, () => { current = g.id; draft = input.value = ''; people.hidden = true; draw(); }, g.id === current ? 'item on' : 'item')));
    composer.hidden = !c;
    if (!c) {
      people.hidden = true; head.replaceChildren();
      return log.replaceChildren(el('div', { className: 'dc-empty' }, mask(), el('h1', { textContent: 'No crew yet' }), el('p', { textContent: 'Start one, or give your CSN to someone who can get you in.' })));
    }
    const owner = c.owner === me, members = Object.values(c.members);
    head.replaceChildren(el('h2', { textContent: c.name }), btn(`Crew (${members.length})`, () => people.hidden = !people.hidden),
      btn(owner ? 'Burn group' : 'Walk out', e => {
        const b = e.target;
        if (!b.dataset.sure) { b.dataset.sure = 1; return b.textContent = 'Press again to confirm'; }
        post('chatLeave', { chat: c.id });
      }));
    // the add box stays in place so half-typed text survives an update
    if (!people.firstChild) people.append(el('div', { className: 'row' }, csn, btn('Add', add, 'primary')), el('div', {}));
    people.firstChild.hidden = !owner;
    people.lastChild.replaceChildren(...members.map(m => el('div', { className: 'dc-member' },
      el('span', { textContent: `${m.alias}${m.cid === c.owner ? ' ★ boss' : ''}` }), el('small', { textContent: m.cid }),
      owner && m.cid !== me ? btn('Remove', () => post('chatLeave', { chat: c.id, csn: m.cid })) : '')));
    const messages = Object.values(c.messages);
    log.replaceChildren(...(messages.length ? messages.map(m => el('div', { className: 'dc-msg' + (m.cid === me ? ' mine' : '') },
      el('small', { textContent: `${m.alias} · ${new Date(m.at * 1000).toLocaleTimeString('en-GB', { hour: '2-digit', minute: '2-digit' })}` }), el('div', { textContent: m.body })))
      : [el('div', { className: 'dc-empty' }, mask(), el('p', { textContent: 'Nothing here yet. Keep names out of it.' }))]));
    log.scrollTop = log.scrollHeight;
  };
  body.append(el('div', { className: 'dc' }, el('div', { className: 'side' }, el('div', { className: 'dc-brand' }, mask(), el('b', { textContent: 'DARK CHAT' })), name, btn('+ New crew', create, 'primary'), list, el('small', { textContent: `Your CSN: ${data.id}` })),
    el('div', { className: 'main' }, head, people, log, composer)));
  draw(); post('chatLoad');
} };

const next = onmessage;
onmessage = e => {
  const d = e.data;
  if (d.type === 'chat') { chats = Object.values(d.chats || {}); me = d.me; if (app === 'chat') draw(); return; }
  if (!d.refresh && !['vpn', 'vpnfocus', 'mail', 'live'].includes(d.type)) { chats = []; current = null; draft = ''; }
  next(e);
  if (app === 'heist' && !data.vpn) open(null);
};
}

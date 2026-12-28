// Gang invite prompt. Loaded last. Works with the laptop closed; the game sends Y/N through client.lua.
{
const style = el('style', { textContent: `#invite{position:fixed;right:28px;top:42%;width:220px;padding:10px 12px;font-size:12px;border-radius:10px;background:#141826f5;border:1px solid #ffffff24;box-shadow:0 16px 50px #000b;z-index:99;display:flex;flex-direction:column;gap:7px;overflow:hidden}
#invite[hidden]{display:none}#invite h2{margin:0;font-size:13px}#invite p{margin:0;line-height:1.3}#invite .keys{display:flex;gap:6px}#invite .keys button{flex:1;padding:4px;font-size:12px}
#invite kbd{font:700 10px monospace;border:1px solid #fff8;border-radius:4px;padding:0 5px;margin-right:6px}#invite .yes{background:#1f9d55}#invite .no{background:#b4363b}
#invite u{position:absolute;left:0;bottom:0;height:2px;width:100%;transform-origin:left}` });
const box = el('div', { id: 'invite', hidden: true });
document.head.append(style);
document.body.append(box);
let timer;
const hide = () => { clearTimeout(timer); box.hidden = true; };
const answer = yes => { if (box.hidden) return; hide(); post('inviteAnswer', { yes }); };
const key = (letter, text, yes) => el('button', { className: yes ? 'yes' : 'no', onclick: () => answer(yes) }, el('kbd', { textContent: letter }), text);
const show = d => {
  hide();
  const bar = el('u', { style: 'background:#4f8cff' });
  box.replaceChildren(el('h2', { textContent: d.title }), el('p', { textContent: d.text }),
    el('div', { className: 'keys' }, key('Y', 'Accept', true), key('N', 'Decline', false)), bar);
  box.hidden = false;
  bar.animate([{ transform: 'scaleX(1)' }, { transform: 'scaleX(0)' }], { duration: d.seconds * 1000, fill: 'forwards' });
  timer = setTimeout(hide, d.seconds * 1000);
};
const next = onmessage;
onmessage = e => { // never passed on, so an invite can't open the laptop
  if (e.data.type === 'invite') return show(e.data);
  if (e.data.type === 'inviteClose') return hide();
  // just joined: if the laptop is open, go straight to the gang app (it needs the VPN)
  if (e.data.type === 'joined') { if (!$('laptop').hidden && data.vpn) { view.section = 'map'; view.tab = 0; desktop(); open('gang'); } return; }
  next(e);
};
// while the laptop has focus the game can't see the keys, so listen here too
addEventListener('keydown', e => {
  if (e.repeat || /INPUT|TEXTAREA|SELECT/.test(document.activeElement?.tagName)) return;
  const k = e.key.toLowerCase();
  if (k === 'y' || k === 'n') answer(k === 'y');
});
}

// First-time setup, sign-in screen and factory reset. Loaded last.
{
const lock = el('div', { id: 'lock', hidden: true });
$('laptop').append(lock);
const fresh = () => ({ wall: 'live:city', bright: 100, h24: true, v2: true });
const account = () => load('account', null);
const field = (placeholder, type = 'text') => el('input', { placeholder, type, maxLength: 24, autocomplete: 'off' });
const panel = (...kids) => { lock.replaceChildren(el('div', { className: 'lockbox' }, ...kids)); lock.hidden = false; };
const enter = (input, run) => input.onkeydown = e => { if (e.key === 'Enter') run(); };
const avatar = user => {
  const face = el('div', { className: 'face', textContent: user.name.charAt(0).toUpperCase() });
  if (user.pic) { const img = el('img', { src: user.pic, alt: '' }); img.onerror = () => img.remove(); face.append(img); }
  return face;
};
function profileCard() {
  const user = account() || { name: String(data.id), pass: '' };
  const url = el('input', { placeholder: 'Paste a picture or GIF link', style: 'flex:1' }), msg = el('small');
  const update = pic => { save('account', { ...user, pic }); open('settings'); };
  const use = () => {
    const link = url.value.trim();
    if (!/^https?:\/\/\S+$/i.test(link)) return msg.textContent = 'Paste a link that starts with http:// or https://';
    msg.textContent = 'Loading picture…';
    const test = el('img');
    test.onload = () => update(link);
    test.onerror = () => msg.textContent = 'Could not load it. Use the link to the picture itself, not the page it is on.';
    test.src = link;
  };
  enter(url, use);
  return el('div', { className: 'card' }, el('b', { textContent: 'Profile picture' }),
    el('div', { className: 'row' }, avatar(user), url, btn('Set picture', use, 'primary'), user.pic ? btn('Remove', () => update('')) : ''), msg);
}
const steps = n => el('div', { className: 'dots' }, ...[0, 1, 2].map(i => el('i', { className: i === n ? 'on' : '' })));

function welcome() {
  panel(el('h1', { textContent: 'Welcome to your new laptop' }), el('p', { textContent: 'Set up your account and make it yours. It takes under a minute.' }),
    btn('Get started', () => makeAccount(), 'primary'), btn('Shut down', close));
}
function makeAccount() {
  const name = field('Your name'), pass = field('Password (leave empty for none)', 'password'), again = field('Repeat password', 'password'), msg = el('small');
  const next = () => {
    if (!name.value.trim()) return msg.textContent = 'Type a name to continue.';
    if (pass.value !== again.value) return msg.textContent = 'The passwords do not match.';
    personalise({ name: name.value.trim(), pass: pass.value });
  };
  [name, pass, again].forEach(i => enter(i, next));
  panel(steps(0), el('h1', { textContent: 'Create your account' }), name, pass, again, msg, btn('Next', next, 'primary'));
  name.focus();
}
function personalise(user) {
  const choose = (key, value, b) => { prefs[key] = value; applyPrefs(); for (const x of b.parentElement.children) x.classList.toggle('on', x === b); };
  const option = (label, key, value, style = '') => { const b = btn(label, () => choose(key, value, b), prefs[key] === value ? 'on' : ''); b.style.cssText = style; return b; };
  panel(steps(1), el('h1', { textContent: 'Make it yours' }),
    el('b', { textContent: 'Wallpaper' }), el('div', { className: 'row' }, ...[['Night city', 'live:city'], ['Sunset', 'live:synth'], ['Aurora', 'live:aurora'], ['Rain', 'live:rain']].map(([l, v]) => option(l, 'wall', v))),
    el('b', { textContent: 'Colour' }), el('div', { className: 'row' }, ...accents.map(c => option('', 'accent', c, `background:${c};width:34px;height:34px`))),
    el('b', { textContent: 'Clock' }), el('div', { className: 'row' }, option('24 hour', 'h24', true), option('12 hour', 'h24', false)),
    btn('Next', () => finish(user), 'primary'));
}
function finish(user) {
  panel(steps(2), avatar(user), el('h1', { textContent: `All set, ${user.name}` }), el('p', { textContent: 'Your laptop is ready to use.' }),
    btn('Start using it', () => { save('account', user); lock.hidden = true; }, 'primary'));
}
function signIn() {
  const user = account(), pass = field('Password', 'password'), msg = el('small');
  const go = () => { if (user.pass && pass.value !== user.pass) { pass.value = ''; return msg.textContent = 'Wrong password. Try again.'; } lock.hidden = true; };
  enter(pass, go);
  const forgot = btn('Forgot password? Factory reset', () => confirmTwice(forgot, wipe), 'quiet');
  const time = new Date().toLocaleTimeString('en-GB', { hour: '2-digit', minute: '2-digit', hour12: !prefs.h24 });
  panel(el('div', { className: 'time', textContent: time }), avatar(user), el('h1', { textContent: user.name }),
    ...(user.pass ? [pass, msg] : []), btn('Sign in', go, 'primary'), btn('Shut down', close), ...(user.pass ? [forgot] : []));
  pass.focus();
}
const start = () => account() ? signIn() : welcome();

function confirmTwice(button, run) {
  if (button.dataset.sure) return run();
  const label = button.textContent;
  button.dataset.sure = 1; button.textContent = 'Press again to erase everything';
  setTimeout(() => { delete button.dataset.sure; button.textContent = label; }, 3000);
}
function wipe() {
  try {
    for (const key of Object.keys(localStorage)) {
      const mine = window.disk ? key.startsWith('kv-' + window.disk) : key.startsWith('kv-') && !key.includes(':') && (key.endsWith(data.id) || key === 'kv-prefs' || key === 'kv-account');
      if (mine) localStorage.removeItem(key);
    }
  } catch {}
  prefs = fresh(); applyPrefs(); open(null); desktop(); taskbar();
  // the widget list is cached, so force it to reload
  window.disk += ''; dispatchEvent(new Event('laptop-reset'));
  welcome();
}

const draw = apps.settings.draw;
apps.settings.draw = body => {
  draw(body);
  const reset = btn('Factory reset', () => confirmTwice(reset, wipe));
  body.querySelector('.main').prepend(profileCard());
  body.querySelector('.main').append(el('div', { className: 'card' }, el('b', { textContent: 'Reset this laptop' }),
    el('small', { textContent: 'Erases your account, notes, wallpapers, widgets, layout, apps and high scores. Emails are kept.' }), el('div', { className: 'row' }, reset),
    el('div', { className: 'row' }, btn('Lock laptop', () => { open(null); signIn(); }))));
};

// each laptop item gets its own storage; the first one a character opens keeps their old data
function mount(d) {
  window.disk = d.serial ? d.serial + ':' : '';
  try {
    if (d.serial && !localStorage.getItem('kv-claimed-' + d.id)) {
      for (const key of Object.keys(localStorage)) if (key.startsWith('kv-') && !key.includes(':') && (key.endsWith(d.id) || key === 'kv-prefs')) localStorage.setItem('kv-' + window.disk + key.slice(3), localStorage.getItem(key));
      localStorage.setItem('kv-claimed-' + d.id, '1');
    }
  } catch {}
  prefs = load('prefs', fresh());
}
// the power button asks what to do instead of shutting straight down
const power = el('div', { id: 'powermenu', hidden: true },
  btn('Sign out', () => { power.hidden = true; open(null); signIn(); }),
  btn('Shut down', () => { power.hidden = true; close(); }));
$('desk').append(power);
$('power').onclick = () => { $('menu').hidden = true; power.hidden = !power.hidden; };
addEventListener('pointerdown', e => { if (!power.contains(e.target) && e.target !== $('power')) power.hidden = true; }, true);

const inner = onmessage;
onmessage = e => {
  const d = e.data, opening = !d.refresh && !['vpn', 'vpnfocus', 'mail', 'live'].includes(d.type);
  if (opening) mount(d);
  inner(e);
  if (opening) { power.hidden = true; open(null); start(); }
};
}

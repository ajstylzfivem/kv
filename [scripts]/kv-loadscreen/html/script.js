const $ = id => document.getElementById(id);

$('name').textContent = CONFIG.name;

// logo: only swap out the badge once the image has really loaded
const logo = $('logo');
logo.onload = () => { logo.hidden = false; $('badge').hidden = true; };
logo.src = CONFIG.logo;

// background video (the dark background stays if there is no file)
const video = $('video');
video.muted = true;
video.onerror = () => { video.hidden = true; };
video.src = CONFIG.video;
video.play().catch(() => {});

// music
const music = $('music');
music.src = CONFIG.music;
music.volume = CONFIG.volume;
$('volume').value = CONFIG.volume;
const play = () => music.play().catch(() => {});
play();
document.addEventListener('click', play, { once: true });

// space bar pauses and resumes the music
document.addEventListener('keydown', e => {
    if (e.code !== 'Space') return;
    e.preventDefault();   // stops space also pressing a focused button
    if (e.repeat) return;
    document.removeEventListener('click', play);   // a later click must not undo a pause
    if (music.paused) play(); else music.pause();
});
document.addEventListener('keyup', e => { if (e.code === 'Space') e.preventDefault(); });

$('volume').oninput = e => { music.volume = Number(e.target.value); };
$('mute').onclick = () => {
    music.muted = !music.muted;
    $('mute').textContent = music.muted ? 'Unmute' : 'Mute';
};

// real loading progress sent by FiveM (never goes backwards)
let shown = 0;
window.addEventListener('message', e => {
    if (!e.data || e.data.eventName !== 'loadProgress') return;
    shown = Math.max(shown, Math.min(100, Math.round(e.data.loadFraction * 100)));
    $('fill').style.width = shown + '%';
    $('pct').textContent = shown + '%';
    $('bar').setAttribute('aria-valuenow', shown);
});

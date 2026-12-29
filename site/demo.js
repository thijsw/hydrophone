// The player in the app window, the queue and the mini player on this page.
// It keeps time but makes no sound.
const album = [
  ['Meridian', 200], ['Parallax', 229], ['Null island', 252], ['Dateline', 187],
  ['Afterimage', 305], ['Fall line', 241], ['Longitude', 276], ['Home waters', 318],
];
const afterwards = [
  ['Sodium glow', 315, 'Glass Harbor', 'undertow'], ['Winter arcade', 266, 'Fjordlight', 'aurora'],
  ['Oscillator bay', 270, 'Salt &amp; Circuitry', 'analog'], ['Fathom', 251, 'Glass Harbor', 'undertow'],
  ['Last ferry', 207, 'Fjordlight', 'aurora'], ['Tideline', 262, 'Glass Harbor', 'undertow'],
];
const startedAt = (22 * 60 + 14) * 60;
const queueLength = 6;
const icons = {
  Pause: 'M6 4h4v16H6zM14 4h4v16h-4z',
  Play: 'M7 4.5v15a1 1 0 0 0 1.5.86l12.5-7.5a1 1 0 0 0 0-1.72L8.5 3.64A1 1 0 0 0 7 4.5z',
};

let current = 0, position = 83, playing = true;

const all = (selector) => document.querySelectorAll(selector);
const show = (name, text) => all(`[data-show=${name}]`).forEach((el) => { el.textContent = text; });
const pair = (big, small) => `${big}:${String(small).padStart(2, '0')}`;
const duration = (seconds) => pair(Math.floor(seconds / 60), seconds % 60);
const clock = (seconds) => pair(Math.floor(seconds / 3600) % 24, Math.floor(seconds / 60) % 60);

function play(index) {
  current = (index + album.length) % album.length;
  position = 0;
  playing = true;
  render();
}

function renderTime() {
  show('position', duration(position));
  all('.scrub .bar i').forEach((el) => { el.style.width = `${100 * position / album[current][1]}%`; });
}

function render() {
  const [title, length] = album[current];
  show('title', title);
  show('length', duration(length));

  all('.track-list button').forEach((row, index) => row.classList.toggle('current', index === current));
  document.body.classList.toggle('playing', playing);
  all('[data-do=toggle]').forEach((button) => {
    const label = playing ? 'Pause' : 'Play';
    button.ariaLabel = label;
    button.querySelector('path').setAttribute('d', icons[label]);
  });

  const upNext = album.slice(current + 1, current + 3)
    .map(([name, seconds]) => [name, seconds, 'Ada Lark', 'meridian'])
    .concat(afterwards).slice(0, queueLength);
  let time = startedAt + length;
  upNext.forEach(([name, seconds, artist, cover], index) => {
    all(`.queue-list > :nth-child(${index + 1})`).forEach((row) => {
      row.disabled = cover !== 'meridian';
      row.innerHTML = `<svg class="cover" aria-hidden="true"><use href="#${cover}"/></svg>
        <span><b>${name}</b><small>${artist}</small></span><span class="num">${clock(time)}</span>`;
    });
    time += seconds;
  });
  show('ends', clock(time));
  renderTime();
}

all('.track-list').forEach((list) => {
  list.innerHTML = album.map(([name, seconds], index) => `<button class="track">
    <span class="num">${index + 1}</span><span class="bars" aria-hidden="true"><i></i><i></i><i></i></span>
    <span>${name}</span><span class="num">${duration(seconds)}</span></button>`).join('');
  [...list.children].forEach((row, index) => { row.onclick = () => play(index); });
});
all('.queue-list').forEach((list) => {
  list.innerHTML = '<button class="song"></button>'.repeat(queueLength);
  [...list.children].forEach((row, index) => { row.onclick = () => play(current + 1 + index); });
});
all('[data-do=previous]').forEach((button) => { button.onclick = () => play(current - 1); });
all('[data-do=next]').forEach((button) => { button.onclick = () => play(current + 1); });
all('[data-do=toggle]').forEach((button) => { button.onclick = () => { playing = !playing; render(); }; });

const calm = matchMedia('(prefers-reduced-motion: reduce)');
setInterval(() => {
  if (!playing || calm.matches) return;
  position += 1;
  if (position < album[current][1]) renderTime(); else play(current + 1);
}, 1000);
render();

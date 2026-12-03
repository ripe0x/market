// The Scores explorer. Art first: any address renders, plays and exports with no wallet and no
// network. Chain reads and claims load on demand from chain.mjs.
import {svg} from './score.mjs';
import {notation} from './music.mjs';
import {toMidi} from './midi.mjs';
import {play} from './player.mjs';
import {makeGifAsync} from './gif.mjs';

const $ = id => document.getElementById(id);
const short = a => `${a.slice(0, 6)}…${a.slice(-4)}`;
const randomAddress = () => '0x' + Array.from(crypto.getRandomValues(new Uint8Array(20)), b => b.toString(16).padStart(2, '0')).join('');
const isHexAddress = s => /^0x[0-9a-fA-F]{40}$/.test(s);
const ZERO = '0x0000000000000000000000000000000000000000';

let chain;          // chain.mjs, loaded on first use
let ctx;            // read client
let wal;            // connected wallet
let subject = isHexAddress(location.hash.slice(1)) ? location.hash.slice(1) : randomAddress();
let ensName = null;
let playing = null;

const say = (el, text, err = false) => { el.textContent = text; el.classList.toggle('err', err); };

function download(data, name, type) {
  const url = URL.createObjectURL(data instanceof Blob ? data : new Blob([data], {type}));
  const a = Object.assign(document.createElement('a'), {href: url, download: name});
  a.click();
  setTimeout(() => URL.revokeObjectURL(url), 1000);
}

// ---- score ----

function renderScore() {
  const frame = $('frame');
  frame.querySelector('svg')?.remove();
  frame.insertAdjacentHTML('afterbegin', svg(subject, $('treatment').value));
  frame.querySelector('svg').setAttribute('role', 'img');
  frame.querySelector('svg').setAttribute('aria-label', `Score of ${subject}`);
  const n = notation(subject);
  $('listen').textContent = `${n.events.length} notes · ${n.events.filter(e => e.sustained).length} held · 25 beats`;
}

function renderFacts(st) {
  const rows = [['Subject', subject]];
  if (ensName) rows.push(['ENS', ensName]);
  if (st?.deployed) {
    rows.push(['Kind', st.isOrder ? `Market order, ${st.orderState}` : 'Address']);
    rows.push(['Score', st.owner ? `minted · owner ${st.owner}` : 'not minted']);
    if (st.isOrder && st.orderState === 'executed' && !st.owner) rows.push(['Archive claimant', st.claimant]);
  }
  $('facts').innerHTML = rows.map(([k, v]) => `<dt>${k}</dt><dd>${v}</dd>`).join('');
  if (st?.card) {
    const dd = document.createElement('dd');
    const img = Object.assign(document.createElement('img'), {src: st.card.image, alt: st.card.name, width: 120});
    dd.append(img, Object.assign(document.createElement('p'), {className: 'note', textContent: `${st.card.name}. ${st.card.description}`}));
    $('facts').append(Object.assign(document.createElement('dt'), {textContent: 'Actions token'}), dd);
  }
}

function button(label, onClick, primary = false) {
  const b = Object.assign(document.createElement('button'), {textContent: label, className: primary ? 'primary' : ''});
  b.onclick = onClick;
  return b;
}

function note(text) {
  return Object.assign(document.createElement('p'), {className: 'note', textContent: text});
}

async function run(label, fn) {
  const buttons = [...$('claims').querySelectorAll('button')];
  buttons.forEach(b => (b.disabled = true));
  say($('txStatus'), `${label}: confirm in your wallet…`);
  try {
    const hash = await fn();
    say($('txStatus'), `${label}: done · ${short(hash)}`);
    await refresh();
  } catch (e) {
    say($('txStatus'), chain.explain(e), true);
  } finally {
    buttons.forEach(b => (b.disabled = false));
  }
}

function renderClaims(st) {
  const box = $('claims');
  box.replaceChildren();
  if (!st) return;
  if (!st.deployed) {
    box.append(note('Scores is not deployed on this network yet. Viewing, listening and exports work without it.'));
    return;
  }
  const me = wal?.account;
  const same = a => me && a && a.toLowerCase() === me.toLowerCase();
  if (st.owner) {
    box.append(note(same(st.owner) ? 'You own this score.' : 'This score is minted. It can change hands only by transfer.'));
    return;
  }
  if (st.isOrder) {
    if (st.orderState !== 'executed') {
      box.append(note('Kept for this order\'s archive. Once the order executes, its final holder may claim it; a canceled or expired order never qualifies.'));
    } else if (same(st.claimant)) {
      box.append(note('You held this order when it executed. Its score is yours to claim, free apart from gas.'));
      box.append(button('Claim the archive', () => run('Archive claim', () => chain.claimArchive(ctx, wal, subject, me)), true));
    } else {
      box.append(note(`Only the final holder, ${short(st.claimant)}, can claim this archive.`));
    }
    return;
  }
  if (subject.toLowerCase() === ZERO) {
    box.append(note('The zero address renders but cannot be minted.'));
    return;
  }
  if (same(subject)) {
    box.append(note('This is your address. Its score is yours to claim, free apart from gas.'));
    box.append(button('Claim my score', () => run('Claim', () => chain.claim(ctx, wal, me)), true));
    const to = Object.assign(document.createElement('input'), {placeholder: 'Recipient address', spellcheck: false});
    to.setAttribute('aria-label', 'Recipient for a signed claim');
    const out = Object.assign(document.createElement('textarea'), {readOnly: true, hidden: true});
    out.setAttribute('aria-label', 'Signed claim');
    const sign = button('Sign a claim for this recipient', async () => {
      try {
        if (!isHexAddress(to.value.trim())) throw Error('Enter the recipient as a 0x address.');
        out.value = JSON.stringify(await chain.signClaim(ctx, wal, to.value.trim()), null, 1);
        out.hidden = false;
        say($('txStatus'), 'Signed. Anyone can submit it within 7 days; it mints to that recipient only.');
      } catch (e) { say($('txStatus'), chain.explain(e), true); }
    });
    box.append(fold('Let someone else mint it to a recipient you choose', to, sign, out));
    return;
  }
  box.append(note('Only this address can claim its score, directly or by signing a claim that anyone can submit.'));
  const pasted = Object.assign(document.createElement('textarea'), {placeholder: '{"subject":…,"recipient":…,"deadline":…,"signature":…}', spellcheck: false});
  pasted.setAttribute('aria-label', 'Signed claim to submit');
  box.append(fold('Submit a signed claim', pasted,
    button('Submit', () => {
      let c;
      try { c = JSON.parse(pasted.value); } catch { return say($('txStatus'), 'That is not a signed claim.', true); }
      if (c.subject?.toLowerCase() !== subject.toLowerCase()) return say($('txStatus'), 'That claim is for another address.', true);
      run('Signed claim', () => chain.claimSigned(ctx, wal, c));
    })));
}

function fold(summary, ...children) {
  const d = document.createElement('details');
  const body = Object.assign(document.createElement('div'), {className: 'claims'});
  body.append(...children);
  d.append(Object.assign(document.createElement('summary'), {textContent: summary}), body);
  return d;
}

async function chainCtx() {
  chain ??= await import('./chain.mjs');
  if (!ctx) {
    const cfg = chain.config();
    ctx = await chain.connectRead(cfg);
    $('network').textContent = cfg.scores ? `Chain ${cfg.chainId} · Scores ${short(cfg.scores)}` : `Chain ${cfg.chainId} · not deployed`;
  }
  return ctx;
}

async function refresh() {
  renderFacts(null);
  try {
    await chainCtx();
    const st = await chain.status(ctx, subject);
    renderFacts(st);
    renderClaims(st);
  } catch (e) {
    renderClaims(null);
    say($('findStatus'), `Chain unavailable: ${chain ? chain.explain(e) : e.message}. The score still renders, plays and exports.`, true);
  }
}

async function show(address, name = null) {
  stopPlayback();
  subject = address;
  ensName = name;
  history.replaceState(null, '', `${location.pathname}${location.search}#${address}`);
  renderScore();
  say($('txStatus'), '');
  await refresh();
}

$('find').onsubmit = async e => {
  e.preventDefault();
  const input = $('subject').value;
  if (!input.trim()) return;
  if (isHexAddress(input.trim())) { say($('findStatus'), ''); return show(input.trim()); }
  say($('findStatus'), 'Resolving…');
  try {
    await chainCtx();
    const r = await chain.resolve(input, ctx);
    say($('findStatus'), r.name ? `${r.name} → ${r.address}` : '');
    await show(r.address, r.name);
  } catch (err) {
    say($('findStatus'), chain ? chain.explain(err) : err.message, true);
  }
};

$('connect').onclick = async () => {
  try {
    await chainCtx();
    wal = await chain.wallet(ctx);
    $('connect').textContent = `${short(wal.account)}${wal.local ? ' (local test account)' : ''}`;
    await refresh();
  } catch (e) {
    say($('txStatus'), chain ? chain.explain(e) : e.message, true);
  }
};

// ---- listening ----

function stopPlayback() {
  playing?.stop();
  playing = null;
  $('play').textContent = 'Play';
  $('play').setAttribute('aria-pressed', 'false');
  $('playhead').classList.remove('on');
}

$('play').onclick = () => {
  if (playing) return stopPlayback();
  try {
    const head = $('playhead');
    head.classList.add('on');
    playing = play(notation(subject), {
      bpm: Number($('bpm').value),
      instrument: $('instrument').value,
      onFrame: unit => (head.style.top = `${((48 + unit * 1.04) / 420) * 100}%`),
    });
    $('play').textContent = 'Stop';
    $('play').setAttribute('aria-pressed', 'true');
    const mine = playing;
    playing.done.then(() => { if (playing === mine) stopPlayback(); });
  } catch (e) {
    say($('txStatus'), e.message, true);
  }
};

// ---- exports ----

$('treatment').onchange = renderScore;
$('dlSvg').onclick = () => download(svg(subject, $('treatment').value), `score-${subject}-${$('treatment').value}.svg`, 'image/svg+xml');
$('dlMidi').onclick = () => download(toMidi(notation(subject), {bpm: Number($('bpm').value)}), `score-${subject}.mid`, 'audio/midi');
$('dlNotes').onclick = () => download(JSON.stringify(notation(subject), null, 1), `score-${subject}.notation.json`, 'application/json');
$('dlPng').onclick = async () => {
  const w = Number($('pngWidth').value), h = (w * 7) / 5;
  const img = new Image();
  img.src = `data:image/svg+xml;base64,${btoa(svg(subject, $('treatment').value))}`;
  await img.decode();
  const canvas = Object.assign(document.createElement('canvas'), {width: w, height: h});
  canvas.getContext('2d').drawImage(img, 0, 0, w, h);
  canvas.toBlob(b => download(b, `score-${subject}-${w}.png`), 'image/png');
};

// ---- collection ----

async function collection() {
  try {
    await chainCtx();
    if (!ctx.cfg.scores) return say($('collectionNote'), 'No Scores contract on this network yet.');
    const list = await chain.minted(ctx);
    say($('collectionNote'), list.length ? `${list.length} most recent mints` : 'Nothing minted yet.');
    $('minted').innerHTML = list.map(a => `<button data-a="${a}" title="${a}" aria-label="Score of ${a}">${svg(a)}</button>`).join('');
  } catch (e) {
    say($('collectionNote'), `Collection unavailable: ${chain ? chain.explain(e) : e.message}`, true);
  }
}
$('minted').onclick = e => {
  const b = e.target.closest('button');
  if (b) { show(b.dataset.a); scrollTo({top: 0, behavior: 'smooth'}); }
};

// ---- loop and GIF ----

let loop = [], at = 0, timer = null, looping = true, exporting = null;
const loopRender = () => {
  $('loopFrame').innerHTML = svg(loop[at], $('loopTreatment').value);
  $('loopStatus').textContent = `${at + 1} / ${loop.length} · ${loop[at]}`;
  for (const b of $('loopGrid').children) b.classList.toggle('active', Number(b.dataset.i) === at);
};
const loopGrid = () => {
  $('loopGrid').innerHTML = loop.map((a, i) => `<button data-i="${i}" title="${a}" aria-label="Score of ${a}">${svg(a, $('loopTreatment').value)}</button>`).join('');
  loopRender();
};
const loopTimer = () => {
  clearInterval(timer);
  if (looping) timer = setInterval(() => { at = (at + 1) % loop.length; loopRender(); }, Math.max(20, Math.min(2000, Number($('duration').value) || 200)));
  $('loopPlay').textContent = looping ? 'Pause' : 'Play';
  $('loopPlay').setAttribute('aria-pressed', String(looping));
};
const fresh = () => {
  const n = Math.max(12, Math.min(400, Math.floor(Number($('count').value) || 96)));
  $('count').value = n;
  loop = Array.from({length: n}, randomAddress);
  at = 0;
  loopGrid();
  loopTimer();
};
$('fresh').onclick = fresh;
$('loopPlay').onclick = () => { looping = !looping; loopTimer(); };
$('loopTreatment').onchange = loopGrid;
$('duration').onchange = loopTimer;
$('loopGrid').onclick = e => {
  const b = e.target.closest('button');
  if (!b) return;
  at = Number(b.dataset.i);
  looping = false;
  loopTimer();
  loopRender();
};
$('gif').onclick = async () => {
  if (exporting) return exporting.abort();
  exporting = new AbortController();
  const bar = $('gifProgress');
  const durationMs = Math.max(20, Math.min(2000, Math.round((Number($('duration').value) || 200) / 10) * 10));
  const width = Number($('gifWidth').value);
  bar.hidden = false;
  bar.value = 0;
  $('gif').textContent = 'Cancel export';
  try {
    const data = await makeGifAsync([...loop], {width, durationMs, treatment: $('loopTreatment').value},
      (n, total) => (bar.value = n / total), exporting.signal);
    download(data, `scores-loop-${loop.length}x${durationMs}ms-${width}.gif`, 'image/gif');
    $('loopStatus').textContent = `Exported ${loop.length} frames, ${width} × ${(width * 7) / 5}, ${durationMs} ms each, looping.`;
  } catch (e) {
    $('loopStatus').textContent = e.name === 'AbortError' ? 'Export canceled.' : e.message;
  } finally {
    exporting = null;
    bar.hidden = true;
    $('gif').textContent = 'Export GIF';
  }
};

renderScore();
fresh();
refresh();
collection();

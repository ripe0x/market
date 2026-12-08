// node --test scores/web/test/*.test.mjs
// Everything compares against the approved, byte-pinned generator (shared-phrases-0.1.0) that
// the page ships: the vendored reference engines. Nothing here re-implements the artwork.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import crypto from 'node:crypto';
import fs from 'node:fs';
import zlib from 'node:zlib';
import { createRequire } from 'node:module';

const require = createRequire(import.meta.url);
const web = new URL('../', import.meta.url);
const handoff = new URL('../../../docs/actions-scores-handoff/', import.meta.url);

// Requiring the UMD engines sets globalThis.ActionsScore / ActionsPhrases / ScoreGIF, exactly as
// the classic <script> tags do in the page, so the modules under test resolve them the same way.
const P = require(new URL('phrase-engine.js', web).pathname);
require(new URL('score-gif.js', web).pathname);
const sha256 = buf => crypto.createHash('sha256').update(buf).digest('hex');

const { png } = await import('../image.mjs');
const { makeGif, COUNT, WIDTH, HEIGHT, DELAY } = await import('../gif.mjs');

const release = JSON.parse(fs.readFileSync(new URL('RELEASE.json', handoff)));
const sample = '0x5fa643273120aeba3445ef690db6222fde97a7c2';

// ---- the generator is the approved, unmodified source ----

test('vendored engines are byte-identical to the approved reference (pinned SHA-256)', () => {
  for (const [name, digest] of Object.entries(release.sourceSha256)) {
    const base = name.split('/').pop();                // reference/<file>.js -> <file>.js
    assert.equal(sha256(fs.readFileSync(new URL(base, web))), digest, base);
  }
  assert.equal(P.version, 'shared-phrases-0.1.0');
});

test('render reproduces the approved example SVGs byte for byte (canonical)', () => {
  const examples = JSON.parse(fs.readFileSync(new URL('examples/addresses.json', handoff)));
  const addrs = [...new Set([].concat(...Object.values(examples).filter(Array.isArray))
    .map(x => x && x.address).filter(a => typeof a === 'string' && /^0x[0-9a-f]{40}$/.test(a)))];
  let checked = 0;
  for (let i = 1; i <= 6; i++) {
    const want = fs.readFileSync(new URL(`examples/score-${i}.svg`, handoff), 'utf8').trim();
    const match = addrs.find(a => P.render(a, 'canonical') === want);
    assert.ok(match, `example score-${i}.svg has no reproducing address`);
    checked++;
  }
  assert.equal(checked, 6);
});

test('all four treatments render and differ where the palette differs', () => {
  const svgs = new Map(['canonical', 'neutral', 'bw', 'wb'].map(t => [t, P.render(sample, t)]));
  for (const s of svgs.values()) assert.match(s, /^<svg xmlns=.*width="300" height="420".*<\/svg>$/s);
  assert.notEqual(svgs.get('bw'), svgs.get('wb'));
  assert.throws(() => P.render(sample, 'sepia'), /supported impression/);
});

// ---- native SVG recovery ----

test('exported SVG recovers its subject and reproduces the exact image for every treatment', () => {
  for (const addr of [sample, '0x236f7b409670d400c0a2473f8a280d14fcddcffd', P.corpus(1, 7)[0]]) {
    for (const treatment of ['canonical', 'neutral', 'bw', 'wb']) {
      const drawn = P.render(addr, treatment);
      const r = P.recoverSVG(drawn);
      assert.equal(r.address.toLowerCase(), P.normalizeAddress(addr).toLowerCase(), addr);
      // The recovered (address, treatment) must redraw the exact same bytes. Treatment is
      // only unambiguous where the palette is distinct: bw and wb never collide with another.
      assert.equal(P.render(r.address, r.treatment), drawn, `${addr} ${treatment}`);
      if (treatment === 'bw' || treatment === 'wb') assert.equal(r.treatment, treatment);
    }
  }
  // An accented canonical image is distinct from neutral, so it recovers as canonical.
  const accented = '0x236f7b409670d400c0a2473f8a280d14fcddcffd';
  assert.ok(P.describe(accented, 'canonical').accent, 'fixture should be accented');
  assert.notEqual(P.render(accented, 'canonical'), P.render(accented, 'neutral'));
  assert.equal(P.recoverSVG(P.render(accented, 'canonical')).treatment, 'canonical');
  assert.throws(() => P.recoverSVG('<svg>not a score</svg>'), /supported score format/);
});

// ---- events (playback mapping) ----

test('events() is deterministic, ordered and bounded to the field', () => {
  const a = P.events(sample), b = P.events(sample.toUpperCase().replace('0X', '0x'));
  assert.deepEqual(a, b);
  assert.ok(a.notes.length > 0 && a.tempo >= 66 && a.tempo <= 84);
  const span = 16 * (60 / a.tempo);
  for (let i = 0; i < a.notes.length; i++) {
    const n = a.notes[i];
    assert.ok(n.time >= 0 && n.time + n.duration <= span + 1e-9, 'inside the playable span');
    assert.ok(n.duration >= 0 && n.velocity > 0 && n.velocity < 1, 'shaped note');
    assert.ok(n.voice >= 0 && n.voice < 8 && Number.isInteger(n.midi));
    if (i) assert.ok(a.notes[i - 1].time < n.time || (a.notes[i - 1].time === n.time && a.notes[i - 1].voice <= n.voice), 'sorted');
  }
});

// ---- PNG export (color type 3, built from raster) ----

function pngInfo(bytes) {
  assert.deepEqual([...bytes.slice(0, 8)], [137, 80, 78, 71, 13, 10, 26, 10]);
  const be = p => (bytes[p] << 24 >>> 0) + (bytes[p + 1] << 16) + (bytes[p + 2] << 8) + bytes[p + 3];
  let p = 8, width, height, colorType, plte = null, idat = [], hasIEND = false;
  while (p < bytes.length) {
    const len = be(p), type = String.fromCharCode(...bytes.slice(p + 4, p + 8));
    if (type === 'IHDR') { width = be(p + 8); height = be(p + 12); colorType = bytes[p + 8 + 9]; }
    if (type === 'PLTE') plte = bytes.slice(p + 8, p + 8 + len);
    if (type === 'IDAT') idat.push(Buffer.from(bytes.slice(p + 8, p + 8 + len)));
    if (type === 'IEND') hasIEND = true;
    p += 12 + len;
  }
  assert.equal(p, bytes.length, 'chunks tile the file exactly');
  const raw = idat.length ? new Uint8Array(zlib.inflateSync(Buffer.concat(idat))) : null;
  return { width, height, colorType, plte, raw, hasIEND };
}

test('PNG export decodes to 1600 x 2240, indexed, and its pixels equal the palette raster', () => {
  const bytes = png(sample, 'canonical', 1600);
  const info = pngInfo(bytes);
  assert.equal(info.width, 1600);
  assert.equal(info.height, 2240);
  assert.equal(info.colorType, 3, 'indexed-color PNG');
  assert.ok(info.plte && info.hasIEND && info.raw);
  // Rebuild the expected scanlines (0 filter byte + one palette index per pixel) from raster().
  const frame = P.raster(sample, 'canonical', {}, 1600);
  const expected = new Uint8Array(info.height * (info.width + 1));
  for (let y = 0; y < info.height; y++) expected.set(frame.pixels.subarray(y * info.width, (y + 1) * info.width), y * (info.width + 1) + 1);
  assert.deepEqual(info.raw, expected, 'decoded PNG pixels match raster()');
  assert.equal(info.plte.length, frame.palette.length * 3);
  // Every treatment exports at the required size.
  for (const t of ['neutral', 'bw', 'wb']) {
    const i = pngInfo(png(sample, t, 1600));
    assert.equal(i.width, 1600); assert.equal(i.height, 2240);
  }
});

// ---- GIF export ----

function decodeGif(bytes) {
  assert.equal(String.fromCharCode(...bytes.slice(0, 6)), 'GIF89a');
  const u16 = p => bytes[p] | (bytes[p + 1] << 8);
  const width = u16(6), height = u16(8), packed = bytes[10];
  let p = 13;
  if (packed & 0x80) p += 3 * (2 << (packed & 7));
  let loop = null, delay = null;
  const frames = [];
  while (bytes[p] !== 0x3b) {
    if (bytes[p] === 0x21 && bytes[p + 1] === 0xff) {           // application extension (NETSCAPE loop)
      p += 2 + 1 + bytes[p + 2];                                 // 0x21 0xff len <app-id>
      while (bytes[p]) { if (bytes[p] === 3) loop = bytes[p + 2] | (bytes[p + 3] << 8); p += 1 + bytes[p]; }
      p++;                                                       // sub-block terminator
      continue;
    }
    if (bytes[p] === 0x21 && bytes[p + 1] === 0xf9) { delay = bytes[p + 4] | (bytes[p + 5] << 8); p += 8; continue; }
    assert.equal(bytes[p], 0x2c, 'image descriptor');
    const fw = u16(p + 5), fh = u16(p + 7), fpacked = bytes[p + 9];
    p += 10;
    if (fpacked & 0x80) p += 3 * (2 << (fpacked & 7));           // local color table
    const min = bytes[p++];
    const parts = [];
    while (bytes[p]) { parts.push(bytes.slice(p + 1, p + 1 + bytes[p])); p += 1 + bytes[p]; }
    p++;
    const data = new Uint8Array(parts.reduce((a, x) => a + x.length, 0));
    let o = 0; for (const x of parts) { data.set(x, o); o += x.length; }
    frames.push({ w: fw, h: fh, delay, pixels: lzwDecode(data, min, fw * fh) });
  }
  return { width, height, loop, frames };
}
function lzwDecode(data, minCode, size) {
  const clear = 1 << minCode, eoi = clear + 1, out = new Uint8Array(size);
  let dict, bits, next, prev = null, o = 0, acc = 0, nb = 0, i = 0;
  const reset = () => { dict = Array.from({ length: clear }, (_, k) => [k]); dict.push([], []); bits = minCode + 1; next = eoi + 1; prev = null; };
  reset();
  for (;;) {
    while (nb < bits) { acc |= (data[i++] || 0) << nb; nb += 8; }
    const code = acc & ((1 << bits) - 1); acc >>>= bits; nb -= bits;
    if (code === clear) { reset(); continue; }
    if (code === eoi) break;
    const entry = code < next && dict[code] ? dict[code] : [...prev, prev[0]];
    out.set(entry, o); o += entry.length;
    if (prev) { dict[next++] = [...prev, entry[0]]; if (next === (1 << bits) && bits < 12) bits++; }
    prev = entry;
  }
  return out;
}

test('GIF defaults are 100 frames at 1600 x 2240, 200 ms', () => {
  assert.equal(COUNT, 100);
  assert.equal(WIDTH, 1600);
  assert.equal(HEIGHT, 2240);
  assert.equal(HEIGHT, Math.round(WIDTH * 1.4));
  assert.equal(DELAY, 200);
});

test('GIF: full-size frames decode to 1600 x 2240, 200 ms, loop forever, and match raster()', async () => {
  const addresses = P.corpus(3, 0);
  const blob = await makeGif({ addresses, treatment: 'canonical', width: 1600, delay: 200 });
  const g = decodeGif(new Uint8Array(await blob.arrayBuffer()));
  assert.equal(g.width, 1600);
  assert.equal(g.height, 2240);
  assert.equal(g.loop, 0, 'infinite repeat');
  assert.equal(g.frames.length, 3);
  g.frames.forEach((f, i) => {
    assert.equal(f.w, 1600); assert.equal(f.h, 2240);
    assert.equal(f.delay, 20, '200 ms is 20 centiseconds');
    // Source frame width == output width, so GIF pixels equal the palette raster exactly.
    assert.deepEqual(f.pixels, P.raster(addresses[i], 'canonical', {}, 1600).pixels, addresses[i]);
  });
});

test('GIF: progress is reported and export cancels between frames without retaining all frames', async () => {
  const seen = [];
  const small = await makeGif({ addresses: P.corpus(4, 1), width: 300, delay: 200, onProgress: (n, t) => seen.push([n, t]) });
  assert.ok(small instanceof Blob && small.size > 0);
  assert.deepEqual(seen.at(-1), [4, 4], 'progress reaches the final frame');

  const c = new AbortController();
  await assert.rejects(
    makeGif({ addresses: P.corpus(8, 2), width: 300, onProgress: n => { if (n === 2) c.abort(); }, signal: c.signal }),
    e => e.name === 'AbortError');
});

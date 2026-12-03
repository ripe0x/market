// node --test scores/web/test/
import {test} from 'node:test';
import assert from 'node:assert/strict';
import crypto from 'node:crypto';
import fs from 'node:fs';
import {svg, indexedFrame} from '../score.mjs';
import {notation, polyphony, MAX_POLYPHONY, NOTATION} from '../music.mjs';
import {toMidi, PPQ, TICKS_PER_UNIT} from '../midi.mjs';
import {makeGif, makeGifAsync} from '../gif.mjs';

const root = new URL('../../../', import.meta.url);
const vectors = JSON.parse(fs.readFileSync(new URL('test/fixtures/scores/vectors.json', root)));
const sample = '0x5fa643273120aeba3445ef690db6222fde97a7c2';

// ---- artwork ----

test('JS renderer matches every fixture hash (605 addresses x 3 treatments)', () => {
  let n = 0;
  for (const v of vectors) for (const [mode, o] of Object.entries(v.outputs)) {
    assert.equal(crypto.createHash('sha256').update(svg(v.address, mode)).digest('hex'), o.sha256, `${v.address} ${mode}`);
    n++;
  }
  assert.equal(n, 1815);
});

test('contract-rendered previews equal the JS renderer', () => {
  const dir = new URL('scores/previews/contract/', root);
  const lines = fs.readFileSync(new URL('random.tsv', dir), 'utf8').trim().split('\n');
  assert.equal(lines.length, 400);
  for (const line of lines) {
    const [address, s] = line.split('\t');
    assert.equal(s, svg(address), address);
  }
  const files = fs.readdirSync(dir).filter(f => f.endsWith('.svg'));
  assert.equal(files.length, 54);
  for (const f of files) {
    const [address, mode] = f.slice(0, -4).split('-');
    assert.equal(fs.readFileSync(new URL(f, dir), 'utf8'), svg(address, mode), f);
  }
});

// ---- notation ----

test('notation is deterministic and ignores case and print treatment', () => {
  const a = notation(sample), b = notation(sample.toUpperCase().replace('0X', '0x'));
  assert.deepEqual(a, b);
  assert.equal(a.version, NOTATION);
  // The notation reads only the geometry: rendering any treatment first changes nothing.
  for (const mode of ['bw', 'wb', 'neutral']) svg(sample, mode);
  assert.deepEqual(notation(sample), a);
});

test('notation events are well formed and bounded for every fixture', () => {
  for (const v of vectors) {
    const {events} = notation(v.address);
    assert.ok(events.length > 0, v.address);
    assert.ok(polyphony(events) <= MAX_POLYPHONY, v.address);
    for (const [i, e] of events.entries()) {
      assert.ok(e.start >= 0 && e.start + e.duration <= 300, 'inside the field');
      assert.ok(e.sounding > 0 && e.sounding <= e.duration, 'sounding within written length');
      assert.ok(e.pitch >= 38 && e.pitch <= 98, 'register');
      assert.ok(e.velocity >= 1 && e.velocity <= 127, 'velocity');
      assert.ok(e.voice >= 0 && e.voice < 8);
      if (i) {
        const p = events[i - 1];
        assert.ok(p.start < e.start || (p.start === e.start && (p.pitch < e.pitch || (p.pitch === e.pitch && p.voice <= e.voice))), 'order');
      }
    }
    // The held layer of each voice is monophonic.
    for (let g = 0; g < 8; g++) {
      const held = events.filter(e => e.voice === g && e.sustained);
      for (let i = 1; i < held.length; i++) assert.ok(held[i].start >= held[i - 1].start + held[i - 1].duration);
    }
  }
});

test('notation golden: the documented example is stable', () => {
  const golden = JSON.parse(fs.readFileSync(new URL('golden-notation.json', import.meta.url)));
  assert.deepEqual(notation(golden.address), golden);
});

test('A and B measures sound different fields', () => {
  const {events} = notation(sample);
  const pcs = phrase => new Set(events.filter(e => e.phrase === phrase).map(e => (e.pitch - 38) % 12));
  for (const pc of pcs('A')) assert.ok([0, 2, 3, 7, 10].includes(pc));
  for (const pc of pcs('B')) assert.ok([0, 3, 5, 7, 8].includes(pc));
});

// ---- MIDI ----

function parseMidi(bytes) {
  let p = 0;
  const str = n => String.fromCharCode(...bytes.slice(p, (p += n)));
  const u = n => { let v = 0; for (let i = 0; i < n; i++) v = v * 256 + bytes[p++]; return v; };
  const vlq = () => { let v = 0, b; do { b = bytes[p++]; v = (v << 7) | (b & 127); } while (b & 128); return v; };
  assert.equal(str(4), 'MThd');
  assert.equal(u(4), 6);
  const format = u(2), ntracks = u(2), division = u(2);
  const tracks = [];
  for (let t = 0; t < ntracks; t++) {
    assert.equal(str(4), 'MTrk');
    const end = u(4) + p;
    let tick = 0, ended = false;
    const evs = [];
    while (p < end) {
      tick += vlq();
      const s = bytes[p++];
      if (s === 0xff) {
        const type = bytes[p++], len = vlq(), data = bytes.slice(p, (p += len));
        evs.push({tick, meta: type, data});
        if (type === 0x2f) ended = true;
      } else if ((s & 0xf0) === 0xc0) evs.push({tick, program: bytes[p++], ch: s & 15});
      else evs.push({tick, on: (s & 0xf0) === 0x90, ch: s & 15, pitch: bytes[p++], vel: bytes[p++]});
    }
    assert.ok(ended, 'end of track');
    tracks.push(evs);
  }
  assert.equal(p, bytes.length);
  return {format, ntracks, division, tracks};
}

test('MIDI parses, pairs every note and matches the notation timing', () => {
  const n = notation(sample);
  const m = parseMidi(toMidi(n, {bpm: 60}));
  assert.equal(m.format, 1);
  assert.equal(m.ntracks, 9);
  assert.equal(m.division, PPQ);
  const tempo = m.tracks[0].find(e => e.meta === 0x51).data;
  assert.equal((tempo[0] << 16) | (tempo[1] << 8) | tempo[2], 1_000_000);
  let notes = 0;
  for (let v = 0; v < 8; v++) {
    const open = new Map();
    const heard = [];
    for (const e of m.tracks[v + 1]) {
      if (e.pitch === undefined) continue;
      assert.equal(e.ch, v);
      if (e.on) { assert.ok(!open.has(e.pitch), 'no stacked note-on'); open.set(e.pitch, e); }
      else { const on = open.get(e.pitch); assert.ok(on, 'off has an on'); open.delete(e.pitch); heard.push({start: on.tick, end: e.tick, pitch: e.pitch, vel: on.vel}); }
    }
    assert.equal(open.size, 0, 'every on is closed');
    const expected = n.events.filter(e => e.voice === v)
      .map(e => ({start: e.start * TICKS_PER_UNIT, end: (e.start + e.sounding) * TICKS_PER_UNIT, pitch: e.pitch, vel: e.velocity}));
    const key = x => `${x.start}:${x.pitch}`;
    assert.deepEqual(heard.sort((a, b) => key(a).localeCompare(key(b))), expected.sort((a, b) => key(a).localeCompare(key(b))));
    notes += heard.length;
  }
  assert.equal(notes, n.events.length);
  assert.deepEqual(toMidi(n), toMidi(notation(sample)), 'deterministic bytes');
});

// ---- GIF ----

function lzwDecode(data, minCode, size) {
  const clear = 1 << minCode, eoi = clear + 1, out = new Uint8Array(size);
  let dict, bits, next, prev = null, o = 0, acc = 0, nb = 0, i = 0;
  const reset = () => { dict = Array.from({length: clear}, (_, k) => [k]); dict.push([], []); bits = minCode + 1; next = eoi + 1; prev = null; };
  reset();
  while (true) {
    while (nb < bits) { acc |= data[i++] << nb; nb += 8; }
    const code = acc & ((1 << bits) - 1); acc >>>= bits; nb -= bits;
    if (code === clear) { reset(); continue; }
    if (code === eoi) break;
    const entry = code < next && dict[code] ? dict[code] : [...prev, prev[0]];
    out.set(entry, o); o += entry.length;
    if (prev) { dict[next++] = [...prev, entry[0]]; if (next === 1 << bits && bits < 12) bits++; }
    prev = entry;
  }
  return out;
}

function parseGif(b) {
  assert.equal(String.fromCharCode(...b.slice(0, 6)), 'GIF89a');
  const w = b[6] | (b[7] << 8), h = b[8] | (b[9] << 8);
  let p = 13 + 3 * (2 << (b[10] & 7));
  const frames = [];
  let loop = null, delay = null;
  while (b[p] !== 0x3b) {
    if (b[p] === 0x21 && b[p + 1] === 0xff) { loop = b[p + 16] | (b[p + 17] << 8); p += 19; continue; }
    if (b[p] === 0x21 && b[p + 1] === 0xf9) { delay = b[p + 4] | (b[p + 5] << 8); p += 8; continue; }
    assert.equal(b[p], 0x2c);
    const fw = b[p + 5] | (b[p + 6] << 8), fh = b[p + 7] | (b[p + 8] << 8);
    const min = b[p + 10];
    p += 11;
    const parts = [];
    while (b[p]) { parts.push(b.slice(p + 1, p + 1 + b[p])); p += b[p] + 1; }
    p++;
    const data = new Uint8Array(parts.reduce((a, x) => a + x.length, 0));
    let o = 0; for (const x of parts) { data.set(x, o); o += x.length; }
    frames.push({w: fw, h: fh, delay, pixels: lzwDecode(data, min, fw * fh)});
  }
  return {w, h, loop, frames};
}

test('GIF: frame count, distinct inputs, delay, infinite loop, size and pixel parity', () => {
  const addresses = vectors.slice(0, 12).map(v => v.address);
  assert.equal(new Set(addresses).size, 12);
  const g = parseGif(makeGif(addresses, {width: 300, durationMs: 200}));
  assert.equal(g.w, 300);
  assert.equal(g.h, 420);
  assert.equal(g.loop, 0, 'loops forever');
  assert.equal(g.frames.length, 12);
  g.frames.forEach((f, i) => {
    assert.equal(f.delay, 20, '200 ms in hundredths');
    assert.deepEqual(f.pixels, indexedFrame(addresses[i], 300), addresses[i]);
  });
});

test('GIF: HD header and settings validation', () => {
  const g = makeGif([sample], {width: 1600, durationMs: 200});
  assert.equal(g[6] | (g[7] << 8), 1600);
  assert.equal(g[8] | (g[9] << 8), 2240);
  assert.throws(() => makeGif([sample], {width: 2405}), /Invalid GIF settings/);
  assert.throws(() => makeGif([sample], {durationMs: 205}), /Invalid GIF settings/);
  assert.throws(() => makeGif([], {}), /Invalid GIF settings/);
});

test('GIF: export cancels between frames', async () => {
  const c = new AbortController();
  const run = makeGifAsync(vectors.slice(0, 8).map(v => v.address), {width: 300}, n => { if (n === 2) c.abort(); }, c.signal);
  await assert.rejects(run, {name: 'AbortError'});
});

// Scores notation v1: the score read as music. Pure and deterministic: the same address always
// gives the same ordered note events. Only the visible geometry is read (rows and tones from
// score.mjs), never the palette, owner, chain or token. Specification: docs/SCORES.md#music.
import {rows, toneRows} from './score.mjs';

export const NOTATION = 'scores-notation/1';
/** The field is 300 logical units tall; 12 units are one beat, so a score lasts 25 beats. */
export const UNITS = 300;
export const UNITS_PER_BEAT = 12;
export const VOICES = 8;

/** Lowest pitch: D2. Voice 0 (the left group, which opens with the fixed anchor) is the bass. */
const ROOT = 38;
/** A measures sound the home field, B measures its answer: D E F A C and D F G A B♭. The fields
 *  share D, F and A, so a voice that keeps its place moves by step or holds a common tone. */
const FIELDS = {A: [0, 2, 3, 7, 10], B: [0, 3, 5, 7, 8]};
const ladder = pcs => {
  const out = [];
  for (let n = ROOT; n < ROOT + 60; n++) if (pcs.includes((n - ROOT) % 12)) out.push(n);
  return out;
};
const LADDERS = {A: ladder(FIELDS.A), B: ladder(FIELDS.B)};
/** Each voice sits two field steps above the one to its left: held notes span D2 to about G5. */
const STEP = 2;

const maskOf = (bits, g) => bits.slice(g * 8, g * 8 + 8);
const lanes = m => m.reduce((a, b) => a + b, 0);

/**
 * Pitch of one group's mask in a measure: its voice's place on that measure's field, raised by
 * where its occupied lanes sit. The mean lane (0 left to 7 right) gives 0, 1 or 2 more steps, so
 * a mark drawn further right sounds higher, as in a piano roll read top to bottom.
 */
function pitch(g, mask, phrase, lift) {
  let sum = 0;
  mask.forEach((v, j) => { if (v) sum += j; });
  const offset = Math.min(2, Math.floor((sum / lanes(mask)) * 3 / 8));
  return LADDERS[phrase][g * STEP + offset + lift];
}

/** Brief notes sit one octave (five field steps) above their voice's sustained place. */
const BRIEF_LIFT = 5;
/** At most this many notes sound at once; see `notation`. */
export const MAX_POLYPHONY = 10;

/**
 * The ordered note events of `address`.
 *
 * Each of the 8 groups is one voice with two layers, read from the printed tones. Its dark
 * (sustained) lanes form the held layer, its light (brief) lanes the articulated layer above it.
 * Reading the ten rows top to bottom, a run of rows where a layer keeps the same lanes and the
 * same pitch is one note (a tie across a barline when the pitch is a common tone); an empty layer
 * is a rest; changed lanes re-articulate. Held notes sound their full length; brief notes sound
 * half of it, at least 3 units, one octave higher. Velocity rises with the number of lanes,
 * softer for brief notes, with an accent on each measure's first row.
 *
 * Density, in order: a note exactly doubling one already sounding at the same pitch for its whole
 * length is dropped (unison merge); then, wherever more than MAX_POLYPHONY notes would sound, the
 * quietest brief notes starting there are dropped (ties: higher voice first). Events are sorted by
 * start, then pitch, then voice.
 */
export function notation(address) {
  const rs = rows(address), tones = toneRows(rs);
  const raw = [];
  for (let g = 0; g < VOICES; g++) {
    for (const tone of [2, 1]) {
      let open = null;
      for (let r = 0; r < rs.length; r++) {
        const mask = maskOf(tones[r].bits, g).map(v => (v === tone ? 1 : 0));
        const measure = r >> 1, phrase = measure % 2 ? 'B' : 'A';
        if (!lanes(mask)) { open = null; continue; }
        const p = tone === 2 ? pitch(g, mask, phrase, 0) : pitch(g, mask, phrase, BRIEF_LIFT);
        const key = mask.join('');
        if (open && open.pitch === p && open.key === key) { open.duration += rs[r].h; continue; }
        open = {voice: g, start: rs[r].y, duration: rs[r].h, pitch: p, lanes: lanes(mask),
                sustained: tone === 2, measure, phrase, accent: r % 2 === 0, key};
        raw.push(open);
      }
    }
  }
  const shaped = raw.map(e => ({
    voice: e.voice,
    start: e.start,
    duration: e.duration,
    sounding: e.sustained ? e.duration : Math.max(3, e.duration >> 1),
    pitch: e.pitch,
    velocity: Math.min(127, 36 + 9 * e.lanes - (e.sustained ? 0 : 14) + (e.accent ? 6 : 0)),
    sustained: e.sustained,
    measure: e.measure,
    phrase: e.phrase,
  }));
  const order = (a, b) => a.start - b.start || a.pitch - b.pitch || a.voice - b.voice;
  shaped.sort(order);
  const kept = [];
  for (const e of shaped) {
    const end = e.start + e.sounding;
    if (kept.some(k => k.pitch === e.pitch && k.start <= e.start && k.start + k.sounding >= end)) continue;
    kept.push(e);
  }
  // Polyphony cap at each onset: notes still sounding plus those starting now.
  const out = [];
  for (const start of [...new Set(kept.map(e => e.start))]) {
    const ringing = out.filter(k => k.start + k.sounding > start).length;
    const starting = kept.filter(e => e.start === start);
    const drop = new Set(starting.filter(e => !e.sustained)
      .sort((a, b) => a.velocity - b.velocity || b.voice - a.voice)
      .slice(0, Math.max(0, ringing + starting.length - MAX_POLYPHONY)));
    out.push(...starting.filter(e => !drop.has(e)));
  }
  out.sort(order);
  return {version: NOTATION, address: address.toLowerCase(), units: UNITS, unitsPerBeat: UNITS_PER_BEAT, events: out};
}

/** Seconds per logical unit at a tempo (a performance setting, not part of the notation). */
export const secondsPerUnit = (bpm = 60) => 60 / bpm / UNITS_PER_BEAT;

/** Most notes sounding at once. Bounded by the 8 voices. */
export function polyphony(events) {
  const edges = events.flatMap(e => [[e.start, 1], [e.start + e.sounding, -1]]).sort((a, b) => a[0] - b[0] || a[1] - b[1]);
  let now = 0, max = 0;
  for (const [, d] of edges) max = Math.max(max, now += d);
  return max;
}

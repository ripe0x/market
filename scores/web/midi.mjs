// Standard MIDI file (format 1) from the notation's event list. Track 0 carries the tempo; tracks
// 1 to 8 carry voices 0 to 7 on channels 0 to 7. One logical unit is 40 ticks at 480 per beat.
import {UNITS_PER_BEAT} from './music.mjs';

export const PPQ = 480;
export const TICKS_PER_UNIT = PPQ / UNITS_PER_BEAT;

const u32 = n => [n >>> 24, (n >>> 16) & 255, (n >>> 8) & 255, n & 255];
const u16 = n => [(n >>> 8) & 255, n & 255];
const text = s => Array.from(new TextEncoder().encode(s));
function vlq(n) {
  const out = [n & 127];
  while ((n >>>= 7)) out.unshift((n & 127) | 128);
  return out;
}
function chunk(type, body) {
  return [...text(type), ...u32(body.length), ...body];
}
function track(events) {
  // events: [tick, bytes[]], stable order kept for equal ticks.
  let last = 0;
  const body = [];
  for (const [tick, bytes] of events) {
    body.push(...vlq(tick - last), ...bytes);
    last = tick;
  }
  return chunk('MTrk', [...body, 0, 0xff, 0x2f, 0]);
}

/**
 * @param notation  the result of `notation(address)`
 * @param bpm       tempo, a performance setting (default 60)
 * @param program   General MIDI program for every voice (default 0); a performance setting
 */
export function toMidi(notation, {bpm = 60, program = 0} = {}) {
  if (!(bpm >= 20 && bpm <= 300)) throw Error('Tempo out of range');
  if (!(Number.isInteger(program) && program >= 0 && program < 128)) throw Error('Program out of range');
  const tempo = Math.round(60_000_000 / bpm);
  const conductor = track([
    [0, [0xff, 0x03, ...vlq(text(notation.address).length), ...text(notation.address)]],
    [0, [0xff, 0x01, ...vlq(text(notation.version).length), ...text(notation.version)]],
    [0, [0xff, 0x51, 3, (tempo >> 16) & 255, (tempo >> 8) & 255, tempo & 255]],
  ]);
  const tracks = [];
  for (let v = 0; v < 8; v++) {
    const ch = v;
    const evs = [];
    for (const e of notation.events.filter(e => e.voice === v)) {
      const on = e.start * TICKS_PER_UNIT, off = (e.start + e.sounding) * TICKS_PER_UNIT;
      evs.push([off, 0, [0x80 | ch, e.pitch, 64]], [on, 1, [0x90 | ch, e.pitch, e.velocity]]);
    }
    // Offs before ons at the same tick, so a repeated pitch re-articulates cleanly.
    evs.sort((a, b) => a[0] - b[0] || a[1] - b[1]);
    tracks.push(track([[0, [0xc0 | ch, program]], ...evs.map(([t, , b]) => [t, b])]));
  }
  const header = chunk('MThd', [...u16(1), ...u16(1 + tracks.length), ...u16(PPQ)]);
  return Uint8Array.from([...header, ...conductor, ...tracks.flat()]);
}

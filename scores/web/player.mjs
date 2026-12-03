// Browser playback of a notation with Web Audio. Start it from a user gesture. Everything it
// creates belongs to its own AudioContext, which `stop()` closes, so nothing outlives playback.
import {secondsPerUnit, UNITS} from './music.mjs';

const hz = p => 440 * 2 ** ((p - 69) / 12);

/** Timbres are performance settings; they never change the notation. */
export const INSTRUMENTS = {
  glass: {held: 'triangle', brief: 'sine', cutoff: 2600},
  reed: {held: 'sawtooth', brief: 'triangle', cutoff: 1400},
  sine: {held: 'sine', brief: 'sine', cutoff: 8000},
};

/**
 * Play `notation`. `onFrame(unit)` is called on each animation frame with the playhead's position
 * in logical units (0 to 300). Returns `{stop, done}`; `done` resolves when playback ends or stops.
 */
export function play(notation, {bpm = 60, instrument = 'glass', onFrame = () => {}} = {}) {
  const AC = globalThis.AudioContext || globalThis.webkitAudioContext;
  if (!AC) throw Error('Web Audio is not available in this browser');
  const voice = INSTRUMENTS[instrument];
  if (!voice) throw Error('Unknown instrument');
  const ctx = new AC();
  const spu = secondsPerUnit(bpm);
  const t0 = ctx.currentTime + 0.12;
  const master = ctx.createGain();
  master.gain.value = 0.16;
  const comp = ctx.createDynamicsCompressor();
  const tone = ctx.createBiquadFilter();
  tone.type = 'lowpass';
  tone.frequency.value = voice.cutoff;
  master.connect(tone).connect(comp).connect(ctx.destination);

  for (const e of notation.events) {
    const start = t0 + e.start * spu, length = e.sounding * spu;
    const osc = ctx.createOscillator(), amp = ctx.createGain();
    osc.type = e.sustained ? voice.held : voice.brief;
    osc.frequency.value = hz(e.pitch);
    const peak = (e.velocity / 127) * (e.sustained ? 0.5 : 0.7);
    amp.gain.setValueAtTime(0, start);
    if (e.sustained) {
      // Held: a slow swell that holds, then releases past its written end.
      amp.gain.linearRampToValueAtTime(peak, start + Math.min(0.25, length / 3));
      amp.gain.setValueAtTime(peak, start + length);
      amp.gain.exponentialRampToValueAtTime(0.0001, start + length + 0.6);
    } else {
      // Brief: struck, then decays across its sounding length.
      amp.gain.linearRampToValueAtTime(peak, start + 0.01);
      amp.gain.exponentialRampToValueAtTime(0.0001, start + Math.max(0.15, length));
    }
    osc.connect(amp).connect(master);
    osc.start(start);
    osc.stop(start + length + 0.7);
  }

  const end = t0 + UNITS * spu + 0.8;
  let frame = 0, stopped = false, finish;
  const done = new Promise(resolve => (finish = resolve));
  const tick = () => {
    if (stopped) return;
    const unit = Math.max(0, Math.min(UNITS, (ctx.currentTime - t0) / spu));
    onFrame(unit);
    if (ctx.currentTime >= end) return stop();
    frame = requestAnimationFrame(tick);
  };
  function stop() {
    if (stopped) return done;
    stopped = true;
    cancelAnimationFrame(frame);
    ctx.close().catch(() => {}).finally(() => finish());
    return done;
  }
  frame = requestAnimationFrame(tick);
  return {stop, done, context: ctx};
}

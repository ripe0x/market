// Browser playback of the approved event mapping (ActionsPhrases.events). Start it from a
// user gesture. Everything it creates belongs to its own AudioContext, which stop() closes,
// so nothing outlives playback. Timbre is a performance setting; it never changes the events.

const hz = midi => 440 * 2 ** ((midi - 69) / 12);

export const INSTRUMENTS = {
  glass: { type: 'triangle', cutoff: 2600 },
  reed: { type: 'sawtooth', cutoff: 1400 },
  sine: { type: 'sine', cutoff: 8000 },
};

/**
 * Play an approved event list `ev` (the result of ActionsPhrases.events(address)).
 * `onFrame(unit)` is called each animation frame with the playhead in source units (0..300),
 * so it stays synchronized with the drawn field. Returns {stop, done, context}; `done`
 * resolves when playback ends or is stopped, after the AudioContext has closed.
 */
export function play(ev, { instrument = 'glass', onFrame = () => {} } = {}) {
  const AC = globalThis.AudioContext || globalThis.webkitAudioContext;
  if (!AC) throw Error('Web Audio is not available in this browser.');
  const voice = INSTRUMENTS[instrument];
  if (!voice) throw Error('Unknown instrument.');
  const ctx = new AC();
  const t0 = ctx.currentTime + 0.12;
  // events() times are seconds in [0, span]; span maps the 300-unit field to the playhead.
  const beat = 60 / ev.tempo, span = 16 * beat;

  const master = ctx.createGain();
  master.gain.value = 0.9;
  const tone = ctx.createBiquadFilter();
  tone.type = 'lowpass';
  tone.frequency.value = voice.cutoff;
  const comp = ctx.createDynamicsCompressor();
  master.connect(tone).connect(comp).connect(ctx.destination);

  for (const n of ev.notes) {
    const start = t0 + n.time, length = Math.max(0.08, n.duration);
    const osc = ctx.createOscillator(), amp = ctx.createGain();
    osc.type = voice.type;
    osc.frequency.value = hz(n.midi);
    amp.gain.setValueAtTime(0, start);
    amp.gain.linearRampToValueAtTime(n.velocity, start + Math.min(0.08, length / 3));
    amp.gain.setValueAtTime(n.velocity, start + length);
    amp.gain.exponentialRampToValueAtTime(0.0001, start + length + 0.3);
    osc.connect(amp).connect(master);
    osc.start(start);
    osc.stop(start + length + 0.4);
  }

  const end = t0 + ev.duration + 0.4;
  let frame = 0, stopped = false, finish;
  const done = new Promise(resolve => (finish = resolve));
  const tick = () => {
    if (stopped) return;
    onFrame(Math.max(0, Math.min(300, (ctx.currentTime - t0) / span * 300)));
    if (ctx.currentTime >= end) return void stop();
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
  return { stop, done, context: ctx };
}

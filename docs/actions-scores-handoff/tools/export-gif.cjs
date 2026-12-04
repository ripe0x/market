'use strict';

const fs = require('node:fs');
const path = require('node:path');
const crypto = require('node:crypto');
const C = require('../reference/phrase-engine.js');
const GIF = require('../reference/score-gif.js');
const root = path.resolve(__dirname, '..');
const usage = 'node tools/export-gif.cjs [--out output/scores.gif] [--frames 100] [--width 1600] [--delay 200] [--batch 0] [--treatment canonical]';

function integer(value, min, max, name) {
  if (!/^\d+$/.test(value || '')) throw Error(name + ' must be an integer.');
  const n = Number(value);
  if (!Number.isSafeInteger(n) || n < min || n > max) throw Error(name + ' must be between ' + min + ' and ' + max + '.');
  return n;
}

async function main() {
  const args = process.argv.slice(2);
  if (args.length === 1 && args[0] === '--help') { process.stdout.write(usage + '\n'); return; }
  const values = { out: 'output/scores.gif', frames: '100', width: '1600', delay: '200', batch: '0', treatment: 'canonical' };
  const seen = new Set();
  for (let i = 0; i < args.length; i += 2) {
    const key = args[i].slice(2);
    if (!args[i].startsWith('--') || !Object.hasOwn(values, key) || seen.has(key) || !args[i + 1] || args[i + 1].startsWith('--')) throw Error(usage);
    seen.add(key); values[key] = args[i + 1];
  }
  const frames = integer(values.frames, 1, 512, 'Frames');
  const width = integer(values.width, 1600, 4096, 'Width');
  const delay = integer(values.delay, 10, 655350, 'Delay');
  const batch = integer(values.batch, 0, 1000000, 'Batch');
  if (delay % 10) throw Error('GIF timing uses multiples of 10 milliseconds.');
  if (!['canonical', 'neutral', 'bw', 'wb'].includes(values.treatment)) throw Error('Choose canonical, neutral, bw or wb.');
  const release = JSON.parse(fs.readFileSync(path.join(root, 'RELEASE.json'), 'utf8'));
  for (const [file, digest] of Object.entries(release.sourceSha256)) {
    const actual = crypto.createHash('sha256').update(fs.readFileSync(path.join(root, file))).digest('hex');
    if (actual !== digest) throw Error('Approved source changed: ' + file);
  }
  const controller = new AbortController();
  const cancel = () => controller.abort();
  process.once('SIGINT', cancel);
  try {
    const addresses = C.corpus(frames, batch);
    const blob = await GIF.encodeSequence(frames, index => C.raster(addresses[index], values.treatment, {}, width), {
      width, delay, signal: controller.signal,
      onProgress(done, total) { if (done === total || done % 20 === 0) process.stderr.write(done + ' of ' + total + ' frames\n'); }
    });
    const output = path.resolve(values.out);
    fs.mkdirSync(path.dirname(output), { recursive: true });
    const temporary = output + '.tmp-' + process.pid;
    try {
      fs.writeFileSync(temporary, Buffer.from(await blob.arrayBuffer()), { flag: 'wx' });
      fs.renameSync(temporary, output);
    } finally { if (fs.existsSync(temporary)) fs.unlinkSync(temporary); }
    process.stdout.write(JSON.stringify({ output, rendererVersion: C.version, width, height: Math.round(width * 1.4), frames, delayMs: delay, loop: 0, batch, treatment: values.treatment, bytes: blob.size }) + '\n');
  } finally { process.removeListener('SIGINT', cancel); }
}

main().catch(error => { process.stderr.write(error.message + '\n'); process.exitCode = 1; });

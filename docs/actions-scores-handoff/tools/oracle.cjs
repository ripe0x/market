'use strict';

// Run from any working directory. Only the approved reference files are used.
const fs = require('node:fs');
const path = require('node:path');
const crypto = require('node:crypto');
const root = path.resolve(__dirname, '..');
const pins = {
  'reference/phrase-engine.js': '4ec30c70b6f194ca6d878dc16a076fbe61d74e0653633d53714b0e8b47e1f7e2',
  'reference/score-engine.js': '5f56162837d8d1aee2cc4e686313e81f73752e722b16d0a5ee1f5206b30d1fe9'
};
const sha256 = value => crypto.createHash('sha256').update(value).digest('hex');

function main() {
  for (const [name, expected] of Object.entries(pins)) {
    if (sha256(fs.readFileSync(path.join(root, name))) !== expected) throw Error('Approved source changed: ' + name);
  }
  const args = process.argv.slice(2);
  if (args.length < 1 || args.length > 3) throw Error('Usage: node tools/oracle.cjs <address> [canonical|neutral|bw|wb] [svg|hex|json|events]');
  const C = require('../reference/phrase-engine.js');
  const address = C.normalizeAddress(args[0]), treatment = args[1] || 'canonical', format = args[2] || 'svg';
  if (!['canonical','neutral','bw','wb'].includes(treatment)) throw Error('Unsupported treatment');
  if (!['svg','hex','json','events'].includes(format)) throw Error('Unsupported output format');
  const svg = C.render(address, treatment);
  if (format === 'svg') { process.stdout.write(svg); return; }
  if (format === 'hex') { process.stdout.write('0x' + Buffer.from(svg, 'utf8').toString('hex')); return; }
  if (format === 'events') { process.stdout.write(JSON.stringify(C.events(address)) + '\n'); return; }
  process.stdout.write(JSON.stringify({
    rendererVersion: C.version, address, treatment, svg,
    svgSha256: sha256(svg), svgBytes: Buffer.byteLength(svg),
    layout: {canvas:[300,420],field:[30,48,240,312],sourceLanePitch:4,sourceMarkWidth:3.2},
    structure: C.structure(address), events: C.events(address)
  }) + '\n');
}

try { main(); } catch (error) {
  process.stderr.write(error.message + '\n');
  process.exitCode = 1;
}

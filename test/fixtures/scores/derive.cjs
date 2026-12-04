'use strict';
// Derives test/fixtures/scores/shared-phrases.bin from the handoff's golden.jsonl, which holds the
// exact expected SVGs (18 MB, kept out of the repository). One 278-byte record per address:
//   20 address | 4 x (32 SHA-256 of the SVG, 2 byte length) in the order canonical, neutral, bw,
//   wb | 1 anchor | 1 bridge | 40 x 2 rest start | 40 x 1 rest length (rests by measure, voice).
// Usage: node test/fixtures/scores/derive.cjs <path to golden.jsonl>
const fs = require('fs');
const path = require('path');
const crypto = require('crypto');
const src = process.argv[2];
if (!src) throw Error('Pass the path to golden.jsonl.');
const rows = fs.readFileSync(src, 'utf8').trim().split('\n').map(JSON.parse);
const T = ['canonical', 'neutral', 'bw', 'wb'];
const REC = 278, out = Buffer.alloc(rows.length * REC);
rows.forEach((r, n) => {
  let o = n * REC;
  o += Buffer.from(r.address.slice(2), 'hex').copy(out, o);
  for (const t of T) {
    const svg = r.outputs[t].svg, h = crypto.createHash('sha256').update(svg, 'utf8').digest();
    if (h.toString('hex') !== r.outputs[t].sha256 || Buffer.byteLength(svg) !== r.outputs[t].bytes) throw Error('Fixture row disagrees with itself: ' + r.address);
    o += h.copy(out, o);
    o = out.writeUInt16BE(r.outputs[t].bytes, o);
  }
  o = out.writeUInt8(r.structure.anchor, o);
  o = out.writeUInt8(r.structure.bridge, o);
  const rs = r.structure.rests.slice().sort((a, b) => a.measure - b.measure || a.voice - b.voice);
  if (rs.length !== 40) throw Error('Expected 40 rests: ' + r.address);
  for (const x of rs) o = out.writeUInt16BE(x.y, o);
  for (const x of rs) o = out.writeUInt8(x.h, o);
});
fs.writeFileSync(path.join(__dirname, 'shared-phrases.bin'), out);
console.log(rows.length, 'addresses; golden.jsonl sha256', crypto.createHash('sha256').update(fs.readFileSync(src)).digest('hex'));

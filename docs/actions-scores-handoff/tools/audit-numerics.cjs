'use strict';

// Exhaustive scalar length audit, complete exact-tie start audit, and portable
// whole-address regressions for the approved binary64 reference. No writes.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const crypto = require('node:crypto');
const root = path.resolve(__dirname, '..');
const C = require('../reference/phrase-engine.js');
const Score = require('../reference/score-engine.js');
const Integer = require('../reference/integer-rests.cjs');
const table = require('../reference/corrections.json');
const H = [36, 48, 60, 72, 84, 96], DEN = 65025, MID_DEN = 1658137500;
const CN = [5100, 7650, 6120], centers = [.4, .6, .48], contours = [.12, .02, -.12, .04], offsets = [4, -6, -20, -4];
const started = Date.now(), clamp = (v, lo, hi) => Math.max(lo, Math.min(hi, v));
const sha = value => crypto.createHash('sha256').update(value).digest('hex');
const approved = {
  'reference/phrase-engine.js': '4ec30c70b6f194ca6d878dc16a076fbe61d74e0653633d53714b0e8b47e1f7e2',
  'reference/score-engine.js': '5f56162837d8d1aee2cc4e686313e81f73752e722b16d0a5ee1f5206b30d1fe9'
};
for (const [file, expected] of Object.entries(approved)) assert.equal(sha(fs.readFileSync(path.join(root, file))), expected, 'Approved source changed: '+file);

function jsLength(N, ci, multiplier, h) {
  let amount = clamp((N / DEN) * 1.35 - .08 + contours[ci], 0, .64);
  if (multiplier !== 100) amount *= multiplier / 100;
  const length = Math.floor(h * amount);
  return length < 4 ? 0 : length;
}
function rationalLength(N, ci, multiplier, h) {
  const n = clamp(135 * N + offsets[ci] * DEN, 0, 64 * DEN);
  const length = Math.floor(h * n * multiplier / (10000 * DEN));
  return length < 4 ? 0 : length;
}
function jsMiddle(N, b9, ci, p) {
  const silence = N / DEN, alignment = .4 + .5 * silence + .1 * (b9 / 255);
  const personal = .34 + .32 * (p / 255);
  return alignment * centers[ci] + (1 - alignment) * personal;
}
function jsStart(middle, h, length) {
  if (!length) return 0;
  const edge = Math.max(6, Math.ceil(h * .14));
  return clamp(Math.round(h * middle - length / 2), edge, h - edge - length);
}

let lengthChecks = 0, lengthDisagreements = 0;
const products = new Set();
for (let b4 = 0; b4 < 256; b4++) for (let b12 = 0; b12 < 256; b12++) {
  const N = (255 - b4) * (255 - b12); products.add(N);
  for (let ci = 0; ci < 4; ci++) for (const multiplier of [100, 35, 45]) for (const h of H) {
    const expected = jsLength(N, ci, multiplier, h);
    if (expected !== rationalLength(N, ci, multiplier, h)) lengthDisagreements++;
    assert.equal(Integer.restLength(N, ci, multiplier, h), expected, `Length: ${b4},${b12},${ci},${multiplier},${h}`);
    lengthChecks++;
  }
}
assert.equal(lengthDisagreements, 2);
for (const h of H) assert.equal(Math.max(6, Math.ceil(h * .14)), Math.max(6, Math.floor((14*h + 99) / 100)));

// For starts, away from exact half boundaries the minimum rational separation
// is 1/(2*MID_DEN), over 150 times the conservative binary64 error bound stated
// in NUMERIC_PORT.md. It therefore suffices to enumerate every possible tie.
// A tie requires 2*h*M divisible by MID_DEN. GCD reduction yields exactly
// these three moduli for the six possible measure heights.
const candidates = new Map(); let scalarTieShapes = 0;
for (let qKey = 52020; qKey <= 130050; qKey++) {
  const B = 130050 - qKey;
  for (let ci = 0; ci < 3; ci++) for (let p = 0; p < 256; p++) {
    const M = qKey * CN[ci] + B * (4335 + 16*p), heights = [];
    if (M % 138178125 === 0) heights.push(48,84,96);
    if (M % 46059375 === 0) heights.push(36,72);
    if (M % 27635625 === 0) heights.push(60);
    if (heights.length) {
      if (!candidates.has(qKey)) candidates.set(qKey, []);
      candidates.get(qKey).push({ci, p, M, heights}); scalarTieShapes += heights.length;
    }
  }
}

const groups = new Map(); let startChecks = 0, undershootFlags = 0, startDisagreements = 0;
for (const N of products) for (let b9 = 0; b9 < 256; b9++) {
  const qKey = 52020 + N + 51*b9, values = candidates.get(qKey);
  if (!values) continue;
  for (const value of values) {
    const middle = jsMiddle(N,b9,value.ci,value.p);
    for (const h of value.heights) {
      const exactProduct = h * value.M / MID_DEN;
      assert(Number.isInteger(2*exactProduct));
      if (h*middle < exactProduct) {
        const key = [qKey,value.ci,value.p,h].join(',');
        groups.set(key,(groups.get(key)||0n)|(1n<<BigInt(b9))); undershootFlags++;
      }
      // This is a superset: all integer lengths up to the maximum cap, even
      // when a particular role/contour cannot produce that length.
      for (let length = 0; length <= Math.floor(h*64/100); length++) {
        if (length > 0 && length < 4) continue;
        const expected = jsStart(middle,h,length), edge = Math.max(6, Math.floor((14*h+99)/100));
        const rational = length ? clamp(Math.floor((2*h*value.M-length*MID_DEN+MID_DEN)/(2*MID_DEN)),edge,h-edge-length) : 0;
        if (rational !== expected) startDisagreements++;
        assert.equal(Integer.restStart(N,b9,value.ci,value.p,h,length),expected,`Start: ${N},${b9},${value.ci},${value.p},${h},${length}`);
        startChecks++;
      }
    }
  }
}
const compressed = new Map();
for (const [key,bits] of groups) {
  const [qKey,centerIndex,personalByte,height] = key.split(',').map(Number);
  const bitmap = '0x'+bits.toString(16).padStart(64,'0');
  const group = [qKey,centerIndex,personalByte,bitmap].join(',');
  if (!compressed.has(group)) compressed.set(group,{qKey,centerIndex,personalByte,heights:[],byte9Bitmap:bitmap});
  compressed.get(group).heights.push(height);
}
const generated = [...compressed.values()].sort((a,b)=>a.qKey-b.qKey||a.centerIndex-b.centerIndex||a.personalByte-b.personalByte);
for (const item of generated) item.heights.sort((a,b)=>a-b);
assert.deepEqual(generated,table.start,'Committed compatibility bitmaps differ from the exhaustive tie audit.');

const regressions = JSON.parse(fs.readFileSync(path.join(root,'fixtures/numeric-regressions.json'),'utf8'));
const corpus = JSON.parse(fs.readFileSync(path.join(root,'fixtures/addresses.json'),'utf8'));
const addresses = [...new Set([...corpus.entries.map(x=>x.address),...regressions.addresses])];
let addressChecks = 0;
for (const address of addresses) {
  const bytes = address.slice(2).match(/../g).map(x=>parseInt(x,16)), trace = Score.trace(address);
  const actual = Integer.fromTrace(bytes,trace), expected = C.structure(address);
  assert.equal(actual.anchor,expected.anchor); assert.equal(actual.bridge,expected.bridge);
  assert.deepEqual(actual.rests,expected.rests.map(({measure,voice,y,h})=>({measure,voice,y,h})),address);
  addressChecks++;
}
for (const c of regressions.cases) {
  const s = C.structure(c.address), r = s.rests[c.measure*8+c.voice];
  assert.deepEqual({y:r.y,h:r.h},c.expected,'Approved numeric regression moved.');
}

console.log(JSON.stringify({
  status:'PASS', referenceVersion:C.version, sourceSha256:approved,
  restLength:{bytePairs:65536,scalarChecks:lengthChecks,naiveRationalDisagreements:lengthDisagreements,compatibilityDisagreements:0},
  restStart:{attainableSilenceProducts:products.size,byte9Values:256,candidateQValues:candidates.size,scalarTieShapes,undershootFlags,compressedBitmapRows:generated.length,integerLengthChecks:startChecks,naiveRationalDisagreements:startDisagreements,compatibilityDisagreements:0},
  wholeAddresses:addressChecks,regressionCases:regressions.cases.length,
  nonTieSeparation:{minimum:1/(2*MID_DEN),conservativeBinary64ErrorBound:2e-12,method:'Analytical magnitude bound plus enumeration of every exact tie; this is not enumeration of every personal byte combination away from ties.'},
  limitations:['Rest arithmetic and approved source hashes only.','No compiled Solidity, bytecode-size or gas result is established by this audit.','The EVM port must still pass the full SVG fixtures and numeric corpus.'],
  elapsedMs:Date.now()-started
},null,2));

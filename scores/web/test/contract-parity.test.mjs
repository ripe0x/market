// node --test scores/web/test/*.test.mjs
// Parity between the contract-rendered previews (written by the lead's ScorePreviews script into
// scores/previews/contract/) and the vendored phrase engine. The lead regenerates these files from
// the new contract. They are committed; a missing file fails the test.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import { createRequire } from 'node:module';

const require = createRequire(import.meta.url);
const web = new URL('../', import.meta.url);
const dir = new URL('../previews/contract/', web);
const P = require(new URL('phrase-engine.js', web).pathname);

const TREATMENTS = ['canonical', 'neutral', 'bw', 'wb'];

test('contract per-treatment SVGs equal render() and recover their subject', () => {
  const files = fs.readdirSync(dir).filter(f => f.endsWith('.svg'));
  assert.ok(files.length > 0, 'expected some <address>-<treatment>.svg previews');
  for (const f of files) {
    const i = f.lastIndexOf('-'), address = f.slice(0, i), treatment = f.slice(i + 1, -4);
    assert.ok(/^0x[0-9a-f]{40}$/.test(address) && TREATMENTS.includes(treatment), `unexpected preview name ${f}`);
    const svg = fs.readFileSync(new URL(f, dir), 'utf8');
    assert.equal(svg, P.render(address, treatment), f);
    const r = P.recoverSVG(svg);
    assert.equal(r.address.toLowerCase(), address);
    // Without an accent, canonical and neutral are the same bytes; recovery names the first.
    assert.equal(P.render(r.address, r.treatment), svg);
  }
});

test('contract random.tsv cycles the four treatments and equals render()', () => {
  const lines = fs.readFileSync(new URL('random.tsv', dir), 'utf8').trimEnd().split('\n');
  assert.equal(lines.length, 400);
  lines.forEach((line, n) => {
    const [address, treatment, svg] = line.split('\t');
    assert.equal(treatment, TREATMENTS[n % 4], `line ${n + 1} treatment cycle`);
    assert.equal(svg, P.render(address, treatment), address);
    assert.equal(P.recoverSVG(svg).address.toLowerCase(), address.toLowerCase());
  });
});

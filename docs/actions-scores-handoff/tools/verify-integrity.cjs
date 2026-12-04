'use strict';

// This checks the distributed package. It never updates the manifest.
const fs = require('node:fs');
const path = require('node:path');
const crypto = require('node:crypto');
const root = path.resolve(__dirname, '..');

try {
  if (process.argv.length !== 2) throw Error('This verifier takes no arguments.');
  const manifest = JSON.parse(fs.readFileSync(path.join(root, 'MANIFEST.json'), 'utf8'));
  if (manifest.algorithm !== 'sha256' || !Array.isArray(manifest.files) || !manifest.files.length) throw Error('Invalid manifest.');
  const seen = new Set();
  for (const entry of manifest.files) {
    if (!/^[A-Za-z0-9_./-]+$/.test(entry.path) || entry.path.split('/').some(p => !p || p === '.' || p === '..') || seen.has(entry.path)) throw Error('Invalid manifest path.');
    seen.add(entry.path);
    const fullPath = path.join(root, entry.path);
    if (!fs.lstatSync(fullPath).isFile()) throw Error('Expected a regular file: ' + entry.path);
    const bytes = fs.readFileSync(fullPath);
    const actual = crypto.createHash('sha256').update(bytes).digest('hex');
    if (actual !== entry.sha256 || bytes.length !== entry.bytes) throw Error('Package file changed: ' + entry.path);
  }
  process.stdout.write(JSON.stringify({ status: 'PASS', checkedFiles: seen.size, algorithm: manifest.algorithm }) + '\n');
} catch (error) {
  process.stderr.write(error.message + '\n');
  process.exitCode = 1;
}

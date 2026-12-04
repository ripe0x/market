'use strict';
// Builds scores/previews/index.html, a contact sheet of the SVGs and tokenURIs the contracts
// returned (scores/previews/contract/, written by script/ScorePreviews.s.sol). Images are inlined
// so the page renders in sandboxed viewers. Usage: node scores/previews/build.cjs
const fs = require('fs');
const path = require('path');
const D = path.join(__dirname, 'contract');
const files = fs.readdirSync(D);
const img = (svg, alt) => `<figure><img src="data:image/svg+xml;base64,${Buffer.from(svg).toString('base64')}" width="150" alt="${alt}"><figcaption>${alt}</figcaption></figure>`;
let html = '<!doctype html><meta charset="utf-8"><title>Score previews</title><style>body{font:13px system-ui;background:#f4f4f4;margin:24px}.row{display:flex;flex-wrap:wrap;gap:12px}figure{margin:0}figcaption{font:11px ui-monospace,monospace;max-width:150px;overflow:hidden}pre{white-space:pre-wrap;font:11px ui-monospace,monospace}</style>';
html += '<h1>ScoreRenderer shared-phrases-0.1.0: contract output</h1>';
for (const t of ['canonical', 'neutral', 'bw', 'wb']) {
  html += `<h2>${t}</h2><div class="row">`;
  for (const f of files.filter(f => f.endsWith(`-${t}.svg`))) html += img(fs.readFileSync(path.join(D, f), 'utf8'), f.slice(0, 10) + '…');
  html += '</div>';
}
html += '<h2>tokenURI</h2><div class="row">';
for (const f of files.filter(f => f.endsWith('.uri.txt'))) {
  const j = JSON.parse(Buffer.from(fs.readFileSync(path.join(D, f), 'utf8').split(',')[1], 'base64').toString());
  const svg = Buffer.from(j.image.split(',')[1], 'base64').toString();
  html += `<div>${img(svg, f.replace('.uri.txt', ''))}<pre>${j.name.replace(/[<&]/g, '')}\n${j.attributes.map(a => `${a.trait_type}: ${a.value}`).join('\n').replace(/[<&]/g, '')}</pre></div>`;
}
fs.writeFileSync(path.join(__dirname, 'index.html'), html + '</div>');

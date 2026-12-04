'use strict';

// Regenerate only from the exact pinned artwork source. Verification never calls this tool.
const fs = require('node:fs');
const path = require('node:path');
const crypto = require('node:crypto');
const vm = require('node:vm');
const root = path.resolve(__dirname, '..');
const pins = {
  'reference/phrase-engine.js': '4ec30c70b6f194ca6d878dc16a076fbe61d74e0653633d53714b0e8b47e1f7e2',
  'reference/score-engine.js': '5f56162837d8d1aee2cc4e686313e81f73752e722b16d0a5ee1f5206b30d1fe9'
};
const sha256 = value => crypto.createHash('sha256').update(value).digest('hex');

function main() {
  if (process.argv.length !== 2) throw Error('This generator takes no arguments or output paths.');
  for (const [name, expected] of Object.entries(pins)) {
    if (sha256(fs.readFileSync(path.join(root, name))) !== expected) throw Error('Approved source changed: ' + name);
  }
  const C = require('../reference/phrase-engine.js');
  const treatments = ['canonical','neutral','bw','wb'];
  const entries = new Map();
  function add(address, group) {
    const a = C.normalizeAddress(address);
    if (!entries.has(a)) entries.set(a, {address:a,groups:[]});
    const row = entries.get(a);
    if (!row.groups.includes(group)) row.groups.push(group);
  }
  const context = {window:{}};
  vm.runInNewContext(fs.readFileSync(path.join(root,'reference/samples.js'),'utf8'), context);
  const originals = context.window.ACTIONS_SAMPLES.slice(0,12).map(s=>s.address);
  for (let i=0;i<originals.length;i++) add(originals[i], 'original-reference/' + i);
  for (let first=0;first<256;first++) add('0x'+first.toString(16).padStart(2,'0')+'00'.repeat(19),'opening-byte/'+first);
  for (let value=0;value<256;value++) add('0x'+value.toString(16).padStart(2,'0').repeat(20),'repeated-byte/'+value);
  const all = (1n<<160n)-1n;
  for (let index=0;index<160;index++) {
    const bit=1n<<BigInt(159-index);
    add('0x'+bit.toString(16).padStart(40,'0'),'single-bit/'+index);
    add('0x'+(all^bit).toString(16).padStart(40,'0'),'single-zero-bit/'+index);
  }
  C.corpus(100,0).forEach((address,index)=>add(address,'unselected/'+index));
  const base=Buffer.from(originals[2].slice(2),'hex');
  function changed(changes,label) {
    const b=Buffer.from(base);
    for(const [index,value] of Object.entries(changes)) b[Number(index)]=value;
    add('0x'+b.toString('hex'),label);
  }
  for (const boundary of [25,26]) for(const color of [0,1,2]) changed({7:boundary,8:color},`color-boundary/${boundary}/${color}`);
  for (const value of [0,1,254,255]) changed({15:value},'bridge-parity/'+value);
  for (const value of [0,1,127,128,254,255]) changed({9:value},'alignment-byte/'+value);
  for (const value of [0,1,2,253,254,255]) changed({10:value},'phase-byte/'+value);
  for (let value=0;value<8;value++) changed({14:value},'accent-voice/'+value);
  for (const [left,right] of [[0,0],[0,255],[255,0],[255,255],[85,170],[170,85],[0,7],[7,0]]) changed({4:left,12:right},`silence-pair/${left}/${right}`);
  let numericFilePresent=false,numericAddressValues=0;
  const numericPath=path.join(root,'fixtures/numeric-regressions.json');
  if(fs.existsSync(numericPath)) {
    numericFilePresent=true;
    const seen=new Set();
    function visit(value) {
      if(typeof value==='string' && /^0x[0-9a-fA-F]{40}$/.test(value)) {
        const a=C.normalizeAddress(value);
        if(!seen.has(a)){seen.add(a);numericAddressValues++;add(a,'numeric-regression');}
      } else if(Array.isArray(value)) value.forEach(visit);
      else if(value&&typeof value==='object') Object.values(value).forEach(visit);
    }
    visit(JSON.parse(fs.readFileSync(numericPath,'utf8')));
  }
  const list=[...entries.values()].map((row,index)=>({index,...row}));
  if(list.length>2500) throw Error('Unexpected fixture expansion; inspect the numeric input.');
  const fixtureRoot=path.join(root,'fixtures');fs.mkdirSync(fixtureRoot,{recursive:true});
  const data={schema:1,rendererVersion:C.version,sourceSha256:pins,treatments,bitIndexOrder:'most significant first',numericFilePresent,numericAddressValues,entries:list};
  fs.writeFileSync(path.join(fixtureRoot,'addresses.json'),JSON.stringify(data,null,2)+'\n');
  const lines=[];
  for(const row of list) {
    const outputs={};
    for(const treatment of treatments) {
      const svg=C.render(row.address,treatment);
      outputs[treatment]={svg,sha256:sha256(svg),bytes:Buffer.byteLength(svg)};
    }
    const s=C.structure(row.address),events=C.events(row.address);
    lines.push(JSON.stringify({index:row.index,address:row.address,groups:row.groups,outputs,
      structure:{anchor:s.anchor,bridge:s.bridge,meter:s.trace.meter,rests:s.rests.map(({measure,voice,y,h})=>({measure,voice,y,h}))},
      eventsSha256:sha256(JSON.stringify(events))}));
  }
  fs.writeFileSync(path.join(fixtureRoot,'golden.jsonl'),lines.join('\n')+'\n');
  process.stdout.write(JSON.stringify({addresses:list.length,svgOutputs:list.length*treatments.length,numericFilePresent,numericAddressValues,goldenSha256:sha256(fs.readFileSync(path.join(fixtureRoot,'golden.jsonl')))},null,2)+'\n');
}

try { main(); } catch (error) { process.stderr.write(error.stack+'\n');process.exitCode=1; }

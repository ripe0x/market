'use strict';

// Verify the frozen handoff, without regenerating expected outputs.
// Inspect emitted SVG rectangles independently. Original score states come
// from the frozen score engine, not the phrase renderer's geometry helper.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const crypto = require('node:crypto');
const vm = require('node:vm');

const root = path.resolve(__dirname, '..');
const hash = bytes => crypto.createHash('sha256').update(bytes).digest('hex');
const frozen = {
  'reference/phrase-engine.js': '4ec30c70b6f194ca6d878dc16a076fbe61d74e0653633d53714b0e8b47e1f7e2',
  'reference/score-engine.js': '5f56162837d8d1aee2cc4e686313e81f73752e722b16d0a5ee1f5206b30d1fe9',
  'reference/score-gif.js': 'd34b0294d7ce14238ca76ae0c57526db21ef887b87a90e2666891100d4133523'
};
const sourceHashes = Object.fromEntries(Object.keys(frozen).map(file => [file, hash(fs.readFileSync(path.join(root, file)))]));
const checks = {
  goldenSVGs:0, goldenStructures:0, goldenEvents:0, strictSVGs:0, nativeRecoveries:0, exactReproductions:0, repeatedRenders:0,
  originalStatesPreserved:0, anchorVoicesUncut:0, paletteGeometryMatches:0,
  boundedRestStructures:0, audioSchedules:0, rasterPixelsCompared:0,
  tamperedSVGsRejected:0, invalidInputsRejected:0
};
const report = {status:'RUNNING',sourceSha256:sourceHashes,checks};
const near = (a,b,message) => assert(Math.abs(a-b)<1e-8, message);

function parse(svg) {
  assert.equal(typeof svg, 'string');
  const m = /^<svg xmlns="http:\/\/www\.w3\.org\/2000\/svg" width="300" height="420" viewBox="0 0 300 420"><rect width="300" height="420" fill="(#[0-9a-f]{6})"\/><g transform="translate\(30 48\) scale\(0\.9375 1\.04\)">([\s\S]*)<\/g><\/svg>$/.exec(svg);
  assert(m, 'Unexpected shell, transform, extra geometry or hidden content');
  const paths = [...m[2].matchAll(/<path fill="(#[0-9a-f]{6})" d="([^"]*)"\/>/g)];
  assert(paths.length>=1 && paths.length<=3, 'More than three ink paths');
  assert.equal(paths.map(p=>p[0]).join(''), m[2], 'Only visible paths are permitted');
  const occupied=new Uint8Array(64*300), colors=new Uint32Array(64*300), rectangles=[];
  let ink=0;
  for(const p of paths) {
    assert.notEqual(p[1],m[1],'Invisible mark');
    const pieces=[...p[2].matchAll(/M(\d+(?:\.\d+)?) (\d+)h(\d+(?:\.\d+)?)v(\d+)h-(\d+(?:\.\d+)?)z/g)];
    assert.equal(pieces.map(v=>v[0]).join(''),p[2],'Unsupported rectangle grammar');
    for(const piece of pieces) {
      const [x,y,w,h,back]=piece.slice(1).map(Number),lane=Math.round((x-.4)/4);
      assert([x,y,w,h,back].every(Number.isFinite));
      assert.equal(w,3.2,'Changed mark width');assert.equal(back,w);
      near(x, lane*4+.4, 'Changed lane pitch or inset');
      assert(lane>=0&&lane<64&&h>0&&y>=0&&y+h<=300,'Source bounds');
      assert(30+x*.9375>=30 && 30+(x+w)*.9375<=270 && 48+y*1.04>=48 && 48+(y+h)*1.04<=360,'Canvas bounds');
      for(let yy=y;yy<y+h;yy++) {
        const at=yy*64+lane;assert.equal(occupied[at],0,'Overlapping source marks');
        occupied[at]=1;colors[at]=parseInt(p[1].slice(1),16);ink++;
      }
      rectangles.push({x,y,w,h,fill:p[1]});
    }
  }
  assert(rectangles.length>0,'Blank artwork');
  checks.strictSVGs++;
  return {paper:m[1],paths:paths.length,occupied,colors,rectangles,fieldCoverage:ink/(64*300)*.8};
}

function validateStates(parsed, trace, original, structure) {
  let sourceInk=0,remainingInk=0;
  for(let y=0;y<300;y++)for(let lane=0;lane<64;lane++) {
    const ink=parsed.occupied[y*64+lane];
    assert(!ink||original[y][lane]===1,'Renderer invented a score event');
    sourceInk+=original[y][lane];remainingInk+=ink;
    if(Math.floor(lane/8)===structure.anchor)assert.equal(ink,original[y][lane],'Sustained anchor cut');
  }
  for(const measure of trace.measures)for(const y of [measure.y,measure.y+measure.h-1])for(let lane=0;lane<64;lane++) {
    assert.equal(parsed.occupied[y*64+lane],original[y][lane],'Encoded half state disappeared');
  }
  checks.originalStatesPreserved++;checks.anchorVoicesUncut++;
  assert(remainingInk>0&&remainingInk<=sourceInk);
  return remainingInk/sourceInk;
}

function validateRests(s,trace,parsed,original) {
  assert.equal(s.rests.length,40,'Expected one rest record per phrase and voice');
  const keys=new Set(),mask=new Uint8Array(64*300);
  for(const r of s.rests) {
    const key=r.measure+','+r.voice;assert(!keys.has(key),'Two rests in one voice/measure');keys.add(key);
    assert(Number.isInteger(r.measure)&&r.measure>=0&&r.measure<5);
    assert(Number.isInteger(r.voice)&&r.voice>=0&&r.voice<8);
    assert(Number.isInteger(r.y)&&Number.isInteger(r.h)&&r.h>=0);
    const m=trace.measures[r.measure];
    assert(r.h<=Math.floor(m.h*.64),'Rest exceeds the common duration cap');
    if(r.h) {
      assert(r.h>=4,'Sub-grid hairline rest');
      assert(r.y>=m.y+4&&r.y+r.h<=m.y+m.h-4,'Encoded entry or exit erased');
      for(let y=r.y;y<r.y+r.h;y++)for(let lane=r.voice*8;lane<r.voice*8+8;lane++)mask[y*64+lane]=1;
    }
    if(r.voice===s.anchor)assert.equal(r.h,0);
  }
  for(let y=0;y<300;y++)for(let lane=0;lane<64;lane++) {
    const at=y*64+lane;assert.equal(parsed.occupied[at],mask[at]?0:original[y][lane],'Visible marks disagree with bounded rest windows');
  }
  checks.boundedRestStructures++;
}

function validateRaster(C,address,treatment,width) {
  const parsed=parse(C.render(address,treatment)),r=C.raster(address,treatment,{},width);
  assert.equal(r.width,width);assert.equal(r.height,Math.round(width*1.4));assert.equal(r.pixels.length,r.width*r.height);
  for(let py=0;py<r.height;py++)for(let px=0;px<r.width;px++) {
    const x=((px+.5)*300/r.width-30)/.9375,y=((py+.5)*420/r.height-48)/1.04;
    const lane=Math.floor(x/4),yy=Math.floor(y),dx=x-lane*4;
    let expected=parseInt(parsed.paper.slice(1),16);
    if(lane>=0&&lane<64&&yy>=0&&yy<300&&dx>=.4&&dx<3.6&&parsed.occupied[yy*64+lane])expected=parsed.colors[yy*64+lane];
    const actual=parseInt(r.palette[r.pixels[py*r.width+px]].slice(1),16);
    assert.equal(actual,expected,`Raster center ${px},${py}`);checks.rasterPixelsCompared++;
  }
}

function main() {
  for(const [file,digest]of Object.entries(frozen))assert.equal(sourceHashes[file],digest,'Changed frozen reference '+file);
  const C=require('../reference/phrase-engine.js'),B=require('../reference/score-engine.js');
  const sampleContext={window:{}};vm.runInNewContext(fs.readFileSync(path.join(root,'reference/samples.js'),'utf8'),sampleContext);
  const originals=sampleContext.window.ACTIONS_SAMPLES.slice(0,12).map(s=>s.address);
  const fixtureText=fs.readFileSync(path.join(root,'fixtures/addresses.json'),'utf8');
  const fixtureData=JSON.parse(fixtureText);
  assert.equal(fixtureData.rendererVersion,C.version,'Fixture renderer version');
  assert.deepEqual(fixtureData.treatments,['canonical','neutral','bw','wb'],'Treatment enumeration');
  for(const [file,digest] of Object.entries(fixtureData.sourceSha256))assert.equal(sourceHashes[file],digest,'Fixture source pin');
  const expectedRows=fs.readFileSync(path.join(root,'fixtures/golden.jsonl'),'utf8').trimEnd().split('\n').map(line=>JSON.parse(line));
  assert.equal(expectedRows.length,fixtureData.entries.length,'Golden fixture count');
  const addresses=fixtureData.entries.map((entry,index)=>{
    assert.equal(entry.index,index,'Fixture index');
    assert(/^0x[0-9a-f]{40}$/.test(entry.address),'Fixture address must retain all 20 bytes');
    assert.deepEqual(expectedRows[index].groups,entry.groups,'Fixture grouping');
    assert.equal(expectedRows[index].index,index,'Golden index');
    assert.equal(expectedRows[index].address,entry.address,'Golden address');
    return entry.address;
  });
  assert.equal(new Set(addresses).size,addresses.length,'Duplicate fixture address');
  assert(addresses.length>=900 && addresses.length<=2500,'Unexpected fixture size');
  const goldens=new Map(expectedRows.map(row=>[row.address,row]));
  function hasFixture(address,group) {
    const row=goldens.get(address);
    assert(row&&row.groups.includes(group),'Missing fixture '+group+' '+address);
  }
  originals.forEach((address,index)=>hasFixture(address,'original-reference/'+index));
  for(let value=0;value<256;value++) {
    const byte=value.toString(16).padStart(2,'0');
    hasFixture('0x'+byte+'00'.repeat(19),'opening-byte/'+value);
    hasFixture('0x'+byte.repeat(20),'repeated-byte/'+value);
  }
  const allBits=(1n<<160n)-1n;
  for(let index=0;index<160;index++) {
    const bit=1n<<BigInt(159-index);
    hasFixture('0x'+bit.toString(16).padStart(40,'0'),'single-bit/'+index);
    hasFixture('0x'+(allBits^bit).toString(16).padStart(40,'0'),'single-zero-bit/'+index);
  }
  C.corpus(100,0).forEach((address,index)=>hasFixture(address,'unselected/'+index));
  const numericPath=path.join(root,'fixtures/numeric-regressions.json');
  assert.equal(fixtureData.numericFilePresent,fs.existsSync(numericPath),'Numeric fixture input changed; deliberately rebuild fixtures');
  if(fs.existsSync(numericPath)) {
    const numericAddresses=new Set();
    function visit(value) {
      if(typeof value==='string'&&/^0x[0-9a-fA-F]{40}$/.test(value))numericAddresses.add(C.normalizeAddress(value));
      else if(Array.isArray(value))value.forEach(visit);
      else if(value&&typeof value==='object')Object.values(value).forEach(visit);
    }
    visit(JSON.parse(fs.readFileSync(numericPath,'utf8')));
    assert.equal(fixtureData.numericAddressValues,numericAddresses.size,'Numeric address count');
    for(const address of numericAddresses)hasFixture(address,'numeric-regression');
  }
  const edges=['0x'+'00'.repeat(20),'0x'+'ff'.repeat(20),'0x'+'aa'.repeat(20),'0x'+'55'.repeat(20)];
  assert.deepEqual(C.corpus(100,0),C.corpus(100,0),'Nondeterministic address set');
  const metrics={coverage:{min:1,max:0},retainedSourceInk:{min:1,max:0},svgBytes:{min:Infinity,max:0},rectangles:{min:Infinity,max:0},inkPaths:{max:0},accentedAddresses:0};
  for(const address of addresses) {
    const trace=B.trace(address),original=B.grid(B.score(address)),s=C.structure(address),byTreatment={};
    for(const treatment of ['canonical','neutral','bw','wb']) {
      const svg=C.render(address,treatment),parsed=parse(svg),recovered=C.recoverSVG(svg);
      const golden=goldens.get(address).outputs[treatment];
      assert.equal(svg,golden.svg,'Changed approved SVG: '+address+' '+treatment);
      assert.equal(hash(svg),golden.sha256,'Golden SVG SHA256');
      assert.equal(Buffer.byteLength(svg),golden.bytes,'Golden SVG byte count');
      checks.goldenSVGs++;
      assert.equal(recovered.address,address,'Incorrect native recovery');checks.nativeRecoveries++;
      assert.equal(C.render(recovered.address,recovered.treatment),svg,'Failed exact SVG reproduction');checks.exactReproductions++;
      assert.equal(C.render(address,treatment),svg,'Nondeterministic render');checks.repeatedRenders++;
      byTreatment[treatment]=parsed;
      metrics.svgBytes.min=Math.min(metrics.svgBytes.min,Buffer.byteLength(svg));metrics.svgBytes.max=Math.max(metrics.svgBytes.max,Buffer.byteLength(svg));
      metrics.rectangles.min=Math.min(metrics.rectangles.min,parsed.rectangles.length);metrics.rectangles.max=Math.max(metrics.rectangles.max,parsed.rectangles.length);
      metrics.inkPaths.max=Math.max(metrics.inkPaths.max,parsed.paths);
      if(treatment==='neutral')for(const r of parsed.rectangles)assert(/^#([a-f0-9]{2})\1\1$/.test(r.fill),'Nonneutral gray');
      if(treatment==='bw'||treatment==='wb')for(const r of parsed.rectangles)assert.equal(r.fill,treatment==='bw'?'#000000':'#ffffff');
    }
    const neutral=byTreatment.neutral,retained=validateStates(neutral,trace,original,s);
    validateRests(s,trace,neutral,original);
    assert.deepEqual({anchor:s.anchor,bridge:s.bridge,meter:s.trace.meter,rests:s.rests.map(({measure,voice,y,h})=>({measure,voice,y,h}))},goldens.get(address).structure,'Changed golden structure');
    checks.goldenStructures++;
    for(const treatment of ['canonical','bw','wb']) {assert.deepEqual(byTreatment[treatment].occupied,neutral.occupied,'Palette changed score geometry');checks.paletteGeometryMatches++;}
    metrics.coverage.min=Math.min(metrics.coverage.min,neutral.fieldCoverage);metrics.coverage.max=Math.max(metrics.coverage.max,neutral.fieldCoverage);
    metrics.retainedSourceInk.min=Math.min(metrics.retainedSourceInk.min,retained);metrics.retainedSourceInk.max=Math.max(metrics.retainedSourceInk.max,retained);
    const description=C.describe(address);
    near(description.coverage,neutral.fieldCoverage,'Reported field coverage');
    if(description.accent)metrics.accentedAddresses++;
    const music=C.events(address);
    assert.equal(hash(JSON.stringify(music)),goldens.get(address).eventsSha256,'Changed golden music events');
    checks.goldenEvents++;
    assert.deepEqual(C.events(address),music,'Nondeterministic music');
    assert(Number.isFinite(music.tempo)&&music.tempo>0&&Number.isFinite(music.duration)&&music.duration>0);
    assert(music.notes.length>0,'Empty music');
    let previous=-1;
    for(const note of music.notes) {
      assert(note.time>=previous,'Notes not time ordered');previous=note.time;
      assert([note.time,note.duration,note.midi,note.velocity,note.voice].every(Number.isFinite));
      assert(note.time>=0&&note.duration>0&&note.time+note.duration<=music.duration&&note.velocity>0&&note.velocity<=1&&note.voice>=0&&note.voice<8,'Invalid audio event');
      const start=note.time/(60/music.tempo*16)*300,end=start+note.duration/.88/(60/music.tempo*16)*300;
      for(const rest of s.rests.filter(r=>r.voice===note.voice&&r.h))assert(end<=rest.y+1e-7||start>=rest.y+rest.h-1e-7,'Music crosses a visible rest');
    }
    checks.audioSchedules++;
  }
  for(const address of [edges[0],edges[1],originals[0],originals[2]])for(const treatment of ['canonical','wb'])validateRaster(C,address,treatment,101);
  const valid=C.render(originals[0]),firstRect=valid.match(/M\d+(?:\.\d+)? \d+h3\.2v\d+h-3\.2z/)[0];
  const bad=[
    valid.replace('</svg>','<script>alert(1)</script></svg>'),
    valid.replace('</svg>','<metadata>0x00</metadata></svg>'),
    valid.replace('<svg ','<svg data-address="0x00" '),
    valid.replace('translate(30 48)','translate(31 48)'),
    valid.replace(firstRect,firstRect+firstRect),
    valid.replace(firstRect,''),
    valid.replace(/h3\.2v/,'h3.1v'),
    valid.replace(/<path fill="#[a-f0-9]{6}"/,'<path fill="#dedede"'),
    valid.replace(/<path fill="#[a-f0-9]{6}"/,'<path fill="#888888"'),
    valid.replace('width="300"','width="301"'),
    valid.replace(firstRect,firstRect.replace(/v\d+/,'v301')),
    '<svg xmlns="http://www.w3.org/2000/svg"><image href="https://example.test/x"/></svg>'
  ];
  for(const input of bad){assert.throws(()=>C.recoverSVG(input),'Accepted tampered SVG');checks.tamperedSVGsRejected++;}
  for(const call of [()=>C.render('not-an-address'),()=>C.render('0x00'),()=>C.render(originals[0],'sepia'),()=>C.raster(originals[0],'neutral',{},0),()=>C.raster(originals[0],'neutral',{},4097),()=>C.corpus(0),()=>C.corpus(1,-1),()=>C.recoverSVG(null),()=>C.recoverSVG('x'.repeat(100001))]){assert.throws(call);checks.invalidInputsRejected++;}
  for(const [file,digest]of Object.entries(sourceHashes))assert.equal(hash(fs.readFileSync(path.join(root,file))),digest,'Source changed during validation '+file);
  Object.assign(report,{status:'PASS',engineVersion:C.version,distinctAddresses:addresses.length,fixtureGroups:Object.fromEntries([...new Set(fixtureData.entries.flatMap(e=>e.groups.map(g=>g.split('/')[0])))].map(group=>[group,fixtureData.entries.filter(e=>e.groups.some(g=>g.split('/')[0]===group)).length])),metrics,
    invariants:{sourceLanePitch:4,sourceMarkWidth:3.2,canvas:[300,420],field:[30,48,240,312],transform:'translate(30 48) scale(0.9375 1.04)',neutralInk:['#999999','#2b2b2b'],maxSVGElements:6},
    limitations:['Native exported SVG grammar only; no optical raster recovery.','This validates JavaScript and SVG output, not a Solidity port or gas usage.','Collection samples are deterministic test addresses, not a measured distribution of future mints.'],fixturesSha256:{addresses:hash(fixtureText),golden:hash(fs.readFileSync(path.join(root,'fixtures/golden.jsonl')))}});
}

try {if(process.argv.length!==2)throw Error('This verifier takes no arguments and never regenerates fixtures.');main();}catch(error){report.status='FAIL';report.error={message:error.message,stack:error.stack};process.exitCode=1;}
fs.writeFileSync(path.join(root,'validation/reference-validation.json'),JSON.stringify(report,null,2)+'\n');
console.log(JSON.stringify(report,null,2));

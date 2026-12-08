/* Actions score prototype. Exact browser port of the approved Python core. */
(function (root, factory) {
  'use strict';
  const api = factory();
  if (typeof module === 'object' && module.exports) module.exports = api;
  if (root) root.ActionsScore = api;
})(typeof globalThis !== 'undefined' ? globalThis : this, function () {
  'use strict';

  const W = 64, H = 300, SUSTAIN = 60;
  const layout = Object.freeze({x:30,y:48,width:240,height:312,scaleX:0.9375,scaleY:1.04,
    transform:'translate(30 48) scale(0.9375 1.04)'});
  const THEMES = [
    [0,0,1,2,0,0,1,2], [0,1,0,2,0,1,0,2],
    [0,0,1,0,2,1,0,0], [1,0,2,0,1,0,2,0],
    [0,3,1,0,0,3,1,0], [1,0,0,2,1,0,0,2],
    [0,0,3,1,0,0,3,1], [0,1,2,0,3,1,2,0]
  ];
  const METERS = [
    [60,60,60,60], [48,72,48,72], [72,48,72,48], [36,84,84,36],
    [84,36,36,84], [48,48,96,48], [36,60,84,60], [84,60,60,36]
  ];
  const BASE = [0b10101010,0b11111111,0b00010001,0b11001100];
  const TOGGLES = [[16,1],[128,1],[128,4],[32,1]];
  const ORDERS = [[7,5,3,1,6,2],[6,5,4,3,2,1],[4,0,6,3,5,1],[7,6,3,2,4,1]];
  const LEVELS = [[2,3,4,6],[3,4,5,6],[0,1,1,2],[2,3,4,4]];
  const familyNames = Object.freeze(['stripe','mass','open','pulse']);
  const palettes = Object.freeze({
    neutral: Object.freeze({paper:'#dedede',long:'#2b2b2b',short:'#999999'}),
    bw: Object.freeze({paper:'#ffffff',long:'#000000',short:'#000000'}),
    wb: Object.freeze({paper:'#000000',long:'#ffffff',short:'#ffffff'})
  });
  const treatmentLabels = Object.freeze({neutral:'Neutral',bw:'Black on white',wb:'White on black'});

  function normalizeAddress(address) {
    if (typeof address !== 'string') throw new Error('Enter a 20 byte hexadecimal address.');
    const value = address.toLowerCase().replace(/^0x/, '');
    if (!/^[0-9a-f]{40}$/.test(value)) throw new Error('Enter 0x followed by 40 hexadecimal characters.');
    return '0x' + value;
  }
  function bytes(address) {
    return normalizeAddress(address).slice(2).match(/../g).map(v => parseInt(v,16));
  }
  function rotate(mask,phase) {
    phase %= 8;
    return ((mask << phase) | (mask >> ((8-phase)%8))) & 255;
  }
  function alphabet(family,phase,density,anchor=false) {
    const structural = anchor ? BASE[family] : ORDERS[family].slice(0,LEVELS[family][density]).reduce((m,b) => m+(1<<b),0);
    const [a,b] = TOGGLES[family];
    return [0,1,2,3].map(state => rotate(structural ^ ((state&2)?a:0) ^ ((state&1)?b:0),phase));
  }
  function structure(opening) {
    let theme = THEMES[opening&7].slice();
    theme[0] = 0;
    if (opening&8) theme = [theme[0],...theme.slice(1).reverse()];
    const phases = theme.map((family,g) => g && (family===0 || family===3) ? ((Math.floor(g/2)+(opening>>2))&1) : 0);
    return {theme,phases,density:opening>>2};
  }
  function arrangement(measure,theme) {
    return measure%2 ? [...theme.slice(1),theme[0]] : theme.slice();
  }
  function popcount(mask) {
    let count = 0;
    while (mask) { mask &= mask-1; count++; }
    return count;
  }
  function trace(address) {
    const data = bytes(address), opening = data[0]>>4;
    const {theme,phases,density} = structure(opening);
    const heights = [60,...METERS[data[0]&7]];
    const states = Array(8).fill(0), rows = [], measures = [];
    let y = 0;
    heights.forEach((height,r) => {
      const families = arrangement(r,theme), low = [], high = [];
      for (let g=0; g<8; g++) {
        const nibble = (data[r*4+Math.floor(g/2)] >> (g%2===0?4:0))&15;
        const p = states[g]^(nibble>>2), q = p^(nibble&3);
        states[g] = q;
        const values = alphabet(families[g],phases[g],density,r===0 && g===0);
        low.push(values[p]); high.push(values[q]);
      }
      const half = Math.floor(height/2);
      rows.push({y,h:half,masks:low,families:families.slice(),measure:r,half:0});
      rows.push({y:y+half,h:height-half,masks:high,families:families.slice(),measure:r,half:1});
      measures.push({index:r,y,h:height,phrase:r%2?'B':'A',families:families.slice()});
      y += height;
    });
    const occupied = rows.reduce((total,row) => total+row.h*row.masks.reduce((sum,m) => sum+popcount(m),0),0);
    return {rows,measures,opening,themes:{A:theme.slice(),B:arrangement(1,theme)},
      sequence:['A','B','A','B','A'],meter:heights.slice(),phases:phases.slice(),density,coverage:occupied/(W*H)};
  }
  function score(address) {
    return trace(address).rows.map(row => [row.y,row.h,row.masks.slice()]);
  }
  function lineFromMasks(masks) {
    return masks.flatMap(mask => Array.from({length:8},(_,j) => (mask>>(7-j))&1));
  }
  function grid(rows) {
    const pixels = [];
    for (const [y,height,masks] of rows) {
      if (y !== pixels.length) throw new Error('Score rows must be contiguous.');
      const line = lineFromMasks(masks);
      for (let i=0; i<height; i++) pixels.push(line.slice());
    }
    return pixels;
  }
  function decode(pixels) {
    if (!Array.isArray(pixels) || pixels.length!==H || pixels.some(row => !Array.isArray(row) || row.length!==W)) {
      throw new Error('Expected a 64 by 300 binary field.');
    }
    if (pixels.some(row => row.some(value => value!==0 && value!==1))) throw new Error('Expected binary cells.');
    const mask = (y,g) => pixels[y].slice(g*8,g*8+8).reduce((sum,v,j) => sum+(v<<(7-j)),0);
    function state(value,family,phase,density,anchor=false) {
      const result = alphabet(family,phase,density,anchor).indexOf(value);
      if (result<0) throw new Error('Field contains an invalid motif state.');
      return result;
    }
    const first = state(mask(0,0),0,0,0,true), last = state(mask(59,0),0,0,0,true);
    const opening = (first<<2)|(last^first);
    const {theme,phases,density} = structure(opening);
    const data = [], states = Array(8).fill(0);
    let y = 0;
    for (let r=0; r<5; r++) {
      const height = r ? METERS[data[0]&7][r-1] : 60;
      const families = arrangement(r,theme), nibbles = [];
      for (let g=0; g<8; g++) {
        const anchor = r===0 && g===0;
        const p = state(mask(y,g),families[g],phases[g],density,anchor);
        const q = state(mask(y+height-1,g),families[g],phases[g],density,anchor);
        nibbles.push(((p^states[g])<<2)|(q^p));
        states[g] = q;
      }
      for (let g=0; g<8; g+=2) data.push((nibbles[g]<<4)|nibbles[g+1]);
      y += height;
    }
    const address = '0x'+data.map(v => v.toString(16).padStart(2,'0')).join('');
    const canonical = grid(score(address));
    for (let row=0; row<H; row++) for (let x=0; x<W; x++) {
      if (canonical[row][x]!==pixels[row][x]) throw new Error('Decoded address does not reproduce the complete field.');
    }
    return address;
  }
  function rectangles(rows) {
    const out = [];
    let active = new Map();
    for (const [y,height,masks] of rows) {
      const line = lineFromMasks(masks), spans = [];
      let x = 0;
      while (x<W) {
        if (!line[x]) {x++;continue;}
        const start = x;
        while (x<W && line[x]) x++;
        spans.push([start*4,(x-start)*4]);
      }
      const following = new Map();
      for (const [left,width] of spans) {
        const key = `${left},${width}`;
        let index = active.get(key);
        if (index!==undefined) out[index][3] += height;
        else {index=out.length;out.push([left,y,width,height]);}
        following.set(key,index);
      }
      active = following;
    }
    return out;
  }
  function tonalGrid(rows) {
    const occupied = grid(rows), result = Array.from({length:H},() => Array(W).fill(0));
    for (let x=0; x<W; x++) {
      let y = 0;
      while (y<H) {
        if (!occupied[y][x]) {y++;continue;}
        const start = y;
        while (y<H && occupied[y][x]) y++;
        const tone = y-start>=SUSTAIN ? 2 : 1;
        for (let row=start; row<y; row++) result[row][x] = tone;
      }
    }
    return result;
  }
  function layerRows(pixels,tone) {
    const out = [];
    pixels.forEach((row,y) => {
      const masks = Array.from({length:8},(_,g) => {
        let value = 0;
        for (let j=0; j<8; j++) if (row[g*8+j]===tone) value += 1<<(7-j);
        return value;
      });
      const previous = out[out.length-1];
      if (previous && masks.every((m,i) => m===previous[2][i])) previous[1]++;
      else out.push([y,1,masks]);
    });
    return out;
  }
  function path(boxes) {
    return boxes.map(([x,y,w,h]) => `M${x} ${y}h${w}v${h}h-${w}z`).join('');
  }
  function renderRows(rows,treatment='neutral') {
    const p = palettes[treatment];
    if (!p) throw new Error('Choose Neutral, Black on white or White on black.');
    let ink;
    if (treatment!=='neutral') ink = `<path fill="${p.long}" d="${path(rectangles(rows))}"/>`;
    else {
      const tones = tonalGrid(rows);
      ink = [[1,'short'],[2,'long']].map(([tone,name]) => `<path fill="${p[name]}" d="${path(rectangles(layerRows(tones,tone)))}"/>`).join('');
    }
    return '<svg xmlns="http://www.w3.org/2000/svg" width="300" height="420" viewBox="0 0 300 420">'+
      `<rect width="300" height="420" fill="${p.paper}"/>`+
      `<g transform="${layout.transform}">${ink}</g></svg>`;
  }
  function render(address,treatment='neutral') {return renderRows(score(address),treatment);}

  // Deliberately accepts only this prototype's exported SVG grammar. It never
  // inserts input into a document, follows links, executes scripts or reads IDs.
  function recoverSVG(svg) {
    if (typeof svg!=='string' || svg.length>100000) throw new Error('Choose an SVG exported by this prototype.');
    const shell = /^<svg xmlns="http:\/\/www\.w3\.org\/2000\/svg" width="300" height="420" viewBox="0 0 300 420"><rect width="300" height="420" fill="(#[0-9a-f]{6})"\/><g transform="(?:translate\(30 48\) scale\(0\.9375 1\.04\)|translate\(22 60\))">([\s\S]*)<\/g><\/svg>$/.exec(svg);
    if (!shell) throw new Error('Choose an unmodified SVG exported by this prototype.');
    const treatment = Object.keys(palettes).find(name => palettes[name].paper===shell[1]);
    if (!treatment) throw new Error('Unsupported paper color.');
    const fills = treatment==='neutral' ? [palettes.neutral.short,palettes.neutral.long] : [palettes[treatment].long];
    const tags = [...shell[2].matchAll(/<path fill="(#[0-9a-f]{6})" d="([^"]*)"\/>/g)];
    if (tags.length!==fills.length || tags.map(m => m[0]).join('')!==shell[2] || tags.some((m,i) => m[1]!==fills[i])) {
      throw new Error('SVG paths must be visible score ink without extra elements.');
    }
    const pixels = Array.from({length:H},() => Array(W).fill(0));
    for (const tag of tags) {
      const boxes = [...tag[2].matchAll(/M(\d+) (\d+)h(\d+)v(\d+)h-(\d+)z/g)];
      if (boxes.map(m => m[0]).join('')!==tag[2]) throw new Error('Unsupported SVG path.');
      for (const box of boxes) {
        const [x,y,w,h,back] = box.slice(1).map(Number);
        if (![x,y,w,h,back].every(Number.isSafeInteger) || w!==back || x%4 || w%4 || w<=0 || h<=0 || x<0 || x+w>256 || y<0 || y+h>H) {
          throw new Error('SVG path falls outside the score grid.');
        }
        for (let row=y; row<y+h; row++) for (let col=x/4; col<(x+w)/4; col++) {
          if (pixels[row][col]) throw new Error('Score ink paths overlap.');
          pixels[row][col] = 1;
        }
      }
    }
    return decode(pixels);
  }
  return Object.freeze({version:'score-refined-2',width:300,height:420,fieldWidth:W,fieldHeight:H,layout,
    palettes,treatmentLabels,familyNames,normalizeAddress,trace,score,grid,decode,rectangles,
    render,renderRows,recoverSVG});
});

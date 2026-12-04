/* Actions / Scores. One phrase grammar, with shared rests and constant marks. */
(function(root,factory){
  'use strict';
  const api=factory(typeof module==='object'&&module.exports?require('./score-engine.js'):root.ActionsScore);
  if(typeof module==='object'&&module.exports)module.exports=api;
  if(root)root.ActionsPhrases=api;
})(typeof globalThis!=='undefined'?globalThis:this,function(Score){
  'use strict';
  const VERSION='shared-phrases-0.1.0',WIDTH=3.2,INSET=.4;
  const INKS=['#ba4938','#3756a4','#947025'];
  const TRANSFORM='translate(30 48) scale(0.9375 1.04)';
  const cache=new Map(),normalizeAddress=a=>Score.normalizeAddress(a);
  const clamp=(n,a,b)=>Math.max(a,Math.min(b,n));
  const count=n=>{let k=0;while(n){n&=n-1;k++;}return k;};
  const fmt=n=>String(Math.round(n*1000)/1000);
  function structure(address){
    const a=normalizeAddress(address),bytes=a.slice(2).match(/../g).map(x=>parseInt(x,16)),trace=Score.trace(a);
    const silence=((255-bytes[4])*(255-bytes[12]))/65025;
    const activity=1-silence,alignment=.4+.5*silence+.1*(bytes[9]/255);
    const strengths=Array.from({length:8},(_,g)=>trace.rows.reduce((n,r)=>n+r.h*count(r.masks[g]),0));
    const anchor=strengths.indexOf(Math.max(...strengths)),bridge=(anchor+3+(bytes[15]&1))%8;
    const centers=[.4,.6,.48],phase=bytes[10]%3,rests=[];
    for(const measure of trace.measures){
      for(let voice=0;voice<8;voice++){
        const role=(voice+(measure.index%2?1:0))%8;
        const neighborhood=Math.floor(((role+phase)%8)/3),center=centers[neighborhood];
        const personal=.34+.32*(bytes[(11+role)%20]/255);
        const middle=alignment*center+(1-alignment)*personal;
        const contour=[.12,.02,-.12,.04][(role+phase)%4];
        let amount=clamp(silence*1.35-.08+contour,0,.64);
        // A sustained voice holds the field while nearby phrases breathe.
        if(voice===anchor)amount=0;
        else if(voice===bridge)amount*=.35;
        else if(Math.abs(voice-anchor)===1)amount*=.45;
        let length=Math.floor(measure.h*amount);
        if(length<4)length=0;
        const edge=Math.max(6,Math.ceil(measure.h*.14));
        const start=length?clamp(Math.round(measure.h*middle-length/2),edge,measure.h-edge-length):0;
        rests.push({measure:measure.index,voice,y:measure.y+start,h:length,amount:measure.h?length/measure.h:0});
      }
    }
    return {address:a,bytes,trace,activity,silence,alignment,anchor,bridge,rests};
  }
  function build(address){
    const a=normalizeAddress(address);if(cache.has(a))return cache.get(a);
    const s=structure(a),original=Score.grid(Score.score(a)),tones=new Uint8Array(64*300),visible=new Uint8Array(64*300);
    for(let lane=0;lane<64;lane++){
      let y=0;while(y<300){if(!original[y][lane]){y++;continue;}const begin=y;while(y<300&&original[y][lane])y++;
        const tone=y-begin>=60?2:1;for(let yy=begin;yy<y;yy++)tones[yy*64+lane]=tone;}
    }
    visible.set(tones);
    for(const r of s.rests)if(r.h)for(let y=r.y;y<r.y+r.h;y++)for(let lane=r.voice*8;lane<r.voice*8+8;lane++)visible[y*64+lane]=0;
    const accentVoice=s.bytes[14]%8,accentMeasure=s.trace.measures[4],rects=[];
    let occupied=0;
    for(let lane=0;lane<64;lane++){
      let y=0;while(y<300){if(!visible[y*64+lane]){y++;continue;}
        const begin=y,tone=visible[y*64+lane],accent=Math.floor(lane/8)===accentVoice&&y>=accentMeasure.y;
        while(y<300&&visible[y*64+lane]===tone&&(Math.floor(lane/8)===accentVoice&&y>=accentMeasure.y)===accent)y++;
        rects.push({x:lane*4+INSET,y:begin,w:WIDTH,h:y-begin,tone,accent});occupied+=y-begin;
      }
    }
    const result={...s,rects,coverage:occupied/(64*300)*WIDTH/4,fieldCoverage:occupied/(64*300),accentVoice};
    if(cache.size>=160)cache.delete(cache.keys().next().value);cache.set(a,result);return result;
  }
  function palette(address,treatment='canonical'){
    if(!['canonical','neutral','bw','wb'].includes(treatment))throw Error('Choose a supported impression.');
    if(treatment==='bw')return{paper:'#ffffff',short:'#000000',long:'#000000',accent:'#000000'};
    if(treatment==='wb')return{paper:'#000000',short:'#ffffff',long:'#ffffff',accent:'#ffffff'};
    const s=build(address);return{paper:'#dedede',short:'#999999',long:'#2b2b2b',accent:treatment==='canonical'&&s.bytes[7]<26?INKS[s.bytes[8]%3]:null};
  }
  function geometry(address,treatment='canonical'){
    const s=build(address),p=palette(s.address,treatment);
    return{address:s.address,palette:p,rects:s.rects.map(r=>({...r,fill:r.accent&&p.accent?p.accent:r.tone===2?p.long:p.short}))};
  }
  function path(rs){return rs.map(r=>`M${fmt(r.x)} ${r.y}h${fmt(r.w)}v${r.h}h-${fmt(r.w)}z`).join('');}
  function render(address,treatment='canonical'){
    const g=geometry(address,treatment),colors=[...new Set(g.rects.map(r=>r.fill))];
    return '<svg xmlns="http://www.w3.org/2000/svg" width="300" height="420" viewBox="0 0 300 420">'+`<rect width="300" height="420" fill="${g.palette.paper}"/><g transform="${TRANSFORM}">`+
      colors.map(fill=>`<path fill="${fill}" d="${path(g.rects.filter(r=>r.fill===fill))}"/>`).join('')+'</g></svg>';
  }
  function raster(address,treatment='canonical',options={},width=300){
    if(!Number.isInteger(width)||width<1||width>4096)throw Error('Choose an image width from 1 to 4096.');
    const height=Math.round(width*1.4),g=geometry(address,treatment),palette=[g.palette.paper],pixels=new Uint8Array(width*height),sx=width/300,sy=height/420;
    for(const r of g.rects){
      if(!palette.includes(r.fill))palette.push(r.fill);const ink=palette.indexOf(r.fill);
      const x0=Math.max(0,Math.ceil((30+r.x*.9375)*sx-.5)),x1=Math.min(width,Math.ceil((30+(r.x+r.w)*.9375)*sx-.5));
      const y0=Math.max(0,Math.ceil((48+r.y*1.04)*sy-.5)),y1=Math.min(height,Math.ceil((48+(r.y+r.h)*1.04)*sy-.5));
      for(let y=y0;y<y1;y++)pixels.fill(ink,y*width+x0,y*width+x1);
    }
    return{width,height,palette,pixels};
  }
  let prefixMap=null;
  function prefixes(){
    if(prefixMap)return prefixMap;prefixMap=new Map();
    for(let first=0;first<256;first++){
      const rows=Score.trace('0x'+first.toString(16).padStart(2,'0')+'00'.repeat(19)).rows;
      const key=[rows[0].masks[0],rows[1].masks[0],rows[0].masks[1],rows[1].masks[1]].join(',');
      if(prefixMap.has(key))throw Error('Ambiguous score entry.');prefixMap.set(key,first);
    }return prefixMap;
  }
  function recoverSVG(svg){
    if(typeof svg!=='string'||svg.length>100000)throw Error('Choose an SVG exported by this score.');const raw=svg.trim();
    const shell=/^<svg xmlns="http:\/\/www\.w3\.org\/2000\/svg" width="300" height="420" viewBox="0 0 300 420"><rect width="300" height="420" fill="(#[0-9a-f]{6})"\/><g transform="translate\(30 48\) scale\(0\.9375 1\.04\)">([\s\S]*)<\/g><\/svg>$/.exec(raw);
    if(!shell)throw Error('This SVG is outside the supported score format.');
    const tags=[...shell[2].matchAll(/<path fill="(#[0-9a-f]{6})" d="([^"]*)"\/>/g)],cells=new Uint8Array(64*300);
    if(!tags.length||tags.map(t=>t[0]).join('')!==shell[2])throw Error('Only visible score paths are supported.');
    for(const tag of tags){
      if(tag[1]===shell[1])throw Error('Invisible score ink.');
      const rs=[...tag[2].matchAll(/M(\d+(?:\.\d+)?) (\d+)h(\d+(?:\.\d+)?)v(\d+)h-(\d+(?:\.\d+)?)z/g)];
      if(rs.map(r=>r[0]).join('')!==tag[2])throw Error('Unsupported score geometry.');
      for(const r of rs){
        const [x,y,w,h,back]=r.slice(1).map(Number),lane=Math.round((x-INSET)/4);
        if(Math.abs(x-(lane*4+INSET))>1e-8||lane<0||lane>63||w!==WIDTH||w!==back||h<1||y+h>300)throw Error('The mark is outside the score grid.');
        for(let yy=y;yy<y+h;yy++){const at=yy*64+lane;if(cells[at])throw Error('Overlapping score marks.');cells[at]=1;}
      }
    }
    const mask=(y,g)=>Array.from({length:8},(_,i)=>cells[y*64+g*8+i]).reduce((n,v,i)=>n+(v<<(7-i)),0);
    const key=[mask(0,0),mask(59,0),mask(0,1),mask(59,1)].join(','),first=prefixes().get(key);
    if(first===undefined)throw Error('The opening phrase cannot be read.');
    const skeleton=Score.trace('0x'+first.toString(16).padStart(2,'0')+'00'.repeat(19)),rows=[];
    for(const m of skeleton.measures){const half=Math.floor(m.h/2);
      rows.push([m.y,half,Array.from({length:8},(_,g)=>mask(m.y,g))]);
      rows.push([m.y+half,m.h-half,Array.from({length:8},(_,g)=>mask(m.y+m.h-1,g))]);
    }
    const address=Score.decode(Score.grid(rows));
    for(const treatment of ['canonical','neutral','bw','wb'])if(render(address,treatment)===raw)return{address,treatment};
    throw Error('The recovered address does not reproduce this drawing.');
  }
  function corpus(count=100,batch=0){
    if(!Number.isInteger(count)||count<1||count>10000||!Number.isInteger(batch)||batch<0)throw Error('Invalid address set.');
    let state=(0x37e18a65^Math.imul(batch+1,0x9e3779b9))>>>0;
    const next=()=>{state=(state+0x6d2b79f5)>>>0;let t=state;t=Math.imul(t^(t>>>15),t|1);t^=t+Math.imul(t^(t>>>7),t|61);return(t^(t>>>14))>>>0;};
    return Array.from({length:count},()=> '0x'+Array.from({length:5},()=>next().toString(16).padStart(8,'0')).join(''));
  }
  function events(address){
    const s=build(address),tempo=66+3*(s.bytes[18]%7),beat=60/tempo,scale=[0,2,3,5,7,9,10,12],notes=[];
    for(const row of s.trace.rows)for(let voice=0;voice<8;voice++){
      const mask=row.masks[voice];if(!mask)continue;
      const pitches=Array.from({length:8},(_,i)=>i).filter(i=>mask&(1<<(7-i))),pitch=pitches[Math.floor(pitches.length/2)],r=s.rests[row.measure*8+voice];
      const start=row.y,end=row.y+row.h,segments=r.h?[[start,Math.min(end,r.y)],[Math.max(start,r.y+r.h),end]]:[[start,end]];
      for(const [a,b]of segments)if(b>a)notes.push({time:a/300*16*beat,duration:(b-a)/300*16*beat*.88,midi:43+scale[(pitch+voice)%8]+(voice%2)*12,velocity:.13+.015*pitches.length,voice});
    }
    notes.sort((a,b)=>a.time-b.time||a.voice-b.voice);return{tempo,duration:16*beat+.3,notes};
  }
  function describe(address,treatment='canonical'){
    const s=build(address),p=palette(s.address,treatment);
    return{address:s.address,coverage:s.coverage,activity:s.activity,restAlignment:s.alignment,anchor:s.anchor,accent:p.accent&&s.rects.some(r=>r.accent)?p.accent:null,label:'A shared score',markWidth:WIDTH,markPitch:4,phrase:'A B A B A',restCount:s.rests.filter(r=>r.h).length,byteLength:render(s.address,treatment).length};
  }
  return Object.freeze({version:VERSION,normalizeAddress,structure,geometry,render,raster,recoverSVG,events,describe,corpus,palette});
});

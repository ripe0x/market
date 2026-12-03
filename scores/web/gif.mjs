import {indexedFrame,palettes} from './score.mjs';
// Standard GIF LZW with a bounded 12-bit dictionary. One frame at a time.
function compress(pix){
 const dict=new Uint16Array(4096*4),out=[];let next=6,bits=3,acc=0,nb=0;
 const code=n=>{acc|=n<<nb;nb+=bits;while(nb>=8){out.push(acc&255);acc>>>=8;nb-=8;}};
 code(4);let prefix=pix[0];
 for(let i=1;i<pix.length;i++){const v=pix[i],key=prefix*4+v,hit=dict[key];if(hit){prefix=hit;continue;}code(prefix);
  if(next<4096){if(next===(1<<bits)&&bits<12)bits++;dict[key]=next++;}
  else{code(4);dict.fill(0);next=6;bits=3;}prefix=v;
 }
 code(prefix);if(next===(1<<bits)&&bits<12)bits++;code(5);if(nb)out.push(acc&255);return Uint8Array.from(out);
}
function* gifFrames(addresses,{width=1600,durationMs=200,treatment='neutral'}={}){
 if(!Number.isInteger(width)||width<50||width>2400||width%5||!Number.isInteger(durationMs)||durationMs<10||durationMs>10000||durationMs%10||!addresses.length||addresses.length>1000||!palettes[treatment])throw Error('Invalid GIF settings');
 const height=width*7/5,parts=[],bytes=(...v)=>parts.push(Uint8Array.from(v)),word=n=>[n&255,n>>8&255],ascii=s=>Array.from(s,c=>c.charCodeAt(0));
 bytes(...ascii('GIF89a'),...word(width),...word(height),0xf1,0,0);
 for(let color of [...palettes[treatment],palettes[treatment][0]])bytes(...[1,3,5].map(i=>parseInt(color.slice(i,i+2),16)));
 bytes(0x21,0xff,11,...ascii('NETSCAPE2.0'),3,1,0,0,0);
 let done=0;for(let address of addresses){let compressed=compress(indexedFrame(address,width));
 bytes(0x21,0xf9,4,4,...word(durationMs/10),0,0,0x2c,0,0,0,0,...word(width),...word(height),0,2);
 for(let i=0;i<compressed.length;i+=255){let block=compressed.subarray(i,i+255);bytes(block.length);parts.push(block);}bytes(0);yield ++done;
 }bytes(0x3b);let size=parts.reduce((a,p)=>a+p.length,0),out=new Uint8Array(size),pos=0;for(let p of parts){out.set(p,pos);pos+=p.length;}return out;
}
export function makeGif(addresses,options){let it=gifFrames(addresses,options),r;do{r=it.next();}while(!r.done);return r.value;}
// Yields to the page between frames; `signal` (an AbortSignal) cancels between frames.
export async function makeGifAsync(addresses,options,onProgress=()=>{},signal){let it=gifFrames(addresses,options),r;while(!(r=it.next()).done){if(signal?.aborted)throw new DOMException('GIF export canceled','AbortError');onProgress(r.value,addresses.length);await new Promise(resolve=>setTimeout(resolve,0));}return r.value;}

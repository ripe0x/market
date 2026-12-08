"""Reprise neutral: shared motifs, returning intervals and gray punctuation.
The action address is the only identity input. This is the Python visual reference.
"""
import random,hashlib,math,json,argparse
from pathlib import Path
from geometry import partition, runs, W, H
from palette import PALETTES
ROOT=Path(__file__).parent

def generate(address, tone='gray', revision='reprise', develop=True, punctuation=True):
    if tone not in PALETTES:
        raise ValueError('tone must be gray, bw or wb')
    ink, accent, paper = PALETTES[tone]
    a=bytes.fromhex(address.removeprefix('0x'))
    if len(a)!=20:raise ValueError('20-byte address required')
    rng=random.Random(int.from_bytes(hashlib.sha256(a+b'phrase-block-04').digest(),'big'))
    weight=rng.betavariate(2.4,2.1)
    n=rng.choice([5,5,6,6,6,7,8]);
    widths=partition(W,[rng.choice([2,3,4,4,5,6,8]) for i in range(n)],9)
    # A variable repeating meter, with deliberate larger and shorter beats.
    count=rng.choice([5,6,6,7,7,8]); pulse=rng.choice([[3,3],[2,3],[3,4],[2,2,3],[2,3,4],[3,3,5],[2,4]])
    heights=partition(H,[pulse[i%len(pulse)]*(rng.choice([1,1,1,1.4,.75]) if i==0 or i==count-2 else 1) for i in range(count)],6)
    # Construct three related motif words (different arrangements of the same stroke/interval grammar).
    # A pulse contains one wide unit with a cluster of much smaller subdivisions.
    motifs=[]
    pbase=rng.choice([3,4,4,5,5,6]);
    for k in range(3):
        p=max(2,pbase+rng.choice([-1,0,0,1])); broad=rng.randrange(p)
        if revision in ('final','reprise'):
            p=max(2,p+[-2,0,2][k]); broad=broad%p
        units=[rng.choice([1,1,1,2]) for i in range(p)];units[broad]=rng.choice([4,5,6,7]) if revision not in ('final','reprise') else rng.choice([6,7,8,10]);
        broad_polarity=rng.choice([0,1]); alignment=rng.choice([0,0,1]);
        motifs.append((units,broad,broad_polarity,alignment))
    # A horizontal arrangement repeated with transposition. Weight classes are only
    # scalar duty levels; every score has the same rendering and transformation rules.
    values=list(range(-3,4)); weights=[.035+.15*(1-weight)**3,.08+.11*(1-weight),.10+.09*(1-weight),.30,.23,.12+.15*weight,.04+.05*weight**2]
    if weight<.17:weights=[.12,.24,.28,.20,.11,.04,.01]
    if weight>.87:weights=[.01,.02,.07,.17,.26,.32,.15]
    words=[]
    perm=list(range(3));rng.shuffle(perm)
    period=rng.choice([3,3,4])
    phrase=[(perm[i%3],rng.choices(values,weights=weights,k=1)[0],rng.randrange(2),rng.choice([-1,0,0,0,1])) for i in range(period)]
    if all(abs(q[1])>=2 for q in phrase):
        v=phrase[1];phrase[1]=(v[0],0,v[2],v[3])
    for i,w in enumerate(widths):
        m,v,flip,offset=phrase[i%period]
        # Related phrase comes back at different scale, with slight tonal development.
        if i>=period and rng.random()<.5:v=max(-3,min(3,v+rng.choice([-1,1])))
        words.append((w,m,v,flip,offset))
    # Create B by moving most of the phrase, leaving one or two common anchor words.
    # Reordering widths changes the column boundaries, unlike recoloring fixed columns.
    start=rng.choice([0,0,0,1]);end=n-rng.choice([0,0,0,1]);end=max(start+3,min(n,end))
    if revision=='reprise' and start==0 and end==n and a[11]%4!=0:
        if a[12]&1:start=1
        else:end=n-1
    span=end-start; shift=rng.choice([1,1,2,span-1])%span or 1
    direction=rng.choice([-1,1]);shift=(direction*shift)%span
    B=words[:];sub=words[start:end];B[start:end]=sub[shift:]+sub[:shift]
    # Voice-level contrast occurs over whole passages, and travels with the motif.
    change=rng.randrange(n); change_span=rng.choice([1,2,2,3]); change_end=min(n,change+change_span)
    delta=rng.choice([-2,-1,1,2]);
    for i in range(change,change_end):
        w,m,v,f,o=B[i];B[i]=(w,m,max(-3,min(3,v+delta)),f,o)
    # A second answer returns the theme with the strong transition slightly displaced.
    C=B[:]; cstart=max(0,min(n-2,change+direction));
    for i in range(cstart,min(n,cstart+change_span)):
        w,m,v,f,o=C[i]; C[i]=(w,m,max(-3,min(3,v-delta if revision=='balanced' else v+delta//2)),1-f if rng.random()<.45 else f,o)
    # A sustained phrase survives across occasional row changes. A/B/C recurrence forms
    # the piece. Short sub-beats reuse the same x partitions and transform one phrase.
    sequences=[[0,1,0,1,0,2,0,1],[0,1,2,0,1,2,0,1],[0,1,1,0,2,0,1,0],[0,1,0,2,1,0,2,0],[0,0,1,2,1,0,1,0]]
    seq=rng.choice(sequences)[:count];
    if count>=6 and rng.random()<.7:seq[-1]=0
    field=[]; specs=[]; y=0
    def motif(word, shade=0, inverse=False):
        w,m,v,f,o=word; units,broad,pola,align=motifs[m]
        v=max(-3,min(3,v+shade));
        # Same pulse rendering at all weights. Extremes consolidate or open the field.
        # Keep one incision/stem for most extreme words; only the occasional truly solid area.
        if v==3:
            out=[1]*w
            if (m+f+o)%3!=0:out[max(1,w//3):max(1,w//3)+1]=[0]
            return out if not inverse else [1-x for x in out]
        if v==-3:
            out=[0]*w
            if (m+f+o)%3!=0:out[max(1,w//3):max(1,w//3)+1]=[1]
            return out if not inverse else [1-x for x in out]
        ps=units[:];
        # Use high/low density by altering width fractions, with large contrast between
        # the broad pulse and the finer pulse train. Deliberately retain clean edges.
        while len(ps)*2>w:
            ii=min((i for i in range(len(ps)) if i!=ps.index(max(ps))),key=lambda i:ps[i]);ps.pop(ii)
        bi=ps.index(max(ps)); parts=partition(w,ps,2)
        duty={-2:.18,-1:.35,0:.50,1:.68,2:.84}[v];out=[]
        for i,k in enumerate(parts):
            if i==bi:
                # The broad interval may be ink or paper; local level can reverse it.
                dom=1 if v>=1 else 0 if v<=-1 else pola
                amount=max(1,min(k,round(k*(.83 if abs(v)<2 else .96))))
                ink_n=amount if dom else k-amount
                if abs(v)==2 and (m+f)%3==0: ink_n=k if v>0 else 0
                if revision in ('final','reprise') and abs(v)>=1 and m==0 and k>=4 and (f+align)%2==0: ink_n=k if v>0 else 0
            else:
                # Fine subdivisions: variable widths but not random per-row noise.
                ink_n=max(1,min(k-1,round(k*duty+(.45 if i%3==0 else -.2))))
                if abs(v)==2 and k>=3 and (i+m)%4==0: ink_n=k if v>0 else 0
                if revision in ('final','reprise') and abs(v)>=2 and m==0 and i%2==0: ink_n=k if v>0 else 0
            part=[1]*ink_n+[0]*(k-ink_n)
            # invert alignment of alternating fine phrases without breaking the macro band
            if (i+align)%3==2 and revision in ('balanced','final','reprise'):part=part[::-1]
            out+=part
        if f:out=out[::-1]
        if o:out=out[o%w:]+out[:o%w]
        return out if not inverse else [1-x for x in out]
    for r,h in enumerate(heights):
        ws=[words,B,C][seq[r]][:];
        # A reprise changes one neighboring pair while retaining the recognizable theme.
        if revision=='reprise' and seq[r]==0 and r>0 and r!=count-1:
            i=change%n;j=(i+1)%n
            w,m,v,f,o=ws[i];u,mm,vv,ff,oo=ws[j];q=min(3,max(0,u-8))
            d=1 if (a[13]&1) else -1
            ws[i]=(w+q,m,max(-3,min(3,v+d)),f,o);ws[j]=(u-q,mm,vv,ff,oo)
        # Coarse development: a contiguous phrase widens/contracts from one band to another.
        # Transfers of metric remain bounded; other widths are untouched.
        if r>1 and seq[r]==2:
            i=change%n;j=(i+1)%n
            w,m,v,f,o=ws[i];u,mm,vv,ff,oo=ws[j];q=min(4,max(0,u-8));
            ws[i]=(w+q,m,v,f,o);ws[j]=(u-q,mm,vv,ff,oo)
        # Phrasing of polarity across the whole piece: rarely a middle band's foreground
        # and ground exchange. Only a couple of words reverse, preserving the main rhythm.
        def build(local=False):
            bits=[]
            for g,word in enumerate(ws):
                shade=0; inv=False
                if local and (change<=g<change_end):
                    shade=1 if word[2]<=0 else -1
                    inv=(g==change and (a[6]&3)==0)
                bits+=motif(word,shade,inv)
            return bits
        top=build(); bottom=build(True)
        # Some short subdivisions between full beats. Less frequent than the main rows.
        split=h if h<12 or (r+int(a[7]))%3!=0 else (h//2 if (a[8]&1) else 2*h//3)
        if revision=='balanced' and h>=14 and (r+int(a[7]))%3==1:split=h//2
        for j in range(h):field.append((top if j<split else bottom)[:])
        specs.append({'y':y,'h':h,'words':ws,'split':split,'phrase':seq[r]});y+=h
    from development import develop_field, punctuate
    field, development = develop_field(a, field, specs, motif, change, change_end, develop)
    field, accent_info = punctuate(a, field, punctuation)
    assert len(field)==H and all(len(row)==W for row in field)
    rs=runs(field);paths=['','','']
    for x,y,w,h,c in rs:paths[c-1]+=f'M{x} {y}h{w}v{h}h-{w}z'
    svg=f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 300 420" shape-rendering="crispEdges"><rect width="300" height="420" fill="{paper}"/><g transform="translate(30 48) scale(2 3)"><path fill="{ink}" d="{paths[0]}"/>'
    if paths[2]:svg+=f'<path fill="{accent}" d="{paths[2]}"/>'
    svg+='</g></svg>'
    coverage=sum(sum(x!=0 for x in row) for row in field)/(W*H)
    return svg,{'coverage':coverage,'weight':weight,'widths':widths,'heights':heights,'rows':specs,'motifs':motifs,'rects':len(rs),'sequence':seq,**development,'tone':tone,'ink':ink,'paper':paper,'accent_color':accent,'accent':accent_info,'version':'reprise-02.6-neutral'}

if __name__ == '__main__':
    parser = argparse.ArgumentParser(description='Generate a deterministic Reprise SVG.')
    parser.add_argument('address')
    parser.add_argument('--tone', choices=tuple(PALETTES), default='gray')
    parser.add_argument('--output', default='score.svg')
    parser.add_argument('--baseline', action='store_true')
    parser.add_argument('--no-punctuation', action='store_true')
    args = parser.parse_args()
    svg, info = generate(args.address, tone=args.tone, develop=not args.baseline, punctuation=not args.no_punctuation)
    Path(args.output).write_text(svg)
    print(json.dumps(info, indent=2))

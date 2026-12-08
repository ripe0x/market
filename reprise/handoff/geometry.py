"""Integer geometry shared by the frozen reference and the refinement."""
W,H=120,104
PAPER='#ededed'; INK='#3f3f3f'

def partition(total,weights,floor):
    rem=total-floor*len(weights); s=sum(weights)
    exact=[rem*x/s for x in weights]; a=[floor+int(x) for x in exact]
    for i in sorted(range(len(a)),key=lambda i:(-(exact[i]%1),i))[:total-sum(a)]:a[i]+=1
    return a

def runs(field):
    out=[]; active={}
    for y in range(H+1):
        spans=set(); x=0
        while y<H and x<W:
            c=field[y][x]
            if c==0:x+=1;continue
            k=x+1
            while k<W and field[y][k]==c:k+=1
            spans.add((x,k,c));x=k
        for k,start in list(active.items()):
            if k not in spans:
                x,e,c=k;out.append((x,start,e-x,y-start,c));del active[k]
        for k in spans:active.setdefault(k,y)
    return sorted(out,key=lambda r:(r[4],r[1],r[0],r[3],r[2]))


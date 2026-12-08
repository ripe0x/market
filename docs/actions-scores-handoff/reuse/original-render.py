"""Print the refined literal address score using duration as the tonal rule."""
from __future__ import annotations
import score

PALETTES = {
    'neutral': dict(paper='#dedede',long='#2b2b2b',short='#999999'),
    'bw': dict(paper='#ffffff',long='#000000',short='#000000'),
    'wb': dict(paper='#000000',long='#ffffff',short='#ffffff'),
}
SUSTAIN = 60
TRANSFORM = 'translate(30 48) scale(0.9375 1.04)'


def tonal_grid(rows):
    """Partition occupied cells by each complete vertical run's duration."""
    occupied = score.grid(rows)
    result = [[0]*64 for _ in range(300)]
    for x in range(64):
        y=0
        while y<300:
            if not occupied[y][x]:
                y+=1
                continue
            start=y
            while y<300 and occupied[y][x]:y+=1
            tone=2 if y-start>=SUSTAIN else 1
            for row in range(start,y):result[row][x]=tone
    return result


def layer_rows(grid,tone):
    out=[]
    for y,row in enumerate(grid):
        masks=[sum((1<<(7-j)) for j in range(8) if row[g*8+j]==tone) for g in range(8)]
        if out and masks==out[-1][2]:
            py,h,m=out[-1]
            out[-1]=(py,h+1,m)
        else:out.append((y,1,masks))
    return out


def path(rectangles):
    return ''.join(f'M{x} {y}h{w}v{h}h-{w}z' for x,y,w,h in rectangles)


def render_rows(rows,treatment='neutral'):
    p=PALETTES[treatment]
    if treatment!='neutral':
        ink=f'<path fill="{p["long"]}" d="{path(score.rectangles(rows))}"/>'
    else:
        tones=tonal_grid(rows)
        ink=''.join(f'<path fill="{p[name]}" d="{path(score.rectangles(layer_rows(tones,tone)))}"/>'
                    for tone,name in ((1,'short'),(2,'long')))
    return ('<svg xmlns="http://www.w3.org/2000/svg" width="300" height="420" viewBox="0 0 300 420">'
            f'<rect width="300" height="420" fill="{p["paper"]}"/>'
            f'<g transform="{TRANSFORM}">{ink}</g></svg>')


def render(address,treatment='neutral'):
    return render_rows(score.score(address),treatment)


if __name__=='__main__':
    import sys
    print(render(sys.argv[1],sys.argv[2] if len(sys.argv)>2 else 'neutral'))

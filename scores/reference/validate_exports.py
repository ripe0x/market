"""Recover addresses from the visible SVG paths, without SVG metadata."""
from pathlib import Path
import json
import re
import xml.etree.ElementTree as ET
import score
import render

ROOT=Path(__file__).resolve().parent
BOX=re.compile(r'M(\d+) (\d+)h(\d+)v(\d+)h-(\d+)z')

def recover(svg):
    tree=ET.fromstring(svg)
    assert tree.attrib['viewBox']=='0 0 300 420'
    assert next(e for e in tree.iter() if e.tag.endswith("}g")).attrib["transform"] == "translate(30 48) scale(0.9375 1.04)"
    assert all(e.tag.split('}')[-1] in ('svg','rect','g','path') for e in tree.iter())
    pixels=[[0]*64 for _ in range(300)]
    for e in tree.iter():
        if e.tag.split('}')[-1]!='path':continue
        d=e.attrib['d']
        boxes=list(BOX.finditer(d))
        assert ''.join(m.group(0) for m in boxes)==d
        for m in boxes:
            x,y,w,h,back=map(int,m.groups())
            assert w==back and x%4==0 and w%4==0 and w>0 and h>0
            assert 0<=x<x+w<=256 and 0<=y<y+h<=300
            for row in pixels[y:y+h]:
                assert not any(row[x//4:(x+w)//4]),'Ink paths overlap'
                row[x//4:(x+w)//4]=[1]*(w//4)
    return score.decode(pixels)


def main():
    corpus=json.loads((ROOT/'corpus.json').read_text())
    sizes={name:[] for name in render.PALETTES}
    for sample in corpus:
        address='0x'+score.addr(sample['address']).hex()
        for treatment in render.PALETTES:
            svg=render.render(address,treatment)
            assert svg==render.render(address,treatment)
            assert recover(svg)==address
            assert 'href=' not in svg and '<text' not in svg and '<script' not in svg
            sizes[treatment].append(len(svg.encode()))
    result={'addresses':len(corpus),'SVGsRecovered':len(corpus)*len(sizes),
            'visibleGeometryRecovery':'passed','inkPartition':'exact and disjoint',
            'svgBytes':{k:[min(v),max(v)] for k,v in sizes.items()},
            'coverage':[min(score.trace(s['address'])['coverage'] for s in corpus),
                        max(score.trace(s['address'])['coverage'] for s in corpus)],
            'rasterRecoveryTested':False,'solidityCompiled':False,
            'gasMeasured':False,'marketplaceVerified':False}
    (ROOT/'export-validation.json').write_text(json.dumps(result,indent=2)+'\n')
    print(json.dumps(result,indent=2))

if __name__=='__main__':main()

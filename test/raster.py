import sys, math
from PIL import Image, ImageDraw, ImageFont
S=6
def render(src, dst):
    img=Image.new('L',(128*S,64*S),0); d=ImageDraw.Draw(img)
    lvl=15; path=[]; cur=None; circles=[]
    font=ImageFont.load_default(size=7*S) if hasattr(ImageFont,'load_default') else None
    def col(): return int(lvl*17)
    for line in open(src):
        p=line.rstrip('\n').split('\t'); k=p[0]; a=[float(x) if x.replace('.','',1).replace('-','',1).isdigit() else x for x in p[1:]]
        if k=='clear': d.rectangle([0,0,128*S,64*S],fill=0)
        elif k=='level': lvl=int(a[0])
        elif k=='move': cur=(a[0],a[1]); path.append([cur])
        elif k=='line': path[-1].append((a[0],a[1])); cur=(a[0],a[1])
        elif k=='close': path[-1].append(path[-1][0])
        elif k=='circle':
            # cairo_arc joins the current point to the arc start with a line
            if cur is not None:
                if not path: path.append([cur])
                path[-1].append((a[0]+a[2],a[1]))
            circles.append((a[0],a[1],a[2])); cur=(a[0]+a[2],a[1])
        elif k=='rect':
            x,y,w,h=a[0],a[1],a[2],a[3]
            path.append([(x,y),(x+w,y),(x+w,y+h),(x,y+h),(x,y)]); cur=(x,y)
        elif k=='pixel': d.rectangle([a[0]*S,a[1]*S,a[0]*S+S-1,a[1]*S+S-1],fill=col())
        elif k in('stroke','fill'):
            for seg in path:
                pts=[(x*S,y*S) for x,y in seg]
                if k=='fill' and len(pts)>2: d.polygon(pts,fill=col())
                elif len(pts)>1: d.line(pts,fill=col(),width=S)
            for x,y,r in circles:
                bb=[(x-r)*S,(y-r)*S,(x+r)*S,(y+r)*S]
                d.ellipse(bb,fill=col()) if k=='fill' else d.ellipse(bb,outline=col(),width=S)
            path=[]; circles=[]; cur=None
        elif k in('text','text_center','text_right'):
            t=line.rstrip('\n').split('\t',1)[1] if len(p)>1 else ''
            x,y=cur; w=d.textlength(t,font=font)
            if k=='text_center': x=x-w/S/2
            if k=='text_right': x=x-w/S
            d.text((x*S,(y-6)*S),t,fill=col(),font=font)
            cur=(x+w/S,y)  # show_text leaves the pen at the end of the text
    img.save(dst)
for n in sys.argv[2:]:
    render(f'{sys.argv[1]}/{n}.txt', f'{sys.argv[1]}/{n}.png')

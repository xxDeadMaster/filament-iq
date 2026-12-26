import sys,os
from PIL import Image,ImageChops,ImageDraw
out=sys.argv[1];os.makedirs(out,exist_ok=True)
def op(p):
    a=Image.open(p).convert('RGBA');b=Image.new('RGB',a.size);b.paste(a,(0,0),a);return b,a.getbbox()
def do(name,pb,pw,lv):
    bb=None
    for i in lv:
        x=op(f'app/{pw}{i}.png')[1];bb=x if not bb else(min(bb[0],x[0]),min(bb[1],x[1]),max(bb[2],x[2]),max(bb[3],x[3]))
    h=bb[3]-bb[1]+8;w=round(h*.694);cx=(bb[0]+bb[2])//2;y=bb[1]-4;box=(cx-w//2,y,cx-w//2+w,y+h)
    print(name,bb,box)
    for i in lv:
        b=op(f'app/{pb}{i}.png')[0].crop(box);wh=op(f'app/{pw}{i}.png')[0].crop(box);d=ImageChops.subtract(wh,b)
        for part,im in(('base',b),('light',d)):
            im.resize((550,792),Image.LANCZOS).save(f'{out}/{name}-{part}-{i}.jpg',quality=88,optimize=True,subsampling=0)
            im.resize((192,276),Image.LANCZOS).save(f'{out}/{name}-{part}-{i}-small.jpg',quality=88,optimize=True,subsampling=0)
if __name__=='__main__':
    ex=lambda p:[i for i in range(11) if os.path.exists(f'app/{p}{i}.png')]
    do('spool','b','w',ex('w'))
    if ex('rw'):do('bottle','rb','rw',ex('rw'))

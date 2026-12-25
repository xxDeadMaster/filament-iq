import math,subprocess
from PIL import Image,ImageDraw,ImageFont
D='''<defs>
<linearGradient id="bg" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#1D2650"/><stop offset="1" stop-color="#090D1C"/></linearGradient>
<linearGradient id="vc" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#A66BFF"/><stop offset="1" stop-color="#22D3EE"/></linearGradient>
<linearGradient id="vcu" gradientUnits="userSpaceOnUse" x1="200" y1="200" x2="840" y2="860"><stop offset="0" stop-color="#A66BFF"/><stop offset="1" stop-color="#22D3EE"/></linearGradient>
<linearGradient id="bright" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#8B3DFF"/><stop offset=".55" stop-color="#4F5BF5"/><stop offset="1" stop-color="#0FB5D6"/></linearGradient>
<linearGradient id="warm" gradientUnits="userSpaceOnUse" x1="512" y1="150" x2="512" y2="880"><stop offset="0" stop-color="#FFC24B"/><stop offset=".55" stop-color="#FF7A3D"/><stop offset="1" stop-color="#F0386B"/></linearGradient>
<linearGradient id="metal" x1="0" y1="0" x2="1" y2="0"><stop offset="0" stop-color="#C9D2E8"/><stop offset=".5" stop-color="#FFFFFF"/><stop offset="1" stop-color="#A9B4D0"/></linearGradient>
</defs>'''
def svg(bg,body): return f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024" width="1024" height="1024">{D}<rect width="1024" height="1024" fill="url(#{bg})"/>{body}</svg>'
L={}
# 1 a spool seen from the front that reads as a Q, with loose filament as its tail
b='<circle cx="492" cy="492" r="292" fill="none" stroke="url(#vcu)" stroke-width="84"/>'
for r,o in((206,.9),(158,.6)): b+=f'<circle cx="492" cy="492" r="{r}" fill="none" stroke="url(#vcu)" stroke-width="24" opacity="{o}"/>'
b+='<circle cx="492" cy="492" r="74" fill="#fff"/><path d="M596 596 L776 776 Q812 812 862 812" fill="none" stroke="#0D1226" stroke-width="132" stroke-linecap="round"/><path d="M596 596 L776 776 Q812 812 862 812" fill="none" stroke="#fff" stroke-width="76" stroke-linecap="round"/>'
L['1-spool-q']=svg('bg',b)
# 2 a cube printed in layers
cx=512;w=300;h=w*0.577;top=356;H=372;n=6;gap=16
band=(H-gap*n)/n
b=f'<path d="M{cx} {top-h} L{cx+w} {top} L{cx} {top+h} L{cx-w} {top} Z" fill="#fff" stroke="#fff" stroke-width="22" stroke-linejoin="round"/>'
def mix(a,c,t): return '#%02x%02x%02x'%tuple(round(a[i]+(c[i]-a[i])*t) for i in range(3))
for i in range(n):
  y=top+gap+i*(band+gap)+10;t=i/(n-1)
  b+=f'<path d="M{cx-w} {y} L{cx-7} {y+h-4} V{y+h-4+band} L{cx-w} {y+band} Z" fill="{mix((176,122,255),(94,60,230),t)}" stroke="{mix((176,122,255),(94,60,230),t)}" stroke-width="8" stroke-linejoin="round"/>'
  b+=f'<path d="M{cx+w} {y} L{cx+7} {y+h-4} V{y+h-4+band} L{cx+w} {y+band} Z" fill="{mix((80,232,250),(14,140,190),t)}" stroke="{mix((80,232,250),(14,140,190),t)}" stroke-width="8" stroke-linejoin="round"/>'
L['2-layer-cube']=svg('bg',b)
# 3 a nozzle printing a rising chart
b=''
for x,hh in((196,84),(404,252),(612,420)):
  rows=round(hh/84)
  for i in range(rows):
    y=834-(i+1)*82
    b+=f'<rect x="{x}" y="{y}" width="176" height="64" rx="32" fill="url(#vcu)"/>'
nx=700
b+=f'<g transform="translate({nx} 0)"><rect x="-98" y="112" width="196" height="150" rx="26" fill="url(#metal)"/><path d="M-98 236 H98 L36 338 Q30 350 18 350 H-18 Q-30 350 -36 338 Z" fill="url(#metal)"/><rect x="-98" y="190" width="196" height="16" fill="#8D99B8" opacity=".55"/><path d="M0 352 V404" stroke="#FFB23E" stroke-width="30" stroke-linecap="round"/></g>'
b+='<rect x="150" y="852" width="724" height="26" rx="13" fill="#fff" opacity=".9"/>'
L['3-rising-print']=svg('bg',b)
# 4 IQ drawn with one thick line of filament on a bright background
b='<g fill="none" stroke-linecap="round" stroke="#fff"><path d="M252 316 V708" stroke-width="104"/><circle cx="592" cy="512" r="196" stroke-width="104"/><path d="M650 616 L796 762" stroke="url(#bright)" stroke-width="164" opacity="0"/><path d="M712 684 L800 772" stroke-width="104"/></g>'
L['4-iq-letters']=svg('bright',b)
# 5 a drop for resin, built from layers for filament
b='<clipPath id="d"><path d="M512 138 C602 282 768 430 768 610 A256 256 0 0 1 256 610 C256 430 422 282 512 138 Z"/></clipPath><g clip-path="url(#d)">'
y=120
b+='<rect x="200" y="120" width="624" height="176" fill="url(#warm)"/>';y=316
while y<900:
  b+=f'<rect x="200" y="{y}" width="624" height="92" fill="url(#warm)"/>';y+=112
b+='<rect x="200" y="764" width="624" height="110" fill="url(#warm)"/></g><path d="M352 630 A162 162 0 0 0 448 762" fill="none" stroke="#fff" stroke-width="40" stroke-linecap="round" opacity=".95"/>'
L['5-layered-drop']=svg('bg',b)
for k,v in L.items():
  open(k+'.svg','w').write(v);subprocess.run(['rsvg-convert','-w','1024',k+'.svg','-o',k+'.png'],check=True)
names=['1  Spool Q','2  Layer Cube','3  Rising Print','4  IQ Letters','5  Layered Drop']
def squircle(im,s):
  S=s*4;m=Image.new('L',(S,S));ImageDraw.Draw(m).rounded_rectangle((0,0,S-1,S-1),radius=S*.225,fill=255)
  im=im.convert('RGB').resize((s,s),Image.LANCZOS);im.putalpha(m.resize((s,s),Image.LANCZOS));return im
import glob
F=lambda s:ImageFont.truetype([f for f in glob.glob('/usr/share/fonts/**/*Bold.ttf',recursive=True) if 'Sans' in f and 'Mono' not in f][0],s)
W=Image.new('RGB',(5*380+60,640),'#EEF1F7');d=ImageDraw.Draw(W)
for i,(k,n) in enumerate(zip(L,names)):
  im=Image.open(k+'.png');x=60+i*380
  a=squircle(im,320);W.paste(a,(x,50),a)
  d.text((x+160,408),n,font=F(30),fill='#1B2340',anchor='mm')
  a=squircle(im,120);W.paste(a,(x+40,460),a);a=squircle(im,58);W.paste(a,(x+200,491),a)
W.save('sheet.png')

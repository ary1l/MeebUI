import sys, glob
from PIL import Image, ImageDraw, ImageFont
F='/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf'
if sys.argv[1]=='metrics':
    f=ImageFont.truetype(F,1000)
    with open(sys.argv[2],'w') as h:
        h.write('return {'+','.join(f'[{c}]={f.getlength(chr(c))/1000*0.86:.4f}' for c in range(32,127))+'}')
    sys.exit()
def col(c):
    c=int(float(c)); return (c&255,c>>8&255,c>>16&255,c>>24&255)
fonts={}
def font(px):
    px=int(px)
    return fonts.setdefault(px, ImageFont.truetype(F, max(6,round(px*0.86))))
import os
BG=os.environ.get('BG'); BG=Image.open(BG).convert('RGBA').crop((330,380,860,630)).resize((1417,990),Image.BICUBIC) if BG else None
def render(src,dst,crop=None,zoom=2,W=1417,H=990):
    im=BG.copy() if BG else Image.new('RGBA',(W,H),(88,72,190,255)); d=ImageDraw.Draw(im)
    clip=None
    for l in open(src):
        p=l.rstrip('\n').split('\t'); k=p[0]
        if k=='B':
            x1,y1,x2,y2=map(float,p[1:5]); c={'mob':(70,30,50,255),'pc':(30,28,60,255)}.get(p[5],(40,70,60,255))
            d.ellipse((x1,y1,x2,y1+(y2-y1)*.35),fill=c); d.rectangle((x1+(x2-x1)*.15,y1+(y2-y1)*.25,x2-(x2-x1)*.15,y2),fill=c); continue
        lay=Image.new('RGBA',(W,H),(0,0,0,0)) if k in('RF','T','R','I') else None
        if k=='PC': clip=tuple(map(float,p[1:5]))
        elif k=='QC': clip=None
        elif k=='RF':
            x1,y1,x2,y2=map(float,p[1:5])
            if clip: x1,y1,x2,y2=max(x1,clip[0]),max(y1,clip[1]),min(x2,clip[2]),min(y2,clip[3])
            if x2<=x1 or y2<=y1: continue
            box=(int(x1)-1,int(y1)-1,int(x2)+2,int(y2)+2); t=Image.new('RGBA',(box[2]-box[0],box[3]-box[1]),(0,0,0,0))
            ImageDraw.Draw(t).rounded_rectangle((x1-box[0],y1-box[1],x2-box[0]-1,y2-box[1]-1),radius=0 if clip else float(p[6]),fill=col(p[5])); im.alpha_composite(t,(max(0,box[0]),max(0,box[1])))
        elif k=='T':
            x,y=float(p[1]),float(p[2]); f=font(float(p[4])); w=int(f.getlength(p[5]))+4; h=int(float(p[4])*1.5)
            if x<0 or y<0 or x>W or y>H: continue
            t=Image.new('RGBA',(max(1,w),h),(0,0,0,0)); ImageDraw.Draw(t).text((0,0),p[5],font=f,fill=col(p[3])); im.alpha_composite(t,(int(x),int(y)))
        elif k=='R':
            x1,y1,x2,y2=map(float,p[1:5]); w=int(float(p[7])) if len(p)>7 else 1; t=Image.new('RGBA',(W,H),(0,0,0,0)); ImageDraw.Draw(t).rounded_rectangle((x1,y1,x2-1,y2-1),radius=float(p[6]),outline=col(p[5]),width=w); im.alpha_composite(t)
        elif k=='TR': v=list(map(float,p[1:7])); d.polygon([(v[0],v[1]),(v[2],v[3]),(v[4],v[5])],fill=col(p[7]))
        elif k=='P': v=list(map(float,p[2:])); d.polygon(list(zip(v[::2],v[1::2])),fill=col(p[1]))
        elif k=='C': x,y,r=map(float,p[1:4]); d.ellipse((x-r,y-r,x+r,y+r),fill=col(p[4]))
        elif k=='I':
            x1,y1,x2,y2=map(float,p[1:5]); i=int(float(p[5]))
            if i>100000:
                import struct,os; b=open(os.path.join(os.path.dirname(src),'tex%d.raw'%i),'rb').read(); tw,th=struct.unpack('<ii',b[:8]); t=Image.frombytes('RGBA',(tw,th),b[8:],'raw','BGRA'); im.alpha_composite(t,(int(x1),int(y1))); continue
            t=sts(i).resize((max(1,int(x2)-int(x1)),max(1,int(y2)-int(y1))),Image.BILINEAR); im.alpha_composite(t,(max(0,int(x1)),max(0,int(y1))))
    if crop: im=im.crop(crop)
    im=im.resize((im.width*zoom,im.height*zoom),Image.LANCZOS).convert('RGB'); return im
import struct
STS=open('/home/claude/ref/XiView/Backup/119/57.DAT','rb').read()
def sts(n):
    n=n%1000 if 1000<=n<20000 else n
    r=STS[n*0x1800:(n+1)*0x1800]; w=0x295+40
    m=Image.frombytes('RGBA',(32,32),r[w:w+4096],'raw','BGRA').transpose(1); a=m.split()[3].point(lambda v:min(255,v*2)); m.putalpha(a); return m
outs=sys.argv[2:-1]; crop=tuple(map(int,sys.argv[1].split(','))); ims=[render(o,None,crop) for o in outs]
from math import ceil
n=len(ims); c=min(n,3); w,h=ims[0].size
sheet=Image.new('RGB',(c*w+(c-1)*6,ceil(n/c)*(h+6)),(255,255,255))
for i,m in enumerate(ims): sheet.paste(m,((i%c)*(w+6),(i//c)*(h+6)))
sheet.save(sys.argv[-1])

import numpy as np, math,subprocess as sp,sys
from PIL import Image,ImageDraw,ImageFont,ImageFilter,ImageOps
from functools import lru_cache
from concurrent.futures import ProcessPoolExecutor
W,H=1920,1080
red='#bd4631';ink='#311e1b';paper='#fff5df'
def smooth(x):
 x=max(0,min(x,1));return x*x*(3-2*x)
@lru_cache(None)
def font(n,f):
 return ImageFont.truetype('C:/Windows/Fonts/'+['msyh.ttc','msyhbd.ttc','georgiai.ttf','georgia.ttf','simsun.ttc'][f],n)
@lru_cache(None)
def bg(dark):
 y,x=np.mgrid[:270,:480];g=np.exp(-((x-380)**2+(y-115)**2)/22000)
 b=np.array([42,21,29] if dark else [251,246,233])+g[:,:,None]*([135,25,10] if dark else [3,-79,-99])
 b=Image.fromarray(b.astype('uint8')).resize((W,H))
 return Image.fromarray(np.clip(np.array(b).astype('int16')+np.random.default_rng(6).integers(-3,4,(H,W,1),dtype='int16'),0,255).astype('uint8'))
@lru_cache(None)
def disc():
 y,x=np.mgrid[-460:460,-460:460];r=np.hypot(x,y);q=np.arctan2(y,x)
 b=18+7*np.sin(r*1.7)+4*np.cos(r*.3)+56*np.cos(q+.5)**18+24*np.cos(q-1)**24
 b=Image.fromarray(np.stack([b+5,b+3,b+4],2).astype('uint8')).convert('RGBA')
 b.putalpha(Image.fromarray(np.uint8(r<459)*255))
 d=ImageDraw.Draw(b)
 for z in [186,197,253,329,398,451]:d.ellipse((460-z,460-z,460+z,460+z),outline='#161317',width=3)
 d.ellipse((290,290,630,630),fill=red)
 for z in range(80,161,9):d.ellipse((460-z,460-z,460+z,460+z),outline='#df7454',width=2)
 d.text((460,409),'Celeste',font=font(37,2),anchor='mm',fill=paper)
 d.ellipse((446,446,474,474),fill=paper)
 return b
@lru_cache(None)
def pic(s):return Image.open(s+'.png').convert('RGB')
@lru_cache(16)
def shadow(w,h):
 m=Image.new('L',(w+180,h+180));ImageDraw.Draw(m).rounded_rectangle((90,90,w+90,h+90),35,83)
 return m.filter(ImageFilter.GaussianBlur(35))
def frame(j):
 i,j=divmod(j,192);t=j/30;u=t/6.4;e=smooth(t/1.18);dark=i in (3,5);fg=paper if dark else ink;ac='#ffad88' if dark else red
 b=bg(dark).copy();d=ImageDraw.Draw(b)
 def txt(x,y,s,n,f=0,c=None,a='lm'):
  d.text((round(x),round(y)),s,font=font(n,f),fill=c or fg,anchor=a)
 def card(im,x,y,w,r=30):
  w=round(w);h=round(w*im.height/im.width);x=round(x);y=round(y)
  b.paste('#341215',(x-90,y-65,x+w+90,y+h+115),shadow(w,h))
  m=Image.new('L',(w,h));ImageDraw.Draw(m).rounded_rectangle((0,0,w-1,h-1),r,255)
  b.paste(im.resize((w,h),2),(x,y),m)
  return x,y,w/1280
 if i in [0,6]:
  a=disc().rotate(-t*22,resample=2).resize((840,840),2)
  x=round(1110+340*(1-e)-60*u)
  b.paste(a,(x,120),a)
  if i==0:
   card(ImageOps.fit(pic('art'),(166,166)),x-198,316+100*(1-e),456,6)
   txt(118,341,'有多久，',80,4)
   txt(113,470,'没从头听完',105,1)
   txt(113,610,'一张专辑了？',105,1,red)
   txt(121,777,'A record, from start to finish.',41,2)
  else:
   logo=Image.open('../../CelesteMusicPlayer/Assets/AppIcon.png').convert('RGBA').resize((112,112))
   b.paste(logo,(121,279),logo)
   txt(111,490,'Celeste',151,3);txt(630,521,'Music Player',53,2,red)
   txt(122,667,'今晚，听完这张专辑吧。',62,1)
   txt(125,789,'Windows   /   本地 HiFi 音乐播放器',32)
 else:
  name,en,h1,h2,sub=[('home','Library','几千首歌','一眼看见','艺术家   /   专辑   /   单曲'),('albums','Artwork','记得那片','晚霞吗？','沿着封面，找回旋律'),('album','Tracklist','从第一首','到最后','一张专辑，一段完整的时间'),('dsp','Equalizer','让鼓声','再厚一点','参数均衡器   /   低频调节'),('play','Now playing','让色彩','漫过屏幕','封面取色   /   沉浸播放')][i-1]
  off=round(96*(1-smooth((t-.12)/.83)))
  txt(96,305+off,en,54,2,ac)
  txt(92,448+off,h1,90,1);txt(92,565+off,h2,90,1)
  d.line((99,684+off,99+int(e*124),684+off),ac,5)
  txt(97,756+off,sub,31)
  w=1250+u*85;x=592+240*(1-e)-u*40;y=532-w*9/32
  x,y,k=card(pic(name),x,y,w)
  if i==2:
   p=smooth((t-1.5)/1.1);z=round(179+295*p)
   card(ImageOps.fit(pic('art'),(168,168)),x+681*k-(z-179)/2,y+227*k-(z-179)/2,z,15)
  if i==4 and t>1.15:
   for l in range(3):
    r=round((31+6*math.sin(7.854*t+l))*smooth((t-1.15-l*.25)/.45))
    cx=x+k*(200+l*56);cy=y+602*k
    if r:d.ellipse((cx-r,cy-r,cx+r,cy+r),outline=ac,width=4)
 txt(99,79,'Celeste',43,2);txt(256,84,'M U S I C   P L A Y E R',20,1)
 txt(1815,80,'0%d   /   07'%(i+1),28,3,fg,'rm')
 for l in range(43):
  h=(6+22*(.5+.5*math.sin(l*.48+t*3))**2)*(.6+.4*math.sin(l*7+t*7.854))
  d.rounded_rectangle((99+l*9,992-h,103+l*9,996+h),2,ac)
 d.line((535,994,1815,994), '#ac8c80',2);d.line((535,994,535+1280*(i+u)/7,994),ac,5)
 if (i and t<.42) or (i<6 and t>5.98):
  p=smooth((t if t<1 else t-5.98)/.42)
  d.rectangle((0 if t>1 else int(W*p),0,int(W*p) if t>1 else W,H),red)
 if i==0 and t<.6:b=Image.blend(bg(False),b,smooth(t/.6))
 if i==6 and t>5.65:b=Image.blend(b,Image.new('RGB',b.size,ink),smooth((t-5.65)/.72))
 return b
def save(j):
 frame(j).save('f%04d.jpg'%j,quality=95,subsampling=0)
if __name__=='__main__':
 if 'render' in sys.argv:
  with ProcessPoolExecutor(7) as pool:list(pool.map(save,range(1344),chunksize=12))
 else:
  b=Image.new('RGB',(1000,1128))
  for i in range(7):b.paste(frame(i*192+105).resize((500,281)),(500*(i%2),282*(i//2)))
  b.save('preview.jpg',quality=93)


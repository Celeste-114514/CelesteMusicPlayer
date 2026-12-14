import sys,subprocess as sp,math,numpy as np
sys.path.insert(0,'..')
from film import font,smooth,lru_cache,Image,ImageDraw,ImageFilter
from concurrent.futures import ProcessPoolExecutor
W,H=1920,1080;ice='#c4d7ff';white='#f6f6ff';mint='#96f0d8'
@lru_cache(None)
def back():
 y,x=np.mgrid[:270,:480]
 g=np.exp(-((x-100)**2+(y-49)**2)/16000)
 h=np.exp(-((x-428)**2+(y-244)**2)/11000)
 return Image.fromarray(np.uint8([10,14,27]+g[:,:,None]*[35,48,91]+h[:,:,None]*[42,29,76])).resize((W,H))
@lru_cache(None)
def pic(s):return Image.open(s+'.png').convert('RGB')
@lru_cache(None)
def logo(n):return Image.open('../Logo.png').convert('RGBA').resize((n,n),1)
cuts=[0,5,12,19,25,31.5,40,46,53,60,66,73.7,82]
data=[(),('本地曲库','按艺术家、专辑或单曲浏览','library'),('搜索与筛选','输入 Love，筛选单曲','found'),('文件夹播放','选中本地 FLAC 文件，直接播放','ready'),('播放实录','Afterglow   /   Celeste     •     FLAC  16 bit  /  48 kHz','live'),('沉浸播放','封面取色与动态波形','live'),('参数均衡器','戴上耳机，留意鼓点和低音的变化','flat'),('A    平坦','同一乐段    /    相同播放音量','ab'),('B    低音增强','同一乐段    /    相同播放音量','ab'),('耳机校正','按品牌和型号查找 OPRA 与 AutoEQ 曲线','phones'),('标签编辑','标题、艺术家、专辑，集中整理','tagged')]
def frame(j):
 t=j/20;i=next(k for k in range(12) if t<cuts[k+1]);dt=t-cuts[i];left=cuts[i+1]-t
 b=back().copy();d=ImageDraw.Draw(b)
 def txt(x,y,s,n,f=0,c=white,a='lm'):d.text((round(x),round(y)),s,font=font(n,f),anchor=a,fill=c)
 def icon(x,y,n):
  im=logo(n);b.paste(im,(round(x),round(y)),im)
 if i in (0,11):
  cx=1380;cy=526
  for k in range(7):
   r=252+56*k+15*math.sin(t*1.5-k*.56)
   d.ellipse((cx-r,cy-r,cx+r,cy+r),outline=('#738bcc','#343f66')[k%2],width=2)
   a=t*.27+k*2.35;x=cx+math.cos(a)*r;y=cy+math.sin(a)*r
   d.ellipse((x-6,y-6,x+6,y+6),fill=ice)
  n=round(295+94*smooth(dt/1.25));icon(cx-n/2,cy-n/2,n)
  txt(133,246,'W I N D O W S     /     H i F i',30,1,ice)
  txt(116,411,'Celeste',164,3)
  txt(129,559,'Music Player',86,2,ice)
  txt(132,746,'从本地曲库，到耳机里的声音' if i==0 else '听听你自己的收藏。',53,1)
  for k in range(60):
   x=135+k*11;h=4+28*(.5+.5*math.sin(k*.43+t*4))**2*(.55+.45*math.cos(k*2+t*6))
   d.rounded_rectangle((x,878-h,x+5,878+h),2,mint)
 else:
  title,sub,s=data[i]
  if i==2:s='search' if dt<.82 else ('found' if dt<3.6 else 'filtered')
  if i==9 and dt>2.4:s='models'
  if i==10 and dt<1.6:s='tagged'
  if i==6 and dt>2.7:s='boost'
  live=s in ('ab','live')
  if live:
   idx=j-500 if s=='live' else round((dt+(3.627 if i==7 else 16.520375))*20)
   im=Image.open(f'{s}/{idx:04}.jpg')
  else:im=pic(s)
  icon(79,54,69);txt(170,88,'Celeste',42,3,ice)
  txt(458,85,title,53,1,mint if i in (4,7,8) else white)
  txt(1837,90,sub,33,0,ice,'rm')
  w=1480 if live else int(1420+92*dt/(dt+left))
  h=round(w*9/16);x=(W-w)//2;y=578-h//2+int(50*(1-smooth(dt/.6))) *int(not live)
  m=Image.new('L',(w,h));ImageDraw.Draw(m).rounded_rectangle((0,0,w-1,h-1),23,255)
  b.paste(im.resize((w,h),2),(x,y),m)
  for k in range(10):
   col=mint if k==i-1 else '#465270'
   d.rounded_rectangle((100,392+k*40,108,392+k*40+(27 if k==i-1 else 8)),4,col)
  for k in range(29):
   h1=7+34*abs(math.sin(t*3+k*.26)*math.sin(k*7+t*5))
   d.rounded_rectangle((1810-h1,319+k*18,1810+h1,324+k*18),2,ice)
  mark={1:(520,293),2:(301,115),3:(98,174),6:((240,602) if dt>2.7 else (239,528)),9:(239,313),10:(147,252)}
  if i in mark and dt<4.5:
   px,py=mark[i];px=x+px*w/1280;py=y+py*w/1280
   r=25+6*math.sin(dt*5)
   if i!=2 or 1.3<dt<4.6:d.ellipse((px-r,py-r,px+r,py+r),outline='#486ad7',width=4)
  d.line((83,1035,1837,1035),'#405076',3);d.line((83,1035,83+1754*t/82,1035),mint,5)
 if i not in (4,5,7,8) and min(dt,left)<.33:b=Image.blend(back(),b,smooth(min(dt,left)/.33))
 return b
def save(j):frame(j).save(f'frames/{j:04}.jpg',quality=95,subsampling=0)
if __name__=='__main__':
 if 'go' in sys.argv:
  with ProcessPoolExecutor(6) as p:list(p.map(save,range(1640),chunksize=14))
 else:
  a=Image.new('RGB',(960,720))
  for k,t in enumerate([3,8,17,23,33,49,57,64,70]):a.paste(frame(t*20).resize((320,180)),(k%3*320,k//3*180))
  a.crop((0,0,960,540)).save('grid.jpg',quality=92)


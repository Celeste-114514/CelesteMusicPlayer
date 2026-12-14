from more import script
from edit import *
from pathlib import Path
import re,wave
R=48000
def load(f):
 return np.frombuffer(sp.check_output(['ffmpeg','-v','error','-i',f,'-ac','2','-ar',str(R),'-f','f32le','-']),'<f4').reshape(-1,2)
def stamp(t):
 m,r=divmod(round(t*1000),60000);return f'00:{m:02}:{r//1000:02},{r%1000:03}'
def sound():
 a=load('../Live/Afterglow.flac')[:40*R]*.28
 sub=[]
 for i,(t,l) in enumerate(script):
  v=load(f'v{i if i<3 else i+3}.mp3');p=round(t*R)
  a[p:p+len(v)]+=.92*np.tanh(v*.15/np.mean(v*v)**.5)
  sub.append((t,t+len(v)/R,l))
 def save(name,data,subs):
  with wave.open(name+'.wav','wb') as f:
   f.setparams((2,2,R,0,'NONE','NONE'));f.writeframes((np.clip(data,-1,1)*30500).astype('<i2').tobytes())
  with open(name+'.srt','w',encoding='utf-8-sig') as f:
   for i,(t,end,l) in enumerate(sorted(subs)):print(i+1,stamp(t)+' --> '+stamp(end),l,'',sep='\n',file=f)
 def part(x,y,z):
  q=x[round(y*R):round(z*R)].copy();n=round(.09*R)
  q[:n]*=np.linspace(0,1,n)[:,None];q[-n:]*=np.linspace(1,0,n)[:,None];return q
 x=part(a,0,16);y=part(a,16,40)
 save('Features',np.vstack((x,y)),sub)
 original=load('../Live/master.wav')*(32768/30500)
 def sec(v):
  h,m,s,ms=map(int,re.split('[:,]',v));return h*3600+m*60+s+ms/1000
 full=[(t+k,e+k,l) for t,e,l in sub for k in [12 if t<16 else 73.7]]
 for block in Path('../Live/Demo.srt').read_text('utf-8-sig').strip().split('\n\n'):
  _,st,l=block.splitlines();t,e=map(sec,st.split(' --> '));k=0 if t<12 else 16 if t<73.7 else 40
  full.append((t+k,e+k,l))
 save('Celeste-Edition',np.vstack((part(original,0,12),x,part(original,12,73.7),y,part(original,73.7,82))),full)
def src(s,j):return Image.open(f'{s}/{j:04}.jpg')
def draw(j):
 b=back().copy();d=ImageDraw.Draw(b);t=j/20
 def label(x,y,s,n,col=white,f=1,anch='lm'):d.text((x,y),s,font=font(n,f),fill=col,anchor=anch)
 icon=logo(69);b.paste(icon,(79,54),icon);label(170,88,'Celeste',42,ice,3)
 title,desc=next((a,b) for m,a,b in [(82,'媒体库','按流派、艺术家、年份浏览'),(132,'按年份浏览','每一年，收了多少张专辑？'),(187,'2020 年','这一年的 279 首单曲'),(264,'专辑墙','从熟悉的封面，找到一张唱片'),(320,'专辑详情','查看发行年份、时长和曲目'),(480,'Apple Music','绯红沉浸    /    大封面与波形进度条'),(640,'Spotie','翡翠高对比    /    居中播放键'),(800,'Samsung Music','极黑光晕    /    左侧歌词与右侧封面')] if j<m)
 label(458,85,title,53,mint);label(1837,90,desc,33,ice,0,'rm')
 def paste(im,x,y,w,r):
  h=round(im.height*w/im.width)
  mask=Image.new('L',(w,h));ImageDraw.Draw(mask).rounded_rectangle((0,0,w-1,h-1),r,255)
  b.paste(im.resize((w,h),2),(x,y),mask)
 skin=j>=320
 q=j%160
 if skin:
  key=['apple','spotie','samsung'][j//160-2]
  if key=='spotie' and q>=56:im=src('spotplay',q-56)
  else:im=src(key,q)
 else:im=src('media',j)
 width=1480+int(60*smooth((q-67)/91)) if skin else 1480
 paste(im,(1920-width)//2,578-round(width*9/32),width,25)
 for p,x,y in [(13,32,124),(80,573,285),(131,219,536),(185,32,124),(211,175,163),(264,767,281),(339,1223,205),(381,99,668),(498,1033,201),(541,144,667),(658,515,202),(701,96,663)]:
  if p-10<=j<=p+2:
   cx=220+x*1480/1280;cy=162+y*1480/1280;r=24+(p-j)*1.6
   d.ellipse((cx-r,cy-r,cx+r,cy+r),outline='#7688ff',width=5)
 for k in range(10):d.rounded_rectangle((100,392+k*40,108,392+k*40+(27 if k==(1 if t<16 else 9) else 8)),4,mint if k==(1 if t<16 else 9) else '#465270')
 for k in range(29):
  h=7+34*abs(math.sin(t*3+k*.26)*math.sin(k*7+t*5));d.rounded_rectangle((1810-h,319+k*18,1810+h,324+k*18),2,ice)
 d.line((83,1035,1837,1035),'#405076',3);d.line((83,1035,83+1754*(t/40),1035),mint,5)
 fade=smooth(min(t,40-t,abs(16-t),abs(24-t),abs(32-t))/.26)
 if fade<1:b=Image.blend(back(),b,fade)
 return b
def write(j):draw(j).save(f'frames/{j:04}.jpg',quality=96,subsampling=0)
if __name__=='__main__':
 sound()
 if 'go' in sys.argv:
  Path('frames').mkdir(exist_ok=True)
  with ProcessPoolExecutor(6) as pool:list(pool.map(write,range(800),chunksize=15))
 else:
  a=Image.new('RGB',(1000,564))
  for k,j in enumerate((244,450,610,767)):a.paste(draw(j).resize((500,282)),(k%2*500,k//2*282))
  a.save('proof.jpg',quality=92)


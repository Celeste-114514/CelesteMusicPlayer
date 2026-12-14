import numpy as np,subprocess as sp,wave
from narration import lines
R=48000
def load(f):
 return np.frombuffer(sp.check_output(['ffmpeg','-v','error','-i',f,'-ac','2','-ar',str(R),'-f','f32le','-']),'<f4').reshape(-1,2)
def stamp(t):
 m,r=divmod(round(t*1000),60000);return f'00:{m:02}:{r//1000:02},{r%1000:03}'
a=np.zeros((82*R,2))
def add(pos,v,level,fade=.02):
 i=int(pos*R);x=np.arange(len(v));g=np.clip(np.minimum(x,len(x)-1-x)/(fade*R),0,1)
 a[i:i+len(v)]+=v*(g*level)[:,None]
s=load('Afterglow.flac')
for t,l in [(0,25),(40,6),(60,22)]:add(t,s[:l*R],.28,.75)
add(25,load('Playback.flac'),np.interp(np.arange(15*R)/R,[0,5.9,6.6,15],[.72,.72,.24,.24]),.15)
for t,f in [(46,'Flat'),(53,'Bass')]:add(t,load(f+'.flac'),.75,.045)
subs=[]
for i,(t,l) in enumerate(lines):
 v=load(f'v{i}.mp3');add(t,np.tanh(v*.15/np.mean(v*v)**.5),.92)
 subs.append((t,t+len(v)/R,l))
subs.extend([(26,31,'《Afterglow》  ·  FLAC 播放实录'),(46,53,'A   平坦'),(53,60,'B   低音增强')])
with open('Demo.srt','w',encoding='utf-8-sig') as f:
 for i,(t,end,l) in enumerate(sorted(subs)):print(i+1,stamp(t)+' --> '+stamp(end),l,'',sep='\n',file=f)
print(np.max(abs(a)))
with wave.open('master.wav','wb') as f:
 f.setparams((2,2,R,0,'NONE','NONE'));f.writeframes((a*30500/max(1,np.max(abs(a)))).astype('<i2').tobytes())

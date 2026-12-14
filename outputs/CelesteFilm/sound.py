import numpy as np,subprocess as sp,wave
from voice import lines
R=48000;D=44.8
a=np.zeros((int(R*D),2));v=np.zeros(len(a))
rng=np.random.default_rng(5)
def put(start,s,pan=0):
 i=round(start*R);b=a[i:i+len(s)];b+=s[:len(b),None]*np.array([1-pan,1+pan])
def note(st,n,g,d=3.5,p=0):
 t=np.arange(int(d*R))/R;w=2*np.pi*440*2**((n-69)/12)*t
 s=(np.sin(w+.62*np.exp(-4*t)*np.sin(2*w))+.31*np.sin(w*1.003)+.13*np.sin(w*3.001)*np.exp(-3*t))*(1-np.exp(-100*t))*np.exp(-4*t/d)*np.minimum(1,(d-t)*12)
 put(st,s*g,p)
for j,(root,ch) in enumerate([(38,[57,60,64,65]),(43,[55,59,62,69]),(36,[55,59,62,64]),(41,[57,60,64,67]),(38,[53,57,60,64]),(43,[53,59,64,69]),(40,[55,59,62,67]),(45,[55,60,64,71]),(38,[53,57,60,64]),(43,[55,59,62,69]),(41,[57,60,64,67]),(40,[55,59,62,67]),(38,[57,60,64,65]),(36,[55,59,62,64])]):
 st=j*3.2
 note(st,root,.128,3.6)
 for k,n in enumerate(ch):note(st+.038*k,n,.053,4,(k-1.5)*.21)
 for k,m in enumerate([3,2,0,1]):note(st+[.4,1.2,1.82,2.4][k],ch[m]+12,.041 if k!=1 else .023,2.5,(-1)**k*.42)
 if 2<=j<12:
  for k in [0,1.6,2.8]:
   t=np.arange(24000)/R;put(st+k,.16*np.sin(2*np.pi*(52*t+2*(1-np.exp(-40*t))))*np.exp(-10*t))
  for k in range(8):
   t=np.arange(7200)/R;put(st+k*.4,np.diff(rng.normal(size=7201))*.010*np.exp(-45*t),.25)
  for k in [.8,2.4]:
   t=np.arange(9600)/R;put(st+k,np.convolve(rng.normal(size=len(t)),np.ones(9)/9,'same')*.115*np.exp(-24*t))
for delay in [.31,.61,.93]:
 m=int(delay*R);a[m:]+=a[:-m,::-1]*.13
def stamp(t):
 m,s=divmod(round(t*1000),60000);return f'00:{m:02}:{s//1000:02},{s%1000:03}'
with open('Celeste.srt','w',encoding='utf-8-sig') as f:
 for i,line in enumerate(lines):
  s=np.frombuffer(sp.check_output(['ffmpeg','-loglevel','error','-i',f'{i}.mp3','-ac','1','-ar',str(R),'-f','f32le','-']),'<f4')
  st=i*6.4+(.8 if not i else .48);m=round(st*R);v[m:m+len(s)]=s*.125/np.mean(s*s)**.5
  print(i+1,stamp(st)+' --> '+stamp(st+len(s)/R),line,'',sep='\n',file=f)
t=np.arange(len(a))/R
a*=np.clip((D-t)/1.6,0,1)[:,None]
for name,data in [('Score',a*1.65),('Mix',a*.58+v[:,None]*1.45)]:
 with wave.open(name+'.wav','wb') as out:
  out.setparams((2,2,R,0,'NONE','NONE'));out.writeframes((np.tanh(data)*31000).astype('<i2').tobytes())

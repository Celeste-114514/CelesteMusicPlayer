import asyncio,edge_tts,subprocess as sp,pathlib
lines=["有多久，没从头听完一张专辑了？","打开 Celeste。收藏的几千首歌，都在眼前。","有时候，想不起歌名，却记得封面上的那片晚霞。","点开它。从第一首，听到最后一首。","想让鼓声再厚一点？把低频，轻轻往上推。","让封面的颜色，慢慢铺满整个播放页。","Celeste 音乐播放器。今晚，听完这张专辑吧。"]
async def voice(i,s):
 p=f'{i}.mp3'
 if not pathlib.Path(p).exists():
  await edge_tts.Communicate(s,'zh-CN-XiaoxiaoNeural',rate='-5%',pitch='-5Hz').save(p)
 print(i,sp.check_output(['ffprobe','-v','error','-show_entries','format=duration','-of','csv=p=0',p]))
async def main():
 await asyncio.gather(*(voice(i,s) for i,s in enumerate(lines)))
if __name__=='__main__':asyncio.run(main())

import asyncio,edge_tts,subprocess as sp
from pathlib import Path
lines=[
(0.4,'把电脑里的音乐，放进 Celeste 音乐播放器。'),
(5.6,'打开首页，按艺术家、专辑，或者单曲，浏览自己的收藏。'),
(12.4,'记得歌名的一部分？输入几个字母，再按类型筛选。'),
(19,'从文件夹，也能直接播放。来听听这首无损格式的原创曲子。'),
(31.7,'展开播放页，封面的颜色铺满背景。看这里，波形会跟着音乐往前走。'),
(40,'接下来，戴上耳机。用同一段旋律，对比两种均衡器设置。'),
(60,'换一副耳机，还可以在这里查找对应的校正曲线。'),
(66.5,'想把曲库整理得更清楚？打开标签编辑器，修改歌名、艺人和专辑。'),
(74,'Celeste 音乐播放器。让收藏的每一首歌，听起来更合心意。')]
async def gen(i,s):
 p='v%d.mp3'%i
 if not Path(p).exists():await edge_tts.Communicate(s,'zh-CN-XiaoxiaoNeural',rate='+6%',pitch='-5Hz').save(p)
 print(i,sp.check_output(['ffprobe','-v','error','-show_entries','format=duration','-of','csv=p=0',p]))
async def main():await asyncio.gather(*(gen(i,s) for i,(t,s) in enumerate(lines)))
if __name__=='__main__':asyncio.run(main())

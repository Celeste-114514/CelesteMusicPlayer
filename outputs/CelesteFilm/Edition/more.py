import sys,asyncio
sys.path.insert(0,'../Live')
from narration import gen
script=[
(0.1,'在媒体库里，按流派、艺术家，或者年份找歌。'),
(5.3,'点开二零二零年，那一年发行的歌，就排在眼前。'),
(10.65,'也可以翻翻专辑墙，点开封面，查看整张曲目表。'),
(16.18,'切换到苹果风格。展开播放页，大幅封面旁，是整首歌的波形。'),
(24.22,'换成Spotie。进度条变得简洁，播放键移到了右侧的正中央。'),
(32.18,'再看三星风格。封面移到右边，左边留给了逐行显示的歌词。')]
async def main():await asyncio.gather(*(gen(i if i<3 else i+3,s) for i,(_,s) in enumerate(script)))
if __name__=='__main__':asyncio.run(main())

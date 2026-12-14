Set-Location $PSScriptRoot
if (!(Test-Path ../Live/master.wav)){Push-Location ../Live; python mix.py; Pop-Location}
foreach ($clip in 'media','apple','spotie','spotplay','samsung') {
 if (!(Test-Path "$clip/0000.jpg")) {
  New-Item -ItemType Directory -Force $clip | Out-Null
  ffmpeg -v error -i "$clip.mp4" -start_number 0 -q:v 1 "$clip/%04d.jpg"
 }
}
python edition.py go
if ($LASTEXITCODE) {throw 'frames'}
ffmpeg -y -v error -framerate 20 -i frames/%04d.jpg -i Features.wav -i Features.srt -map 0:v -map 1:a -map 2:s -c:v libx264 -preset veryfast -crf 14 -pix_fmt yuv420p -af volume=-2.5dB -c:a aac -b:a 320k -c:s mov_text -metadata:s:s:0 language=zho -movflags +faststart Features.mp4
if ($LASTEXITCODE) {throw 'short'}
$fx='[0:v]split=3[x][y][z];[1:v]split=2[a][b];[x]trim=end_frame=240,setpts=PTS-STARTPTS[x1];[a]trim=end_frame=320,setpts=PTS-STARTPTS[a1];[y]trim=start_frame=240:end_frame=1474,setpts=PTS-STARTPTS[y1];[b]trim=start_frame=320,setpts=PTS-STARTPTS[b1];[z]trim=start_frame=1474,setpts=PTS-STARTPTS[z1];[x1][a1][y1][b1][z1]concat=n=5:v=1:a=0,drawbox=x=82:y=1031:w=1758:h=9:color=0x171d36:t=fill:enable=between(t\,5\,113.65),drawbox=x=83:y=1034:w=1754:h=4:color=0x405076:t=fill:enable=between(t\,5\,113.65)[bg];color=c=0x96f0d8:s=1754x4:r=20:d=122[bar];[bg][bar]overlay=x=-1671+1754*t/122:y=1034:enable=between(t\,5\,113.65)[out]'
ffmpeg -y -v error -i ../Live/Celeste-Live.mp4 -i Features.mp4 -i Celeste-Edition.wav -i Celeste-Edition.srt -filter_complex $fx -map '[out]' -map 2:a -map 3:s -c:v libx264 -preset veryfast -crf 15 -pix_fmt yuv420p -af volume=-2.5dB -c:a aac -b:a 320k -c:s mov_text -metadata:s:s:0 language=zho -movflags +faststart Celeste-Edition.mp4
if ($LASTEXITCODE){throw 'full'}
if ($LASTEXITCODE){throw 'full'}
ffmpeg -v error -y -ss 16 -i Features.mp4 -t 24 -map 0:v -map 0:a -c:v libx264 -crf 15 -preset veryfast -c:a aac -b:a 256k -movflags +faststart Skins.mp4

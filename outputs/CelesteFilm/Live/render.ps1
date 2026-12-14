Set-Location $PSScriptRoot
New-Item -ItemType Directory -Force frames,live,ab | Out-Null
foreach ($clip in 'live','ab') {
 if (!(Test-Path "$clip/0000.jpg")) {ffmpeg -loglevel error -i "$clip.mp4" -start_number 0 -q:v 1 "$clip/%04d.jpg"}
}
python mix.py
if ($LASTEXITCODE) {throw 'mix'}
python edit.py go
if ($LASTEXITCODE) {throw 'frames'}
Copy-Item frames/0060.jpg Cover.jpg -Force
ffmpeg -y -v error -framerate 20 -i frames/%04d.jpg -i master.wav -i Demo.srt -map 0:v -map 1:a -map 2:s -c:v libx264 -crf 15 -preset veryfast -pix_fmt yuv420p -af volume=-2.5dB -c:a aac -b:a 320k -c:s mov_text -metadata:s:s:0 language=zho -movflags +faststart Celeste-Live.mp4
if ($LASTEXITCODE) {throw 'video'}

ffmpeg -v error -y -i Celeste-Live.mp4 -ss 46 -t 14 -map 0:v -map 0:a -c:v libx264 -crf 15 -preset veryfast -c:a aac -b:a 320k -movflags +faststart EQ-test.mp4

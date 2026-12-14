Set-Location $PSScriptRoot
python sound.py
if ($LASTEXITCODE) {throw "mix failed"}
ffmpeg -y -v error -i Mix.wav -af loudnorm=I=-16:TP=-1.5:LRA=9 -ar 48000 final.wav
if ($LASTEXITCODE) {throw "normalization failed"}
python film.py render
if ($LASTEXITCODE) {throw "render failed"}
ffmpeg -loglevel error -y -framerate 30 -i f%04d.jpg -i final.wav -i Celeste.srt -map 0:v -map 1:a -map 2:s -c:v libx264 -preset veryfast -crf 16 -pix_fmt yuv420p -c:a aac -b:a 256k -c:s mov_text -metadata:s:s:0 language=zho -movflags +faststart Celeste.mp4
if ($LASTEXITCODE) {throw "encode failed"}


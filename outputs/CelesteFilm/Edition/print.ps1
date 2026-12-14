$chrome='C:/Program Files/Google/Chrome/Application/chrome.exe'
$profile=Join-Path $env:TEMP 'CelesteCoverChrome1215'
Start-Process -WindowStyle Hidden -FilePath $chrome -ArgumentList @('--headless','--disable-gpu','--no-first-run','--hide-scrollbars','--force-device-scale-factor=1','--window-size=1920,1080',"--user-data-dir=$profile","--screenshot=$pwd\Bilibili.png",([uri](Resolve-Path Cover.html).Path).AbsoluteUri) -Wait
ffmpeg -v error -y -i Bilibili.png -q:v 2 Bilibili.jpg
ffmpeg -v error -y -i Bilibili.jpg -vf scale=640:360 -q:v 2 thumb.jpg

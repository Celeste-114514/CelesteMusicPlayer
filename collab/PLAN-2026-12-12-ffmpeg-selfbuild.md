# 自编 FFmpeg 开发库（方案 A 用，替代 Gyan 完整版）

> 日期：2026-12-12。用户决定：**自己编 FFmpeg**，不用 Gyan 完整版（体积 250MB+）。
> 基础：项目里已有的单文件 `CelesteMusicPlayer/Assets/ffmpeg/ffmpeg.exe`（FFmpeg 8.0.git，
> MSYS2 gcc 16.2.0，自编）的配置 —— 已经是按需裁剪过的，正好当起点。

---

## 1. 为什么必须重编（不能直接用现有那份）

| 现有单文件 | audio-host 需要 |
|---|---|
| `--enable-static --disable-shared` | **必须 shared**：要 `lib/*.lib` + `bin/*.dll` |
| 只有 `ffmpeg.exe` | 要 `include/` 头文件 + `lib/` 导入库 |
| MinGW gcc 编的 | ECHO 的 CMake 用 MSVC 链接 → 需 MSVC 格式导入库 |

⇒ 同一套解码器配置，换成 **shared + MSVC 工具链** 重编一份即可。

---

## 2. 硬性要求（已实测验证）

- **必须是 shared build**：`ECHO_FFMPEG_ROOT` 下要有 `include/`、`lib/`、`bin/`。
- **必须含这 4 个库**（ECHO CMakeLists 第 126 行）：
  `avformat` / `avcodec` / `swresample` / `avutil`。
- **必须含这 6 个头**（`libav_decoder.h`）：
  `libavcodec/avcodec.h`、`libavformat/avformat.h`、`libswresample/swresample.h`、
  `libavutil/error.h`、`libavutil/mathematics.h`、`libavutil/opt.h`。
- **API 版本**：ECHO 用 `av_channel_layout_*`（FFmpeg **5.1+** 才有）。
  你的 8.0.git 满足；**Gyan 9.1（libavcodec 63）实测零编译错误**。
- **需要 swresample**：ECHO 靠 `swr_convert` 做重采样/格式转换，**不能像现有配置那样关掉**。
  （现有配置是 `--disable-swscale`，但 `--enable-swresample` —— swresample 保留即可，
   swscale 是图像缩放，音频不需要，可继续关。）

---

## 3. 建议配置（基于你原有的，按需改动）

### 3.1 改动点（相对现有配置）

| 原来 | 改成 | 原因 |
|---|---|---|
| `--enable-static --disable-shared` | **`--disable-static --enable-shared`** | 要 DLL + 导入库 |
| `--target-os=mingw32` + MinGW | **`--toolchain=msvc`** | ECHO 用 MSVC 链接，需 MSVC 格式 `.lib` |
| `--extra-cflags=-static` `--extra-ldflags=-static` | **删掉** | 与 shared 冲突 |
| `--pkg-config-flags=--static` | **删掉** | 同上 |
| `--enable-cross-compile` | 视环境而定（MSVC 下通常不需要） | — |
| 其余解码器/解复用器/协议列表 | **原样保留** | 你的列表已覆盖 DSD/APE/TTA/WavPack 等 |

### 3.2 骨架

```bash
# 在 MSYS2 / 开发者命令行里，FFmpeg 源码根目录：
./configure \
  --toolchain=msvc \
  --disable-static --enable-shared \
  --disable-debug --disable-doc --disable-ffplay --disable-network \
  --disable-swscale \
  --enable-gpl --enable-swresample --enable-avfilter \
  --enable-libmp3lame --enable-libopenmpt --enable-libvorbis --enable-libopus \
  --enable-avdevice --enable-libcdio \
  --enable-decoder='<沿用你现有的整串>' \
  --enable-demuxer='<沿用你现有的整串>' \
  --enable-muxer='<沿用你现有的整串>' \
  --enable-parser='<沿用你现有的整串>' \
  --enable-protocol='file,pipe,concat,data' \
  --enable-filter='<沿用你现有的整串>' \
  --prefix=/c/celeste-ffmpeg
```

> ⚠ `--toolchain=msvc` 需要在 **VS 开发者命令行**（`vcvars64.bat`）里跑 configure，
> 否则找不到 `cl.exe`。MSYS2 的 gcc 与 MSVC 工具链不要混用。

### 3.3 产物应长这样

```
/c/celeste-ffmpeg/
  include/libavcodec/avcodec.h   ← 6 个头都要在
  include/libavformat/avformat.h
  include/libswresample/swresample.h
  include/libavutil/{error,mathematics,opt}.h
  lib/avcodec.lib  avformat.lib  swresample.lib  avutil.lib
  bin/avcodec-XX.dll  avformat-XX.dll  swresample-XX.dll  avutil-XX.dll
```

---

## 4. 验证（编完跑这三条）

```bash
R=/c/celeste-ffmpeg
# ① ECHO 判定三件套
test -f "$R/include/libavcodec/avcodec.h" && echo OK1
test -f "$R/lib/avcodec.lib"              && echo OK2
test -d "$R/bin"                          && echo OK3
# ② 4 个链接库
ls "$R"/lib/{avformat,avcodec,swresample,avutil}.lib
# ③ 真编译验证（最可靠）
cmake -S native/audio-host -B /tmp/host -G "Visual Studio 18 2026" -A x64 \
  -DECHO_FFMPEG_ROOT=C:/celeste-ffmpeg -DECHO_ENABLE_CUDA_DSP=OFF
cmake --build /tmp/host --config Release
```

**判据**：零编译错误 + `echo-audio-host.exe` 生成 + 能启动（打印 `ready`）。

> ③ 是唯一可靠的验证。前面两条只证明文件在，**不证明 ABI 兼容**。

---

## 5. 体积预期

你现有配置只开必需的解码器/解复用器，比 Gyan 完整版小得多。
参考量级：Gyan full 的 `avcodec-63.dll` ≈101MB、`avfilter-12.dll` ≈103MB（开全了所有编码器）。
按你这份裁剪列表，预计单 DLL 在 **10–30MB** 量级，四个合计 **40–80MB**（待实测）。

> 若还想更小：可以再砍 `--enable-avfilter` 之外的滤镜、
> 以及用不到的 muxer（播放只需要解码，**muxer 全部可关**）。
> 但 `aresample`/`aformat` 这两个 filter 要留（ECHO 可能依赖 swr 之外的路径）。

---

## 6. 分发

发布时要把 `bin/` 下的 `avcodec-*.dll` / `avformat-*.dll` / `avutil-*.dll` /
`swresample-*.dll` 随程序放一起（ECHO 的 `scripts/build-audio-host.mjs`
就是从 `bin/` 拷到宿主旁边）。**`.lib` 不用发**（只在编译期用）。

---

## 7. 现状与备注

### ✅ 已完成（2026-12-13 实测）

**自编成功**，产物在 `C:\celeste-ffmpeg`（源码与构建在 `C:\celeste-build\ffmpeg-8.1.4`）：

| 库 | 版本 | DLL |
|---|---|---|
| avcodec | 62 | `avcodec-62.dll` |
| avformat | 62 | `avformat-62.dll` |
| avutil | 60 | `avutil-60.dll` |
| swresample | 6 | `swresample-6.dll` |

- **体积**：四个 DLL 合计 **约 3.8MB**；加上 `echo-audio-host.exe`（1.7MB）
  **整套 5.5MB**。对比 Gyan 完整版 250MB+，缩小约 **45 倍**。
- **ECHO 链接验证通过**：用自编库重新编出 `echo-audio-host.exe`，零编译错误，
  启动正常（识别真实声卡、进入 JSON-RPC 守护模式、能力位独占/ASIO/原生DSP 均就绪）。

### 实际用的配置（可复现）

```bash
./configure --toolchain=msvc \
  --disable-static --enable-shared \
  --disable-debug --disable-doc --disable-programs \
  --disable-network --disable-swscale --disable-avfilter \
  --disable-everything \
  --enable-swresample \
  --enable-decoder=ape,wavpack,tak,tta,dsd_lsbf,dsd_msbf,dsd_lsbf_planar,dsd_msbf_planar,opus,mp2,mp2float,mp3,mp3float,amrnb,amrwb,flac,alac,aac,ac3,eac3,dca,mlp,truehd,shorten,pcm_s16le,pcm_s16be,pcm_s24le,pcm_s32le,pcm_f32le,pcm_s16le_planar,pcm_f32be,pcm_s24be,pcm_mulaw,pcm_alaw,pcm_u8 \
  --enable-demuxer=ape,wv,tta,mpc,dsf,mp3,amr,flac,aiff,wav,ogg,matroska,au,caf,mov,aac,ac3,eac3,concat,data \
  --enable-parser=aac,ac3,flac,mpegaudio,opus,vorbis \
  --enable-protocol=file,pipe \
  --prefix=C:/celeste-ffmpeg
```

**与原单文件配置的差异**（都是必须的）：
- `--disable-static --enable-shared` + `--toolchain=msvc`（要 DLL + MSVC 导入库）。
- `--disable-everything` + 显式白名单：只做解码，不编编码器/滤镜/程序。
- `--disable-avfilter`：ECHO 实测**不链接、不使用** avfilter（只链
  avformat/avcodec/swresample/avutil）。
- **去掉了** `--enable-libmp3lame/libopenmpt/libvorbis/libopus/libcdio`：
  本机没有这些外部库，保留会导致 configure 失败。

### ⚠ 踩过的三个坑（复现时注意）

1. **解码器改名/移除**（8.0.git → 8.1.4）：
   `amr_nb`/`amr_wb` → **`amrnb`/`amrwb`**；`musepack7`/`musepack8`/`optimfrog`
   **已移除**（configure 给了就会失败或静默忽略）。
2. **demuxer 名单**：8.1.4 里**没有独立的** `dff`/`opus`/`mp2`/`mp4`/`m4a` 解复用器
   —— mp4/m4a 由 `mov` 覆盖；opus 在 ogg 里。**DFF（.dff）当前无解复用器**，
   我们的 DSD 走自研 `DsdNativeReader`，不依赖 ffmpeg，但"转 PCM"路径要留意。
3. **Windows make 的依赖跟踪会炸**：`ffbuild/config.mak` 里生成 `.d` 的 awk 表达式
   含反斜杠，make 折叠后变成非法正则（`gsub(/\/, "/")`）→ 编译直接失败。
   一次性构建不需要增量依赖，把 `CCDEP/CXXDEP/ASDEP/HOSTCCDEP` 四行改成
   `=: > $(@:.o=.d)` 即可。

### 工具链（都是 winget 装的）
- `NASM.NASM` 3.02（x86 汇编，FFmpeg 必需）
- `ezwinports.make` 4.4.1（本机原本没有 make）
- MSVC 19.51（VS 2026 Community）+ Windows SDK 10.0.26100.0（本机原有）

> 注意：`make install` **不会**安装 `.lib` 导入库（只装 `.def`），
> 要手动从 `libavcodec/avcodec.lib` 等处拷到 `lib/`。

### 授权
FFmpeg 为 LGPL/GPL；本配置未启用任何外部 lib，保持 LGPL 即可（比原单文件版的
`--enable-gpl` + 若干 lib 更干净）。


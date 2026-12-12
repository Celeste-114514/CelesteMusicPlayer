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

- **当前 Gyan 9.1 已装好且实测可用**（编译 + 启动都通过），所以**不阻塞 A2 推进**。
  自编版可以并行做，做好后换 `ECHO_FFMPEG_ROOT` 指向即可。
- 授权：FFmpeg 是 LGPL/GPL；你的配置用了 `--enable-gpl` 和若干 `lib*`（mp3lame/openmpt/vorbis/opus/cdio），
  各自的许可要留意（libmp3lame 是 LGPL，libopus 是 BSD，libcdio 是 GPL）。
  现有单文件版已经这么发了，保持一致即可。

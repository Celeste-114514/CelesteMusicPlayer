# 路线：流式起播 → 统一元数据 → Rust 界面（2026-12-12）

用户决定：网页界面不再维护；新界面用 Rust，经桥接调用现有 C# 后台；设计语言参照 Symfonium 平板版（Material 3、高度自定义）。

## P1 流式解码起播

目标：普通格式（FLAC/MP3/M4A/APE/WV/TTA 等经 FFmpeg 的路径）不再等整首转成 WAV 才出声。
- 基于 `tools/StreamingPlaybackProbe` 的 FFmpeg 管道 + 有界 PCM 缓冲，接入真实播放会话与 DSP。
- 必须保持：拖动进度（重开管道 `-ss`）、暂停/恢复、无缝切歌与下一首预载、音量/ReplayGain、独占/共享模式、ASIO。
- DSD 原生/DoP 路径不动。失败时回退到旧的整轨 WAV 路径（可开关）。
- 验收：Release 构建 + 现有测试通过；新增流式源的自测（定位、结束、取消、连切）；实机日志里起播耗时对比。

## P2 统一元数据缓存

目标：一首歌一次打开文件读全标签/音频参数/ReplayGain，结果进 SQLite；起播与列表都先查缓存。
- 起播前的 ReplayGain、格式探测改为优先读索引（文件大小+修改时间失效）。
- 音质读数（编码、位深、采样率、码率）进索引。
- 接口要与界面无关，供桥接/Rust 界面直接使用。

## P3 Rust 界面原型 + 桥接

- C#：把 `WebShellWindow.OnMessage` 的命令分发抽成与传输无关的路由；新增命名管道传输（换行分隔 JSON，复用 `celeste.command`/`celeste.reply`/推送消息）。
- Rust：`ui-rust/` 下 Slint 原型，按 Symfonium 平板风格做主页 + 常驻播放条，连真实曲库与播放控制，显示真实封面。
- 对比现有 WebView2：冷启动、内存、滚动、中文显示与输入。结论写回本文件。

## 记录

（各阶段完成后在此追加结果、提交号与回退位置）

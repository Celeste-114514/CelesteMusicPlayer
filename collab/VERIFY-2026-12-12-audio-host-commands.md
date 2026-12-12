# audio-host 播放控制测试清单（方案 A / A2 验收用）

> 日期：2026-12-12。所有参数名**均从 ECHO 源码核准**（`native/audio-engine/JsonRpcProtocol.cpp`
> 与 `native/audio-host/src/{main,AudioDaemon}.cpp`），不是猜的。
>
> 传输方式：`--defer-device-open --rpc-stdin-fd 0 --rpc-stdout-fd 1`（日志走 fd 2）。
> 协议为 JSON-RPC 2.0，每行一个 JSON。有 `id` 的对象是响应，有 `method` 的对象是推送事件。标准输出还包含不带方法名的缓冲遥测。

---

## 0. 怎么测

在 PowerShell 中运行播放控制验收工具。样本需至少 8 秒，无人值守时可使用生成的低音量测试音。

```powershell
dotnet run --project tools/EchoHostPlayerRegression -c Release -p:Platform=x64 -- <echo-audio-host.exe 路径> <音频文件>
```

手动发命令时，先设置共享模式，再在每次打开曲目前发送 `audio.sessionBegin`。确认返回
`result.accepted=true` 和有效的 `sessionId` 后执行 `audio.openFile`。延迟打开模式下，
`device.configure` 只更新配置，`audio.sessionBegin` 才打开输出设备。

---

## 1. 播放控制（核心，必测）

| # | 命令 | 参数（JSON） | 预期响应 | 备注 |
|---|---|---|---|---|
| 1 | `rpc.ping` | 无 | `{"result":"pong"}` | 验证通道活着 |
| 2 | `device.enumerate` | 无 | `result` 是设备数组，含 `id`/`name`/`modes`/`isDefault` | 应能看到你的 Realtek / NVIDIA / **FiiO KA13** |
| 3 | `audio.openFile` | `{"filePath":"<绝对路径>","startSeconds":0}` | `result` 含 `operationId`/`durationSeconds`/`sampleRate`/`sourceSampleRate`/`codec`/`container`/`status` | **起播**。可选 `sampleRate` 指定输出率 |
| 4 | （等推送） | — | `audio.firstPcm` → `audio.position`（持续） | **能听到声音就对了** |
| 5 | `audio.seek` | `{"positionSeconds":30}` | `{"result":{"operationId":N}}` | 拖动进度 |
| 6 | `audio.pause` | 无 | `{"result":true}` | 暂停 |
| 7 | `audio.resume` | 无 | `{"result":true}` | 恢复 |
| 8 | `audio.play` | 无 | `{"result":true}` | 与 `resume` 等价（内部就是 `pauseCallback(false)`） |
| 9 | `audio.setVolume` | `{"volume":0.5}` | `{"result":{"volume":0.5}}` | 0..1，自动夹紧 |
| 10 | `audio.stop` | 无 | `{"result":{"operationId":N}}` | 停止 |

### 推送事件（不需要你发，宿主主动推）

| 事件 | 含义 | 关键字段 |
|---|---|---|
| `audio.firstPcm` | 首批 PCM 进入播放缓冲 | `operationId` |
| `audio.position` | 播放进度 | `framesPlayed`（相对本次操作的帧数）/ `operationId` / `bufferedFrames` |
| `audio.started` | 已开播 | — |
| `audio.ended` | 自然播完 | — |
| `audio.error` | 出错 | `message` |
| `audio.levelMeter` | 电平表 | 需先 `levelMeter.setInterval` |
| `audio.transitionCommitted` | 无缝/混音切换已提交 | — |
| `ready` | 宿主就绪（无 `method` 字段） | `capabilities` / `sampleRate` / `backend` |

**健康指标**。标准输出缓冲遥测里的 `underrunCallbacks` 应为 **0**。只用带当前 `operationId` 的进度事件更新曲内位置。

---

## 2. 无缝 / 队列（进阶）

| # | 命令 | 参数 | 说明 |
|---|---|---|---|
| 11 | `audio.prefetch` | `{"filePath":"<下一首>","sampleRate":0}` | 预解码下一首（`sampleRate` 传 0 = 用当前输出率） |
| 12 | `audio.gaplessPrepare` | `{"filePath":"<下一首>","sampleRate":0}` | 准备无缝续接 |
| 13 | `queue.set` | `{"items":[...],"currentItemId":"...","repeatMode":"...","revision":1}` | 整队列下发；`revision` 用于避免旧版本覆盖 |
| 14 | `queue.clear` | 无 | 清空队列 |
| 15 | `automix.prepare` / `automix.cancel` / `automix.state` | 见源码 | 自动混音（交叉淡化类） |

> ⚠ 11/12/13 的参数结构较复杂，A2 接入前**先只测 1–10**。

---

## 3. 设备与输出模式

| # | 命令 | 参数 | 说明 |
|---|---|---|---|
| 16 | `device.configure` | `{"outputMode":"shared"}` | 可选值 `shared` / `exclusive` / `asio` / `system` |
| 17 | `levelMeter.setInterval` | `{"intervalMs":100}` | 电平表推送间隔（默认 100） |
| 18 | `rpc.shutdown` | 无 | 关闭宿主 |

> ⚠ **切 `exclusive` / `asio` 会真的切你的输出设备**。
> 本机装着 FiiO ASIO 驱动，`asio` 模式会真切过去；测完记得切回 `shared`。

---

## 4. DSP（先别测，等 A3）

`eq.*` / `dspRack.*` / `dsp.*` / `compressor.*` / `crossfeed.*` / `stereoField.*` /
`channelBalance.*` / `channelMatrix.*` / `replayGain.*` / `roomCorrection.*` / `playbackRate.*`

这些是 A3 的活——现有 C# DSP 链要先改成发 RPC，**现在单独调它们没有意义**（会和旧链路打架）。

---

## 5. 验收判据（请按这个回我）

**必须全过**：
- [ ] 第 3 步 `openFile` 后**真的听到声音**
- [ ] 第 5 步 seek 后**位置跳到指定时间**、声音从那里继续
- [ ] 第 6/7 步 暂停真的停、恢复真的接着播
- [ ] 第 9 步 音量变化听得出
- [ ] 第 10 步 停止后不再出声
- [ ] 观察缓冲遥测的 `underrunCallbacks` **保持 0**

**最好也测**（告诉我结果即可）：
- [ ] 连续切 3–5 首，有没有爆音/卡顿
- [ ] 拖动进度条连续快速拖 5 次，会不会卡死
- [ ] 用 FLAC / MP3 / M4A 各试一首（不同编码走不同解码路径）

---

## 6. 已知限制

- **DSD（DSF/DFF）未纳入本清单**：ECHO 有 `DopRingSource` / `NativeDsdRingSource`，
  但我们的 DSD 路径已调通，接管稳定前不动。
- 发布体积问题见 `collab/PLAN-2026-12-12-echo-host-takeover.md`（已定：**自编 FFmpeg**）。

## 2026-12-13 独立共享模式验收

- 在 `dist/echo-host-validation-20261213/Release` 重编宿主。用 PE 依赖表核对宿主链接 `avcodec-62.dll`、`avformat-62.dll`、`avutil-60.dll`、`swresample-6.dll`。宿主与这四个 DLL 合计 5,457,920 字节。校验值留在 `work/echo-a2-runtime-20261213.sha256`。
- 原封装用 Gyan 宿主复现了命令成功、进度为零、提前报结束。补齐 `audio.sessionBegin` 后设备开始输出。随后按 ECHO 客户端的约定用带 `operationId` 的帧计数和曲内起点换算进度，修复拖动后从零计时与初始结束事件误计。
- 三种 14 秒低音量测试音均通过同一工具。首个正进度通知从开始打开曲目计时，包含设备会话，和播放器点击到首声是不同的测量口径。

| 格式 | 首个正进度通知 | 定位、暂停恢复、停止、自然结束 | 欠载 |
| --- | ---: | --- | ---: |
| FLAC | 91 ms | 通过 | 0 |
| MP3 | 93 ms | 通过 | 0 |
| M4A | 75 ms | 通过 | 0 |

- FLAC 额外做了默认 WASAPI 端点回采。523 Hz 测试音幅值从空闲约 0.00000076 升至播放约 0.039，确认信号进入设备混音。音量命令已校验回显，实际音量曲线还待单独测量。
- 损坏的 FLAC 使验收程序按预期以退出码 1 结束。现行播放器和日常快捷方式仍使用既有构建。本次没有作主播放器首声对照。
- 旧回归复测中，播放状态线协议与无缝通知工具已修复并通过。Core 库已恢复构建。本机未跟踪的 `CoreBoundaryRegression` 仍引用已变化的旧会话类型，保留其编译失败记录。

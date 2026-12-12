# audio-host 播放控制测试清单（方案 A / A2 验收用）

> 日期：2026-12-12。所有参数名**均从 ECHO 源码核准**（`native/audio-engine/JsonRpcProtocol.cpp`
> 与 `native/audio-host/src/{main,AudioDaemon}.cpp`），不是猜的。
>
> 传输方式：`--defer-device-open --rpc-stdin-fd 0 --rpc-stdout-fd 1`（日志走 fd 2）。
> 协议：JSON-RPC 2.0，**一行一个 JSON**；有 `id` = 对命令的响应，无 `id` 有 `method` = 推送事件。

---

## 0. 怎么测

**最省事的办法**：用已提交的验收工具，它会自动跑完 §1 的核心流程并打印每步响应：

```
dotnet run --project tools/EchoHostTransportRegression -c Release -p:Platform=x64 ^
  -p:WindowsPackageType=None -- <echo-audio-host.exe 路径> <音频文件>
```

> ⚠ 工具里写死了 `--rpc-stdin-fd 0 --rpc-stdout-fd 1`。
> fd 3/4 在 Windows 上走不通（宿主不自建 fd，CRT 也不会把继承管道变成 fd 3/4）。

**手动测**：用任意能读写子进程标准流的工具，按下面各条发 JSON。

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
| `audio.firstPcm` | 首批 PCM 送达设备 | `operationId` |
| `audio.position` | 播放进度（约每 200ms） | `pos`（帧）/ `bufferedFrames` / `underrunCallbacks` / `underrunFrames` |
| `audio.started` | 已开播 | — |
| `audio.ended` | 自然播完 | — |
| `audio.error` | 出错 | `message` |
| `audio.levelMeter` | 电平表 | 需先 `levelMeter.setInterval` |
| `audio.transitionCommitted` | 无缝/混音切换已提交 | — |
| `ready` | 宿主就绪（无 `method` 字段） | `capabilities` / `sampleRate` / `backend` |

**健康指标**：`audio.position` 里的 `underrunCallbacks` 应为 **0**。持续大于 0 说明欠载（卡顿）。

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
- [ ] 观察 `audio.position` 的 `underrunCallbacks` **保持 0**

**最好也测**（告诉我结果即可）：
- [ ] 连续切 3–5 首，有没有爆音/卡顿
- [ ] 拖动进度条连续快速拖 5 次，会不会卡死
- [ ] 用 FLAC / MP3 / M4A 各试一首（不同编码走不同解码路径）

---

## 6. 已知限制

- **DSD（DSF/DFF）未纳入本清单**：ECHO 有 `DopRingSource` / `NativeDsdRingSource`，
  但我们的 DSD 路径已调通，接管稳定前不动。
- 发布体积问题见 `collab/PLAN-2026-12-12-echo-host-takeover.md`（已定：**自编 FFmpeg**）。

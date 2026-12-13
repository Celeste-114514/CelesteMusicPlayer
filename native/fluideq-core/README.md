# FluidEQ Windows 集成

在本目录执行

```powershell
cmake -S . -B build -A x64
cmake --build build --config Release
ctest --test-dir build -C Release --output-on-failure
```

主项目构建时从 build/Release 复制 DLL。保留上游 LICENSE。源码包缺少生成的 parameters.h，本地表只支持 engine_test 的两个控制项，编号仅限本地版本。实际音乐处理使用 bridge.h 的 feq_music_* 和 FeqChainSettings。独立构建禁用依赖 ONNX 的语音降噪。

## 命名管道

每行一条 JSON，参数直接放在信封顶层。例子如下。

```json
{"kind":"celeste.command","version":1,"requestId":"1","command":"fluidEq","operation":"get"}
{"kind":"celeste.command","version":1,"requestId":"2","command":"fluidEq","operation":"setBand","index":8,"gainDb":6}
{"kind":"celeste.command","version":1,"requestId":"3","command":"fluidEq","operation":"setEffect","effect":"bassPunch","enabled":true,"attack":0.5}
```

- get 返回设置、预设名、available、active、version、meters 和 curve。curve 给出 20 Hz 至 20 kHz 的 201 个 frequency/gainDb 点，仅包括 EQ 和前级。meters 单独返回线性峰值、RMS 与瞬时 LUFS。
- setGlobal 支持 enabled、preampDb、autoNormalize（按频响峰值预留余量）、antiClip。默认关闭。已经走独立宿主的曲目需重新开始播放才切换链路。
- setMode 支持 strength（normal、studio、x2，分别为 1、0.5、2 倍增益）、qMode（constant、proportional、asymmetric）、phaseMode（minimum、linear）和 qualityMode（matched、classic）。
- addBand 必填 frequency，另支持 gainDb、q、enabled。setBand 和 removeBand 使用从零开始的 index。clearBands 清空，reset 恢复默认并保留预设。
- setEffect 使用 effect 指定 get.effects 下的名称，属性同层传入。convolver.path 为本地单声道 WAV 脉冲绝对路径，采样率需与播放一致，最多 524288 帧。
- savePreset、applyPreset、deletePreset 使用 name。同名保存覆盖原预设。状态在 %LOCALAPPDATA%\CelesteMusicPlayer\fluideq_state.json。

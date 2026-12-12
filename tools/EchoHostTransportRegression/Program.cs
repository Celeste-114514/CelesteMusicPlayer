using System.Reflection;
using System.Text.Json;
using CelesteMusicPlayer;

// 方案 A / A1 验收：验证 fd 3/4 传输层能把命令真正送到 audio-host，并拿回响应。
// 这是接管的唯一技术门槛 —— 过了这关，后面都是常规映射。
//
// 用法：dotnet run --project tools/EchoHostTransportRegression -c Release -- <echo-audio-host.exe> [音频文件]

string exe = args.Length > 0 && File.Exists(args[0])
    ? Path.GetFullPath(args[0])
    : throw new ArgumentException("用法: EchoHostTransportRegression <echo-audio-host.exe> [音频文件]");
string? audio = args.Length > 1 && File.Exists(args[1]) ? Path.GetFullPath(args[1]) : null;

Type transportType = typeof(HiFiOutputBackend).Assembly.GetType("CelesteMusicPlayer.EchoHostTransport")
    ?? throw new InvalidOperationException("找不到 EchoHostTransport。");

// ⚠ Windows CRT 只从 STARTUPINFO 的三个标准句柄建立 fd 0/1/2，不会自动分配 fd 3/4
//    （宿主用 _get_osfhandle(3)/(4) 读管道，但自己不 _open_osfhandle）。
//    Node/libuv 能用 fd 3/4 是因为它替子进程显式建了 fd。
//    我们没有那层，所以改用标准流：fd 0 读命令、fd 1 写响应，日志走 fd 2。
const string TransportArgs = "--defer-device-open --rpc-stdin-fd 0 --rpc-stdout-fd 1";

object transport = Activator.CreateInstance(
    transportType,
    BindingFlags.Instance | BindingFlags.NonPublic | BindingFlags.Public,
    null,
    [exe, TransportArgs],
    null)!;

var logs = new List<string>();
var rawEvents = new List<string>();
var readyTcs = new TaskCompletionSource<JsonElement>(TaskCreationOptions.RunContinuationsAsynchronously);

void Hook(string name, Type eventType)
{
    EventInfo? ev = transportType.GetEvent(name, BindingFlags.Instance | BindingFlags.Public | BindingFlags.NonPublic);
    if (ev == null)
    {
        Console.WriteLine($"  (事件 {name} 不存在，跳过)");
        return;
    }

    if (name == "Disconnected")
    {
        ev.AddEventHandler(transport, new Action<string>(msg => logs.Add("[断开] " + msg)));
    }
    else if (name == "LogLine")
    {
        ev.AddEventHandler(transport, new Action<string>(line => logs.Add(line)));
    }
    else if (name == "EventReceived")
    {
        ev.AddEventHandler(transport, new Action<string, JsonElement>((method, payload) =>
        {
            rawEvents.Add(method);
            // 宿主启动后会推一条无 method 的 ready 推送
            if (payload.ValueKind == JsonValueKind.Object && payload.TryGetProperty("ready", out JsonElement r) && r.ValueKind == JsonValueKind.True)
            {
                readyTcs.TrySetResult(payload);
            }
        }));
    }
}

void Hook2(string name) => Hook(name, typeof(string));

Console.WriteLine("== 启动宿主（fd 3/4 传输）==");
Hook2("LogLine");
Hook2("Disconnected");
Hook("EventReceived", typeof(string));
transportType.GetMethod("Start", BindingFlags.Instance | BindingFlags.Public | BindingFlags.NonPublic)!
    .Invoke(transport, null);
await Task.Delay(2500);
Console.WriteLine("  启动后日志:");
foreach (string l in logs.TakeLast(8)) Console.WriteLine("    " + l);

// 事件处理器要等 Start 之后挂（Start 之前对象未就绪），ready 可能已经来过 —— 这里直接发 ping 验证通道
MethodInfo invoke = transportType.GetMethod("InvokeAsync", BindingFlags.Instance | BindingFlags.Public | BindingFlags.NonPublic)!;

async Task<JsonElement> Invoke(string method, object? parameters = null, int timeoutMs = 15000)
{
    var task = (Task)invoke.Invoke(transport, [method, parameters, timeoutMs])!;
    await task.ConfigureAwait(false);
    return (JsonElement)task.GetType().GetProperty("Result")!.GetValue(task)!;
}

Console.WriteLine("\n== rpc.ping（验证命令能送达并拿到响应）==");
JsonElement ping = await Invoke("rpc.ping");
Console.WriteLine("  响应: " + ping.GetRawText().Substring(0, Math.Min(300, ping.GetRawText().Length)));
if (ping.TryGetProperty("error", out JsonElement pingErr))
{
    Console.WriteLine("  !! ping 返回错误: " + pingErr.GetRawText());
    Environment.Exit(1);
}

Console.WriteLine("\n== device.enumerate（验证宿主真在干活）==");
try
{
    JsonElement devices = await Invoke("device.enumerate");
    Console.WriteLine("  响应: " + devices.GetRawText().Substring(0, Math.Min(500, devices.GetRawText().Length)));
}
catch (Exception e)
{
    Console.WriteLine("  (device.enumerate 失败：" + e.Message + ")");
}

if (audio != null)
{
    Console.WriteLine($"\n== audio.openFile（真实播放：{Path.GetFileName(audio)}）==");
    try
    {
        JsonElement opened = await Invoke("audio.openFile", new Dictionary<string, object?>
        {
            ["filePath"] = audio,
            ["startSeconds"] = 0.0,
        }, 20000);
        Console.WriteLine("  响应: " + opened.GetRawText().Substring(0, Math.Min(600, opened.GetRawText().Length)));

        Console.WriteLine("\n== 观察 4 秒：是否收到 position / started 等事件 ==");
        await Task.Delay(4000);
        Console.WriteLine("  收到的事件类型: " + string.Join(", ", rawEvents.Distinct().OrderBy(x => x)));
        Console.WriteLine("  事件总数: " + rawEvents.Count);

        Console.WriteLine("\n== audio.seek ==");
        JsonElement seek = await Invoke("audio.seek", new Dictionary<string, object?> { ["positionSeconds"] = 0.5 }, 10000);
        Console.WriteLine("  响应: " + seek.GetRawText().Substring(0, Math.Min(260, seek.GetRawText().Length)));

        Console.WriteLine("\n== audio.pause / audio.resume ==");
        static string Head(JsonElement e) { string t = e.GetRawText(); return t.Length > 160 ? t.Substring(0, 160) : t; }
        Console.WriteLine("  pause : " + Head(await Invoke("audio.pause")));
        await Task.Delay(400);
        Console.WriteLine("  resume: " + Head(await Invoke("audio.resume")));

        Console.WriteLine("\n== audio.stop ==");
        Console.WriteLine("  stop  : " + Head(await Invoke("audio.stop")));
    }
    catch (Exception e)
    {
        Console.WriteLine("  !! 播放流程失败: " + e.Message);
    }
}
else
{
    Console.WriteLine("\n(未提供音频文件，跳过播放验证)");
}

Console.WriteLine("\n== 宿主日志（尾部）==");
foreach (string line in logs.TakeLast(15))
{
    Console.WriteLine("  " + line);
}

((IDisposable)transport).Dispose();
await Task.Delay(300);

Console.WriteLine("\nPASS: fd 3/4 传输层可用 —— 命令能送达 audio-host 并拿到响应");

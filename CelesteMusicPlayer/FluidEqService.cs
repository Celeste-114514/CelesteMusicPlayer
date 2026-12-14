using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Text.Json;
using System.Text.Json.Nodes;
using NAudio.Wave;

namespace CelesteMusicPlayer;

internal sealed class FluidEqService : IDisposable
{
    private sealed record Param(string Key, double Default, double Min, double Max);
    private sealed record Effect(string Key, Param[] Params);

    // Ordered to match Settings in native/fluideq-core/bridge.h.
    private static readonly Effect[] Schema =
    [
        new("bassForge", [new("driveDb", 6, 0, 24), new("mix", 0.5, 0, 1), new("splitHz", 90, 40, 250)]),
        new("bassPunch", [new("attack", 0.5, 0, 1), new("sustain", 0.2, -1, 1), new("mix", 1, 0, 1), new("splitHz", 110, 40, 250)]),
        new("dimension", [new("width", 1.2, 0, 2), new("decorrelation", 0.1, 0, 1)]),
        new("exciter", [new("drive", 0.4, 0, 1), new("mix", 0.3, 0, 1), new("frequency", 4000, 500, 16000)]),
        new("harmonics", [new("amount", 0.3, 0, 1)]),
        new("analogDiode", [new("texture", 0.5, 0, 0.7)]),
        new("organic", [new("amount", 0.3, 0, 1)]),
        new("dynamics", [new("thresholdDb", -18, -60, 0), new("ratio", 2, 1, 20)]),
        new("compander", [new("mix", 1, 0, 1), new("makeupDb", 0, -12, 12)]),
        new("limiter", [new("ceilingDb", -1, -12, 0), new("releaseMs", 150, 10, 1000)]),
        new("room", [new("sizeM", 6, 2, 30), new("distanceM", 2, 0.5, 10)]),
        new("reverb", [new("mixDb", -18, -60, 0), new("decayS", 1.5, 0.1, 10)]),
        new("convolver", []),
    ];
    private static readonly int[] Frequencies = [25,40,63,100,160,250,400,630,1000,1600,2500,4000,6300,10000,16000];
    private static readonly string FileName = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
        "CelesteMusicPlayer", "fluideq_state.json");
    private static readonly object Control = new();
    private static readonly List<WeakReference<FluidEqService>> Sessions = [];
    private static readonly string? Version = FluidEqNative.Probe(6 + Schema.Sum(e => 1 + e.Params.Length));
    private static string? error;
    private static volatile JsonObject state = Load();
    private static JsonObject Current => state["current"]!.AsObject();
    internal static bool Enabled => Version != null && Flag(Current, "enabled");

    private readonly object audio = new();
    private readonly double[] meters = [0,0,0,0,-120];
    private readonly int rate, channels;
    private volatile FluidEqNative? rack;
    internal bool Active => rack != null;

    private const int FftSize = 2048;
    private const int FftMask = FftSize - 1;
    private const int FftLog2 = 11;
    private static readonly float[] HannWindow = BuildHannWindow();

    private readonly float[] history = new float[FftSize];
    private readonly NAudio.Dsp.Complex[] fftBins = new NAudio.Dsp.Complex[FftSize];
    private readonly int[] binToBar = new int[FftSize / 2];
    private int write;

    private static float[] BuildHannWindow()
    {
        var w = new float[FftSize];
        for (int i = 0; i < FftSize; i++)
            w[i] = (float)(0.5 - 0.5 * Math.Cos(2.0 * Math.PI * i / FftSize));
        return w;
    }

    internal FluidEqService(int sampleRate, int channelCount)
    {
        rate = sampleRate;
        channels = channelCount;
        for (int i = 1; i < FftSize / 2; i++)
        {
            int idx = (int)Math.Floor(80.0 * Math.Log(i * (double)rate / FftSize / 20.0, 1000.0));
            binToBar[i] = (idx >= 0 && idx < 80) ? idx : -1;
        }
        if (channels is not (1 or 2) || rate < 8000 || Version == null) return;
        lock (Control)
        {
            Sessions.RemoveAll(w => !w.TryGetTarget(out _));
            Sessions.Add(new(this));
            try { rack = Prepare(Current); }
            catch (Exception ex) { error = ex.Message; }
        }
    }

    private void Swap(FluidEqNative? next)
    {
        FluidEqNative? previous;
        lock (audio)
        {
            previous = rack;
            rack = next;
            Array.Clear(meters);
            Array.Clear(history);
            meters[4] = -120;
        }
        previous?.Dispose();
    }

    public void Dispose()
    {
        lock (Control)
        {
            Sessions.RemoveAll(w => !w.TryGetTarget(out var s) || s == this);
            Swap(null);
        }
    }

    internal void ProcessInterleaved(float[] buffer, int frames, int sampleRate, int channels)
    {
        if (!Active || channels != this.channels || sampleRate != rate || frames <= 0 || frames > buffer.Length / channels) return;
        lock (audio)
        {
            if (rack == null) return;
            rack.Process(buffer, frames, meters);
            for (int i = Math.Max(0, frames - history.Length); i < frames; i++)
                history[write++ & FftMask] = buffer[i * channels];
        }
    }

    // Only copy samples under the audio lock. FFT runs on the pipe thread using precomputed Hann & bin maps (zero per-call trig/log).
    private double[] Spectrum()
    {
        lock (audio)
        {
            for (int i = 0; i < FftSize; i++)
            {
                fftBins[i].X = history[(write + i) & FftMask] * HannWindow[i];
                fftBins[i].Y = 0f;
            }
        }
        NAudio.Dsp.FastFourierTransform.FFT(true, FftLog2, fftBins);
        var peaks = new double[80];
        for (int i = 1; i < FftSize / 2; i++)
        {
            int index = binToBar[i];
            if (index < 0) continue;
            float re = fftBins[i].X;
            float im = fftBins[i].Y;
            double level = 4.0 * Math.Sqrt(re * re + im * im);
            if (double.IsFinite(level) && level > peaks[index]) peaks[index] = level;
        }
        return peaks;
    }

    private static JsonObject Band(double hz) => new() { ["frequency"] = hz, ["gainDb"] = 0d, ["q"] = 1.4, ["enabled"] = true };

    private static JsonObject Defaults()
    {
        var effects = new JsonObject();
        foreach (var effect in Schema)
        {
            var options = new JsonObject { ["enabled"] = false };
            foreach (var p in effect.Params) options[p.Key] = p.Default;
            effects[effect.Key] = options;
        }
        effects["convolver"]!["path"] = "";
        return new JsonObject
        {
            ["enabled"] = false, ["preampDb"] = 0d, ["autoNormalize"] = false, ["antiClip"] = true,
            ["strength"] = "normal", ["qMode"] = "constant", ["phaseMode"] = "minimum", ["qualityMode"] = "matched",
            ["bands"] = new JsonArray(Frequencies.Select(f => (JsonNode)Band(f)).ToArray()), ["effects"] = effects
        };
    }

    private static JsonObject Load()
    {
        try
        {
            if (File.Exists(FileName))
            {
                var root = JsonNode.Parse(File.ReadAllText(FileName))!.AsObject();
                Decode(root["current"]!.AsObject());
                foreach (var p in root["presets"]!.AsObject()) Decode(p.Value!.AsObject());
                return root;
            }
        }
        catch (Exception ex) { error = ex.Message; }
        return new JsonObject { ["current"] = Defaults(), ["presets"] = new JsonObject() };
    }

    private static bool Flag(JsonObject o, string key) =>
        o[key] is JsonValue v && v.TryGetValue<bool>(out var b) ? b : throw new ArgumentException(key + " 必须为布尔值");

    private static double Number(JsonObject o, string key, double min, double max) =>
        o[key] is JsonValue v && v.TryGetValue<double>(out double x) && x >= min && x <= max
            ? x : throw new ArgumentException($"{key} 必须在 {min} 到 {max} 之间");

    private static int Mode(JsonObject o, string key, params string[] options)
    {
        int index = Array.IndexOf(options, o[key]?.GetValue<string>());
        return index >= 0 ? index : throw new ArgumentException(key + " 可选值 " + string.Join(", ", options));
    }

    private static (double[] Settings, double[] Bands) Decode(JsonObject s)
    {
        Flag(s, "enabled");
        var values = new List<double>
        {
            Number(s,"preampDb",-36,24), Flag(s,"autoNormalize") ? 1 : 0, Flag(s,"antiClip") ? 1 : 0,
            Mode(s,"qMode","constant","proportional","asymmetric") switch { 2 => 3, var n => n },
            Mode(s,"phaseMode","minimum","linear"), Mode(s,"qualityMode","classic","matched")
        };
        foreach (var e in Schema)
        {
            var effect = s["effects"]![e.Key]!.AsObject();
            values.Add(Flag(effect,"enabled") ? 1 : 0);
            foreach (var p in e.Params) values.Add(Number(effect,p.Key,p.Min,p.Max));
        }
        var ir = s["effects"]!["convolver"]!.AsObject();
        if (ir["path"] is not JsonValue file || !file.TryGetValue<string>(out _)) throw new ArgumentException("convolver.path must be a string");
        if (Flag(ir,"enabled") && (ir["path"]?.GetValue<string>() is not string path ||
            !Path.IsPathFullyQualified(path) || path.StartsWith(@"\\") || !path.EndsWith(".wav", StringComparison.OrdinalIgnoreCase)))
            throw new ArgumentException("convolver.path 需要本地 WAV 脉冲文件的完整路径");
        double strength = Mode(s,"strength","normal","studio","x2") switch { 1 => .5, 2 => 2, _ => 1 };
        var bands = s["bands"]!.AsArray();
        if (bands.Count > 64) throw new ArgumentException("最多支持 64 段");
        var output = new List<double>();
        foreach (var node in bands)
        {
            var band = node!.AsObject();
            double hz = Number(band,"frequency",20,20000);
            double gain = Number(band,"gainDb",-24,24);
            double q = Number(band,"q",.1,30);
            if (Flag(band,"enabled")) output.AddRange([hz, gain * strength, q]);
        }
        return (values.ToArray(), output.ToArray());
    }

    private FluidEqNative? Prepare(JsonObject s)
    {
        if (!Flag(s,"enabled")) return null;
        var (settings,bands) = Decode(s);
        float[]? impulse = null;
        var ir = s["effects"]!["convolver"]!.AsObject();
        if (Flag(ir,"enabled"))
        {
            impulse = ReadImpulse(ir, rate);
        }
        return new FluidEqNative(rate,channels,settings,bands,impulse);
    }

    private static float[] ReadImpulse(JsonObject ir, int rate)
    {
        using var reader = new WaveFileReader(ir["path"]!.GetValue<string>());
        if (reader.WaveFormat.Channels != 1 || reader.WaveFormat.SampleRate != rate || reader.SampleCount is < 1 or > 524288)
            throw new ArgumentException($"需要 {rate} Hz 单声道 WAV 脉冲，最多 524288 帧");
        var impulse = new float[reader.SampleCount];
        var samples = reader.ToSampleProvider();
        for (int pos = 0; pos < impulse.Length;)
        {
            int n = samples.Read(impulse,pos,impulse.Length-pos);
            if (n == 0) throw new InvalidDataException("脉冲文件不完整");
            pos += n;
        }
        if (!impulse.All(float.IsFinite)) throw new InvalidDataException("脉冲包含无效采样");
        return impulse;
    }

    private static void Patch(JsonObject target, JsonObject msg, params string[] allowed)
    {
        bool changed = false;
        foreach (var (key,value) in msg)
        {
            if (key is "kind" or "version" or "requestId" or "command" or "operation" or "index" or "effect") continue;
            if (!target.ContainsKey(key) || (allowed.Length > 0 && !allowed.Contains(key)) || value == null)
                throw new ArgumentException("无效参数 " + key);
            target[key] = value.DeepClone();
            changed = true;
        }
        if (!changed) throw new ArgumentException("缺少要设置的参数");
    }

    private static float[]? Change(JsonObject msg, string op, List<FluidEqService> sessions)
    {
        var next = state.DeepClone().AsObject();
        var s = next["current"]!.AsObject();
        var presets = next["presets"]!.AsObject();
        var bands = s["bands"]!.AsArray();
        int Index() => msg["index"] is JsonValue v && v.TryGetValue<int>(out int i) && i >= 0 && i < bands.Count
            ? i : throw new ArgumentException("index 必须为有效的从零开始的频段序号");
        string Name() => msg["name"]?.GetValue<string>().Trim() is { Length: > 0 and <= 80 } name
            ? name : throw new ArgumentException("name 需要 1 到 80 个字符");
        switch (op)
        {
            case "setGlobal": Patch(s,msg,"enabled","preampDb","antiClip","autoNormalize"); break;
            case "setMode": Patch(s,msg,"strength","qMode","phaseMode","qualityMode"); break;
            case "setBand": Patch(bands[Index()]!.AsObject(),msg); break;
            case "addBand":
                var band = Band(Number(msg,"frequency",20,20000));
                Patch(band,msg);
                bands.Add(band);
                break;
            case "removeBand": bands.RemoveAt(Index()); break;
            case "applyCorrection":
                s["enabled"] = true;
                s["preampDb"] = msg["preampDb"]!.DeepClone();
                next.Remove("selectedPreset");
                goto case "replaceBands";
            case "replaceBands":
                s["bands"] = msg["bands"]?.AsArray().DeepClone() ?? throw new ArgumentException("缺少频段");
                break;
            case "clearBands": bands.Clear(); break;
            case "setEffect":
                string key = msg["effect"]?.GetValue<string>() ?? "";
                if (s["effects"]![key] is not JsonObject effect) throw new ArgumentException("未知效果器 " + key);
                Patch(effect,msg);
                break;
            case "reset": next["current"] = s = Defaults(); break;
            case "importConfig":
                if (msg["config"] is not JsonObject config || config["format"]?.GetValue<string>() != "celeste-fluideq-v1"
                    || config["settings"] is not JsonObject settings)
                    throw new ArgumentException("无效的 FluidEQ 方案文件。");
                next["current"] = s = settings.DeepClone().AsObject();
                next.Remove("selectedPreset");
                break;
            case "savePreset": presets[Name()] = s.DeepClone(); break;
            case "deletePreset":
                if (!presets.Remove(Name())) throw new ArgumentException("预设不存在");
                break;
            case "applyPreset":
                next["current"] = s = presets[Name()]?.DeepClone().AsObject() ?? throw new ArgumentException("预设不存在");
                break;
            default: throw new ArgumentException("未知 fluidEq 操作 " + op);
        }
        Decode(s);
        if (op is "savePreset" or "applyPreset") next["selectedPreset"] = Name();
        if (op == "reset" || (op == "deletePreset" && next["selectedPreset"]?.GetValue<string>() == Name()))
            next.Remove("selectedPreset");
        float[]? preview = null;
        if (op == "setEffect" && msg["effect"]?.GetValue<string>() == "convolver" &&
            msg["enabled"]?.GetValue<bool>() == true && msg["path"] != null)
        {
            var samples = ReadImpulse(msg, sessions.LastOrDefault()?.rate ?? 48000);
            preview = new float[256];
            for (int i = 0; i < samples.Length; i++)
            {
                int j = i * preview.Length / samples.Length;
                if (Math.Abs(samples[i]) > Math.Abs(preview[j])) preview[j] = samples[i];
            }
        }
        var prepared = new List<FluidEqNative?>();
        try
        {
            if (op is not ("savePreset" or "deletePreset"))
                foreach (var session in sessions) prepared.Add(session.Prepare(s));
            Directory.CreateDirectory(Path.GetDirectoryName(FileName)!);
            File.WriteAllText(FileName + ".tmp",next.ToJsonString());
            File.Move(FileName + ".tmp",FileName,true);
            state = next;
            error = null;
            for (int i=0;i<prepared.Count;i++)
            {
                sessions[i].Swap(prepared[i]);
                prepared[i] = null;
            }
        }
        finally { foreach (var item in prepared) item?.Dispose(); }
        return preview;
    }

    private static readonly Lazy<OpraService> Opra = new(() => new OpraService());

    internal static async System.Threading.Tasks.Task<object> OpraAsync(JsonElement msg)
    {
        var db = Opra.Value;
        string Read(string key) => msg.GetProperty(key).GetString() ?? "";
        string op = Read("operation");
        var status = await db.EnsureLoadedAsync(op == "opraRefresh").ConfigureAwait(false);
        if (op is "opraInit" or "opraRefresh")
        {
            var history = OpraHistoryStore.Load();
            return new { status, vendors = db.GetTopVendors(), history.Recent, history.Favorites };
        }
        if (op == "opraSearch")
            return new { products = await db.SearchAsync(Read("query"), 200).ConfigureAwait(false) };
        if (op == "opraPresets")
            return new { presets = db.GetEqsForProduct(Read("productId")) };

        var c = db.BuildCorrection(Read("eqId")) ?? throw new ArgumentException("校正曲线不可用，请重新选择");
        var item = new OpraHistoryItem(c.EqId, c.ProductId, c.ProductName, c.VendorName,
            c.Author, c.ImportedBandCount, c.Curve.PreampDb);
        string title = c.VendorName + " " + c.ProductName;
        if (op == "opraFavorite")
            return new { favorite = OpraHistoryStore.ToggleFavorite(item) };
        var bands = c.Curve.Bands.Where(b => b.Enabled)
            .Select(b => new { frequency = b.FrequencyHz, gainDb = b.GainDb, q = b.Q, enabled = true }).ToArray();
        if (op == "opraPreview")
            return new { c.EqId, title, c.Author, c.Details, c.Curve.PreampDb, count = bands.Length, c.Warnings, bands };
        if (op != "opraApply") throw new ArgumentException("未知 OPRA 操作");
        if (bands.Length == 0) throw new ArgumentException("曲线没有启用的频段");
        var result = (JsonObject)Execute(JsonSerializer.SerializeToElement(new {
            operation = "applyCorrection", bands, preampDb = c.Curve.PreampDb
        }));
        OpraHistoryStore.AddRecent(item);
        result["appliedTitle"] = title;
        return result;
    }

    internal static object Execute(JsonElement message)
    {
        lock (Control)
        {
            var msg = JsonNode.Parse(message.GetRawText())!.AsObject();
            string op = msg["operation"]?.GetValue<string>() ?? "get";
            if (op == "exportConfig")
            {
                string? name = msg["name"]?.GetValue<string>();
                var exported = name == null ? Current : state["presets"]![name]
                    ?? throw new ArgumentException("预设不存在。");
                return new { format = "celeste-fluideq-v1", settings = exported.DeepClone() };
            }
            var sessions = new List<FluidEqService>();
            foreach (var w in Sessions) if (w.TryGetTarget(out var session)) sessions.Add(session);
            float[]? preview = null;
            if (op is not ("get" or "meters")) preview = Change(msg,op,sessions);
            var last = sessions.LastOrDefault();
            double[] m = [0,0,0,0,-120];
            if (last != null) lock (last.audio) last.meters.CopyTo(m,0);
            var levels = new { peakL=m[0], peakR=m[1], rmsL=m[2], rmsR=m[3], lufs=m[4] };
            if (op == "meters")
            {
                if (msg["spectrum"]?.GetValue<bool>() == true)
                    return new { levels.peakL, levels.peakR, levels.rmsL, levels.rmsR, levels.lufs,
                        spectrum = last?.Spectrum() ?? Array.Empty<double>() };
                return levels;
            }
            var result = Current.DeepClone().AsObject();
            if (preview != null) result["impulse"] = JsonSerializer.SerializeToNode(preview);
            result["selectedPreset"] = state["selectedPreset"]?.DeepClone();
            result["presets"] = JsonSerializer.SerializeToNode(state["presets"]!.AsObject().Select(p => p.Key).ToArray());
            result["meters"] = JsonSerializer.SerializeToNode(levels);
            result["available"] = Version != null;
            result["active"] = last?.Active == true;
            result["version"] = Version;
            result["error"] = Version == null ? "FluidEQ DLL 缺失或不兼容" : error;
            int rate = last?.rate ?? 48000;
            result["sampleRate"] = rate;
            // linear_phase.h (half kernel) + convolver.cpp (partition).
            result["eqLatencyMs"] = Current["phaseMode"]?.GetValue<string>() == "linear"
                ? Math.Round((16384 / 2 + 512) * 1000.0 / rate, 2) : 0;
            var (settings,bands) = Decode(Current);
            double[] db = Version == null ? [] : FluidEqNative.Curve(rate,settings,bands);
            result["curve"] = JsonSerializer.SerializeToNode(db.Select((gainDb,i) => new { frequency=20*Math.Pow(1000,i/200d), gainDb }));
            return result;
        }
    }
}

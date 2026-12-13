using System;
using System.Diagnostics;
using System.IO;
using System.Threading;
using System.Threading.Tasks;
using NAudio.CoreAudioApi;

namespace CelesteMusicPlayer;

public sealed partial class AudioPlaybackEngine
{
    private sealed class EchoPlayback(EchoHostPlayer player, string path, HiFiOutputBackend.OutputMode mode, int targetSampleRate,
        (double TrackGainDb, double AlbumGainDb, double Peak) replayGainTags)
    {
        internal readonly EchoHostPlayer Player = player;
        internal string Path = path;
        internal readonly HiFiOutputBackend.OutputMode Mode = mode;
        internal readonly int TargetSampleRate = targetSampleRate;
        internal (double TrackGainDb, double AlbumGainDb, double Peak) ReplayGainTags = replayGainTags;
        internal string? NextGaplessPath;
        internal (double TrackGainDb, double AlbumGainDb, double Peak) NextReplayGainTags = (0, 0, 1);
        internal readonly ChainFormatState Format = new() { SharedMode = mode == HiFiOutputBackend.OutputMode.WasapiShared };
        internal readonly TaskCompletionSource<bool> FirstOutput = new(TaskCreationOptions.RunContinuationsAsynchronously);
        internal volatile bool Ready;
        internal bool Ended;
        internal string? Fault;
        internal bool EqActive;
        internal bool ReplayGainActive;
        internal bool HeadroomActive;
        internal bool ChannelBalanceActive;
        internal bool CrossfeedActive;
        internal bool CompressorActive;
        internal bool StereoFieldActive;
        internal bool MatrixActive;
        internal bool RoomCorrectionActive;
    }

    private readonly object _echoGate = new();
    private readonly object _echoCloseGate = new();
    private EchoPlayback? _echo;
    private CancellationTokenSource? _echoRecovery;
    private int _echoStopGeneration;
    internal bool EchoActive => Volatile.Read(ref _echo) is { Ready: true };
    internal HiFiOutputBackend.OutputMode EchoOutputMode => Volatile.Read(ref _echo)?.Mode ?? HiFiOutputBackend.OutputMode.WasapiShared;
    internal string? EchoActualOutputFormat
    {
        get
        {
            var session = Volatile.Read(ref _echo);
            if (session is not { Ready: true }) return null;
            string modeLabel = session.Mode switch
            {
                HiFiOutputBackend.OutputMode.WasapiExclusive => "ECHO · WASAPI 独占",
                HiFiOutputBackend.OutputMode.Asio => "ECHO · ASIO",
                _ => "ECHO · WASAPI 共享"
            };
            int sr = session.Player.SampleRate;
            return sr > 0 ? $"{modeLabel} · {sr}Hz" : modeLabel;
        }
    }
    internal bool EchoEqActive => Volatile.Read(ref _echo)?.EqActive == true;
    internal bool EchoReplayGainActive => Volatile.Read(ref _echo)?.ReplayGainActive == true;
    internal bool EchoChannelBalanceActive => Volatile.Read(ref _echo)?.ChannelBalanceActive == true;
    internal bool EchoCrossfeedActive => Volatile.Read(ref _echo)?.CrossfeedActive == true;
    internal bool EchoCompressorActive => Volatile.Read(ref _echo)?.CompressorActive == true;
    internal bool EchoStereoFieldActive => Volatile.Read(ref _echo)?.StereoFieldActive == true;
    internal bool EchoMatrixActive => Volatile.Read(ref _echo)?.MatrixActive == true;
    internal bool EchoRoomCorrectionActive => Volatile.Read(ref _echo)?.RoomCorrectionActive == true;
    private static bool EchoRequested =>
        Environment.GetEnvironmentVariable("CELESTE_ECHO_SHARED") == "1"
        || Environment.GetEnvironmentVariable("CELESTE_ECHO_NATIVE") == "1"
        || AppSettingsStore.Load().EchoNativePlayback;

    private static bool IsEchoSupportedExtension(string path)
        => Path.GetExtension(path).ToLowerInvariant() is
            ".flac" or ".mp3" or ".m4a" or ".wav" or ".aiff" or ".aif"
            or ".ogg" or ".opus" or ".ape" or ".wv" or ".tta" or ".tak"
            or ".aac" or ".ac3" or ".eac3" or ".caf" or ".au" or ".mka"
            or ".mp2" or ".mpc" or ".amr";

    internal Task<bool> PlayMainTrackAsync(string path, Action<string>? status, double startSeconds, double lengthSeconds,
        bool allowEcho, (double TrackGainDb, double AlbumGainDb, double Peak) replayGainTags)
        => PlayWithGateAsync(path, status, startSeconds, lengthSeconds, CancellationToken.None, allowEcho, replayGainTags);

    private static bool EchoDspCompatible(AppSettingsState settings)
        => settings.CrossfadeMs == 0 && Math.Abs(settings.PlaybackRate - 1) <= 0.001;

    private async Task<bool> TryPlayEchoAsync(string path, int request, ReplayGainState replayGain,
        (double TrackGainDb, double AlbumGainDb, double Peak) replayGainTags, CancellationToken cancellationToken)
    {
        if (!IsEchoSupportedExtension(path)
            || _hifiOut?.IsBypassAll == true
            || !File.Exists(path))
            return false;

        var host = Path.Combine(AppContext.BaseDirectory, "Assets", "echo-host", "echo-audio-host.exe");
        if (!File.Exists(host))
        {
            StartupLog.Write("[ECHO] 候选宿主缺失，使用现有播放路径");
            return false;
        }

        EchoPlayback? session = null;
        bool started = false;
        try
        {
            var appSettings = AppSettingsStore.Load();
            if (!EchoDspCompatible(appSettings))
            {
                StartupLog.Write("[ECHO] 当前 DSP 或播放设置使用现有播放路径");
                return false;
            }

            var mode = _outputMode;
            string modeArg = mode switch
            {
                HiFiOutputBackend.OutputMode.WasapiExclusive => "exclusive",
                HiFiOutputBackend.OutputMode.Asio => "asio",
                _ => "shared"
            };
            string? targetDeviceId = null;
            string? targetDeviceName = null;
            string endpointDisplayName = string.Empty;
            int mixSampleRate = 48000;

            if (mode == HiFiOutputBackend.OutputMode.Asio)
            {
                targetDeviceId = _devicePreference;
                targetDeviceName = _devicePreference;
                endpointDisplayName = string.IsNullOrWhiteSpace(_devicePreference) ? "ASIO 默认驱动" : _devicePreference;
            }
            else
            {
                using var devices = new MMDeviceEnumerator();
                using var endpoint = !string.IsNullOrWhiteSpace(_devicePreference)
                    ? devices.GetDevice(_devicePreference)
                    : devices.GetDefaultAudioEndpoint(DataFlow.Render, Role.Console);
                targetDeviceId = endpoint.ID;
                targetDeviceName = endpoint.FriendlyName;
                endpointDisplayName = endpoint.FriendlyName;
                try
                {
                    int endpointRate = endpoint.AudioClient.MixFormat.SampleRate;
                    if (endpointRate > 0) mixSampleRate = endpointRate;
                }
                catch { }
            }

            StopNativeDsd();
            _hifiOut ??= _backendFactory();
            _hifiOut.Stop();
            StopCore();
            var player = new EchoHostPlayer(host);
            session = new EchoPlayback(player, path, mode, mixSampleRate, replayGainTags);
            session.Format.DeviceEndpointName = endpointDisplayName;
            var owned = session;
            player.PositionChanged += seconds => EchoPosition(owned, seconds);
            player.Ended += () => EchoEnded(owned);
            player.GaplessTrackChanged += (nextPath, nextDuration) => EchoGaplessChanged(owned, nextPath, nextDuration);
            player.ErrorOccurred += error => EchoFailed(owned, error);
            player.Disconnected += error => EchoFailed(owned, error);
            lock (_echoGate)
            {
                if (_disposed || request != _echoStopGeneration)
                {
                    player.Dispose();
                    return false;
                }
                ApplyTrackReplayGain(replayGain, replayGainTags);
                Volatile.Write(ref _echo, owned);
            }

            var timer = Stopwatch.StartNew();
            player.EnsureStarted();
            var curve = EqCurveStore.Load();
            var extra = DspExtraStore.Load();
            var safety = extra.Safety;
            var balance = extra.ChannelBalance;
            var rack = DspRackStore.Load();
            var room = RoomCorrectionStore.Load();
            _hifiOut.SetEqCurve(curve);
            _hifiOut.SetSafety(safety);
            _hifiOut.SetChannelBalance(balance);
            _hifiOut.SetRack(rack);
            _hifiOut.SetRoomCorrection(room);
            float startVolume = mode == HiFiOutputBackend.OutputMode.WasapiShared || SoftwareVolumeEnabled
                ? (float)_userVolume : 1.0f;
            // Apply attenuation and rack modules before opening the device and before the first PCM is submitted.
            using var startup = CancellationTokenSource.CreateLinkedTokenSource(cancellationToken);
            startup.CancelAfter(TimeSpan.FromSeconds(5));
            if (!await player.ConfigureDeviceAsync(modeArg, targetDeviceId, targetDeviceName).WaitAsync(startup.Token).ConfigureAwait(false)
                || !await player.SetVolumeAsync(startVolume).WaitAsync(startup.Token).ConfigureAwait(false)
                || !await UpdateEchoEqAsync(owned, curve).WaitAsync(startup.Token).ConfigureAwait(false)
                || !await UpdateEchoSafetyAsync(owned, safety).WaitAsync(startup.Token).ConfigureAwait(false)
                || !await UpdateEchoChannelBalanceAsync(owned, balance).WaitAsync(startup.Token).ConfigureAwait(false)
                || !await UpdateEchoRackAsync(owned, rack).WaitAsync(startup.Token).ConfigureAwait(false)
                || (room.Enabled && !string.IsNullOrWhiteSpace(room.IrPath)
                    && !await UpdateEchoRoomCorrectionAsync(owned, room).WaitAsync(startup.Token).ConfigureAwait(false))
                || (replayGain.Mode != ReplayGainMode.Off
                    && !await UpdateEchoReplayGainAsync(owned, replayGain).WaitAsync(startup.Token).ConfigureAwait(false))
                || !await player.OpenFileAsync(path, cancellationToken: startup.Token).WaitAsync(startup.Token).ConfigureAwait(false)
                || !await owned.FirstOutput.Task.WaitAsync(startup.Token).ConfigureAwait(false))
            {
                StartupLog.Write("[ECHO 共享] 尚无有效输出，使用现有播放路径 " + (owned.Fault ?? ""));
                return false;
            }

            if (owned.RoomCorrectionActive && player.SampleRate > 0 && player.SampleRate != owned.TargetSampleRate)
            {
                _ = await UpdateEchoRoomCorrectionAsync(owned, room).WaitAsync(startup.Token).ConfigureAwait(false);
            }

            double duration = player.DurationSeconds;
            if (!double.IsFinite(duration) || duration <= 0 || duration >= TimeSpan.MaxValue.TotalSeconds)
                return false;

            lock (_echoGate)
            {
                // Stop, shutdown or an output fault may have arrived during startup.
                if (!ReferenceEquals(_echo, owned) || owned.Fault != null || owned.Ended || request != _echoStopGeneration) return false;
                owned.Format.HasSession = true;
                Duration = TimeSpan.FromSeconds(duration);
                Position = TimeSpan.FromSeconds(Math.Clamp(player.PositionSeconds, 0, duration));
                LastError = null;
                _isPlaying = true;
                owned.Ready = true;
                started = true;
            }
            StartupLog.Write($"[ECHO 共享] 已起播 首次进度={timer.ElapsedMilliseconds}ms 采样率={player.SampleRate}Hz");
            return true;
        }
        catch (OperationCanceledException) when (cancellationToken.IsCancellationRequested)
        {
            throw;
        }
        catch (Exception ex)
        {
            StartupLog.Write("[ECHO 共享] 起播失败，回退：" + ex.Message);
            return false;
        }
        finally
        {
            if (!started && session != null) CloseEcho(session);
        }
    }

    private void EchoPosition(EchoPlayback session, double seconds)
    {
        if (seconds > 0) session.FirstOutput.TrySetResult(true);
        TimeSpan position;
        lock (_echoGate)
        {
            if (!ReferenceEquals(_echo, session) || !session.Ready) return;
            position = TimeSpan.FromSeconds(Math.Clamp(seconds, 0, Duration.TotalSeconds));
            Position = position;
        }
        PositionChanged?.Invoke(position);
    }

    private void EchoEnded(EchoPlayback session)
    {
        session.FirstOutput.TrySetResult(false);
        lock (_echoGate)
        {
            if (!ReferenceEquals(_echo, session) || session.Ended) return;
            session.Ended = true;
            if (!session.Ready || !_isPlaying) return;
            _isPlaying = false;
            Position = Duration;
        }
        try { PlaybackEnded?.Invoke(); }
        finally { _ = Task.Run(() => CloseEcho(session)); }
    }

    internal async Task<bool> PrepareNextEchoSeamlessAsync(string nextPath,
        (double TrackGainDb, double AlbumGainDb, double Peak) nextReplayGainTags,
        CancellationToken cancellationToken = default)
    {
        if (string.IsNullOrWhiteSpace(nextPath)
            || !IsEchoSupportedExtension(nextPath)
            || !File.Exists(nextPath))
        {
            return false;
        }

        EchoPlayback? session;
        lock (_echoGate)
        {
            session = _echo;
            if (session == null || !session.Ready || session.Ended || session.Fault != null) return false;
        }

        await _playGate.WaitAsync(cancellationToken).ConfigureAwait(false);
        try
        {
            lock (_echoGate)
            {
                if (!ReferenceEquals(_echo, session) || !session.Ready || session.Ended || session.Fault != null)
                    return false;
            }
            bool ok = await session.Player.PrepareGaplessAsync(nextPath, cancellationToken).ConfigureAwait(false);
            if (!ok) return false;
            lock (_echoGate)
            {
                if (!ReferenceEquals(_echo, session) || !session.Ready || session.Ended || session.Fault != null)
                    return false;
                session.NextGaplessPath = nextPath;
                session.NextReplayGainTags = nextReplayGainTags;
            }
            return true;
        }
        catch (Exception ex)
        {
            StartupLog.Write("[ECHO 共享] 无缝预载失败：" + ex.Message);
            return false;
        }
        finally
        {
            _playGate.Release();
        }
    }

    private void EchoGaplessChanged(EchoPlayback session, string nextPath, double nextDurationSeconds)
    {
        ReplayGainState? rgToApply = null;
        (double TrackGainDb, double AlbumGainDb, double Peak) tags = (0, 0, 1);
        lock (_echoGate)
        {
            if (!ReferenceEquals(_echo, session) || !session.Ready || session.Ended) return;
            if (!string.IsNullOrWhiteSpace(nextPath)) session.Path = nextPath;
            if (double.IsFinite(nextDurationSeconds) && nextDurationSeconds > 0 && nextDurationSeconds < TimeSpan.MaxValue.TotalSeconds)
            {
                Duration = TimeSpan.FromSeconds(nextDurationSeconds);
            }
            Position = TimeSpan.Zero;
            if (!string.IsNullOrWhiteSpace(session.NextGaplessPath)
                && string.Equals(session.NextGaplessPath, session.Path, StringComparison.OrdinalIgnoreCase))
            {
                tags = session.NextReplayGainTags;
            }
            session.ReplayGainTags = tags;
            session.NextGaplessPath = null;
            session.NextReplayGainTags = (0, 0, 1);
            var rg = ReplayGainStore.Load();
            ApplyTrackReplayGain(rg, tags);
            if (rg.Mode != ReplayGainMode.Off) rgToApply = rg;
        }

        if (rgToApply != null)
        {
            var snapshot = rgToApply.Clone();
            _ = RunEchoCommandAsync(session, _ => UpdateEchoReplayGainAsync(session, snapshot), playing: null);
        }
        SeamlessTrackChanged?.Invoke();
    }

    private void EchoFailed(EchoPlayback session, string error)
    {
        session.FirstOutput.TrySetResult(false);
        bool recover;
        lock (_echoGate)
        {
            if (!ReferenceEquals(_echo, session) || session.Fault != null) return;
            session.Fault = error;
            recover = session.Ready && _isPlaying;
        }
        if (recover) _ = Task.Run(() => RecoverEchoAsync(session));
    }

    // Commands wait behind the current startup. They never target a replacement session.
    private bool QueueEchoCommand(Func<EchoHostPlayer, Task<bool>> command, bool? playing = null)
    {
        var session = Volatile.Read(ref _echo);
        if (session == null) return false;
        _ = RunEchoCommandAsync(session, command, playing);
        return true;
    }

    private bool TrySetEchoReplayGain(ReplayGainState? settings)
    {
        EchoPlayback? session;
        ReplayGainState snapshot = settings?.Clone() ?? new ReplayGainState();
        lock (_echoGate)
        {
            session = _echo;
            if (session == null) return false;
            // Keep the idle legacy backend ready to resume this same track if ECHO disconnects.
            ApplyTrackReplayGain(snapshot, session.ReplayGainTags);
        }

        _ = RunEchoCommandAsync(session, _ => UpdateEchoReplayGainAsync(session, snapshot), playing: null);
        return true;
    }

    private async Task<bool> UpdateEchoReplayGainAsync(EchoPlayback session, ReplayGainState settings)
    {
        if (!await session.Player.SetReplayGainAsync(settings, session.ReplayGainTags).ConfigureAwait(false)) return false;
        session.ReplayGainActive = settings.Mode is ReplayGainMode.Track or ReplayGainMode.Album;
        RefreshEchoDspState(session);
        return true;
    }

    private static void RefreshEchoDspState(EchoPlayback session)
        => session.Format.DspChainActive = session.EqActive
            || session.ReplayGainActive
            || session.HeadroomActive
            || session.ChannelBalanceActive
            || session.CrossfeedActive
            || session.CompressorActive
            || session.StereoFieldActive
            || session.MatrixActive
            || session.RoomCorrectionActive;

    private async Task<bool> UpdateEchoEqAsync(EchoPlayback session, EqCurveState curve)
    {
        if (!await session.Player.SetEqAsync(curve).ConfigureAwait(false)) return false;
        session.EqActive = curve.HasEffect();
        RefreshEchoDspState(session);
        return true;
    }

    private async Task<bool> UpdateEchoSafetyAsync(EchoPlayback session, DspSafetyState safety)
    {
        if (!await session.Player.SetSafetyAsync(safety).ConfigureAwait(false)) return false;
        session.HeadroomActive = safety.AffectsBits;
        RefreshEchoDspState(session);
        return true;
    }

    private async Task<bool> UpdateEchoChannelBalanceAsync(EchoPlayback session, ChannelBalanceState balance)
    {
        if (!await session.Player.SetChannelBalanceAsync(balance).ConfigureAwait(false)) return false;
        session.ChannelBalanceActive = balance.IsActive;
        session.CrossfeedActive = balance.Enabled && balance.CrossfeedEnabled && balance.CrossfeedLevel > 0;
        RefreshEchoDspState(session);
        return true;
    }

    private async Task<bool> UpdateEchoRackAsync(EchoPlayback session, RackState rack)
    {
        if (!await session.Player.SetRackAsync(rack).ConfigureAwait(false)) return false;
        session.CompressorActive = rack.Compressor.IsActive;
        session.StereoFieldActive = rack.StereoField.IsActive;
        session.MatrixActive = rack.Matrix.IsActive;
        RefreshEchoDspState(session);
        return true;
    }

    private async Task<bool> UpdateEchoRoomCorrectionAsync(EchoPlayback session, RoomCorrectionState? room)
    {
        int rate = session.Player.SampleRate > 0 ? session.Player.SampleRate : session.TargetSampleRate;
        if (!await session.Player.SetRoomCorrectionAsync(room, rate).ConfigureAwait(false)) return false;
        session.RoomCorrectionActive = room is { Enabled: true } && !string.IsNullOrWhiteSpace(room.IrPath);
        RefreshEchoDspState(session);
        return true;
    }

    private void QueueEchoEq(EqCurveState? curve)
    {
        var session = Volatile.Read(ref _echo);
        if (session == null) return;
        var snapshot = curve?.Clone() ?? new EqCurveState();
        _ = RunEchoCommandAsync(session, _ => UpdateEchoEqAsync(session, snapshot), null);
    }

    private void QueueEchoSafety(DspSafetyState? safety)
    {
        var session = Volatile.Read(ref _echo);
        if (session == null) return;
        var snapshot = safety?.Clone() ?? DspSafetyState.Default();
        _ = RunEchoCommandAsync(session, _ => UpdateEchoSafetyAsync(session, snapshot), null);
    }

    private void QueueEchoChannelBalance(ChannelBalanceState? balance)
    {
        var session = Volatile.Read(ref _echo);
        if (session == null) return;
        var snapshot = balance?.Clone() ?? ChannelBalanceState.Default();
        _ = RunEchoCommandAsync(session, _ => UpdateEchoChannelBalanceAsync(session, snapshot), null);
    }

    private void QueueEchoRack(RackState? rack)
    {
        var session = Volatile.Read(ref _echo);
        if (session == null) return;
        var snapshot = rack?.Clone() ?? new RackState();
        _ = RunEchoCommandAsync(session, _ => UpdateEchoRackAsync(session, snapshot), null);
    }

    private void QueueEchoRoomCorrection(RoomCorrectionState? room)
    {
        var session = Volatile.Read(ref _echo);
        if (session == null) return;
        var snapshot = room?.Clone() ?? new RoomCorrectionState();
        _ = RunEchoCommandAsync(session, _ => UpdateEchoRoomCorrectionAsync(session, snapshot), null);
    }

    private async Task RunEchoCommandAsync(EchoPlayback session, Func<EchoHostPlayer, Task<bool>> command, bool? playing)
    {
        bool recover = false;
        await _playGate.WaitAsync().ConfigureAwait(false);
        try
        {
            lock (_echoGate)
            {
                if (!ReferenceEquals(_echo, session) || !session.Ready) return;
                if (playing is bool requested) _isPlaying = requested;
                recover = session.Fault != null;
            }
            if (!recover) recover = !await command(session.Player).ConfigureAwait(false);
        }
        catch (Exception ex)
        {
            StartupLog.Write("[ECHO 共享] 控制失败：" + ex.Message);
            recover = true;
        }
        finally
        {
            _playGate.Release();
        }
        if (recover) await RecoverEchoAsync(session).ConfigureAwait(false);
    }

    private async Task RecoverEchoAsync(EchoPlayback session)
    {
        await _playGate.WaitAsync().ConfigureAwait(false);
        CancellationTokenSource? recovery = null;
        try
        {
            double resumeAt;
            lock (_echoGate)
            {
                if (_disposed || !ReferenceEquals(_echo, session) || !session.Ready) return;
                // A paused failed host stays silent. Resume will enter recovery explicitly.
                if (!_isPlaying)
                {
                    session.Fault ??= "播放控制未完成";
                    return;
                }
                resumeAt = Position.TotalSeconds;
                recovery = new CancellationTokenSource();
                _echoRecovery = recovery;
            }

            CloseEcho(session);
            StartupLog.Write($"[ECHO 共享] 回退现有播放路径 位置={resumeAt:F2}s 原因={session.Fault ?? "播放控制失败"}");
            _startCancellation = recovery.Token;
            await PlayFileWithFfmpegCoreAsync(session.Path, resumeAt: TimeSpan.FromSeconds(resumeAt)).ConfigureAwait(false);
        }
        catch (Exception ex)
        {
            if (recovery?.IsCancellationRequested != true) RaiseFailed(ex);
        }
        finally
        {
            if (recovery != null)
            {
                lock (_echoGate)
                {
                    _echoRecovery = null;
                    recovery.Dispose();
                }
                _startCancellation = default;
            }
            _playGate.Release();
        }
    }

    private void ExitEchoForSettingChange()
    {
        if (Volatile.Read(ref _echo) is { } session)
            EchoFailed(session, "实时设置需要现有播放路径");
    }

    private int CancelEchoRecovery()
    {
        lock (_echoGate)
        {
            _echoRecovery?.Cancel();
            return ++_echoStopGeneration;
        }
    }

    private void CloseEcho(EchoPlayback? expected = null)
    {
        lock (_echoCloseGate)
        {
            EchoPlayback? session;
            lock (_echoGate)
            {
                session = _echo;
                if (session == null || (expected != null && !ReferenceEquals(session, expected))) return;
                Volatile.Write(ref _echo, null);
                session.FirstOutput.TrySetResult(false);
                _isPlaying = false;
            }
            session.Player.Dispose();
        }
    }
}

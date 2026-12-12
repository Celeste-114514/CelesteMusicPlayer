using System;
using System.IO;
using CelesteMusicPlayer;
using NAudio.Wave;
using Xunit;

namespace TagEditTests;

public class SharedPlaybackGainTests
{
    [Theory]
    [InlineData(0.25f)]
    [InlineData(0f)]
    public void FirstSamplesAndResumeUseTheSavedGain(float gain)
    {
        string path = Path.Combine(Path.GetTempPath(), "celeste-volume-" + Guid.NewGuid().ToString("N") + ".wav");
        try
        {
            using (var writer = new WaveFileWriter(path, WaveFormat.CreateIeeeFloatWaveFormat(48000, 2)))
            {
                var pcm = new float[48000];
                Array.Fill(pcm, 0.4f);
                writer.WriteSamples(pcm, 0, pcm.Length);
            }

            var output = new FirstBlockOutput();
            using var backend = new HiFiOutputBackend(() => output = new FirstBlockOutput());
            Assert.True(backend.PlayWavAsync(path, HiFiOutputBackend.OutputMode.WasapiShared, initialSharedGain: gain), backend.LastError);
            Assert.Equal(0.4f * gain, output.FirstSample, 5);
            backend.Pause();
            backend.Resume();
            Assert.Equal(0.4f * gain, output.FirstSample, 5);
        }
        finally { File.Delete(path); }
    }

    private sealed class FirstBlockOutput : IWavePlayer
    {
        private IWaveProvider? _source;
        public event EventHandler<StoppedEventArgs>? PlaybackStopped;
        public PlaybackState PlaybackState { get; private set; }
        public WaveFormat OutputWaveFormat => _source!.WaveFormat;
        public float Volume { get; set; } = 1f;
        public float FirstSample { get; private set; } = float.NaN;
        public void Init(IWaveProvider waveProvider) => _source = waveProvider;
        public void Play()
        {
            var bytes = new byte[4096];
            if (_source!.Read(bytes, 0, bytes.Length) >= sizeof(float))
                FirstSample = BitConverter.ToSingle(bytes);
            PlaybackState = PlaybackState.Playing;
        }

        public void Pause() => PlaybackState = PlaybackState.Paused;
        public void Stop()
        {
            PlaybackState = PlaybackState.Stopped;
            PlaybackStopped?.Invoke(this, new StoppedEventArgs());
        }
        public void Dispose() => Stop();
    }
}

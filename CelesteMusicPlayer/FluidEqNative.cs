using System;
using System.Runtime.InteropServices;
using Microsoft.Win32.SafeHandles;

namespace CelesteMusicPlayer;

internal sealed unsafe class FluidEqNative : SafeHandleZeroOrMinusOneIsInvalid
{
    private const string Lib = "fluideq_dsp.dll";
    private const CallingConvention C = CallingConvention.Cdecl;
    [DllImport(Lib, CallingConvention = C)] private static extern uint feq_core_abi_version();
    [DllImport(Lib, CallingConvention = C)] private static extern IntPtr feq_core_version();
    [DllImport(Lib, CallingConvention = C)] private static extern int feq_music_size();
    [DllImport(Lib, CallingConvention = C)] private static extern IntPtr feq_music_create(int rate, int channels, double[] settings, double[] bands, int count, float[]? ir, int taps);
    [DllImport(Lib, CallingConvention = C)] private static extern void feq_music_destroy(IntPtr rack);
    [DllImport(Lib, CallingConvention = C)] private static extern void feq_music_process(FluidEqNative rack, float* data, int frames, double* meters);
    [DllImport(Lib, CallingConvention = C)] private static extern void feq_music_curve(int rate, double[] settings, double[] bands, int count, [Out] double[] db);

    // dsp.h exposes planar telemetry and sparse parameter writes. The music
    // adapter above uses the resolved chain for actual EQ and effects.
    [StructLayout(LayoutKind.Sequential)]
    internal struct Config { public uint Abi, Revision, Count; public double* Values; }
    [StructLayout(LayoutKind.Sequential)]
    internal struct Telemetry
    {
        public uint Abi;
        public ulong Sequence, Frames;
        public uint Revision, Latency;
        public float PeakL, PeakR;
        public double P50, P99;
        public ulong Xruns, Drops, Repairs;
    }
    [DllImport(Lib, CallingConvention = C)] internal static extern IntPtr feq_engine_create(uint rate, uint channels, uint block);
    [DllImport(Lib, CallingConvention = C)] internal static extern void feq_engine_destroy(IntPtr engine);
    [DllImport(Lib, CallingConvention = C)] internal static extern int feq_engine_prepare_config(IntPtr engine, in Config config);
    [DllImport(Lib, CallingConvention = C)] internal static extern int feq_engine_commit_prepared_config(IntPtr engine);
    [DllImport(Lib, CallingConvention = C)] internal static extern int feq_engine_set_parameter(IntPtr engine, uint id, int index, double value, uint revision);
    [DllImport(Lib, CallingConvention = C)] internal static extern void feq_engine_process_planar(IntPtr engine, float** input, float** output, uint frames);
    [DllImport(Lib, CallingConvention = C)]
    [return: MarshalAs(UnmanagedType.I1)]
    internal static extern bool feq_engine_try_read_telemetry(IntPtr engine, out Telemetry telemetry);

    internal static string? Probe(int size)
    {
        try
        {
            if (!NativeLibrary.TryLoad(System.IO.Path.Combine(AppContext.BaseDirectory, Lib), out var module)) return null;
            try
            {
                foreach (string name in new[] { "create", "destroy", "curve", "process" })
                    if (!NativeLibrary.TryGetExport(module, "feq_music_" + name, out _)) return null;
                return feq_core_abi_version() == 1 && feq_music_size() == size * sizeof(double)
                    ? Marshal.PtrToStringUTF8(feq_core_version()) : null;
            }
            finally { NativeLibrary.Free(module); }
        }
        catch (Exception) { return null; }
    }

    internal FluidEqNative(int rate, int channels, double[] settings, double[] bands, float[]? impulse) : base(true)
    {
        SetHandle(feq_music_create(rate, channels, settings, bands, bands.Length / 3, impulse, impulse?.Length ?? 0));
        if (IsInvalid) throw new InvalidOperationException("FluidEQ 初始化失败");
    }

    internal static double[] Curve(int rate, double[] settings, double[] bands)
    {
        double[] db = new double[201];
        feq_music_curve(rate, settings, bands, bands.Length / 3, db);
        return db;
    }

    internal void Process(float[] data, int frames, double[] meters)
    {
        fixed (float* samples = data)
        fixed (double* output = meters)
            feq_music_process(this, samples, frames, output);
    }

    protected override bool ReleaseHandle() { feq_music_destroy(handle); return true; }
}

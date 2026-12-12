"""Compare FFmpeg WAV generation with the first 200 ms of piped PCM."""

import argparse
import hashlib
from pathlib import Path
import statistics
import subprocess
import tempfile
import time


def compare(ffmpeg, directory, extension, encoder, attempts):
    source = directory / f"source.{extension}"
    wave = directory / "decoded.wav"
    base = [str(ffmpeg), "-hide_banner", "-nostdin", "-loglevel", "error", "-y"]
    subprocess.run(
        base + [
            "-f", "lavfi", "-i", "sine=frequency=437:sample_rate=44100:duration=300",
            "-ac", "2", "-c:a", encoder, str(source)
        ],
        check=True,
    )
    transcode = base + [
        "-i", str(source), "-vn", "-c:a", "pcm_f32le", "-ar", "48000", "-ac", "2"
    ]
    wav_times = []
    first_batch_times = []
    for _ in range(attempts):
        started = time.perf_counter()
        subprocess.run(transcode + [str(wave)], check=True)
        wav_times.append((time.perf_counter() - started) * 1000)

        started = time.perf_counter()
        with subprocess.Popen(transcode + ["-f", "f32le", "pipe:1"], stdout=subprocess.PIPE) as decoder:
            # 200 ms of 48 kHz stereo 32-bit float samples.
            data = decoder.stdout.read(76_800)
            first_batch_times.append((time.perf_counter() - started) * 1000)
            digest = hashlib.sha256(data)
            for chunk in iter(lambda: decoder.stdout.read(65_536), b""):
                digest.update(chunk)
            if decoder.wait() or len(data) != 76_800:
                raise RuntimeError(f"PCM pipe failed for {extension}")

        to_raw = base + ["-i", str(wave), "-c:a", "copy", "-f", "f32le", "pipe:1"]
        with subprocess.Popen(to_raw, stdout=subprocess.PIPE) as reader:
            expected = hashlib.file_digest(reader.stdout, "sha256").digest()
            if reader.wait() or expected != digest.digest():
                raise RuntimeError(f"Decoded PCM differs for {extension}")

    print(
        f"{extension}: WAV {statistics.median(wav_times):.1f} ms, "
        f"first 200 ms of PCM {statistics.median(first_batch_times):.1f} ms. "
        f"PCM hashes matched in all {attempts} runs.",
        flush=True,
    )


def main():
    default_ffmpeg = Path(__file__).resolve().parents[1] / "CelesteMusicPlayer/Assets/ffmpeg/ffmpeg.exe"
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--ffmpeg", type=Path, default=default_ffmpeg)
    parser.add_argument("--attempts", type=int, default=5)
    args = parser.parse_args()
    if args.attempts < 1:
        parser.error("--attempts must be positive")
    if not args.ffmpeg.is_file():
        parser.error("FFmpeg executable was not found")
    with tempfile.TemporaryDirectory(prefix="celeste-pcm-perf-") as temp:
        for extension, encoder in [("m4a", "aac"), ("flac", "flac")]:
            compare(args.ffmpeg.resolve(), Path(temp), extension, encoder, args.attempts)


if __name__ == "__main__":
    main()

#!/usr/bin/env python3
"""Run a small, repeatable Qwen3-TTS MLX evaluation on an Apple Silicon Mac."""

from __future__ import annotations

import argparse
import json
import resource
import time
import wave
from pathlib import Path

import mlx.core as mx
from mlx_audio.tts.generate import generate_audio
from mlx_audio.tts.utils import load_model


SAMPLES = [
    ("zh_narration", "Chinese", "Vivian", "床前明月光，疑是地上霜。"),
    ("zh_dialogue", "Chinese", "Vivian", "“你到家了吗？”她问。“快了，路上有点堵。”"),
    (
        "zh_mixed_terms",
        "Chinese",
        "Vivian",
        "打开 EPUB 之后，AI Reader 会依次朗读 sentence ID、PDF page 和 chapter title。",
    ),
    ("en_narration", "English", "Ryan", "On a quiet evening, let's continue reading chapter two."),
]


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--model",
        default="mlx-community/Qwen3-TTS-12Hz-0.6B-CustomVoice-8bit",
    )
    parser.add_argument("--output-dir", type=Path, default=Path("build/mac-tts-evaluation"))
    args = parser.parse_args()

    if not mx.metal.is_available():
        raise SystemExit("MLX Metal is unavailable; run this evaluator on Apple Silicon macOS.")

    args.output_dir.mkdir(parents=True, exist_ok=True)
    load_started = time.perf_counter()
    model = load_model(args.model)
    load_seconds = time.perf_counter() - load_started
    mx.reset_peak_memory()

    results = []
    for sample_id, language, voice, text in SAMPLES:
        generation_started = time.perf_counter()
        succeeded = generate_audio(
            text=text,
            model=model,
            voice=voice,
            lang_code=language,
            output_path=str(args.output_dir),
            file_prefix=sample_id,
            audio_format="wav",
            stt_model=None,
            verbose=False,
        )
        generation_seconds = time.perf_counter() - generation_started
        output_file = args.output_dir / f"{sample_id}_000.wav"
        if not succeeded or not output_file.exists():
            raise RuntimeError(f"Generation failed for sample {sample_id}.")
        with wave.open(str(output_file), "rb") as audio:
            duration_seconds = audio.getnframes() / audio.getframerate()
            sample_rate = audio.getframerate()
        results.append(
            {
                "id": sample_id,
                "language": language,
                "voice": voice,
                "generation_seconds": round(generation_seconds, 3),
                "audio_seconds": round(duration_seconds, 3),
                "real_time_factor": round(generation_seconds / duration_seconds, 3),
                "sample_rate": sample_rate,
                "output_file": str(output_file),
            }
        )

    peak_rss = resource.getrusage(resource.RUSAGE_SELF).ru_maxrss
    results_document = {
        "model": args.model,
        "load_seconds": round(load_seconds, 3),
        "mlx_peak_memory_gib": round(mx.get_peak_memory() / (1024**3), 3),
        "process_peak_rss_gib": round(peak_rss / (1024**3), 3),
        "samples": results,
        "notes": "Timing and memory are local measurements; judge pronunciation and voice quality by listening.",
    }
    print(json.dumps(results_document, ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()

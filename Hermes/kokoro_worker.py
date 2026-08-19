#!/usr/bin/env python3
"""
Kokoro TTS persistent worker for Roger.

Reads JSON requests from stdin, generates WAV audio via Kokoro-82M,
and writes the audio data to stdout in a framed binary protocol.

Protocol:
  - Request (stdin): one JSON line per request
    {"id": "<uuid>", "text": "...", "voice": "am_michael", "speed": 1.0}
  - Response (stdout): binary frame
    [4 bytes magic: "ROGR"]
    [16 bytes: request UUID as bytes]
    [1 byte: status (0=ok, 1=error)]
    [4 bytes: error message length (uint32 big-endian)]  (if status=1, followed by message bytes)
    [4 bytes: payload length (uint32 big-endian)]       (if status=0, followed by WAV bytes)
  - Control (stdin): "EXIT\n" shuts down the worker
"""

import os
import sys

# Save real stdout file descriptor (fd 1) to a private descriptor for binary IPC communication ONLY
ipc_stdout_fd = os.dup(1)
ipc_stdout = os.fdopen(ipc_stdout_fd, "wb")

# Redirect OS file descriptor 1 to file descriptor 2 (stderr) at system call level FIRST
# BEFORE any libraries are loaded, ensuring no C/C++ or library output ever hits descriptor 1.
os.dup2(2, 1)
sys.stdout = sys.stderr

import json
import struct
import io
import time
import traceback
import warnings

# Suppress library output verbosity
os.environ["HF_HUB_DISABLE_SYMLINKS_WARNING"] = "1"
os.environ["TRANSFORMERS_VERBOSITY"] = "error"
os.environ["PYTHONWARNINGS"] = "ignore"
warnings.filterwarnings("ignore")

def main():
    # Set up espeak-ng
    try:
        import espeakng_loader
        espeakng_loader.make_library_available()
    except Exception:
        pass  # espeak-ng is optional for basic English; main G2P doesn't require it

    # Import Kokoro
    from kokoro import KPipeline
    import soundfile as sf
    import numpy as np

    # Initialize pipeline lazily on first request
    default_voice = os.environ.get("KOKORO_VOICE", "am_michael")
    default_speed = float(os.environ.get("KOKORO_SPEED", "1.0"))
    lang_code = os.environ.get("KOKORO_LANG", "a")

    pipeline = None

    def get_pipeline():
        nonlocal pipeline
        if pipeline is None:
            pipeline = KPipeline(lang_code=lang_code)
        return pipeline

    def generate_audio(text, voice, speed):
        """Generate WAV audio bytes from text."""
        p = get_pipeline()
        all_audio = []
        gen = p(text, voice=voice, speed=speed)
        for _, _, audio in gen:
            all_audio.append(audio)
        if not all_audio:
            raise ValueError("No audio generated")
        combined = np.concatenate(all_audio)
        buf = io.BytesIO()
        sf.write(buf, combined, 24000, format="WAV")
        return buf.getvalue()

    def send_response(req_id, status, payload):
        """Send a framed response to IPC stdout."""
        try:
            req_uuid = bytes.fromhex(req_id.replace("-", ""))
        except (ValueError, AttributeError):
            req_uuid = b"\x00" * 16

        header = b"ROGR" + req_uuid + struct.pack(">B", status)
        ipc_stdout.write(header)

        if status == 0:
            payload_bytes = payload if isinstance(payload, bytes) else b""
            ipc_stdout.write(struct.pack(">I", len(payload_bytes)))
            ipc_stdout.write(payload_bytes)
        else:
            msg = payload if isinstance(payload, str) else str(payload)
            msg_bytes = msg.encode("utf-8")
            ipc_stdout.write(struct.pack(">I", len(msg_bytes)))
            ipc_stdout.write(msg_bytes)

        ipc_stdout.flush()

    # Main loop
    for line in sys.stdin:
        line = line.strip()
        if not line:
            continue
        if line == "EXIT":
            break

        try:
            req = json.loads(line)
        except json.JSONDecodeError as e:
            print(f"[kokoro_worker] Invalid JSON: {e}", file=sys.stderr)
            continue

        req_id = req.get("id", "")
        text = req.get("text", "")
        voice = req.get("voice", default_voice)
        speed = float(req.get("speed", default_speed))

        if not text.strip():
            send_response(req_id, 0, b"")
            continue

        try:
            t0 = time.time()
            wav_bytes = generate_audio(text, voice, speed)
            t1 = time.time()
            print(f"[kokoro_worker] Generated {len(wav_bytes)} bytes for request {req_id[:8]}... in {t1-t0:.2f}s", file=sys.stderr)
            send_response(req_id, 0, wav_bytes)
        except Exception as e:
            traceback.print_exc(file=sys.stderr)
            send_response(req_id, 1, str(e))

    print("[kokoro_worker] Shutting down.", file=sys.stderr)


if __name__ == "__main__":
    main()

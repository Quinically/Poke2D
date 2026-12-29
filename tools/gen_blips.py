#!/usr/bin/env python3
"""Generate tiny dialogue blip WAVs (one per speaker voice) into assets/audio/."""
import math, os, struct, wave

OUT = "assets/audio"
os.makedirs(OUT, exist_ok=True)
SR = 22050


def blip(name, freq, dur=0.045, harmonics=(1.0, 0.3)):
    frames = int(SR * dur)
    with wave.open(os.path.join(OUT, name), "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        for i in range(frames):
            t = i / SR
            env = math.exp(-t * 55.0)
            v = sum(h * math.sin(2 * math.pi * freq * (j + 1) * t) for j, h in enumerate(harmonics))
            v = max(-1.0, min(1.0, v)) * env * 0.45
            w.writeframes(struct.pack("<h", int(v * 32767)))


blip("blip_professor.wav", 420)
blip("blip_you.wav", 760)
blip("blip_sign.wav", 320, harmonics=(1.0, 0.15))
blip("blip_home.wav", 540)
print("blips:", sorted(os.listdir(OUT)))

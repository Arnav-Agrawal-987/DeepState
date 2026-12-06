"""Synthesises every sound and music loop in assets/audio from scratch, so the game ships no
third-party audio. Pure Python (no numpy). Deterministic: the same script makes the same files.

    python tools/make_audio.py

Music loops are rendered with a tail that is folded back onto the start, so they loop seamlessly.
"""
import math
import os
import random
import struct
import wave

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "assets", "audio")
SFX_RATE = 22050
MUSIC_RATE = 32000
TAU = 2.0 * math.pi


# --- helpers -------------------------------------------------------------------------------------

def note(name: str) -> float:
    """Frequency of a note such as 'D3' or 'Bb2'."""
    names = {"C": 0, "C#": 1, "Db": 1, "D": 2, "D#": 3, "Eb": 3, "E": 4, "F": 5, "F#": 6, "Gb": 6,
             "G": 7, "G#": 8, "Ab": 8, "A": 9, "A#": 10, "Bb": 10, "B": 11}
    pitch, octave = name[:-1], int(name[-1])
    midi = 12 * (octave + 1) + names[pitch]
    return 440.0 * 2 ** ((midi - 69) / 12.0)


def buffer(seconds: float, rate: int) -> list:
    return [0.0] * int(seconds * rate)


def add(target: list, source: list, start: int, gain: float = 1.0, wrap: bool = False) -> None:
    n = len(target)
    for i, value in enumerate(source):
        j = start + i
        if j >= n:
            if not wrap:
                break
            j %= n
        target[j] += value * gain


def lowpass(samples: list, cutoff: float, rate: int) -> list:
    a = 1.0 - math.exp(-TAU * cutoff / rate)
    out, y = [], 0.0
    for x in samples:
        y += a * (x - y)
        out.append(y)
    return out


def highpass(samples: list, cutoff: float, rate: int) -> list:
    low = lowpass(samples, cutoff, rate)
    return [x - l for x, l in zip(samples, low)]


def envelope(n: int, rate: int, attack: float, decay: float) -> list:
    a = max(1, int(attack * rate))
    return [min(1.0, i / a) * math.exp(-max(0, i - a) / (decay * rate)) for i in range(n)]


def noise(n: int, rng: random.Random) -> list:
    return [rng.uniform(-1.0, 1.0) for _ in range(n)]


def finish(samples: list, peak: float = 0.89, fade: float = 0.008, rate: int = SFX_RATE) -> list:
    """Soft-limit and normalise, with a short fade at each end so nothing pops."""
    top = max(1e-9, max(abs(x) for x in samples))
    out = [math.tanh(1.4 * x / top) / math.tanh(1.4) * peak for x in samples]
    edge = int(fade * rate)
    for i in range(min(edge, len(out) // 2)):
        out[-1 - i] *= i / edge
        out[i] *= min(1.0, i / max(1, edge // 8))
    return out


def finish_music(samples: list, rms: float = 0.15) -> list:
    """Normalise a loop by loudness rather than peak, then soft-clip the peaks. No fades: it loops."""
    level = math.sqrt(sum(x * x for x in samples) / len(samples))
    return [math.tanh(x * rms / level * 1.3) / 1.3 for x in samples]


def write(name: str, samples: list, rate: int) -> None:
    os.makedirs(OUT, exist_ok=True)
    path = os.path.join(OUT, name + ".wav")
    with wave.open(path, "wb") as f:
        f.setnchannels(1)
        f.setsampwidth(2)
        f.setframerate(rate)
        f.writeframes(b"".join(struct.pack("<h", int(max(-1.0, min(1.0, x)) * 32767)) for x in samples))
    print("%-14s %6.2fs  %s" % (name, len(samples) / rate, path))


# --- instruments ---------------------------------------------------------------------------------

def tone(freq: float, seconds: float, rate: int, partials=((1, 1.0),), attack=0.005, decay=0.4,
         vibrato=0.0, tremolo=0.0) -> list:
    n = int(seconds * rate)
    env = envelope(n, rate, attack, decay)
    out = []
    for i in range(n):
        t = i / rate
        f = freq * (1.0 + vibrato * math.sin(TAU * 5.0 * t))
        v = sum(g * math.sin(TAU * f * k * t) for k, g in partials)
        if tremolo:
            v *= 1.0 - tremolo * (0.5 + 0.5 * math.sin(TAU * 4.5 * t))
        out.append(v * env[i])
    return out


def vibes(freq: float, seconds: float, rate: int) -> list:
    """A soft vibraphone: a sine with a quiet fourth partial and motor tremolo."""
    return tone(freq, seconds, rate, partials=((1, 1.0), (4, 0.12), (10, 0.02)), attack=0.004, decay=0.9, tremolo=0.35)


def pad(freqs: list, seconds: float, rate: int, cutoff: float, rng: random.Random) -> list:
    """Detuned saw-like voices, slow attack and release, darkened by a low-pass filter."""
    n = int(seconds * rate)
    out = [0.0] * n
    for freq in freqs:
        for detune in (-0.004, 0.0, 0.005):
            f = freq * (1.0 + detune)
            phase = rng.random()
            for i in range(n):
                p = (phase + f * i / rate) % 1.0
                out[i] += (2.0 * p - 1.0) * 0.5 + math.sin(TAU * p) * 0.5
    out = lowpass(lowpass(out, cutoff, rate), cutoff * 1.5, rate)
    fade = int(min(1.2, seconds / 3) * rate)
    for i in range(n):
        g = min(1.0, i / fade, (n - i) / fade)
        out[i] *= g / (3.0 * len(freqs))
    return out


def pluck(freq: float, seconds: float, rate: int, rng: random.Random, damping: float = 0.996) -> list:
    """Karplus-Strong string: a muted bass or guitar."""
    period = max(2, int(rate / freq))
    line = [rng.uniform(-1, 1) for _ in range(period)]
    out = []
    for i in range(int(seconds * rate)):
        value = line[i % period]
        line[i % period] = damping * 0.5 * (value + line[(i + 1) % period])
        out.append(value)
    return out


def click(rate: int, rng: random.Random, body: float = 1800.0, length: float = 0.035, gain: float = 1.0) -> list:
    """A typewriter key: a sharp noise transient plus a short resonant knock."""
    n = int(length * rate)
    hit = highpass(noise(n, rng), 1200, rate)
    out = []
    for i in range(n):
        t = i / rate
        out.append(gain * (hit[i] * math.exp(-t / 0.004) * 0.8 + math.sin(TAU * body * t) * math.exp(-t / 0.008) * 0.6))
    return out


def bell(freq: float, seconds: float, rate: int) -> list:
    """A small carriage-return bell: inharmonic partials, quick strike."""
    return tone(freq, seconds, rate, partials=((1, 1.0), (2.76, 0.5), (5.4, 0.25), (8.9, 0.1)), attack=0.001, decay=0.35)


# --- sound effects -------------------------------------------------------------------------------

def make_sfx() -> None:
    r = SFX_RATE
    rng = random.Random(7)

    write("click", finish(click(r, rng), 0.6), r)

    # Paper: a folder flap, band-limited noise with a quick swell and a second smaller rustle.
    n = int(0.32 * r)
    rustle = lowpass(highpass(noise(n, rng), 600, r), 5000, r)
    env = [0.0] * n
    for i in range(n):
        t = i / r
        env[i] = math.exp(-((t - 0.05) / 0.035) ** 2) + 0.5 * math.exp(-((t - 0.17) / 0.05) ** 2)
    write("paper", finish([a * b for a, b in zip(rustle, env)], 0.5), r)

    # Stamp: a rubber stamp hitting a desk; low thump, a knock, a little paper slap.
    n = int(0.28 * r)
    thump = tone(95, 0.28, r, partials=((1, 1.0), (2.1, 0.3)), attack=0.001, decay=0.06)
    slap = lowpass(noise(n, rng), 2500, r)
    out = [thump[i] + slap[i] * math.exp(-i / r / 0.012) * 0.7 for i in range(n)]
    add(out, click(r, rng, body=420, length=0.05, gain=0.6), 0)
    write("stamp", finish(out, 0.8), r)

    # Advance day: a run of keys, then the carriage-return bell.
    out = buffer(0.95, r)
    t = 0.0
    for k in range(7):
        add(out, click(r, rng, body=rng.uniform(1500, 2300), gain=rng.uniform(0.6, 1.0)), int(t * r))
        t += rng.uniform(0.045, 0.085)
    add(out, lowpass(noise(int(0.12 * r), rng), 1800, r), int((t + 0.02) * r), 0.15)
    add(out, bell(1760, 0.6, r), int((t + 0.1) * r), 0.7)
    write("advance", finish(out, 0.75), r)

    # Success: two soft vibraphone notes, a rising fourth.
    out = buffer(1.4, r)
    add(out, vibes(note("A5"), 1.2, r), 0)
    add(out, vibes(note("D6"), 1.1, r), int(0.12 * r), 0.9)
    write("success", finish(out, 0.55), r)

    # Failure: a muted low minor second, felt more than heard.
    out = buffer(0.9, r)
    add(out, tone(note("D3"), 0.8, r, partials=((1, 1.0), (2, 0.3), (3, 0.1)), attack=0.004, decay=0.22), 0)
    add(out, tone(note("Eb3"), 0.8, r, partials=((1, 0.7), (2, 0.2)), attack=0.004, decay=0.2), int(0.03 * r))
    write("failure", finish(lowpass(out, 900, r), 0.6), r)

    # Phone: two short bursts of an old bell telephone (a fast-struck pair of bells).
    out = buffer(1.25, r)
    for burst in (0.0, 0.62):
        for k in range(int(0.42 * 20)):
            t0 = burst + k / 20.0
            add(out, bell(880 if k % 2 else 1046, 0.12, r), int(t0 * r), 0.5)
    write("phone", finish(lowpass(out, 3500, r), 0.55), r)

    # Crisis: a dark swelling cluster with a low hit, like a brass section leaning in.
    out = buffer(2.6, r)
    hit = tone(note("D2"), 2.4, r, partials=((1, 1.0), (2, 0.5), (3, 0.3), (4, 0.2)), attack=0.01, decay=0.9)
    add(out, hit, 0, 0.8)
    swell = pad([note("D3"), note("Eb3"), note("A3"), note("C4")], 2.5, r, 1400, rng)
    add(out, swell, 0, 2.2)
    write("crisis", finish(out, 0.8), r)

    # Victory: a rising D major arpeggio settling on a held chord.
    out = buffer(3.6, r)
    for k, name in enumerate(["D4", "F#4", "A4", "D5"]):
        add(out, vibes(note(name), 3.0, r), int(k * 0.14 * r), 0.8)
    add(out, pad([note("D3"), note("F#3"), note("A3"), note("D4")], 3.3, r, 1800, rng), int(0.4 * r), 2.0)
    write("victory", finish(out, 0.75), r)

    # Defeat: a falling minor line that slows down like a tape stopping.
    out = buffer(3.2, r)
    for k, name in enumerate(["A4", "F4", "D4", "A3"]):
        add(out, vibes(note(name), 2.2, r), int(k * 0.32 * r), 0.8)
    add(out, pad([note("D3"), note("F3"), note("A3")], 3.0, r, 900, rng), 0, 1.8)
    stop = []
    position = 0.0
    while position < len(out) - 2:
        i = int(position)
        frac = position - i
        stop.append(out[i] * (1 - frac) + out[i + 1] * frac)
        progress = len(stop) / len(out)
        position += max(0.15, 1.0 - max(0.0, progress - 0.55) * 1.8)
    write("defeat", finish(stop[: int(3.2 * r)], 0.7), r)


# --- music ---------------------------------------------------------------------------------------

def make_calm() -> None:
    """Night Desk: 72 BPM, 16 bars of D minor (i - VI - iv - V), drone pad, bass, vibraphone, hiss."""
    r = MUSIC_RATE
    rng = random.Random(11)
    beat = 60.0 / 72.0
    bars = 16
    length = int(bars * 4 * beat * r)
    out = [0.0] * length
    chords = [("D", ["D3", "F3", "A3", "C4"]), ("Bb", ["Bb2", "D3", "F3", "A3"]),
              ("G", ["G2", "Bb2", "D3", "F3"]), ("A", ["A2", "C#3", "E3", "G3"])]
    bass_notes = {"D": "D2", "Bb": "Bb1", "G": "G1", "A": "A1"}
    # Sparse vibraphone figures, in eighth notes from the start of each two-bar chord.
    figures = [
        [(0, "A4"), (3, "F4"), (6, "D5"), (11, "C5"), (13, "A4")],
        [(0, "F4"), (4, "D5"), (7, "A4"), (12, "F4")],
        [(1, "D5"), (4, "Bb4"), (8, "G4"), (11, "F4"), (14, "D4")],
        [(0, "E4"), (3, "C#5"), (6, "A4"), (10, "G4"), (13, "E4")],
    ]
    for section in range(bars // 2):
        name, tones = chords[section % 4]
        start = int(section * 8 * beat * r)
        add(out, pad([note(t) for t in tones], 8 * beat + 1.5, r, 700, rng), start, 0.9, wrap=True)
        for half in range(4):
            b = pluck(note(bass_notes[name]), 2 * beat + 0.5, r, rng, 0.997)
            add(out, lowpass(b, 500, r), start + int(half * 2 * beat * r), 0.55, wrap=True)
        if section >= 1:  # let the first chord breathe
            for eighth, pitch in figures[section % 4]:
                if section >= 4 and eighth in (3, 4):
                    continue  # vary the second time through
                add(out, vibes(note(pitch), 2.4, r), start + int(eighth * beat / 2 * r), 0.32, wrap=True)
    # Brushes on the offbeats in the second half, very quiet.
    for k in range(bars * 4 // 2, bars * 4):
        brush = lowpass(highpass(noise(int(0.09 * r), rng), 3000, r), 9000, r)
        brush = [x * math.exp(-i / r / 0.03) for i, x in enumerate(brush)]
        add(out, brush, int((k + 0.5) * beat * r), 0.05, wrap=True)
    hiss = lowpass(highpass(noise(length, rng), 2000, r), 7000, r)
    add(out, hiss, 0, 0.012)
    write("music_calm", finish_music(out), r)


def make_tense() -> None:
    """Crisis Room: 96 BPM, 16 bars alternating D minor and E flat over a D pedal, pulsing eighths,
    a heartbeat kick, a ticking clock and a tremolo cluster."""
    r = MUSIC_RATE
    rng = random.Random(23)
    beat = 60.0 / 96.0
    bars = 16
    length = int(bars * 4 * beat * r)
    out = [0.0] * length
    harmony = [["D3", "F3", "A3"], ["Eb3", "G3", "Bb3"], ["D3", "F3", "A3"], ["C3", "Eb3", "G3"]]
    for section in range(bars // 2):
        start = int(section * 8 * beat * r)
        chord = harmony[section % 4]
        cluster = pad([note(t) for t in chord] + [note("D4")], 8 * beat + 1.0, r, 1100, rng)
        cluster = [x * (0.75 + 0.25 * math.sin(TAU * 6.0 * i / r)) for i, x in enumerate(cluster)]
        add(out, cluster, start, 0.8, wrap=True)
    # The ostinato: muted low D eighths, accent on the beat.
    for k in range(bars * 8):
        pitch = "D2" if (k // 32) % 2 == 0 or k % 8 not in (6, 7) else "Eb2"
        s = pluck(note(pitch), 0.25, r, rng, 0.985)
        add(out, lowpass(s, 650, r), int(k * beat / 2 * r), 0.55 if k % 2 == 0 else 0.35, wrap=True)
    # Heartbeat on 1 and the "and" of 1; ticking clock on every beat.
    for b in range(bars * 4):
        if b % 4 == 0:
            for offset, gain in ((0.0, 0.7), (0.22, 0.45)):
                kick = tone(55, 0.3, r, partials=((1, 1.0), (2, 0.2)), attack=0.002, decay=0.07)
                add(out, kick, int((b * beat + offset) * r), gain, wrap=True)
        add(out, click(r, rng, body=3200, length=0.02, gain=0.5), int(b * beat * r), 0.18, wrap=True)
    hiss = lowpass(highpass(noise(length, rng), 2000, r), 7000, r)
    add(out, hiss, 0, 0.012)
    write("music_tense", finish_music(out), r)


if __name__ == "__main__":
    make_sfx()
    make_calm()
    make_tense()

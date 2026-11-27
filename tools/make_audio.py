"""Build the game's sounds and music into assets/sfx and assets/music.

- Gunshots, explosions, dog bark, cat meow and both music tracks are synthesised here
  (numpy + scipy), so they are ours with no licence strings attached.
- Footsteps, impacts, UI clicks, soldier callouts and jingles are Kenney's CC0 packs
  (kenney.nl), copied from KENNEY_DIR if it exists.
Writes assets/sounds.gd listing every sound by key. Needs ffmpeg for OGG encoding.

Run from the project root:  python3 tools/make_audio.py [path-to-kenney-mirror]
"""
import glob
import os
import shutil
import subprocess
import sys
import wave

import numpy as np
from scipy import signal

ROOT = os.path.join(os.path.dirname(__file__), "..")
SFX = os.path.join(ROOT, "assets", "sfx")
MUSIC = os.path.join(ROOT, "assets", "music")
KENNEY_DIR = sys.argv[1] if len(sys.argv) > 1 else "/home/claude/ext/kenney.nl"
SR = 44100
rng = np.random.default_rng(11)
sounds = {}   # key -> list of res:// paths


# ---------------- helpers ----------------

def t(sec):
    return np.arange(int(sec * SR)) / SR


def noise(sec):
    return rng.uniform(-1, 1, int(sec * SR))


def env(sec, attack, decay):
    x = t(sec)
    e = np.minimum(1.0, x / max(attack, 1e-4)) * np.exp(-x / decay)
    return e


def lowpass(x, hz, order=2):
    b, a = signal.butter(order, hz / (SR / 2), "low")
    return signal.lfilter(b, a, x)


def highpass(x, hz, order=2):
    b, a = signal.butter(order, hz / (SR / 2), "high")
    return signal.lfilter(b, a, x)


def bandpass(x, lo, hi, order=2):
    b, a = signal.butter(order, [lo / (SR / 2), hi / (SR / 2)], "band")
    return signal.lfilter(b, a, x)


def reverb(x, sec=1.2, mix=0.25, damp=3000):
    ir = noise(sec) * np.exp(-t(sec) / (sec / 5))
    ir = lowpass(ir, damp)
    wet = signal.fftconvolve(x, ir)[: len(x) + len(ir)]
    out = np.zeros(len(wet))
    out[: len(x)] += x
    out += wet / (np.max(np.abs(wet)) + 1e-9) * mix * np.max(np.abs(x))
    return out


def pad(x, sec):
    return np.concatenate([x, np.zeros(int(sec * SR))])


def mix(*parts):
    n = max(len(p) for p in parts)
    out = np.zeros(n)
    for p in parts:
        out[: len(p)] += p
    return out


def norm(x, peak=0.9):
    x = x - np.mean(x)
    return x / (np.max(np.abs(x)) + 1e-9) * peak


def trim(x, floor=0.003):
    loud = np.nonzero(np.abs(x) > floor)[0]
    return x[: loud[-1] + int(0.05 * SR)] if len(loud) else x


def fade_tail(x, sec=0.05):
    n = min(len(x), int(sec * SR))
    x = x.copy()
    x[-n:] *= np.linspace(1, 0, n)
    return x


def write_ogg(x, path, quality=4):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    tmp = path[:-4] + ".wav"
    data = (np.clip(x, -1, 1) * 32767).astype(np.int16)
    with wave.open(tmp, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(data.tobytes())
    subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-i", tmp, "-c:a", "libvorbis", "-q:a", str(quality), path], check=True)
    os.remove(tmp)


def add(key, x, variants=1, quality=4):
    """Write one sound (x may be a function returning a new variant each call)."""
    for i in range(variants):
        data = x() if callable(x) else x
        name = "%s_%d.ogg" % (key, i)
        write_ogg(fade_tail(trim(data)), os.path.join(SFX, name), quality)
        sounds.setdefault(key, []).append("res://assets/sfx/" + name)


# ---------------- synthesised effects ----------------

def gunshot(crack_hz, body_hz, body_dec, tail_dec, thump_hz, thump_amt, length, verb=0.3):
    def make():
        n_crack = highpass(noise(length), crack_hz) * env(length, 0.0005, 0.012)
        body = lowpass(noise(length), body_hz) * env(length, 0.001, body_dec)
        tail = lowpass(noise(length), body_hz * 0.5) * env(length, 0.01, tail_dec) * 0.35
        x = t(length)
        sweep = thump_hz * (1 + 1.5 * np.exp(-x / 0.02))
        thump = np.sin(2 * np.pi * np.cumsum(sweep) / SR) * env(length, 0.001, 0.08) * thump_amt
        s = mix(n_crack * 0.7, body, tail, thump) * rng.uniform(0.9, 1.0)
        return norm(reverb(s, 0.9, verb, 2500))
    return make


def explosion():
    L = 2.6
    crack = highpass(noise(L), 1500) * env(L, 0.001, 0.03)
    boom = lowpass(noise(L), 400, 3) * env(L, 0.005, 0.45)
    rumble = lowpass(noise(L), 120, 3) * env(L, 0.05, 0.9) * 1.6
    x = t(L)
    thump = np.sin(2 * np.pi * np.cumsum(55 * (1 + 2 * np.exp(-x / 0.05))) / SR) * env(L, 0.002, 0.25) * 1.2
    debris = np.zeros(int(L * SR))
    for _ in range(18):
        at = int(rng.uniform(0.15, 1.6) * SR)
        g = bandpass(noise(0.05), 1500, 5000) * env(0.05, 0.001, 0.01) * rng.uniform(0.05, 0.2)
        debris[at:at + len(g)] += g[: len(debris) - at]
    return norm(reverb(mix(crack * 0.6, boom, rumble, thump, debris), 1.5, 0.3, 1500))


def launcher():
    L = 0.6
    x = t(L)
    thoomp = np.sin(2 * np.pi * np.cumsum(70 + 160 * np.exp(-x / 0.04)) / SR) * env(L, 0.002, 0.12)
    puff = lowpass(noise(L), 900) * env(L, 0.003, 0.08) * 0.8
    hiss = bandpass(noise(L), 2000, 6000) * env(L, 0.05, 0.2) * 0.15
    return norm(reverb(mix(thoomp, puff, hiss), 0.6, 0.2))


def voiced(f0_curve, L, formants, breath=0.15):
    """A harmonic source shaped by formant band-passes (dog bark, cat meow)."""
    phase = 2 * np.pi * np.cumsum(f0_curve) / SR
    src = np.zeros(len(phase))
    for h in range(1, 14):
        src += np.sin(h * phase) / h
    src += noise(L)[: len(src)] * breath
    out = np.zeros(len(src))
    for lo, hi, g in formants:
        out += bandpass(src, lo, hi) * g
    return out


def bark():
    def one(L):
        x = t(L)
        f0 = 340 + 260 * np.exp(-x / 0.03) - 80 * x / L
        e = env(L, 0.004, L / 3)
        return voiced(f0, L, [(500, 900, 1.0), (1100, 1700, 0.8), (2300, 3200, 0.3)], 0.35) * e
    a = one(0.16)
    b = one(0.13)
    gap = np.zeros(int(0.09 * SR))
    return norm(reverb(np.concatenate([a, gap, b * 0.85]), 0.5, 0.15))


def meow():
    L = 0.75
    x = t(L)
    f0 = 520 + 300 * np.sin(np.pi * np.clip(x / L, 0, 1)) ** 1.5 + 12 * np.sin(2 * np.pi * 6 * x)
    e = np.minimum(1, x / 0.06) * np.minimum(1, (L - x) / 0.25)
    s = voiced(f0, L, [(700, 1300, 1.0), (1800, 2800, 0.7), (3200, 4200, 0.3)], 0.08) * e
    return norm(reverb(s, 0.4, 0.1))


# ---------------- music ----------------

NOTE = {"C": 0, "C#": 1, "D": 2, "D#": 3, "E": 4, "F": 5, "F#": 6, "G": 7, "G#": 8, "A": 9, "A#": 10, "B": 11}


def hz(name, octave):
    return 440.0 * 2 ** ((NOTE[name] + 12 * (octave + 1) - 69) / 12)


def pluck(freq, sec, bright=0.5, decay=0.996):
    """Karplus-Strong plucked string: a dusty steel-string guitar."""
    n = int(SR / freq)
    buf = rng.uniform(-1, 1, n) * 0.5
    buf = lowpass(buf, 2000 + 5000 * bright, 1)
    out = np.zeros(int(sec * SR))
    idx = 0
    for i in range(len(out)):
        v = buf[idx]
        nxt = buf[(idx + 1) % n]
        buf[idx] = decay * 0.5 * (v + nxt)
        out[i] = v
        idx = (idx + 1) % n
    return out


def place(track, sound, at_sec, gain=1.0):
    i = int(at_sec * SR)
    if i >= len(track):
        return
    end = min(len(track), i + len(sound))
    track[i:end] += sound[: end - i] * gain


def loopify(x, length):
    """Fold anything past the loop end back onto the start, so the loop is seamless."""
    n = int(length * SR)
    out = x[:n].copy()
    tail = x[n:]
    out[: len(tail)] += tail[: n]
    return out


def drone(freqs, L, cutoff=600, wobble=0.1):
    x = t(L)
    s = np.zeros(len(x))
    for f in freqs:
        for det in (-0.6, 0.0, 0.7):
            s += signal.sawtooth(2 * np.pi * (f + det) * x) * 0.3
    lfo = 0.5 + 0.5 * np.sin(2 * np.pi * wobble * x)
    return lowpass(s, cutoff, 2) * (0.6 + 0.4 * lfo)


def wind(L):
    x = t(L)
    w = bandpass(noise(L), 300, 1400)
    gust = 0.4 + 0.6 * (0.5 + 0.5 * np.sin(2 * np.pi * 0.07 * x + 1.3)) * (0.5 + 0.5 * np.sin(2 * np.pi * 0.19 * x))
    return w * gust


def music_wasteland():
    """Slow, lonely: a dusty guitar over a low drone and wind. A minor, 72 bpm, 16 bars."""
    bpm, bars = 72, 16
    beat = 60 / bpm
    L = bars * 4 * beat
    track = np.zeros(int((L + 4) * SR))
    prog = [("A", "C", "E"), ("F", "A", "C"), ("C", "E", "G"), ("E", "G#", "B"),
            ("A", "C", "E"), ("D", "F", "A"), ("F", "A", "C"), ("E", "G#", "B")]
    for bar in range(bars):
        chord = prog[bar % len(prog)]
        root = chord[0]
        place(track, pluck(hz(root, 2), 3.0, 0.3, 0.998), bar * 4 * beat, 0.7)
        pattern = [0, 1, 2, 1, 2, 1]
        for k, step in enumerate(pattern):
            if rng.random() < 0.12:
                continue
            name = chord[step]
            octv = 3 if step == 0 else 4
            place(track, pluck(hz(name, octv), 2.2, 0.5, 0.996), bar * 4 * beat + k * (4 * beat / 6) + rng.uniform(0, 0.02), 0.45)
        if bar % 4 == 3:   # a high lonely bend at the end of each phrase
            f = hz(chord[1], 5)
            place(track, pluck(f, 2.5, 0.8, 0.997) * 0.5, bar * 4 * beat + 3 * beat, 0.5)
    d = drone([hz("A", 1), hz("E", 2)], L + 4, 500, 0.05) * 0.22
    w = wind(L + 4) * 0.12
    full = reverb(track, 2.5, 0.35, 2500)[: len(track)] + d + w
    return norm(loopify(full, L), 0.75)


def music_tension():
    """Battle: pulsing toms, a low ostinato and stabbing guitar. A minor, 112 bpm, 16 bars."""
    bpm, bars = 112, 16
    beat = 60 / bpm
    L = bars * 4 * beat
    track = np.zeros(int((L + 4) * SR))

    def tom(f, dec=0.25):
        x = t(0.5)
        return np.sin(2 * np.pi * np.cumsum(f * (1 + 0.8 * np.exp(-x / 0.03))) / SR) * env(0.5, 0.002, dec)

    def hat():
        return highpass(noise(0.08), 6000) * env(0.08, 0.001, 0.015)

    roots = ["A", "A", "F", "G", "A", "A", "F", "E"]
    for bar in range(bars):
        b0 = bar * 4 * beat
        for s in range(16):          # sixteenth grid
            at = b0 + s * beat / 4
            if s in (0, 6, 8, 11):
                place(track, tom(55), at, 0.9)
            if s in (4, 12):
                place(track, tom(110, 0.12) + bandpass(noise(0.5), 800, 3000) * env(0.5, 0.001, 0.05) * 0.5, at, 0.5)
            if s % 2 == 1:
                place(track, hat(), at, 0.15)
            if s % 2 == 0:           # ostinato bass
                r = roots[bar % len(roots)]
                f = hz(r, 1) * (2 if s in (6, 14) else 1)
                place(track, pluck(f, 0.4, 0.2, 0.99), at, 0.55)
        if bar % 2 == 1:             # guitar stab
            r = roots[bar % len(roots)]
            for name, o in ((r, 3), (r, 4)):
                place(track, pluck(hz(name, o), 1.2, 0.9, 0.994), b0 + 3.5 * beat, 0.35)
    d = drone([hz("A", 1), hz("D#", 2)], L + 4, 900, 0.25) * 0.12
    full = reverb(track, 1.4, 0.2, 3000)[: len(track)] + d
    return norm(loopify(full, L), 0.8)


# ---------------- Kenney CC0 files ----------------

KENNEY = {
    "swing": ["kenney_rpgaudio/*/knifeSlice.ogg", "kenney_rpgaudio/*/knifeSlice2.ogg"],
    "hit_melee": ["kenney_impactsounds/*/impactPunch_heavy_00[0-2].ogg"],
    "bite": ["kenney_rpgaudio/*/chop.ogg"],
    "step": ["kenney_rpgaudio/*/footstep0[0-9].ogg"],
    "chain": ["kenney_rpgaudio/*/metalLatch.ogg", "kenney_rpgaudio/*/handleCoins.ogg", "kenney_rpgaudio/*/beltHandle1.ogg"],
    "smash": ["kenney_impactsounds/*/impactWood_heavy_00[0-2].ogg"],
    "door_break": ["kenney_impactsounds/*/impactPlank_medium_000.ogg"],
    "ammo": ["kenney_rpgaudio/*/metalClick.ogg", "kenney_rpgaudio/*/handleCoins2.ogg"],
    "gun_pickup": ["kenney_rpgaudio/*/drawKnife1.ogg"],
    "click": ["kenney_uiaudio/*/click1.ogg"],
    "select": ["kenney_uiaudio/*/switch2.ogg"],
    "jingle_win": ["kenney_musicjingles/*/*/jingles_STEEL09.ogg"],
    "jingle_lose": ["kenney_musicjingles/*/*/jingles_STEEL13.ogg"],
}
VOICES = ["war_fire_in_the_hole", "war_get_down", "war_go_go_go", "war_cover_me", "war_target_destroyed",
          "war_medic", "war_look_out", "war_target_engaged", "you_win", "you_lose", "mission_completed",
          "mission_failed", "hurry_up", "round", "1", "2", "3", "go"]


def copy_kenney():
    if not os.path.isdir(KENNEY_DIR):
        print("Kenney mirror not found at %s; skipping its sounds" % KENNEY_DIR)
        return
    for key, pats in KENNEY.items():
        files = sorted(f for p in pats for f in glob.glob(os.path.join(KENNEY_DIR, p)))
        for i, f in enumerate(files):
            name = "%s_%d.ogg" % (key, i)
            shutil.copy(f, os.path.join(SFX, name))
            sounds.setdefault(key, []).append("res://assets/sfx/" + name)
    for sex, tag in (("Male", "m"), ("Female", "f")):
        for v in VOICES:
            f = os.path.join(KENNEY_DIR, "kenney_voiceoverpack", sex, v + ".ogg")
            if os.path.exists(f):
                key = "voice_%s_%s" % (tag, v.replace("war_", ""))
                name = key + ".ogg"
                shutil.copy(f, os.path.join(SFX, name))
                sounds[key] = ["res://assets/sfx/" + name]


# ---------------- build ----------------

if __name__ == "__main__":
    for d in (SFX, MUSIC):
        shutil.rmtree(d, ignore_errors=True)
        os.makedirs(d)
    print("synthesising effects...")
    add("shot_pistol", gunshot(2500, 2200, 0.025, 0.12, 140, 0.4, 0.7, 0.25), 3)
    add("shot_rifle", gunshot(3000, 3000, 0.035, 0.25, 110, 0.6, 1.2, 0.35), 3)
    add("shot_shotgun", gunshot(1800, 1300, 0.07, 0.3, 70, 1.0, 1.2, 0.35), 3)
    add("shot_mg", gunshot(2800, 2600, 0.03, 0.12, 120, 0.5, 0.6, 0.2), 3)
    add("shot_launcher", launcher, 2)
    add("explosion", explosion, 2)
    add("bark", bark, 2)
    add("meow", meow, 1)
    copy_kenney()
    print("composing music...")
    write_ogg(music_wasteland(), os.path.join(MUSIC, "wasteland.ogg"), 3)
    write_ogg(music_tension(), os.path.join(MUSIC, "tension.ogg"), 3)
    with open(os.path.join(ROOT, "assets", "sounds.gd"), "w") as f:
        f.write("extends RefCounted\n## Generated by tools/make_audio.py. Do not edit by hand.\n\nconst SOUNDS := {\n")
        for k in sorted(sounds):
            f.write('\t"%s": [%s],\n' % (k, ", ".join('"%s"' % p for p in sounds[k])))
        f.write("}\n\nconst MUSIC := {\n\t\"wasteland\": \"res://assets/music/wasteland.ogg\",\n\t\"tension\": \"res://assets/music/tension.ogg\",\n}\n")
    print("%d sound keys, %d files" % (len(sounds), sum(len(v) for v in sounds.values())))

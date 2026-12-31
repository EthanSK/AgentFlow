"""Measure each take from the lossless Gong Room packs when vendoring (NumPy only here).

Gongs are inharmonic. Move the strongest sustained resonance to the catalogue median,
keeping the initial strike, higher partials, stereo image and duration.
The app uses the saved parameters and never needs a pitch detector. — GPT-6.3 Astra
"""
import io
import json
from statistics import median
import wave
from zipfile import ZipFile

import numpy as np


def peaks(x):
    # Sum channel powers over overlapping windows, reducing the weight of the attack.
    x = x[: len(x) // 6 * 6].reshape(-1, 6, 2).mean(axis=1)
    amplitude = np.max(abs(x), axis=1)
    onset = np.flatnonzero(amplitude > amplitude.max() * 0.08)[0]
    ring = x[onset + 544 : onset + 24000]
    blocks = np.lib.stride_tricks.sliding_window_view(ring, 2048, axis=0)[::512]
    powers = (abs(np.fft.rfft(blocks * np.hanning(2048), n=8192)) ** 2).sum(axis=1)
    freq = np.fft.rfftfreq(8192, 1 / 8000)
    powers[:, (freq < 40) | (freq > 2400)] = 0
    energy = powers.sum(axis=1)
    keep = energy > energy.max() * 0.004
    spectrum = (powers[keep] / energy[keep, None] ** 0.6).sum(axis=0)
    maxima = np.flatnonzero(
        (spectrum > np.roll(spectrum, 1))
        & (spectrum >= np.roll(spectrum, -1))
        & (spectrum > spectrum.max() * 0.003)
    )
    result = []
    for i in sorted(maxima, key=lambda i: -spectrum[i])[:5]:
        left, middle, right = np.log(spectrum[i - 1 : i + 2] + 1e-18)
        offset = 0.5 * (left - right) / (left + right - 2 * middle)
        result.append(
            ((i + offset) * 8000 / 8192, 10 * np.log10(spectrum[i] / spectrum.max()))
        )
    return result


def gain_db(audio):
    # K-weight the loudest 400 ms at 48 kHz. Keep 3 dB of peak headroom.
    z = np.exp(-2j * np.pi * np.fft.rfftfreq(len(audio)))
    k = (1 - z) ** 2 / (1 - 1.99004745483398 * z + 0.99007225036621 * z**2)
    k *= (1.53512485958697 - 2.69169618940638 * z + 1.19839281085285 * z**2) / (
        1 - 1.69065929318241 * z + 0.73248077421585 * z**2
    )
    weighted = np.fft.irfft(
        np.fft.rfft(audio, axis=0) * k[:, None], n=len(audio), axis=0
    )
    e = np.r_[0, np.cumsum((weighted**2).sum(axis=1))]
    level = -0.691 + 10 * np.log10(np.max(e[19200::2400] - e[:-19200:2400]) / 19200)
    return min(-22 - level, -3 - 20 * np.log10(abs(audio).max()))


def resonance(modes, sibling):
    source = modes[0][0]
    if source > 650:
        # A bright overtone can mask the same lower note heard in the other take.
        source = next(
            (
                f
                for f, db in modes
                if 65 < f < 420 and db > -10 and abs(f - sibling) < sibling * 0.025
            ),
            source,
        )
    return round(float(source), 2)


def recipe(x, modes, source, gain, target):
    width = min(0.18 * source, max(11.0, 0.057 * source))
    main = max((v for p, v in modes if abs(p - source) < width / 2), default=0.0)
    other = max((v for p, v in modes if abs(p - source) >= width / 2), default=-100.0)
    balance = min(1.0, (target / source) ** 0.42, 10 ** ((main - other - 5) / 20))
    # Reference render for the loudness correction. Keep in step with GongPitch.render.
    n = 1 << (len(x) + 23999).bit_length()
    spectrum = np.fft.rfft(x, n=n, axis=0)
    f = np.fft.rfftfreq(n, 1 / 48000.0)
    band = np.exp(-0.5 * ((f - source) / width) ** 4)
    shift = round((target - source) * n / 48000)
    moved = np.roll(spectrum * band[:, None], shift, axis=0)
    if shift < 0:
        moved[shift:] = 0
    else:
        moved[:shift] = 0
    trim = (0.45 + 0.55 * np.clip((f - 32) / 32, 0, 1)) * (
        1 - 0.42 * np.exp(-0.5 * ((f - target) / 17) ** 4)
    )
    if shift == 0:
        # Both median takes already have the right pitch.
        return dict(
            frames=len(x),
            sourceHz=source,
            widthHz=round(width, 5),
            balance=1.0,
            originalDb=gain,
            tunedDb=gain,
        )
    note = np.fft.irfft(moved, n=n, axis=0)[: len(x)]
    rest = np.fft.irfft(spectrum * ((1 - band) * trim)[:, None], n=n, axis=0)[: len(x)]

    # A second resonance can dominate just after the strike even if it
    # decays quickly. Give the sustained note a small lead in that window.
    def strength(signal):
        segment = signal[7200:44640]
        weighted = segment * np.blackman(len(segment))[:, None]
        bins = abs(np.fft.rfft(weighted, n=131072, axis=0)).sum(axis=1)
        return bins[82:10922].max()

    balance = min(balance, 0.94 * strength(note) / max(1e-9, strength(rest)))
    wet = note + balance * rest
    rise = (
        np.sin(np.pi * 0.5 * np.clip((np.arange(len(x)) - 288) / 2304, 0.0, 1.0))[
            :, None
        ]
        ** 2
    )
    correction = gain_db(x * (1 - rise) + wet * rise)
    return dict(
        frames=len(x),
        sourceHz=source,
        widthHz=round(width, 5),
        balance=round(float(balance), 6),
        originalDb=gain,
        tunedDb=round(float(correction), 4),
    )


def read_takes(assets, tracks):
    for track in tracks:
        takes = track["strikes"]
        audio = []
        with ZipFile(assets / "packs" / (track["pack"] + ".zip")) as pack:
            for take in takes:
                with wave.open(io.BytesIO(pack.read(take["file"] + ".wav"))) as wav:
                    if (wav.getframerate(), wav.getnchannels(), wav.getsampwidth()) != (
                        48000,
                        2,
                        2,
                    ):
                        raise ValueError(take["file"])
                    audio.append(
                        np.frombuffer(wav.readframes(wav.getnframes()), "<i2").reshape(
                            -1, 2
                        )
                        / 32768.0
                    )
        yield takes, audio


def generate(assets, tracks, destination):
    # Each recording has equal weight, including V2. The median minimizes
    # total absolute pitch movement and is unaffected by personal favourites.
    measured = {}
    for takes, audio in read_takes(assets, tracks):
        modes = list(map(peaks, audio))
        for i, take in enumerate(takes):
            measured[take["file"]] = modes[i], resonance(modes[i], modes[1 - i][0][0])
    target = round(median(source for _, source in measured.values()), 2)
    strikes = {}
    for takes, audio in read_takes(assets, tracks):
        for take, samples in zip(takes, audio):
            name = take["file"]
            modes, source = measured[name]
            strikes[name] = recipe(
                samples, modes, source, take.get("gainDb", 0), target
            )
    destination.write_text(
        json.dumps(
            dict(version=1, targetHz=target, strikes=strikes),
            allow_nan=False,
            sort_keys=True,
            indent=2,
        )
        + "\n"
    )

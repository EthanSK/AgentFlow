"""Measure each take from the lossless Gong Room packs when vendoring (NumPy only here).

Gongs are inharmonic. Move the strongest sustained resonance to a shared A2,
keeping the initial strike, higher partials, stereo image and duration.
The app uses the saved parameters and never needs a pitch detector. — GPT-6.3 Astra
"""
import io
import json
import wave
from zipfile import ZipFile

import numpy as np

TARGET = 110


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


def recipe(x, modes, sibling, gain):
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
    source = round(float(source), 2)
    width = min(0.18 * source, max(11.0, 0.057 * source))
    main = max((v for p, v in modes if abs(p - source) < width / 2), default=0.0)
    other = max((v for p, v in modes if abs(p - source) >= width / 2), default=-100.0)
    balance = min(1.0, (TARGET / source) ** 0.42, 10 ** ((main - other - 5) / 20))
    # Reference render for the loudness correction. Keep in step with GongPitch.render.
    n = 1 << (len(x) + 23999).bit_length()
    spectrum = np.fft.rfft(x, n=n, axis=0)
    f = np.fft.rfftfreq(n, 1 / 48000.0)
    band = np.exp(-0.5 * ((f - source) / width) ** 4)
    shift = round((TARGET - source) * n / 48000)
    moved = np.roll(spectrum * band[:, None], shift, axis=0)
    if shift < 0:
        moved[shift:] = 0
    else:
        moved[:shift] = 0
    trim = (0.45 + 0.55 * np.clip((f - 32) / 32, 0, 1)) * (
        1 - 0.42 * np.exp(-0.5 * ((f - TARGET) / 17) ** 4)
    )
    wet = np.fft.irfft(
        moved + spectrum * ((1 - band) * trim * balance)[:, None], n=n, axis=0
    )[: len(x)]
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


def generate(assets, tracks, destination):
    strikes = {}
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
        modes = list(map(peaks, audio))
        for i, take in enumerate(takes):
            strikes[take["file"]] = recipe(
                audio[i], modes[i], modes[1 - i][0][0], take.get("gainDb", 0)
            )
    destination.write_text(
        json.dumps(
            dict(version=1, targetHz=TARGET, strikes=strikes),
            allow_nan=False,
            sort_keys=True,
            indent=2,
        )
        + "\n"
    )

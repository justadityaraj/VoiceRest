from pathlib import Path

import numpy as np
import soundfile as sf
from scipy import signal
from scipy.linalg import solve_toeplitz

MODELS = Path.home() / "code" / "voice-app-models"
RATE = 48000
HOP = 480


def read(path):
    x, rate = sf.read(path, dtype="float32")
    if x.ndim != 1 or not np.isfinite(x).all() or len(x) < rate:
        raise ValueError("Expected at least one second of finite mono audio")
    if rate != RATE:
        x = signal.resample_poly(x, RATE, rate)
    return np.ascontiguousarray(x, dtype=np.float32)


def frames(x, hop=HOP):
    return np.pad(x, (0, -len(x) % hop)).reshape(-1, hop)


def rms(x):
    return np.sqrt(np.mean(x * x) + 1e-16)


def coefficients(x):
    window = signal.lfilter([1, -0.96], [1], x) * np.hanning(len(x))
    corr = np.correlate(window, window, "full")[len(x) - 1 : len(x) + 16]
    corr[0] = corr[0] * 1.001 + 1e-10
    return np.r_[1, solve_toeplitz(corr[:-1], -corr[1:])] * 0.994 ** np.arange(17)


def excite(x, source):
    y = signal.lfilter([1], coefficients(x), source)
    y = signal.lfilter([1], [1, -0.96], y)[-len(x):]
    return y * rms(x) / rms(y)


def whisper(x, seed):
    rng = np.random.default_rng(seed)
    speech = signal.resample_poly(x, 1, 3)
    speech = np.pad(speech, (160, 320))
    noise = rng.normal(size=len(speech) + 160)
    result = np.zeros_like(speech)
    for start in range(0, len(speech) - 319, 160):
        section = slice(start, start + 320)
        y = excite(speech[section], noise[start : start + 480])
        result[section] += y * np.hanning(321)[:-1]
    return signal.resample_poly(result[160:], 3, 1)[:len(x)] * 0.5

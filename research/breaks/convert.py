from collections import deque
from statistics import median

import numpy as np
from scipy import signal

from speech import HOP, excite, rms


class LPC:
    hop = HOP
    right = 0

    def __init__(self):
        self.history = np.zeros(2 * HOP)
        self.pitches = deque(maxlen=5)
        self.phase = 0
        self.excitation = np.zeros(480)
        self.rng = np.random.default_rng(84)
        self.previous = None
        self.fade = np.linspace(0, 1, 48, endpoint=False)

    def step(self, x, decisions, render):
        self.history[:HOP] = self.history[HOP:]
        self.history[HOP:] = x
        if decisions[0].hz:
            self.pitches.append(decisions[0].hz)
        hz = median(self.pitches) if self.pitches else 140
        phase = (self.phase + np.arange(1, 161) * hz / 16000) % 1
        self.phase = phase[-1]
        pulse = np.where(phase < 0.45, np.sin(np.pi * phase / 0.45),
                         np.where(phase < 0.62, -2.65 * np.sin(np.pi * (phase - 0.45) / 0.17), 0))
        self.excitation[:-160] = self.excitation[160:]
        self.excitation[-160:] = pulse + self.rng.normal(0, 0.24, len(pulse))
        if not render:
            self.previous = None
            return None
        window = signal.resample_poly(self.history, 1, 3)
        y = excite(window, self.excitation)
        wet = y[-160:]
        wet *= rms(window[-160:]) / rms(wet)
        if self.previous is not None:
            old = excite(self.previous, self.excitation)[-160:]
            wet[:48] = old[:48] * (1 - self.fade) + wet[:48] * self.fade
        self.previous = window
        return signal.resample_poly(wet, 3, 1).astype(np.float32)


class Neural:
    hop = 8 * HOP
    right = 2 * HOP

    def __init__(self, network):
        self.network = network
        self.history = np.zeros(32 * HOP, np.float32)
        self.fade = np.linspace(0, 1, self.right, endpoint=False)
        self.tail = None

    def step(self, x, decisions, render):
        window = np.concatenate((self.history, x))
        self.history[:] = window[self.hop:-self.right]
        if not render:
            self.tail = None
            return None
        source = signal.resample_poly(window, 1, 3)
        y = self.network(source)
        if len(y) < len(source) or len(y) > len(source) + 64:
            raise ValueError(f"Unexpected model duration {len(y)} for {len(source)} samples")
        wet = signal.resample_poly(y[:len(source)], 3, 1)[len(self.history):]
        if self.tail is not None:
            wet[:self.right] = self.tail * (1 - self.fade) + wet[:self.right] * self.fade
        self.tail = wet[self.hop:].copy()
        return wet[:self.hop]


class Mixed(LPC):
    def __init__(self):
        super().__init__()
        self.lowpass = signal.butter(2, 1600, fs=48000, output="sos")
        self.state = np.zeros((len(self.lowpass), 2))

    def step(self, x, decisions, render):
        wet = super().step(x, decisions, render)
        if not render:
            self.state.fill(0)
            return None
        low, self.state = signal.sosfilt(self.lowpass, wet, zi=self.state)
        return (0.65 * x + 0.8 * low).astype(np.float32)


class Split(LPC):
    def __init__(self):
        super().__init__()
        self.lowpass = signal.butter(2, 1600, fs=48000, output="sos")
        self.highpass = signal.butter(2, 1600, btype="highpass", fs=48000, output="sos")
        self.low = np.zeros((len(self.lowpass), 2))
        self.high = np.zeros((len(self.highpass), 2))

    def step(self, x, decisions, render):
        wet = super().step(x, decisions, render)
        high, self.high = signal.sosfilt(self.highpass, x, zi=self.high)
        if not render:
            self.low.fill(0)
            return None
        low, self.low = signal.sosfilt(self.lowpass, wet, zi=self.low)
        return (high + low).astype(np.float32)

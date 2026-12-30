import re

import numpy as np
import pyloudnorm as pyln
from scipy import signal

from speech import MODELS, RATE


def match(x):
    meter = pyln.Meter(RATE)
    level = meter.integrated_loudness(x)
    if not np.isfinite(level):
        raise ValueError("No measurable program loudness")
    y = x * 10 ** ((-23 - level) / 20)
    for _ in range(8):
        if np.max(np.abs(y)) > 0.98:
            y = np.clip(y, -0.98, 0.98)
        measured = meter.integrated_loudness(y)
        if abs(measured + 23) < 0.01:
            return y.astype(np.float32)
        y *= 10 ** ((-23 - measured) / 20)
    raise ValueError("Loudness did not converge")


def edits(reference, words):
    row = list(range(len(words) + 1))
    for i, token in enumerate(reference, 1):
        last, row = row, [i]
        for j, other in enumerate(words, 1):
            row.append(min(row[-1] + 1, last[j] + 1, last[j - 1] + (token != other)))
    return row[-1]


class Recognizer:
    def __init__(self):
        import torch
        import whisper
        from whisper.normalizers import EnglishTextNormalizer

        torch.set_num_threads(5)
        self.model = whisper.load_model(str(MODELS / "small.en.pt"), device="cpu")
        self.normalize = EnglishTextNormalizer()

    def tokens(self, text):
        return self.normalize(re.sub(r"(?<=\d)[.:](?=\d\d\b)", "", text)).split()

    def evaluate(self, x, text):
        audio = signal.resample_poly(x, 1, 3).astype(np.float32)
        result = self.model.transcribe(audio, fp16=False, language="en", temperature=0,
                                      condition_on_previous_text=False)
        reference = self.tokens(text)
        n = edits(reference, self.tokens(result["text"]))
        return dict(words=len(reference), errors=n, wer=n / len(reference), transcript=result["text"])

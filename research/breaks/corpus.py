import io
import tarfile

import numpy as np
import soundfile as sf
from scipy import signal

from speech import MODELS, HOP, read, whisper


def public_inputs():
    root = "LibriSpeech/dev-clean-2/5694/64038/5694-64038"
    with tarfile.open(MODELS / "mini.prefix", mode="r|gz") as data:
        members = {f"{root}-{i:04}.flac": i for i in (2, 3, 4, 10, 15)}
        samples = {}
        for item in data:
            if item.name == f"{root}.trans.txt":
                text = data.extractfile(item).read().decode().splitlines()
            if item.name in members:
                raw = data.extractfile(item).read()
                x, rate = sf.read(io.BytesIO(raw), dtype="float32")
                assert rate == 16000
                samples[members[item.name]] = signal.resample_poly(x, 3, 1)
                if len(samples) == len(members):
                    break
    return samples, text


BREAKS = [(85, 115), (172, 258), (307, 365), (545, 575), (617, 662), (774, 803)]


def material():
    samples, text = public_inputs()
    enrollment = np.concatenate([samples[i] for i in (2, 4, 15)])
    normal = samples[10]
    broken = normal.copy()
    air = whisper(normal, 34)
    for start, end in BREAKS:
        region = slice(start * HOP, end * HOP)
        broken[region] = air[region]
    reference = text[10].split(" ", 1)[1]
    return enrollment, {
        "normal": (normal, reference),
        "synthetic": (broken, reference),
        "demo": (read(MODELS / "wesper-demo" / "sample_whisper.wav"), "mute louder answer"),
    }


SPANS = {
    2: [(102, 136), (141, 189), (363, 398), (470, 514), (563, 605), (712, 766)],
    3: [(84, 122), (136, 188), (191, 220), (296, 325), (373, 440), (538, 586), (610, 650)],
    4: [(78, 119), (238, 277), (416, 446), (508, 570), (732, 786), (825, 872)],
    15: [(40, 66), (148, 190), (310, 342), (354, 383), (580, 607)],
}


def trials():
    samples, _ = public_inputs()
    chunks, labels = [], []
    rng = np.random.default_rng(17)
    for index, intervals in SPANS.items():
        for start, end in intervals:
            voice = samples[index][HOP * start : HOP * end]
            for level in (0.15, 0.5, 1.0):
                x = voice * level
                y = whisper(x, start + len(chunks))
                marks = np.ones(end - start, dtype=int)
                a, b = len(marks) // 3, 2 * len(marks) // 3
                marks[a:b] = 2
                x[a * HOP : b * HOP] = y[a * HOP : b * HOP]
                chunks.append(np.pad(x, (8 * HOP, 0)))
                labels.append(np.pad(marks, (8, 0)))
    x = np.concatenate(chunks)
    x += rng.normal(0, 0.0001, len(x))
    return x, np.concatenate(labels)


def checked_regions():
    _, clips = material()
    for name, label, intervals in [
        ("normal", 1, [(75, 120), (171, 205), (214, 237), (250, 274), (617, 670)]),
        ("demo", 2, [(42, 58), (66, 69), (78, 103), (107, 123), (133, 149), (154, 180)]),
    ]:
        x = clips[name][0]
        labels = np.full(len(x) // HOP, -1)
        for start, stop in intervals:
            labels[start:stop] = label
        start, stop = (6, 26) if name == "normal" else (10, 38)
        labels[start:stop] = 0
        yield x, labels

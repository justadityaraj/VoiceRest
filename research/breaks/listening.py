from pathlib import Path
import secrets
import tempfile

import numpy as np
import pyloudnorm as pyln
import soundfile as sf

from score import match
from speech import RATE, read


def timeline(path, x, states, hz):
    from matplotlib import pyplot as plt
    from matplotlib.colors import ListedColormap
    from matplotlib.patches import Patch
    from matplotlib.ticker import MultipleLocator

    palette = ["#dde4eb", "#00786f", "#de7724"]
    duration = len(x) / RATE
    fig, axes = plt.subplots(3, sharex=True, figsize=(16, 5.2),
                             height_ratios=(2, 1.4, 0.36), layout="constrained")
    fig.suptitle("Where does voicing drop out?", fontsize=19, x=0.055, ha="left")
    wave, pitch, strip = axes
    wave.plot(np.arange(len(x)) / RATE, x, lw=0.4, color="#243855")
    wave.set_ylabel("Amplitude")
    pitch.scatter((np.flatnonzero(hz) + 1) / 100, hz[hz > 0], s=4, color=palette[1])
    pitch.set(ylim=(50, 380), ylabel="Pitch (Hz)")
    for ax in (wave, pitch):
        ax.grid(color="#e3e8ed", lw=0.7)
        ax.set_axisbelow(True)
    strip.imshow(states[None, :], aspect="auto", interpolation="nearest",
                 cmap=ListedColormap(palette), vmin=0, vmax=2, extent=(0, len(states) / 100, 0, 1))
    strip.set(xlim=(0, duration), yticks=[], ylabel="Decision", xlabel="Time (seconds)")
    strip.xaxis.set_major_locator(MultipleLocator(max(1, np.ceil(duration / 30))))
    for ax in axes:
        ax.spines[:].set_visible(False)
    fig.legend(handles=[Patch(color=c, label=t) for c, t in zip(palette, ("Quiet", "Voiced", "Whisper candidate"))],
               loc="upper right", ncol=3, frameon=False)
    fig.savefig(path, dpi=155)
    plt.close(fig)


def kit(folder, parent, scores, case="reading"):
    label = "breaks-test" if case == "reading" else "breaks-reference-test"
    target = parent / label
    if target.exists():
        target = Path(tempfile.mkdtemp(dir=parent, prefix=label + "-"))
    audio = target / "audio"
    audio.mkdir(parents=True)
    meter = pyln.Meter(RATE)

    def errors(method):
        return sum(scores[f"{case}.{method}.{mode}.cpu"]["errors"] for mode in ("always", "switch"))

    ranked = sorted(("mixed", "split", "lpc", "wesper", "knn"), key=errors)
    methods = ranked[:2]
    methods.append(ranked[2] if {"knn", "wesper"}.intersection(methods) else min(("wesper", "knn"), key=errors))
    names = [case] + [f"{case}.{method}.{mode}.cpu"
                      for method in methods for mode in ("always", "switch")]
    secrets.SystemRandom().shuffle(names)
    reference = read(folder / f"{case}.wav")
    key, sheet = [], [
        "# Listening test", "",
        "Play A through G in the audio folder at one comfortable volume. Keep the key closed.",
        "On the first pass, write down any words you miss. On the second, rate each take from 1 (poor) to 5 (excellent).",
        "Mark a click, buzz or sudden change of voice with the time. Use “none” if you hear no glitch.", "",
        "| Take | Understandable | Sounds like a person | Sounds like me | Glitch at switch and time | Missed words |",
        "|---|---|---|---|---|---|",
    ]
    for letter, name in zip("ABCDEFG", names, strict=True):
        path = audio / f"{letter}.wav"
        sf.write(path, match(read(folder / f"{name}.wav")), RATE, subtype="PCM_24")
        y = read(path)
        if len(y) != len(reference) or abs(meter.integrated_loudness(y) + 23) > 0.05:
            raise ValueError(f"Check {letter} length and level")
        key.append(f"{letter}  " + ("Original" if name == case else " ".join(name.split(".")[1:3])))
        sheet.append(f"| {letter} | | | | | |")
    sheet.extend(["", "Which take would you use on a call? What made the difference?", ""])
    (target / "listening.md").write_text("\n".join(sheet))
    (target / "key.txt").write_text("\n".join(key) + "\n")
    return target

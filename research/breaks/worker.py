import json
from pathlib import Path
import sys

from scipy import signal
import soundfile as sf

from convert import LPC, Mixed, Neural, Split
from native import library
from speech import RATE, read
from stream import render


def run(folder, method, device):
    api = library()
    dsp = {"lpc": LPC, "mixed": Mixed, "split": Split}
    if method in dsp:
        factory = dsp[method]
    else:
        import torch
        from networks import Wesper, Neighbors

        torch.set_num_threads(4)
        torch.manual_seed(41)
        network = Wesper(device) if method == "wesper" else Neighbors(device)

        def factory():
            return Neural(network)

    results = {}
    cases = json.loads((folder / "cases.json").read_text())
    for name in cases:
        if method == "knn":
            ref = "reference" if name == "reading" and "reference" in cases else "enrollment"
            bank = signal.resample_poly(read(folder / f"{ref}.wav"), 1, 3)
            network.enroll(bank)
        x = read(folder / f"{name}.wav")
        render(api, factory(), x[:19200], False, device)
        for mode in ("always", "switch"):
            key = f"{name}.{method}.{mode}.{device}"
            y, metrics = render(api, factory(), x, mode == "switch", device)
            sf.write(folder / f"{key}.wav", y, RATE, subtype="FLOAT")
            results[key] = metrics
            print(key, "RTF %.3f, p95 %.1f ms" % (metrics["rtf"], metrics["latency_ms"][1]), flush=True)
    (folder / f"{method}.{device}.json").write_text(json.dumps(results, indent=2))


if __name__ == "__main__":
    run(Path(sys.argv[1]), *sys.argv[2:])

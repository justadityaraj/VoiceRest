import argparse
import json
from pathlib import Path
import subprocess
import sys
import tempfile

import numpy as np
import soundfile as sf

from corpus import BREAKS, material
from detect import benchmark
from listening import kit, timeline
from native import decisions, library
from score import Recognizer, match
from speech import MODELS, RATE, read


def external(path):
    path = Path(path).expanduser().resolve()
    if path.is_relative_to(Path(__file__).resolve().parents[2]):
        raise ValueError("Keep audio and experiment output outside the repository")
    return path


def prepare(folder, api, clip, reference, text):
    enrollment, cases = material()
    sf.write(folder / "enrollment.wav", enrollment, RATE, subtype="FLOAT")
    if reference:
        cases["reference"] = read(reference), text
    if clip:
        cases["reading"] = read(clip), text
    references = {}
    for name, (x, words) in cases.items():
        references[name] = words
        sf.write(folder / f"{name}.wav", x, RATE, subtype="FLOAT")
        if name in ("reference", "reading"):
            timeline(folder / f"{name}.png", x, *decisions(api, x))
    (folder / "cases.json").write_text(json.dumps(references))
    (folder / "detector.json").write_text(json.dumps(benchmark(api), indent=2))


def evaluate(folder, api):
    rec = Recognizer()
    texts = json.loads((folder / "cases.json").read_text())
    results = {name: {} for name in texts}
    for path in sorted(folder.glob("*.*.json")):
        results.update(json.loads(path.read_text()))
    inputs = {name: decisions(api, read(folder / f"{name}.wav"))[0] for name in texts}
    known = np.zeros_like(inputs["normal"], dtype=bool)
    for start, end in BREAKS:
        known[start:end] = True
    for key, metrics in results.items():
        case = key.split(".")[0]
        y = match(read(folder / f"{key}.wav"))
        metrics.update(rec.evaluate(y, texts[case]))
        marked = inputs[case] == 2
        voiced = decisions(api, y)[0] == 1
        if case in ("normal", "synthetic"):
            metrics["break_voiced"] = int(voiced[known].sum())
            metrics["break_frames"] = int(known.sum())
        metrics["marked"] = int(marked.sum())
        metrics["now_voiced"] = int(np.sum(marked & voiced))
        print(key, metrics["errors"], "/", metrics["words"], flush=True)
    (folder / "results.json").write_text(json.dumps(results, indent=2))
    return results


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("clip", nargs="?", type=external)
    parser.add_argument("--reference", type=external)
    parser.add_argument("--text", type=external, default=MODELS / "reading.txt")
    parser.add_argument("--out", type=external)
    args = parser.parse_args()
    saved_reference = MODELS / "reference.txt"
    if args.clip and args.reference is None and saved_reference.is_file():
        args.reference = external(Path(saved_reference.read_text().strip()))
    if args.clip and args.reference and args.clip.samefile(args.reference):
        parser.error("Use a separate reference recording for enrollment")
    text = args.text.read_text() if args.clip or args.reference else ""
    source = args.clip or args.reference
    parent = args.out or (source.parent if source else MODELS)
    parent.mkdir(exist_ok=True, parents=True)
    folder = Path(tempfile.mkdtemp(dir=parent, prefix="breaks-results-"))
    print("Experiment", folder, flush=True)
    api = library()
    prepare(folder, api, args.clip, args.reference, text)
    import torch
    for method in ("lpc", "mixed", "split", "wesper", "knn"):
        devices = ["cpu"]
        if method in ("wesper", "knn") and torch.backends.mps.is_available():
            devices.append("mps")
        for device in devices:
            subprocess.run([sys.executable, Path(__file__).with_name("worker.py"),
                            folder, method, device], check=True)
    results = evaluate(folder, api)
    if source:
        case = "reading" if args.clip else "reference"
        print("Listening folder", kit(folder, source.parent, results, case))


if __name__ == "__main__":
    main()

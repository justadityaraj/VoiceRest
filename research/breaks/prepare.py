import argparse
import hashlib
from pathlib import Path
import subprocess
import tarfile
import tempfile
import time

from speech import MODELS

WESPER = "https://github.com/rkmt/wesper-demo/releases/download/v0.1/"
KNN = "https://github.com/bshall/knn-vc/releases/download/v0.1/"
ASR = "f953ad0fd29cacd07d5a9eda5624af0f6bcf2258be67c92b79389873d91e0872"
FILES = {
    "wesper-demo.tgz": (
        "https://codeload.github.com/rkmt/wesper-demo/tar.gz/25a5b344ac33fb6a55e28f0be6a4b145500e74b5",
        "ba320a29973e9856ca2133b47b64033f63f28dbb2134471ae97b1d6335885859"),
    "knn-vc.tgz": (
        "https://codeload.github.com/bshall/knn-vc/tar.gz/c616845c4e309e24d5927f15adbdf277a3d65358",
        "0b71d050020e373c16a56d6f25425d8865777477bfc4aa17ff4f6a443e0a0f99"),
    "mini.prefix": (
        "https://openslr.trmal.net/resources/31/dev-clean-2.tar.gz",
        "51cccd47dbcc77b239864cc8f0d6aab8855afcaed97ac557523d06797803da6f"),
    "small.en.pt": (f"https://openaipublic.azureedge.net/main/whisper/models/{ASR}/small.en.pt", ASR),
    "model-layer12-450000.pt": (WESPER + "model-layer12-450000.pt", "0d9b74df738b5d6919c2d9d506146085ff9bab9acc81f83bee5127ceef42b37b"),
    "lambda_best.tar": (WESPER + "lambda_best.tar", "1f749a2493a15f1fe7b23472c19c4e4a96141c22407ee6555135eb09a5ac9dc8"),
    "g_00205000": (WESPER + "g_00205000", "983af723cce5a068318445251fa69e5d41224d26c98db2522696d858c89fd3ee"),
    "WavLM-Large.pt": (KNN + "WavLM-Large.pt", "6fb4b3c3e6aa567f0a997b30855859cb81528ee8078802af439f7b2da0bf100f"),
    "prematch_g_02500000.pt": (KNN + "prematch_g_02500000.pt", "f924c7632c6eaf99004386d62293e124419e33582573552a6ae976eb88ed2dd5"),
}


def digest(path):
    with path.open("rb") as f:
        return hashlib.file_digest(f, "sha256").hexdigest()


def source(archive, verify):
    target = archive.with_suffix("")
    with tarfile.open(archive) as data:
        for entry in data:
            if not entry.isfile():
                continue
            path = target.joinpath(*Path(entry.name).parts[1:])
            if not path.resolve().is_relative_to(target.resolve()):
                raise ValueError(entry.name)
            content = data.extractfile(entry).read()
            if not verify and not path.exists():
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_bytes(content)
            if path.read_bytes() != content:
                raise ValueError(f"Unexpected contents in {path}")


def setup(verify):
    MODELS.mkdir(parents=True, exist_ok=True)
    for name, (url, expected) in FILES.items():
        path = MODELS / name
        if not path.exists() and not verify:
            if name == "knn-vc.tgz":
                print("kNN-VC asks you to reflect on software copyright for 10 seconds on first download.")
                print("https://github.com/bshall/knn-vc/blob/master/LICENSE", flush=True)
                time.sleep(10)
            with tempfile.TemporaryDirectory(dir=MODELS) as tmp:
                dest = Path(tmp) / name
                options = ["--range", "0-2097151"] if name == "mini.prefix" else []
                subprocess.run(["curl", "-fL", "--retry", "4", *options, url, "-o", dest], check=True)
                if digest(dest) != expected:
                    raise ValueError(f"Invalid download for {name}")
                dest.rename(path)
        if not path.is_file() or digest(path) != expected:
            raise ValueError(f"Missing or changed {name}. Check the setup instructions.")
        if path.suffix == ".tgz":
            source(path, verify)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--verify", action="store_true")
    setup(parser.parse_args().verify)

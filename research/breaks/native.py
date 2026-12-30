import ctypes as c
from pathlib import Path
import subprocess
import tempfile

import numpy as np

from speech import HOP, RATE, frames


class Decision(c.Structure):
    _fields_ = [("activity", c.c_int), ("hz", c.c_float), ("confidence", c.c_float)]


def library():
    src = Path(__file__).resolve().parents[2] / "Sources/VoiceAudioRT"
    with tempfile.TemporaryDirectory() as temp:
        lib = Path(temp) / "offline.dylib"
        subprocess.run(["clang", "-O3", "-dynamiclib", "-I", src / "include",
                        src / "Chain.c", src / "Detector.c", "-o", lib], check=True)
        api = c.CDLL(str(lib))
    ptr = np.ctypeslib.ndpointer(np.float32, 1, flags="C_CONTIGUOUS")
    api.va_detect_48k.argtypes = [ptr, ptr]
    api.va_detect_48k.restype = Decision
    api.va_chain_create.argtypes = [c.c_double, c.c_float, c.c_bool, c.c_bool]
    api.va_chain_create.restype = c.c_void_p
    api.va_chain_process.argtypes = [c.c_void_p, ptr, ptr, c.c_uint32]
    api.va_chain_process.restype = None
    api.va_chain_delay.argtypes = [c.c_void_p]
    api.va_chain_delay.restype = c.c_uint32
    api.va_chain_destroy.argtypes = [c.c_void_p]
    api.va_chain_destroy.restype = None
    return api


class FrontEnd:
    def __init__(self, api):
        self.api = api
        self.state = np.zeros(240, np.float32)
        self.chain = api.va_chain_create(RATE, 12, False, True)
        if not self.chain:
            raise MemoryError
        self.delay = api.va_chain_delay(self.chain)

    def close(self):
        self.api.va_chain_destroy(self.chain)
        self.chain = None

    def detect(self, block):
        if block.shape != (HOP,):
            raise ValueError("Expected one 10 ms block")
        return self.api.va_detect_48k(self.state, block)

    def gain(self, x):
        y = np.empty_like(x)
        self.api.va_chain_process(self.chain, x, y, len(x))
        return y


def decisions(api, x):
    front = FrontEnd(api)
    try:
        result = [front.detect(block) for block in frames(x)]
        return np.array([r.activity for r in result]), np.array([r.hz for r in result])
    finally:
        front.close()

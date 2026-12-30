from pathlib import Path
import tempfile
import unittest

import numpy as np
import pyloudnorm as pyln
import soundfile as sf

from convert import LPC, Mixed, Neural, Split
from listening import kit
from native import FrontEnd, Decision, decisions, library
from score import edits, match
from speech import HOP, RATE, read
from stream import Switch, render


class TestBreaks(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.api = library()
        cls.tone = (0.02 * np.sin(2 * np.pi * 125 * np.arange(RATE + 37) / RATE)).astype(np.float32)
        cls.noise = np.random.default_rng(1).normal(0, 0.01, RATE + 37).astype(np.float32)

    def test_dry_path(self):
        front = FrontEnd(self.api)
        try:
            expected = front.gain(np.pad(self.tone, (0, front.delay)))[front.delay:]
        finally:
            front.close()
        y, metrics = render(self.api, Mixed(), self.tone, True)
        self.assertEqual(metrics["converted"], 0)
        np.testing.assert_array_equal(expected, y)
        self.assertEqual(metrics["algorithm_ms"], 12)

    def test_crossfade(self):
        switch = Switch()
        air = Decision(2, 0, 0)
        voiced = Decision(1, 125, 1)
        weights = switch.route([air] * 3 + [voiced] * 2)
        np.testing.assert_allclose(weights[HOP-1::HOP], [0, 0.5, 1, 0.5, 0])
        self.assertLessEqual(np.max(np.abs(np.diff(weights))), 1 / (2 * HOP) + 1e-6)

    def test_no_future(self):
        for create in (LPC, Mixed, Split, lambda: Neural(lambda x: x.copy())):
            for switched in (False, True):
                a = self.noise
                converter = create()
                limit = 6 * converter.hop
                b = a.copy()
                b[limit + converter.right:] = 0
                y, _ = render(self.api, converter, a, switched)
                z, _ = render(self.api, create(), b, switched)
                self.assertEqual(len(a), len(y))
                np.testing.assert_array_equal(y[:limit], z[:limit])

    def test_finite_quiet(self):
        for create in (LPC, Mixed, Split):
            x = np.zeros_like(self.tone)
            for switched in (False, True):
                y, _ = render(self.api, create(), x, switched)
                self.assertLess(np.abs(y).max(), 1e-6)

    def test_pitch_hold(self):
        x = np.r_[self.tone[:RATE // 2], self.noise[:RATE // 2]]
        y, _ = render(self.api, LPC(), x, False)
        states, hz = decisions(self.api, y)
        self.assertGreater((states[60:] == 1).mean(), 0.65)
        self.assertAlmostEqual(np.median(hz[60:]), 125, delta=4)

    def test_edits(self):
        self.assertEqual(edits("a b c".split(), "x a c d".split()), 3)
        self.assertEqual(edits([], ["a"]), 1)
        self.assertEqual(edits(["a"], []), 1)

    def test_arguments(self):
        from study import external

        with tempfile.TemporaryDirectory() as tmp:
            self.assertEqual(external(tmp), Path(tmp).resolve())
        self.assertRaises(ValueError, external, __file__)

    def test_kit(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            scores = {}
            sf.write(root / "reading.wav", self.tone, RATE, subtype="FLOAT")
            for method in ("lpc", "mixed", "split", "knn", "wesper"):
                for mode in ("always", "switch"):
                    key = f"reading.{method}.{mode}.cpu"
                    scores[key] = {"errors": 1}
                    sf.write(root / f"{key}.wav", self.noise, RATE, subtype="FLOAT")
            folder = kit(root, root, scores)
            files = sorted((folder / "audio").glob("*.wav"))
            self.assertEqual([f.stem for f in files], list("ABCDEFG"))
            for f in files:
                self.assertAlmostEqual(pyln.Meter(RATE).integrated_loudness(read(f)), -23, delta=0.05)
            self.assertEqual(len((folder / "key.txt").read_text().splitlines()), 7)
            self.assertNotEqual(kit(root, root, scores), folder)
            self.assertRaises(ValueError, match, np.zeros(RATE))


if __name__ == "__main__":
    unittest.main()

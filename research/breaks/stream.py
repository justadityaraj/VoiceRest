import resource
import time

import numpy as np

from native import FrontEnd
from speech import HOP, RATE, rms


class Switch:
    def __init__(self):
        self.mix = 0.0
        self.air = 0
        self.gain = None
        self.ramp = np.arange(1, HOP + 1, dtype=np.float32) / HOP

    def route(self, decisions):
        weights = []
        for d in decisions:
            self.air = self.air + 1 if d.activity == 2 else 0
            target = float(self.air >= 2)
            step = max(-0.5, min(0.5, target - self.mix))
            weights.append(self.mix + self.ramp * step)
            self.mix += step
        return np.concatenate(weights)

    def blend(self, x, wet, mask):
        for offset in range(0, len(x), HOP):
            region = slice(offset, offset + HOP)
            target = np.clip(rms(x[region]) * 10 ** 0.6 / rms(wet[region]), 0.005, 100)
            if self.gain is None:
                self.gain = target
            step = 0.4 * (target - self.gain)
            wet[region] *= self.gain + step * self.ramp
            self.gain += step
        return wet * mask


def render(api, converter, x, switching, device="cpu"):
    front = FrontEnd(api)
    switch = Switch()
    hop, right = converter.hop, converter.right
    delay = front.delay if switching else 0
    source = np.pad(x, (0, (-len(x) % hop) + right))
    count = len(source) - right
    output = np.zeros(count + delay, np.float32)
    costs, gpu, converted, active_costs = [], [], 0, []
    pending_gain = np.ones(delay, np.float32)
    pending_audio = np.zeros(delay, np.float32)
    if device == "mps":
        import torch
        torch.mps.synchronize()
    cpu = time.process_time()
    try:
        for start in range(0, count, hop):
            begin = time.perf_counter()
            window = source[start:start + hop + right]
            block = window[:hop]
            decisions = [front.detect(f) for f in block.reshape(-1, HOP)]
            mask = switch.route(decisions) if switching else None
            active = not switching or bool(mask.any())
            wet = converter.step(window, decisions, active)
            converted += active
            if switching:
                dry = front.gain(block)
                if active:
                    wet = switch.blend(block, wet, mask)
                else:
                    switch.gain = None
                    wet = np.zeros(hop, np.float32)
                gain = np.concatenate((pending_gain, 1 - mask))
                audio = np.concatenate((pending_audio, wet))
                y = dry * gain[:hop] + audio[:hop]
                pending_gain = gain[hop:]
                pending_audio = audio[hop:]
            else:
                y = wet
            output[start:start + hop] = y
            if device == "mps":
                torch.mps.synchronize()
                gpu.append(torch.mps.driver_allocated_memory())
            costs.append(1000 * (time.perf_counter() - begin))
            if active:
                active_costs.append(costs[-1])
        if switching:
            output[count:] = front.gain(np.zeros(delay, np.float32)) * pending_gain + pending_audio
    finally:
        front.close()
    cpu = time.process_time() - cpu
    seconds = len(x) / RATE
    budget = 1000 * hop / RATE
    algorithm = 1000 * (hop + right + delay) / RATE
    queued = 0
    delays = []
    for cost in costs:
        queued = max(0, queued - budget) + cost
        delays.append(algorithm + queued)
    metrics = dict(
        seconds=seconds, chunks=len(costs), converted=converted,
        rtf=sum(costs) / 1000 / seconds, core_pct=100 * cpu / seconds,
        algorithm_ms=algorithm, compute_ms=np.percentile(costs, [50, 95]).tolist(),
        active_compute_ms=np.percentile(active_costs, [50, 95]).tolist() if active_costs else [],
        latency_ms=np.percentile(delays, [50, 95, 100]).tolist(),
        over_budget=sum(c > budget for c in costs),
        peak_mib=resource.getrusage(resource.RUSAGE_SELF).ru_maxrss / 2**20,
        metal_mib=max(gpu, default=0) / 2**20,
    )
    y = output[delay:delay + len(x)]
    if not np.isfinite(y).all():
        raise ValueError("Non-finite samples")
    return y, metrics

import numpy as np

from speech import frames


def features(x):
    history = np.zeros(240)
    for block in frames(x):
        history[:160] = history[80:]
        history[160:] = block.reshape(80, 6).mean(axis=1)
        db = 10 * np.log10(np.mean(block * block) + 1e-14)
        windows = np.lib.stride_tricks.sliding_window_view(history, 128)[::-1]
        ref = windows[0]
        delayed = windows[1:]
        energy = np.sum(delayed * delayed, axis=1)
        dot = delayed @ ref
        distance = np.maximum(energy + ref @ ref - 2 * dot, 0)
        total = np.cumsum(distance)
        yin = np.where(total > 0, 1 - distance * np.arange(1, 113) / np.maximum(total, 1e-30), 0)
        rho = np.max((dot / (np.sqrt(energy * (ref @ ref)) + 1e-16))[21:])
        hnr = 10 * np.log10(np.clip(rho, 0.001, 0.999) / max(1 - rho, 0.001))
        power = abs(np.fft.rfft(history * np.hanning(240))[1:]) ** 2 + 1e-16
        flat = np.exp(np.log(power).mean()) / power.mean()
        yield db, yin[21:].max(), hnr, flat


def compare(x):
    db, confidence, hnr, flat = np.array(list(features(x))).T
    pitch = confidence > 0.64
    spectral = hnr - 12 * flat > 3
    combined = (confidence - 0.64) + 0.035 * (hnr - 3) - 0.4 * flat > 0
    return {
        name: np.where(db < -66, 0, np.where(voiced, 1, 2))
        for name, voiced in zip(("pitch", "spectral", "combined"), (pitch, spectral, combined))
    }


def score(labels, prediction):
    def delay(before, after):
        changes = np.flatnonzero((labels[:-1] == before) & (labels[1:] == after)) + 1
        waits = []
        for start in changes:
            for i in range(start, len(labels)):
                if labels[i] != after:
                    break
                if prediction[i] == after:
                    waits.append(10 * (i + 1 - start))
                    break
        return dict(events=len(changes), misses=len(changes) - len(waits),
                    median_ms=np.median(waits), p95_ms=np.percentile(waits, 95, method="higher").item())

    matrix = np.zeros((3, 3), dtype=int)
    np.add.at(matrix, (labels, prediction), 1)
    return dict(accuracy=np.mean(prediction == labels), confusion=matrix.tolist(),
                onset=delay(1, 2), recovery=delay(2, 1))


def benchmark(api):
    from time import perf_counter
    from corpus import checked_regions, trials
    from native import decisions

    x, labels = trials()
    candidates = compare(x)
    start = perf_counter()
    live, _ = decisions(api, x)
    elapsed = perf_counter() - start
    np.testing.assert_array_equal(live, candidates["pitch"])
    result = {name: score(labels, values) for name, values in candidates.items()}
    result["native_us_per_frame"] = elapsed * 1e6 / len(labels)
    matrix = np.zeros((3, 3), dtype=int)
    for clip, marks in checked_regions():
        predicted, _ = decisions(api, clip)
        keep = np.flatnonzero(marks >= 0)
        np.add.at(matrix, (marks[keep], predicted[keep]), 1)
    result["checked"] = dict(confusion=matrix.tolist(), accuracy=matrix.trace() / matrix.sum())
    return result


if __name__ == "__main__":
    import json
    from native import library

    print(json.dumps(benchmark(library()), indent=2))

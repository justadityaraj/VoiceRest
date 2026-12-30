#include "VoiceAudioRT.h"
#include <math.h>
#include <string.h>

void va_detector_reset(VADetector *detector) {
    memset(detector, 0, sizeof(*detector));
}

VADecision va_detect_48k(VADetector *detector, const float samples[480]) {
    float *history = detector->history;
    memmove(history, history + 80, 160 * sizeof(float));
    float power = 0;
    for (int i = 0; i < 80; i++) {
        float sum = 0;
        for (int j = 0; j < 6; j++) {
            float x = samples[6 * i + j];
            x = isfinite(x) ? fminf(4, fmaxf(-4, x)) : 0;
            power += x * x;
            sum += x;
        }
        history[160 + i] = sum / 6;
    }
    if (power < 480 * 2.5118864e-7f) return (VADecision){VAQuiet, 0, 0};

    const float *recent = history + 112;
    float total = 0, best = 0, previous = 0;
    int period = 0, peak = 0;
    for (int lag = 1; lag <= 112; lag++) {
        float difference = 0;
        for (int i = 0; i < 128; i++) {
            float d = recent[i] - recent[i - lag];
            difference += d * d;
        }
        total += difference;
        float strength = total > 0 ? 1 - lag * difference / total : 0;
        if (lag >= 22 && strength > best) {
            best = strength;
            period = lag;
        }
        if (!peak && lag > 22 && previous > 0.76f && previous > strength) peak = lag - 1;
        previous = strength;
    }
    if (best <= 0.64f) return (VADecision){VAWhispered, 0, best};
    return (VADecision){VAVoiced, 8000.0f / (peak ? peak : period), best};
}

#include "VoiceAudioRT.h"
#include <math.h>
#include <stdatomic.h>
#include <stdlib.h>

typedef struct {
    double b0, b1, b2, a1, a2, z1, z2;
} Filter;

static double filter(Filter *f, double x) {
    double y = f->b0 * x + f->z1;
    f->z1 = f->b1 * x - f->a1 * y + f->z2;
    f->z2 = f->b2 * x - f->a2 * y;
    return y;
}

static Filter highpass(double rate, double hz) {
    double w = 2 * M_PI * hz / rate, c = cos(w), a = sin(w) / (2 * 0.707);
    double k = 1 / (1 + a), b = (1 + c) * k / 2;
    return (Filter){ b, -2*b, b, -2*c*k, (1-a)*k };
}

static Filter peak(double rate, double hz, double q, double dB) {
    double w = 2 * M_PI * hz / rate, c = cos(w), a = sin(w) / (2 * q);
    double g = pow(10, dB/40), k = 1 / (1 + a/g);
    return (Filter){ (1+a*g)*k, -2*c*k, (1-a*g)*k, -2*c*k, (1-a/g)*k };
}

struct VAChain {
    _Atomic VAProcessing requestedMode;
    _Atomic float requestedGain, requestedCompression;
    float gain, mixC, mixD, compression, ramp, attack, release, envelopeC, envelopeD;
    Filter hp, eq, clear[6];
    float delay[384], ceilingGain, previous, current, fall, recovery;
    int length, cursor;
};

void va_chain_set(VAChain *s, float boost, VAProcessing mode, bool speakers) {
    atomic_store(&s->requestedGain, powf(10, fminf(18, fmaxf(0, boost)) / 20));
    atomic_store(&s->requestedMode, mode);
    atomic_store(&s->requestedCompression, speakers ? 0 : 1);
}

VAChain *va_chain_create(double rate, float boost, VAProcessing mode, bool speakers) {
    if (!(rate >= 8000 && rate <= 192000)) return NULL;
    VAChain *s = calloc(1, sizeof(*s));
    if (!s) return NULL;
    va_chain_set(s, boost, mode, speakers);
    s->gain = atomic_load(&s->requestedGain);
    s->mixC = mode == VAChainC;
    s->mixD = mode == VAChainD;
    s->compression = atomic_load(&s->requestedCompression);
    s->ramp = 1 - exp(-1 / (rate * 0.006));
    s->hp = highpass(rate, 80);
    s->eq = peak(rate, 3200, 1, 2);
    s->clear[0] = highpass(rate, 90);
    s->clear[1] = peak(rate, 250, 1, -3);
    s->clear[2] = peak(rate, 2500, 0.8, 6);
    s->clear[3] = peak(rate, 680, 1.3, 4);
    s->clear[4] = peak(rate, 3400, 3, -4);
    s->clear[5] = rate >= 20000 ? peak(rate, 8000, 0.9, 4) : (Filter){ 1 };
    s->attack = 4 / (rate * 0.008);
    s->release = 4 / (rate * 0.140);
    s->length = (int)lround(rate * 0.002);
    s->ceilingGain = s->previous = s->current = 1;
    s->recovery = 1 - exp(-1 / (rate * 0.060));
    return s;
}

uint32_t va_chain_delay(VAChain *s) { return s->length; }
void va_chain_destroy(VAChain *s) { free(s); }

static float compress(VAChain *s, float x, float *envelope) {
    float delta = x*x - *envelope;
    *envelope += delta * (delta > 0 ? s->attack : s->release);
    const float threshold = 0.126f, halfKnee = 0.5198604f;
    if (*envelope <= 0.07492f * 0.07492f) return x;
    float above = logf(sqrtf(*envelope) / threshold);
    float bent = above + halfKnee;
    float reduction = above >= halfKnee ? above : bent*bent / (4*halfKnee);
    return x * expf(-0.5f * s->compression * reduction);
}

static float limit(VAChain *s, float x) {
    const float ceiling = 0.7079f;
    float delayed = s->delay[s->cursor];
    s->delay[s->cursor] = x;
    float demand = fabsf(x) > ceiling ? ceiling / fabsf(x) : 1;
    s->current = fminf(s->current, demand);
    float target = fminf(s->previous, s->current);
    if (target < s->ceilingGain) {
        s->fall = fmaxf(s->fall, (s->ceilingGain - target) / s->length);
        s->ceilingGain = fmaxf(target, s->ceilingGain - s->fall);
    } else {
        s->ceilingGain += (target - s->ceilingGain) * s->recovery;
        s->fall = 0;
    }
    if (++s->cursor == s->length) {
        s->cursor = 0;
        s->previous = s->current;
        s->current = 1;
    }
    return fminf(ceiling, fmaxf(-ceiling, delayed * s->ceilingGain));
}

void va_chain_process(VAChain *s, const float *input, float *output, uint32_t frames) {
    VAProcessing mode = atomic_load(&s->requestedMode);
    float gain = atomic_load(&s->requestedGain);
    float compression = atomic_load(&s->requestedCompression);
    for (uint32_t i = 0; i < frames; i++) {
        float x = isfinite(input[i]) ? fminf(4, fmaxf(-4, input[i])) : 0;
        s->gain += s->ramp * (gain - s->gain);
        s->mixC += s->ramp * ((mode == VAChainC) - s->mixC);
        s->mixD += s->ramp * ((mode == VAChainD) - s->mixD);
        s->compression += s->ramp * (compression - s->compression);
        float plain = x * s->gain;
        float shaped = compress(s, filter(&s->eq, filter(&s->hp, x)) * s->gain, &s->envelopeC);
        double clear = plain;
        for (size_t j = 0; j < sizeof(s->clear) / sizeof(s->clear[0]); j++) {
            clear = filter(&s->clear[j], clear);
        }
        float enhanced = compress(s, clear, &s->envelopeD);
        output[i] = limit(s, plain + (shaped - plain) * s->mixC + (enhanced - plain) * s->mixD);
    }
}

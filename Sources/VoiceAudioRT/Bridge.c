#include "VoiceAudioRT.h"
#include <math.h>
#include <stdatomic.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

enum { taps = 24, phases = 256, capacity = 32768, mask = capacity - 1 };

struct VABridge {
    _Atomic uint64_t write, read, underruns, overruns, frames, lastWrite;
    _Atomic bool muted, ready, overflow;
    uint32_t target, timedBlock;
    double ratio, outputRate, fraction, smoothed, integral;
    float kernel[phases][taps];
    float ring[capacity + taps];
};

VABridge *va_bridge_create(double inRate, double outRate, uint32_t inputBlock, uint32_t outputBlock) {
    if (!(inRate >= 8000 && inRate <= 192000 && outRate >= 8000 && outRate <= 192000)) return NULL;
    double ratio = inRate / outRate;
    bool timed = inRate == outRate && inputBlock >= outputBlock;
    double schedulingReserve = ceil((timed ? 0.25 : 0.5) * inputBlock);
    double target = 2 * fmax(inputBlock, ceil(outputBlock * ratio)) + schedulingReserve + taps;
    if (target > capacity / 2 || !inputBlock || !outputBlock) return NULL;
    VABridge *s = calloc(1, sizeof(*s));
    if (!s) return NULL;
    s->ratio = ratio;
    s->outputRate = outRate;
    s->target = (uint32_t)target;
    s->timedBlock = timed ? inputBlock : 0;
    double cutoff = 0.94 * fmin(1, 1 / ratio);
    for (int p = 0; p < phases; ++p) {
        double sum = 0;
        for (int i = 0; i < taps; ++i) {
            double x = i - (taps/2 - 1) - (double)p / phases;
            double w = 0.42 + 0.5*cos(2*M_PI*x/taps) + 0.08*cos(4*M_PI*x/taps);
            double h = x == 0 ? cutoff : sin(M_PI*x*cutoff)/(M_PI*x);
            s->kernel[p][i] = (float)(h*w);
            sum += h*w;
        }
        for (int i = 0; i < taps; ++i) s->kernel[p][i] /= (float)sum;
    }
    atomic_store(&s->write, taps/2 - 1);
    return s;
}

void va_bridge_destroy(VABridge *s) { free(s); }
void va_bridge_mute(VABridge *s) { atomic_store(&s->muted, true); }

void va_bridge_write(VABridge *s, const float *input, uint32_t count) {
    if (!count || atomic_load(&s->muted) || atomic_load(&s->overflow)) return;
    uint64_t start = atomic_load_explicit(&s->write, memory_order_relaxed);
    uint64_t used = start - atomic_load_explicit(&s->read, memory_order_acquire);
    if (used + count > capacity) {
        atomic_fetch_add(&s->overruns, 1);
        atomic_store(&s->overflow, true);
        return;
    }
    for (uint32_t i = 0; i < count; ++i) {
        uint32_t index = (start + i) & mask;
        s->ring[index] = input[i];
        if (index < taps) s->ring[capacity + index] = input[i];
    }
    if (s->timedBlock) atomic_store_explicit(&s->lastWrite, clock_gettime_nsec_np(CLOCK_UPTIME_RAW), memory_order_relaxed);
    atomic_store_explicit(&s->write, start + count, memory_order_release);
}

static double correction(VABridge *s, double available, uint32_t count) {
    double dt = count / s->outputRate;
    if (s->timedBlock) {
        uint64_t last = atomic_load_explicit(&s->lastWrite, memory_order_relaxed);
        uint64_t now = clock_gettime_nsec_np(CLOCK_UPTIME_RAW);
        double elapsed = now > last ? (now - last) * 1e-9 : 0;
        available += fmin(s->timedBlock, elapsed * s->outputRate);
    }
    double error = (available - s->target) / (s->ratio * s->outputRate);
    s->smoothed += fmin(1, dt / 0.5) * (error - s->smoothed);
    s->integral = fmax(-0.001, fmin(0.001, s->integral + 0.03 * dt * s->smoothed));
    return fmax(-0.002, fmin(0.002, 0.4 * s->smoothed + s->integral));
}

static void reprime(VABridge *s) {
    atomic_store(&s->ready, false);
    atomic_store(&s->read, atomic_load(&s->write));
    s->fraction = s->smoothed = s->integral = 0;
    atomic_store(&s->overflow, false);
}

void va_bridge_read(VABridge *s, float *stereo, uint32_t count) {
    if (atomic_load(&s->overflow)) {
        reprime(s);
        memset(stereo, 0, 2 * count * sizeof(float));
        return;
    }
    uint64_t read = atomic_load_explicit(&s->read, memory_order_relaxed);
    uint64_t available = atomic_load_explicit(&s->write, memory_order_acquire) - read;
    if (atomic_load(&s->muted) || (!atomic_load(&s->ready) && available < s->target)) {
        memset(stereo, 0, 2 * count * sizeof(float));
        return;
    }
    double step = s->ratio * (1 + correction(s, (double)available, count));
    double position = s->fraction;
    if (position + step * count + taps > (double)available) {
        atomic_fetch_add(&s->underruns, 1);
        reprime(s);
        memset(stereo, 0, 2 * count * sizeof(float));
        return;
    }
    for (uint32_t i = 0; i < count; ++i) {
        uint32_t offset = (uint32_t)position;
        const float *h = s->kernel[(uint32_t)((position - offset) * phases)];
        const float *x = s->ring + ((read + offset) & mask);
        float sum = 0;
        for (int j = 0; j < taps; ++j) sum += x[j] * h[j];
        stereo[2*i] = stereo[2*i+1] = sum;
        position += step;
    }
    s->fraction = position - (uint32_t)position;
    atomic_store_explicit(&s->read, read + (uint32_t)position, memory_order_release);
    atomic_fetch_add(&s->frames, count);
    atomic_store(&s->ready, true);
}

VAStats va_bridge_stats(VABridge *s) {
    uint64_t read = atomic_load(&s->read);
    uint64_t queued = atomic_load(&s->write) - read;
    return (VAStats){atomic_load(&s->frames), atomic_load(&s->underruns), atomic_load(&s->overruns),
                     (uint32_t)queued, s->target, atomic_load(&s->ready) && !atomic_load(&s->overflow) && !atomic_load(&s->muted)};
}

static OSStatus va_output(void *context, AudioUnitRenderActionFlags *flags, const AudioTimeStamp *time,
                          UInt32 bus, UInt32 count, AudioBufferList *audio) {
    VABridge *s = context;
    if (!audio || audio->mNumberBuffers != 1 || !audio->mBuffers[0].mData ||
        audio->mBuffers[0].mDataByteSize < 2 * count * sizeof(float)) {
        atomic_fetch_add(&s->underruns, 1);
        reprime(s);
        return kAudio_ParamError;
    }
    va_bridge_read(s, audio->mBuffers[0].mData, count);
    return noErr;
}

AURenderCallback va_output_callback(void) { return va_output; }

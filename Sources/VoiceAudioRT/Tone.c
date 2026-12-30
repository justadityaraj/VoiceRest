#include "VoiceAudioRT.h"
#include <math.h>
#include <stdatomic.h>
#include <stdlib.h>
#include <string.h>

struct VATone {
    VAChain *chain;
    VABridge *bridge;
    double rate, clockRate, remainder, phase, step;
    _Atomic uint32_t minQueue, maxQueue;
    _Atomic uint64_t pauseUntil;
    float samples[1024];
};

VATone *va_tone_create(VAChain *chain, VABridge *bridge, double rate, double clockRate) {
    if (!chain || !bridge || !(clockRate >= 8000 && clockRate <= 192000) ||
        !(rate == 44100 || rate == 48000)) return NULL;
    VATone *s = calloc(1, sizeof(*s));
    if (!s) return NULL;
    s->chain = chain;
    s->bridge = bridge;
    s->rate = rate;
    s->clockRate = clockRate;
    s->step = 2 * M_PI * 1000 / rate;
    atomic_store(&s->minQueue, UINT32_MAX);
    return s;
}

void va_tone_destroy(VATone *s) { free(s); }
uint32_t va_tone_min_queue(VATone *s) { return atomic_load(&s->minQueue); }
uint32_t va_tone_max_queue(VATone *s) { return atomic_load(&s->maxQueue); }

void va_tone_starve(VATone *s) {
    atomic_store(&s->pauseUntil, va_bridge_stats(s->bridge).underruns + 1);
}

static OSStatus tone(void *context, AudioUnitRenderActionFlags *flags, const AudioTimeStamp *time,
                     UInt32 bus, UInt32 count, AudioBufferList *audio) {
    VATone *s = context;
    if (!audio) return kAudio_ParamError;
    for (UInt32 i = 0; i < audio->mNumberBuffers; i++) {
        AudioBuffer *buffer = &audio->mBuffers[i];
        if (buffer->mData) memset(buffer->mData, 0, buffer->mDataByteSize);
    }
    *flags |= kAudioUnitRenderAction_OutputIsSilence;
    if (va_bridge_stats(s->bridge).underruns < atomic_load(&s->pauseUntil)) return noErr;
    s->remainder += count * s->rate;
    uint32_t remaining = (uint32_t)(s->remainder / s->clockRate);
    s->remainder -= remaining * s->clockRate;
    while (remaining) {
        uint32_t frames = remaining > 1024 ? 1024 : remaining;
        for (uint32_t i = 0; i < frames; i++) {
            s->samples[i] = (float)(0.03548134 * sin(s->phase));
            s->phase += s->step;
            if (s->phase >= 2 * M_PI) s->phase -= 2 * M_PI;
        }
        va_chain_process(s->chain, s->samples, s->samples, frames);
        va_bridge_write(s->bridge, s->samples, frames);
        remaining -= frames;
    }
    VAStats stats = va_bridge_stats(s->bridge);
    if (stats.ready) {
        if (stats.queued < atomic_load(&s->minQueue)) atomic_store(&s->minQueue, stats.queued);
        if (stats.queued > atomic_load(&s->maxQueue)) atomic_store(&s->maxQueue, stats.queued);
    }
    return noErr;
}

AURenderCallback va_tone_callback(void) { return tone; }

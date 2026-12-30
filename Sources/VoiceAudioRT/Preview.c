#include "VoiceAudioRT.h"
#include <math.h>
#include <stdatomic.h>
#include <stdlib.h>
#include <string.h>

struct VAClip {
    _Atomic uint32_t recorded, played;
    uint32_t length, stride, outputLength, second, delay;
    bool prepared;
    double step;
    float data[];
};

VAClip *va_clip_create(double sourceRate, double outputRate) {
    if (!(sourceRate >= 8000 && sourceRate <= 192000 && outputRate >= 8000 && outputRate <= 192000)) return NULL;
    uint32_t length = (uint32_t)(5 * sourceRate);
    uint32_t stride = length + (uint32_t)lround(0.002 * sourceRate) + 1;
    VAClip *s = calloc(1, sizeof(*s) + 2 * stride * sizeof(float));
    if (!s) return NULL;
    s->length = length;
    s->outputLength = (uint32_t)(5 * outputRate);
    s->stride = stride;
    s->second = s->outputLength + (uint32_t)(0.5 * outputRate);
    s->step = (double)length / s->outputLength;
    return s;
}

void va_clip_destroy(VAClip *s) {
    size_t bytes = 2 * s->stride * sizeof(float);
    memset_s(s->data, bytes, 0, bytes);
    free(s);
}

uint32_t va_clip_recorded(VAClip *s) { return atomic_load(&s->recorded); }
uint32_t va_clip_played(VAClip *s) { return atomic_load(&s->played); }

void va_clip_append(VAClip *s, const float *samples, uint32_t count) {
    uint32_t start = atomic_load(&s->recorded);
    if (count > s->length - start) count = s->length - start;
    for (uint32_t i = 0; i < count; i++) {
        s->data[start + i] = isfinite(samples[i]) ? fminf(1, fmaxf(-1, samples[i])) : 0;
    }
    atomic_store(&s->recorded, start + count);
}

bool va_clip_prepare(VAClip *s, VAChain *chain) {
    if (s->prepared || atomic_load(&s->recorded) != s->length) return false;
    s->delay = va_chain_delay(chain);
    if (s->length + s->delay >= s->stride) return false;
    va_chain_process(chain, s->data, s->data + s->stride, s->length + s->delay);
    s->prepared = true;
    return true;
}

void va_clip_play(VAClip *s, float *stereo, uint32_t count) {
    uint32_t pos = atomic_load(&s->played);
    if (!s->prepared) {
        memset(stereo, 0, count * 2 * sizeof(float));
        return;
    }
    for (uint32_t i = 0; i < count; ++i) {
        float sample = 0;
        bool processed = pos >= s->second;
        uint32_t frame = processed ? pos - s->second : pos;
        if (frame < s->outputLength) {
            const float *take = s->data + (processed ? s->stride + s->delay : 0);
            double index = frame * s->step;
            uint32_t base = (uint32_t)index;
            float part = (float)(index - base);
            sample = take[base] + part * (take[base + 1] - take[base]);
        }
        if (pos < s->second + s->outputLength) pos++;
        stereo[2*i] = stereo[2*i+1] = sample;
    }
    atomic_store(&s->played, pos);
}

static OSStatus preview(void *context, AudioUnitRenderActionFlags *flags, const AudioTimeStamp *time,
                        UInt32 bus, UInt32 count, AudioBufferList *audio) {
    if (!audio || audio->mNumberBuffers != 1 || !audio->mBuffers[0].mData ||
        audio->mBuffers[0].mDataByteSize < 2 * count * sizeof(float)) return kAudio_ParamError;
    va_clip_play(context, audio->mBuffers[0].mData, count);
    return noErr;
}

AURenderCallback va_preview_callback(void) { return preview; }

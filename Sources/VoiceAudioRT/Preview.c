#include "VoiceAudioRT.h"
#include <stdatomic.h>
#include <stdlib.h>
#include <string.h>

struct VAClip {
    _Atomic uint32_t recorded, played;
    uint32_t length, outputLength;
    double step;
    float data[];
};

VAClip *va_clip_create(double sourceRate, double outputRate) {
    if (!(sourceRate >= 8000 && sourceRate <= 192000 && outputRate >= 8000 && outputRate <= 192000)) return NULL;
    uint32_t length = (uint32_t)(5 * sourceRate);
    VAClip *s = calloc(1, sizeof(*s) + (length + 1) * sizeof(float));
    if (!s) return NULL;
    s->length = length;
    s->outputLength = (uint32_t)(5 * outputRate);
    s->step = (double)length / s->outputLength;
    return s;
}

void va_clip_destroy(VAClip *s) {
    size_t bytes = (s->length + 1) * sizeof(float);
    memset_s(s->data, bytes, 0, bytes);
    free(s);
}

uint32_t va_clip_recorded(VAClip *s) { return atomic_load(&s->recorded); }
uint32_t va_clip_played(VAClip *s) { return atomic_load(&s->played); }

void va_clip_append(VAClip *s, const float *samples, uint32_t count) {
    uint32_t start = atomic_load(&s->recorded);
    if (count > s->length - start) count = s->length - start;
    memcpy(s->data + start, samples, count * sizeof(float));
    atomic_store(&s->recorded, start + count);
}

void va_clip_play(VAClip *s, float *stereo, uint32_t count) {
    uint32_t pos = atomic_load(&s->played);
    if (atomic_load(&s->recorded) != s->length) {
        memset(stereo, 0, count * 2 * sizeof(float));
        return;
    }
    for (uint32_t i = 0; i < count; ++i) {
        float sample = 0;
        if (pos < s->outputLength) {
            double index = pos++ * s->step;
            uint32_t base = (uint32_t)index;
            float part = (float)(index - base);
            sample = s->data[base] + part * (s->data[base + 1] - s->data[base]);
        }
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

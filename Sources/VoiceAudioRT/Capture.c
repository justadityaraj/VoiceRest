#include "VoiceAudioRT.h"
#include <math.h>
#include <stdatomic.h>
#include <stdlib.h>

struct VACapture {
    AudioUnit unit;
    VAChain *chain;
    VABridge *bridge;
    VAClip *clip;
    uint32_t capacity;
    _Atomic OSStatus error;
    _Atomic uint64_t frames;
    _Atomic float inputPeak, outputPeak;
    float samples[];
};

VACapture *va_capture_create(AudioUnit unit, VAChain *chain, uint32_t capacity) {
    VACapture *s = calloc(1, sizeof(*s) + capacity * sizeof(float));
    if (!s) return NULL;
    s->unit = unit;
    s->chain = chain;
    s->capacity = capacity;
    return s;
}

void va_capture_destroy(VACapture *s) {
    size_t bytes = s->capacity * sizeof(float);
    memset_s(s->samples, bytes, 0, bytes);
    free(s);
}
OSStatus va_capture_error(VACapture *s) { return atomic_load(&s->error); }
uint64_t va_capture_frames(VACapture *s) { return atomic_load(&s->frames); }
float va_capture_peak(VACapture *s, bool processed) {
    return atomic_exchange(processed ? &s->outputPeak : &s->inputPeak, 0);
}

static void meter(_Atomic float *peak, const float *samples, UInt32 count) {
    float value = 0;
    for (UInt32 i = 0; i < count; ++i) value = fmaxf(value, fabsf(samples[i]));
    if (value > atomic_load(peak)) atomic_store(peak, value);
}

void va_capture_process(VACapture *s, float *samples, uint32_t count) {
    meter(&s->inputPeak, samples, count);
    if (s->clip) {
        va_clip_append(s->clip, samples, count);
    } else {
        va_chain_process(s->chain, samples, samples, count);
        meter(&s->outputPeak, samples, count);
        if (s->bridge) va_bridge_write(s->bridge, samples, count);
    }
    atomic_fetch_add(&s->frames, count);
}

static OSStatus va_input(void *context, AudioUnitRenderActionFlags *flags, const AudioTimeStamp *time,
                  UInt32 bus, UInt32 count, AudioBufferList *unused) {
    VACapture *s = context;
    if (!count) return noErr;
    if (count > s->capacity) {
        atomic_store(&s->error, kAudioUnitErr_TooManyFramesToProcess);
        return kAudioUnitErr_TooManyFramesToProcess;
    }
    AudioBufferList audio = {1, {{1, (UInt32)(count * sizeof(float)), s->samples}}};
    OSStatus status = AudioUnitRender(s->unit, flags, time, 1, count, &audio);
    if (status || audio.mBuffers[0].mDataByteSize != count * sizeof(float)) {
        if (!status) status = kAudio_ParamError;
        atomic_store(&s->error, status);
        return status;
    }
    va_capture_process(s, s->samples, count);
    return noErr;
}
AURenderCallback va_input_callback(void) { return va_input; }
void va_capture_connect(VACapture *s, VABridge *bridge) { s->bridge = bridge; }
void va_capture_preview(VACapture *s, VAClip *clip) { s->clip = clip; }

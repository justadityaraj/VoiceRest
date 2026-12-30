#pragma once

#include <stdbool.h>
#include <stdint.h>

typedef struct VAChain VAChain;
VAChain *va_chain_create(double rate, float boost, bool shaped, bool speakers);
uint32_t va_chain_delay(VAChain *chain);
void va_chain_destroy(VAChain *chain);
void va_chain_set(VAChain *chain, float boost, bool shaped, bool speakers);
void va_chain_process(VAChain *chain, const float *input, float *output, uint32_t frames);

#include <AudioToolbox/AudioToolbox.h>

typedef struct VACapture VACapture;
VACapture *va_capture_create(AudioUnit unit, VAChain *chain, uint32_t capacity);
void va_capture_destroy(VACapture *capture);
AURenderCallback va_input_callback(void);
OSStatus va_capture_error(VACapture *capture);
uint64_t va_capture_frames(VACapture *capture);
float va_capture_peak(VACapture *capture, bool processed);

typedef struct VABridge VABridge;
typedef struct {
    uint64_t frames, underruns, overruns;
    uint32_t queued, target;
    bool ready;
} VAStats;

VABridge *va_bridge_create(double inputRate, double outputRate, uint32_t inputBlock, uint32_t outputBlock);
void va_bridge_destroy(VABridge *bridge);
void va_bridge_mute(VABridge *bridge);
void va_bridge_write(VABridge *bridge, const float *input, uint32_t count);
void va_bridge_read(VABridge *bridge, float *stereo, uint32_t count);
VAStats va_bridge_stats(VABridge *bridge);
void va_capture_connect(VACapture *capture, VABridge *bridge);
AURenderCallback va_output_callback(void);

typedef struct VATone VATone;
VATone *va_tone_create(VAChain *chain, VABridge *bridge, double rate, double clockRate);
void va_tone_starve(VATone *tone);
void va_tone_destroy(VATone *tone);
AURenderCallback va_tone_callback(void);
uint32_t va_tone_min_queue(VATone *tone);
uint32_t va_tone_max_queue(VATone *tone);

typedef struct VAClip VAClip;
VAClip *va_clip_create(double sourceRate, double outputRate);
void va_clip_destroy(VAClip *clip);
void va_capture_process(VACapture *capture, float *samples, uint32_t count);
void va_capture_preview(VACapture *capture, VAClip *clip);
void va_clip_append(VAClip *clip, const float *samples, uint32_t frames);
bool va_clip_prepare(VAClip *clip, VAChain *chain);
void va_clip_play(VAClip *clip, float *stereo, uint32_t frames);
uint32_t va_clip_recorded(VAClip *clip);
uint32_t va_clip_played(VAClip *clip);
AURenderCallback va_preview_callback(void);

typedef enum { VAQuiet, VAVoiced, VAWhispered } VAActivity;
typedef struct { float history[240]; } VADetector;
typedef struct { VAActivity activity; float pitchHz, confidence; } VADecision;

void va_detector_reset(VADetector *detector);
VADecision va_detect_48k(VADetector *detector, const float samples[480]);

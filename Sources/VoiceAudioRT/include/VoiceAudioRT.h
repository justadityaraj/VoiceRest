#pragma once

#include <stdbool.h>
#include <stdint.h>

typedef struct VAChain VAChain;
VAChain *va_chain_create(double rate, float boost, bool shaped);
void va_chain_destroy(VAChain *chain);
void va_chain_set(VAChain *chain, float boost, bool shaped);
void va_chain_process(VAChain *chain, const float *input, float *output, uint32_t frames);

#include <AudioToolbox/AudioToolbox.h>

typedef struct VACapture VACapture;
VACapture *va_capture_create(AudioUnit unit, VAChain *chain, uint32_t capacity);
void va_capture_destroy(VACapture *capture);
AURenderCallback va_input_callback(void);
OSStatus va_capture_error(VACapture *capture);
uint64_t va_capture_frames(VACapture *capture);
float va_capture_peak(VACapture *capture, bool processed);

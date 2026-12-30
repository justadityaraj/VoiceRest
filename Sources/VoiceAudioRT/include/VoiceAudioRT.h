#pragma once

#include <stdbool.h>
#include <stdint.h>

typedef struct VAChain VAChain;
VAChain *va_chain_create(double rate, float boost, bool shaped);
void va_chain_destroy(VAChain *chain);
void va_chain_set(VAChain *chain, float boost, bool shaped);
void va_chain_process(VAChain *chain, const float *input, float *output, uint32_t frames);

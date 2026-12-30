# Break repair for v2

**draft until listening scores are in**

## Recommendation

Prototype **switched split-band LPC** behind an opt-in control. For a voice that cuts out into a whisper mid-sentence, keep chain B at +12 dB on the ordinary speech, rebuild the low band on detected whispers and retain the original highs. Use the 20 ms fade. Keep mixed LPC as the listening control. Leave the live default alone until the listener can hear a repeatable benefit.

Split switching restored detectable pitch to 240 of 278 synthetic break frames while preserving all 32 recognized words. Mixed switching restored fewer periodic frames but had two fewer word errors on the mostly voiced reading and used less CPU. That reading alone cannot establish which sounds more natural on an actual break. On the three-word demo even the lowest error count was two. None of these results proves a listener will prefer a repaired voice.

Plan for about 12.4 ms of processing delay including the existing 2 ms limiter, roughly 1.2% of a core on the reference workload and about 3.4% if synthesis runs continuously. These are local offline estimates from the experiment. The 113 MiB process peak includes Python. For the native prototype, budget 128 KiB of additional fixed storage for histories, filters, excitation, window buffers and scratch, then measure the actual footprint. No neural weights or network are needed. Keep the 120 ms target and reject a 200 ms breach in a loaded soak test. The existing device and call path adds its own delay.

## Recognition and voicing

The comparison uses local Whisper small.en with the [same scoring protocol](README.md#what-the-numbers-mean) on every output. Each entry gives always / switched word errors. Divide by the column's word count for WER. The last column counts frames passing the pitch gate within six known replacement spans. The unaltered sentence had 275/278 periodic frames there.

| Method | Mostly voiced, 41 | Normal, 32 | Synthetic, 32 | Whisper demo, 3 | Periodic / 278 |
| --- | ---: | ---: | ---: | ---: | ---: |
| Original | 4 | 0 | 0 | 4 | 12 |
| LPC | 29 / 8 | 0 / 0 | 2 / 5 | 3 / 4 | 276 / 240 |
| Mixed | 3 / 3 | 0 / 0 | 0 / 0 | 4 / 4 | 111 / 96 |
| Split | 5 / 5 | 0 / 0 | 0 / 0 | 4 / 4 | 276 / 240 |
| WESPER | 29 / 4 | 0 / 0 | 0 / 2 | 3 / 2 | 228 / 201 |
| kNN-VC | 24 / 5 | 1 / 0 | 11 / 7 | 3 / 3 | 138 / 128 |

On the mostly voiced reading the original scored 9.8% WER. Switched mixed scored 7.3%, split 12.2%, WESPER 9.8%, kNN-VC 12.2% and plain LPC 19.5%. CPU and MPS edit counts agreed. The demo transcript was estimated by ear. Insertions can take WER above 100%. The kNN bank used separate public speech, which limits conclusions about identity.

## Listening gate

Compare the original and six randomly lettered renders at −23 LUFS. Rate intelligibility, naturalness and identity from 1 to 5, then flag switches with a timestamp. No ratings have been submitted. Repeat on a recording with confirmed breaks and check the marked spans against what the speaker intended. Reject buzz, lost consonants, pumping, clicks or a voice change even if the pitch gate reports more periodicity. A fixed −66 dBFS floor can fail on another microphone. Check quiet and noisy rooms, long breaks with stale pitch, abrupt recovery and speaker echo before considering live use.

## Detection

Choose pitch confidence plus a level gate. At 48 kHz it makes one decision per 10 ms using only the current and preceding blocks. All 3,543 C decisions matched the numerical prototype. The C state is 960 bytes, with no heap allocation. The release SelfCheck covers silence, a 125 Hz tone, noise, recovery and nonfinite input. This code is off the live path.

| Rule | Frame accuracy | Onset median / p95 | Return median / p95 |
| --- | ---: | ---: | ---: |
| Pitch confidence | 95.09% | 10 / 10 ms | 20 / 20 ms |
| HNR and flatness | 94.38% | 10 / 20 ms | 20 / 20 ms |
| Combined | 95.00% | 10 / 10 ms | 20 / 20 ms |

All three use energy and caught all 72 onsets and returns. Source selection favored periodic speech, and break boundaries fell on frame edges. The tiny lead over the combined rule is weak evidence. The simpler rule avoids a spectrum calculation. On separate hand-marked regions from unaltered public clips, the gate got 48/48 quiet, 178/179 voiced and 87/102 whispered frames right. Fricatives and background noise can trigger conversion during ordinary speech.

## Processing cost

Measurements use a 22.024 s mostly voiced reference reading on an M3 Pro with 18 GiB, macOS 27.2.1, in processes denied network access. Timing excludes setup and local scoring. A is always converted. S switches from chain B at +12 dB, after two whisper frames, with a 20 ms crossfade. The right-context cost is already in the neural algorithms' delay. Compute is the p95 for active chunks. Total is the p95 / maximum for all chunks, including queued work. All times are in milliseconds.

| Method | Mode | Buffer | Compute | Total | RTF | CPU % of one core | Peak RSS MiB | Metal MiB |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| LPC | A | 10 | 0.30 | 10.30 / 10.34 | 0.029 | 2.91 | 107 | |
| LPC | S | 12 | 0.33 | 12.32 / 12.38 | 0.010 | 1.00 | 109 | |
| Mixed | A | 10 | 0.33 | 10.33 / 10.38 | 0.032 | 3.17 | 108 | |
| Mixed | S | 12 | 0.36 | 12.35 / 12.42 | 0.011 | 1.06 | 113 | |
| Split | A | 10 | 0.34 | 10.34 / 10.38 | 0.033 | 3.32 | 109 | |
| Split | S | 12 | 0.37 | 12.37 / 12.41 | 0.012 | 1.22 | 113 | |
| WESPER CPU | A | 100 | 53.25 | 153.25 / 179.01 | 0.639 | 254.94 | 1337 | |
| WESPER CPU | S | 102 | 53.74 | 155.44 / 209.96 | 0.304 | 121.03 | 1337 | |
| WESPER MPS | A | 100 | 44.87 | 144.87 / 158.17 | 0.550 | 27.95 | 1228 | 1155 |
| WESPER MPS | S | 102 | 45.87 | 147.01 / 150.64 | 0.260 | 13.38 | 1228 | 1155 |
| kNN-VC CPU | A | 100 | 49.42 | 149.42 / 156.70 | 0.601 | 240.00 | 2639 | |
| kNN-VC CPU | S | 102 | 50.70 | 151.52 / 179.53 | 0.286 | 113.74 | 2639 | |
| kNN-VC MPS | A | 100 | 31.95 | 131.95 / 158.93 | 0.375 | 17.48 | 2675 | 3564 |
| kNN-VC MPS | S | 102 | 30.38 | 131.81 / 142.02 | 0.174 | 7.89 | 2675 | 3406 |

RSS includes interpreter, imports, model loading and earlier clips in the same worker. Metal figures are sampled driver allocations and can overlap RSS. Switching invoked the DSP on 533/2,203 hops and neural conversion on 129/276 chunks. Neither neural method met the 120 ms p95 target here. One WESPER CPU block exceeded the 200 ms ceiling. A lower neural delay would require less buffered context or faster inference, with a fresh intelligibility test.

A second network-denied run reproduced all 56 decoded renders sample for sample and all 60 transcripts. Split switching on the reading measured 12.36 ms p95, 12.43 ms maximum and 1.21% of a core on repeat. Outliers moved between methods. Switched kNN-VC on CPU reached 215.59 ms on the interrupted public sentence in that run.

## Licences

| Method | Code | Weights and disposition |
| --- | --- | --- |
| LPC and mixed | Original experiment under the repository MIT licence | No pretrained weights. Port the DSP into Swift and C. |
| WESPER | [Demo](https://github.com/rkmt/wesper-demo/blob/main/LICENSE), [HuBERT](https://github.com/rkmt/wesper-demo/blob/main/libs/hubert/LICENSE), [FastSpeech2](https://github.com/rkmt/wesper-demo/blob/main/libs/FastSpeech2/LICENSE) and [HiFi-GAN](https://github.com/rkmt/wesper-demo/blob/main/hifigan/LICENSE) are MIT. The imported text utilities pull in [Unidecode](https://pypi.org/project/Unidecode/), GPL v2 or later. | The [release](https://github.com/rkmt/wesper-demo/releases/tag/v0.1) gives no separate terms for model-layer12-450000, lambda_best or g_00205000. Reference only. |
| kNN-VC | [Modified MIT](https://github.com/bshall/knn-vc/blob/master/LICENSE) adds a ten-second reflection condition. The WavLM source header and [original HiFi-GAN](https://github.com/jik876/hifi-gan/blob/master/LICENSE) specify MIT. | The [release](https://github.com/bshall/knn-vc/releases/tag/v0.1) gives no separate grant for the prematched generator. The [WavLM-Large card](https://huggingface.co/microsoft/wavlm-large) links [CC BY-SA 3.0](https://github.com/microsoft/UniSpeech/blob/main/LICENSE). Coverage of the original checkpoint remains [unresolved](https://github.com/microsoft/unilm/issues/1757). Reference only. |
| Whisper small.en | [MIT](https://github.com/openai/whisper#license) | MIT for the weights as well. Offline scoring only. |

[Mini LibriSpeech](https://www.openslr.org/31/) by Vassil Panayotov and contributors is CC BY 4.0. The test resamples excerpts and substitutes synthetic noise excitation. The WESPER sample stays with its upstream demo. No weights, speech or third-party model implementations ship with the app.

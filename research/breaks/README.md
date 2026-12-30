# Offline break repair

This experiment studies a voice that cuts out into a whisper mid-sentence. It uses local files only. The app does not load these models or run the detector.

## Reproduce on an Apple Silicon Mac

Use the Command Line Tools, uv and a 48 kHz mono float WAV outside the checkout. Run these commands at the repository root. The first two need a network connection.

```sh
uv sync --locked --project research/breaks
uv run --locked --project research/breaks python research/breaks/prepare.py
research/breaks/run.sh "$clip"
```

Setup stores the pinned sources, checkpoints and public examples under `~/code/voice-app-models/`. Read [the licence notes](DECISION.md#licences) before setup. Supply the exact script in `reading.txt` there, or pass `--text FILE`. To enroll kNN-VC, pass `--reference WAV` with another reading of the same script, or put its absolute filename on one line in `reference.txt` in that directory. With no reference, the public speaker supplies the bank. A reference is also scored separately using the public bank. The test utterance never supplies its own bank.

The last command verifies the hashes again and runs offline. With no arguments it uses only the public examples. With just `--reference WAV` it runs the public cases and the reference and creates a separate reference listening set. On macOS the following commands can also enforce a network denial for the process and run the separate unit tests.

```sh
sandbox-exec -p '(version 1)(allow default)(deny network*)' research/breaks/run.sh "$clip"
uv run --project research/breaks --locked --offline python -m unittest discover -s research/breaks
```

Treat all output as private. The experiment creates a new `breaks-results-*` directory next to the input or under `--out DIR`. It contains copies, renders, transcripts, timelines, detector matrices, timing data and `results.json`. A public-only run defaults to the model directory. The separate `breaks-test` folder next to the clip contains a score sheet, seven lettered WAVs under `audio/` and a key. Existing tests are preserved. Score before opening the key. The six renders include both modes of the top two methods by combined CPU-output word errors. The third pair is the best neural method if neither qualified, otherwise the next method by errors. ASR only shortlists the pairs.

## What the numbers mean

- The detector consumes 480 new samples at 48 kHz. Zero the state with `va_detector_reset` before the first call. It averages groups of six into a 30 ms history, compares the newest 16 ms against lags up to 14 ms and tests periodicity from roughly 71 to 364 Hz. A −66 dBFS block RMS gate takes precedence. The confidence threshold is 0.64. The alternate rules combine autocorrelation HNR, spectral flatness and energy, with and without pitch confidence.
- Detector trials use 24 periodic source regions selected with the help of pitch confidence and checked on waveforms. Each is repeated at three input levels with a different noise seed and an 80 ms quiet lead. Noise drives a 16th-order LPC envelope in the middle third at half amplitude. A −80 dBFS noise bed spans all trials. Confusion matrices use quiet, voiced, whispered order with true classes in rows. Timings count through the end of the first correct frame in the new region. These aligned trials favor periodic vowels. Unvoiced consonants and noisy rooms require separate tests.
- The public reading and its interrupted copy use [Mini LibriSpeech](https://www.openslr.org/31/) dev-clean-2, speaker 5694, chapter 64038, utterance 0010. The six replacements are listed in `corpus.py`. Separate utterances 0002, 0004 and 0015 form the public bank. The other whispered example is the [WESPER demo](https://github.com/rkmt/wesper-demo) with a three-word reference transcribed by ear.
- LPC uses a continuous glottal pulse with noise, a 20 ms analysis window and a 10 ms hop. Pitch holds at the median of the last five accepted estimates, initially 140 Hz. Mixed adds 0.8 times the rebuilt signal low-passed at 1.6 kHz to 0.65 times the original. Split combines rebuilt audio below 1.6 kHz with original audio above it using second-order Butterworth filters. All three track phase and pitch even when synthesis is skipped.
- Neural inference uses 320 ms of previous samples, an 80 ms output block and 20 ms of buffered right context, all available before inference. Consecutive predictions overlap by 20 ms. WESPER uses HuBERT soft units, the LJ FastSpeech2 checkpoint with one mel frame per unit to preserve length, and the 16 kHz HiFi-GAN. kNN-VC averages four cosine neighbors from WavLM-Large layer 6 and uses the prematched generator. Inference runs in isolated processes to separate the two upstream HiFi-GAN modules.
- Switching uses the actual C chain B at +12 dB, including its 2 ms limiter delay. Two consecutive whisper decisions start a linear 20 ms fade. A return to voice or quiet reverses it. Wet gain tracks the corresponding input block RMS at +12 dB, with 40% of the change interpolated over each hop. Only blocks overlapping the wet route invoke synthesis. The always mode invokes synthesis on every block.
- RTF is summed processing wall time divided by clip duration. CPU is process CPU seconds per audio second times 100, so one busy core is 100%. Each neural worker uses four Torch CPU threads. Timing excludes loading, enrollment, warm-up, scoring, file I/O and final level matching. Each Metal result is synchronized. Peak RSS includes loading and earlier clips in that worker. Sampled Metal driver allocations are separate and may overlap RSS.
- Algorithmic delay counts the full block, any right context and any limiter delay. Compute percentiles cover all blocks, and `active_compute_ms` restricts them to synthesis. Latency percentiles also carry unfinished work into the next block at the fixed cadence. They estimate processing delay at the start of each block. Detection response and the fade affect when the repair becomes audible. No hardware, call or network latency is measured.
- The local English recognizer scores the −23 LUFS renders at 16 kHz with greedy decoding and no previous-text conditioning. Clock separators before two digits are removed before Whisper English normalization. WER is word edit distance divided by normalized reference length and can exceed 100%. The voicing counts reuse the input detector on the level-matched output. More periodic frames can also mean more buzz.

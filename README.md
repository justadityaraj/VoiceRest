# Voicerest

Boost a microphone for a call on macOS 14 or later. This local test build uses a separately installed BlackHole 2ch. It starts off and stays on until you stop it, even when nobody is listening.

1. Build with Swift 6 and the Command Line Tools. Run `./scripts/build.sh`, then `open build/Voicerest.app`. The build runs offline checks first.
2. Open the microphone icon in the menu bar. Check the MacBook microphone, leave **Speakers** on and start with **B**. Choose **Turn On** and allow microphone access.
3. Once the menu says **Live**, choose **BlackHole 2ch** as the microphone in your call. Keep playback on your speakers. Keep BlackHole off system output. If it’s missing after installation, restart the Mac.
4. Use **Stop Sending** or **⌥⇧⌘M** to close the feed. Call mute is separate. Other apps can also send sound to BlackHole.

**B** applies gain and a peak limiter. **C** adds a high-pass filter, presence EQ and gentle compression. Use the slider or the Strength submenu. Strength is remembered per mic. Both modes allow 0 to +18 dB and start at +12 dB. Speakers skips compression in C to help keep echo cancellation effective. The peak limiter stays on. If a caller hears an echo, lower strength or return to the built-in mic.

**Hear Myself** stops sending, records five seconds in memory, closes the mic and plays Original, a half-second gap, then Processed on the same physical output. The real difference in gain is preserved. It returns to Off. Use Cancel Preview or the stop shortcut to discard it. Check your playback volume before starting. No audio files, network requests or analytics.

For local verification, run `swift run -c release VoicerestSelfCheck` or `./scripts/prove.sh` to exercise the failure cases. The optional `--soak` simulates clock drift offline.

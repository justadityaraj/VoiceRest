# Voicerest

Voicerest is a macOS menu-bar app that makes a soft, hoarse or whispered voice clearer and louder, live on calls.

It’s for people who can only whisper, people who can speak only a little, and anyone who needs to speak gently and still be heard.

**Early build.** Local testing requires a separate installation of BlackHole 2ch. Voicerest includes no BlackHole code. A bundled driver is planned for later.

## Build and run

You’ll need macOS 14 or later, Swift 6 and the Apple Command Line Tools. From the repository root, run

```sh
./scripts/build.sh
open build/Voicerest.app
```

The build runs offline audio checks before packaging the app. Look for the microphone icon in the menu bar. Voicerest starts **Off**.

1. Select your physical microphone. The built-in mic is the default. Start with **D (Clear)** and **+12 dB**. Leave **Speakers** on for the built-in speakers.
2. To compare before a call, check your playback volume and choose **Hear Myself**. Say a sentence that ends quietly. After five seconds the mic closes. You’ll hear **Original**, a short pause, then **Processed** at the same playback volume. Listen for the first word and the quiet ending.
3. Choose **Turn On** and allow microphone access. Allow notifications to get an alert if sending stops unexpectedly.
4. Once the menu says **Live**, select **BlackHole 2ch** as the microphone in your call app. Keep playback on your speakers or headphones. If BlackHole is missing after installation, restart the Mac.
5. Choose **Stop Sending** or press **⌥⇧⌘M** to close the feed. Muting the call leaves Voicerest running. Other apps can also send sound to BlackHole.

**Hear Myself stops sending**, even during a call. The preview stays in memory, sends nothing to BlackHole and returns to Off. Cancel with **Cancel Preview** or the stop shortcut. Both takes are discarded on finish, cancellation or a device change. Voicerest saves no audio and makes no network requests.

## Choose a sound

| Chain | What you hear |
| --- | --- |
| **B** | Fixed gain and a peak limiter. Start here to hear the effect of gain alone. |
| **C** | The same gain and limiter, an 80 Hz high-pass filter, a small presence boost at 3.2 kHz and gentle 2:1 compression when Speakers is off. |
| **D (Clear)** | A 90 Hz high-pass filter, less bass around 250 Hz and a stronger presence boost around 2.5 kHz. Uses the same gain, limiter and optional compression as C. |

D is the default for microphones without a saved choice. Voicerest keeps any chain you selected. To compare, choose a chain and run **Hear Myself** with the same phrase and Strength each time. Try B or C if consonants sound too sharp.

Strength runs from 0 to +18 dB and is saved per microphone. Fixed gain lifts quiet words and room noise together. If a word disappears from the recording, gain cannot bring it back.

**Speakers** bypasses compression in C and D to make echo cancellation easier for the call app. The limiter stays on. Try talking at the same time as the other caller. If they hear an echo, reduce Strength or use headphones. Switching outputs keeps the feed running and recalls that output’s Speakers setting.

An occasional dropout causes a brief gap while the audio buffer refills. Repeated dropouts or device loss trigger three reconnect attempts. If they fail, Voicerest goes Off and shows the reason. It never switches the call to your unprocessed mic.

## Measurements and checks

On one M3 Pro MacBook Pro with the built-in mic and BlackHole at 48 kHz, a ten-minute B run at +12 dB had **zero underruns and overruns**. The live feed used **1.66% of one CPU core**. With 512-frame device buffers, six sets of 100 matching windows had median added delays of **36.5 to 37.1 ms**. These local estimates include the 2 ms limiter delay. Call software and the network add their own delay. CPU was measured in the audio test process, excluding the menu, device host and independent readers.

```sh
swift run -c release VoicerestSelfCheck
./scripts/prove.sh
swift run -c release VoicerestSelfCheck --soak
```

These checks run offline. For a five-minute hardware test, close calls and other BlackHole clients first. Run `swift run -c release VoicerestSelfCheck --live-soak` to send a generated tone to BlackHole and verify recovery from one forced interruption per minute.

## License

[MIT](LICENSE)

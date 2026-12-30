#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

swift run -c release VoicerestSelfCheck
swift build -c release --product Voicerest
bin=$(swift build -c release --show-bin-path)
app=build/Voicerest.app
plutil -lint Resources/Info.plist
mkdir -p "$app/Contents/MacOS"
cp "$bin/Voicerest" "$app/Contents/MacOS/Voicerest"
cp Resources/Info.plist "$app/Contents/Info.plist"
echo "Built $app"

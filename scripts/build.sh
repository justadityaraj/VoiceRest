#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

swift run -c release VoiceAppSelfCheck
swift build -c release --product VoiceApp
bin=$(swift build -c release --show-bin-path)
app=build/VoiceApp.app
plutil -lint Resources/Info.plist
mkdir -p "$app/Contents/MacOS"
cp "$bin/VoiceApp" "$app/Contents/MacOS/VoiceApp"
cp Resources/Info.plist "$app/Contents/Info.plist"
echo "Built $app"

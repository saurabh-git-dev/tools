#!/usr/bin/env bash
# Generates the iOS project (src-tauri/gen/apple, not committed) and gives it
# the app icons. Run from the repo root; needs Xcode and CocoaPods on a Mac
# (see docs/native-apps.md). Camera, microphone and local network usage
# descriptions come from the committed src-tauri/Info.ios.plist, which Tauri
# merges into the generated Info.plist, so they don't need patching here the
# way src-tauri/scripts/android-init.sh patches AndroidManifest.xml.
set -euo pipefail

npx tauri ios init --ci
npx tauri icon public/icons/icon-512.png

# Live iPhone typing checks

These developer checks start real Skydive sessions. They share the microphone and visible screen with OpenAI, consume account usage and let the agent operate the phone. The clipboard scenario replaces the clipboard. Use a supervised test device, hide notifications and close sensitive content. Keep the Mac speaker near the unlocked phone. The runner uses Samantha and Carmit on macOS. Enable Apple's full-width English and Hebrew keyboards.

First complete the normal build, signing, pairing and permissions in the [main guide](../../README.md). Rebuild the input library with `bash Scripts/build-glide-pairing.sh` if updating an earlier local build. Run from the repository root, with DEVICE set to the paired iPhone identifier from `xcrun devicectl list devices`.

```sh
xcodegen generate
xcodebuild -project CellUseDemo.xcodeproj -scheme CellUseDemo -configuration Debug \
  -destination "platform=iOS,id=$DEVICE" -derivedDataPath .build/DerivedData \
  GLIDE_TEST_FLAGS=LIVE_TYPING_TEST build
xcrun devicectl device install app --device "$DEVICE" .build/DerivedData/Build/Products/Debug-iphoneos/CellUseDemo.app
mkdir -p .build/typing
cp -R Scripts/LiveTyping/Pad Scripts/LiveTyping/project.yml .build/typing/
(cd .build/typing && xcodegen generate && xcodebuild -project TypingPad.xcodeproj \
  -scheme TypingPad -configuration Debug -destination "platform=iOS,id=$DEVICE" \
  -derivedDataPath Build -allowProvisioningUpdates build)
xcrun devicectl device install app --device "$DEVICE" .build/typing/Build/Build/Products/Debug-iphoneos/TypingPad.app
python3 Scripts/test-agent-iphone.py --live "$DEVICE" bilingual
python3 Scripts/test-agent-iphone.py --live "$DEVICE" replacement
python3 Scripts/test-agent-iphone.py --live "$DEVICE" clipboard
```

Run one scenario at a time. Each starts a new session with the normal startup flow and plays spoken prompts from the Mac. The test pad checks a fixed vocabulary, lengths, selection, equality and clipboard changes. It saves only test labels and counters. The Mac checks saved field results. The spoken tests tolerate case differences. Review the latest device diagnostics to distinguish typing from tapping. A fresh screen image alone cannot prove a field is correct.

Return to PocketGlide to end a test once the pad is open. The test build ends the live check after 150 seconds. If the Mac loses contact, check sharing on the iPhone and tap Stop. When finished, uninstall Glide Pad and reinstall PocketGlide using the regular build without GLIDE_TEST_FLAGS. The regular app excludes the live test launcher.

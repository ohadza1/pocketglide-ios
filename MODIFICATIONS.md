# Changes from upstream

PocketGlide is an independent source distribution maintained by [ohadza1](https://github.com/ohadza1). The baseline is [JuanQuenga/skydive-ios version 0.22.1](https://github.com/JuanQuenga/skydive-ios/tree/1f6c41bd18e2145209ed6330e4cd4762337c02fa), built on [cell-use](https://github.com/Raynan00/cell-use/tree/61871a1df2ffe9850c13b599318b6c4e4292daee). Upstream copyrights and notices remain in force. The release tree omits private history and personal signing files.

## Build 94

- Added a risk notice to setup and the README, bundled the disclaimer for offline reading and updated the shared permission check to require fresh approval after upgrading from earlier builds. The Apache license and upstream notices are unchanged.

## Build 93

- Updated the live instructions for ordinary web browsing and supervised messaging. Added English and Hebrew send prompts, a single-use send command and local checks for timeouts, changed screens and cancellation. Preserved service safety checks and the existing microphone, voice and shortcut configuration.

## Build 92

- Added a Notification Center command and a fixed top-left gesture. Multi-step top-edge pulls are validated before any contact. Added agent guidance and tests for complete and rejected gestures.

## Build 91

- Separated modifier and letter reports in the temporary keyboard. Added select-all and copy commands, visible paste instructions and bounded recovery after interrupted edits.
- Added an opt-in live test build and a separate test pad, plus simulated bilingual and failure cases.

## Build 90

- Updated the shortcut name, installer and recovery links to Start Voice Control. Kept the existing action identifiers.
- Added direct typing in short bursts with checks for recent screen images and interrupted sessions. Extended the local device test to check English, Hebrew, switching back and longer queries. Added input method categories to local diagnostics.

## Build 89

- Registered Skydive and Sky Dive as alternate Siri names. Added a background start action that can hand a pending cellular retry to the existing Start Skydive shortcut. Added tests for duplicate starts, cancellation, lock, permission loss and network changes.

## Build 88

- Added a local file handoff to Shortcuts, retained Files as a fallback and linked to the shortcut editor for first-run approval. Added an app-qualified Siri phrase and documented setup and troubleshooting.

## Build 87

- Renamed the automatic Siri and Action Button shortcut to Start Skydive. PocketGlide keeps its app identity, saved permissions and recovery sequence.

## Build 86

- Unified sharing checks, removed the second consent dialog, separated idle sheets from active setup and added tests for shortcut starts after export. Added home-screen access to the signed shortcut.

## Build 85

- Added a permission checklist after pairing. Users can grant microphone access, check Live Activities and approve sharing in future sessions before their first session. Updated shortcut errors and permission tests.

## Build 84

- Reserved “Start PocketGlide” for the shared Siri and Action Button shortcut, updated its export and distinguished the built-in manual start. The recovery actions and audio setup are unchanged.

## Build 83

- Unified the personal and distribution builds under the PocketGlide identity. Signing files and generated shortcuts remain local. Existing shortcuts use the same action identifiers.

## Build 82

- Added guarded on-screen keyboard switching, English and Hebrew letter entry, short key runs, layout tests and a local developer test field.
- Added ActivityKit state checks, a bounded silent resend and a reply number in the minimal presentation.

## Build 81

- Added on-device speech, text-only replies, Live Activity presentation, audio monitoring and reply history.
- Added Siri and Action Button startup, background progress and an optional locally generated shortcut. A failed route gets one VPN restart. A fresh connection failure on cellular alone can request the cellular data cycle.
- Added Control Center and App Switcher gestures, temporary keyboard attachment and disconnection, and checks for fresh screen images after input.
- Added tests, non-content diagnostics and setup documentation. The input-loop fragment adapts the earlier PNG input work with the same dependency credits.
- Replaced the original artwork, logo geometry and product branding. The repository retains some internal names for protocol, code and build compatibility. Updated unsigned packaging, optional shortcut handling, license resources and contribution documentation.

## Modified upstream files

- `.github/workflows/validate.yml`
- `.gitignore`
- `CHANGELOG.md`
- `Config/Activity.plist`
- `Config/Info.plist`
- `Config/Local.xcconfig.example`
- `Config/Project.xcconfig`
- `Docs/README.md`
- `Docs/releasing.md`
- `Docs/setup.md`
- `Examples/CellUseDemo/AudioHealth.swift`
- `Examples/CellUseDemo/BrowserLogin.swift`
- `Examples/CellUseDemo/GlideAccount.swift`
- `Examples/CellUseDemo/GlideCommands.swift`
- `Examples/CellUseDemo/GlideDiagnostics.swift`
- `Examples/CellUseDemo/GlideHome.swift`
- `Examples/CellUseDemo/GlideLive.swift`
- `Examples/CellUseDemo/GlidePanel.swift`
- `Examples/CellUseDemo/GlideReconnect.swift`
- `Examples/CellUseDemo/MicrophoneCheck.swift`
- `Examples/CellUseDemo/PhoneProbeApp.swift`
- `Examples/CellUseDemo/PhoneSetup.swift`
- `Examples/CellUseDemo/ProbeModel.swift`
- `Examples/CellUseDemo/SessionActivity.swift`
- `Examples/CellUseDemo/SkydiveAudio.h`
- `Examples/CellUseDemo/SkydiveAudio.m`
- `Examples/CellUseDemo/SkydiveBloom.swift`
- `Examples/CellUseDemo/SkydiveGlass.swift`
- `Examples/SharedBrand/SkydiveAttributes.swift`
- `Examples/SharedBrand/SkydiveEmblem.swift`
- `Examples/SkydiveActivity/SkydiveWidget.swift`
- `NOTICE`
- `README.md`
- `Scripts/build-glide-pairing.sh`
- `Scripts/package-unsigned.py`
- `Scripts/test-audio.sh`
- `Scripts/test-diagnostics.sh`
- `Scripts/test-glass.sh`
- `Scripts/test-live.sh`
- `Scripts/test-reconnect.sh`
- `Scripts/verify-release.py`
- `Sources/CellUse/PhoneInputDelivery.swift`
- `Sources/CellUseTunnel/CellUseTunnelController.swift`
- `THIRD_PARTY_NOTICES.md`
- `Templates/EmbeddedTunnel/Info.plist`
- `project.yml`

## Added files

- `Config/Shortcuts/README.md`
- `Examples/CellUseDemo/App.xcassets/PocketGlideApp.appiconset/Contents.json`
- `Examples/CellUseDemo/App.xcassets/PocketGlideApp.appiconset/PocketGlide.png`
- `Examples/CellUseDemo/IslandReplyCheck.swift`
- `Examples/CellUseDemo/KeyboardCheck.swift`
- `Examples/CellUseDemo/PhoneStartup.swift`
- `Examples/CellUseDemo/PocketGlideHero.png`
- `Examples/CellUseDemo/ReplySpeech.swift`
- `Examples/CellUseDemo/ScreenKeyboard.swift`
- `Examples/CellUseDemo/SkydiveRouteCheck.swift`
- `Examples/CellUseDemo/SkydiveSession.swift`
- `Examples/CellUseDemo/StartSkydiveIntent.swift`
- `Examples/CellUseDemo/en.lproj/AppShortcuts.strings`
- `Examples/SharedBrand/Brand.xcassets/PocketGlideIcon.imageset/Contents.json`
- `Examples/SharedBrand/Brand.xcassets/PocketGlideIcon.imageset/PocketGlideSmall.png`
- `Examples/SharedBrand/Brand.xcassets/PocketGlideMark.imageset/Contents.json`
- `Examples/SharedBrand/Brand.xcassets/PocketGlideMark.imageset/PocketGlideMark.svg`
- `Examples/SharedBrand/SilentReply.wav`
- `Licenses/Swift.md`
- `Licenses/WebRTC-BSD.md`
- `Licenses/idevice-MIT.txt`
- `MODIFICATIONS.md`
- `Patches/glide-input-loop.rs`
- `Scripts/make-skydive-shortcut.py`
- `Scripts/render-identity.swift`
- `Scripts/test-shortcut.sh`
- `Scripts/test-tunnel-restart.sh`

## Upstream assets omitted

- `Docs/Brand/skydive.webp`
- `Examples/CellUseDemo/App.xcassets/AppIcon.appiconset/Contents.json`
- `Examples/CellUseDemo/App.xcassets/AppIcon.appiconset/Skydive.png`
- `Examples/CellUseDemo/SkydiveHero.png`
- `Examples/SharedBrand/Brand.xcassets/SkydiveIcon.imageset/Contents.json`
- `Examples/SharedBrand/Brand.xcassets/SkydiveIcon.imageset/Icon.png`
- `Examples/SharedBrand/Brand.xcassets/SkydiveMark.imageset/Contents.json`
- `Examples/SharedBrand/Brand.xcassets/SkydiveMark.imageset/SkydiveMark.svg`

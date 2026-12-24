> Modified by ohadza1 for PocketGlide from JuanQuenga/skydive-ios (1f6c41b). See MODIFICATIONS.md.

# PocketGlide · Build 94

Read the new safety notice in Session permissions before allowing sharing. If you are upgrading, review it once in the app before using Siri or the Action Button again. The [full disclaimer](DISCLAIMER.md) is also available offline in Settings.

## Build 93

Web searches, links, articles and summaries are enabled in live sessions. A request to send a message now calls for a separate spoken approval of the visible draft. The app checks for screen changes and expires the request after 45 seconds.

## Build 92

Ask “Open Notification Center” or “פתח את מרכז העדכונים” during a session. PocketGlide now recognizes a top-left pull, including when the agent sends the drag in several steps.

## Build 91

Improved handling of Shift and Command, longer English text, English and Hebrew changes, selection and interrupted edits. Added supervised voice-driven device tests and 200 simulated typing cases. The existing audio and Start Voice Control setup are unchanged.

## Build 90

The saved shortcut is now **Start Voice Control**. Rename an existing **Start Skydive** shortcut in place. PocketGlide waits for a recent screen image before direct English typing and uses visible keys for Hebrew and layout changes. The local diagnostic report records the input method without recording the text.

## Build 89

“Hey Siri, start Skydive” can now reach PocketGlide directly, including when Siri hears “Sky Dive”. Keep the saved Start Skydive shortcut installed for automatic cellular recovery.

## Build 88

Open the signed shortcut directly from PocketGlide. The setup screen explains how to approve the first run. If Siri misses the saved shortcut name, try “Start Skydive in PocketGlide” for a direct start with manual cellular recovery.

## Build 87

Say **“Hey Siri, start Skydive”** or assign **Start Skydive** to the Action Button. The app is still PocketGlide. If you already installed **Start PocketGlide** for this app, rename it in Shortcuts.

## Build 86

Home and shortcut startup now use the same saved sharing approval. The Action Button can start after exporting the shortcut with Settings or a completed checklist still open. Use **Siri and Action Button** on the home screen to install a replacement shortcut.

## Build 85

After pairing, tap **Set up permissions** below **Start session** to prepare for Siri and the Action Button without starting a live session. The checklist links to Settings if access is disabled.

## Build 84

Siri and the Action Button now share the “Start PocketGlide” shortcut and its cellular recovery steps. Rename your existing Auto shortcut in place. The built-in manual command is “Start PocketGlide manually”.

## Build 83

The personal and release builds now use the same PocketGlide name, artwork and source. Existing installations can upgrade in place with the same signing team and bundle ID. The Action Button keeps its existing app intent identifiers.

## Build 82

English and Hebrew can now be entered via the visible keyboard. The client checks for the right key layout before typing and stops on a missing layout. Text-only replies now get a silent recovery attempt if ActivityKit retained an older state.

## Build 81

This independent release starts from Skydive for iOS 0.22.1. See [MODIFICATIONS.md](MODIFICATIONS.md) for the changes. The history below belongs to the upstream project.

# Changelog

## 0.1.0-alpha.2

- Optional `CellUseTunnel` SwiftPM product with an embedded packet-tunnel provider
  and host connection controller.
- App-extension template, signing entitlements and standalone iOS host example
  for developers bundling the connection inside their own apps.
- IPv4 route validation, packet checksum/payload tests and unsigned iOS
  app/extension build checks.

## 0.1.0-alpha.1

Initial developer preview, derived from Phone Probe build 20.

- Root `CellUse` Swift package: observation/action protocol, ordered runner,
  bounded input delivery, replay/freshness checks and redacted diagnostics.
- Separate `CellUseRuntime` Apple adapter with native session ownership checks,
  cancellation, screenshots and tap/swipe/US-ASCII input.
- Reference iOS app branded cell-use (build 21), including local VPN routing,
  pairing, ordinary/continued background work and scripted experiments.
- Pinned, checksum-verified DeviceHub/idevice transport patches and build scripts.
- Apache-2.0 original source, retained upstream notices, setup and integration docs.

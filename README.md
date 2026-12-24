> Modified by ohadza1 for PocketGlide from JuanQuenga/skydive-ios (1f6c41b). See [changes from upstream](MODIFICATIONS.md).

<div align="center">
  <img src="Examples/SharedBrand/Brand.xcassets/PocketGlideIcon.imageset/PocketGlideSmall.png" width="104" alt="">
  <h1>PocketGlide</h1>
  <p>Control your iPhone by voice across apps.</p>
  <p><a href="#build-for-iphone">Install</a> · <a href="#first-session">Pair and start</a> · <a href="#start-with-siri-or-the-action-button">Siri and Action Button</a> · <a href="#troubleshooting">Troubleshooting</a> · <a href="#credits">Credits</a></p>
</div>

**Experimental · iOS 27 · Build 94**

PocketGlide is an independent iPhone client for Skydive, based on [JuanQuenga’s Skydive for iOS](https://github.com/JuanQuenga/skydive-ios/tree/1f6c41bd18e2145209ed6330e4cd4762337c02fa) and [Raynan Wuyep’s cell-use](https://github.com/Raynan00/cell-use). It adds local spoken replies, silent Dynamic Island updates, Siri and Action Button startup, connection recovery and bilingual typing. This project is unaffiliated with Apple, OpenAI and the upstream maintainers.

**New here?** [Build on your Mac](#build-for-iphone) → [Pair your iPhone](#first-session) → [Set up hands-free startup](#start-with-siri-or-the-action-button).

**Already installed?** Skip to [First session](#first-session), [update an older build](#updating-an-existing-install) or [fix a problem](#troubleshooting).

You can put the Mac away after setup. The iPhone connects directly to OpenAI and uses an embedded local VPN to control itself. There is no Mac relay, VPS or separate VPN app to run.

> [!WARNING]
> **Use PocketGlide at your own risk.** This experimental app is provided as is. The agent can act on the wrong screen, send unintended messages or expose private data. Read the [full disclaimer](DISCLAIMER.md) and [license](LICENSE) before installing. Warranty and liability limits apply only as permitted by law.
>
> A live session shares your **screen, visible notifications and microphone with OpenAI** and lets the agent tap and type on your phone. Keep sensitive information off screen and supervise it. To stop, return to PocketGlide and tap **Stop session**. Going Home or switching apps keeps sharing active.

## Build for iPhone

### 1. Check what you need

| You need | What to check |
|---|---|
| Mac | Install **Xcode 27** with iOS support, open it once and finish installing its components. This guide uses [Homebrew](https://brew.sh/) for command-line tools. |
| iPhone | Use a physical iPhone running **iOS 27**, connected to Wi-Fi for setup. Have a data cable ready for first-time Xcode pairing. A simulator cannot test phone control. |
| Apple signing | Sign in to Xcode with an Apple Developer Program team that supports [Network Extensions](https://developer.apple.com/help/account/reference/supported-capabilities-ios). The embedded VPN needs the packet tunnel capability. A free Personal Team is insufficient for this configuration. |
| ChatGPT | Use an account that already has access to Skydive. PocketGlide uses ChatGPT sign-in. You do not need an API key, a separate server or a Skydive installation on the Mac. Service access can change. |

### 2. Prepare the phone in Xcode

1. Unlock the iPhone, connect it to the Mac and accept **Trust** if prompted. Select the iPhone in Xcode’s device list and let Xcode prepare it.
2. On the iPhone, open **Settings → Privacy & Security → Developer Mode**. Turn it on, restart when asked, unlock and confirm. See [Apple’s Developer Mode guide](https://developer.apple.com/documentation/xcode/enabling-developer-mode-on-a-device).
3. Wait for Xcode to show the iPhone as available. **Pair with PocketGlide** appears later, when the installed app is displaying its pairing code.

### 3. Get the tools and source

Open **Terminal** on the Mac. Run these commands in the same window. If you already have Rust through rustup and both `cargo` and `rustup` work, skip the two rustup lines.

```sh
brew install xcodegen ripgrep
brew install rustup
export PATH="$(brew --prefix rustup)/bin:$PATH"
xcodebuild -version
command -v git python3 xcodegen rg rustup cargo
```

Check that `xcodebuild -version` says **Xcode 27.x** and that you see a path for every tool. [Homebrew’s rustup package](https://formulae.brew.sh/formula/rustup) may need the `export PATH` line again in a new Terminal window.

For a new checkout, run the following. If you already have the code, open Terminal in the folder containing `project.yml` and skip the clone. For a fork or private copy, use its **Code → HTTPS** URL in place of the one below.

```sh
git clone https://github.com/ohadza1/pocketglide-ios.git PocketGlide
cd PocketGlide
```

### 4. Set your signing identity

Run this from the project folder. It keeps any existing local settings.

```sh
cp -n Config/Local.xcconfig.example Config/Local.xcconfig
open -e Config/Local.xcconfig
```

Replace the two values in the file and save it as plain text. Use a unique bundle ID and your [10-character Apple Team ID](https://developer.apple.com/help/glossary/team-id/) from **Membership details**. The values below are examples.

```xcconfig
PROBE_BUNDLE_ID = com.yourname.pocketglide
PROBE_TEAM = ABC1234567
```

The project derives the VPN and Live Activity identifiers by adding `.tunnel` and `.activity`. Keep the same team and bundle ID for updates. Keep `Config/Local.xcconfig` and generated `.shortcut` files out of Git.

### 5. Generate the shortcut and build

For **Siri, the Action Button and automatic cellular recovery**, run this after saving your settings and **before** building. It creates a signed shortcut for your app identity. Skip it if you only want to start sessions inside PocketGlide.

```sh
python3 Scripts/make-skydive-shortcut.py
```

Now run the build. The first run downloads dependencies and may take several minutes.

```sh
bash Scripts/build-macos.sh
```

The [build script](Scripts/build-macos.sh) prepares Device Hub, installs the pinned Rust toolchain and iOS targets, builds the native bridge, generates the Xcode project, compiles an unsigned app and runs both Swift test suites. Wait for the script to finish successfully, including tests after the build. The unsigned IPA in `.build` is a build artifact. **Use Xcode to install the app.**

### 6. Install on your iPhone

```sh
open CellUseDemo.xcodeproj
```

1. In Xcode choose the **CellUseDemo** scheme and your connected **iPhone** as the destination. The app appears on the phone as **PocketGlide**.
2. Check **Signing & Capabilities** if prompted. Use automatic signing with the same team for the app, tunnel and Live Activity.
3. Choose **Product → Run**. Wait for PocketGlide to open. If Xcode is still debugging, stop the run and reopen PocketGlide from the iPhone Home Screen.

## First session

Follow these steps **on the iPhone**. First you pair Xcode with the phone for installation. Here you pair PocketGlide with the same phone for touch control.

1. **Sign in.** Open PocketGlide and tap **Connect ChatGPT → Continue**. Review the request on OpenAI’s page. It may mention Codex. Return to the app after approval. Your sign-in is stored in the iPhone Keychain.
2. **Connect the phone.** Keep it unlocked, upright and on Wi-Fi. Tap **Set up phone control → Continue**. Allow **Local Network** and the **VPN configuration** if you agree. This may disconnect another VPN.
3. **Pair when prompted.** If a list appears, select this iPhone. If you see **Pair this iPhone**, follow these steps.
   - In PocketGlide, tap **Start pairing** and wait for **six digits** to appear.
   - Open iPhone **Settings → Privacy & Security → Developer Mode → Pair with PocketGlide**.
   - Enter your iPhone passcode if requested, then the six digits. Keep the code private. Return to PocketGlide.
4. **Check the connection.** Wait for **Phone control is ready** with **Screen connected** and **Touch controls ready**. Tap **Done**. Future starts reuse this pairing.
5. **Approve permissions.** Tap **Set up permissions** below **Start session**. This checklist leaves sharing off.
   - Tap **Allow microphone access**. Read the warning and open **Risks and disclaimer** for details. Tap **I understand the risks and allow sharing** only if you agree to sharing in future sessions.
   - If prompted, use **Open Settings** to enable Live Activities, then return to PocketGlide.
   - When you see **App permissions ready**, tap **Done**. The link changes to **Siri and Action Button**.
6. **Test one safe task.** Pick **Voice only** or **Text only**. With a non-sensitive screen visible, tap **Start session**. Wait for **Listening** and say “Open Calculator and tap seven.” Check that Calculator shows 7.
7. **End the test.** Tap the Live Activity or reopen PocketGlide. **Pause** suspends sharing. **Stop session** ends the session and clears the reply history.

## Start with Siri or the Action Button

Complete the [permission checklist](#first-session) first. **Shortcuts needs its own first run on the iPhone.** You do not need to add a shortcut on your Mac.

1. In PocketGlide tap **Siri and Action Button → Add “Start Voice Control”**. Review it in Shortcuts and tap **Add Shortcut**. If the preview fails, choose **Save to Files instead**, then open the saved file in Files.
2. Unlock the iPhone and hide sensitive content. In Shortcuts tap **Start Voice Control** once, or use **Open shortcut editor → Play** in PocketGlide. Review each request. Choose **Always Allow** if offered and you want iOS to remember it. See [Shortcuts privacy settings](https://support.apple.com/guide/shortcuts/apd961a4fc65/ios).
3. **This starts a real session.** Verify it connects, then return to PocketGlide and tap **Stop session**. A second start does nothing while a session is active or paused.
4. **Siri** — Say “Hey Siri, start Voice Control.” If Siri chooses another feature, try “Hey Siri, run the shortcut Start Voice Control.” [Siri uses the saved shortcut name](https://support.apple.com/guide/shortcuts/apd07c25bb38/ios).
5. **Action Button** — On a supported iPhone, open **Settings → Action Button → Shortcut → Choose a Shortcut** and select **Start Voice Control**. Press and hold the button to start.

Keep the shortcut named **Start Voice Control**. The built-in phrase “Hey Siri, start Skydive in PocketGlide” can also request recovery through this shortcut. “Hey Siri, start PocketGlide manually” retries the local VPN while leaving cellular data alone. iOS may ask you to unlock, continue or briefly open Shortcuts.

### What happens on Wi-Fi and cellular

The phone needs both internet access to OpenAI and a working local connection for screen and touch control. The embedded VPN routes control traffic back to this iPhone. A working browser alone does not prove that phone control is connected.

- **On either network**, a failed local connection can trigger one restart of PocketGlide’s saved VPN. Wi-Fi stays on.
- **On cellular alone**, if that retry still fails with an eligible connection error, the saved shortcut can temporarily turn cellular data off, retry control, then turn data back on and finish startup. This interrupts Personal Hotspot. Use Wi-Fi if another device relies on the hotspot.
- **If prompted to switch manually**, follow **Data off** and **Data on** in Control Center. Close Control Center after each change. Respond promptly to **Data off** and restore data as soon as you see **Data on**, even if startup stops. If interrupted, check cellular data is back on yourself.

<details>
<summary>Inspect the shortcut and startup indicators</summary>

The phone icon means PocketGlide is finding this iPhone, the dots mean connecting, and the cyan dot means sharing. In the shortcut editor, **Start Skydive Automatically** runs first. Only a `Retry` result runs **Set Cellular Data Off → Retry Skydive Controls → Set Cellular Data On → Finish Skydive Startup**. The final **Nothing** action discards output. The handoff expires and cannot resume an abandoned session after the app restarts.

</details>

## Replies

Choose one mode on the home screen or under **Settings → Voice & replies**. Both modes use the microphone for commands.

| Mode | Where replies appear |
|---|---|
| **Voice only** (default) | The phone speaks replies locally. The Island shows session status. Use **Preview voice** before connecting. PocketGlide prefers Ava (Premium) when installed and uses a Hebrew voice for Hebrew replies. |
| **Text only** | Replies appear inside PocketGlide. While you use other apps the Dynamic Island can show a number and short preview. Press and hold for more. The app requests silent expansion, but iOS controls when it expands. |

Tap **Replies** during the session for up to 24 recent replies. Stop clears that history. The Lock Screen shows status only. A tap or text entry by the agent does not automatically produce a reply.

## Browsing and messages

Ask for a search, a link or an article summary. A login, paywall or service safety check can still stop the task. Handle credentials, permissions and final purchase approval yourself.

Ask for a **draft** to leave it unsent. If you ask to send, check the visible recipient, text and attachments. Wait for the question in your selected reply mode, then answer aloud with “Yes, send it” or “כן, שלח”. Say “Cancel” or “ביטול” to leave it unsent. After changes, ask again. Check the conversation before retrying an uncertain send.

**Supervise sends.** The agent interprets speech and identifies Send buttons. PocketGlide cannot authenticate the speaker or recognize every tap’s purpose. After the agent requests confirmation, ordinary taps and typing pause. The dedicated send command is single-use and expires after 45 seconds. An in-memory image comparison can miss small edits or reject harmless animations. The confirmation logic has local tests. The full spoken flow still needs verification on a live device.

## System screens and keyboard

- **System screens.** Try “Open Notification Center,” “Open Control Center” or “Show the App Switcher.” PocketGlide uses a top-left pull, top-right pull or bottom swipe with a hold. It may first go Home from its listening screen. Opening Notification Center exposes the notifications to the live session. The agent is instructed to leave them untouched unless asked.
- **English and Hebrew.** On the iPhone, enable both Apple keyboards under **Settings → General → Keyboard → Keyboards**. Use the standard full-width layout in portrait. Try entering “Hello” and then “שלום” in a blank note. For mixed text, give one language at a time if the app struggles.
- **Copy and paste.** Specify the source and destination. Copy replaces your clipboard. The agent checks the selection and uses the visible iOS Paste menu. PocketGlide does not read clipboard contents directly. Anything visible after pasting can be shared.

## Troubleshooting

[Build and install](#build-and-install) · [Pairing and connectivity](#sign-in-pairing-and-connectivity) · [Siri and replies](#siri-action-button-and-replies) · [Typing and actions](#phone-control-and-typing)

**Start here.** End any session, unlock the phone and open PocketGlide’s gear menu. Run **Test phone control** to check screen capture over the local VPN and **Test microphone** to check audio. Both checks run locally. If both work, try the Calculator task from [First session](#first-session) before testing Siri or the Action Button.

### Build and install

| Symptom | What to try |
|---|---|
| `Missing build tool: cargo` or `rustup` | In the current Terminal window run `export PATH="$(brew --prefix rustup)/bin:$PATH"` if installed through Homebrew. Run `command -v cargo rustup`, then retry the build. |
| `brew` is missing | Install [Homebrew](https://brew.sh/) and follow its Terminal setup steps. Reopen Terminal and run the tool commands again. |
| Xcode version error or missing iOS SDK | Open Xcode 27, install iOS support and select this Xcode under **Settings → Locations → Command Line Tools**. Recheck `xcodebuild -version`. |
| Missing `CellUseDemo.xcodeproj`, Device Hub or Rust framework | Start from the project root and run `bash Scripts/build-macos.sh`. XcodeGen alone skips dependency preparation. If the script reports a revision or checksum mismatch, keep your edits and test a fresh checkout in a different folder. |
| Signing or provisioning fails | Check your team, unique bundle ID and packet tunnel entitlement. Resolve signing for all three targets. If a free team cannot sign Network Extensions, use a team with that capability. |
| iPhone unavailable or developer image missing | Connect by data cable, unlock, trust the Mac and let Xcode prepare the phone. Retry after preparation. A phone or Xcode update can require this again. |
| Shortcut generation fails | Confirm both local signing values are filled in and the Mac’s `shortcuts` command is available. You can skip the shortcut, install the app first and add it in a later build. |
| No **Add “Start Voice Control”** button | Finish the checklist. Confirm `Config/Shortcuts/Start Voice Control.shortcut` exists on the Mac. If missing, run the [shortcut generator](#5-generate-the-shortcut-and-build), then `xcodegen generate` and reinstall from Xcode. |

### Sign-in, pairing and connectivity

| Symptom | What to try |
|---|---|
| Sign-in loops or closes | Tap **Sign in with a code instead → Continue**, then **Copy code & open OpenAI**. Approve on OpenAI’s page. Request a fresh code if it expires. This code is separate from the six-digit phone pairing code. |
| Sign-in works but OpenAI declines the session | Check account access and **Settings → Usage & last run**. Sign in again if the session expired. A service change can break this unofficial client even when local control works. |
| Developer Mode is missing | Start pairing the iPhone with Xcode first. Enable Developer Mode and complete the restart. |
| Developer Mode is on but PocketGlide is missing | In PocketGlide start pairing and wait for the six digits **before** opening iPhone Settings. Reopen Developer Mode while the code is active. Use **Restart pairing** for a fresh code. Look for **Pair with PocketGlide**, even if you previously used Skydive. |
| Setup still looks incomplete after permissions | Check **Microphone**, **Live Activities** and **Session sharing** in the checklist. Use **Open Settings** for denied access. If you see two PocketGlide icons, confirm which installation owns the pairing and the shortcut before removing anything. |
| “Couldn’t reach this iPhone” or “Session activation failed” | Keep the phone unlocked and upright. Check Local Network access, pause a conflicting VPN and try **Settings → Phone control → Reconnect** if offered. Test on Wi-Fi first. A failed route alone does not mean you need to pair again. |
| Wi-Fi works but cellular stalls, with or without Personal Hotspot | Try the saved shortcut and let [connection recovery](#what-happens-on-wi-fi-and-cellular) finish. Restore cellular data if necessary. Use Wi-Fi if the local link still fails. A hotspot can lose service during recovery, but we also saw failures with the hotspot off. |
| Another VPN disconnected | PocketGlide’s local VPN can replace Tailscale or another active VPN. Stop the session, then open **Settings → Phone control → … → Disconnect** in PocketGlide and reconnect your other VPN. Stopping a session can leave the local tunnel ready for next time. |

### Siri, Action Button and replies

| Symptom | What to try |
|---|---|
| Siri says “I don’t understand” or starts another feature | Run the shortcut tile first. Check its exact name and remove ambiguity from duplicate names. Open PocketGlide once after updating. Try “Hey Siri, run the shortcut Start Voice Control” or “Hey Siri, start Skydive in PocketGlide.” |
| Action Button opens the app or asks for permission | Confirm the button points to the saved shortcut. Run it once in Shortcuts and review **Details → Privacy** if access was denied. iOS may require an unlock or show an app during recovery. |
| Shortcuts shows a French summary or asks to output “Done” | Tap **Edit** to inspect the actual actions. A generated summary may be translated. An older shortcut can still return text. Check for the final **Nothing** action and import the current shortcut if missing. |
| No text in the Dynamic Island | Select **Text only**, allow Live Activities, start a session and switch to another app. Ask a direct question. Voice only shows status. An iPhone without a Dynamic Island can still show in-app replies. |
| The Island stops expanding or misses a reply | Press and hold it or check **Replies** before stopping. Rapid replies can merge. Under **Usage & last run**, compare text replies, Island updates and expansion requests. The app retries a missing update once. These counters cannot verify that iOS actually expanded the Island. |
| The agent cannot hear you while speaking | Turn on **Settings → Voice & replies → Listen during replies**. Tap **Skip** to interrupt playback. For speaker echo, lower the volume or turn listening during replies off. That setting pauses input until shortly after playback. |
| Voice pauses, disappears or uses a different voice | Test **Preview voice**. Download Ava (Premium) if available under **iPhone Settings → Accessibility → Read & Speak → Voices**. After record-only microphone recovery, start a new session to restore speech. |
| Screen recording loses your voice or saves harsh static | Stop recording and avoid replaying harsh audio. Test the microphone and Voice Memos with PocketGlide stopped. If both are silent, restart the iPhone. Try **Text only** when recording. Simultaneous recording and speech have been unreliable on some builds. |

### Phone control and typing

| Symptom | What to try |
|---|---|
| Spotlight or WhatsApp stops after a few letters | Wait for focus and the screen to settle. Check the actual field. Ask for just the missing suffix. After three closely spaced failures, edits pause for eight seconds. The same interrupted phrase can be blocked for 12 seconds to avoid duplicates. |
| Keyboard disappears or the wrong language appears | Wait for the temporary keyboard to detach, then tap the field again. Check both standard Apple layouts and portrait orientation. If necessary, use the globe once yourself. Custom and one-handed layouts can confuse detection. |
| Agent seems stuck or a system panel stays closed | Check the screen and **Replies**. Tell it what is visible and give one next step. iOS can ignore edge gestures. Open the panel yourself if needed. Pause or stop if actions look wrong. |
| Message stays in drafts | Verify the recipient and text. Let the question finish, then answer aloud. If the screen changed or the request expired, check whether anything was sent before asking again. A service safety or confirmation request can also stop a session. |

If you report an issue, include the build, iOS version, network, reply mode, task and redacted error. Check **Usage & last run** before another session replaces the report. Omit pairing codes, signing files, account details, private screenshots and messages.

## Updating an existing install

**Upgrading from build 93 or earlier?** Open PocketGlide after installing the update. Tap **Set up permissions** and review the new warning once. Until you approve sharing again, the app, Siri and the Action Button cannot start a session. You can keep your existing pairing and shortcut.

1. Stop any session. Keep the same Apple team and bundle ID. Changing the bundle ID can install a second app and leave the shortcut pointing at the old one.
2. Update your code. For an unmodified Git checkout use `git pull --ff-only` in the repository folder. Keep your local signing file. Regenerate the shortcut if its actions or signing identity changed.
3. Rerun `bash Scripts/build-macos.sh` to rebuild the native keyboard and tunnel components. Reopen the project, run on the same iPhone and open PocketGlide once.
4. If only the shortcut name changed, rename the existing shortcut to **Start Voice Control**. If it targets an old install or has outdated actions, import the new shortcut, review its permissions and reassign the Action Button. Older names include **Start Skydive**, **Start PocketGlide** and **Skydive Auto**.

## Privacy and control

> [!IMPORTANT]
> **Start session** shares your microphone and entire screen, including visible notifications. After the first confirmation, sharing starts with one tap. Returning to the app keeps sharing active until you pause or stop.

- **Your controls** · Review **Settings → Risks and disclaimer** at any time. Use **Settings → Ask before sharing next time** to restore the confirmation. Sign out in Settings to remove the saved ChatGPT session.
- **Your data** · The local report records timings, command categories, typing methods and outcomes. It excludes screenshots, audio, transcripts, typed text and coordinates. A new session replaces the report.
- **Your usage** · **Settings → Usage & last run** shows available account limits and estimates the change during a session. Rounding, delayed updates and other activity can affect the estimate.
- **Your safety** · A delivered tap can still hit the wrong target. Supervise actions, silence sensitive notifications and pause before opening private screens. Avoid purchases, passwords and destructive actions.

### Screen capture and microphone

PocketGlide streams a sequence of screenshots over WebRTC. It skips duplicate frames, waits for fresh images after taps and checks whether a list is still moving after a scroll. Fast animations can still make the next action take longer.

Use **Settings → Test microphone** to check sound locally without starting a session. **Test phone control** checks screenshot capture over the local VPN. Neither test sends audio or screenshots to OpenAI.

<details>
<summary><strong>Why we left out HEVC capture and Automation Mode</strong></summary>

- **HEVC display streaming.** During testing, both PocketGlide and Voice Memos received silence, even after PocketGlide closed. Restarting the iPhone restored sound. An [Apple engineer explains](https://developer.apple.com/forums/thread/837948) that interactive Device Hub sessions disable microphone and camera input for privacy. That makes the display service a likely cause. We couldn't confirm why the silence persisted or isolate the codec itself.
- **Automation Mode.** We tried reading the accessibility state of switches before tapping them. iOS sometimes requested a passcode on every session, startup could stall, and the automation indicator sometimes remained after Stop. This build uses screenshots to locate controls. Check important results, especially alarms.

</details>

## Inside the app

| Layer | What it does |
|---|---|
| [SwiftUI](Examples/CellUseDemo/GlideHome.swift) · [Metal](Examples/CellUseDemo/SkydiveGlass.swift) | Renders the glass mark and manages session controls. The animation respects Reduce Motion. |
| [WebRTC](Examples/CellUseDemo/GlideLive.swift) | Carries microphone audio, screen frames, commands and acknowledgments directly between the phone and the remote service. |
| [Frame processing](Examples/CellUseDemo/SkydiveRenderer.swift) | Resizes screen images off the main thread and skips identical frames when the screen is idle. |
| [Touch delivery](Examples/CellUseDemo/GlideCommands.swift) | Maintains contact through a drag and rejects queued input from an earlier screen after navigation. |
| [Live Activity](Examples/SkydiveActivity/SkydiveWidget.swift) | Shows session status on the Lock Screen and Dynamic Island. |
| [Local diagnostics](Examples/CellUseDemo/GlideDiagnostics.swift) | Records the last run and separates screen processing time from command execution. |

<details>
<summary><strong>Run the app checks on macOS</strong></summary>

```sh
set -e
for check in audio live reconnect login diagnostics renderer glass shortcut tunnel-restart; do
  bash "Scripts/test-${check}.sh"
done
```

The glass test needs a Metal-capable Mac. These checks cover local behavior. Voice recognition, account access and accurate placement on the Home Screen still require a physical-device test.

</details>

### Developer checks on a phone

Use a non-sensitive test screen. These first two checks need a Debug build. Set one launch argument in **Product → Scheme → Edit Scheme → Run → Arguments**. Remove it before normal use.

- `--check-skydive-voice` renders a fixed phrase locally and writes voice availability and synthesis status to `Library/Caches/skydive-voice-check-55.txt`.
- `--check-keyboard82` uses the local phone connection to compare English and Hebrew samples, layout changes and keyboard recovery. Keep the test field active. The output at `Library/Caches/keyboard-check82.json` contains results and layout codes.
- The [opt-in live iPhone test guide](Scripts/LiveTyping/README.md) uses a separate test pad for real spoken commands, editing and copying. It starts real sessions with OpenAI. The clipboard test replaces the clipboard.

<details>
<summary>How text entry works</summary>

The app waits for recent frames between bursts of up to ten direct keystrokes. One command can contain up to 96 printable US ASCII characters or 32 Hebrew letters and spaces. Longer passages need separate commands. Hebrew uses visible keys. After Hebrew, the app checks the layout and uses visible keys for the first short English word or phrase. The temporary hardware keyboard detaches after 450 ms of inactivity. Ordinary typing does not use the clipboard.

</details>

See [Contributing](CONTRIBUTING.md) for package tests and [source release notes](Docs/releasing.md) for the public repository checklist. Other guides under `Docs/` describe the original cell-use SDK and may use different setup steps.

## Credits

- [JuanQuenga/skydive-ios](https://github.com/JuanQuenga/skydive-ios/tree/1f6c41bd18e2145209ed6330e4cd4762337c02fa) provided the iOS app and Skydive integration, version 0.22.1. [Raynan Wuyep and the cell-use contributors](https://github.com/Raynan00/cell-use/tree/61871a1df2ffe9850c13b599318b6c4e4292daee) built the underlying SDK.
- The app uses [Javier Soto’s Device Hub](https://github.com/JaviSoto/device-hub-ios), [Jackson Coxson’s idevice](https://github.com/jkcoxson/idevice) and [WebRTC](https://github.com/stasel/WebRTC).
- [Freefall’s protocol notes](https://github.com/colonelpanic8/freefall/blob/main/docs/protocol.md) informed live replies. [anandx’s proposal](https://github.com/JuanQuenga/skydive-ios/pull/5) inspired Live Activity replies. [Mobile Dive’s cellular tests](https://github.com/PallavAg/mobile-dive/blob/main/Docs/Investigations.md#cellular-startup) informed network recovery.

## License

PocketGlide modifications by [ohadza1](https://github.com/ohadza1) are released under [Apache 2.0](LICENSE). See [NOTICE](NOTICE), [changes from upstream](MODIFICATIONS.md) and [third-party licenses](THIRD_PARTY_NOTICES.md). Dependencies retain their own terms. Product names identify the services and upstream work. No rights to third-party brands or artwork are granted.

> Modified by ohadza1 for PocketGlide from JuanQuenga/skydive-ios (1f6c41b). See MODIFICATIONS.md.

<div align="center">
  <img src="Examples/SharedBrand/Brand.xcassets/PocketGlideIcon.imageset/PocketGlideSmall.png" width="104" alt="">
  <h1>PocketGlide</h1>
  <p>Control your iPhone by voice across apps.</p>
  <p><a href="#build-for-iphone">Build</a> · <a href="#first-session">First session</a> · <a href="#privacy-and-control">Privacy</a> · <a href="#credits">Credits</a></p>
</div>

PocketGlide is an independent iOS client for Skydive. It builds on [JuanQuenga’s Skydive for iOS](https://github.com/JuanQuenga/skydive-ios/tree/1f6c41bd18e2145209ed6330e4cd4762337c02fa) and [Raynan Wuyep’s cell-use](https://github.com/Raynan00/cell-use). This version adds local spoken replies, silent Dynamic Island updates, Siri and Action Button startup, connection recovery and changes to keyboard handling.

**Experimental · iOS 27 · Build 93.** You need a Mac for the initial build, a physical iPhone and a ChatGPT account with access to Skydive. After setup the iPhone runs independently. Service changes may break sign-in or sessions. This project is unaffiliated with OpenAI, Apple and the upstream maintainers.

> [!IMPORTANT]
> Starting a session shares your screen and microphone with OpenAI and allows actions on your phone. After setup, Siri and the Action Button can start sharing in the background. Supervise each session. On cellular, the Start Voice Control shortcut can briefly interrupt data and Personal Hotspot. [Read how recovery works](#start-with-siri-or-the-action-button).

## Replies

- Open **Settings → Voice & replies → Preview voice** to try the installed English voice without a live session. PocketGlide prefers Ava Premium and uses an installed Hebrew voice for replies containing Hebrew. Choose **Voice only** or **Text only** on the main screen or in Settings. Text only requests silent Dynamic Island expansion for background replies.
- A live session still shares your screen and microphone with OpenAI. Speech synthesis happens on the phone. Only the agent’s text annotations are spoken. Keyboard commands and tap receipts are never used as replies.
- You can speak while PocketGlide answers. Tap **Skip** to stop playback. If speaker echo causes false commands, lower the volume or turn off **Settings → Voice & replies → Listen during replies**. Turning it off restores the original microphone pause during speech and for a quarter second afterward. If the app recovers the microphone using its record-only mode, replies remain visual until the next session.
- The compact Dynamic Island shows a reply number and a short preview when space permits. Press and hold it to read more. The latest text survives drawing clears until the next reply, pause, or session end. iOS controls automatic expansion. Rapid replies can share one Island update. The Lock Screen layout only shows session status. Open **Replies** inside PocketGlide for the last 24 replies. They clear on session end. Replies could be audible to others and visible in shared screen images.

### Test on a phone

1. Preview the voice and confirm the selected speaker or headphones play the phrase clearly.
2. Start a supervised session on a non-sensitive screen. Ask “What is twelve times seven? Say the answer without touching the screen.” Check for one spoken reply and one history entry.
3. Ask “Open Calculator, tap seven, and tell me which number is displayed.” Verify the actual result and background speech in Voice only. Ask a follow-up while the reply plays. Confirm the agent hears it, then try again during an iPhone screen recording with the recording microphone on. Check that the assistant never responds to its own voice.
4. Try Skip, Pause, Resume and Stop. Verify that Stop ends speech and clears the history. Select Text only and repeat. Verify the Dynamic Island updates without speech or a chime.

For an offline Debug check, launch with `--check-skydive-voice`. The app renders a fixed English phrase into memory and writes only the selected voice, Hebrew availability and synthesis status to `Library/Caches/skydive-voice-check-55.txt`. It does not start a control session.

## Start with Siri or the Action button

**Run Start Voice Control once in Shortcuts before using Siri or the Action Button.** PocketGlide's permission checklist and the iPhone's permission to run a shortcut are separate.

1. **Prepare PocketGlide.** Sign in, pair your iPhone and tap **Set up permissions** under **Start session**. Allow microphone access, check Live Activities and review sharing consent. Completing the checklist leaves sharing off.
2. **Add the shortcut.** Tap **Siri and Action Button → Add “Start Voice Control”**. Review the actions in Shortcuts and tap **Add Shortcut**. If the preview doesn't appear, choose **Save to Files instead**, save the file, then open it in Files. Skip this step if **Start Voice Control** already targets this installation.
3. **Run once and approve access.** Unlock the iPhone and keep sensitive content off screen. In PocketGlide, tap **Open shortcut editor**, then tap **Play**. You can also tap the **Start Voice Control** tile in Shortcuts. Review each request and allow the PocketGlide action if you agree. If offered, **Always Allow** remembers that decision and **Allow Once** may prompt again. Wording varies with iOS and the actions reached. See [Apple’s shortcut privacy guide](https://support.apple.com/guide/shortcuts/apd961a4fc65/ios).
4. **Stop the test session.** That first run starts real screen and microphone sharing with OpenAI and enables phone control. Tap the Live Activity to return to PocketGlide, then tap **Stop session**. An already running session ignores a second start.
5. **Use either trigger.** Say **“Hey Siri, start Voice Control”** on the iPhone. For the button, go to **Settings → Action Button → Shortcut → Choose a Shortcut** and select the saved **Start Voice Control** shortcut. Press and hold the button. Leave the saved shortcut named **Start Voice Control** so both triggers can use it for cellular recovery.

**Seeing a colored card in another language?** On iOS 27, Shortcuts can show an Apple Intelligence summary that translates “Skydive” literally. Tap **Edit** to inspect the actual actions. The first action should be **Start Skydive Automatically** from PocketGlide. To skip the generated summary for all shortcuts, choose [Settings → Apps → Shortcuts → Open Shortcuts To → Editor](https://matthewcassinelli.com/ios-27-open-shortcuts-to-editor-instead-of-describe-a-shortcut/) if available.

### If Siri says “I don’t understand”

- **Try the tile first.** If it fails, resolve any remaining permissions or setup errors in Shortcuts and PocketGlide. If you denied access, review the shortcut’s **Details → Privacy** settings and run it again.
- **Check the name.** [Siri uses the saved shortcut name](https://support.apple.com/guide/shortcuts/apd07c25bb38/ios). Check for a duplicate such as **Start Voice Control 2**. Try **“Hey Siri, run the shortcut Start Voice Control”**. The built-in PocketGlide actions still recognize the alternate names **Skydive** and **Sky Dive**. The saved shortcut is **Start Voice Control**. After updating, open PocketGlide once to refresh its shortcuts.
- **Try the built-in command.** Say **“Hey Siri, start Skydive in PocketGlide”** to request the same recovery through the app. To retry the VPN while leaving cellular data unchanged, say **“Hey Siri, start PocketGlide manually”**.

### Installing and upgrading

- **Building from source** — After configuring your signing team and bundle ID, run `python3 Scripts/make-skydive-shortcut.py` before generating the Xcode project. The installer appears only in builds containing the signed file.
- **Upgrading in place** — With the same team and bundle ID, rename an existing **Start Skydive**, **Start PocketGlide**, **Skydive Auto** or **PocketGlide Auto** shortcut to **Start Voice Control**. If the bundle ID changed, add the new file and reassign the Action Button. Renaming the old shortcut preserves its old target.

### Connection recovery

On Wi-Fi or cellular, if the local tunnel drops or route verification fails during startup, PocketGlide restarts its saved VPN once and checks the paired phone again. Only on cellular alone, if the phone’s local service still refuses the connection through the restored VPN, can the shortcut cycle cellular data. Wi-Fi stays on throughout.

Siri may choose the saved shortcut or PocketGlide’s built-in start action. Both normally start in the background. If the built-in action needs a cellular reset, iOS may ask to continue or briefly show PocketGlide and Shortcuts. The saved **Start Voice Control** shortcut must be installed and approved for that step. It resumes the pending start after checking the network and permissions again.

The workflow runs **Start Skydive Automatically**. Successful and duplicate starts return no text. The final **Nothing** action discards the conditional result on both paths. Only when its output equals `Retry` does it run **Set Cellular Data Off → Retry Skydive Controls → Set Cellular Data On → Finish Skydive Startup**. This interrupts Personal Hotspot. If Shortcuts stops midway, restore data manually. The retry action returns even on a local failure so Shortcuts can restore data before reporting an error. The handoff is in memory and expires between actions. Starting the app again cannot resume an abandoned call.

Unlock if prompted. Start Voice Control runs in the background and shares the current screen and microphone with OpenAI. Use a non-sensitive screen. The shortcut requires an existing VPN profile, microphone permission and Live Activities. It uses your saved audio settings. If you see a permissions error, open PocketGlide and tap **Set up permissions**. If access is disabled, the checklist links to iPhone Settings. Once permissions are ready, the link changes to **Siri and Action Button**. Starting from the shortcut closes an idle Settings screen or completed checklist. Finish pairing and close any active phone or microphone tests first.

Watch the Dynamic Island. The phone symbol means finding the paired iPhone, the dots mean connecting, and the cyan dot means sharing has started. Press and hold the Island for details. Tap it to open PocketGlide for Pause or Stop. Starting again leaves an active or paused session alone. The app tries the local connection on any network. Cellular internet can reach OpenAI while the iPhone control service remains unreachable through the local VPN. Start with Cellular Data on. If PocketGlide prompts **Data off**, briefly turn off Cellular Data in Control Center and close it. This interrupts Personal Hotspot. If that would be disruptive, use Wi-Fi instead. When **Data on** appears, turn data back on, close Control Center and wait for service. Restore data within 15 seconds even if startup fails or you cancel. PocketGlide checks the existing control link after the switch before sharing. This recovery is based on [Mobile Dive’s cellular test](https://github.com/PallavAg/mobile-dive/blob/main/Docs/Investigations.md#cellular-startup). A failed local connection alone does not mean the pairing is invalid.

## Browsing and messages

Ask PocketGlide to search the web, open articles, follow links and summarize what it can read. Ordinary browsing needs no extra approval. A login, paywall or service safety check can still stop the task. Handle credentials, permissions and final purchase approval yourself.

Ask for a draft to leave it unsent. When you ask to send a message, reply or email, review the recipient, text and attachments on the screen. PocketGlide asks whether to send in your selected reply mode. Answer by voice after the question, for example “Yes, send it” or “כן, שלח”. Say “Cancel” or “ביטול” to leave the draft unsent. If you change the draft, ask again. Check the conversation before retrying an uncertain send.

The live agent interprets speech and identifies Send buttons. PocketGlide cannot authenticate the speaker or identify the purpose of every tap. Supervise the session. Once the agent requests confirmation, PocketGlide blocks ordinary input while waiting. The dedicated send command works once within 45 seconds. A temporary low-resolution image comparison checks for visible changes. It can miss small edits or reject harmless animations. The comparison stays in memory and ends on cancellation, pause, expiry or completion.

## System screens and keyboard

Ask “Open Notification Center,” “Open Control Center” or “Show the App Switcher.” PocketGlide goes Home first when leaving its own listening screen. A top-left pull opens Notification Center. A top-right pull opens Control Center. A bottom-edge swipe with a hold opens the App Switcher. Opening Notification Center during a session shares visible notifications with OpenAI. The agent is instructed to leave notifications untouched unless you explicitly request another action. If the App Switcher stays closed, the agent can try two Home presses. iOS may ignore synthetic edge gestures. Verify the visible result before using a control.

**Typing in English and Hebrew.** Enable both layouts in Settings → General → Keyboard → Keyboards. Use the standard full-width Apple keyboard in portrait. For example, open a blank note and ask for “Hello” followed by “שלום”. PocketGlide prefers direct typing for printable US English text, including in Spotlight and WhatsApp search. It waits for a recent screen image before each burst of up to ten characters. Hebrew uses visible keys. After Hebrew, PocketGlide verifies the keyboard layout and uses visible keys for the first short English word or phrase. Longer English phrases return to direct typing. A command can include 96 printable US ASCII characters or 32 Hebrew letters and spaces. Longer passages need separate commands. Ordinary typing does not use the clipboard.

The detector estimates the layout from key positions. Custom, one-handed, alternate alphabet and other layouts may be misidentified or unavailable. Check the text before sending anything. The agent can use visible keys for other languages and punctuation. The temporary hardware keyboard disconnects after 450 ms of inactivity. An interrupted edit can leave partial text. The agent is instructed to check the field and enter only a verified missing suffix. Stop if focus or text is unclear.

**Editing and recovery.** For copy and paste, specify the source and destination. Copy can replace your clipboard. The agent checks the selection and uses the visible iOS Paste menu. Check the result before sending. PocketGlide does not read the clipboard contents. A partial edit blocks immediate replay of the same phrase for 12 seconds. After three closely spaced edit failures, automatic edits pause for eight seconds. Navigation and speech remain available. These checks cannot detect every incorrect edit in another app.

**Live tests for developers.** The [opt-in iPhone test guide](Scripts/LiveTyping/README.md) covers real spoken prompts, language changes, editing and copying in a temporary two-field app. Updating from an earlier build requires rebuilding the keyboard library with `bash Scripts/build-glide-pairing.sh`.

**Automatic keyboard check for developers.** Run `bash Scripts/test-live.sh` on the Mac for simulated delays, cancellation and layout transitions. For a paired iPhone with both Apple keyboards enabled, launch the Debug app with `--check-keyboard82` in Xcode. Leave the test field active. It compares the actual characters and active languages, checks the switch back and writes only test outcomes and layout codes to `Library/Caches/keyboard-check82.json`. It uses the local phone connection without starting a Skydive session. Remove the launch argument before normal use.

**Reply visibility.** Text mode checks the latest ActivityKit state and quietly retries a missing update once. Settings → Usage & last run shows checks and retries. These count system state updates, not visible expansions. iOS controls presentation. The latest reply is also available inside the app.

## First session

| | On your iPhone |
|:--:|:--|
| **01** | **Connect ChatGPT.** Approve sign-in on OpenAI’s page. The app saves your session in the iPhone Keychain. |
| **02** | **Set up phone control.** Keep Wi-Fi on and your phone upright. Allow Local Network access and the local VPN. If prompted, follow the pairing instructions below. |
| **03** | **Set up permissions.** Tap the blue link under **Start session** to allow the microphone, check Live Activities and approve sharing in future sessions. Setup leaves the microphone and screen sharing off. |
| **04** | **Start session.** Wait for **Listening**, then say *“Open Calculator and tap seven.”* |
| **05** | **Check the result.** Tap the Live Activity to return to PocketGlide. Choose **Pause** to take a break or **Stop session** to finish. |

<details>
<summary><strong>Pair this iPhone for the first time</strong></summary>

In **Settings → Phone control**, tap **Start pairing**. Wait for six digits to appear before leaving PocketGlide. Open the iPhone’s **Settings → Privacy & Security → Developer Mode**, select **PocketGlide**, and enter the code. Keep it private.

Return to PocketGlide and tap **Done** when the screen and touch checks finish. Future sessions reuse the saved pairing.

</details>

<details>
<summary><strong>Using Tailscale or another VPN?</strong></summary>

PocketGlide’s [embedded tunnel](Docs/embedded-tunnel.md) routes phone-control traffic back to the iPhone. Activating it can disconnect another VPN, including Tailscale. Stopping voice control leaves the tunnel available for the next session.

To turn it off, open **Settings → Phone control → … → Disconnect** in PocketGlide. Reconnect your usual VPN if needed.

</details>

## Build for iPhone

Use a **physical iPhone running iOS 27** with Developer Mode enabled. On the Mac, select Xcode 27, prepare the phone in Xcode, and use an Apple development team that supports the Network Extensions capability.

Install Git, Python 3, XcodeGen, ripgrep and Rust via rustup. Ensure both `cargo` and `rustup` are on your path.

```sh
git clone https://github.com/ohadza1/pocketglide-ios.git
cd pocketglide-ios
cp Config/Local.xcconfig.example Config/Local.xcconfig
```

Set your unique bundle ID and team ID in the ignored local configuration.

```xcconfig
PROBE_BUNDLE_ID = com.example.pocketglide
PROBE_TEAM = YOUR_TEAM_ID
```

```sh
# Optional, after filling in the local signing settings
python3 Scripts/make-skydive-shortcut.py
bash Scripts/build-macos.sh
open CellUseDemo.xcodeproj
```

The [build script](Scripts/build-macos.sh) fetches the pinned dependencies, builds the Rust bridge, generates the Xcode project, compiles an unsigned device build, and runs the Swift package tests. Select the **CellUseDemo** scheme and your iPhone in Xcode. Choose **Product → Run** to sign and install **PocketGlide**.

## Privacy and control

> [!IMPORTANT]
> **Start session** shares your microphone and entire screen, including visible notifications. After the first confirmation, sharing starts with one tap. Returning to the app keeps sharing active until you pause or stop.

- **Your controls** · Use **Settings → Ask before sharing next time** to restore the confirmation. Sign out in Settings to remove the saved ChatGPT session.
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

## Credits

- [JuanQuenga/skydive-ios](https://github.com/JuanQuenga/skydive-ios/tree/1f6c41bd18e2145209ed6330e4cd4762337c02fa) provided the iOS app and Skydive integration, version 0.22.1. [Raynan Wuyep and the cell-use contributors](https://github.com/Raynan00/cell-use/tree/61871a1df2ffe9850c13b599318b6c4e4292daee) built the underlying SDK.
- The app uses [Javier Soto’s Device Hub](https://github.com/JaviSoto/device-hub-ios), [Jackson Coxson’s idevice](https://github.com/jkcoxson/idevice) and [WebRTC](https://github.com/stasel/WebRTC).
- [Freefall’s protocol notes](https://github.com/colonelpanic8/freefall/blob/main/docs/protocol.md) informed live replies. [anandx’s proposal](https://github.com/JuanQuenga/skydive-ios/pull/5) inspired Live Activity replies. [Mobile Dive’s cellular tests](https://github.com/PallavAg/mobile-dive/blob/main/Docs/Investigations.md#cellular-startup) informed network recovery.

## License

PocketGlide modifications by [ohadza1](https://github.com/ohadza1) are released under [Apache 2.0](LICENSE). See [NOTICE](NOTICE), [changes from upstream](MODIFICATIONS.md) and [third-party licenses](THIRD_PARTY_NOTICES.md). Dependencies retain their own terms. Product names identify the services and upstream work. No rights to third-party brands or artwork are granted.

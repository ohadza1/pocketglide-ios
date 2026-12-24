import ActivityKit
import AVFoundation
import SwiftUI
import UIKit

// Read iOS permissions again on return from Settings. Only sharing consent is
// owned by PocketGlide. Granting microphone access alone cannot grant consent.
struct SessionPermissions {
    // Older approvals predate the risk notice. Require a fresh decision on upgrade.
    static let consentKey = "skydive.shareConsent.v3"

    enum Step { case microphone, settings, sharing, ready }
    let microphone: AVAudioApplication.recordPermission
    let liveActivities: Bool

    @MainActor static func current() -> Self {
        Self(microphone:AVAudioApplication.shared.recordPermission,
             liveActivities:ActivityAuthorizationInfo().areActivitiesEnabled)
    }

    func canShare(consent:Bool) -> Bool {
        consent && microphone == .granted
    }

    func next(consent:Bool) -> Step {
        if microphone == .undetermined { return .microphone }
        if microphone != .granted { return .settings }
        if !consent { return .sharing }
        return liveActivities ? .ready : .settings
    }
}

struct ShortcutExport: View {
    let file: URL
    @State private var opening = false
    @State private var handoffFailed = false

    // Give the receiving app a stable, readable copy. Never run it or
    // change permissions just because the installer was opened.
    @MainActor private func openInstaller() async {
        defer { opening = false }
        guard let scene = UIApplication.shared.connectedScenes.first(where:{
            $0.activationState == .foregroundActive
        }) else { handoffFailed = true; return }
        do {
            let directory = URL.temporaryDirectory.appending(path:"ShortcutImport",directoryHint:.isDirectory)
            try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true)
            let copy = directory.appending(path:file.lastPathComponent)
            try Data(contentsOf:file).write(to:copy,options:.atomic)
            handoffFailed = !(await scene.open(copy,options:nil))
        } catch {
            handoffFailed = true
        }
    }

    var body: some View {
        Section {
            Button {
                guard !opening else { return }
                opening = true
                Task { await openInstaller() }
            } label: {
                Label("Add “Start Voice Control”",systemImage:"plus.circle")
            }.disabled(opening)
            if handoffFailed {
                Text("Couldn’t open Shortcuts. Save the file, then open it in Files.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            ShareLink(item:file) {
                Label("Save to Files instead",systemImage:"square.and.arrow.up")
                    .font(.subheadline)
            }
        } header: {
            Text("1. Add to Shortcuts")
        } footer: {
            Text("Tap Add Shortcut in Shortcuts. If you already have Start Voice Control for this installation, skip this step.")
        }
        Section {
            if let url = URL(string:"shortcuts://open-shortcut?name=Start%20Voice%20Control") {
                Link(destination:url) {
                    Label("Open shortcut editor",systemImage:"arrow.up.forward.app")
                }
            }
        } header: {
            Text("2. Run once and approve access")
        } footer: {
            Text("Tap Play in Shortcuts and review any requests. Choose Always Allow if offered and you want to remember that choice. This starts a real session sharing your screen and microphone with OpenAI. Stop it in PocketGlide before testing Siri.")
        }
        Section {
            Text("“Hey Siri, start Voice Control”").font(.headline)
            Text("Keep the shortcut named “Start Voice Control” for automatic cellular recovery. If Siri misses the name, try “Start Skydive in PocketGlide”.")
                .font(.subheadline)
        } header: {
            Text("3. Try Siri or the Action Button")
        } footer: {
            Text("Choose Start Voice Control in Settings → Action Button → Shortcut. Automatic cellular recovery briefly interrupts Personal Hotspot. If interrupted, turn data back on manually.")
        }
    }
}

// Display the same notice offline and on GitHub. The file uses headings and plain paragraphs.
struct RiskNotice: View {
    private static let paragraphs: [String] = {
        guard let url = Bundle.main.url(forResource:"DISCLAIMER",withExtension:"md"),
              let text = try? String(contentsOf:url,encoding:.utf8) else {
            return ["The full disclaimer is unavailable. Review DISCLAIMER.md in the project before allowing sharing."]
        }
        return text.trimmingCharacters(in:.whitespacesAndNewlines).components(separatedBy:"\n\n")
    }()

    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:16) {
                ForEach(Self.paragraphs,id:\.self) { paragraph in
                    if paragraph.hasPrefix("#") {
                        Text(paragraph.drop(while:{ $0 == "#" || $0 == " " }))
                            .font(.headline).accessibilityAddTraits(.isHeader)
                    } else {
                        Text(paragraph)
                    }
                }
            }.padding()
        }
        .navigationTitle("Risks and disclaimer")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct SessionPermissionSheet: View {
    @Binding var permissions: SessionPermissions
    @Binding var consent: Bool
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var requesting = false

    private var step: SessionPermissions.Step { permissions.next(consent:consent) }
    private var settingsHelp: String {
        if permissions.microphone == .granted { return "Turn on Live Activities in Settings, then return here." }
        if permissions.liveActivities { return "Turn on Microphone in Settings, then return here." }
        return "Turn on Microphone and Live Activities in Settings, then return here."
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    row("Microphone",allowed:permissions.microphone == .granted)
                    row("Live Activities",allowed:permissions.liveActivities)
                    row("Session sharing",allowed:consent)
                } header: {
                    Text("Siri and Action Button")
                } footer: {
                    Text("Setup doesn’t start a session. Live Activities show when PocketGlide is running.")
                }
                if step == .ready, let file = Bundle.main.url(forResource:"Start Voice Control",withExtension:"shortcut") {
                    ShortcutExport(file:file)
                }
                Section {
                    switch step {
                    case .microphone:
                        Text("Allow microphone access so the agent can hear your instructions during a session.")
                        Button("Allow microphone access") {
                            requesting = true
                            Task { @MainActor in
                                _ = await AVAudioApplication.requestRecordPermission()
                                permissions = .current()
                                requesting = false
                            }
                        }.disabled(requesting)
                    case .settings:
                        Text(settingsHelp)
                        Button("Open Settings") {
                            if let url = URL(string:UIApplication.openSettingsURLString) { openURL(url) }
                        }
                    case .sharing:
                        Text("When you start a session in the app, with Siri or with a shortcut, PocketGlide shares your screen, visible notifications and microphone with OpenAI. The agent can control your iPhone. Sharing continues in the background until you pause or stop.")
                        Text("Use at your own risk. The agent can make mistakes, send unintended messages or expose private information. Supervise every action. Approval applies to future sessions until you reset it in Settings.")
                        NavigationLink("Risks and disclaimer") { RiskNotice() }
                        Button("I understand the risks and allow sharing") { consent = true }
                    case .ready:
                        Label("App permissions ready",systemImage:"checkmark.circle.fill")
                            .foregroundStyle(.green).font(.headline)
                    }
                }
            }
            .navigationTitle("Session permissions")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement:.cancellationAction) { Button(step == .ready ? "Done" : "Close") { dismiss() } }
            }
        }
    }

    private func row(_ title:String,allowed:Bool) -> some View {
        LabeledContent(title) {
            Image(systemName:allowed ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(allowed ? Color.green : Color.secondary)
                .accessibilityLabel(allowed ? "Allowed" : "Needs approval")
        }
    }
}

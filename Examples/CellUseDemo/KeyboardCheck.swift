#if DEBUG
import SwiftUI
import UIKit
import DeviceHubClient
import DeviceHubCore
import CellUseRuntime
import CellUse

// Runs only under an explicit developer launch flag, in an isolated local
// field. Never send keys if focus is lost. Persist stage counts only.
struct KeyboardCheck: UIViewControllerRepresentable {
    func makeUIViewController(context:Context) -> KeyboardCheckController { KeyboardCheckController() }
    func updateUIViewController(_ controller: KeyboardCheckController, context:Context) {}
}

@MainActor final class KeyboardCheckController: UIViewController {
    private let field = UITextField()
    private let label = UILabel()
    private let model = ProbeModel()
    private var work:Task<Void,Never>?
    private var switches = 0
    private var english = false
    private var hebrew = false
    private var restored = false
    private var layoutTrace = [String]()
    private var samples = [String]()
    private var globeChecks = [String]()
    private func code() -> String { language == "en" || language == "he" ? language : "other" }

    private func record(_ status:String) {
        label.text = "Local keyboard check • " + status
        let result:[String:Any] = ["layouts":layoutTrace,"outputs":samples,"globe":globeChecks,"current":code(),
            "status":status,"cycles":switches,"english":english,
                                 "hebrew":hebrew,"restored":restored]
        try? JSONSerialization.data(withJSONObject:result).write(
            to:URL.cachesDirectory.appending(path:"keyboard-check82.json"),
            options:[.atomic,.completeFileProtection])
    }
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        label.numberOfLines = 2
        field.borderStyle = .roundedRect
        field.autocorrectionType = .no
        field.autocapitalizationType = .none
        field.spellCheckingType = .no
        field.placeholder = "Test field • leave this screen open"
        let stack = UIStackView(arrangedSubviews:[label,field])
        stack.axis = .vertical
        stack.spacing = 18
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo:view.leadingAnchor,constant:30),
            stack.trailingAnchor.constraint(equalTo:view.trailingAnchor,constant:-30),
            stack.topAnchor.constraint(equalTo:view.safeAreaLayoutGuide.topAnchor,constant:70)
        ])
        record("starting")
    }
    override func viewDidAppear(_ animated:Bool) {
        super.viewDidAppear(animated)
        guard work == nil else { return }
        work = Task {
            do { try await test() }
            catch let error as ScreenKeyboard.Failure { record("interrupted-"+String(describing:error)) }
            catch let error as PhoneInputDelivery.Failure { record("interrupted-"+String(describing:error)) }
            catch { record("interrupted") }
            field.resignFirstResponder()
            if !model.closing { await model.stop() }
        }
    }
    override func viewWillDisappear(_ animated:Bool) {
        work?.cancel()
        super.viewWillDisappear(animated)
    }
    private func focused() throws {
        try Task.checkCancellation()
        guard UIApplication.shared.applicationState == .active, field.isFirstResponder,
              field.window?.isKeyWindow == true, model.inputReady else { throw CancellationError() }
    }
    private var language: String {
        String((field.textInputMode?.primaryLanguage ?? "").prefix(2))
    }
    private func test() async throws {
        for _ in 0..<50 where UIApplication.shared.applicationState != .active {
            try await Task.sleep(for:.milliseconds(100))
        }
        guard UIApplication.shared.applicationState == .active else { throw CancellationError() }
        record("connecting")
        model.sceneChanged(isBackground:false)
        let path = PhonePath()
        defer { path.cancel() }
        try await model.restorePhone(fromShortcut:true,wifiAvailable:{ path.hasWiFi == true })
        guard let session = model.session, field.becomeFirstResponder() else { throw CancellationError() }
        try await Task.sleep(for:.seconds(1))
        try focused()
        let original = language
        guard !original.isEmpty else { record("noLayout"); return }
        func touch(_ point:CGPoint) async throws {
            try focused()
            guard let frame = model.latestFrame, model.readyForSkydive(fromShortcut:true) else { throw CancellationError() }
            let globe = point.y > 0.92 && point.x < 0.2
            if globe { globeChecks.append(code()) }
            defer { if globe { globeChecks.append(code()) } }
            let stamp = Date()
            try await session.command(CellUseRuntime.nativeCommand(.tap(x:point.x,y:point.y),
                width:frame.image.width,height:frame.image.height))
            for _ in 0..<85 {
                try await Task.sleep(for:.milliseconds(35))
                try focused()
                if let f = model.latestFrame, f.metadata.receivedAt > stamp.addingTimeInterval(0.18) { return }
            }
            throw CancellationError()
        }
        func keyboard() -> ScreenKeyboard? {
            guard let frame = model.latestFrame, model.readyForSkydive(fromShortcut:true) else { return nil }
            return ScreenKeyboard.read(frame.image)
        }
        guard original == "en" || original == "he" else { record("noLayout"); return }
        let words = original == "en"
            ? ["calculator","שלום","test","this is a longer example"]
            : ["שלום","test","this is a longer example","שלום עולם"]
        for sample in words {
            field.text = ""
            try focused()
            layoutTrace.append(code())
            record("typing")
            let expected = sample.hasPrefix("שלום") ? "he" : "en"
            if expected == "en" {
                if language == "he" {
                    try await ScreenKeyboard.perform(.selectLatin,read:keyboard,frameTime:{ self.model.latestFrame?.metadata.receivedAt },tap:touch)
                    guard language == "en" else { record("interrupted-layout"); return }
                }
                try await KeyboardInput.typeDirect(sample,active:{
                    (try? self.focused()) != nil && self.model.session?.id == session.id
                },frameAge:{
                    guard let f = self.model.latestFrame, self.model.readyForSkydive(fromShortcut:true) else { return nil }
                    return -f.metadata.receivedAt.timeIntervalSinceNow
                },send:{ event in
                    guard let image = self.model.latestFrame?.image else { throw CancellationError() }
                    try await session.command(CellUseRuntime.nativeCommand(event,width:image.width,height:image.height))
                })
            } else {
                try await ScreenKeyboard.perform(.text(sample),read:keyboard,frameTime:{ self.model.latestFrame?.metadata.receivedAt },tap:touch)
            }
            // As in the live session, wait for two post-input frames and
            // the keyboard detach interval before the next layout decision.
            var feedback = NavigationFeedback()
            feedback.began(at:Date(),typing:true)
            for _ in 0..<120 {
                try await Task.sleep(for:.milliseconds(40))
                try focused()
                if let f = model.latestFrame, feedback.ready(previous:model.previousFrameTime,frame:f.metadata.receivedAt) { break }
            }
            guard let f = model.latestFrame, feedback.ready(previous:model.previousFrameTime,frame:f.metadata.receivedAt) else {
                record("interrupted-frame")
                return
            }
            try focused()
            let ok = field.text == sample && language == expected
            samples.append(ok ? "matched" : "mismatch")
            if sample.hasPrefix("שלום") { hebrew = ok } else { english = ok }
            if layoutTrace.last != code() { switches += 1 }
        }
        layoutTrace.append(code())
        restored = language == original
        record(english && hebrew && restored && samples.allSatisfy({ $0 == "matched" }) ? "passed" : "checkLayout")
    }
}
#endif

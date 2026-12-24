// Modified by ohadza1 for PocketGlide from JuanQuenga/skydive-ios (1f6c41b). See MODIFICATIONS.md.
import AVFoundation
import CellUse
import CellUseRuntime
import DeviceHubClient
import DeviceHubCore
import DeviceHubMedia
import Foundation
@preconcurrency import WebRTC

private struct IncomingEvent: Sendable {
    let data: Data
    let arrival: Double
}

private final class Events: NSObject, RTCDataChannelDelegate {
    let stream: AsyncStream<IncomingEvent>
    private let sink: AsyncStream<IncomingEvent>.Continuation
    override init() {
        (stream,sink) = AsyncStream.makeStream(of:IncomingEvent.self,bufferingPolicy:.bufferingOldest(32))
        super.init()
    }
    func dataChannelDidChangeState(_ dataChannel: RTCDataChannel) {
        if dataChannel.readyState == .closed { sink.finish() }
    }
    func dataChannel(_ dataChannel: RTCDataChannel, didReceiveMessageWith buffer: RTCDataBuffer) {
        if case .dropped = sink.yield(IncomingEvent(data:buffer.data,arrival:ProcessInfo.processInfo.systemUptime)) { sink.finish() }
    }
    func finish() { sink.finish() }
}

@MainActor @Observable final class GlideLive {
    private static let ssl: Void = { RTCInitializeSSL() }()
    @ObservationIgnored private var capture: SkydiveAudio?
    @ObservationIgnored private var callFactory: RTCPeerConnectionFactory?
    private(set) var active = false
    private(set) var connected = false
    private(set) var message = ""
    private(set) var inputs = 0
    @ObservationIgnored let activity = SessionActivity()
    private var shortcutSession = false
    let speech = ReplySpeech()
    private(set) var replies = ReplyHistory()
    private var resumedAt = Double.infinity
    private var run: Task<Void,Never>?
    private var pump: Task<Void,Never>?
    private var heartbeat: Task<Void,Never>?
    private var audioMonitor: Task<Void,Never>?
    private(set) var audioReady = false
    private(set) var quietInput = false
    private weak var frameModel: ProbeModel?
    private var peer: RTCPeerConnection?
    private var channel: RTCDataChannel?
    private var events: Events?
    private var cursor = GlideCursor(width:720,height:1560)
    private var receipts: [String:[String:Any]] = [:]
    @ObservationIgnored let diagnostics = GlideDiagnostics()
    @ObservationIgnored private var audioObserver: NSObjectProtocol?
    private var failure: GlideReport.End = .connectionFailed
    private var origin = 0.0
    private var frameTime = Date.distantPast
    private var lastAction = Date.distantPast
    private var checking = false
    private var generation = UUID()
    private var device: DeviceSession?
    private var originalSize = CGSize.zero
    private var leftApp = false
    private var shareAfter = Date.distantFuture

    private(set) var paused = false
    private(set) var failedInputs = 0
    private var transition = UUID()
    private var microphone: RTCAudioTrack?
    private var contactTimeout: Task<Void,Never>?
    private var feedback = NavigationFeedback()
    private var typingRecovery = TypingRecovery()
    private var sendConfirmation = MessageConfirmation()
    private var noticeInHebrew = false
    private var checkAfterHebrew = false
    private var contactStart = 0.0
    private var lastMovement = 0.0
    private var touching = false

    private func cancelContact() {
        contactTimeout?.cancel()
        contactTimeout = nil
        guard touching || cursor.dragStart != nil else { return }
        cursor = GlideCursor(width:cursor.width,height:cursor.height)
        transition = UUID()
        if touching, let device { Task { try? await device.command(.releaseAllInput) } }
        touching = false
    }

    private func resetTouchTimeout() {
        contactTimeout?.cancel()
        contactTimeout = Task { [weak self] in
            do { try await Task.sleep(for:.seconds(6)) } catch { return }
            self?.cancelContact()
        }
    }

    private weak var usageAccount: GlideAccount?
    private var armed = false
    var streaming: Bool { connected && armed }

    private(set) var needsUnmute = false

    func resumeFromButton(_ model: ProbeModel) {
        guard paused else { return }
        if needsUnmute {
            do { try AVAudioApplication.shared.setInputMuted(false) }
            catch { message = "Couldn’t unmute PocketGlide."; return }
        }
        resume(model)
    }

    private func resume(_ model: ProbeModel, initialShortcut:Bool = false) {
        guard connected, !armed, leftApp == model.backgrounded,
              (!leftApp || (initialShortcut && shortcutSession && activity.isActive)),
              let device, model.session?.id == device.id else { return }
        transition = UUID()
        needsUnmute = false
        paused = false
        armed = true
        resumedAt = ProcessInfo.processInfo.systemUptime
        shareAfter = Date()
        frameTime = .distantPast
        do {
            if AVAudioSession.sharedInstance().category == .record { try PhoneMic.activate() }
            else { try Self.activateAudio() }
        } catch { audioFailed(); return }
        microphone?.isEnabled = true
        guard capture?.startCapture() == true else {
            recordInput()
            audioFailed()
            return
        }
        diagnostics.sharing(true)
        activity.update(.sharing)
        monitorAudio()
    }

    private func recordInput() {
        guard let capture else { return }
        let session = AVAudioSession.sharedInstance()
        diagnostics.route(muted:AVAudioApplication.shared.isInputMuted,
                          builtIn:session.currentRoute.inputs.contains { $0.portType == .builtInMic },
                          recordingOnly:session.category == .record, signal:capture.hasSignal)
        diagnostics.input(frames:Int(capture.inputFrames), forwarded:Int(capture.deliveredFrames),
                          signal:capture.hasSignal, status:capture.lastStatus)
    }

    private func monitorAudio() {
        audioMonitor?.cancel()
        audioReady = false
        quietInput = false
        message = "Starting the microphone…"
        guard let pc = peer else { return }
        audioMonitor = Task {
            var health = AudioHealth(now:ProcessInfo.processInfo.systemUptime)
            while !Task.isCancelled && streaming {
                do { try await Task.sleep(for:.milliseconds(audioReady ? 1000 : (quietInput ? 400 : 125))) } catch { return }
                guard !Task.isCancelled, streaming, peer === pc else { return }
                let counters: MediaCounters = await withCheckedContinuation { reply in
                    pc.statistics { report in
                        var sample = MediaCounters()
                        for stat in report.statistics.values {
                            sample.include(type:stat.type,values:stat.values)
                        }
                        reply.resume(returning:sample)
                    }
                }
                guard !Task.isCancelled, streaming, peer === pc else { return }
                recordInput()
                if AVAudioApplication.shared.isInputMuted {
                    pause()
                    needsUnmute = true
                    message = "PocketGlide’s microphone is muted."
                    return
                }
                diagnostics.media(audio:counters.audioPackets,video:counters.videoPackets,
                                  seconds:counters.sampledSeconds,energy:counters.energy)
                var measured = counters
                measured.rawSignal = capture?.hasSignal
                measured.deliveredFrames = capture?.deliveredFrames
                measured.intentionalSilence = speech.inputSuppressed
                switch health.update(measured,now:ProcessInfo.processInfo.systemUptime) {
                case .pending: break
                case .flowing:
                    if !audioReady {
                        diagnostics.firstSound()
                        audioReady = true
                        quietInput = false
                        message = "What would you like to do?"
                    }
                case .quiet:
                    if !quietInput {
                        audioReady = false
                        quietInput = true
                        message = "Try Voice Memos with PocketGlide closed. If that’s silent too, restart your iPhone."
                    }
                case .noVideo:
                    stop("Your screen wasn’t sending. Start a new session to retry.", .connectionFailed)
                    return
                case .restart:
                    audioReady = false
                    quietInput = false
                    speech.stop()
                    diagnostics.restartedAudio()
                    message = "Reconnecting the microphone…"
                    microphone?.isEnabled = false
                    capture?.stopCapture()
                    do {
                        try await Task.sleep(for:.milliseconds(250))
                        guard !Task.isCancelled, streaming, peer === pc else { return }
                        try AVAudioSession.sharedInstance().setActive(false)
                        try PhoneMic.activate(alternate:true)
                        microphone?.isEnabled = true
                        guard capture?.startCapture() == true else {
                            recordInput()
                            audioFailed()
                            return
                        }
                    } catch {
                        guard !Task.isCancelled, streaming, peer === pc else { return }
                        audioFailed()
                        return
                    }
                case .stalled:
                    audioFailed()
                    return
                }
            }
        }
    }

    private func audioFailed() {
        stop("The microphone stopped sending audio. Start a new session to retry.", .connectionFailed)
    }

    func pause() {
        guard streaming else { return }
        transition = UUID()
        cancelContact()
        typingRecovery = TypingRecovery()
        sendConfirmation.cancel()
        checkAfterHebrew = false
        armed = false
        paused = true
        shareAfter = .distantFuture
        frameTime = .distantPast
        audioMonitor?.cancel(); audioMonitor = nil; audioReady = false
        microphone?.isEnabled = false
        capture?.stopCapture()
        speech.stop()
        _ = replies.accept(.clear,arrival:0)
        recordInput()
        try? AVAudioSession.sharedInstance().setActive(false,options:.notifyOthersOnDeactivation)
        diagnostics.sharing(false)
        activity.update(.paused)
        message = "Your screen and microphone are off."
    }

    func background(_ value: Bool) {
        guard active, leftApp != value else { return }
        cancelContact()
        leftApp = value
        typingRecovery = TypingRecovery()
        sendConfirmation.cancel()
        checkAfterHebrew = false
        guard connected else {
            if value && !shortcutSession { stop("Stay in PocketGlide while the session connects.", .setupInterrupted) }
            return
        }
        transition = UUID()
        frameTime = .distantPast
        cursor = GlideCursor(width:cursor.width,height:cursor.height)
        if armed { shareAfter = Date().addingTimeInterval(0.25) }
        if value && streaming { activity.verifyLatest(afterStall:true) }
    }

    func stop(_ reason: String = "Session ended.", _ end: GlideReport.End = .stopped) {
        guard active else { return }
        if let audioObserver { NotificationCenter.default.removeObserver(audioObserver) }
        audioObserver = nil
        cancelContact()
        recordInput()
        capture?.stopCapture()
        speech.stop()
        speech.resetCount()
        typingRecovery = TypingRecovery()
        sendConfirmation.cancel()
        checkAfterHebrew = false
        replies = ReplyHistory()
        shortcutSession = false
        activity.end()
        diagnostics.finish(end)
        if let usageAccount { diagnostics.measureEnd(usageAccount) }
        needsUnmute = false
        active = false; connected = false; generation = UUID()
        armed = false; paused = false
        audioMonitor?.cancel(); audioMonitor = nil; audioReady = false
        microphone?.isEnabled = false; microphone = nil
        transition = UUID()
        frameModel?.liveFrameSignal?.finish()
        frameModel?.liveFrameSignal = nil
        if let model = frameModel, let id = device?.id {
            // Stop local capture too. Leave the paired VPN available.
            Task { @MainActor in
                guard !self.active, model.session?.id == id, !model.closing else { return }
                await model.stop()
            }
        }
        frameModel = nil
        heartbeat?.cancel(); heartbeat = nil
        run?.cancel(); pump?.cancel(); run = nil; pump = nil
        events?.finish(); events = nil
        channel?.delegate = nil; channel?.close(); channel = nil
        peer?.close(); peer = nil; device = nil
        callFactory = nil
        capture = nil
        try? AVAudioSession.sharedInstance().setPreferredInput(nil)
        try? AVAudioSession.sharedInstance().setActive(false,options:.notifyOthersOnDeactivation)
        message = end == .stopped || end == .hangup ? "" : reason
    }

    func start(_ model: ProbeModel, _ account: GlideAccount, meter: Task<AccountUsage?,Never>, tappedAt: Double, fromShortcut:Bool = false) {
        guard !active, model.canStartSkydive(fromShortcut:fromShortcut), let session = model.session,
              let frame = model.latestFrame, frame.image.height > frame.image.width else {
            message = "Connect your iPhone in portrait first."; return
        }
        active = true; message = "Connecting…"; device = session
        frameModel = model
        origin = ProcessInfo.processInfo.systemUptime
        failedInputs = 0; frameTime = .distantPast; lastAction = .distantPast
        shortcutSession = fromShortcut
        leftApp = model.backgrounded; checking = false; inputs = 0; receipts.removeAll()
        originalSize = CGSize(width:frame.image.width,height:frame.image.height)
        cursor = GlideCursor(width:720,height:2*Int((360*originalSize.height/originalSize.width).rounded()))
        let id = generation
        feedback = NavigationFeedback()
        typingRecovery = TypingRecovery()
        sendConfirmation.cancel()
        checkAfterHebrew = false
        noticeInHebrew = false
        diagnostics.start(at:origin,tappedAt:tappedAt)
        usageAccount = account
        diagnostics.measureStart(meter)
        failure = .connectionFailed
        audioObserver = NotificationCenter.default.addObserver(forName:AVAudioSession.interruptionNotification,
            object:AVAudioSession.sharedInstance(),queue:.main) { [weak self] note in
            guard let type = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                  type == AVAudioSession.InterruptionType.began.rawValue else { return }
            Task { @MainActor in
                guard let self, self.generation == id else { return }
                self.diagnostics.interruption()
                if self.streaming { self.pause() }
            }
        }
        run = Task {
            do {
                guard await AVAudioApplication.requestRecordPermission() else { throw GlideError("Allow microphone access in Settings.") }
                try Task.checkCancellation()
                try await connect(model,account)
            } catch { if generation == id { stop(error.localizedDescription, failure) } }
        }
    }

    private static func activateAudio() throws {
        let audio = AVAudioSession.sharedInstance()
        try audio.setCategory(.playAndRecord,mode:.default,options:[.defaultToSpeaker,.allowBluetoothHFP,.mixWithOthers])
        try? audio.setPreferredSampleRate(48000)
        try? audio.setPreferredIOBufferDuration(0.01)
        try? audio.setAllowHapticsAndSystemSoundsDuringRecording(true)
        try audio.setActive(true)
    }

    // A background recording intent can start input before iOS grants playback.
    // Starting both at once can fail with !pla, or leave RemoteIO unable to start.
    // Keep the warm-up silent until the normal two-way route is running.
    private func prepareShortcutAudio(_ io: SkydiveAudio) async throws {
        try Task.checkCancellation()
        guard activity.isActive else { throw CancellationError() }
        io.suppressInput = true
        microphone?.isEnabled = true
        guard io.startCapture() else {
            recordInput()
            throw GlideError("Couldn’t start the microphone. Try again from PocketGlide.")
        }
        // Let RemoteIO deliver input before changing categories. The output
        // route also needs a moment to settle before resume reopens the unit.
        try await Task.sleep(for:.milliseconds(350))
        guard activity.isActive else { throw CancellationError() }
        try Self.activateAudio()
        try await Task.sleep(for:.milliseconds(200))
        guard activity.isActive else { throw CancellationError() }
    }

    private func connect(_ model: ProbeModel, _ account: GlideAccount) async throws {
        let inputFirst = shortcutSession && leftApp
        if inputFirst {
            let audio = AVAudioSession.sharedInstance()
            try audio.setCategory(.record,mode:.default,options:[.allowBluetoothHFP])
            try audio.setActive(true)
        } else { try Self.activateAudio() }
        let config = RTCConfiguration()
        config.sdpSemantics = .unifiedPlan
        _ = Self.ssl
        let io = SkydiveAudio()
        capture = io
        let factory = RTCPeerConnectionFactory(encoderFactory:RTCDefaultVideoEncoderFactory(),
            decoderFactory:RTCDefaultVideoDecoderFactory(),audioDevice:io)
        callFactory = factory
        let constraints = RTCMediaConstraints(mandatoryConstraints:nil,optionalConstraints:nil)
        guard let pc = factory.peerConnection(with:config,constraints:constraints,delegate:nil) else {
            throw GlideError("WebRTC could not start.")
        }
        peer = pc
        let mic = factory.audioTrack(withTrackId:"mic")
        let source = factory.videoSource(forScreenCast:true)
        let capturer = RTCVideoCapturer(delegate:source)
        let video = factory.videoTrack(with:source,trackId:"screen")
        let send = RTCRtpTransceiverInit()
        send.direction = .sendOnly
        mic.isEnabled = false
        microphone = mic
        guard pc.add(mic,streamIds:["glide"]) != nil else { throw GlideError("Microphone track unavailable.") }
        guard let screen = pc.addTransceiver(with:video,init:send) else { throw GlideError("Screen track unavailable.") }
        let dc = RTCDataChannelConfiguration()
        dc.isNegotiated = true; dc.channelId = 0; dc.isOrdered = true
        guard let data = pc.dataChannel(forLabel:"",configuration:dc) else { throw GlideError("No command channel.") }
        let listener = Events()
        events = listener; channel = data; data.delegate = listener
        let offer = try await pc.offer(for:constraints)
        try Task.checkCancellation()
        try await pc.setLocalDescription(offer)
        for _ in 0..<150 where pc.iceGatheringState != .complete { try await Task.sleep(for:.milliseconds(20)) }
        try Task.checkCancellation()
        let answer = try await account.answer(pc.localDescription?.sdp ?? offer.sdp,width:cursor.width,height:cursor.height, outsideApp:leftApp)
        try Task.checkCancellation()
        try await pc.setRemoteDescription(RTCSessionDescription(type:.answer,sdp:answer))
        for _ in 0..<750 where data.readyState != .open { try await Task.sleep(for:.milliseconds(20)) }
        try Task.checkCancellation()
        guard data.readyState == .open else { throw GlideError("Could not open PocketGlide’s command channel.") }
        let parameters = screen.sender.parameters
        parameters.degradationPreference = NSNumber(value:RTCDegradationPreference.maintainResolution.rawValue)
        screen.sender.parameters = parameters
        if shortcutSession {
            guard activity.isActive else { throw GlideError("Live Activity ended before recording.") }
        } else { activity.start() }
        if inputFirst { try await prepareShortcutAudio(io) }
        try Task.checkCancellation()
        diagnostics.connected()
        connected = true
        resume(model,initialShortcut:shortcutSession)
        guard streaming else { throw GlideError("Couldn’t start sharing.") }
        try Task.checkCancellation()
        if inputFirst { io.suppressInput = false }
        let renderer = SkydiveRenderer(width:cursor.width,height:cursor.height)
        let (signals,signal) = AsyncStream<Void>.makeStream(bufferingPolicy:.bufferingNewest(1))
        model.liveFrameSignal = signal
        // Also check for disconnection or a stalled stream without new frames.
        heartbeat = Task {
            while !Task.isCancelled {
                signal.yield(())
                let now = ProcessInfo.processInfo.systemUptime
                sendConfirmation.expire(now:now)
                typingRecovery.expire(at:now)
                if streaming, leftApp, !checking, !speech.speaking, typingRecovery.takeNotice(now:now) {
                    let notice = noticeInHebrew
                        ? "לא הצלחתי לוודא שהטקסט הוקלד. בדקו את השדה ואמרו לי איך להמשיך."
                        : "I couldn't verify the edit. Check the field and tell me how to continue."
                    present(.say(notice),arrival:now,model:model)
                }
                do { try await Task.sleep(for:.milliseconds(150)) } catch { return }
            }
        }
        pump = Task {
            var processed = Date.distantPast
            var pacing = ScreenPacing()
            var awaitingRecovery = false
            for await _ in signals {
                guard !Task.isCancelled else { return }
                let frame = model.latestFrame
                let state = GlideControlState.evaluate(
                    sameDevice: device != nil && model.session?.id == device?.id,
                    channelOpen: data.readyState == .open,
                    background: streaming && leftApp == model.backgrounded && Date() > shareAfter,
                    inputReady: model.inputReady,
                    freshFrame: frame.map { valid($0) && $0.metadata.receivedAt > shareAfter } ?? false)
                // App transitions and the deliberate post-input hold aren't capture stalls.
                diagnostics.tick(unavailable:state == .paused && streaming && Date() > shareAfter &&
                                 leftApp == model.backgrounded && (frame == nil || frame.map(valid) == false))
                switch state {
                case .disconnected:
                    stop(data.readyState == .open ? "Phone control disconnected." : "Live channel closed.",
                         data.readyState == .open ? .phoneDisconnected : .channelClosed)
                    return
                case .paused:
                    if streaming { awaitingRecovery = true }
                    // A late frame must not erase the cursor between down and up.
                    if !model.inputReady || (frame != nil && frame?.metadata.orientation != .portrait) {
                        cancelContact()
                        sendConfirmation.cancel()
                        if frameTime != .distantPast {
                            transition = UUID()
                            cursor = GlideCursor(width:cursor.width,height:cursor.height)
                        }
                    }
                    frameTime = .distantPast
                case .ready:
                    if awaitingRecovery {
                        awaitingRecovery = false
                        activity.verifyLatest(afterStall:true)
                    }
                    guard let f = frame, f.metadata.receivedAt > processed else { continue }
                    let stamp = f.metadata.receivedAt
                    let prior = model.previousFrameTime
                    guard feedback.ready(previous:prior,frame:stamp) else { continue }
                    let urgent = feedback.pending != nil || touching || frameTime <= max(lastAction,shareAfter)
                    guard pacing.shouldRender(stamp,urgent:urgent) else { continue }
                    let started = ProcessInfo.processInfo.systemUptime
                    let before = transition
                    // Always submit the first new frame after input, during a drag,
                    // or after one second of an unchanged screen.
                    let compare = feedback.pending == nil && !touching && frameTime > max(lastAction,shareAfter)
                        && stamp.timeIntervalSince(frameTime) < 1
                    let pending = feedback.pending
                    let scroll = feedback.vertical ? pending : nil
                    let result = await renderer.prepare(f.image,time:stamp,compareWith:compare ? frameTime : nil,
                                                        scrollEnded:scroll)
                    guard !Task.isCancelled, before == transition, streaming,
                          leftApp == model.backgrounded, stamp > shareAfter,
                          model.inputReady, model.session?.id == device?.id,
                          data.readyState == .open, valid(f), model.latestFrame.map(valid) == true else { continue }
                    guard pending == feedback.pending, let result, feedback.ready(previous:prior,frame:stamp) else { continue }
                    pacing.rendered(duplicate:result.duplicate)
                    if result.moving {
                        processed = stamp
                        diagnostics.render(since:started,skipped:true,moving:true)
                        continue
                    }
                    if result.duplicate && frameTime > lastAction && !touching {
                        processed = stamp
                        diagnostics.render(since:started,skipped:true)
                        continue
                    }
                    let pixel = result.buffer
                    processed = stamp
                    diagnostics.render(since:started,skipped:false)
                    let rtc = RTCVideoFrame(buffer:RTCCVPixelBuffer(pixelBuffer:pixel),rotation:._0,
                        timeStampNs:Int64(ProcessInfo.processInfo.systemUptime*1e9))
                    source.capturer(capturer,didCapture:rtc)
                    if let lift = feedback.pending {
                        if feedback.tap { diagnostics.tapFrame(delay:Date().timeIntervalSince(lift)) }
                        else { diagnostics.navigationFrame(delay:Date().timeIntervalSince(lift)) }
                        feedback.published(at:ProcessInfo.processInfo.systemUptime)
                    }
                    frameTime = stamp
                    diagnostics.frame(age:-frameTime.timeIntervalSinceNow)
                }
            }
        }
        for await bytes in listener.stream {
            try Task.checkCancellation()
            try await receive(bytes.data,model,arrival:bytes.arrival)
        }
        try Task.checkCancellation()
        stop("Channel closed.", .channelClosed)
    }

    private func valid(_ f: RemoteDisplayFrame) -> Bool {
        f.metadata.orientation == .portrait && f.image.width == Int(originalSize.width) &&
        f.image.height == Int(originalSize.height) && (0...1.5).contains(-f.metadata.receivedAt.timeIntervalSinceNow)
    }

    func replyModeChanged(voiceOnly: Bool) {
        sendConfirmation.cancel()
        if !voiceOnly { speech.stop() }
        guard streaming else { return }
        activity.update(.sharing,reply:voiceOnly ? nil : replies.current)
    }

    private func present(_ reply: AgentReply, arrival: Double, model: ProbeModel) {
        let voice = ReplySpeech.enabled
        guard replies.accept(reply,arrival:arrival,textOnly:!voice) else { return }
        if voice {
            if case .say(let text) = reply, let capture {
                speech.speak(text,mic:capture)
            }
            return
        }
        diagnostics.receivedText()
        let sessionID = generation
        activity.onVerification = { [weak self] matched,retried in
            guard let self, generation == sessionID else { return }
            diagnostics.checkedIsland(matched:matched,retried:retried)
        }
        activity.update(.sharing,reply:replies.current,alert:leftApp || model.backgrounded) { [weak self] alerted in
            guard let self, generation == sessionID else { return }
            diagnostics.publishedText(alertRequested:alerted)
        }
    }

    private func screenEdit(_ body:[String:Any],model:ProbeModel) -> ScreenKeyboard.Action? {
        if KeyboardInput.nextLayout(body) { return .cycle }
        if body["type"] as? String == "computer.click", let frame = model.latestFrame,
           valid(frame), let globe = ScreenKeyboard.read(frame.image)?.globe,
           cursor.targetsGlobe(body,globe:globe) { return .cycle }
        let letters = KeyboardInput.letters(body)
        let erase = GlideCursor.requestsBackspace(body)
        guard erase || letters != nil else { return nil }
        // Hebrew must never reach the US-only HID encoder. Fail closed
        // without a matching keyboard instead of entering Latin gibberish.
        if let letters {
            if KeyboardInput.layout(letters) == .hebrew { return .text(letters) }
            // Select All temporarily hides the software keyboard. For the first
            // short word back, verify both the layout and the visible keys.
            if checkAfterHebrew && letters.count <= 12 { return .text(letters) }
        }
        guard erase, let frame = model.latestFrame, valid(frame), ScreenKeyboard.read(frame.image) != nil else { return nil }
        return .erase
    }

    private func editKeyboard(_ action:ScreenKeyboard.Action, model:ProbeModel, epoch:UUID) async throws {
        guard let device else { throw ScreenKeyboard.Failure.unavailable }
        func allowed(requireFrame:Bool = true) -> Bool {
            transition == epoch && streaming && leftApp && model.backgrounded && !checking && !touching &&
                model.inputReady && model.session?.id == device.id && (!requireFrame || model.latestFrame.map(valid) == true)
        }
        var inspected = Date.distantPast
        var detected: ScreenKeyboard?
        try await ScreenKeyboard.perform(action,read:{
            guard allowed(), let frame = model.latestFrame else { return nil }
            if frame.metadata.receivedAt != inspected {
                inspected = frame.metadata.receivedAt
                detected = ScreenKeyboard.read(frame.image)
            }
            return detected
        },frameTime:{ model.latestFrame?.metadata.receivedAt },tap:{ point in
            try Task.checkCancellation()
            guard allowed(), let image = model.latestFrame?.image else { throw ScreenKeyboard.Failure.unavailable }
            try await device.command(CellUseRuntime.nativeCommand(.tap(x:point.x,y:point.y),
                width:image.width,height:image.height))
            self.inputs += 1
            self.lastAction = Date()
            let earliest = self.lastAction.addingTimeInterval(0.18)
            for _ in 0..<85 {
                try await Task.sleep(for:.milliseconds(35))
                guard allowed(requireFrame:false) else { throw ScreenKeyboard.Failure.unavailable }
                if let next = model.latestFrame, next.metadata.receivedAt > earliest, valid(next) { return }
            }
            throw ScreenKeyboard.Failure.unavailable
        })
    }

    private func routeMessage(_ body:[String:Any], model:ProbeModel, arrival:Double) throws -> [String:Any] {
        guard sendConfirmation.permits(body) else {
            throw GlideError("Waiting for a spoken answer.")
        }
        guard let command = MessageConfirmation.Command.parse(body) else { return body }
        let noInput = ["type":"computer.inspect"]
        if command == .cancel {
            sendConfirmation.cancel()
            return noInput
        }
        guard streaming, leftApp, model.backgrounded, !checking, !touching,
              cursor.dragStart == nil, let device, device.id == model.session?.id,
              model.inputReady, let frame = model.latestFrame, valid(frame),
              Date().timeIntervalSince(frameTime) < 1.5,
              let screen = MessageConfirmation.ViewSample(frame.image) else {
            sendConfirmation.cancel()
            throw GlideError("Check the draft before sending.")
        }
        let now = ProcessInfo.processInfo.systemUptime
        switch command {
        case .ask(let hebrew):
            guard !sendConfirmation.pending, !speech.speaking else {
                throw GlideError("Wait for the previous question.")
            }
            typingRecovery.answered()
            let question = sendConfirmation.ask(hebrew:hebrew,now:now,screen:screen)
            present(.say(question),arrival:now,model:model)
            return noInput
        case let .send(x,y):
            guard sendConfirmation.consume(arrival:arrival,now:now,speaking:speech.speaking,screen:screen) else {
                throw GlideError("Ask again before sending.")
            }
            // Use the ordinary cursor bounds and fresh-frame delivery checks.
            return ["type":"computer.click","x":Double(x),"y":Double(y)]
        case .cancel: return noInput
        }
    }

    private func receive(_ bytes: Data, _ model: ProbeModel, arrival: Double) async throws {
        failure = .invalidEvent
        guard let event = try JSONSerialization.jsonObject(with:bytes) as? [String:Any] else { return }
        switch event["type"] as? String {
        case "computer.safety.started": cancelContact(); sendConfirmation.cancel(); checking = true; return
        case "computer.safety.finished":
            guard event["outcome"] as? String != "blocked" else { failure = .safetyBlocked; throw GlideError("OpenAI blocked the action.") }
            checking = false; return
        case "session.closed","error":
            failure = event["type"] as? String == "error" ? .serviceError : .serviceEnded
            throw GlideError("PocketGlide ended the session.")
        case "annotations.clear", "computer.annotations.clear":
            if streaming, arrival >= resumedAt { present(.clear, arrival:arrival, model:model) }
            return
        case "computer.commands": diagnostics.batch()
        default: return
        }
        var results = [[String:Any]]()
        let updates = (event["updates"] as? [[String:Any]] ?? []).filter { $0["op"] as? String == "ready" }
        var runLength = 0
        for (index,item) in updates.enumerated() {
            try Task.checkCancellation()
            guard let id = item["command_id"] as? String, !id.isEmpty,
                  let body = item["command"] as? [String:Any] else { throw GlideError("Invalid command.") }
            if let result = receipts[id] { results.append(result); continue }
            // Display commands have no touch side effects or frame dependency.
            if let reply = AgentReply(body) {
                let allowed = streaming && !checking && arrival >= resumedAt &&
                    device != nil && device?.id == model.session?.id
                if allowed {
                    if case .say = reply { typingRecovery.answered() }
                    present(reply,arrival:arrival,model:model)
                }
                var result: [String:Any] = ["command_id":id,"status":allowed ? "succeeded" : "failed",
                    "timestamp":Int((ProcessInfo.processInfo.systemUptime-origin)*1e6)]
                if !allowed { result["code"] = "execution_failed" }
                receipts[id] = result
                results.append(result)
                continue
            }
            let kind = body["type"] as? String
            let began = ProcessInfo.processInfo.systemUptime
            let actionKind: GlideReport.Kind = GlideCursor.requestsHome(body) ? .home : .init(command:kind)
            if kind == "computer.confirm" {
                diagnostics.record(actionKind,.ended,since:began)
                failure = .confirmation
                throw GlideError("Stopped for a request requiring confirmation.") }
            if kind == "computer.hangup" {
                diagnostics.record(actionKind,.ended,since:began)
                stop("Voice assistant ended the call.", .hangup); return
            }
            let editAttempt = TypingRecovery.isEdit(body)
            var heldForRecovery = false
            var entry: GlideReport.EntryMethod?
            var typed = false
            var tapped = false
            var navigated = false
            var verticalScroll = false
            var issue: GlideReport.Result = .paused
            let before = inputs
            var receipt: [String:Any] = ["command_id":id,"status":"succeeded"]
            do {
                let current = transition
                guard streaming, leftApp == model.backgrounded,
                      GlideCursor.permitsCommand(body, outsideApp:leftApp) else { throw GlideError("Screen control paused.") }
                if editAttempt && !typingRecovery.permits(body,now:began) {
                    heldForRecovery = true
                    issue = .oldView
                    throw GlideError("Check the previous edit before typing again.")
                }
                guard feedback.accepts(arrival:arrival,kind:kind) else {
                    issue = .oldView
                    throw GlideError("Waiting for a command based on the new screen.")
                }
                // Wait for a fresh capture without replaying stale input.
                let textCommand = kind == "computer.text" || kind == "computer.press"
                let until = ContinuousClock.now.advanced(by:.milliseconds(textCommand ? 3200 : 1200))
                while frameTime <= max(lastAction,shareAfter), transition == current, ContinuousClock.now < until {
                    try await Task.sleep(for:.milliseconds(15))
                }
                diagnostics.frameWait(since:began)
                issue = transition != current ? .screenChanged : (!model.inputReady ? .inputUnavailable : .frameTimeout)
                guard transition == current, streaming, leftApp == model.backgrounded,
                      frameTime > max(lastAction,shareAfter) else { throw GlideError("Screen changed.") }
                issue = actionKind == .unknown ? .unsupported : .invalidAction
                // A service-level confirmation is handled separately above.
                // Never acknowledge it as a user's spoken answer.
                let routed = try routeMessage(body, model:model, arrival:arrival)
                let body = try cursor.normalizeNotificationPull(routed)
                let kind = body["type"] as? String
                let verticalDrag = cursor.isVerticalDrag
                if kind == "computer.wait" || kind == "computer.sleep" {
                    let seconds = (body["duration"] ?? body["seconds"]) as? Double ?? ((body["ms"] as? Double ?? 250) / 1000)
                    try await Task.sleep(for:.seconds(min(2,max(0,seconds))))
                } else if kind == "computer.inspect" {
                    // A staged edge pull holds no physical touch.
                    if cursor.dragStart != nil && !touching {
                        guard !checking, leftApp, model.inputReady else { throw GlideError("Touch unavailable.") }
                        resetTouchTimeout()
                    }
                } else if let events = try cursor.contact(body) {
                    issue = checking ? .safetyCheck : .inputUnavailable
                    guard !checking, leftApp, model.backgrounded, let device, model.inputReady,
                          model.session?.id == device.id, model.latestFrame.map(valid) == true else {
                        throw GlideError("Touch unavailable.")
                    }
                    issue = .deliveryFailed
                    if !touching {
                        contactStart = began
                        lastMovement = 0
                    }
                    // Let vertical lists stop under the finger. Keep paging
                    // gestures quick and retain the longer icon drop hold.
                    let longPress = began-contactStart >= 0.5
                    if kind == "computer.release", lastMovement > 0, longPress || verticalDrag {
                        let remaining = (longPress ? 0.16 : 0.12) - (began-lastMovement)
                        if remaining > 0 { try await Task.sleep(for:.seconds(remaining)) }
                        guard transition == current, touching else { throw GlideError("Drag cancelled.") }
                    }
                    touching = true
                    resetTouchTimeout()
                    let motionStart = ContinuousClock.now
                    for (i,event) in events.enumerated() {
                        // Schedule against the start of this segment so transport
                        // delays do not compound with an extra delay at every point.
                        if i > 0 {
                            try await Task.sleep(until:motionStart.advanced(by:.milliseconds(i*22)),clock:.continuous)
                        }
                        try Task.checkCancellation()
                        guard transition == current, streaming, leftApp, model.backgrounded, model.inputReady,
                              model.session?.id == device.id else { throw GlideError("Touch interrupted.") }
                        try await device.command(CellUseRuntime.nativeCommand(event,width:Int(originalSize.width),height:Int(originalSize.height)))
                    }
                    try Task.checkCancellation()
                    guard transition == current else { throw GlideError("Touch interrupted.") }
                    inputs += 1
                    if kind == "computer.move" { lastMovement = ProcessInfo.processInfo.systemUptime }
                    if kind == "computer.release" {
                        navigated = true
                        verticalScroll = verticalDrag
                        touching = false
                        contactTimeout?.cancel()
                        lastAction = Date()
                    }
                } else if GlideCursor.requestsHome(body) || GlideCursor.requestsDoubleHome(body) {
                    issue = checking ? .safetyCheck : .inputUnavailable
                    guard !checking, let device, model.session?.id == device.id, model.inputReady,
                          frameTime > lastAction,
                          Date().timeIntervalSince(frameTime) < 1.5, model.latestFrame.map(valid) == true
                    else { throw GlideError("Home unavailable.") }
                    issue = .deliveryFailed
                    let doubleHome = GlideCursor.requestsDoubleHome(body)
                    try await device.command(.buttonTap(.home))
                    if doubleHome {
                        // A separate fallback after a verified failed swipe.
                        // Never send the second press across a session transition.
                        try await Task.sleep(for:.milliseconds(130))
                        guard transition == current, streaming, leftApp, model.backgrounded, !checking,
                              model.session?.id == device.id, model.inputReady,
                              model.latestFrame.map(valid) == true else { throw GlideError("Home interrupted.") }
                        try await device.command(.buttonTap(.home))
                    }
                    try Task.checkCancellation()
                    inputs += 1
                    lastAction = Date()
                    navigated = true
                    shareAfter = lastAction.addingTimeInterval(0.35)
                    frameTime = .distantPast
                    cursor = GlideCursor(width:cursor.width,height:cursor.height)
                } else if let fieldEdit = FieldEdit.match(body) {
                    issue = .inputUnavailable
                    guard !checking, !touching, leftApp, model.backgrounded, let device,
                          model.inputReady, model.session?.id == device.id,
                          model.latestFrame.map(valid) == true, Date().timeIntervalSince(frameTime) < 1.5
                    else { throw GlideError("Editing unavailable.") }
                    typed = true
                    entry = fieldEdit == .copy ? .copy : .selectAll
                    issue = .deliveryFailed
                    try await device.command(.keyTap(.character(fieldEdit.letter),modifiers:[.command]))
                    inputs += 1
                    lastAction = Date()
                } else if let edit = screenEdit(body,model:model) {
                    issue = .inputUnavailable
                    guard !checking, leftApp, model.backgrounded, !touching,
                          Date().timeIntervalSince(frameTime) < 1.5 else { throw GlideError("Keyboard unavailable.") }
                    typed = true
                    issue = .deliveryFailed
                    entry = edit == .cycle ? .changeLayout : .onScreen
                    if case let .text(word) = edit, KeyboardInput.layout(word) == .hebrew {
                        checkAfterHebrew = true
                    }
                    try await editKeyboard(edit,model:model,epoch:current)
                    if case let .text(word) = edit, KeyboardInput.layout(word) == .latin {
                        checkAfterHebrew = false
                    }
                } else if GlideCursor.requestsBackspace(body) {
                    issue = .inputUnavailable
                    guard !checking, leftApp, model.backgrounded, let device, model.inputReady,
                          model.session?.id == device.id, model.latestFrame.map(valid) == true,
                          Date().timeIntervalSince(frameTime) < 1.5 else { throw GlideError("Input unavailable.") }
                    issue = .deliveryFailed
                    try await device.command(.keyTap(.delete,modifiers:[]))
                    typed = true
                    inputs += 1
                    lastAction = Date()
                } else if let action = try cursor.decode(body) {
                    issue = checking ? .safetyCheck : .inputUnavailable
                    guard !checking, let device, frameTime > lastAction else { throw GlideError("Input unavailable.") }
                    if case .tap = action { tapped = true }
                    if case .typeText = action { typed = true }
                    let switcher = action == SystemGesture.appSwitcher.action
                    let systemGesture = SystemGesture.allCases.contains { $0.action == action }
                    if systemGesture { contactTimeout?.cancel() }
                    let size = originalSize
                    issue = .deliveryFailed
                    if case let .swipe(x,y,endX,endY,_) = action {
                        navigated = true
                        verticalScroll = !systemGesture && kind != "computer.hotkey" && abs(endY-y) > abs(endX-x)
                    }
                    if case let .typeText(text) = action {
                        // A visible Hebrew keyboard needs one verified globe tap.
                        // Keep the actual English word on the direct path.
                        if text.contains(where: { $0.isLetter }),
                           checkAfterHebrew || model.latestFrame.map({ valid($0) && ScreenKeyboard.read($0.image)?.layout == .hebrew }) == true {
                            entry = .changeLayout
                            try await editKeyboard(.selectLatin,model:model,epoch:current)
                            checkAfterHebrew = false
                        }
                        entry = .direct
                        try await KeyboardInput.typeDirect(text,continuing:runLength > 0,active:{
                            self.transition == current && self.streaming && self.leftApp && model.backgrounded &&
                            !self.checking && !self.touching && model.inputReady && model.session?.id == device.id
                        },frameAge:{
                            guard let frame = model.latestFrame, self.valid(frame) else { return nil }
                            return -frame.metadata.receivedAt.timeIntervalSinceNow
                        },send:{ event in
                            try await device.command(CellUseRuntime.nativeCommand(event,width:Int(size.width),height:Int(size.height)))
                            if case .character = event {
                                self.inputs += 1
                                self.lastAction = Date()
                            }
                        })
                    } else {
                        try await PhoneInputDelivery.deliver(action,settleVertical:verticalScroll,
                                                             holdForAppSwitcher:switcher,contextIsValid:{
                            self.transition == current && self.streaming && self.leftApp && model.backgrounded && model.inputReady &&
                            model.session?.id == device.id && Date().timeIntervalSince(self.frameTime) < 1.5 &&
                            model.latestFrame.map(self.valid) == true
                        },send:{ event in
                            try await device.command(CellUseRuntime.nativeCommand(event,width:Int(size.width),height:Int(size.height)))
                        })
                        try Task.checkCancellation()
                        inputs += 1; lastAction = Date()
                    }
                }
                try Task.checkCancellation()
                // Keep a short run in the same batch together. Each press
                // still goes through the fresh frame and context checks above.
                if typed, let run = KeyboardInput.run(body), runLength + 1 < (run == .erase ? 4 : 32),
                   index+1 < updates.count, let next = updates[index+1]["command"] as? [String:Any],
                   let nextID = updates[index+1]["command_id"] as? String, !nextID.isEmpty,
                   nextID != id, receipts[nextID] == nil, KeyboardInput.run(next) == run {
                    if run == .erase { try await Task.sleep(for:.milliseconds(runLength == 0 ? 390 : 80)) }
                    runLength += 1
                } else if (navigated || tapped || typed) && streaming {
                    runLength = 0
                    feedback.began(at:lastAction,vertical:verticalScroll,tap:tapped,typing:typed)
                    if navigated || typed { cursor = GlideCursor(width:cursor.width,height:cursor.height) }
                    // Wait for a post-input image before acknowledging a tap or lift. If
                    // capture stalls, retain the guard against stale input.
                    let timeout = ContinuousClock.now.advanced(by:.milliseconds(2600))
                    while feedback.pending != nil && streaming && ContinuousClock.now < timeout {
                        try await Task.sleep(for:.milliseconds(25))
                    }
                    if feedback.pending != nil && streaming {
                        diagnostics.navigationTimeout()
                        if typed {
                            issue = .frameTimeout
                            throw GlideError("The field could not be verified after typing.")
                        }
                    }
                }
                if typed && entry != .changeLayout { typingRecovery.edited() }
                diagnostics.record(actionKind,inputs > before ? .accepted : .processed,since:began,entry:entry)
            } catch {
                try Task.checkCancellation()
                cancelContact()
                if editAttempt && !heldForRecovery && streaming && leftApp && !checking {
                    noticeInHebrew = KeyboardInput.letters(body).map { KeyboardInput.layout($0) == .hebrew } ?? false
                    typingRecovery.failed(body,partialInput:typed && inputs > before,now:ProcessInfo.processInfo.systemUptime)
                }
                if runLength > 0 || (typed && inputs > before) {
                    feedback.began(at:lastAction,typing:true)
                    runLength = 0
                }
                if let delivery = error as? PhoneInputDelivery.Failure {
                    switch delivery {
                    case .contextChanged: issue = .contextChanged
                    case .invalidAction: issue = .invalidAction
                    }
                }
                diagnostics.record(actionKind,issue,since:began,entry:entry)
                failedInputs += 1
                receipt["status"] = "failed"; receipt["code"] = "execution_failed"
            }
            receipt["timestamp"] = Int((ProcessInfo.processInfo.systemUptime-origin)*1e6)
            receipts[id] = receipt; results.append(receipt)
        }
        if !results.isEmpty {
            failure = .replyFailed
            let reply: [String:Any] = ["type":"computer.command.results","event_id":UUID().uuidString,"results":results,"held_modifiers":[String]()]
            let buffer = RTCDataBuffer(data:try JSONSerialization.data(withJSONObject:reply),isBinary:false)
            guard channel?.sendData(buffer) == true else { throw GlideError("Could not acknowledge command.") }

        }
    }
}

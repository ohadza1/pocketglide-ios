import AVFoundation
import Foundation
import Observation
#if DEBUG
import Synchronization
#endif

@MainActor @Observable final class ReplySpeech: NSObject, AVSpeechSynthesizerDelegate {
    static let preference = "skydive.speakReplies"
    static let listenPreference = "skydive.listenDuringReplies"
    static var listenDuringReplies: Bool {
        UserDefaults.standard.object(forKey:listenPreference) as? Bool ?? true
    }
    var inputSuppressed: Bool { mic?.suppressInput == true }
    static var enabled: Bool { UserDefaults.standard.object(forKey:preference) as? Bool ?? true }
    private(set) var speaking = false
    private(set) var notice: String?
    private(set) var completed = 0
    private let synth = AVSpeechSynthesizer()
    private var active: ObjectIdentifier?
    private var watchdog: Task<Void,Never>?
    private var release: Task<Void,Never>?
    private weak var mic: SkydiveAudio?
    private var previewing = false

    override init() {
        super.init()
        synth.usesApplicationAudioSession = true
        synth.delegate = self
    }

    static func englishVoice() -> AVSpeechSynthesisVoice? {
        let ava = AVSpeechSynthesisVoice.speechVoices().filter {
            $0.language == "en-US" && $0.name.lowercased().hasPrefix("ava") &&
            !$0.voiceTraits.contains(.isPersonalVoice)
        }
        return ava.max(by: { $0.quality.rawValue < $1.quality.rawValue })
            ?? AVSpeechSynthesisVoice(language:"en-US")
    }

    static func label(_ voice: AVSpeechSynthesisVoice?) -> String {
        guard let voice else { return "Unavailable" }
        let quality = voice.quality == .premium ? "Premium" : voice.quality == .enhanced ? "Enhanced" : "Standard"
        if voice.name.localizedCaseInsensitiveContains(quality) { return voice.name }
        return "\(voice.name) · \(quality)"
    }

    func preview() {
        guard !speaking else { skip(); return }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode:.spokenAudio, options:[.mixWithOthers])
            try session.setActive(true)
            previewing = true
            speak("Hi, I'm PocketGlide. I found two playlists. Which one would you like?", mic:nil)
        } catch { notice = "Unable to start audio playback." }
    }

    func speak(_ text: String, mic: SkydiveAudio?) {
        guard mic == nil || Self.enabled else { return }
        guard AVAudioSession.sharedInstance().category != .record else {
            notice = "Microphone recovery is active. Replies are text only until the next session."
            return
        }
        let hebrew = text.unicodeScalars.contains { (0x0590...0x05FF).contains($0.value) }
        guard let voice = hebrew ? AVSpeechSynthesisVoice(language:"he-IL") : Self.englishVoice() else {
            if previewing { stop() }
            notice = "No matching voice installed. Showing text only."
            return
        }
        // Never let an older utterance/callback release the next one's microphone gate.
        release?.cancel()
        watchdog?.cancel()
        active = nil
        synth.stopSpeaking(at:.immediate)
        notice = nil
        self.mic = mic
        // Keep build 55's audio session. Only silence outbound samples when
        // the user explicitly opts out of listening during playback.
        mic?.suppressInput = !Self.listenDuringReplies
        let phrase = AVSpeechUtterance(string:text)
        phrase.voice = voice
        let token = ObjectIdentifier(phrase)
        active = token
        speaking = true
        synth.speak(phrase)
        watchdog = Task { [weak self] in
            do { try await Task.sleep(for:.seconds(32)) } catch { return }
            guard let self, self.active == token else { return }
            self.skip()
            self.notice = "Speech timed out. The text is still available."
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer,
                                      didFinish utterance: AVSpeechUtterance) {
        let token = ObjectIdentifier(utterance)
        Task { @MainActor [weak self] in self?.finish(token, completed:true) }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer,
                                      didCancel utterance: AVSpeechUtterance) {
        let token = ObjectIdentifier(utterance)
        Task { @MainActor [weak self] in self?.finish(token, completed:false) }
    }

    private func finish(_ token: ObjectIdentifier, completed: Bool) {
        guard active == token else { return }
        active = nil
        if completed { self.completed += 1 }
        watchdog?.cancel()
        guard inputSuppressed else { releaseAudio(); return }
        release = Task { [weak self] in
            do { try await Task.sleep(for:.milliseconds(250)) } catch { return }
            self?.releaseAudio()
        }
    }

    func skip() {
        guard let active else { return }
        finish(active,completed:false)
        synth.stopSpeaking(at:.immediate)
    }

    func stop() {
        active = nil
        watchdog?.cancel()
        release?.cancel()
        synth.stopSpeaking(at:.immediate)
        releaseAudio()
        notice = nil
    }

    func resetCount() { completed = 0 }

    private func releaseAudio() {
        mic?.suppressInput = false
        mic = nil
        speaking = false
        if previewing {
            previewing = false
            try? AVAudioSession.sharedInstance().setActive(false,options:.notifyOthersOnDeactivation)
        }
    }
}

#if DEBUG
// Developer-launched offline check. Render a fixed phrase to memory, never record or play audio.
extension ReplySpeech {
    func checkInstalledVoice() {
        guard ProcessInfo.processInfo.arguments.contains("--check-skydive-voice"),
              !speaking, active == nil else { return }
        let path = URL.cachesDirectory.appending(path:"skydive-voice-check-55.txt")
        let english = Self.englishVoice()
        let summary = Self.label(english) + ", Hebrew available: " +
            String(AVSpeechSynthesisVoice(language:"he-IL") != nil)
        try? (summary + ", pending").write(to:path,atomically:true,encoding:.utf8)
        guard let english else { return }
        let phrase = AVSpeechUtterance(string:"Here is your answer.")
        phrase.voice = english
        let reported = Mutex(false)
        synth.write(phrase) { @Sendable buffer in
            guard let pcm = buffer as? AVAudioPCMBuffer, pcm.frameLength > 0 else { return }
            guard !reported.withLock({ $0 }) else { return }
            let bytes = pcm.audioBufferList.pointee.mBuffers
            guard let base = bytes.mData, UnsafeRawBufferPointer(start:base,count:Int(bytes.mDataByteSize))
                .contains(where:{ $0 != 0 }) else { return }
            reported.withLock { $0 = true }
            try? (summary + ", PCM rendered").write(to:path,atomically:true,encoding:.utf8)
        }
    }
}
#endif

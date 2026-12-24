// Modified by ohadza1 for PocketGlide from JuanQuenga/skydive-ios (1f6c41b). See MODIFICATIONS.md.
import Foundation
import CoreGraphics
import CellUse

// Only these complete gestures may start outside the ordinary touch area.
// All still require a fresh frame outside PocketGlide.
enum SystemGesture: String, CaseIterable {
    case notificationCenter = "notification_center"
    case controlCenter = "control_center"
    case appSwitcher = "app_switcher"

    var action: PhoneAction {
        switch self {
        case .notificationCenter: .swipe(fromX:0.18,fromY:0.001,toX:0.18,toY:0.55,duration:0.32)
        case .controlCenter: .swipe(fromX:0.82,fromY:0.001,toX:0.82,toY:0.55,duration:0.32)
        case .appSwitcher: .swipe(fromX:0.5,fromY:0.999,toX:0.5,toY:0.55,duration:0.36)
        }
    }

    static func match(_ command: [String:Any]) -> SystemGesture? {
        guard GlideCursor.unmodified(command) else { return nil }
        switch command["type"] as? String {
        case "computer.text":
            return allCases.first { command["text"] as? String == "[[skydive:\($0.rawValue)]]" }
        case "computer.hotkey":
            guard command["keys"] == nil, let name = command["name"] as? String else { return nil }
            return Self(rawValue:name)
        case "computer.press":
            guard command["character"] == nil, let key = command["key"] as? String else { return nil }
            return Self(rawValue:key)
        default: return nil
        }
    }
}

// Only whole runs that can be entered on a single alphabetic keyboard.
// Mixed scripts and non-printing controls are never partly translated.
enum KeyboardInput {
    // Keep app edits bounded. The transport still validates each small
    // chunk independently. Newlines and control codes cannot submit a form.
    static func printable(_ text:String) -> Bool {
        (1...96).contains(text.utf8.count) && text.utf8.allSatisfy { (32...126).contains($0) }
            && !text.lowercased().contains("[[skydive:")
    }

    // The temporary US keyboard takes ~300 ms to attach. Start a bounded
    // burst on a recent capture so a slow screen cannot exhaust the 1.5 s
    // validity window halfway through a word. Never replay a partial burst.
    @MainActor
    static func typeDirect(_ text:String, continuing:Bool = false,
                           active:() -> Bool, frameAge:() -> TimeInterval?,
                           send:@MainActor (PhoneInputEvent) async throws -> Void,
                           sleep:@MainActor (Double) async throws -> Void = { try await Task.sleep(for:.seconds($0)) }) async throws {
        guard printable(text) else {
            throw PhoneInputDelivery.Failure.invalidAction
        }
        var remaining = text[...]
        var attached = continuing
        while !remaining.isEmpty {
            let chunk = String(remaining.prefix(10))
            let deadline = ContinuousClock.now.advanced(by:.seconds(3))
            while true {
                try Task.checkCancellation()
                guard active(), ContinuousClock.now < deadline else { throw PhoneInputDelivery.Failure.contextChanged }
                if let age = frameAge(), (0...0.32).contains(age) { break }
                try await sleep(0.035)
                attached = false
            }
            try await PhoneInputDelivery.deliver(.typeText(chunk),contextIsValid:{
                guard active(), let age = frameAge() else { return false }
                return (0...1.5).contains(age)
            },send:send,sleep:{ delay in
                try await sleep(attached ? delay : 0.39)
                attached = true
            })
            remaining = remaining.dropFirst(chunk.count)
        }
    }

    enum Alphabet { case latin, hebrew }
    static func layout(_ text:String) -> Alphabet? {
        guard (1...32).contains(text.unicodeScalars.count), text.contains(where:{ $0 != " " }) else { return nil }
        if text.unicodeScalars.allSatisfy({ (0x05d0...0x05ea).contains($0.value) || $0 == " " }) { return .hebrew }
        if text.allSatisfy({ ($0.isASCII && $0.isLetter) || $0 == " " }) { return .latin }
        return nil
    }
    static func letters(_ body:[String:Any]) -> String? {
        guard GlideCursor.unmodified(body) else { return nil }
        switch body["type"] as? String {
        case "computer.press":
            guard let key = (body["character"] ?? body["key"]) as? String, key.count == 1 else { return nil }
            return layout(key) == nil ? nil : key
        case "computer.text":
            guard let text = body["text"] as? String, layout(text) != nil else { return nil }
            return text
        default: return nil
        }
    }

    static func nextLayout(_ body:[String:Any]) -> Bool {
        guard body["character"] == nil else { return false }
        switch body["type"] as? String {
        case "computer.text":
            return GlideCursor.unmodified(body) && body["text"] as? String == "[[skydive:next_keyboard]]"
        case "computer.press":
            guard let key = (body["key"] as? String)?.lowercased() else { return false }
            if key == "globe" || key == "next_keyboard" { return GlideCursor.unmodified(body) }
            return key == "space" && control(body["modifiers"] as? [String])
        case "computer.hotkey":
            guard GlideCursor.unmodified(body) else { return false }
            if let keys = body["keys"] as? [String] {
                return body["name"] == nil && keys.count == 2 && keys[1].lowercased() == "space" &&
                    control([keys[0]])
            }
            guard body["keys"] == nil else { return false }
            return ["ctrl+space","control+space","next_keyboard"].contains((body["name"] as? String)?.lowercased() ?? "")
        default: return false
        }
    }

    private static func control(_ modifiers:[String]?) -> Bool {
        guard let modifiers, modifiers.count == 1 else { return false }
        return ["control","ctrl"].contains(modifiers[0].lowercased())
    }

    // Only adjacent, identical kinds of plain key presses may share one
    // layout-settling wait. Never treat a switch or navigation as text.
    enum Run { case erase, latin, hebrew }
    static func run(_ body:[String:Any]) -> Run? {
        guard body["type"] as? String == "computer.press", GlideCursor.unmodified(body) else { return nil }
        if GlideCursor.requestsBackspace(body) { return .erase }
        guard let raw = (body["character"] ?? body["key"]) as? String, raw.count == 1,
              layout(raw) != nil else { return nil }
        return raw.first?.isASCII == true ? .latin : .hebrew
    }
}

// Use the focused app's own iOS editing actions. Never fetch clipboard
// contents or expose general keyboard shortcuts to the agent.
enum FieldEdit: String, CaseIterable {
    case selectAll = "select_all", copy

    var letter: Character {
        switch self {
        case .selectAll: "a"
        case .copy: "c"
        }
    }

    static func match(_ body:[String:Any]) -> Self? {
        guard body["type"] as? String == "computer.text",
              GlideCursor.unmodified(body), body["character"] == nil,
              body["key"] == nil, body["keys"] == nil,
              let text = body["text"] as? String else { return nil }
        return allCases.first { text == "[[skydive:\($0.rawValue)]]" }
    }
}

// The remote voice agent interprets the user's reply. Once a question is
// requested, freeze ordinary input until it cancels or confirms one send.
// No recipient, message, recording or answer is persisted.
struct MessageConfirmation {
    enum Command: Equatable {
        case ask(hebrew:Bool), cancel, send(x:Int,y:Int)

        static func parse(_ body:[String:Any]) -> Self? {
            guard body["type"] as? String == "computer.text", GlideCursor.unmodified(body),
                  body["key"] == nil, body["keys"] == nil, body["character"] == nil,
                  let text = body["text"] as? String else { return nil }
            switch text {
            case "[[skydive:ask_send]]": return .ask(hebrew:false)
            case "[[skydive:ask_send_he]]": return .ask(hebrew:true)
            case "[[skydive:cancel_send]]": return .cancel
            default:
                let prefix = "[[skydive:send_at:"
                guard text.hasPrefix(prefix), text.hasSuffix("]]"), text.utf8.count <= 32 else { return nil }
                let parts = text.dropFirst(prefix.count).dropLast(2).split(separator:",",omittingEmptySubsequences:false)
                guard parts.count == 2, parts.allSatisfy({ (1...5).contains($0.count) && $0.utf8.allSatisfy({ (48...57).contains($0) }) }),
                      let x = Int(parts[0]), let y = Int(parts[1]) else { return nil }
                return .send(x:x,y:y)
            }
        }
    }

    // An in-memory, low resolution comparison catches shifted conversations,
    // keyboard changes and edited drafts. The agent must still verify the exact
    // text and recipient. Ignore the status bar and a thin blinking caret.
    struct ViewSample {
        private static let width = 240, height = 480
        private let pixels: [UInt8]
        init?(_ frame: CGImage) {
            let w = Self.width, h = Self.height
            guard let ctx = CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:w,
                    space:CGColorSpaceCreateDeviceGray(),bitmapInfo:CGImageAlphaInfo.none.rawValue),
                  let data = ctx.data?.assumingMemoryBound(to:UInt8.self) else { return nil }
            ctx.interpolationQuality = .medium
            ctx.draw(frame,in:CGRect(x:0,y:0,width:w,height:h))
            pixels = Array(UnsafeBufferPointer(start:data,count:w*h))
        }

        func matches(_ other:Self) -> Bool {
            var minX = Self.width, maxX = -1, minY = Self.height, maxY = -1
            for i in (Self.width * (Self.height / 20))..<pixels.count {
                if abs(Int(pixels[i]) - Int(other.pixels[i])) < 18 { continue }
                let x = i % Self.width, y = i / Self.width
                minX = min(minX,x); maxX = max(maxX,x)
                minY = min(minY,y); maxY = max(maxY,y)
                if maxX-minX > 1 || maxY-minY > 24 { return false }
            }
            return true
        }
    }

    private var draft: ViewSample?

    private var askedAt: Double?
    var pending: Bool { askedAt != nil }
    mutating func cancel() { askedAt = nil; draft = nil }
    mutating func expire(now:Double) {
        if let askedAt, now-askedAt >= 45 { cancel() }
    }

    mutating func ask(hebrew:Bool, now:Double, screen:ViewSample) -> String {
        draft = screen
        askedAt = now
        return hebrew ? "לשלוח את ההודעה המוצגת לנמען שנבחר?" : "Send the message shown to the selected recipient?"
    }

    func permits(_ body:[String:Any]) -> Bool {
        guard pending else { return true }
        if Command.parse(body) != nil { return true }
        switch body["type"] as? String {
        case "computer.inspect","computer.wait","computer.sleep": return true
        default: return false
        }
    }

    // An approval must arrive separately, after the question. Consume it
    // before dispatch so a timeout or delivery failure cannot replay a tap.
    mutating func consume(arrival:Double, now:Double, speaking:Bool, screen:ViewSample) -> Bool {
        defer { cancel() }
        guard let askedAt, !speaking, arrival >= askedAt+1.0, arrival <= now,
              now-askedAt < 45, draft?.matches(screen) == true else { return false }
        return true
    }
}

// Only editing commands are subject to this guard. The session stays available
// for speech, navigation and Stop. No field contents are persisted.
struct TypingRecovery {
    private(set) var failures = 0
    private var deadline: Double?
    private var blockedUntil = 0.0
    private var partial: Int?
    private var partialUntil = 0.0
    private var lastAttempt = 0.0

    static func isEdit(_ body: [String:Any]) -> Bool {
        if MessageConfirmation.Command.parse(body) != nil { return false }
        if KeyboardInput.nextLayout(body) || GlideCursor.requestsBackspace(body) { return true }
        switch body["type"] as? String {
        case "computer.text":
            return SystemGesture.match(body) == nil && !GlideCursor.requestsDoubleHome(body)
        case "computer.press":
            return ((body["character"] ?? body["key"]) as? String)?.count == 1
        default: return false
        }
    }

    mutating func permits(_ body:[String:Any], now:Double) -> Bool {
        if now >= partialUntil { partial = nil }
        if let partial, (body["text"] as? String)?.hashValue == partial { return false }
        return now >= blockedUntil
    }

    mutating func failed(_ body:[String:Any], partialInput:Bool, now:Double) {
        if now-lastAttempt > 15 { failures = 0 }
        lastAttempt = now
        if partialInput, let text = body["text"] as? String, (2...96).contains(text.count) {
            partial = text.hashValue
            partialUntil = now+12
        }
        failures += 1
        if failures >= 3 {
            blockedUntil = now+8
            deadline = now
        } else if deadline == nil { deadline = now+8 }
    }

    mutating func takeNotice(now:Double) -> Bool {
        guard let deadline, now >= deadline else { return false }
        self.deadline = nil
        return true
    }
    mutating func expire(at now:Double) {
        if now >= partialUntil { partial = nil }
    }
    mutating func answered() { deadline = nil }
    mutating func edited() { failures = 0; deadline = nil }
}

struct GlideCursor {
    static func unmodified(_ command: [String:Any]) -> Bool {
        command["modifiers"] == nil || (command["modifiers"] as? [Any])?.isEmpty == true
    }

    static func requestsDoubleHome(_ command: [String:Any]) -> Bool {
        unmodified(command) && command["type"] as? String == "computer.text" &&
        command["text"] as? String == "[[skydive:double_home]]"
    }

    static func requestsBackspace(_ command: [String:Any]) -> Bool {
        unmodified(command) && command["type"] as? String == "computer.press" &&
        command["character"] == nil && (command["key"] as? String)?.lowercased() == "backspace"
    }

    let width: Int
    let height: Int
    var x: Double?
    var y: Double?
    private(set) var dragStart: CGPoint?

    var isVerticalDrag: Bool {
        guard let start = dragStart, let x, let y else { return false }
        return abs(y - start.y) > abs(x - start.x)
    }

    // The listening surface has no remote tap targets. Only a navigation
    // request may leave it. Keep all text and touch input outside the app.
    static func permitsCommand(_ command: [String:Any], outsideApp: Bool) -> Bool {
        if outsideApp || requestsHome(command) { return true }
        switch command["type"] as? String {
        case "computer.inspect", "computer.wait", "computer.sleep": return true
        default: return false
        }
    }

    static func requestsHome(_ command: [String:Any]) -> Bool {
        guard unmodified(command) else { return false }
        switch command["type"] as? String {
        case "computer.press": return (command["key"] as? String)?.lowercased() == "home"
        case "computer.hotkey":
            let keys = command["keys"] as? [String]
            guard keys == nil || keys?.count == 1 else { return false }
            let name = (command["name"] as? String ?? keys?.first ?? "").lowercased()
            return name == "home" || name == "show_desktop"
        default: return false
        }
    }

    private func notificationStart(_ p: CGPoint) -> Bool {
        (0.05...0.60).contains(p.x / Double(width)) &&
            (0...0.025).contains(p.y / Double(height))
    }

    // Some agents split an edge drag into move, drag, move(s), release.
    // Buffer coordinates only. Never touch the status bar, a banner or the
    // Island. Only a completed vertical pull can become a fixed gesture.
    mutating func normalizeNotificationPull(_ body: [String:Any]) throws -> [String:Any] {
        let type = body["type"] as? String
        let invalid = GlideError("Incomplete Notification Center pull.")
        if let start = dragStart, notificationStart(start) {
            guard Self.unmodified(body) else { throw invalid }
            switch type {
            case "computer.move":
                let oldY = y
                _ = try decode(body)
                guard let x, let y, let oldY, abs(x-start.x) < 0.12*Double(width),
                      y >= oldY, y <= 0.7*Double(height) else { throw invalid }
                return ["type":"computer.inspect"]
            case "computer.release":
                defer { dragStart = nil }
                guard body["x"] == nil, body["y"] == nil, body["to"] == nil,
                      let y, (0.35...0.70).contains(y/Double(height)) else { throw invalid }
                return ["type":"computer.hotkey","name":SystemGesture.notificationCenter.rawValue]
            default: throw invalid
            }
        }
        if dragStart == nil, type == "computer.drag", body["to"] == nil,
           body["x"] == nil, body["y"] == nil, body["from"] == nil,
           let x, let y, notificationStart(CGPoint(x:x,y:y)) {
            _ = try decode(body)
            return ["type":"computer.inspect"]
        }
        return body
    }

    // A desktop drag can span several server messages, including a long hold
    // without movement. Keep a physical contact down across those messages.
    mutating func contact(_ command: [String:Any]) throws -> [PhoneInputEvent]? {
        let kind = command["type"] as? String
        let invalid = GlideError("Invalid touch sequence.")
        func point(_ x: Double?, _ y: Double?) throws -> CGPoint {
            guard let x, let y, (0...1).contains(x/Double(width)),
                  (0.055...0.95).contains(y/Double(height)) else { throw invalid }
            return CGPoint(x:x/Double(width),y:y/Double(height))
        }
        if dragStart == nil {
            if kind == "computer.release" { throw invalid }
            guard kind == "computer.drag" || kind == "computer.hold",
                  command["to"] == nil, command["x"] == nil, command["y"] == nil else { return nil }
            _ = try decode(command)
            let p = try point(x,y)
            return [.touch(x:p.x,y:p.y,phase:.began)]
        }
        switch kind {
        case "computer.move":
            let a = try point(x,y)
            _ = try decode(command)
            let b = try point(x,y)
            let count = min(12,max(1,Int(ceil(hypot(b.x-a.x,b.y-a.y)*22))))
            let slowFinish = isVerticalDrag
            return (1...count).map { i in
                let t = Double(i)/Double(count)
                let f = slowFinish ? t * (2 - t) : t
                return .touch(x:a.x+(b.x-a.x)*f,y:a.y+(b.y-a.y)*f,phase:.moved)
            }
        case "computer.release":
            let p = try point(x,y)
            dragStart = nil
            return [.touch(x:p.x,y:p.y,phase:.ended)]
        case "computer.wait","computer.sleep","computer.inspect": return nil
        default: throw invalid
        }
    }

    // The globe can lie just below the ordinary touch limit. This
    // exception requires both an observed keyboard and a hit on its globe.
    func targetsGlobe(_ body:[String:Any], globe:CGPoint) -> Bool {
        guard body["type"] as? String == "computer.click", Self.unmodified(body),
              (body["button"] == nil || body["button"] as? String == "left"),
              (body["count"] == nil || body["count"] as? Int == 1),
              (body["clicks"] == nil || body["clicks"] as? Int == 1),
              width > 0, height > 0 else { return false }
        func absolute(_ value:Any?, _ old:Double?) -> Double? {
            guard let value else { return old }
            if let point = value as? [String:Any], point["relative"] == nil { return point["absolute"] as? Double }
            return value as? Double
        }
        guard let a = absolute(body["x"],x), let b = absolute(body["y"],y) else { return false }
        return hypot(a-globe.x*Double(width),b-globe.y*Double(height)) < Double(width)*0.05
    }

    private func swipe(_ from: CGPoint, _ to: CGPoint) throws -> PhoneAction {
        let action = PhoneAction.swipe(fromX:from.x/Double(width),fromY:from.y/Double(height),
            toX:to.x/Double(width),toY:to.y/Double(height),duration:0.35)
        guard action.inputValidationError == nil,
              min(from.y,to.y) >= Double(height)*0.055, max(from.y,to.y) <= Double(height)*0.95 else {
            throw GlideError("Swipe outside app area.")
        }
        return action
    }

    mutating func decode(_ command: [String:Any]) throws -> PhoneAction? {
        let invalid = GlideError("Unsupported control request")
        func axis(_ value: Any?, _ previous: Double?, _ limit: Int) throws -> Double? {
            guard let value else { return previous }
            let axis = value as? [String:Any]
            var n = value as? Double ?? axis?["absolute"] as? Double
            if let delta = axis?["relative"] as? Double, let previous { n = previous + delta }
            guard let n, n.isFinite, n >= 0, n < Double(limit) else { throw invalid }
            return n
        }
        guard Self.unmodified(command) else { throw invalid }
        if let gesture = SystemGesture.match(command) { return gesture.action }
        switch command["type"] as? String {
        case "computer.move","computer.click":
            let a = try axis(command["x"],x,width)
            let b = try axis(command["y"],y,height)
            x = a; y = b
            if command["type"] as? String == "computer.move" { return nil }
            guard let a, let b, (command["button"] as? String ?? "left") == "left",
                  ((command["count"] ?? command["clicks"]) as? Int ?? 1) == 1,
                  (0.055...0.95).contains(b/Double(height)) else { throw invalid }
            return .tap(x:a/Double(width),y:b/Double(height))
        case "computer.drag","computer.hold":
            let button = (command["button"] ?? command["key"]) as? String
            guard button == "left" || (button == nil && command["type"] as? String == "computer.drag") else { throw invalid }
            let from = command["from"] as? [String:Any]
            guard let a = try axis(from?["x"],x,width), let b = try axis(from?["y"],y,height) else { throw invalid }
            let start = CGPoint(x:a,y:b)
            let end = command["to"] as? [String:Any] ?? command
            if end["x"] == nil && end["y"] == nil {
                dragStart = start; x = a; y = b
                return nil
            }
            dragStart = nil
            guard let c = try axis(end["x"],a,width), let d = try axis(end["y"],b,height) else { throw invalid }
            // Normalize only unambiguous, single-command edge pulls.
            let sx = a/Double(width), sy = b/Double(height), ey = d/Double(height)
            if from?["x"] != nil, from?["y"] != nil, end["y"] != nil, abs(a-c) < 0.12*Double(width), (0.35...0.7).contains(ey) {
                if notificationStart(start) { return SystemGesture.notificationCenter.action }
                if sx >= 0.8, sy <= 0.025 { return SystemGesture.controlCenter.action }
                if (0.35...0.65).contains(sx), sy >= 0.975 { return SystemGesture.appSwitcher.action }
            }
            let action = try swipe(start,CGPoint(x:c,y:d))
            x = c; y = d
            return action
        case "computer.scroll":
            let dx = (command["dx"] ?? command["delta_x"]) as? Double ?? 0
            let vertical = (command["dy"] ?? command["delta_y"] ?? command["y"]) as? Double ?? 0
            if abs(dx) > abs(vertical) {
                let start = dx < 0 ? 0.8 : 0.2
                return .swipe(fromX:start,fromY:0.5,toX:1-start,toY:0.5,duration:0.35)
            }
            guard let dy = (command["dy"] ?? command["delta_y"] ?? command["y"]) as? Double, dy != 0 else { throw invalid }
            // Keep adjacent views overlapping. Small wheel corrections should
            // move roughly one row, even on a tall screen.
            let distance = min(0.32, max(0.08, abs(dy) * 0.02))
            let start = 0.5 + (dy < 0 ? distance : -distance) / 2
            return .swipe(fromX:0.5,fromY:start,toX:0.5,toY:1-start,duration:0.35)
        case "computer.hotkey":
            guard command["name"] as? String == "spotlight" else { throw invalid }
            // Spotlight gesture on the Home Screen.
            return .swipe(fromX:0.5,fromY:0.3,toX:0.5,toY:0.77,duration:0.3)
        case "computer.press":
            guard let key = (command["character"] ?? command["key"]) as? String else { throw invalid }
            let value = key == "space" ? " " : key
            guard value.count == 1, PhoneAction.typeText(value).inputValidationError == nil else { throw invalid }
            return .typeText(value)
        case "computer.text":
            guard let text = command["text"] as? String,
                  KeyboardInput.printable(text), Self.unmodified(command) else { throw invalid }
            return .typeText(text)
        case "computer.release":
            defer { dragStart = nil }
            guard let start = dragStart, let x, let y else { return nil }
            return try swipe(start,CGPoint(x:x,y:y))
        default: throw invalid
        }
    }
}

// Keep the session alive while the target app changes orientation, the
// input service reattaches, or the display waits for a fresh frame.
enum GlideControlState: Equatable {
    case disconnected, paused, ready

    static func evaluate(sameDevice: Bool, channelOpen: Bool, background: Bool,
                         inputReady: Bool, freshFrame: Bool) -> Self {
        guard sameDevice, channelOpen else { return .disconnected }
        return background && inputReady && freshFrame ? .ready : .paused
    }
}

// A screenshot can still be in flight when a swipe ends. Require the prior
// capture to have arrived after lift, and allow the page animation to settle.
// Reject commands already queued against the old view, even in the same batch.
struct NavigationFeedback {
    private(set) var pending: Date?
    private var publishedAt = -Double.infinity

    private(set) var vertical = false

    private(set) var tap = false

    private var typing = false

    mutating func began(at lift: Date, vertical: Bool = false, tap: Bool = false, typing: Bool = false) {
        self.typing = typing
        self.tap = tap
        pending = lift
        self.vertical = vertical
    }

    func ready(previous: Date, frame: Date) -> Bool {
        guard let pending else { return true }
        // Allow the temporary keyboard to disconnect and iOS to finish
        // restoring the keyboard layout before accepting more coordinates.
        let minimum = typing ? 0.9 : (tap ? 0.12 : 0.35)
        return previous > pending && frame > previous && frame.timeIntervalSince(pending) >= minimum
    }

    mutating func published(at time: Double) {
        guard pending != nil else { return }
        pending = nil
        vertical = false
        tap = false
        publishedAt = time
    }

    func accepts(arrival: Double, kind: String?) -> Bool {
        switch kind {
        case "computer.inspect", "computer.sleep", "computer.wait": return true
        default: return pending == nil && arrival >= publishedAt
        }
    }
}

// Only drawing labels are replies. computer.text is keyboard input and may be private.
enum AgentReply: Equatable {
    case say(String), clear

    init?(_ body: [String:Any]) {
        switch body["type"] as? String {
        case "computer.annotations.clear", "annotations.clear": self = .clear
        case "computer.ink":
            guard body["tool"] as? String == "text1",
                  let raw = body["text"] as? String, raw.utf8.count <= 2048 else { return nil }
            let line = raw.components(separatedBy: .controlCharacters).joined(separator: " ")
                .split(whereSeparator: \.isWhitespace).joined(separator: " ")
            guard !line.isEmpty else { return nil }
            self = .say(String(line.prefix(280)))
        default: return nil
        }
    }
}

struct ReplyHistory {
    struct Entry: Identifiable {
        let id = UUID()
        let time = Date()
        let text: String
    }
    private(set) var entries = [Entry]()
    private(set) var current: String?
    private var lastArrival = -Double.infinity

    mutating func accept(_ reply: AgentReply, arrival: Double, textOnly: Bool = false) -> Bool {
        switch reply {
        case .clear:
            // The server clears its drawing canvas between actions. A text
            // reply belongs to the conversation and stays until replaced.
            guard !textOnly else { return false }
            current = nil
            lastArrival = -.infinity
        case .say(let text):
            // Retransmissions are already filtered by command ID. Two new
            // text commands can legitimately have the same answer.
            guard textOnly || entries.last?.text != text || arrival - lastArrival > 3 else { return false }
            lastArrival = arrival
            current = text
            entries.append(Entry(text:text))
            if entries.count > 24 { entries.removeFirst() }
        }
        return true
    }
}

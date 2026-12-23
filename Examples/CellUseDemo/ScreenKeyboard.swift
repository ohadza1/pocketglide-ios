import CoreGraphics
import Foundation

/// Only inspect the bottom rows of a portrait frame. All samples are discarded
/// before returning. Positions are in a 470-unit-wide grid, measured up from
/// the bottom, so the suggestion bar and resized stream don't move the keys.
struct ScreenKeyboard {
    enum Layout { case latin, hebrew }
    let layout: Layout?
    let globe: CGPoint
    let scale: Double
    let offset: Double
    let aspect: Double
    let shifted: Bool

    private func point(_ x:Double, _ row:Int) -> CGPoint {
        CGPoint(x:x/470,y:1-(offset+Double(3-row)*62.5*scale)/aspect)
    }
    var shift: CGPoint { point(34,2) }
    var delete: CGPoint? {
        switch layout {
        case .latin: point(435,2)
        case .hebrew: point(435,0)
        default: nil
        }
    }
    func key(_ character:Character) -> CGPoint? {
        guard let layout else { return nil }
        if character == " " { return point(232,3) }
        let rows = layout == .hebrew ? ["קראטוןםפ","שדגכעיחלךף","זסבהנמצתץ"] :
            ["qwertyuiop","asdfghjkl","zxcvbnm"]
        for (i,row) in rows.enumerated() {
            if let n = Array(row).firstIndex(of:character) {
                let origin:Double = layout == .hebrew ? [50,27,50][i] : [27,50,96][i]
                return point(origin + Double(n)*46.2,i)
            }
        }
        return nil
    }

    static func read(_ image: CGImage) -> ScreenKeyboard? {
        let width = 470, height = 370
        let ratio = Double(image.height)*470/Double(image.width)
        guard ratio > Double(height), image.width >= 320 else { return nil }
        let band = Int(Double(image.width)*Double(height)/470)
        guard let crop = image.cropping(to:CGRect(x:0,y:image.height-band,width:image.width,height:band)),
              let context = CGContext(data:nil,width:width,height:height,bitsPerComponent:8,bytesPerRow:width,
                space:CGColorSpaceCreateDeviceGray(),bitmapInfo:CGImageAlphaInfo.none.rawValue),
              let pixels = context.data?.assumingMemoryBound(to:UInt8.self) else { return nil }
        context.interpolationQuality = .low
        context.draw(crop,in:CGRect(x:0,y:0,width:width,height:height))
        func value(_ x:Int,_ y:Int) -> Int {
            Int(pixels[(height-1-y)*width+x])
        }
        // A key gap has matching key surfaces on the two sides. Check
        // both polarities for light and dark appearances.
        func gaps(_ y:Int,_ start:Int,_ count:Int) -> Int {
            var hits = 0
            for n in 0..<count {
                let x = start + Int((Double(n)*46.2).rounded())
                let mid = value(x,y)
                if abs(mid-value(x-10,y)) > 13 && abs(mid-value(x+10,y)) > 13 &&
                    abs(value(x-10,y)-value(x+10,y)) < 20 { hits += 1 }
            }
            return hits
        }
        // Find the two staggered rows and the space bar. Require the
        // globe glyph as well, so a missing keyboard cannot trigger an edge tap.
        var globeY = 0, strongest = 0
        for y in 29...70 {
            var edges = 0
            for x in 29...67 where abs(value(x,y)-value(x-1,y)) > 48 { edges += 1 }
            if edges > strongest { strongest = edges; globeY = y }
        }
        guard strongest >= 5 else { return nil }
        var best = 0, bestOffset = 0, bestStep = 0
        var detected:Layout?
        for offset in stride(from:96,through:136,by:2) {
            guard abs(value(119,offset)-value(129,offset)) > 11,
                  abs(value(350,offset)-value(342,offset)) > 11 else { continue }
            for step in 54...70 {
                let second = offset+2*step, third = offset+step
                let a = gaps(second,50,9), b = gaps(second,73,8)
                let lower = gaps(third,73,8)
                guard max(a,b) >= 7, lower >= 5 else { continue }
                let score = 10*(max(a,b)+lower) - abs(offset-117) - abs(step-62)
                if score > best {
                    best = score; bestOffset = offset; bestStep = step
                    detected = a > b ? .hebrew : .latin
                }
            }
        }
        guard best > 0 else { return nil }
        let shiftY = bestOffset+bestStep
        let shifted = abs(value(34,shiftY)-value(14,shiftY)) > 72
        return ScreenKeyboard(layout:detected,globe:CGPoint(x:48.0/470,y:1-Double(globeY)/ratio),
                              scale:Double(bestStep)/62.5,offset:Double(bestOffset),aspect:ratio,shifted:shifted)
    }
}

// A keyboard operation is one observed edit. Never retry any character after
// uncertain delivery. A layout-only switch must never tap a character.
extension ScreenKeyboard {
    enum Action: Equatable { case cycle, erase, selectLatin, text(String) }
    enum Failure: Error { case unavailable, unexpectedLayout, unsupported }

    @MainActor
    static func perform(_ action:Action, read:() -> ScreenKeyboard?, frameTime:(() -> Date?)? = nil,
                        tap:(CGPoint) async throws -> Void) async throws {
        // A frame can land during a key popover or keyboard animation. Wait
        // briefly for recognition without ever repeating the preceding tap.
        func observed(target:Layout? = nil, stable:Bool = false) async throws -> ScreenKeyboard {
            var candidate: (Layout, Date)?
            var mismatched = false
            for _ in 0..<(stable ? 54 : 24) {
                try Task.checkCancellation()
                if let value = read(), let layout = value.layout {
                    if let target, layout != target {
                        candidate = nil
                        mismatched = true
                    } else if stable, let frameTime {
                        // During keyboard attachment a single animation frame
                        // can look like the other alphabet. Require two captures.
                        if let stamp = frameTime() {
                            if let (last, time) = candidate, last == layout, stamp > time { return value }
                            candidate = (layout,stamp)
                        }
                    } else {
                        return value
                    }
                } else {
                    candidate = nil
                }
                try await Task.sleep(for:.milliseconds(65))
            }
            throw mismatched ? Failure.unexpectedLayout : Failure.unavailable
        }
        let board = try await observed(stable:true)
        switch action {
        case .cycle:
            try await tap(board.globe)
            return
        case .erase:
            guard let key = board.delete else { throw Failure.unexpectedLayout }
            try await tap(key)
            return
        case .selectLatin, .text:
            let target:Layout
            if case let .text(text) = action {
                guard let layout = KeyboardInput.layout(text) else { throw Failure.unsupported }
                target = layout == .hebrew ? .hebrew : .latin
            } else {
                target = .latin
            }
            if board.layout != target {
                try await tap(board.globe)
                _ = try await observed(target:target,stable:true)
            }
            guard case let .text(text) = action else { return }
            for char in text {
                try Task.checkCancellation()
                let current = try await observed(target:target)
                if target == .latin && char != " " && current.shifted != char.isUppercase {
                    try await tap(current.shift)
                    let after = try await observed()
                    guard after.layout == target, after.shifted == char.isUppercase else {
                        throw Failure.unexpectedLayout
                    }
                }
                guard let key = current.key(Character(char.lowercased())) else { throw Failure.unsupported }
                try await tap(key)
            }
        }
    }
}
